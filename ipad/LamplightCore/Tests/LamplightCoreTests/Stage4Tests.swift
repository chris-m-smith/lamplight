import XCTest
@testable import LamplightCore

final class SeerrTests: XCTestCase {
    private func title(_ text: String) -> SeerrTitle {
        SeerrTitle(json: JSON.parse(text))
    }

    func testStatusNumbersBecomeStates() {
        XCTAssertEqual([1, 2, 3, 4, 5, 6, 0].map { RequestState(status: $0) }, [.notRequested, .requested, .requested, .available, .available, .notRequested, .notRequested])
        XCTAssertEqual([RequestState.available, .requested, .notRequested].map { $0.label }, ["On your server", "Requested", "Not on your server"])
        XCTAssertEqual(title("{\"mediaInfo\": {\"status\": 5, \"status4k\": 2}}").state, .available)
        XCTAssertEqual(title("{\"mediaInfo\": {\"status\": 5, \"status4k\": 2}}").state4k, .requested)
        XCTAssertEqual(title("{\"mediaInfo\": {}}").state, .notRequested)
        XCTAssertEqual(title("{}").state, .notRequested)
        XCTAssertEqual(title("{}").state4k, .notRequested)
        var odd = SeerrTitle()
        odd.status = 5
        odd.status4k = 5
        XCTAssertEqual(odd.state, .notRequested)
        XCTAssertEqual(odd.state4k, .notRequested)
    }

    func testATitleBecomesACard() {
        let film = title("""
        {"id": 603, "mediaType": "movie", "title": "Harbor Lights", "overview": "A port town.", "posterPath": "/p.jpg",
         "backdropPath": "/b.jpg", "releaseDate": "2019-05-01", "mediaInfo": {"status": 5, "jellyfinMediaId": "lib1", "ratingKey": 77}}
        """).toItem()
        XCTAssertEqual(film.id, "movie/603")
        XCTAssertEqual(film.name, "Harbor Lights")
        XCTAssertEqual(film.type, "Movie")
        XCTAssertEqual(film.overview, "A port town.")
        XCTAssertEqual(film.productionYear, 2019)
        XCTAssertEqual(film.remoteArt, ArtPaths(poster: "https://image.tmdb.org/t/p/w342/p.jpg", wide: "https://image.tmdb.org/t/p/w780/b.jpg", backdrop: "https://image.tmdb.org/t/p/w1280/b.jpg"))
        XCTAssertEqual(film.request, RequestInfo(state: .available, libraryId: "lib1"))
        let show = title("{\"id\": 9, \"mediaType\": \"tv\", \"name\": \"Northbound\", \"firstAirDate\": \"2021-01-01\", \"mediaInfo\": {\"ratingKey\": 77}}").toItem()
        XCTAssertEqual(show.id, "tv/9")
        XCTAssertEqual(show.type, "Series")
        XCTAssertEqual(show.name, "Northbound")
        XCTAssertEqual(show.productionYear, 2021)
        XCTAssertEqual(show.request, RequestInfo(state: .notRequested, libraryId: "77"))
        XCTAssertEqual(show.remoteArt, ArtPaths())
        let bare = title("{}").toItem()
        XCTAssertEqual(bare.name, "")
        XCTAssertNil(bare.productionYear)
        XCTAssertNil(bare.request?.libraryId)
        XCTAssertEqual(routeFor(film), .request(type: "movie", tmdb: 603))
        XCTAssertEqual(routeFor(Item(id: "odd").with { $0.request = RequestInfo(state: .requested) }), .request(type: "odd", tmdb: 0))
    }

    func testTheFilterChoosesWhereToLook() {
        XCTAssertEqual(discoverPath(DiscoverFilter()), "/discover/trending")
        XCTAssertEqual(discoverPath(DiscoverFilter(onServer: true)), "/discover/trending")
        XCTAssertEqual(discoverPath(DiscoverFilter(mediaType: "tv")), "/discover/tv")
        XCTAssertEqual(discoverPath(DiscoverFilter(mediaType: "movie")), "/discover/movies")
        XCTAssertEqual(discoverPath(DiscoverFilter(genre: SeerrNamed(id: 1))), "/discover/movies")
        XCTAssertEqual(discoverPath(DiscoverFilter(service: SeerrNamed(id: 1))), "/discover/movies")
        XCTAssertEqual(discoverParameters(DiscoverFilter(), page: 2, region: "US"), ["page": "2"])
        XCTAssertEqual(discoverParameters(DiscoverFilter(genre: SeerrNamed(id: 18)), page: 1, region: "US"), ["page": "1", "genre": "18"])
        XCTAssertEqual(discoverParameters(DiscoverFilter(service: SeerrNamed(id: 8)), page: 1, region: "GB"), ["page": "1", "watchProviders": "8", "watchRegion": "GB"])
    }

    func testTheFilterKnowsWhenItIsInEffect() {
        XCTAssertFalse(DiscoverFilter().isActive)
        XCTAssertTrue(DiscoverFilter(mediaType: "tv").isActive)
        XCTAssertTrue(DiscoverFilter(onServer: true).isActive)
        XCTAssertTrue(DiscoverFilter(genre: SeerrNamed()).isActive)
        XCTAssertTrue(DiscoverFilter(service: SeerrNamed()).isActive)
        XCTAssertEqual(DiscoverFilter().kind, "movie")
        XCTAssertEqual(DiscoverFilter(mediaType: "tv").kind, "tv")
        let full = DiscoverFilter(mediaType: "movie", onServer: true, genre: SeerrNamed(id: 1), service: SeerrNamed(id: 2))
        XCTAssertEqual(full.togglingKind("tv"), DiscoverFilter(mediaType: "tv", onServer: true))
        XCTAssertEqual(full.togglingKind("movie"), DiscoverFilter(onServer: true))
    }

    func testOnMyServerKeepsOnlyWhatHasArrived() {
        let titles = [title("{\"id\": 1, \"mediaType\": \"movie\", \"mediaInfo\": {\"status\": 5}}"), title("{\"id\": 2, \"mediaType\": \"movie\", \"mediaInfo\": {\"status\": 2}}"), title("{\"id\": 3, \"mediaType\": \"movie\"}")]
        XCTAssertEqual(matching(titles, filter: DiscoverFilter(onServer: true)).map { $0.id }, ["movie/1"])
        XCTAssertEqual(matching(titles, filter: DiscoverFilter()).count, 3)
    }

    func testSettingsDecideTheSignIn() {
        let both = SeerrSettings()
        XCTAssertTrue(usesLocalLogin(both, name: "ada@example.com"))
        XCTAssertFalse(usesLocalLogin(both, name: "ada"))
        XCTAssertTrue(usesLocalLogin(SeerrSettings(mediaServerLogin: false), name: "ada"))
        XCTAssertFalse(usesLocalLogin(SeerrSettings(localLogin: false), name: "ada@example.com"))
        XCTAssertFalse(usesLocalLogin(SeerrSettings(localLogin: false, mediaServerLogin: false), name: "ada"))
        let plex = seerrLogin(kind: .plex, settings: both, name: "x@y", password: "pw", token: "tok")
        XCTAssertEqual(plex.path, "/auth/plex")
        XCTAssertEqual(plex.body["authToken"] as? String, "tok")
        let local = seerrLogin(kind: .emby, settings: both, name: " ada@example.com ", password: "pw", token: "tok")
        XCTAssertEqual(local.path, "/auth/local")
        XCTAssertEqual(local.body["email"] as? String, "ada@example.com")
        XCTAssertEqual(local.body["password"] as? String, "pw")
        let server = seerrLogin(kind: .jellyfin, settings: both, name: " ada ", password: "pw", token: "tok")
        XCTAssertEqual(server.path, "/auth/jellyfin")
        XCTAssertEqual(server.body["username"] as? String, "ada")
        XCTAssertEqual(server.body["password"] as? String, "pw")
    }

    func testSettingsAreReadWithTheirDefaults() {
        XCTAssertEqual(SeerrSettings(json: JSON.parse("{}")), SeerrSettings())
        let read = SeerrSettings(json: JSON.parse("{\"localLogin\": false, \"mediaServerLogin\": false, \"movie4kEnabled\": true, \"series4kEnabled\": false, \"streamingRegion\": \"GB\"}"))
        XCTAssertEqual(read, SeerrSettings(localLogin: false, mediaServerLogin: false, movie4kEnabled: true, series4kEnabled: false, streamingRegion: "GB"))
        XCTAssertTrue(read.takes4k("movie"))
        XCTAssertFalse(read.takes4k("tv"))
        XCTAssertTrue(SeerrSettings(series4kEnabled: true).takes4k("tv"))
        XCTAssertFalse(SeerrSettings(series4kEnabled: true).takes4k("movie"))
    }

    func testTheSessionCookieIsPickedOut() {
        XCTAssertEqual(sessionCookie("connect.sid=abc; Path=/; HttpOnly"), "connect.sid=abc")
        XCTAssertEqual(sessionCookie("other=1; Path=/, connect.sid=abc; Path=/"), "connect.sid=abc")
        XCTAssertNil(sessionCookie("other=1; Path=/"))
        XCTAssertNil(sessionCookie(nil))
    }

    func testProblemsAndRequestsAreWorded() {
        XCTAssertEqual(signInProblem(status: 403, body: JSON.parse("{\"message\": \"Access denied\"}")), "The requests server did not sign you in (Access denied). Check the email or username and the password.")
        XCTAssertEqual(signInProblem(status: 403, body: JSON(nil)), "The requests server did not sign you in (status 403). Check the email or username and the password.")
        let film = JSON.parse(jsonData(newRequestBody(mediaType: "movie", id: 603, is4k: true)))
        XCTAssertEqual(film["mediaType"].string, "movie")
        XCTAssertEqual(film["mediaId"].int, 603)
        XCTAssertEqual(film["is4k"].bool, true)
        XCTAssertFalse(film["seasons"].exists)
        let show = JSON.parse(jsonData(newRequestBody(mediaType: "tv", id: 9, is4k: false)))
        XCTAssertEqual(show["seasons"].string, "all")
        XCTAssertEqual(show["is4k"].bool, false)
    }

    func testRequestsAreListedOnce() {
        let asked = requestedTitles(JSON.parse("{\"results\": [{\"media\": {\"tmdbId\": 1, \"mediaType\": \"movie\"}}, {\"media\": {\"tmdbId\": 1, \"mediaType\": \"tv\"}}, {\"media\": {\"tmdbId\": 1, \"mediaType\": \"movie\"}}]}"))
        XCTAssertEqual(asked.map { $0.mediaType }, ["movie", "tv"])
        XCTAssertEqual(asked.map { $0.tmdbId }, [1, 1])
    }

    func testServicesAreListedMostProminentFirst() {
        let services = [SeerrNamed(id: 1, name: "b", displayPriority: 5), SeerrNamed(id: 2, name: "a", displayPriority: 1), SeerrNamed(id: 3, name: "c", displayPriority: 5)]
        XCTAssertEqual(bestKnown(services).map { $0.id }, [2, 1, 3])
        let many = (0..<30).map { SeerrNamed(id: $0, displayPriority: 30 - $0) }
        XCTAssertEqual(bestKnown(many).count, 24)
        XCTAssertEqual(bestKnown(many).first?.id, 29)
        XCTAssertEqual(SeerrNamed(json: JSON.parse("{\"id\": 4, \"name\": \"n\", \"displayPriority\": 2}")), SeerrNamed(id: 4, name: "n", displayPriority: 2))
        XCTAssertEqual(dayText(Date(timeIntervalSince1970: 86_400 * 365)), "1971-01-01")
    }

    func testThePagerReadsOnUntilItHasSomethingToShow() async throws {
        let onServer = title("{\"id\": 1, \"mediaType\": \"movie\", \"mediaInfo\": {\"status\": 5}}")
        let missing = title("{\"id\": 2, \"mediaType\": \"movie\"}")
        var asked: [Int] = []
        let pager = DiscoverPager(filter: DiscoverFilter(onServer: true)) { page in
            asked.append(page)
            return SeerrPage(page: page, totalPages: 4, results: page == 3 ? [onServer] : [missing])
        }
        let first = try await pager.next()
        XCTAssertEqual(first.items.map { $0.id }, ["movie/1"])
        XCTAssertEqual(first.totalRecordCount, Int.max)
        XCTAssertEqual(asked, [1, 2, 3])
        let second = try await pager.next()
        XCTAssertTrue(second.items.isEmpty)
        XCTAssertEqual(second.totalRecordCount, 1)
        XCTAssertEqual(asked, [1, 2, 3, 4])
        let third = try await pager.next()
        XCTAssertTrue(third.items.isEmpty)
        XCTAssertEqual(asked, [1, 2, 3, 4])
    }

    func testThePagerStopsAfterTenEmptyPagesAndAtTheLastPage() async throws {
        var asked = 0
        let endless = DiscoverPager(filter: DiscoverFilter(onServer: true)) { page in
            asked += 1
            return SeerrPage(page: page, totalPages: 100, results: [])
        }
        let none = try await endless.next()
        XCTAssertEqual(asked, 10)
        XCTAssertEqual(none.totalRecordCount, 0)
        let found = title("{\"id\": 1, \"mediaType\": \"movie\"}")
        let single = DiscoverPager(filter: DiscoverFilter()) { page in SeerrPage(page: page, totalPages: 1, results: [found, found]) }
        let only = try await single.next()
        XCTAssertEqual(only.items.count, 2)
        XCTAssertEqual(only.totalRecordCount, 2)
        XCTAssertEqual(SeerrPage(json: JSON.parse("{}")), SeerrPage())
        XCTAssertEqual(SeerrPage(json: JSON.parse("{\"page\": 2, \"totalPages\": 7, \"results\": [{}]}")).totalPages, 7)
        XCTAssertEqual(SeerrPage(json: JSON.parse("{\"page\": 2, \"totalPages\": 7, \"results\": [{}]}")).page, 2)
    }
}

final class SeerrClientTests: XCTestCase {
    private func connected(_ kind: ServerKind = .emby) -> (SeerrClient, FakeTransport, Session) {
        let session = Session(store: MemoryStore())
        session.signIn(Profile(userId: "u", name: "Ada", token: "tok", serverUrl: "https://a.example", kind: kind))
        session.seerrUrl = "https://r.example"
        session.seerrCookie = "connect.sid=abc"
        let http = FakeTransport()
        return (SeerrClient(session: session, http: http, today: { Date(timeIntervalSince1970: 0) }), http, session)
    }

    func testConnectingKeepsTheSessionCookie() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.headers = [("/auth/", ["set-cookie": "connect.sid=xyz; Path=/"])]
        let client = SeerrClient(session: session, http: http)
        XCTAssertFalse(client.isConnected)
        try await client.signIn(address: "requests.example.com", name: "ada", password: "pw")
        XCTAssertEqual(http.requests.map { $0.url }, ["https://requests.example.com/api/v1/settings/public", "https://requests.example.com/api/v1/auth/jellyfin"])
        XCTAssertEqual(http.last.method, "POST")
        XCTAssertEqual(http.last.headers["Content-Type"], "application/json")
        XCTAssertEqual(session.seerrUrl, "https://requests.example.com")
        XCTAssertEqual(session.seerrCookie, "connect.sid=xyz")
        XCTAssertTrue(client.isConnected)
        client.signOut()
        XCTAssertFalse(client.isConnected)
        XCTAssertEqual(session.seerrUrl, "https://requests.example.com")
        session.seerrUrl = ""
        session.seerrCookie = "connect.sid=xyz"
        XCTAssertFalse(client.isConnected)
    }

    func testARefusedSignInGivesTheServersReason() async {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.failing = ["/auth/"]
        http.failureBody = "{\"message\": \"Access denied\"}"
        let client = SeerrClient(session: session, http: http)
        do {
            try await client.signIn(address: "r.example", name: "ada", password: "pw")
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "The requests server did not sign you in (Access denied). Check the email or username and the password.")
        }
        http.failing = []
        do {
            try await client.signIn(address: "r.example", name: "ada", password: "pw")
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "The requests server did not start a session.")
        }
        XCTAssertFalse(client.isConnected)
    }

    func testShelvesAskTheirOwnAddressesAndKeepOnlyFilmsAndSeries() async throws {
        let (client, http, _) = connected()
        http.answers = [("/discover/", "{\"results\": [{\"id\": 1, \"mediaType\": \"movie\"}, {\"id\": 2, \"mediaType\": \"person\"}, {\"id\": 3, \"mediaType\": \"tv\"}]}")]
        let trending = try await client.trending()
        XCTAssertEqual(trending.map { $0.id }, [1, 3])
        XCTAssertEqual(http.last.url, "https://r.example/api/v1/discover/trending")
        XCTAssertEqual(http.last.headers["Cookie"], "connect.sid=abc")
        _ = try await client.popularMovies()
        XCTAssertEqual(http.last.url, "https://r.example/api/v1/discover/movies")
        XCTAssertEqual(http.last.query, [:])
        _ = try await client.popularSeries()
        XCTAssertEqual(http.last.url, "https://r.example/api/v1/discover/tv")
        _ = try await client.upcomingMovies()
        XCTAssertEqual(http.last.query, ["primaryReleaseDateGte": "1970-01-01"])
        _ = try await client.search(" north ")
        XCTAssertEqual(http.last.url, "https://r.example/api/v1/search")
        XCTAssertEqual(http.last.query, ["query": "north"])
        let page = try await client.discover(DiscoverFilter(mediaType: "tv", genre: SeerrNamed(id: 18)), page: 3, region: "US")
        XCTAssertEqual(page.results.count, 3)
        XCTAssertEqual(http.last.url, "https://r.example/api/v1/discover/tv")
        XCTAssertEqual(http.last.query, ["page": "3", "genre": "18"])
        _ = try await client.settings()
        XCTAssertEqual(http.last.url, "https://r.example/api/v1/settings/public")
    }

    func testOptionsTitlesAndRequests() async throws {
        let (client, http, _) = connected()
        http.answers = [
            ("/genres/", "[{\"id\": 18, \"name\": \"Drama\"}]"),
            ("/watchproviders/", "[{\"id\": 8, \"name\": \"B\", \"displayPriority\": 2}, {\"id\": 9, \"name\": \"A\", \"displayPriority\": 1}]"),
            ("/api/v1/request", "{\"results\": [{\"media\": {\"tmdbId\": 603, \"mediaType\": \"movie\"}}]}"),
            ("/movie/603", "{\"id\": 603, \"title\": \"Harbor Lights\"}"),
        ]
        let options = try await client.options(kind: "tv", region: "GB")
        XCTAssertEqual(options.genres, [SeerrNamed(id: 18, name: "Drama")])
        XCTAssertEqual(options.services.map { $0.id }, [9, 8])
        XCTAssertEqual(http.requests.map { $0.url }, ["https://r.example/api/v1/genres/tv", "https://r.example/api/v1/watchproviders/tv"])
        XCTAssertEqual(http.last.query, ["watchRegion": "GB"])
        _ = try await client.options(kind: "movie", region: "GB")
        XCTAssertEqual(http.last.url, "https://r.example/api/v1/watchproviders/movies")
        let recent = try await client.recentRequests()
        XCTAssertEqual(recent.map { $0.title }, ["Harbor Lights"])
        XCTAssertEqual(recent.map { $0.mediaType }, ["movie"])
        XCTAssertEqual(http.requests[http.requests.count - 2].query, ["take": "12", "sort": "added"])
        try await client.request(mediaType: "tv", id: 9, is4k: true)
        XCTAssertEqual(http.last.method, "POST")
        XCTAssertEqual(http.last.url, "https://r.example/api/v1/request")
        XCTAssertEqual(http.last.headers["Cookie"], "connect.sid=abc")
        XCTAssertEqual(http.last.headers["Content-Type"], "application/json")
        XCTAssertEqual(JSON.parse(http.last.body ?? Data())["seasons"].string, "all")
    }
}

final class LiveTvTests: XCTestCase {
    func testTheSameTitleIsRecognisedAcrossServers() {
        XCTAssertTrue(sameTitle(film(), film("x", name: "harbor  LIGHTS!", year: 2020)))
        XCTAssertTrue(sameTitle(film(), film("x", year: 2018)))
        XCTAssertFalse(sameTitle(film(), film("x", year: 2021)))
        XCTAssertFalse(sameTitle(film(), film("x", year: 2017)))
        XCTAssertTrue(sameTitle(film(), film("x", year: nil)))
        XCTAssertTrue(sameTitle(film(year: nil), film("x")))
        XCTAssertFalse(sameTitle(film(), film("x", name: "Other")))
        XCTAssertFalse(sameTitle(film(), film().with { $0.type = "Series" }))
        XCTAssertTrue(sameRelease(film(), film("x", name: "Other")))
        XCTAssertFalse(sameRelease(film(), film("x", name: "Other", year: 2020)))
        XCTAssertFalse(sameRelease(film(year: nil), film("x", year: nil)))
        XCTAssertFalse(sameRelease(film(), film().with { $0.type = "Series" }))
    }

    private func library(hint: String?, search: String) -> (EmbyServer, FakeTransport) {
        let session = Session(store: MemoryStore())
        session.signIn(Profile(userId: "u1", name: "Ada", token: "tok", serverUrl: "https://a.example", kind: .jellyfin))
        let http = FakeTransport()
        http.answers = [("SearchTerm", search)] + (hint.map { [("/Items/hint", $0)] } ?? [])
        return (EmbyServer(session: session, kind: .jellyfin, http: http), http)
    }

    func testATrustedHintIsUsedWithoutSearching() async {
        let (server, http) = library(hint: "{\"Id\": \"hint\", \"Name\": \"Harbor Lights\", \"Type\": \"Movie\", \"ProductionYear\": 2019}", search: "{}")
        let found = await server.locate(film(), hintId: "hint")
        XCTAssertEqual(found?.id, "hint")
        XCTAssertEqual(http.requests.count, 1)
    }

    func testAStaleHintGivesWayToASearchByName() async {
        let (server, http) = library(hint: "{\"Id\": \"hint\", \"Name\": \"Something Else\", \"Type\": \"Movie\", \"ProductionYear\": 2001}", search: "{\"Items\": [{\"Id\": \"no\", \"Name\": \"Harbor\", \"Type\": \"Movie\"}, {\"Id\": \"yes\", \"Name\": \"Harbor Lights\", \"Type\": \"Movie\"}]}")
        let found = await server.locate(film(), hintId: "hint")
        XCTAssertEqual(found?.id, "yes")
        XCTAssertEqual(http.last.query["SearchTerm"], "Harbor Lights")
        XCTAssertEqual(http.last.query["IncludeItemTypes"], "Movie")
        XCTAssertEqual(http.last.query["Limit"], "20")
        XCTAssertEqual(http.last.query["StartIndex"], "0")
    }

    func testAHintFromTheSameYearIsTheLastResort() async {
        let (server, _) = library(hint: "{\"Id\": \"hint\", \"Name\": \"Luces del Puerto\", \"Type\": \"Movie\", \"ProductionYear\": 2019}", search: "{}")
        let spelled = await server.locate(film(), hintId: "hint")
        XCTAssertEqual(spelled?.id, "hint")
        let (other, _) = library(hint: "{\"Id\": \"hint\", \"Name\": \"Luces\", \"Type\": \"Movie\", \"ProductionYear\": 2001}", search: "{}")
        let wrong = await other.locate(film(), hintId: "hint")
        XCTAssertNil(wrong)
        let (none, http) = library(hint: nil, search: "{}")
        let missing = await none.locate(film(), hintId: nil)
        XCTAssertNil(missing)
        XCTAssertEqual(http.requests.count, 1)
    }

    private let channels = [Item(id: "s1", name: "City News"), Item(id: "iptv-0", name: "News World HD"), Item(id: "iptv-1", name: "Film One")]

    private func shown(_ filter: ChannelFilter, favorites: Set<String> = []) -> [String] {
        let groups = ["iptv-0": "News", "iptv-1": "Films"]
        return channelsMatching(channels, filter: filter, groupOf: { groups[$0] }, isFavorite: { favorites.contains($0) }).map { $0.id }
    }

    func testChannelsAreNarrowedByGroupWordsAndStars() {
        XCTAssertEqual(shown(ChannelFilter()), ["s1", "iptv-0", "iptv-1"])
        XCTAssertEqual(shown(ChannelFilter(group: "News")), ["iptv-0"])
        XCTAssertEqual(shown(ChannelFilter(term: "  ")), ["s1", "iptv-0", "iptv-1"])
        XCTAssertEqual(shown(ChannelFilter(term: "news")), ["s1", "iptv-0"])
        XCTAssertEqual(shown(ChannelFilter(term: "hd  NEWS")), ["iptv-0"])
        XCTAssertEqual(shown(ChannelFilter(term: "news film")), [])
        XCTAssertEqual(shown(ChannelFilter(favoritesOnly: true), favorites: ["s1", "iptv-1"]), ["s1", "iptv-1"])
        XCTAssertEqual(shown(ChannelFilter(favoritesOnly: true)), [])
        XCTAssertEqual(shown(ChannelFilter(group: "Films", term: "one", favoritesOnly: true), favorites: ["iptv-1"]), ["iptv-1"])
        XCTAssertEqual(shown(ChannelFilter(group: "Films", term: "one", favoritesOnly: true), favorites: ["iptv-0"]), [])
    }

    func testStarsAreKeptByAddressForPlaylistChannels() {
        XCTAssertEqual(favoriteKey(id: "iptv-0", playlistAddress: "http://tv/1"), "http://tv/1")
        XCTAssertEqual(favoriteKey(id: "s1", playlistAddress: nil), "s1")
        XCTAssertEqual(toggleFavorite(["a"], key: "b"), ["a", "b"])
        XCTAssertEqual(toggleFavorite(["a", "b"], key: "b"), ["a"])
        let session = Session(store: MemoryStore())
        XCTAssertEqual(session.favoriteChannels, [])
        XCTAssertFalse(session.liveTvFavoritesOnly)
        XCTAssertEqual(session.liveTvGroup, "")
        session.favoriteChannels = ["b", "a"]
        session.liveTvFavoritesOnly = true
        session.liveTvGroup = "News"
        XCTAssertEqual(session.favoriteChannels, ["a", "b"])
        XCTAssertTrue(session.liveTvFavoritesOnly)
        XCTAssertEqual(session.liveTvGroup, "News")
        session.liveTvFavoritesOnly = false
        XCTAssertFalse(session.liveTvFavoritesOnly)
    }

    func testMomentsAreReadHoweverTheServerWritesThem() {
        let expected = Date(timeIntervalSince1970: 1_767_261_600)
        XCTAssertEqual(parseInstant("2026-01-01T10:00:00Z"), expected)
        XCTAssertEqual(parseInstant("2026-01-01T10:00:00.0000000Z"), expected)
        XCTAssertEqual(parseInstant("2026-01-01T11:00:00+01:00"), expected)
        XCTAssertEqual(parseInstant("2026-01-01T09:00:00.123-01:00"), expected)
        XCTAssertEqual(parseInstant("2026-01-01T10:00:00"), expected)
        XCTAssertNil(parseInstant("2026-01-01"))
        XCTAssertNil(parseInstant("nonsense"))
        XCTAssertNil(parseInstant(nil))
        XCTAssertEqual(instantText(expected), "2026-01-01T10:00:00Z")
    }

    private func program(_ id: String, _ start: String?, _ end: String?) -> Item {
        Item(id: id).with {
            $0.startDate = start
            $0.endDate = end
        }
    }

    func testAGuideRowAlwaysFillsTheWindow() {
        let start = Date(timeIntervalSince1970: 1_767_261_600)
        let end = start.addingTimeInterval(3 * 3600)
        let programs = [
            program("before", "2026-01-01T08:00:00Z", "2026-01-01T10:00:00Z"),
            program("a", "2026-01-01T09:30:00Z", "2026-01-01T10:30:00Z"),
            program("b", "2026-01-01T10:30:00Z", "2026-01-01T11:30:00Z"),
            program("c", "2026-01-01T12:59:00Z", "2026-01-01T14:00:00Z"),
            program("broken", nil, "2026-01-01T11:00:00Z"),
            program("broken2", "2026-01-01T11:00:00Z", nil),
        ]
        let slots = guideSlots(programs, windowStart: start, windowEnd: end)
        XCTAssertEqual(slots.map { $0.program?.id }, ["a", "b", nil, "c"])
        XCTAssertEqual(slots.map { $0.minutes }, [30, 60, 89, 1])
        XCTAssertEqual(guideSlots([], windowStart: start, windowEnd: end), [GuideSlot(program: nil, minutes: 180)])
        let full = guideSlots([program("all", "2026-01-01T09:00:00Z", "2026-01-01T15:00:00Z")], windowStart: start, windowEnd: end)
        XCTAssertEqual(full.map { $0.minutes }, [180])
    }
}

final class IptvTests: XCTestCase {
    private let playlist = """
    #EXTM3U x-tvg-url="http://guide/a.xml, http://guide/b.xml"
    #EXTINF:-1 tvg-id="news.one" tvg-logo="http://logo/n.png" group-title="News",News One
    #EXTVLCOPT:http-user-agent=Player/1
    #EXTVLCOPT:http-referrer=http://site/
    #EXTVLCOPT:network-caching=1000
    http://tv/news.m3u8|Origin=http://site&broken

    # a comment
    #EXTINF:-1 tvg-name="Named By Attribute" tvg-logo="" group-title="",
    https://tv/second.m3u8
    #EXTINF:-1,Page Channel
    https://www.youtube.com/watch?v=abc
    #EXTINF:-1,Not Web
    rtmp://tv/stream
    http://tv/orphan.m3u8
    #EXTINF:-1,Last, With Comma
    http://tv/last.m3u8
    """

    func testAPlaylistIsReadChannelByChannel() {
        let file = readPlaylist(playlist)
        XCTAssertEqual(file.guideUrls, ["http://guide/a.xml", "http://guide/b.xml"])
        XCTAssertEqual(file.channels.map { $0.name }, ["News One", "Named By Attribute", "Last, With Comma"])
        let first = file.channels[0]
        XCTAssertEqual(first.url, "http://tv/news.m3u8")
        XCTAssertEqual(first.logo, "http://logo/n.png")
        XCTAssertEqual(first.group, "News")
        XCTAssertEqual(first.guideId, "news.one")
        XCTAssertEqual(first.headers, ["User-Agent": "Player/1", "Referer": "http://site/", "Origin": "http://site"])
        let second = file.channels[1]
        XCTAssertEqual(second.url, "https://tv/second.m3u8")
        XCTAssertNil(second.logo)
        XCTAssertNil(second.group)
        XCTAssertNil(second.guideId)
        XCTAssertEqual(second.headers, [:])
        XCTAssertEqual(file.channels[2].url, "http://tv/last.m3u8")
        XCTAssertEqual(readPlaylist("#EXTM3U url-tvg=\"http://guide/c.xml\"\n").guideUrls, ["http://guide/c.xml"])
        XCTAssertEqual(readPlaylist("#EXTM3U\n#EXTVLCOPT:http-user-agent=x\nhttp://tv/a\n").channels, [])
        XCTAssertEqual(readPlaylist("").channels, [])
        XCTAssertEqual(first.toItem(), Item(id: "", name: "News One", type: "TvChannel"))
    }

    func testAttributesAreReadByName() {
        XCTAssertEqual(attributes("#EXTINF:-1 tvg-id=\"a b\" group_title=\"G\",Name"), ["tvg-id": "a b", "group_title": "G"])
        XCTAssertEqual(attributes("no pairs here"), [:])
        XCTAssertEqual(attributes("stray \"quoted\" text"), [:])
    }

    func testOnlyAddressesAPlayerCanOpenAreChannels() {
        XCTAssertTrue(isStream("http://tv/a.m3u8"))
        XCTAssertTrue(isStream("https://tv.example.com:8080/a"))
        XCTAssertFalse(isStream("rtmp://tv/a"))
        XCTAssertFalse(isStream("https://www.youtube.com/watch?v=1"))
        XCTAssertFalse(isStream("https://youtu.be/1"))
        XCTAssertFalse(isStream("https://m.twitch.tv/chan"))
        XCTAssertTrue(isStream("https://notyoutube.example/"))
        XCTAssertFalse(isStream("tv/a.m3u8"))
    }

    func testGuidesComeFromWhatWasEnteredThenFromThePlaylist() {
        XCTAssertEqual(guideAddresses(entered: " http://a ,http://b ", own: ["http://c"]), ["http://a", "http://b"])
        XCTAssertEqual(guideAddresses(entered: "", own: ["1", "2", "3"]), ["1", "2", "3"])
        XCTAssertEqual(guideAddresses(entered: " ", own: ["1", "2", "3", "4"]), [])
        XCTAssertEqual(guideNote(entered: "", own: ["1", "2", "3"]), "")
        XCTAssertEqual(guideNote(entered: "http://a", own: ["1", "2", "3", "4"]), "")
        XCTAssertEqual(guideNote(entered: " ", own: ["1", "2", "3", "4"]), "This playlist names 4 guides, which is too many to load. Enter the guide addresses you want, or tap Add playlist again to add it with no guide.")
    }

    func testGuideTimesAreReadWithOrWithoutAnOffset() {
        let expected = Date(timeIntervalSince1970: 1_767_261_600)
        XCTAssertEqual(parseXmltvTime("20260101100000 +0000"), expected)
        XCTAssertEqual(parseXmltvTime("20260101110000 +0100"), expected)
        XCTAssertEqual(parseXmltvTime(" 20260101100000 "), expected)
        XCTAssertEqual(parseXmltvTime("20260101100000"), expected)
        XCTAssertNil(parseXmltvTime("soon"))
        XCTAssertNil(parseXmltvTime(nil))
    }

    private let guide = """
    <?xml version="1.0"?><tv>
    <programme start="20260101093000 +0000" stop="20260101103000 +0000" channel="news.one"><title lang="en"> Morning News </title><title>Second</title><desc>d</desc></programme>
    <programme start="20260101103000 +0000" stop="20260101113000 +0000" channel="other"><title>Not Wanted</title></programme>
    <programme start="20260101070000 +0000" stop="20260101100000 +0000" channel="news.one"><title>Ended At The Start</title></programme>
    <programme start="20260101130000 +0000" stop="20260101140000 +0000" channel="news.one"><title>Starts At The End</title></programme>
    <programme start="20260101125900 +0000" stop="20260101140000 +0000" channel="news.one"><title>Just Inside</title></programme>
    <programme start="bad" stop="20260101140000 +0000" channel="news.one"><title>Broken</title></programme>
    <programme start="20260101110000 +0000" channel="news.one"><title>No Stop</title></programme>
    <programme start="20260101113000 +0000" stop="20260101120000 +0000" channel="news.one"></programme>
    </tv>
    """

    func testAGuideGivesTheWantedChannelsProgrammesInTheWindow() {
        let start = Date(timeIntervalSince1970: 1_767_261_600)
        let entries = parseXmltv(Data(guide.utf8), wanted: ["newsone"], from: start, to: start.addingTimeInterval(3 * 3600))
        XCTAssertEqual(entries.map { $0.title }, ["Morning News", "Just Inside", ""])
        XCTAssertEqual(entries[0].channel, "newsone")
        XCTAssertEqual(entries[0].start, start.addingTimeInterval(-1800))
        XCTAssertEqual(entries[0].end, start.addingTimeInterval(1800))
        XCTAssertTrue(parseXmltv(Data("not xml".utf8), wanted: ["newsone"], from: start, to: start).isEmpty)
    }

    func testChannelsAreNumberedAndProgramsAttached() {
        let start = Date(timeIntervalSince1970: 1_767_261_600)
        let channels = [PlaylistChannel(name: "A", guideId: "g"), PlaylistChannel(name: "B"), PlaylistChannel(name: "C", guideId: "g")]
        let entries = [
            GuideEntry(channel: "g", start: start, end: start.addingTimeInterval(60), title: "First"),
            GuideEntry(channel: "g", start: start, end: start.addingTimeInterval(120), title: "Duplicate"),
            GuideEntry(channel: "x", start: start, end: start.addingTimeInterval(60), title: "Nobody's"),
            GuideEntry(channel: "g", start: start.addingTimeInterval(60), end: start.addingTimeInterval(120), title: "Second"),
        ]
        let data = playlistData(channels, guide: entries)
        XCTAssertEqual(data.channels.map { $0.id }, ["iptv-0", "iptv-1", "iptv-2"])
        XCTAssertEqual(data.programs.map { $0.name }, ["First", "Second", "First", "Second"])
        XCTAssertEqual(data.programs.map { $0.channelId }, ["iptv-0", "iptv-0", "iptv-2", "iptv-2"])
        XCTAssertEqual(data.programs[0].id, "iptv-0-1767261600")
        XCTAssertEqual(data.programs[0].type, "Program")
        XCTAssertEqual(data.programs[0].startDate, "2026-01-01T10:00:00Z")
        XCTAssertEqual(data.programs[0].endDate, "2026-01-01T10:01:00Z")
        XCTAssertEqual(playlistData([], guide: entries), PlaylistData())
    }

    func testGzipIsToldByItsFirstTwoBytes() {
        XCTAssertTrue(isGzip([0x1f, 0x8b, 8]))
        XCTAssertTrue(isGzip([0x1f, 0x8b]))
        XCTAssertFalse(isGzip([0x1f]))
        XCTAssertFalse(isGzip([0x1f, 0x8c]))
        XCTAssertFalse(isGzip([0x20, 0x8b]))
        XCTAssertFalse(isGzip([]))
    }

    func testTheGzipHeaderIsSteppedOver() {
        let plain: [UInt8] = [0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3]
        XCTAssertEqual(gzipBodyStart(plain), 10)
        XCTAssertEqual(gzipBodyStart(plain + [9, 9]), 10)
        XCTAssertNil(gzipBodyStart(Array(plain.dropLast())))
        var named = plain
        named[3] = 8
        XCTAssertEqual(gzipBodyStart(named + [97, 98, 0, 7]), 13)
        XCTAssertNil(gzipBodyStart(named + [97, 98]))
        XCTAssertNil(gzipBodyStart(named))
        var commented = plain
        commented[3] = 24
        XCTAssertEqual(gzipBodyStart(commented + [97, 0, 98, 99, 0, 7]), 15)
        var extra = plain
        extra[3] = 4
        XCTAssertEqual(gzipBodyStart(extra + [2, 0, 5, 5, 7]), 14)
        XCTAssertEqual(gzipBodyStart(extra + [0, 1] + [UInt8](repeating: 0, count: 256)), 268)
        XCTAssertNil(gzipBodyStart(extra + [2]))
        XCTAssertNil(gzipBodyStart(extra + [9, 0, 5]))
        var checked = plain
        checked[3] = 2
        XCTAssertEqual(gzipBodyStart(checked + [1, 2]), 12)
        XCTAssertNil(gzipBodyStart(checked + [1]))
        var all = plain
        all[3] = 30
        XCTAssertEqual(gzipBodyStart(all + [1, 0, 5, 97, 0, 98, 0, 1, 2]), 19)
    }

    func testAGzippedFileIsUnpackedAndAPlainOneLeftAlone() {
        let packed = Data(base64Encoded: "H4sIAAAAAAAC//NIzcnJBwCCidH3BQAAAA==") ?? Data()
        XCTAssertEqual(String(decoding: unzipped(packed), as: UTF8.self), "Hello")
        XCTAssertEqual(unzipped(Data("#EXTM3U".utf8)), Data("#EXTM3U".utf8))
        XCTAssertEqual(unzipped(Data([0x1f, 0x8b, 8])), Data())
        XCTAssertEqual(unzipped(Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3, 1, 2, 3, 4, 5, 6, 7])), Data())
        XCTAssertEqual(unzipped(Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3, 0xff, 0xff, 1, 2, 3, 4, 5, 6, 7, 8])), Data())
    }

    private func client(enabled: Bool = true, clock: @escaping () -> Date = { Date(timeIntervalSince1970: 1_767_261_600) }) -> (PlaylistClient, FakeTransport, Session) {
        let session = Session(store: MemoryStore())
        session.playlists = [Playlist(name: "Home", playlistUrl: " http://lists/home.m3u ", guideUrl: "")]
        let http = FakeTransport()
        http.answers = [
            ("home.m3u", "#EXTM3U x-tvg-url=\"http://guide/a.xml\"\n#EXTINF:-1 tvg-id=\"news.one\",News One\nhttp://tv/news.m3u8|User-Agent=P\n"),
            ("a.xml", "<tv><programme start=\"20260101100000 +0000\" stop=\"20260101110000 +0000\" channel=\"news.one\"><title>Now</title></programme><programme start=\"20260101223000 +0000\" stop=\"20260101233000 +0000\" channel=\"news.one\"><title>Too Late</title></programme><programme start=\"20260101050000 +0000\" stop=\"20260101060000 +0000\" channel=\"news.one\"><title>Too Early</title></programme><programme start=\"20260101050000 +0000\" stop=\"20260101060100 +0000\" channel=\"news.one\"><title>Earlier</title></programme></tv>"),
        ]
        return (PlaylistClient(session: session, http: http, enabled: enabled, now: clock), http, session)
    }

    func testPlaylistsAreLoadedWithTheirGuideAndKept() async throws {
        let (client, http, session) = client()
        XCTAssertTrue(client.hasPlaylists)
        let data = try await client.load()
        XCTAssertEqual(data.channels.map { $0.id }, ["iptv-0"])
        XCTAssertEqual(data.programs.map { $0.name }, ["Now", "Earlier"])
        XCTAssertEqual(data.guides.map { $0.playlist }, ["Home"])
        XCTAssertEqual(data.guides.map { $0.address }, ["http://guide/a.xml"])
        XCTAssertEqual(data.guides.map { $0.read.channels }, [1])
        XCTAssertEqual(data.guides.map { $0.read.matched }, [1])
        XCTAssertNil(data.guides[0].read.problem)
        XCTAssertEqual(http.requests.map { $0.url }, ["http://lists/home.m3u", "http://guide/a.xml"])
        XCTAssertEqual(http.last.headers, ["User-Agent": "Lamplight"])
        XCTAssertEqual(http.last.timeout, 30)
        _ = try await client.load()
        XCTAssertEqual(http.requests.count, 2)
        client.forget()
        _ = try await client.load()
        XCTAssertEqual(http.requests.count, 4)
        session.playlists = session.playlists + [Playlist(name: "Second", playlistUrl: "http://lists/home.m3u", guideUrl: "http://guide/none.xml")]
        let both = try await client.load()
        XCTAssertEqual(both.channels.map { $0.id }, ["iptv-0", "iptv-1"])
        XCTAssertEqual(http.requests.count, 8)
        session.playlists = []
        XCTAssertFalse(client.hasPlaylists)
    }

    func testAKeptLoadGoesStaleAfterThreeHours() async throws {
        var time = Date(timeIntervalSince1970: 1_767_261_600)
        let (client, http, _) = client(clock: { time })
        _ = try await client.load()
        time = time.addingTimeInterval(3 * 3600 - 1)
        _ = try await client.load()
        XCTAssertEqual(http.requests.count, 2)
        time = time.addingTimeInterval(1)
        _ = try await client.load()
        XCTAssertEqual(http.requests.count, 4)
    }

    func testAGuideThatFailsCostsOnlyTheGuide() async throws {
        let (client, http, _) = client()
        http.failing = ["a.xml"]
        let data = try await client.load()
        XCTAssertEqual(data.channels.count, 1)
        XCTAssertTrue(data.programs.isEmpty)
        XCTAssertEqual(data.guides, [GuideReport(playlist: "Home", address: "http://guide/a.xml", read: GuideRead(problem: "The address answered with error 500."))])
        http.failing = ["home.m3u"]
        client.forget()
        do {
            _ = try await client.load()
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "The server answered with error 500.")
        }
    }

    func testABuildWithoutPlaylistsLoadsNone() async throws {
        let (client, http, _) = client(enabled: false)
        XCTAssertFalse(client.hasPlaylists)
        let data = try await client.load()
        XCTAssertEqual(data, PlaylistData())
        XCTAssertTrue(http.requests.isEmpty)
    }

    func testAPlaylistChannelPlaysFromItsAddress() async throws {
        let (client, http, _) = client()
        let found = try await client.stream(id: "iptv-0")
        XCTAssertEqual(found?.0, Item(id: "iptv-0", name: "News One", type: "TvChannel"))
        XCTAssertEqual(found?.1, localPlan(id: "iptv-0", url: "http://tv/news.m3u8", headers: ["User-Agent": "P"]))
        let missing = try await client.stream(id: "iptv-9")
        XCTAssertNil(missing?.0)
        let count = http.requests.count
        let server = try await client.stream(id: "s1")
        XCTAssertNil(server?.0)
        XCTAssertEqual(http.requests.count, count)
        let file = try await client.fetchPlaylist("http://lists/home.m3u")
        XCTAssertEqual(file.guideUrls, ["http://guide/a.xml"])
        let session = Session(store: MemoryStore())
        XCTAssertEqual(session.playlists, [])
    }
}

final class TrailersTests: XCTestCase {
    func testAYouTubeAddressGivesItsVideoId() {
        XCTAssertEqual(youtubeId("https://www.youtube.com/watch?v=dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        XCTAssertEqual(youtubeId("http://m.youtube.com/watch?feature=x&v=dQw4w9WgXcQ&t=5"), "dQw4w9WgXcQ")
        XCTAssertEqual(youtubeId("https://youtu.be/dQw4w9WgXcQ?t=1"), "dQw4w9WgXcQ")
        XCTAssertEqual(youtubeId("https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        XCTAssertEqual(youtubeId("https://youtube.com/shorts/dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        XCTAssertNil(youtubeId("https://www.youtube.com/watch?v=tooShort"))
        XCTAssertNil(youtubeId("https://www.youtube.com/watch?v=dQw4w9WgXcQtoolong"))
        XCTAssertNil(youtubeId("https://vimeo.com/12345678901"))
        XCTAssertNil(youtubeId("see https://youtu.be/dQw4w9WgXcQ"))
        XCTAssertEqual(youtubeWatchAddress("abc"), "https://www.youtube.com/watch?v=abc")
    }

    func testTheTrailerPageNamesItsVideoAndOrigin() {
        let page = trailerPage("dQw4w9WgXcQ")
        XCTAssertTrue(page.contains("videoId: 'dQw4w9WgXcQ'"))
        XCTAssertTrue(page.contains("origin: 'https://com.etducky.lamplight'"))
        XCTAssertFalse(page.contains("VIDEO_ID"))
        XCTAssertFalse(page.contains("PAGE_ORIGIN"))
    }

    private func withTrailers(_ urls: [String], local: Int = 0) -> Item {
        film().with {
            $0.remoteTrailers = urls.map { RemoteTrailer(url: $0) }
            $0.localTrailerCount = local
        }
    }

    func testATitleOffersATrailerWhenItHasOneToShow() {
        XCTAssertEqual(withTrailers(["plugin://x", " https://youtu.be/dQw4w9WgXcQ ", "http://other"]).webTrailer, "https://youtu.be/dQw4w9WgXcQ")
        XCTAssertEqual(withTrailers(["http://plain"]).webTrailer, "http://plain")
        XCTAssertNil(withTrailers(["plugin://x"]).webTrailer)
        XCTAssertTrue(withTrailers(["http://plain"]).hasTrailer)
        XCTAssertTrue(withTrailers([], local: 1).hasTrailer)
        XCTAssertFalse(withTrailers(["plugin://x"]).hasTrailer)
        XCTAssertFalse(film().hasTrailer)
    }

    func testATrailerOnTheServerIsPreferred() {
        let item = withTrailers(["https://youtu.be/dQw4w9WgXcQ"], local: 1)
        XCTAssertEqual(trailerAction(item, local: [Item(id: ""), Item(id: "t1")]), TrailerAction(playItemId: "t1"))
        XCTAssertEqual(trailerAction(item, local: [Item(id: "")]), TrailerAction(embedId: "dQw4w9WgXcQ", openUrl: "https://youtu.be/dQw4w9WgXcQ"))
        XCTAssertEqual(trailerAction(withTrailers(["https://vimeo.com/1"]), local: []), TrailerAction(openUrl: "https://vimeo.com/1"))
        XCTAssertNil(trailerAction(film(), local: []))
    }

    func testTheMusicQueueStepsWithinItsTracks() {
        var queue = MusicQueue(tracks: [Item(id: "a"), Item(id: "b"), Item(id: "c")], index: 1)
        XCTAssertEqual(queue.current?.id, "b")
        XCTAssertTrue(queue.hasNext)
        XCTAssertTrue(queue.hasPrevious)
        XCTAssertTrue(queue.step(1))
        XCTAssertEqual(queue.current?.id, "c")
        XCTAssertFalse(queue.hasNext)
        XCTAssertFalse(queue.step(1))
        XCTAssertEqual(queue.index, 2)
        XCTAssertTrue(queue.step(-2))
        XCTAssertFalse(queue.hasPrevious)
        XCTAssertFalse(queue.step(-1))
        XCTAssertEqual(queue.current?.id, "a")
        XCTAssertEqual(MusicQueue(tracks: [Item(id: "a"), Item(id: "b")], index: 9).index, 1)
        XCTAssertEqual(MusicQueue(tracks: [Item(id: "a"), Item(id: "b")], index: -3).index, 0)
        XCTAssertNil(MusicQueue().current)
        XCTAssertEqual(MusicQueue(tracks: [], index: 4).index, 0)
        XCTAssertFalse(MusicQueue().hasNext)
        XCTAssertFalse(MusicQueue().hasPrevious)
    }

    func testAlbumsAndTracksAreDescribed() {
        let album = Item(id: "al").with {
            $0.albumArtist = "The Gulls"
            $0.productionYear = 2020
        }
        XCTAssertEqual(albumFacts(album), "The Gulls     2020")
        XCTAssertEqual(albumFacts(Item(id: "al")), "")
        XCTAssertEqual(trackLine(Item(id: "t", name: "Low Tide").with { $0.indexNumber = 3 }, position: 0), "3. Low Tide")
        XCTAssertEqual(trackLine(Item(id: "t", name: "Low Tide"), position: 4), "5. Low Tide")
    }
}
