import XCTest
@testable import LamplightCore

func episode(_ id: String = "e1", series: String? = "Northbound", season: Int? = 2, number: Int? = 5) -> Item {
    Item(id: id, name: "The Crossing", type: "Episode").with {
        $0.seriesName = series
        $0.seriesId = "s1"
        $0.parentIndexNumber = season
        $0.indexNumber = number
    }
}

func film(_ id: String = "m1", name: String = "Harbor Lights", year: Int? = 2019) -> Item {
    Item(id: id, name: name, type: "Movie").with { $0.productionYear = year }
}

final class ModelsTests: XCTestCase {
    func testAnEpisodeIsTitledByItsSeriesAndCode() {
        XCTAssertEqual(episode().title, "Northbound S2E5")
        XCTAssertEqual(episode(season: nil).title, "Northbound S1E5")
        XCTAssertEqual(episode(series: nil, number: nil).title, "The Crossing")
        XCTAssertEqual(episode(series: nil).title, "S2E5")
        XCTAssertEqual(film().title, "Harbor Lights")
    }

    func testOnlyAnEpisodeHasASeriesOfItsOwn() {
        XCTAssertTrue(episode().isEpisode)
        XCTAssertFalse(film().isEpisode)
        XCTAssertEqual(episode().ownSeriesId, "s1")
        XCTAssertNil(film().with { $0.seriesId = "s9" }.ownSeriesId)
        XCTAssertEqual(episode().similarSource, "s1")
        XCTAssertEqual(film().similarSource, "m1")
        XCTAssertNil(film().episodeCode)
    }

    func testFactsJoinWhatIsKnown() {
        let item = film().with {
            $0.officialRating = "PG"
            $0.runTimeTicks = 67_200_000_000
        }
        XCTAssertEqual(item.facts, "2019     PG     1 h 52 min")
        XCTAssertEqual(film(year: nil).facts, "")
        XCTAssertEqual(film().facts, "2019")
    }

    func testTimeLeftCountsDownOnceStarted() {
        let fresh = film().with { $0.runTimeTicks = 36_000_000_000 }
        XCTAssertEqual(fresh.timeLeft, "1 h 0 min")
        let started = fresh.with { $0.userData = UserData(playbackPositionTicks: 24_000_000_000) }
        XCTAssertEqual(started.timeLeft, "20 min left")
        XCTAssertEqual(film().timeLeft, "")
        XCTAssertEqual(started.resumeTicks, 24_000_000_000)
        XCTAssertEqual(fresh.resumeTicks, 0)
    }

    func testProgressRunsFromNoneToAll() {
        let fresh = film().with { $0.runTimeTicks = 100 }
        XCTAssertEqual(fresh.progress, 0)
        XCTAssertEqual(fresh.with { $0.userData = UserData(playbackPositionTicks: 25) }.progress, 0.25)
        XCTAssertEqual(fresh.with { $0.userData = UserData(playbackPositionTicks: 250) }.progress, 1)
        XCTAssertEqual(fresh.with { $0.userData = UserData(playbackPositionTicks: -5) }.progress, 0)
        XCTAssertEqual(film().with { $0.userData = UserData(playbackPositionTicks: 25) }.progress, 0)
        let noLength = film().with {
            $0.runTimeTicks = 0
            $0.userData = UserData(playbackPositionTicks: 25)
        }
        XCTAssertEqual(noLength.progress, 0)
    }

    func testQualityIsNamedByWidth() {
        XCTAssertEqual(qualityName(3840), "4K")
        XCTAssertEqual(qualityName(3800), "4K")
        XCTAssertEqual(qualityName(3799), "1080p")
        XCTAssertEqual(qualityName(1900), "1080p")
        XCTAssertEqual(qualityName(1899), "720p")
        XCTAssertEqual(qualityName(1260), "720p")
        XCTAssertEqual(qualityName(1259), "SD")
        XCTAssertEqual(qualityName(1), "SD")
        XCTAssertNil(qualityName(0))
    }

    func testAVersionIsCalledByItsQualityAndItsOwnName() {
        let video = MediaStream(type: "Video", width: 3840)
        XCTAssertEqual(MediaSource(id: "a", name: "Remux", mediaStreams: [video]).label, "4K  Remux")
        XCTAssertEqual(MediaSource(id: "a", name: "4K", mediaStreams: [video]).label, "4K")
        XCTAssertEqual(MediaSource(id: "a", mediaStreams: [video]).label, "4K")
        XCTAssertEqual(MediaSource(id: "a", name: "Remux").label, "Remux")
        XCTAssertEqual(MediaSource(id: "a").label, "Version")
        let audioFirst = [MediaStream(type: "Audio", width: 5000), MediaStream(type: "Video", width: 1920)]
        XCTAssertEqual(MediaSource(id: "a", mediaStreams: audioFirst).label, "1080p")
    }

    func testAStreamIsCalledByTheBestNameItHas() {
        XCTAssertEqual(MediaStream(index: 2, language: "eng", displayTitle: "English 5.1").label, "English 5.1")
        XCTAssertEqual(MediaStream(index: 2, language: "eng").label, "eng")
        XCTAssertEqual(MediaStream(index: 2).label, "Track 2")
    }

    func testALimitGetsABitrateThatSuitsIt() {
        XCTAssertEqual(bitrateFor(0), 120_000_000)
        XCTAssertEqual(bitrateFor(1), 2_000_000)
        XCTAssertEqual(bitrateFor(480), 2_000_000)
        XCTAssertEqual(bitrateFor(481), 5_000_000)
        XCTAssertEqual(bitrateFor(720), 5_000_000)
        XCTAssertEqual(bitrateFor(1080), 12_000_000)
        XCTAssertEqual(bitrateFor(1081), 120_000_000)
        XCTAssertEqual(bitrateFor(-1), 120_000_000)
    }

    func testAHeightLimitIsAppliedAsAWidth() {
        XCTAssertEqual(TrackChoice(maxHeight: 720).maxWidth, 1280)
        XCTAssertEqual(TrackChoice().maxWidth, 0)
        XCTAssertEqual(TrackChoice().audioIndex, -1)
        XCTAssertEqual(TrackChoice().subtitleIndex, -1)
        XCTAssertEqual(subtitlesOff, -2)
    }

    func testAChannelCarriesItsCurrentProgram() {
        let channel = Item(id: "c1").with { $0.programs = [Item(id: "p1", name: "News")] }
        XCTAssertEqual(channel.currentProgram?.name, "News")
        XCTAssertNil(Item(id: "c2").currentProgram)
    }
}

final class EmbyMappingTests: XCTestCase {
    func testAnItemIsReadFromPascalCase() {
        let item = Item(emby: JSON.parse("""
        {"Id": "42", "Name": "The Crossing", "Type": "Episode", "IsFolder": false, "Overview": "A river.",
         "SeriesName": "Northbound", "SeriesId": "7", "SeasonId": "8", "IndexNumber": 5, "ParentIndexNumber": 2,
         "ProductionYear": 2021, "OfficialRating": "TV-14", "RunTimeTicks": 26400000000,
         "BackdropImageTags": ["abc"], "ParentBackdropItemId": "7",
         "UserData": {"PlaybackPositionTicks": 600, "Played": true, "IsFavorite": true},
         "MediaStreams": [{"Index": 1, "Type": "Audio", "Language": "eng", "DisplayTitle": "English", "Codec": "aac"}],
         "MediaSources": [{"Id": "src", "Name": "Main", "Container": "mkv", "SupportsDirectPlay": true,
                           "SupportsDirectStream": true, "SupportsTranscoding": false, "TranscodingUrl": "/t",
                           "DirectStreamUrl": "/d", "LiveStreamId": "live",
                           "MediaStreams": [{"Index": 0, "Type": "Video", "Width": 1920, "Height": 1080}]}],
         "Chapters": [{"StartPositionTicks": 100, "MarkerType": "IntroStart"}],
         "LocalTrailerCount": 1, "RemoteTrailers": [{"Url": "https://example.com/t", "Name": "Trailer"}]}
        """))
        XCTAssertEqual(item.id, "42")
        XCTAssertEqual(item.title, "Northbound S2E5")
        XCTAssertEqual(item.overview, "A river.")
        XCTAssertEqual(item.seasonId, "8")
        XCTAssertEqual(item.productionYear, 2021)
        XCTAssertEqual(item.officialRating, "TV-14")
        XCTAssertEqual(item.runTimeTicks, 26_400_000_000)
        XCTAssertEqual(item.backdropImageTags, ["abc"])
        XCTAssertEqual(item.parentBackdropItemId, "7")
        XCTAssertEqual(item.userData, UserData(playbackPositionTicks: 600, played: true, isFavorite: true))
        XCTAssertEqual(item.mediaStreams, [MediaStream(index: 1, type: "Audio", language: "eng", displayTitle: "English", codec: "aac")])
        XCTAssertEqual(item.chapters, [Chapter(startPositionTicks: 100, markerType: "IntroStart")])
        XCTAssertEqual(item.localTrailerCount, 1)
        XCTAssertEqual(item.remoteTrailers, [RemoteTrailer(url: "https://example.com/t", name: "Trailer")])
        let source = item.mediaSources[0]
        XCTAssertEqual(source.id, "src")
        XCTAssertEqual(source.container, "mkv")
        XCTAssertTrue(source.supportsDirectPlay)
        XCTAssertTrue(source.supportsDirectStream)
        XCTAssertFalse(source.supportsTranscoding)
        XCTAssertEqual(source.transcodingUrl, "/t")
        XCTAssertEqual(source.directStreamUrl, "/d")
        XCTAssertEqual(source.liveStreamId, "live")
        XCTAssertEqual(source.mediaStreams[0].width, 1920)
        XCTAssertEqual(source.mediaStreams[0].height, 1080)
    }

    func testMissingFieldsTakeTheirDefaults() {
        let item = Item(emby: JSON.parse("{\"Id\": \"1\"}"))
        XCTAssertEqual(item, Item(id: "1"))
        XCTAssertNil(item.userData)
        XCTAssertTrue(item.programs.isEmpty)
        let source = MediaSource(emby: JSON.parse("{\"Id\": \"s\"}"))
        XCTAssertTrue(source.supportsTranscoding)
        XCTAssertFalse(source.supportsDirectPlay)
        XCTAssertEqual(MediaStream(emby: JSON.parse("{}")).index, -1)
        XCTAssertEqual(UserData(emby: JSON.parse("{}")), UserData())
    }

    func testAChannelBringsItsProgramAndALibraryItsKind() {
        let channel = Item(emby: JSON.parse("""
        {"Id": "c", "Type": "TvChannel", "ChannelNumber": "5", "CurrentProgram": {"Id": "p", "Name": "News",
         "StartDate": "2026-01-01T10:00:00Z", "EndDate": "2026-01-01T11:00:00Z", "ChannelId": "c"}}
        """))
        XCTAssertEqual(channel.channelNumber, "5")
        XCTAssertEqual(channel.currentProgram?.name, "News")
        XCTAssertEqual(channel.currentProgram?.startDate, "2026-01-01T10:00:00Z")
        XCTAssertEqual(channel.currentProgram?.endDate, "2026-01-01T11:00:00Z")
        XCTAssertEqual(channel.currentProgram?.channelId, "c")
        let library = Item(emby: JSON.parse("{\"Id\": \"l\", \"CollectionType\": \"music\", \"IsFolder\": true}"))
        XCTAssertEqual(library.collectionType, "music")
        XCTAssertTrue(library.isFolder)
        let track = Item(emby: JSON.parse("{\"Id\": \"t\", \"AlbumArtist\": \"Low Tide\", \"AlbumId\": \"a\"}"))
        XCTAssertEqual(track.albumArtist, "Low Tide")
        XCTAssertEqual(track.albumId, "a")
    }

    func testAPageIsReadWithItsTotalOrFromABareList() {
        let page = ItemsPage(emby: JSON.parse("{\"Items\": [{\"Id\": \"1\"}, {\"Id\": \"2\"}], \"TotalRecordCount\": 90}"))
        XCTAssertEqual(page.items.map { $0.id }, ["1", "2"])
        XCTAssertEqual(page.totalRecordCount, 90)
        let bare = ItemsPage(emby: JSON.parse("[{\"Id\": \"3\"}]"))
        XCTAssertEqual(bare.items.map { $0.id }, ["3"])
        XCTAssertEqual(bare.totalRecordCount, 1)
        XCTAssertEqual(ItemsPage(emby: JSON.parse("{\"Items\": []}")).totalRecordCount, 0)
    }

    func testSuggestionsBecomeTitledRows() {
        let shelves = embyShelves(JSON.parse("""
        [{"BaselineItemName": "Northbound", "RecommendationType": "SimilarToRecentlyPlayed", "Items": [{"Id": "1"}]},
         {"BaselineItemName": "Ada Vale", "RecommendationType": "HasDirectorFromRecentlyPlayed", "Items": [{"Id": "2"}]},
         {"RecommendationType": "SimilarToLikedItem", "Items": [{"Id": "3"}]},
         {"BaselineItemName": "Empty", "RecommendationType": "SimilarToLikedItem", "Items": []}]
        """))
        XCTAssertEqual(shelves.map { $0.title }, ["Because you watched Northbound", "Related to Ada Vale", "Recommended"])
        XCTAssertEqual(shelves.map { $0.items.count }, [1, 1, 1])
    }
}
