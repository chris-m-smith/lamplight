import Foundation

/// Everything the player needs to start a stream and report on it.
public struct StreamPlan: Equatable, Hashable {
    public var itemId: String
    public var url: String
    public var isTranscode: Bool
    public var mediaSourceId: String
    public var playSessionId: String?
    public var liveStreamId: String?
    public var audioLanguage: String?
    public var subtitleLanguage: String?
    public var durationTicks: Int?
    public var subtitlesOff: Bool
    /// Where the picked audio stream sits among the file's audio streams, counting from 0, or -1 when
    /// none was picked. The player picks by position, because two streams can share a language and a
    /// file can leave the language out.
    public var audioOrdinal: Int
    /// True for a playlist channel, which plays straight from its address with no media server involved.
    public var local: Bool
    /// Headers a playlist channel's address asks for. A media server's sign-in headers are added by the player instead.
    public var headers: [String: String]
    /// The kind of file the original is, as the server names it, such as mkv. Shown beside "Original file".
    public var container: String?
    /// True when the server offered no converted stream and its address was put together here.
    public var built: Bool

    public init(
        itemId: String,
        url: String,
        isTranscode: Bool,
        mediaSourceId: String,
        playSessionId: String? = nil,
        liveStreamId: String? = nil,
        audioLanguage: String? = nil,
        subtitleLanguage: String? = nil,
        durationTicks: Int? = nil,
        subtitlesOff: Bool = false,
        audioOrdinal: Int = -1,
        local: Bool = false,
        headers: [String: String] = [:],
        container: String? = nil,
        built: Bool = false
    ) {
        self.itemId = itemId
        self.url = url
        self.isTranscode = isTranscode
        self.mediaSourceId = mediaSourceId
        self.playSessionId = playSessionId
        self.liveStreamId = liveStreamId
        self.audioLanguage = audioLanguage
        self.subtitleLanguage = subtitleLanguage
        self.durationTicks = durationTicks
        self.subtitlesOff = subtitlesOff
        self.audioOrdinal = audioOrdinal
        self.local = local
        self.headers = headers
        self.container = container
        self.built = built
    }

    public var playMethod: String {
        isTranscode ? "Transcode" : "DirectStream"
    }
}

/// A stream that is just an address, as a playlist channel is.
public func localPlan(id: String, url: String, headers: [String: String] = [:]) -> StreamPlan {
    StreamPlan(itemId: id, url: url, isTranscode: false, mediaSourceId: "", local: true, headers: headers)
}

/// Where a move lands. It stays inside the title, or at least at or after its start when the length is not known.
public func seekTarget(positionMs: Int, durationMs: Int, moveMs: Int) -> Int {
    let moved = max(0, positionMs + moveMs)
    return durationMs > 0 ? min(moved, durationMs) : moved
}

/// When the title will finish if it plays on from here. Nil for live channels and anything else with no known length.
public func endsAt(now: Date, positionMs: Int, durationMs: Int) -> Date? {
    if durationMs <= 0 || positionMs > durationMs { return nil }
    return now.addingTimeInterval(Double(durationMs - positionMs) / 1000)
}

public func clockText(_ time: Date, zone: TimeZone, locale: Locale) -> String {
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = zone
    formatter.dateFormat = "h:mm a"
    return formatter.string(from: time)
}

/// The time of day, and when the title ends when that is known: "10:47 PM     Ends 11:52 PM".
public func playbackClock(now: Date, positionMs: Int, durationMs: Int, zone: TimeZone, locale: Locale) -> String {
    let end = endsAt(now: now, positionMs: positionMs, durationMs: durationMs).map { "Ends \(clockText($0, zone: zone, locale: locale))" }
    return [clockText(now, zone: zone, locale: locale), end].compactMap { $0 }.joined(separator: factGap)
}

/// "42:10 / 2:35:00", or the position alone when the length is not known.
public func positionText(positionMs: Int, durationMs: Int) -> String {
    let length = durationMs > 0 ? formatTicks(durationMs * ticksPerMs) : nil
    return [formatTicks(max(0, positionMs) * ticksPerMs), length].compactMap { $0 }.joined(separator: " / ")
}

/// Whether a stream that failed is answered by asking the server to convert the title fully. That is
/// tried once, for the original file and for a stream the server repackaged or converted on its own.
/// A stream that was asked for as converted, and a playlist channel, have nothing further to fall back on.
public func triesConversion(_ plan: StreamPlan, choice: TrackChoice) -> Bool {
    !plan.local && !choice.convert
}

/// What the player says when a stream fails: that a converted stream is on its way, or what went wrong.
public func playbackNotice(problem: String, plan: StreamPlan, choice: TrackChoice) -> String {
    if triesConversion(plan, choice: choice) {
        return "This did not play on this device as it is. Asking the server to convert it."
    }
    return [problem, streamDetail(plan)].filter { !$0.isEmpty }.joined(separator: " ")
}

/// What is known about a stream that failed, for working out why: the kind of file and how the stream was asked for.
public func streamDetail(_ plan: StreamPlan) -> String {
    [
        plan.container.map { "File type: \($0)." },
        plan.built ? "The server offered no converted stream, so Lamplight asked for one by address." : nil,
    ].compactMap { $0 }.joined(separator: " ")
}

/// What the player is waiting for when a title has been asked for and nothing has played yet. A
/// converted stream starts only once the server has made the first part of it, which is slow for
/// large files and on a busy server.
public func waitingFor(_ plan: StreamPlan) -> String {
    if plan.local { return "Waiting for the channel to answer." }
    if plan.isTranscode { return "The server is converting this title for this device. It starts once the first part is ready." }
    return "Waiting for the server to send the file."
}

/// What to say when a stream stops with an error. The status is the answer the address gave when it
/// refused the request, or nil when the failure was something else.
public func playbackProblem(codeName: String, status: Int?, local: Bool) -> String {
    guard let status else { return "Playback failed: \(codeName)" }
    return local
        ? "This channel's address answered with error \(status). Free channels often go offline, or only play in their own country."
        : "The server answered with error \(status) when asked for the stream."
}

/// What the server said about playing one title.
public struct PlaybackInfo: Equatable {
    public var mediaSources: [MediaSource]
    public var playSessionId: String?

    public init(mediaSources: [MediaSource] = [], playSessionId: String? = nil) {
        self.mediaSources = mediaSources
        self.playSessionId = playSessionId
    }

    init(emby json: JSON) {
        self.init(mediaSources: json["MediaSources"].array.map { MediaSource(emby: $0) }, playSessionId: json["PlaySessionId"].string)
    }
}

/// Why a title that needs converting cannot be played, or nil when it can. The server says so
/// itself when the signed-in account is not allowed to have video converted.
public func conversionRefusal(_ source: MediaSource, converts: Bool) -> String? {
    let refused = converts && source.transcodingUrl == nil && !source.supportsTranscoding
    let kind = source.container.map { " File type: \($0)." } ?? ""
    return refused
        ? "This title has to be converted to play on this device, and the server does not allow that for your account. The server's owner can turn it on for your user.\(kind)"
        : nil
}

/// Who is asking for a stream: this device, what it decodes, and the kind of server it is asking.
public struct StreamDevice {
    public var id: String
    public var codecs: DeviceCodecs
    public var kind: ServerKind

    public init(id: String = "", codecs: DeviceCodecs = .none, kind: ServerKind = .emby) {
        self.id = id
        self.codecs = codecs
        self.kind = kind
    }
}

/// Picks the stream the server offered. The original file is used whenever the server says this
/// device can play it. Otherwise the server's converted stream is used. Throws a `Failure` when the
/// server's answer rules playback out.
public func planStream(
    baseUrl: String,
    itemId: String,
    info: PlaybackInfo,
    choice: TrackChoice = TrackChoice(),
    device: StreamDevice = StreamDevice()
) throws -> StreamPlan? {
    guard let source = info.mediaSources.first(where: { $0.id == choice.version }) ?? info.mediaSources.first else { return nil }
    // Asking for a converted stream rules the original file out, even when the server still offers it.
    // So does a file the player cannot open.
    let converts = choice.convert || !device.codecs.direct
    if let refusal = conversionRefusal(source, converts: converts) { throw Failure(refusal) }
    let direct = playsOriginal(source, converts: converts)
    guard let path = offeredPath(itemId: itemId, source: source, info: info, choice: choice, device: device) else { return nil }
    let audio = source.mediaStreams.filter { $0.type == "Audio" }
    return StreamPlan(
        itemId: itemId,
        url: absolute(baseUrl, path),
        isTranscode: !direct,
        mediaSourceId: source.id,
        playSessionId: info.playSessionId,
        liveStreamId: source.liveStreamId,
        audioLanguage: languageOf(source, streamIndex: choice.audioIndex),
        subtitleLanguage: languageOf(source, streamIndex: choice.subtitleIndex),
        subtitlesOff: choice.subtitleIndex == subtitlesOff,
        audioOrdinal: audio.firstIndex { $0.index == choice.audioIndex } ?? -1,
        container: source.container,
        built: !direct && source.transcodingUrl == nil
    )
}

/// The original file's address, the server's converted stream, or one asked for by address, in that order.
private func offeredPath(itemId: String, source: MediaSource, info: PlaybackInfo, choice: TrackChoice, device: StreamDevice) -> String? {
    let converts = choice.convert || !device.codecs.direct
    if playsOriginal(source, converts: converts) {
        return directPath(itemId: itemId, source: source, playSessionId: info.playSessionId)
    }
    if let offered = source.transcodingUrl { return offered }
    guard converts else { return nil }
    return convertedPath(itemId: itemId, source: source, playSessionId: info.playSessionId, choice: choice, device: device)
}

private func playsOriginal(_ source: MediaSource, converts: Bool) -> Bool {
    (source.supportsDirectStream || source.supportsDirectPlay) && !converts
}

private let convertedAudioBitrate = 192_000

/// The address of a converted stream, built here for a server that was asked to convert and offered
/// none. A full conversion asks for H.264 video and AAC sound, which every device plays. A
/// repackaged stream also names what the device already plays, so the server copies it.
private func convertedPath(itemId: String, source: MediaSource, playSessionId: String?, choice: TrackChoice, device: StreamDevice) -> String {
    let video = streamVideoCodecs(device.codecs)
    let fields: [(String, String)] = [
        ("MediaSourceId", source.id),
        ("PlaySessionId", playSessionId ?? ""),
        ("DeviceId", device.id),
        ("VideoCodec", video),
        ("AudioCodec", streamAudioCodecs(device.codecs)),
        ("SegmentContainer", segmentContainer(videoCodecs: video, kind: device.kind)),
        ("MaxAudioChannels", "6"),
        ("VideoBitRate", "\(bitrateFor(choice.maxHeight) - convertedAudioBitrate)"),
        ("AudioBitRate", "\(convertedAudioBitrate)"),
    ] + pickedFields(choice)
    return "/Videos/\(itemId)/master.m3u8?" + fields.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
}

private func pickedFields(_ choice: TrackChoice) -> [(String, String)] {
    var fields: [(String, String)] = []
    if choice.maxHeight > 0 {
        fields.append(("MaxWidth", "\(choice.maxWidth)"))
    }
    if choice.audioIndex >= 0 {
        fields.append(("AudioStreamIndex", "\(choice.audioIndex)"))
    }
    if choice.subtitleIndex >= 0 {
        fields.append(("SubtitleStreamIndex", "\(choice.subtitleIndex)"))
        fields.append(("SubtitleMethod", "Encode"))
    }
    return fields
}

private func directPath(itemId: String, source: MediaSource, playSessionId: String?) -> String {
    source.directStreamUrl
        ?? "/Videos/\(itemId)/stream?static=true&MediaSourceId=\(source.id)&PlaySessionId=\(playSessionId ?? "")"
}

func absolute(_ baseUrl: String, _ path: String) -> String {
    if path.contains("://") { return path }
    return path.hasPrefix("/") ? baseUrl + path : "\(baseUrl)/\(path)"
}

/// The player selects tracks inside a stream by language, so a chosen stream is passed on as its language.
private func languageOf(_ source: MediaSource, streamIndex: Int) -> String? {
    source.mediaStreams.first { streamIndex >= 0 && $0.index == streamIndex }?.language
}

/// The intro as a range of milliseconds, when the server has marked one.
public func introRange(_ chapters: [Chapter]) -> ClosedRange<Int>? {
    guard let start = chapters.first(where: { $0.markerType == "IntroStart" })?.startPositionTicks else { return nil }
    guard let end = chapters.first(where: { $0.markerType == "IntroEnd" && $0.startPositionTicks > start }) else { return nil }
    return (start / ticksPerMs)...(end.startPositionTicks / ticksPerMs)
}

/// What the player tells the server while a title plays.
public struct PlaybackReport: Equatable {
    public var itemId: String
    public var mediaSourceId: String
    public var playSessionId: String?
    public var positionTicks: Int
    public var isPaused: Bool
    public var playMethod: String
    public var liveStreamId: String?
    public var runTimeTicks: Int?

    public init(plan: StreamPlan, positionMs: Int, isPaused: Bool) {
        itemId = plan.itemId
        mediaSourceId = plan.mediaSourceId
        playSessionId = plan.playSessionId
        positionTicks = positionMs * ticksPerMs
        self.isPaused = isPaused
        playMethod = plan.playMethod
        liveStreamId = plan.liveStreamId
        runTimeTicks = plan.durationTicks
    }

    /// The report as Emby and Jellyfin read it. Fields with no value are left out.
    var embyBody: [String: Any] {
        var body: [String: Any] = [
            "ItemId": itemId,
            "MediaSourceId": mediaSourceId,
            "PositionTicks": positionTicks,
            "IsPaused": isPaused,
            "PlayMethod": playMethod,
            "CanSeek": true,
        ]
        body["PlaySessionId"] = playSessionId
        body["LiveStreamId"] = liveStreamId
        body["RunTimeTicks"] = runTimeTicks
        return body
    }
}

public enum PlaybackEvent: Equatable {
    case start
    case progress
    case stopped

    var embyPath: String {
        switch self {
        case .start: return ""
        case .progress: return "/Progress"
        case .stopped: return "/Stopped"
        }
    }
}

/// The address and body that ask Emby or Jellyfin how to play a title.
func playbackInfoRequest(choice: TrackChoice, codecs: DeviceCodecs, kind: ServerKind) -> (query: [String: String], body: [String: Any]) {
    let audio: Int? = choice.audioIndex >= 0 ? choice.audioIndex : nil
    // The server reads -1 as no subtitles, and a missing value as its own pick.
    let subtitle: Int? = choice.subtitleIndex >= 0 ? choice.subtitleIndex : (choice.subtitleIndex == subtitlesOff ? -1 : nil)
    let version: String? = choice.version.isEmpty ? nil : choice.version
    var query = ["IsPlayback": "true", "AutoOpenLiveStream": "true", "MaxStreamingBitrate": "\(bitrateFor(choice.maxHeight))"]
    query["AudioStreamIndex"] = audio.map { "\($0)" }
    query["SubtitleStreamIndex"] = subtitle.map { "\($0)" }
    query["MediaSourceId"] = version
    // Newer servers read the picked streams from the body. Older ones read them from the address. Both are sent.
    var body: [String: Any] = ["DeviceProfile": deviceProfile(codecs, choice: choice, kind: kind)]
    body["AudioStreamIndex"] = audio
    body["SubtitleStreamIndex"] = subtitle
    body["MediaSourceId"] = version
    return (query, body)
}
