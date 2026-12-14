import XCTest
@testable import LamplightCore

private let device = DeviceCodecs(video: ["h264", "hevc"], audio: ["aac", "ac3"])

final class EmbyPlaybackTests: XCTestCase {
    private func signedIn(_ kind: ServerKind) -> (EmbyServer, FakeTransport) {
        let session = Session(store: MemoryStore())
        session.signIn(Profile(userId: "u1", name: "Ada", token: "tok", serverUrl: "https://a.example", kind: kind))
        let http = FakeTransport()
        return (EmbyServer(session: session, kind: kind, http: http), http)
    }

    func testAPlanIsMadeFromTheServersAnswer() async throws {
        let (server, http) = signedIn(.emby)
        http.answers = [("/PlaybackInfo", "{\"PlaySessionId\": \"ps\", \"MediaSources\": [{\"Id\": \"src\", \"SupportsDirectPlay\": true, \"Container\": \"mp4\"}]}")]
        let plan = try await server.playbackPlan(itemId: "42", codecs: device, choice: TrackChoice(audioIndex: 2))
        XCTAssertEqual(plan?.url, "https://a.example/Videos/42/stream?static=true&MediaSourceId=src&PlaySessionId=ps")
        XCTAssertEqual(http.last.method, "POST")
        XCTAssertEqual(http.last.url, "https://a.example/Items/42/PlaybackInfo")
        XCTAssertEqual(http.last.query["AudioStreamIndex"], "2")
        XCTAssertEqual(http.last.query["UserId"], "u1")
        XCTAssertEqual(http.last.headers["Content-Type"], "application/json")
        XCTAssertEqual(http.last.headers["X-Emby-Token"], "tok")
        let body = JSON.parse(http.last.body ?? Data())
        XCTAssertEqual(body["AudioStreamIndex"].int, 2)
        XCTAssertEqual(body["DeviceProfile"]["TranscodingProfiles"].array[0]["Container"].string, "ts")
    }

    func testABuiltAddressNamesThisDeviceAndServer() async throws {
        let (server, http) = signedIn(.jellyfin)
        http.answers = [("/PlaybackInfo", "{\"MediaSources\": [{\"Id\": \"src\", \"Container\": \"mkv\"}]}")]
        let codecs = codecsFor(convert: false, container: "mkv", device: device)
        let plan = try await server.playbackPlan(itemId: "42", codecs: codecs, choice: TrackChoice())
        XCTAssertEqual(plan?.built, true)
        XCTAssertEqual(plan?.url.contains("DeviceId=\(server.session.deviceId)&VideoCodec=h264,hevc&AudioCodec=aac,ac3&SegmentContainer=mp4"), true)
        let body = JSON.parse(http.last.body ?? Data())
        XCTAssertEqual(body["DeviceProfile"]["TranscodingProfiles"].array[0]["Container"].string, "mp4")
        XCTAssertNil(http.last.query["AudioStreamIndex"])
    }

    func testEmbyReadsTheIntroFromChapters() async throws {
        let (server, http) = signedIn(.emby)
        let item = film().with {
            $0.chapters = [Chapter(startPositionTicks: 10_000_000, markerType: "IntroStart"), Chapter(startPositionTicks: 20_000_000, markerType: "IntroEnd")]
        }
        let intro = try await server.introRange(item)
        XCTAssertEqual(intro, 1000...2000)
        XCTAssertTrue(http.requests.isEmpty)
    }

    func testJellyfinReadsTheIntroFromSegments() async throws {
        let (server, http) = signedIn(.jellyfin)
        http.answers = [("/MediaSegments/m1", "{\"Items\": [{\"Type\": \"Outro\", \"StartTicks\": 1, \"EndTicks\": 2}, {\"Type\": \"Intro\", \"StartTicks\": 300000000, \"EndTicks\": 900000000}]}")]
        let intro = try await server.introRange(film())
        XCTAssertEqual(intro, 30_000...90_000)
        XCTAssertEqual(http.last.url, "https://a.example/MediaSegments/m1")
        XCTAssertEqual(http.last.query["includeSegmentTypes"], "Intro")
        http.failing = ["/MediaSegments"]
        let missing = try await server.introRange(film())
        XCTAssertNil(missing)
        XCTAssertNil(jellyfinIntro(JSON.parse("{\"Items\": [{\"Type\": \"Intro\", \"StartTicks\": 900000000, \"EndTicks\": 300000000}]}")))
        XCTAssertEqual(jellyfinIntro(JSON.parse("{\"Items\": [{\"Type\": \"Intro\", \"StartTicks\": 50000, \"EndTicks\": 50000}]}")), 5...5)
        XCTAssertEqual(jellyfinIntro(JSON.parse("{\"Items\": [{\"Type\": \"Intro\"}]}")), 0...0)
        XCTAssertNil(jellyfinIntro(JSON(nil)))
    }

    func testProgressIsReportedToItsOwnAddress() async throws {
        let (server, http) = signedIn(.emby)
        let plan = StreamPlan(itemId: "42", url: "u", isTranscode: true, mediaSourceId: "src", playSessionId: "ps")
        try await server.report(.start, PlaybackReport(plan: plan, positionMs: 0, isPaused: false))
        XCTAssertEqual(http.last.url, "https://a.example/Sessions/Playing")
        XCTAssertEqual(http.last.method, "POST")
        try await server.report(.progress, PlaybackReport(plan: plan, positionMs: 2000, isPaused: true))
        XCTAssertEqual(http.last.url, "https://a.example/Sessions/Playing/Progress")
        let body = JSON.parse(http.last.body ?? Data())
        XCTAssertEqual(body["PositionTicks"].int, 20_000_000)
        XCTAssertEqual(body["PlayMethod"].string, "Transcode")
        try await server.report(.stopped, PlaybackReport(plan: plan, positionMs: 2000, isPaused: true))
        XCTAssertEqual(http.last.url, "https://a.example/Sessions/Playing/Stopped")
    }

    func testLiveTvAndTrailersAreAskedOfTheirOwnAddresses() async throws {
        let (server, http) = signedIn(.emby)
        http.answers = [("/LocalTrailers", "[{\"Id\": \"t1\"}]")]
        _ = try await server.channels()
        XCTAssertEqual(http.last.url, "https://a.example/LiveTv/Channels")
        XCTAssertEqual(http.last.query["AddCurrentProgram"], "true")
        _ = try await server.recordings()
        XCTAssertEqual(http.last.url, "https://a.example/LiveTv/Recordings")
        XCTAssertEqual(http.last.query["Limit"], "16")
        _ = try await server.programs(windowStart: "start", windowEnd: "end")
        XCTAssertEqual(http.last.url, "https://a.example/LiveTv/Programs")
        XCTAssertEqual(http.last.query["MinEndDate"], "start")
        XCTAssertEqual(http.last.query["MaxStartDate"], "end")
        XCTAssertEqual(http.last.query["SortBy"], "StartDate")
        XCTAssertEqual(http.last.query["Limit"], "2000")
        let trailers = try await server.localTrailers(itemId: "42")
        XCTAssertEqual(trailers.map { $0.id }, ["t1"])
        XCTAssertEqual(http.last.url, "https://a.example/Users/u1/Items/42/LocalTrailers")
    }

    func testMusicPlaysThroughTheUniversalAddress() {
        let (server, _) = signedIn(.emby)
        let url = server.audioUrl(Item(id: "t1"))
        XCTAssertTrue(url.hasPrefix("https://a.example/Audio/t1/universal?UserId=u1&DeviceId=\(server.session.deviceId)&MaxStreamingBitrate=320000&Container=mp3,aac"))
        XCTAssertTrue(url.hasSuffix("&TranscodingContainer=mp3&TranscodingProtocol=http&AudioCodec=mp3"))
    }
}

final class PlexPlaybackTests: XCTestCase {
    private func meta(container: String = "mp4", video: String = "h264", audio: String = "aac", width: Int = 1920) -> PlexMeta {
        PlexMeta(json: JSON.parse("""
        {"ratingKey": "10", "duration": 6000000, "Media": [
          {"width": \(width), "container": "\(container)", "videoCodec": "\(video)", "audioCodec": "\(audio)",
           "Part": [{"key": "/file.mp4", "Stream": [
             {"id": 1, "streamType": 1}, {"id": 2, "streamType": 2, "languageTag": "ja"}, {"id": 3, "streamType": 2, "languageTag": "en"},
             {"id": 4, "streamType": 3, "codec": "mov_text", "languageTag": "es"},
             {"id": 5, "streamType": 3, "codec": "srt", "languageTag": "fr", "key": "/sub/5"},
             {"id": 6, "streamType": 3, "codec": "srt", "languageTag": "de"}]}]},
          {"width": 1280, "container": "mkv", "videoCodec": "h264", "audioCodec": "aac", "Part": [{"key": "/second.mkv"}]}]}
        """))
    }

    private func plan(_ meta: PlexMeta, _ choice: TrackChoice = TrackChoice(), _ codecs: DeviceCodecs = device) -> StreamPlan? {
        plexStreamPlan(baseUrl: "http://home", meta: meta, codecs: codecs, choice: choice, session: "sess")
    }

    func testAFileTheSystemPlaysIsPlayedAsItIs() {
        let made = plan(meta(), TrackChoice(audioIndex: 3, subtitleIndex: 4))
        XCTAssertEqual(made?.url, "http://home/file.mp4")
        XCTAssertEqual(made?.isTranscode, false)
        XCTAssertNil(made?.playSessionId)
        XCTAssertEqual(made?.itemId, "10")
        XCTAssertEqual(made?.mediaSourceId, "10")
        XCTAssertEqual(made?.audioOrdinal, 1)
        XCTAssertEqual(made?.audioLanguage, "en")
        XCTAssertEqual(made?.subtitleLanguage, "es")
        XCTAssertEqual(made?.subtitlesOff, false)
        XCTAssertEqual(made?.durationTicks, 60_000_000_000)
        XCTAssertEqual(made?.container, "mp4")
        XCTAssertEqual(plan(meta(), TrackChoice(subtitleIndex: subtitlesOff))?.subtitlesOff, true)
        XCTAssertEqual(plan(meta())?.audioOrdinal, -1)
        XCTAssertNil(plan(meta())?.audioLanguage)
    }

    func testAnythingElseIsConvertedByTheServer() {
        XCTAssertEqual(plan(meta(container: "mkv"))?.isTranscode, true)
        XCTAssertEqual(plan(meta(container: "MP4"))?.isTranscode, false)
        XCTAssertEqual(plan(meta(video: "vp9"))?.isTranscode, true)
        XCTAssertEqual(plan(meta(audio: "dca"))?.isTranscode, true)
        XCTAssertEqual(plan(meta(audio: "AC3"))?.isTranscode, false)
        XCTAssertEqual(plan(meta(audio: "dca"), TrackChoice(), DeviceCodecs(video: ["h264"], audio: ["dts"]))?.isTranscode, false)
        var ruledOut = device
        ruledOut.direct = false
        XCTAssertEqual(plan(meta(), TrackChoice(), ruledOut)?.isTranscode, true)
        XCTAssertEqual(plan(meta(), TrackChoice(), DeviceCodecs.none)?.isTranscode, true)
        XCTAssertEqual(plan(meta(container: "mkv"))?.playSessionId, "sess")
    }

    func testASubtitleThePlayerCannotShowIsBurnedIn() {
        XCTAssertEqual(plan(meta(), TrackChoice(subtitleIndex: 4))?.isTranscode, false)
        XCTAssertEqual(plan(meta(), TrackChoice(subtitleIndex: 5))?.isTranscode, true)
        XCTAssertEqual(plan(meta(), TrackChoice(subtitleIndex: 6))?.isTranscode, true)
        XCTAssertEqual(plan(meta(), TrackChoice(subtitleIndex: 99))?.isTranscode, false)
        XCTAssertEqual(plan(meta(), TrackChoice(subtitleIndex: 0))?.isTranscode, false)
    }

    func testAPictureOverTheLimitIsScaledByTheServer() {
        XCTAssertEqual(plan(meta(), TrackChoice(maxHeight: 1080))?.isTranscode, false)
        XCTAssertEqual(plan(meta(), TrackChoice(maxHeight: 720))?.isTranscode, true)
        XCTAssertEqual(plan(meta(width: 1280), TrackChoice(maxHeight: 720))?.isTranscode, false)
        XCTAssertEqual(plan(meta(width: 1281), TrackChoice(maxHeight: 720))?.isTranscode, true)
        var unknown = meta()
        unknown.media[0].width = nil
        XCTAssertEqual(plan(unknown, TrackChoice(maxHeight: 1080))?.isTranscode, true)
        XCTAssertEqual(plan(unknown)?.isTranscode, false)
    }

    func testTheConvertedAddressCarriesThePicks() {
        let plain = plan(meta(container: "mkv"))?.url ?? ""
        XCTAssertTrue(plain.hasPrefix("http://home/video/:/transcode/universal/start.m3u8?"))
        let query = plain.components(separatedBy: "?")[1].components(separatedBy: "&")
        XCTAssertEqual(query, [
            "directPlay=0", "directStream=1", "fastSeek=1", "location=lan", "maxVideoBitrate=12000", "mediaIndex=0", "partIndex=0",
            "path=%2Flibrary%2Fmetadata%2F10", "protocol=hls", "session=sess", "videoQuality=100", "videoResolution=1920x1080",
        ])
        let picked = plan(meta(container: "mkv"), TrackChoice(audioIndex: 0, subtitleIndex: 0, maxHeight: 720))?.url ?? ""
        XCTAssertTrue(picked.contains("audioStreamID=0&"))
        XCTAssertTrue(picked.contains("subtitleStreamID=0&subtitles=burn"))
        XCTAssertTrue(picked.contains("videoResolution=1280x720"))
        XCTAssertTrue(picked.contains("maxVideoBitrate=5000&"))
        XCTAssertFalse(plain.contains("audioStreamID"))
        XCTAssertFalse(plain.contains("subtitles"))
    }

    func testTheChosenVersionIsPlayed() {
        XCTAssertEqual(plan(meta(), TrackChoice(version: "1"))?.isTranscode, true)
        XCTAssertEqual(plan(meta(), TrackChoice(version: "1"))?.url.contains("mediaIndex=1"), true)
        XCTAssertEqual(plan(meta(), TrackChoice(version: "2"))?.url, "http://home/file.mp4")
        XCTAssertEqual(plan(meta(), TrackChoice(version: "-1"))?.url, "http://home/file.mp4")
        XCTAssertEqual(plan(meta(), TrackChoice(version: "x"))?.url, "http://home/file.mp4")
        XCTAssertNil(plan(PlexMeta()))
        XCTAssertNil(plan(PlexMeta(json: JSON.parse("{\"Media\": [{\"container\": \"mp4\"}]}"))))
    }

    func testProgressGoesToTheTimeline() {
        let made = StreamPlan(itemId: "10", url: "u", isTranscode: true, mediaSourceId: "10", playSessionId: "sess", durationTicks: 60_000_000_000)
        let playing = plexTimeline(.progress, PlaybackReport(plan: made, positionMs: 1500, isPaused: false))
        XCTAssertEqual(playing, [
            "identifier": "com.plexapp.plugins.library", "ratingKey": "10", "key": "/library/metadata/10",
            "state": "playing", "time": "1500", "duration": "6000000",
        ])
        XCTAssertEqual(plexTimeline(.start, PlaybackReport(plan: made, positionMs: 0, isPaused: true))["state"], "paused")
        XCTAssertEqual(plexTimeline(.stopped, PlaybackReport(plan: made, positionMs: 0, isPaused: true))["state"], "stopped")
        XCTAssertEqual(plexTimeline(.stopped, PlaybackReport(plan: made, positionMs: 0, isPaused: false))["state"], "stopped")
        let noLength = StreamPlan(itemId: "10", url: "u", isTranscode: false, mediaSourceId: "10")
        XCTAssertNil(plexTimeline(.start, PlaybackReport(plan: noLength, positionMs: 0, isPaused: false))["duration"])
    }

    func testTheServerPlansReportsAndStopsAConversion() async throws {
        let session = Session(store: MemoryStore())
        session.signIn(Profile(userId: "p1", name: "Ada", token: "tok", serverUrl: "http://home", kind: .plex))
        let http = FakeTransport()
        http.answers = [("/library/metadata/10", "{\"MediaContainer\": {\"Metadata\": [{\"ratingKey\": \"10\", \"Media\": [{\"container\": \"mkv\", \"Part\": [{\"key\": \"/f.mkv\"}]}], \"Marker\": [{\"type\": \"intro\", \"startTimeOffset\": 1000, \"endTimeOffset\": 2000}]}]}}")]
        let server = PlexServer(session: session, http: http)
        let plan = try await server.playbackPlan(itemId: "10", codecs: device, choice: TrackChoice())
        XCTAssertEqual(plan?.isTranscode, true)
        XCTAssertNotNil(plan?.playSessionId)
        let item = try await server.item(id: "10")
        let intro = try await server.introRange(item)
        XCTAssertEqual(intro, 1000...2000)
        let converted = StreamPlan(itemId: "10", url: "u", isTranscode: true, mediaSourceId: "10", playSessionId: "sess")
        try await server.report(.progress, PlaybackReport(plan: converted, positionMs: 5, isPaused: false))
        XCTAssertEqual(http.last.url, "http://home/:/timeline")
        XCTAssertEqual(http.last.query["state"], "playing")
        let count = http.requests.count
        try await server.report(.stopped, PlaybackReport(plan: converted, positionMs: 5, isPaused: false))
        XCTAssertEqual(http.requests.count, count + 2)
        XCTAssertEqual(http.last.url, "http://home/video/:/transcode/universal/stop")
        XCTAssertEqual(http.last.query, ["session": "sess"])
        let direct = StreamPlan(itemId: "10", url: "u", isTranscode: false, mediaSourceId: "10")
        try await server.report(.stopped, PlaybackReport(plan: direct, positionMs: 5, isPaused: false))
        XCTAssertEqual(http.last.url, "http://home/:/timeline")
        let none = try await server.channels()
        XCTAssertTrue(none.isEmpty)
        let recordings = try await server.recordings()
        XCTAssertTrue(recordings.isEmpty)
        let programs = try await server.programs(windowStart: "a", windowEnd: "b")
        XCTAssertTrue(programs.isEmpty)
        let trailers = try await server.localTrailers(itemId: "10")
        XCTAssertTrue(trailers.isEmpty)
        XCTAssertEqual(server.audioUrl(Item(id: "t").with { $0.mediaPath = "/music/a.mp3" }), "http://home/music/a.mp3")
        XCTAssertEqual(server.audioUrl(Item(id: "t")), "http://home")
    }
}
