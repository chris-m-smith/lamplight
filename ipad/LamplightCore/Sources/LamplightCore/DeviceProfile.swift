import Foundation

/// What this device can decode, in the codec names Emby and Jellyfin use.
public struct DeviceCodecs: Equatable {
    public var video: Set<String>
    public var audio: Set<String>
    /// False when the original file must not be played as it is, because the player cannot open that kind of file.
    public var direct: Bool

    public init(video: Set<String>, audio: Set<String>, direct: Bool = true) {
        self.video = video
        self.audio = audio
        self.direct = direct
    }

    /// Claims no decoders at all, which makes every server convert the stream to plain H.264 and AAC.
    public static let none = DeviceCodecs(video: [], audio: [])
}

/// The kinds of file the system player opens itself. Anything else is repackaged by the server before it is played.
let playerContainers = ["mp4", "m4v", "mov"]

/// Other names servers use for the same kinds of file.
private let containerAliases = ["3gp", "m4a"]

/// Video and audio that can be copied into a repackaged stream untouched. The first of each is what the server converts to.
private let streamVideo = ["h264", "hevc"]
private let streamAudio = ["aac", "ac3", "eac3", "mp3"]

/// Whether the player can open a file of this kind. A server may name several kinds at once, and one
/// the player opens is enough. A file whose kind the server did not give is tried as it is.
public func opensDirectly(_ container: String?) -> Bool {
    let kinds = (container ?? "").lowercased().split(separator: ",")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    return kinds.isEmpty || kinds.first { (playerContainers + containerAliases).contains($0) } != nil
}

/// What to tell the server for one title. Asking to convert claims no decoders, so everything is
/// converted. A file the player cannot open keeps the device's decoders but rules the original file
/// out, so the server repackages it and copies whatever the device can already play.
public func codecsFor(convert: Bool, container: String?, device: DeviceCodecs) -> DeviceCodecs {
    if convert { return .none }
    if opensDirectly(container) { return device }
    return DeviceCodecs(video: device.video, audio: device.audio, direct: false)
}

/// The codecs a converted stream may carry, as a list for the server. While the original file is
/// still allowed this is only the first, which every device plays. Once it is ruled out, the ones
/// the device has are added so the server can copy them and leave the quality alone.
func streamCodecs(_ wanted: [String], codecs: DeviceCodecs, have: Set<String>) -> String {
    let extra = wanted.dropFirst().filter { !codecs.direct && have.contains($0) }
    return (wanted.prefix(1) + extra).joined(separator: ",")
}

func streamVideoCodecs(_ codecs: DeviceCodecs) -> String {
    streamCodecs(streamVideo, codecs: codecs, have: codecs.video)
}

func streamAudioCodecs(_ codecs: DeviceCodecs) -> String {
    streamCodecs(streamAudio, codecs: codecs, have: codecs.audio)
}

/// The kind of segment a converted stream is cut into. The system player takes HEVC only in MP4
/// segments, which each server names its own way. Plain H.264 goes in the older kind every server makes.
func segmentContainer(videoCodecs: String, kind: ServerKind) -> String {
    guard videoCodecs.contains("hevc") else { return "ts" }
    return kind == .jellyfin ? "mp4" : "m4s"
}

/// Subtitles the system player shows itself: those carried in a converted stream, and those inside an MP4 file.
/// Anything else is burned in by the server.
private let subtitleProfiles = [("vtt", "Hls"), ("mov_text", "Embed"), ("tx3g", "Embed")]

/// The picture limits picked in the player, as the server names them. A file over a limit is converted.
func pictureLimits(_ choice: TrackChoice) -> [(String, Int)] {
    var limits: [(String, Int)] = []
    if choice.maxHeight > 0 {
        limits.append(("Width", choice.maxWidth))
    }
    if choice.maxFrameRate > 0 {
        limits.append(("VideoFramerate", choice.maxFrameRate))
    }
    return limits
}

/// Tells the server what this device can play, so it only converts when it has to.
public func deviceProfile(_ codecs: DeviceCodecs, choice: TrackChoice, kind: ServerKind) -> [String: Any] {
    [
        "MaxStreamingBitrate": bitrateFor(choice.maxHeight),
        "MaxStaticBitrate": bitrateFor(choice.maxHeight),
        "CodecProfiles": codecProfiles(pictureLimits(choice)),
        "DirectPlayProfiles": directPlayProfiles(codecs),
        "TranscodingProfiles": [transcodingProfile(codecs, kind: kind)],
        "SubtitleProfiles": subtitleProfiles.map { ["Format": $0.0, "Method": $0.1] },
    ]
}

private func transcodingProfile(_ codecs: DeviceCodecs, kind: ServerKind) -> [String: Any] {
    let video = streamVideoCodecs(codecs)
    return [
        "Type": "Video",
        "Context": "Streaming",
        "Protocol": "hls",
        "Container": segmentContainer(videoCodecs: video, kind: kind),
        "VideoCodec": video,
        "AudioCodec": streamAudioCodecs(codecs),
        "MaxAudioChannels": "6",
        "MinSegments": "1",
        "BreakOnNonKeyFrames": true,
    ]
}

/// One profile holding every limit, or no profile at all when nothing is limited.
private func codecProfiles(_ limits: [(String, Int)]) -> [[String: Any]] {
    if limits.isEmpty { return [] }
    return [["Type": "Video", "Conditions": limits.map(condition)]]
}

private func condition(_ limit: (String, Int)) -> [String: Any] {
    ["Condition": "LessThanEqual", "Property": limit.0, "Value": "\(limit.1)", "IsRequired": false]
}

/// With no codecs to offer there is nothing the device can play directly, so the list stays empty.
/// It is empty too when the original file is ruled out.
private func directPlayProfiles(_ codecs: DeviceCodecs) -> [[String: Any]] {
    guard codecs.direct, !codecs.video.isEmpty else { return [] }
    return [[
        "Type": "Video",
        "Container": playerContainers.joined(separator: ","),
        "VideoCodec": codecs.video.sorted().joined(separator: ","),
        "AudioCodec": codecs.audio.sorted().joined(separator: ","),
    ]]
}
