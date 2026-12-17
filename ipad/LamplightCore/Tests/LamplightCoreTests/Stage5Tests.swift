import XCTest
@testable import LamplightCore

final class FactsTests: XCTestCase {
    func testADayIsWrittenAsPeopleWriteIt() {
        XCTAssertEqual(formatDay("2021-03-05T00:00:00Z"), "Mar 5, 2021")
        XCTAssertEqual(formatDay("2021-12-31"), "Dec 31, 2021")
        XCTAssertEqual(formatDay("2021-01-01"), "Jan 1, 2021")
        for odd in [nil, "", "soon", "2021-05", "2021-13-01", "2021-00-10", "2021-05-00", "2021-05-32", "2021-xx-05"] {
            XCTAssertNil(formatDay(odd), odd ?? "nil")
        }
    }

    func testASeriesGivesTheYearsItRan() {
        XCTAssertNil(seriesYears(first: nil, status: "Ended", endDate: "2019-05-19"))
        XCTAssertEqual(seriesYears(first: 2011, status: "Ended", endDate: "2019-05-19T00:00:00Z"), "2011 to 2019")
        XCTAssertEqual(seriesYears(first: 2011, status: "Canceled", endDate: "2011-12-01"), "2011")
        XCTAssertEqual(seriesYears(first: 2011, status: "Ended", endDate: "2010-01-01"), "2011")
        XCTAssertEqual(seriesYears(first: 2011, status: "Ended", endDate: nil), "2011")
        XCTAssertEqual(seriesYears(first: 2011, status: "Continuing", endDate: nil), "2011 to present")
        XCTAssertEqual(seriesYears(first: 2011, status: "Returning Series", endDate: "2020-01-01"), "2011 to present")
        XCTAssertEqual(seriesYears(first: 2011, status: nil, endDate: "2019-01-01"), "2011")
    }

    func testFactsSayWhenATitleCameOutAndHowItScored() {
        let series = Item(id: "s", name: "Northbound", type: "Series").with {
            $0.productionYear = 2011
            $0.status = "Ended"
            $0.endDate = "2019-05-19T00:00:00Z"
            $0.officialRating = "TV-MA"
            $0.communityRating = 9.26
            $0.genres = ["Drama", "Fantasy", "Adventure", "Action"]
            $0.studios = ["HBO", "Other"]
        }
        XCTAssertEqual(series.facts, "2011 to 2019     TV-MA     ★ 9.3     Drama, Fantasy, Adventure     HBO")
        let movie = film().with {
            $0.premiereDate = "2021-03-05T00:00:00Z"
            $0.runTimeTicks = 67_200_000_000
            $0.communityRating = 0
            $0.studios = ["Studio"]
        }
        XCTAssertEqual(movie.facts, "Mar 5, 2021     1 h 52 min")
        XCTAssertEqual(film().with { $0.communityRating = 0.04 }.facts, "2019     ★ 0.0")
        XCTAssertEqual(film().with { $0.communityRating = -1 }.facts, "2019")
        XCTAssertEqual(film().with { $0.premiereDate = "soon" }.facts, "2019")
        XCTAssertEqual(Item(id: "s", type: "Series").with { $0.studios = [""] }.facts, "")
        XCTAssertEqual(Item(id: "s", type: "Series").with { $0.studios = [] }.facts, "")
    }

    func testServersSayWhenATitleAiredAndHowItScored() {
        let emby = Item(emby: JSON.parse("""
        {"Id": "1", "Type": "Series", "PremiereDate": "2011-04-17T00:00:00Z", "CommunityRating": 8.5,
         "Genres": ["Drama", 3, "Fantasy"], "Studios": [{"Name": "HBO"}, {"Id": 1}], "Status": "Ended"}
        """))
        XCTAssertEqual(emby.premiereDate, "2011-04-17T00:00:00Z")
        XCTAssertEqual(emby.communityRating, 8.5)
        XCTAssertEqual(emby.genres, ["Drama", "Fantasy"])
        XCTAssertEqual(emby.studios, ["HBO"])
        XCTAssertEqual(emby.status, "Ended")
        let bare = Item(emby: JSON.parse("{\"Id\": \"1\"}"))
        XCTAssertNil(bare.premiereDate)
        XCTAssertNil(bare.communityRating)
        XCTAssertEqual(bare.genres, [])
        let plex = PlexMeta(json: JSON.parse("{\"ratingKey\": \"5\", \"type\": \"movie\", \"title\": \"T\", \"originallyAvailableAt\": \"2020-07-04\", \"audienceRating\": 7.2}")).toItem()
        XCTAssertEqual(plex.premiereDate, "2020-07-04")
        XCTAssertEqual(plex.communityRating, 7.2)
    }

    func testAnEpisodesLineSaysWhenItAiredAndHowItScored() {
        let aired = episode().with {
            $0.premiereDate = "2021-03-05T00:00:00Z"
            $0.runTimeTicks = 31_200_000_000
            $0.communityRating = 8.26
        }
        XCTAssertEqual(aired.episodeFacts, "Mar 5, 2021     52 min     ★ 8.3")
        XCTAssertEqual(aired.with { $0.runTimeTicks = nil }.episodeFacts, "Mar 5, 2021     ★ 8.3")
        XCTAssertEqual(episode().episodeFacts, "")
    }

    func testASlowStartIsExplainedAfterAFewSeconds() {
        XCTAssertTrue(showsWaiting(hasPlayed: false, failed: false, waitedMs: 4000))
        XCTAssertTrue(showsWaiting(hasPlayed: false, failed: false, waitedMs: 4001))
        XCTAssertFalse(showsWaiting(hasPlayed: false, failed: false, waitedMs: 3999))
        XCTAssertFalse(showsWaiting(hasPlayed: true, failed: false, waitedMs: 5000))
        XCTAssertFalse(showsWaiting(hasPlayed: false, failed: true, waitedMs: 5000))
        XCTAssertFalse(showsWaiting(hasPlayed: true, failed: true, waitedMs: 0))
    }

    func testThePlayerSaysWhatItIsWaitingFor() {
        var plan = StreamPlan(itemId: "1", url: "u", isTranscode: false, mediaSourceId: "m")
        XCTAssertEqual(waitingFor(plan), "Waiting for the server to send the file.")
        plan.isTranscode = true
        XCTAssertEqual(waitingFor(plan), "The server is converting this title for this device. It starts once the first part is ready.")
        plan.local = true
        XCTAssertEqual(waitingFor(plan), "Waiting for the channel to answer.")
    }
}

final class WatchlistTests: XCTestCase {
    private func title(_ text: String) -> SeerrTitle {
        SeerrTitle(json: JSON.parse(text))
    }

    private func connected() -> (SeerrClient, FakeTransport) {
        let session = Session(store: MemoryStore())
        session.signIn(Profile(userId: "u", name: "Ada", token: "tok", serverUrl: "https://a.example", kind: .emby))
        session.seerrUrl = "https://r.example"
        session.seerrCookie = "connect.sid=abc"
        let http = FakeTransport()
        return (SeerrClient(session: session, http: http), http)
    }

    func testTheWatchlistIsAFilterOfItsOwn() {
        XCTAssertTrue(DiscoverFilter(watchlist: true).isActive)
        XCTAssertEqual(discoverPath(DiscoverFilter(mediaType: "tv", watchlist: true)), "/discover/watchlist")
        XCTAssertEqual(discoverPath(DiscoverFilter(mediaType: "tv")), "/discover/tv")
        let full = DiscoverFilter(mediaType: "movie", onServer: true, genre: SeerrNamed(id: 1), service: SeerrNamed(id: 2))
        XCTAssertEqual(full.togglingWatchlist(), DiscoverFilter(mediaType: "movie", onServer: true, watchlist: true))
        XCTAssertEqual(full.togglingWatchlist().togglingWatchlist(), DiscoverFilter(mediaType: "movie", onServer: true))
        XCTAssertEqual(full.togglingWatchlist().togglingKind("tv"), DiscoverFilter(mediaType: "tv", onServer: true, watchlist: true))
    }

    func testAMixedListIsNarrowedToTheKindChosen() {
        let titles = [title("{\"id\": 1, \"mediaType\": \"movie\"}"), title("{\"id\": 2, \"mediaType\": \"tv\"}")]
        XCTAssertEqual(matching(titles, filter: DiscoverFilter(mediaType: "tv")).map { $0.id }, ["tv/2"])
        XCTAssertEqual(matching(titles, filter: DiscoverFilter(mediaType: "movie")).map { $0.id }, ["movie/1"])
        XCTAssertEqual(matching(titles, filter: DiscoverFilter()).map { $0.id }, ["movie/1", "tv/2"])
    }

    func testATitleLookedUpOnItsOwnCarriesItsFacts() {
        let show = title("""
        {"id": 9, "mediaType": "tv", "name": "Northbound", "firstAirDate": "2011-04-17", "voteAverage": 8.4,
         "genres": [{"id": 1, "name": "Drama"}, {"id": 2}], "status": "Ended", "lastAirDate": "2019-05-19",
         "networks": [{"name": "HBO"}], "runtime": 0, "mediaInfo": {"status": 5}}
        """)
        XCTAssertEqual(show.status, 5)
        XCTAssertEqual(show.airing, "Ended")
        let card = show.toItem()
        XCTAssertEqual(card.facts, "2011 to 2019     ★ 8.4     Drama     HBO")
        XCTAssertEqual(card.endDate, "2019-05-19")
        XCTAssertEqual(card.premiereDate, "2011-04-17")
        XCTAssertNil(card.runTimeTicks)
        let movie = title("{\"id\": 1, \"mediaType\": \"movie\", \"releaseDate\": \"2019-05-01\", \"firstAirDate\": \"2000-01-01\", \"runtime\": 112}").toItem()
        XCTAssertEqual(movie.runTimeTicks, 67_200_000_000)
        XCTAssertEqual(movie.facts, "May 1, 2019     1 h 52 min")
        XCTAssertNil(title("{\"id\": 1, \"runtime\": -5}").toItem().runTimeTicks)
    }

    func testAWatchlistPageNamesEachTitleOnce() {
        let listed = listedTitles(JSON.parse("""
        {"results": [{"tmdbId": 603, "mediaType": "movie"}, {"tmdbId": 603, "mediaType": "movie"}, {"tmdbId": 603, "mediaType": "tv"}, {}]}
        """))
        XCTAssertEqual(listed.map { $0.mediaType }, ["movie", "tv", ""])
        XCTAssertEqual(listed.map { $0.tmdbId }, [603, 603, 0])
    }

    func testTheWatchlistLooksUpEachTitleAndLeavesOutTheMissing() async throws {
        let (client, http) = connected()
        http.answers = [
            ("/discover/watchlist", "{\"page\": 2, \"totalPages\": 3, \"results\": [{\"tmdbId\": 603, \"mediaType\": \"movie\"}, {\"tmdbId\": 9, \"mediaType\": \"tv\"}, {\"tmdbId\": 4, \"mediaType\": \"movie\"}]}"),
            ("/movie/603", "{\"id\": 603, \"title\": \"Harbor Lights\"}"),
            ("/tv/9", "{\"id\": 9, \"name\": \"Northbound\"}"),
        ]
        http.failing = ["/movie/4"]
        let page = try await client.discover(DiscoverFilter(watchlist: true), page: 2, region: "GB")
        XCTAssertEqual(page.page, 2)
        XCTAssertEqual(page.totalPages, 3)
        XCTAssertEqual(page.results.map { $0.title ?? $0.name }, ["Harbor Lights", "Northbound"])
        XCTAssertEqual(page.results.map { $0.mediaType }, ["movie", "tv"])
        XCTAssertEqual(http.requests[0].url, "https://r.example/api/v1/discover/watchlist")
        XCTAssertEqual(http.requests[0].query, ["page": "2"])
        XCTAssertEqual(http.requests.count, 4)
        http.answers = [("/discover/watchlist", "{\"results\": []}")]
        let empty = try await client.discover(DiscoverFilter(watchlist: true), page: 1, region: "GB")
        XCTAssertEqual(empty, SeerrPage())
        http.answers = [("/discover/tv", "{\"page\": 1, \"totalPages\": 1, \"results\": [{\"id\": 9, \"mediaType\": \"tv\"}]}")]
        let plain = try await client.discover(DiscoverFilter(mediaType: "tv"), page: 1, region: "GB")
        XCTAssertEqual(plain.results.map { $0.id }, [9])
    }

    func testARefusedRequestSaysWhy() async {
        XCTAssertEqual(requestProblem(status: 403, reason: "No quota left"), "The requests server did not take the request. It said: No quota left")
        XCTAssertEqual(requestProblem(status: 403, reason: "  "), "The requests server did not take the request (error 403). Your account there may not be allowed to make requests, or may have reached its limit.")
        XCTAssertEqual(requestProblem(status: 403, reason: nil), requestProblem(status: 403, reason: ""))
        XCTAssertEqual(requestProblem(status: 500, reason: nil), "The requests server did not take the request (error 500).")
        XCTAssertEqual(refusalReason(JSON.parse("{\"message\": \"a\", \"error\": \"b\"}")), "a")
        XCTAssertEqual(refusalReason(JSON.parse("{\"error\": \"b\"}")), "b")
        XCTAssertNil(refusalReason(JSON.parse("{}")))
        XCTAssertEqual(signInProblem(status: 403, body: JSON.parse("{\"error\": \"Locked\"}")), "The requests server did not sign you in (Locked). Check the email or username and the password.")
        let (client, http) = connected()
        http.failing = ["/api/v1/request"]
        http.failureBody = "{\"message\": \"Quota reached\"}"
        do {
            try await client.request(mediaType: "movie", id: 1, is4k: false)
            XCTFail("expected a refusal")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "The requests server did not take the request. It said: Quota reached")
        }
        http.failureBody = ""
        do {
            try await client.request(mediaType: "movie", id: 1, is4k: false)
            XCTFail("expected a refusal")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "The requests server did not take the request (error 500).")
        }
    }
}

final class GuideTimelineTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_767_261_600)

    private func program(_ id: String, _ from: String, _ to: String) -> Item {
        Item(id: id).with {
            $0.startDate = "2026-01-01T\(from):00Z"
            $0.endDate = "2026-01-01T\(to):00Z"
        }
    }

    private func laidOut(_ programs: [Item]) -> [String] {
        guideSlots(programs, windowStart: start, windowEnd: start.addingTimeInterval(3 * 3600)).map { "\($0.program?.id ?? "-") \($0.minutes)" }
    }

    func testTheGuideStartsAtTheHalfHourUnderWay() {
        XCTAssertEqual(guideWindowStart(start.addingTimeInterval(17 * 60)), start)
        XCTAssertEqual(guideWindowStart(start), start)
        XCTAssertEqual(guideWindowStart(start.addingTimeInterval(30 * 60)), start.addingTimeInterval(1800))
        XCTAssertEqual(guideWindowStart(start.addingTimeInterval(59 * 60 + 59)), start.addingTimeInterval(1800))
    }

    func testProgramsAreDrawnWhereTheirTimesPutThem() {
        XCTAssertEqual(laidOut([program("b", "11:00", "12:00"), program("a", "10:00", "10:30")]), ["a 30", "- 30", "b 60", "- 60"])
        XCTAssertEqual(laidOut([program("late", "12:00", "13:00")]), ["- 120", "late 60"])
        XCTAssertEqual(laidOut([program("a", "10:00", "11:00"), program("b", "10:30", "11:30")]), ["a 60", "b 30", "- 90"])
        XCTAssertEqual(laidOut([program("a", "10:00", "12:00"), program("b", "10:30", "11:00")]), ["a 120", "- 60"])
        XCTAssertEqual(laidOut([program("all", "09:00", "15:00")]), ["all 180"])
        XCTAssertEqual(laidOut([program("none", "11:00", "11:00")]), ["- 180"])
        XCTAssertEqual(laidOut([program("over", "08:00", "10:00"), program("after", "13:00", "14:00")]), ["- 180"])
    }
}

final class GuideMatchingTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_767_261_600)

    func testGuideIdsAreComparedByTheirLettersAndDigits() {
        XCTAssertEqual(guideKey("ABC.News.us"), "abcnewsus")
        XCTAssertEqual(guideKey("ABCNews.us"), "abcnewsus")
        XCTAssertEqual(guideKey("News.us@East"), "newsus")
        XCTAssertEqual(guideKey("Channel 5"), "channel5")
        for odd in [nil, "", "@East", "..."] {
            XCTAssertNil(guideKey(odd), odd ?? "nil")
        }
    }

    func testNamesAreComparedWithoutNotesAndFeeds() {
        XCTAssertEqual(nameKey("News One (720p) [Geo]"), "name:newsone")
        XCTAssertEqual(nameKey("CNN+1"), "name:cnn1")
        XCTAssertNil(nameKey("(720p)"))
        XCTAssertNil(nameKey(nil))
        XCTAssertEqual(baseKey("News One East HD"), "base:newsone")
        XCTAssertEqual(baseKey("HBO West"), "base:hbo")
        XCTAssertEqual(baseKey("East Coast News"), "base:eastcoastnews")
        XCTAssertEqual(baseKey("ITV +1"), "base:itv")
        XCTAssertEqual(baseKey("Channel 4 +1 HD"), "base:channel4")
        XCTAssertEqual(baseKey("News (East) HD"), "base:news")
        XCTAssertEqual(baseKey("X +10"), "base:x10")
        XCTAssertNil(baseKey("HD"))
        XCTAssertNil(baseKey(nil))
    }

    func testAFeedsNameSaysHowManyHoursLaterItRuns() {
        XCTAssertEqual(feedHours("HBO West"), 3)
        XCTAssertEqual(feedHours("HBO Pacific HD"), 3)
        XCTAssertEqual(feedHours("HBO East"), 0)
        XCTAssertEqual(feedHours("West Coast News"), 0)
        XCTAssertEqual(feedHours("ITV +1"), 1)
        XCTAssertEqual(feedHours("ITV2 +2 West"), 5)
        XCTAssertEqual(feedHours("X +10"), 0)
        XCTAssertEqual(feedHours("News (West)"), 0)
        XCTAssertEqual(feedHours("ITV (+1)"), 0)
        XCTAssertEqual(feedHours(nil), 0)
    }

    func testAChannelCanBeFoundUnderItsIdItsNameOrItsNameWithoutTheFeed() {
        let channels = [PlaylistChannel(name: "HBO West", guideId: "HBO.us@West"), PlaylistChannel(name: "(x)")]
        XCTAssertEqual(guideKeys(channels), ["hbous", "name:hbowest", "base:hbo"])
        XCTAssertEqual(guideKeys([]), [])
    }

    func testTheFirstGuideToGiveANameKeepsIt() {
        let merged = mergedNames([
            GuideRead(aliases: ["name:a": "x"], feedHours: ["name:a": 0, "base:a": 3]),
            GuideRead(aliases: ["name:a": "y", "name:b": "z"], feedHours: ["base:a": 1]),
        ])
        XCTAssertEqual(merged, GuideNames(aliases: ["name:a": "x", "name:b": "z"], feedHours: ["name:a": 0, "base:a": 3]))
        XCTAssertEqual(mergedNames([]), GuideNames())
    }

    private let guide = """
    <tv>
    <channel id="HBO.East.us"><display-name>HBO East</display-name><display-name>HBO</display-name></channel>
    <channel id="hbo2.us"><display-name>HBO</display-name></channel>
    <channel id="unwanted.us"><display-name>Other Channel</display-name></channel>
    <channel><display-name>News One</display-name></channel>
    <programme start="20260101100000 +0000" stop="20260101110000 +0000" channel="HBO.East.us"><title>Film</title></programme>
    <programme start="20260101100000 +0000" stop="20260101110000 +0000" channel="News.One.us@SD"><title>News</title></programme>
    <programme start="20260101100000 +0000" stop="20260101110000 +0000" channel="unwanted.us"><title>No</title></programme>
    <programme start="20260101100000 +0000" stop="20260101110000 +0000" channel="hbo2.us"><title>Two</title></programme>
    <programme start="20260101100000 +0000" stop="20260101110000 +0000"><title>Nowhere</title></programme>
    </tv>
    """

    private var wanted: Set<String> {
        guideKeys([PlaylistChannel(name: "HBO West"), PlaylistChannel(name: "News One", guideId: "news.one.us")])
    }

    func testAGuideIsReadByIdAndByName() {
        let read = readXmltv(Data(guide.utf8), wanted: wanted, from: start.addingTimeInterval(-60), to: start.addingTimeInterval(3600))
        XCTAssertEqual(read.entries.map { $0.title }, ["Film", "News"])
        XCTAssertEqual(read.entries.map { $0.channel }, ["hboeastus", "newsoneus"])
        XCTAssertEqual(read.channels, 4)
        XCTAssertEqual(read.matched, 2)
        XCTAssertNil(read.problem)
        XCTAssertEqual(read.aliases, ["base:hbo": "hboeastus"])
        XCTAssertEqual(read.feedHours, ["base:hbo": 0])
    }

    func testADamagedGuideKeepsWhatWasReadBeforeTheDamage() {
        let cut = guide.components(separatedBy: "<programme start=\"20260101100000 +0000\" stop=\"20260101110000 +0000\" channel=\"News").first ?? ""
        let read = readXmltv(Data((cut + "<programme start=").utf8), wanted: wanted, from: start.addingTimeInterval(-60), to: start.addingTimeInterval(3600))
        XCTAssertEqual(read.entries.map { $0.title }, ["Film"])
        XCTAssertEqual(read.channels, 1)
        XCTAssertEqual(read.matched, 1)
        XCTAssertEqual(read.problem, "The file is damaged part way through.")
        let nothing = readXmltv(Data("not xml".utf8), wanted: wanted, from: start, to: start)
        XCTAssertEqual(nothing, GuideRead(problem: "The file is damaged part way through."))
    }

    func testAFeedTheGuideDoesNotListTakesAnotherFeedsScheduleAtItsOwnTime() {
        let channels = [
            PlaylistChannel(name: "HBO West", guideId: "hbo.west.us"),
            PlaylistChannel(name: "News One"),
            PlaylistChannel(name: "HBO East", guideId: "nomatch"),
            PlaylistChannel(name: "Lonely"),
            PlaylistChannel(name: "News One", guideId: "own.id"),
        ]
        let entries = [
            GuideEntry(channel: "hboeastus", start: start, end: start.addingTimeInterval(3600), title: "Film"),
            GuideEntry(channel: "newsguide", start: start, end: start.addingTimeInterval(60), title: "News"),
            GuideEntry(channel: "ownid", start: start, end: start.addingTimeInterval(60), title: "Own"),
        ]
        let fromEast = GuideNames(aliases: ["base:hbo": "hboeastus", "name:newsone": "newsguide"], feedHours: ["base:hbo": 0])
        let data = playlistData(channels, guide: entries, names: fromEast)
        XCTAssertEqual(data.programs.map { $0.name }, ["Film", "News", "Film", "Own"])
        XCTAssertEqual(data.programs.map { $0.channelId }, ["iptv-0", "iptv-1", "iptv-2", "iptv-4"])
        XCTAssertEqual(data.programs.map { $0.startDate }, ["2026-01-01T13:00:00Z", "2026-01-01T10:00:00Z", "2026-01-01T10:00:00Z", "2026-01-01T10:00:00Z"])
        XCTAssertEqual(data.programs[0].endDate, "2026-01-01T14:00:00Z")
        XCTAssertEqual(data.programs[0].id, "iptv-0-1767272400")
        let fromWest = GuideNames(aliases: ["base:hbo": "hboeastus"], feedHours: ["base:hbo": 3])
        let moved = playlistData(channels, guide: entries, names: fromWest)
        XCTAssertEqual(moved.programs.map { $0.startDate }, ["2026-01-01T10:00:00Z", "2026-01-01T07:00:00Z", "2026-01-01T10:00:00Z"])
        XCTAssertEqual(playlistData(channels, guide: entries).programs.map { $0.name }, ["Own"])
    }

    func testEachGuideSaysHowItDid() {
        func summary(_ address: String, _ read: GuideRead) -> String {
            guideSummary(GuideReport(playlist: "Home", address: address, read: read))
        }
        let address = "https://guide.example/a/b.xml.gz"
        let entry = GuideEntry(channel: "a", start: start, end: start)
        XCTAssertEqual(summary("", GuideRead(channels: 5)), "Home has no guide address. Add one under Live TV playlists.")
        XCTAssertEqual(summary(" ", GuideRead()), "Home has no guide address. Add one under Live TV playlists.")
        XCTAssertEqual(summary(address, GuideRead(problem: "The address answered with error 404.")), "The guide from guide.example could not be read. The address answered with error 404.")
        XCTAssertEqual(summary(address, GuideRead()), "The guide from guide.example holds no programmes.")
        XCTAssertEqual(summary(address, GuideRead(channels: 40)), "The guide from guide.example covers 40 channels, and none of them are in Home.")
        XCTAssertEqual(summary(address, GuideRead(channels: 40, problem: "Cut.")), "The guide from guide.example covers 40 channels, and none of them are in Home. Reading stopped early: Cut.")
        XCTAssertEqual(summary(address, GuideRead(channels: 40, matched: 3)), "The guide from guide.example knows 3 of the channels in Home, with nothing listed for the coming hours. It may be out of date.")
        XCTAssertEqual(summary(address, GuideRead(entries: [entry], channels: 40, matched: 3)), "The guide from guide.example has programs for 3 of the channels in Home.")
        XCTAssertEqual(summary(address, GuideRead(entries: [entry], channels: 40, matched: 3, problem: "Cut.")), "The guide from guide.example has programs for 3 of the channels in Home. Reading stopped early: Cut.")
    }

    func testAGuideThatCannotBeOpenedIsReportedAndTheRestAreStillRead() async {
        XCTAssertEqual(addressProblem(HTTPStatusError(status: 404)), "The address answered with error 404.")
        XCTAssertEqual(addressProblem(Failure("Odd.")), "Odd.")
        let reports = await guideReports(playlist: "Home", addresses: ["good", "gone"]) { address in
            if address == "gone" { throw HTTPStatusError(status: 404) }
            return GuideRead(channels: 2)
        }
        XCTAssertEqual(reports, [
            GuideReport(playlist: "Home", address: "good", read: GuideRead(channels: 2)),
            GuideReport(playlist: "Home", address: "gone", read: GuideRead(problem: "The address answered with error 404.")),
        ])
        let none = await guideReports(playlist: "Home", addresses: []) { _ in GuideRead(channels: 9) }
        XCTAssertEqual(none, [GuideReport(playlist: "Home", address: "")])
    }
}
