import Foundation

private let rowLimit = 16
private let guideLimit = 2000
private let audioQuery = "MaxStreamingBitrate=320000&Container=mp3,aac,m4a,flac,alac,wav"
    + "&TranscodingContainer=mp3&TranscodingProtocol=http&AudioCodec=mp3"

// Playback, live TV and music for Emby and Jellyfin.
public extension EmbyServer {
    func localTrailers(itemId: String) async throws -> [Item] {
        ItemsPage(emby: try await get("\(itemsPath)/\(itemId)/LocalTrailers")).items
    }

    func channels() async throws -> [Item] {
        try await page("/LiveTv/Channels", ["AddCurrentProgram": "true"]).items
    }

    func recordings() async throws -> [Item] {
        try await page("/LiveTv/Recordings", ["Limit": "\(rowLimit)"]).items
    }

    func programs(windowStart: String, windowEnd: String) async throws -> [Item] {
        try await page(
            "/LiveTv/Programs",
            ["MinEndDate": windowStart, "MaxStartDate": windowEnd, "SortBy": "StartDate", "Limit": "\(guideLimit)"]
        ).items
    }

    func playbackPlan(itemId: String, codecs: DeviceCodecs, choice: TrackChoice) async throws -> StreamPlan? {
        let request = playbackInfoRequest(choice: choice, codecs: codecs, kind: kind)
        let answer = try await post("/Items/\(itemId)/PlaybackInfo", query: request.query, body: request.body)
        let device = StreamDevice(id: session.deviceId, codecs: codecs, kind: kind)
        return try planStream(baseUrl: session.serverUrl, itemId: itemId, info: PlaybackInfo(emby: answer), choice: choice, device: device)
    }

    /// Emby marks the intro in the item's chapters. Jellyfin keeps it in a separate list of segments.
    /// Older Jellyfin servers have no such list, and playback goes on without a skip button.
    func introRange(_ item: Item) async throws -> ClosedRange<Int>? {
        guard isJellyfin else { return LamplightCore.introRange(item.chapters) }
        let segments = await quietly { try await self.get("/MediaSegments/\(item.id)", ["includeSegmentTypes": "Intro"]) }
        return jellyfinIntro(segments ?? JSON(nil))
    }

    func report(_ event: PlaybackEvent, _ report: PlaybackReport) async throws {
        _ = try await post("/Sessions/Playing\(event.embyPath)", body: report.embyBody)
    }

    /// The server plays the file as is when it can and converts to mp3 when it cannot.
    func audioUrl(_ track: Item) -> String {
        "\(session.serverUrl)/Audio/\(track.id)/universal?UserId=\(session.userId)&DeviceId=\(session.deviceId)&\(audioQuery)"
    }
}

/// The first intro in Jellyfin's list of segments, as a range of milliseconds.
func jellyfinIntro(_ segments: JSON) -> ClosedRange<Int>? {
    guard let intro = segments["Items"].array.first(where: { $0["Type"].string == "Intro" }) else { return nil }
    let start = (intro["StartTicks"].int ?? 0) / ticksPerMs
    let end = (intro["EndTicks"].int ?? 0) / ticksPerMs
    return end >= start ? start...end : nil
}
