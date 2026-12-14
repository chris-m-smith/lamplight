import XCTest
@testable import LamplightCore

private let device = DeviceCodecs(video: ["h264", "hevc"], audio: ["aac", "ac3", "eac3"])

final class DeviceProfileTests: XCTestCase {
    func testOnlyMp4KindsOpenDirectly() {
        XCTAssertTrue(opensDirectly("mp4"))
        XCTAssertTrue(opensDirectly("MOV"))
        XCTAssertTrue(opensDirectly("m4v"))
        XCTAssertTrue(opensDirectly("mov, mp4 ,m4a,3gp"))
        XCTAssertTrue(opensDirectly("webm,3gp"))
        XCTAssertFalse(opensDirectly("mkv"))
        XCTAssertFalse(opensDirectly("matroska,webm"))
        XCTAssertFalse(opensDirectly("avi"))
        XCTAssertTrue(opensDirectly(nil))
        XCTAssertTrue(opensDirectly(""))
        XCTAssertTrue(opensDirectly(" , "))
    }

    func testWhatTheServerIsToldDependsOnTheFile() {
        XCTAssertEqual(codecsFor(convert: false, container: "mp4", device: device), device)
        XCTAssertEqual(codecsFor(convert: false, container: "mkv", device: device), DeviceCodecs(video: device.video, audio: device.audio, direct: false))
        XCTAssertEqual(codecsFor(convert: true, container: "mp4", device: device), DeviceCodecs.none)
        XCTAssertEqual(codecsFor(convert: true, container: "mkv", device: device), DeviceCodecs.none)
        XCTAssertTrue(DeviceCodecs.none.direct)
    }

    func testAConvertedStreamCarriesOnlyWhatIsSafeUntilTheOriginalIsRuledOut() {
        var ruledOut = device
        ruledOut.direct = false
        XCTAssertEqual(streamVideoCodecs(device), "h264")
        XCTAssertEqual(streamVideoCodecs(ruledOut), "h264,hevc")
        XCTAssertEqual(streamAudioCodecs(device), "aac")
        XCTAssertEqual(streamAudioCodecs(ruledOut), "aac,ac3,eac3")
        XCTAssertEqual(streamVideoCodecs(DeviceCodecs(video: [], audio: [], direct: false)), "h264")
        XCTAssertEqual(streamAudioCodecs(DeviceCodecs(video: [], audio: ["mp3"], direct: false)), "aac,mp3")
        XCTAssertEqual(streamCodecs(["a", "b", "a"], codecs: ruledOut, have: ["a", "b"]), "a,b,a")
    }

    func testHevcGoesInMp4SegmentsNamedTheServersWay() {
        XCTAssertEqual(segmentContainer(videoCodecs: "h264", kind: .emby), "ts")
        XCTAssertEqual(segmentContainer(videoCodecs: "h264", kind: .jellyfin), "ts")
        XCTAssertEqual(segmentContainer(videoCodecs: "h264,hevc", kind: .emby), "m4s")
        XCTAssertEqual(segmentContainer(videoCodecs: "h264,hevc", kind: .jellyfin), "mp4")
    }

    func testPictureLimitsAreNamedTheServersWay() {
        XCTAssertTrue(pictureLimits(TrackChoice()).isEmpty)
        let height = pictureLimits(TrackChoice(maxHeight: 720))
        XCTAssertEqual(height.map { $0.0 }, ["Width"])
        XCTAssertEqual(height.map { $0.1 }, [1280])
        let both = pictureLimits(TrackChoice(maxHeight: 480, maxFrameRate: 24))
        XCTAssertEqual(both.map { $0.0 }, ["Width", "VideoFramerate"])
        XCTAssertEqual(both.map { $0.1 }, [853, 24])
        XCTAssertEqual(pictureLimits(TrackChoice(maxFrameRate: 30)).map { $0.0 }, ["VideoFramerate"])
    }

    private func profile(_ codecs: DeviceCodecs, _ choice: TrackChoice = TrackChoice(), _ kind: ServerKind = .emby) -> JSON {
        JSON.parse(jsonData(deviceProfile(codecs, choice: choice, kind: kind)))
    }

    func testTheProfileOffersTheOriginalFileAndAConvertedStream() {
        let json = profile(device)
        XCTAssertEqual(json["MaxStreamingBitrate"].int, 120_000_000)
        XCTAssertEqual(json["MaxStaticBitrate"].int, 120_000_000)
        XCTAssertTrue(json["CodecProfiles"].array.isEmpty)
        let direct = json["DirectPlayProfiles"].array
        XCTAssertEqual(direct.count, 1)
        XCTAssertEqual(direct[0]["Type"].string, "Video")
        XCTAssertEqual(direct[0]["Container"].string, "mp4,m4v,mov")
        XCTAssertEqual(direct[0]["VideoCodec"].string, "h264,hevc")
        XCTAssertEqual(direct[0]["AudioCodec"].string, "aac,ac3,eac3")
        let converted = json["TranscodingProfiles"].array
        XCTAssertEqual(converted.count, 1)
        XCTAssertEqual(converted[0]["Protocol"].string, "hls")
        XCTAssertEqual(converted[0]["Container"].string, "ts")
        XCTAssertEqual(converted[0]["VideoCodec"].string, "h264")
        XCTAssertEqual(converted[0]["AudioCodec"].string, "aac")
        XCTAssertEqual(converted[0]["Type"].string, "Video")
        XCTAssertEqual(converted[0]["Context"].string, "Streaming")
        XCTAssertEqual(converted[0]["MaxAudioChannels"].string, "6")
        XCTAssertEqual(converted[0]["MinSegments"].string, "1")
        XCTAssertEqual(converted[0]["BreakOnNonKeyFrames"].bool, true)
        let subtitles = json["SubtitleProfiles"].array
        XCTAssertEqual(subtitles.map { $0["Format"].string }, ["vtt", "mov_text", "tx3g"])
        XCTAssertEqual(subtitles.map { $0["Method"].string }, ["Hls", "Embed", "Embed"])
    }

    func testAFileThePlayerCannotOpenIsOfferedOnlyRepackaged() {
        let json = profile(codecsFor(convert: false, container: "mkv", device: device), TrackChoice(), .jellyfin)
        XCTAssertTrue(json["DirectPlayProfiles"].array.isEmpty)
        XCTAssertEqual(json["TranscodingProfiles"].array[0]["VideoCodec"].string, "h264,hevc")
        XCTAssertEqual(json["TranscodingProfiles"].array[0]["Container"].string, "mp4")
        XCTAssertEqual(json["TranscodingProfiles"].array[0]["AudioCodec"].string, "aac,ac3,eac3")
        XCTAssertTrue(profile(DeviceCodecs.none)["DirectPlayProfiles"].array.isEmpty)
        XCTAssertEqual(profile(DeviceCodecs(video: ["h264"], audio: []))["DirectPlayProfiles"].array.count, 1)
    }

    func testLimitsBecomeConditions() {
        let json = profile(device, TrackChoice(maxHeight: 720, maxFrameRate: 30))
        XCTAssertEqual(json["MaxStreamingBitrate"].int, 5_000_000)
        XCTAssertEqual(json["MaxStaticBitrate"].int, 5_000_000)
        let profiles = json["CodecProfiles"].array
        XCTAssertEqual(profiles.count, 1)
        XCTAssertEqual(profiles[0]["Type"].string, "Video")
        let conditions = profiles[0]["Conditions"].array
        XCTAssertEqual(conditions.map { $0["Property"].string }, ["Width", "VideoFramerate"])
        XCTAssertEqual(conditions.map { $0["Value"].string }, ["1280", "30"])
        XCTAssertEqual(conditions.map { $0["Condition"].string }, ["LessThanEqual", "LessThanEqual"])
        XCTAssertEqual(conditions.map { $0["IsRequired"].bool }, [false, false])
    }
}

final class PlaybackTests: XCTestCase {
    private func source(
        direct: Bool = true,
        transcodingUrl: String? = "/videos/1/master.m3u8?x=1",
        directUrl: String? = nil,
        allowsConversion: Bool = true
    ) -> MediaSource {
        MediaSource(
            id: "src",
            supportsDirectPlay: direct,
            supportsDirectStream: false,
            directStreamUrl: directUrl,
            transcodingUrl: transcodingUrl,
            liveStreamId: "live",
            mediaStreams: [
                MediaStream(index: 0, type: "Video", width: 1920),
                MediaStream(index: 1, type: "Audio", language: "jpn"),
                MediaStream(index: 2, type: "Audio", language: "eng"),
                MediaStream(index: 3, type: "Subtitle", language: "spa"),
            ],
            container: "mkv",
            supportsTranscoding: allowsConversion
        )
    }

    private func plan(_ source: MediaSource, _ choice: TrackChoice = TrackChoice(), _ codecs: DeviceCodecs = device, kind: ServerKind = .emby) throws -> StreamPlan? {
        let info = PlaybackInfo(mediaSources: [source], playSessionId: "ps")
        return try planStream(baseUrl: "https://a.example", itemId: "1", info: info, choice: choice, device: StreamDevice(id: "dev", codecs: codecs, kind: kind))
    }

    func testTheOriginalFileIsUsedWhenTheServerSaysItPlays() throws {
        let made = try XCTUnwrap(try plan(source()))
        XCTAssertEqual(made.url, "https://a.example/Videos/1/stream?static=true&MediaSourceId=src&PlaySessionId=ps")
        XCTAssertFalse(made.isTranscode)
        XCTAssertEqual(made.playMethod, "DirectStream")
        XCTAssertEqual(made.itemId, "1")
        XCTAssertEqual(made.mediaSourceId, "src")
        XCTAssertEqual(made.playSessionId, "ps")
        XCTAssertEqual(made.liveStreamId, "live")
        XCTAssertEqual(made.container, "mkv")
        XCTAssertFalse(made.built)
        XCTAssertFalse(made.local)
        XCTAssertEqual(made.audioOrdinal, -1)
        XCTAssertNil(made.audioLanguage)
        XCTAssertNil(made.subtitleLanguage)
        XCTAssertFalse(made.subtitlesOff)
    }

    func testTheServersOwnDirectAddressIsPreferred() throws {
        XCTAssertEqual(try plan(source(directUrl: "/videos/1/stream.mp4?Static=true"))?.url, "https://a.example/videos/1/stream.mp4?Static=true")
        XCTAssertEqual(try plan(source(directUrl: "videos/1/stream.mp4"))?.url, "https://a.example/videos/1/stream.mp4")
        XCTAssertEqual(try plan(source(directUrl: "https://cdn.example/stream.mp4"))?.url, "https://cdn.example/stream.mp4")
    }

    func testDirectStreamCountsAsPlayingTheOriginal() throws {
        var streamOnly = source(direct: false)
        XCTAssertEqual(try plan(streamOnly)?.isTranscode, true)
        streamOnly.supportsDirectStream = true
        XCTAssertEqual(try plan(streamOnly)?.isTranscode, false)
    }

    func testTheServersConvertedStreamIsUsedWhenTheOriginalIsNot() throws {
        let made = try XCTUnwrap(try plan(source(direct: false)))
        XCTAssertEqual(made.url, "https://a.example/videos/1/master.m3u8?x=1")
        XCTAssertTrue(made.isTranscode)
        XCTAssertEqual(made.playMethod, "Transcode")
        XCTAssertFalse(made.built)
    }

    func testAskingToConvertRulesTheOriginalOut() throws {
        XCTAssertEqual(try plan(source(), TrackChoice(convert: true))?.isTranscode, true)
        var ruledOut = device
        ruledOut.direct = false
        XCTAssertEqual(try plan(source(), TrackChoice(), ruledOut)?.isTranscode, true)
        XCTAssertEqual(try plan(source(), TrackChoice(), ruledOut)?.url, "https://a.example/videos/1/master.m3u8?x=1")
    }

    func testAConvertedAddressIsBuiltWhenTheServerOffersNone() throws {
        let made = try XCTUnwrap(try plan(source(transcodingUrl: nil), TrackChoice(convert: true), DeviceCodecs.none))
        XCTAssertEqual(
            made.url,
            "https://a.example/Videos/1/master.m3u8?MediaSourceId=src&PlaySessionId=ps&DeviceId=dev&VideoCodec=h264&AudioCodec=aac"
                + "&SegmentContainer=ts&MaxAudioChannels=6&VideoBitRate=119808000&AudioBitRate=192000"
        )
        XCTAssertTrue(made.built)
        XCTAssertTrue(made.isTranscode)
    }

    func testABuiltAddressCarriesThePicksAndCopiesWhatTheDevicePlays() throws {
        var ruledOut = device
        ruledOut.direct = false
        let choice = TrackChoice(audioIndex: 2, subtitleIndex: 3, maxHeight: 720)
        let made = try XCTUnwrap(try plan(source(transcodingUrl: nil), choice, ruledOut, kind: .jellyfin))
        XCTAssertTrue(made.url.contains("VideoCodec=h264,hevc&AudioCodec=aac,ac3,eac3&SegmentContainer=mp4"))
        XCTAssertTrue(made.url.hasSuffix("&VideoBitRate=4808000&AudioBitRate=192000&MaxWidth=1280&AudioStreamIndex=2&SubtitleStreamIndex=3&SubtitleMethod=Encode"))
        XCTAssertEqual(made.audioOrdinal, 1)
        XCTAssertEqual(made.audioLanguage, "eng")
        XCTAssertEqual(made.subtitleLanguage, "spa")
        let first = try XCTUnwrap(try plan(source(transcodingUrl: nil), TrackChoice(audioIndex: 0, subtitleIndex: 0), ruledOut))
        XCTAssertTrue(first.url.contains("SegmentContainer=m4s"))
        XCTAssertTrue(first.url.hasSuffix("&AudioBitRate=192000&AudioStreamIndex=0&SubtitleStreamIndex=0&SubtitleMethod=Encode"))
    }

    func testNothingPlayableGivesNoPlan() throws {
        XCTAssertNil(try plan(source(direct: false, transcodingUrl: nil)))
        XCTAssertNil(try planStream(baseUrl: "b", itemId: "1", info: PlaybackInfo()))
    }

    func testTheChosenVersionIsPlanned() throws {
        var second = source(direct: false, transcodingUrl: "/second.m3u8")
        second.id = "b"
        let info = PlaybackInfo(mediaSources: [source(), second], playSessionId: nil)
        XCTAssertEqual(try planStream(baseUrl: "https://a.example", itemId: "1", info: info, choice: TrackChoice(version: "b"))?.mediaSourceId, "b")
        XCTAssertEqual(try planStream(baseUrl: "https://a.example", itemId: "1", info: info, choice: TrackChoice(version: "zz"))?.mediaSourceId, "src")
        let direct = try planStream(baseUrl: "https://a.example", itemId: "1", info: info, device: StreamDevice(codecs: device))
        XCTAssertEqual(direct?.url, "https://a.example/Videos/1/stream?static=true&MediaSourceId=src&PlaySessionId=")
    }

    func testSubtitlesOffIsCarriedToThePlayer() throws {
        XCTAssertEqual(try plan(source(), TrackChoice(subtitleIndex: subtitlesOff))?.subtitlesOff, true)
        XCTAssertNil(try plan(source(), TrackChoice(subtitleIndex: subtitlesOff))?.subtitleLanguage)
    }

    func testAServerThatWillNotConvertSaysSo() {
        let refusing = source(direct: false, transcodingUrl: nil, allowsConversion: false)
        XCTAssertThrowsError(try plan(refusing, TrackChoice(convert: true))) { error in
            XCTAssertEqual(
                friendlyMessage(error),
                "This title has to be converted to play on this device, and the server does not allow that for your account. The server's owner can turn it on for your user. File type: mkv."
            )
        }
        XCTAssertNil(conversionRefusal(refusing, converts: false))
        XCTAssertNil(conversionRefusal(source(transcodingUrl: nil), converts: true))
        XCTAssertNil(conversionRefusal(source(allowsConversion: false), converts: true))
        var unnamed = refusing
        unnamed.container = nil
        XCTAssertEqual(conversionRefusal(unnamed, converts: true)?.hasSuffix("for your user."), true)
    }

    func testAFailedStreamIsConvertedOnceAndThenExplained() throws {
        let original = try XCTUnwrap(try plan(source()))
        XCTAssertTrue(triesConversion(original, choice: TrackChoice()))
        XCTAssertFalse(triesConversion(original, choice: TrackChoice(convert: true)))
        XCTAssertFalse(triesConversion(localPlan(id: "c", url: "http://x"), choice: TrackChoice()))
        XCTAssertEqual(
            playbackNotice(problem: "It broke.", plan: original, choice: TrackChoice()),
            "This did not play on this device as it is. Asking the server to convert it."
        )
        XCTAssertEqual(playbackNotice(problem: "It broke.", plan: original, choice: TrackChoice(convert: true)), "It broke. File type: mkv.")
        XCTAssertEqual(playbackNotice(problem: "", plan: localPlan(id: "c", url: "u"), choice: TrackChoice()), "")
        var built = original
        built.built = true
        XCTAssertEqual(streamDetail(built), "File type: mkv. The server offered no converted stream, so Lamplight asked for one by address.")
        XCTAssertEqual(streamDetail(localPlan(id: "c", url: "u")), "")
    }

    func testAProblemIsSaidInASentence() {
        XCTAssertEqual(playbackProblem(codeName: "decode", status: nil, local: false), "Playback failed: decode")
        XCTAssertEqual(playbackProblem(codeName: "decode", status: 404, local: false), "The server answered with error 404 when asked for the stream.")
        XCTAssertEqual(
            playbackProblem(codeName: "decode", status: 403, local: true),
            "This channel's address answered with error 403. Free channels often go offline, or only play in their own country."
        )
    }

    func testAPlaylistChannelIsJustAnAddress() {
        let made = localPlan(id: "c", url: "http://tv/1.m3u8", headers: ["User-Agent": "x"])
        XCTAssertTrue(made.local)
        XCTAssertFalse(made.isTranscode)
        XCTAssertEqual(made.url, "http://tv/1.m3u8")
        XCTAssertEqual(made.headers, ["User-Agent": "x"])
        XCTAssertEqual(made.mediaSourceId, "")
        XCTAssertEqual(localPlan(id: "c", url: "u").headers, [:])
    }

    func testAMoveStaysInsideTheTitle() {
        XCTAssertEqual(seekTarget(positionMs: 5000, durationMs: 60_000, moveMs: 10_000), 15_000)
        XCTAssertEqual(seekTarget(positionMs: 5000, durationMs: 60_000, moveMs: -10_000), 0)
        XCTAssertEqual(seekTarget(positionMs: 55_000, durationMs: 60_000, moveMs: 10_000), 60_000)
        XCTAssertEqual(seekTarget(positionMs: 55_000, durationMs: 0, moveMs: 10_000), 65_000)
        XCTAssertEqual(seekTarget(positionMs: 0, durationMs: 1, moveMs: 5), 1)
    }

    func testTheClockSaysWhenTheTitleEnds() {
        let zone = TimeZone(identifier: "UTC") ?? .current
        let locale = Locale(identifier: "en_US")
        let now = Date(timeIntervalSince1970: 22 * 3600 + 47 * 60)
        XCTAssertEqual(clockText(now, zone: zone, locale: locale).replacingOccurrences(of: "\u{202F}", with: " "), "10:47 PM")
        let clock = playbackClock(now: now, positionMs: 0, durationMs: 65 * 60_000, zone: zone, locale: locale)
        XCTAssertEqual(clock.replacingOccurrences(of: "\u{202F}", with: " "), "10:47 PM     Ends 11:52 PM")
        let live = playbackClock(now: now, positionMs: 0, durationMs: 0, zone: zone, locale: locale)
        XCTAssertEqual(live.replacingOccurrences(of: "\u{202F}", with: " "), "10:47 PM")
        XCTAssertNil(endsAt(now: now, positionMs: 0, durationMs: 0))
        XCTAssertNil(endsAt(now: now, positionMs: 0, durationMs: -1))
        XCTAssertNil(endsAt(now: now, positionMs: 11, durationMs: 10))
        XCTAssertEqual(endsAt(now: now, positionMs: 10, durationMs: 10), now)
        XCTAssertEqual(endsAt(now: now, positionMs: 1000, durationMs: 3000), now.addingTimeInterval(2))
    }

    func testThePositionReadsAgainstTheLength() {
        XCTAssertEqual(positionText(positionMs: 2_530_000, durationMs: 9_300_000), "0:42:10 / 2:35:00")
        XCTAssertEqual(positionText(positionMs: 2_530_000, durationMs: 0), "0:42:10")
        XCTAssertEqual(positionText(positionMs: -5, durationMs: 1000), "0:00:00 / 0:00:01")
    }

    func testTheIntroIsReadFromItsMarkers() {
        let chapters = [
            Chapter(startPositionTicks: 0, markerType: nil),
            Chapter(startPositionTicks: 300_000_000, markerType: "IntroStart"),
            Chapter(startPositionTicks: 100_000_000, markerType: "IntroEnd"),
            Chapter(startPositionTicks: 900_000_000, markerType: "IntroEnd"),
        ]
        XCTAssertEqual(introRange(chapters), 30_000...90_000)
        XCTAssertNil(introRange([Chapter(startPositionTicks: 5, markerType: "IntroStart")]))
        XCTAssertNil(introRange([Chapter(startPositionTicks: 5, markerType: "IntroEnd")]))
        XCTAssertNil(introRange([Chapter(startPositionTicks: 5, markerType: "IntroStart"), Chapter(startPositionTicks: 5, markerType: "IntroEnd")]))
        XCTAssertNil(introRange([]))
    }

    func testAReportSaysWhereAndHow() throws {
        var made = try XCTUnwrap(try plan(source()))
        made.durationTicks = 900
        let report = PlaybackReport(plan: made, positionMs: 1500, isPaused: true)
        XCTAssertEqual(report.positionTicks, 15_000_000)
        let body = JSON.parse(jsonData(report.embyBody))
        XCTAssertEqual(body["ItemId"].string, "1")
        XCTAssertEqual(body["MediaSourceId"].string, "src")
        XCTAssertEqual(body["PlaySessionId"].string, "ps")
        XCTAssertEqual(body["PositionTicks"].int, 15_000_000)
        XCTAssertEqual(body["IsPaused"].bool, true)
        XCTAssertEqual(body["PlayMethod"].string, "DirectStream")
        XCTAssertEqual(body["LiveStreamId"].string, "live")
        XCTAssertEqual(body["RunTimeTicks"].int, 900)
        XCTAssertEqual(body["CanSeek"].bool, true)
        let bare = JSON.parse(jsonData(PlaybackReport(plan: localPlan(id: "c", url: "u"), positionMs: 0, isPaused: false).embyBody))
        XCTAssertFalse(bare["PlaySessionId"].exists)
        XCTAssertFalse(bare["LiveStreamId"].exists)
        XCTAssertFalse(bare["RunTimeTicks"].exists)
        XCTAssertEqual(bare["IsPaused"].bool, false)
        XCTAssertEqual([PlaybackEvent.start, .progress, .stopped].map { $0.embyPath }, ["", "/Progress", "/Stopped"])
    }

    func testTheServerIsAskedWithThePicks() {
        let plain = playbackInfoRequest(choice: TrackChoice(), codecs: device, kind: .emby)
        XCTAssertEqual(plain.query, ["IsPlayback": "true", "AutoOpenLiveStream": "true", "MaxStreamingBitrate": "120000000"])
        let plainBody = JSON.parse(jsonData(plain.body))
        XCTAssertTrue(plainBody["DeviceProfile"].exists)
        XCTAssertFalse(plainBody["AudioStreamIndex"].exists)
        XCTAssertFalse(plainBody["SubtitleStreamIndex"].exists)
        XCTAssertFalse(plainBody["MediaSourceId"].exists)
        let picked = playbackInfoRequest(choice: TrackChoice(audioIndex: 0, subtitleIndex: 0, version: "b", maxHeight: 480), codecs: device, kind: .jellyfin)
        XCTAssertEqual(picked.query["AudioStreamIndex"], "0")
        XCTAssertEqual(picked.query["SubtitleStreamIndex"], "0")
        XCTAssertEqual(picked.query["MediaSourceId"], "b")
        XCTAssertEqual(picked.query["MaxStreamingBitrate"], "2000000")
        let pickedBody = JSON.parse(jsonData(picked.body))
        XCTAssertEqual(pickedBody["AudioStreamIndex"].int, 0)
        XCTAssertEqual(pickedBody["SubtitleStreamIndex"].int, 0)
        XCTAssertEqual(pickedBody["MediaSourceId"].string, "b")
        XCTAssertEqual(pickedBody["DeviceProfile"]["MaxStreamingBitrate"].int, 2_000_000)
        let off = playbackInfoRequest(choice: TrackChoice(audioIndex: 4, subtitleIndex: subtitlesOff), codecs: device, kind: .emby)
        XCTAssertEqual(off.query["SubtitleStreamIndex"], "-1")
        XCTAssertEqual(off.query["AudioStreamIndex"], "4")
        XCTAssertEqual(JSON.parse(jsonData(off.body))["SubtitleStreamIndex"].int, -1)
    }
}

final class PlayerLogicTests: XCTestCase {
    func testEveryPictureFitHasALabelAndAZoom() {
        XCTAssertEqual(PictureFit.allCases.map { $0.zoom }, [1, 1, 1, 1.15, 1.33, 1.5])
        XCTAssertEqual(PictureFit.allCases.map { $0.label }, [
            "Original", "Fill the screen, cropping the edges", "Stretch to the screen", "Zoom 115%", "Zoom 133%", "Zoom 150%",
        ])
    }

    func testSkipIntroIsOfferedOnlyDuringTheIntro() {
        XCTAssertTrue(introOffered(30_000...90_000, positionMs: 30_000, optionsOpen: false))
        XCTAssertTrue(introOffered(30_000...90_000, positionMs: 90_000, optionsOpen: false))
        XCTAssertFalse(introOffered(30_000...90_000, positionMs: 29_999, optionsOpen: false))
        XCTAssertFalse(introOffered(30_000...90_000, positionMs: 90_001, optionsOpen: false))
        XCTAssertFalse(introOffered(30_000...90_000, positionMs: 40_000, optionsOpen: true))
        XCTAssertFalse(introOffered(nil, positionMs: 40_000, optionsOpen: false))
    }

    func testTheSummarySaysWhereTheStreamComesFrom() {
        let direct = StreamPlan(itemId: "1", url: "u", isTranscode: false, mediaSourceId: "s", container: "mp4")
        XCTAssertEqual(streamSource(direct), "Original file, mp4")
        XCTAssertEqual(streamSource(StreamPlan(itemId: "1", url: "u", isTranscode: false, mediaSourceId: "s")), "Original file")
        XCTAssertEqual(streamSource(StreamPlan(itemId: "1", url: "u", isTranscode: true, mediaSourceId: "s", container: "mkv")), "Converted by the server")
        XCTAssertEqual(streamSource(localPlan(id: "c", url: "u")), "Playlist channel")
        XCTAssertEqual(streamSummary(direct, width: 1920, height: 1080), "Original file, mp4     1920x1080")
        XCTAssertEqual(streamSummary(direct, width: 0, height: 1080), "Original file, mp4     no video playing")
        XCTAssertEqual(streamSummary(direct, width: 1920, height: 0), "Original file, mp4     no video playing")
        XCTAssertEqual(streamSummary(direct, width: 1, height: 1), "Original file, mp4     1x1")
    }

    func testLimitsAreOfferedAfterOriginal() {
        let choices = limitChoices(heightLimits, unit: "p")
        XCTAssertEqual(choices.map { $0.0 }, ["Original", "1080p", "720p", "480p"])
        XCTAssertEqual(choices.map { $0.1 }, [0, 1080, 720, 480])
        XCTAssertEqual(limitChoices(frameRateLimits, unit: " fps").map { $0.0 }, ["Original", "30 fps", "24 fps"])
    }

    func testTheVersionInEffectIsTheFirstUnlessOneWasPicked() {
        let item = film().with { $0.mediaSources = [MediaSource(id: "a"), MediaSource(id: "b")] }
        XCTAssertEqual(versionOf(item, choice: TrackChoice()), "a")
        XCTAssertEqual(versionOf(item, choice: TrackChoice(version: "b")), "b")
        XCTAssertEqual(versionOf(film(), choice: TrackChoice()), "")
        let kept = choosing(version: "b", from: TrackChoice(audioIndex: 2, subtitleIndex: 3, version: "a", convert: true, maxHeight: 720, maxFrameRate: 24))
        XCTAssertEqual(kept, TrackChoice(version: "b", maxHeight: 720, maxFrameRate: 24))
    }

    func testButtonsSayWhatTheyWillDo() {
        XCTAssertEqual(playLabel(resumeTicks: 0), "Play")
        XCTAssertEqual(playLabel(resumeTicks: 38_490_000_000), "Resume from 1:04:09")
        XCTAssertEqual(nextUpLabel(episode()), "Play  S2E5  The Crossing")
        XCTAssertEqual(nextUpLabel(Item(id: "x")), "Play")
        XCTAssertEqual(buttonSeekMs, 10_000)
        XCTAssertEqual(countdownSeconds, 10)
        XCTAssertEqual(progressIntervalSeconds, 10)
    }

    func testChannelsStepAroundTheList() {
        let lineup = ["a", "b", "c"]
        XCTAssertEqual(neighbourChannel(lineup, current: "a", step: 1), "b")
        XCTAssertEqual(neighbourChannel(lineup, current: "c", step: 1), "a")
        XCTAssertEqual(neighbourChannel(lineup, current: "a", step: -1), "c")
        XCTAssertEqual(neighbourChannel(lineup, current: "b", step: -1), "a")
        XCTAssertNil(neighbourChannel(lineup, current: "z", step: 1))
        XCTAssertNil(neighbourChannel(["a"], current: "a", step: 1))
        XCTAssertEqual(neighbourChannel(["a", "b"], current: "a", step: 1), "b")
        XCTAssertNil(neighbourChannel([], current: "a", step: 1))
    }

    func testAnAudioTrackIsFoundByPlaceThenByLanguage() {
        XCTAssertEqual(trackToSelect(languages: ["ja", "en"], ordinal: 1, wanted: nil), 1)
        XCTAssertEqual(trackToSelect(languages: ["ja", "en"], ordinal: 0, wanted: "en"), 0)
        XCTAssertEqual(trackToSelect(languages: ["ja", "en"], ordinal: -1, wanted: "eng"), 1)
        XCTAssertEqual(trackToSelect(languages: ["ja", "en-US"], ordinal: 2, wanted: "EN"), 1)
        XCTAssertNil(trackToSelect(languages: ["ja", "en"], ordinal: -1, wanted: nil))
        XCTAssertNil(trackToSelect(languages: ["ja", "en"], ordinal: -1, wanted: ""))
        XCTAssertNil(trackToSelect(languages: ["ja", "en"], ordinal: -1, wanted: "fr"))
        XCTAssertNil(trackToSelect(languages: ["en"], ordinal: 0, wanted: "en"))
        XCTAssertNil(trackToSelect(languages: [nil, nil], ordinal: -1, wanted: "en"))
        XCTAssertNil(trackToSelect(languages: [], ordinal: 0, wanted: "en"))
    }

    func testASubtitleTrackIsFoundByLanguage() {
        XCTAssertEqual(subtitleToSelect(languages: ["spa"], wanted: "es"), 0)
        XCTAssertEqual(subtitleToSelect(languages: ["en", "xx"], wanted: "xx"), 1)
        XCTAssertNil(subtitleToSelect(languages: ["en"], wanted: nil))
        XCTAssertNil(subtitleToSelect(languages: ["en"], wanted: ""))
        XCTAssertNil(subtitleToSelect(languages: [nil, ""], wanted: "en"))
        XCTAssertFalse(sameLanguage("", ""))
        XCTAssertTrue(sameLanguage("fre", "fra"))
    }
}
