import XCTest
@testable import LamplightCore

/// Answers requests from a list, first match wins, and keeps what was asked.
final class FakeTransport: HTTPTransport {
    var requests: [HTTPRequest] = []
    var answers: [(String, String)] = []
    var failing: [String] = []
    var failureBody = ""
    var failureStatus = 500
    var headers: [(String, [String: String])] = []

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        if failing.contains(where: { request.address.contains($0) }) {
            throw HTTPStatusError(status: failureStatus, body: Data(failureBody.utf8))
        }
        let text = answers.first { request.address.contains($0.0) }?.1 ?? "{}"
        let sent = headers.first { request.address.contains($0.0) }?.1 ?? [:]
        return HTTPResponse(body: Data(text.utf8), headers: sent)
    }

    var last: HTTPRequest {
        requests[requests.count - 1]
    }
}

final class EmbyServerTests: XCTestCase {
    private func signedIn(_ kind: ServerKind) -> (EmbyServer, FakeTransport, Session) {
        let session = Session(store: MemoryStore())
        session.signIn(Profile(userId: "u1", name: "Ada", token: "tok", serverUrl: "https://a.example", kind: kind))
        let http = FakeTransport()
        return (EmbyServer(session: session, kind: kind, http: http), http, session)
    }

    func testSigningInSavesAProfile() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.answers = [("AuthenticateByName", "{\"AccessToken\": \"tok\", \"User\": {\"Id\": \"u1\", \"Name\": \"Ada\"}}")]
        let server = EmbyServer(session: session, kind: .emby, http: http)
        try await server.login(server: "media.example.com", username: "ada", password: "pw")
        XCTAssertEqual(http.last.method, "POST")
        XCTAssertEqual(http.last.url, "https://media.example.com/emby/Users/AuthenticateByName")
        XCTAssertEqual(http.last.headers["Content-Type"], "application/json")
        XCTAssertNotNil(http.last.headers["X-Emby-Authorization"])
        XCTAssertNil(http.last.headers["Authorization"])
        let body = JSON.parse(http.last.body ?? Data())
        XCTAssertEqual(body["Username"].string, "ada")
        XCTAssertEqual(body["Pw"].string, "pw")
        let expected = Profile(userId: "u1", name: "Ada", token: "tok", serverUrl: "https://media.example.com/emby", kind: .emby, serverName: "media.example.com")
        XCTAssertEqual(session.profiles, [expected])
        XCTAssertTrue(session.isLoggedIn)
    }

    func testJellyfinSignsInWithItsOwnHeader() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.answers = [("AuthenticateByName", "{\"AccessToken\": \"tok\", \"User\": {\"Id\": \"u1\"}}")]
        try await EmbyServer(session: session, kind: .jellyfin, http: http).login(server: "j.example", username: "ada", password: "pw")
        XCTAssertEqual(http.last.url, "https://j.example/Users/AuthenticateByName")
        XCTAssertEqual(http.last.headers["Authorization"]?.hasPrefix("MediaBrowser Client=\"Lamplight\""), true)
        XCTAssertEqual(http.last.headers["Authorization"]?.contains("Token="), false)
        XCTAssertNil(http.last.headers["X-Emby-Authorization"])
        XCTAssertEqual(session.activeName, "ada")
        XCTAssertEqual(session.kind, .jellyfin)
    }

    func testPickingEmbyForAJellyfinServerStillSignsIn() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.answers = [
            ("System/Info/Public", "{\"ProductName\": \"Jellyfin Server\"}"),
            ("/identity", "<MediaContainer machineIdentifier=\"abc\"/>"),
            ("AuthenticateByName", "{\"AccessToken\": \"tok\", \"User\": {\"Id\": \"u1\", \"Name\": \"Ada\"}}")
        ]
        try await EmbyServer(session: session, kind: .emby, http: http).login(server: "j.example/emby", username: "ada", password: "pw")
        XCTAssertEqual(http.requests.count, 2)
        XCTAssertEqual(http.requests[0].method, "GET")
        XCTAssertEqual(http.requests[0].url, "https://j.example/System/Info/Public")
        XCTAssertEqual(http.requests[0].headers, [:])
        XCTAssertEqual(http.last.url, "https://j.example/Users/AuthenticateByName")
        XCTAssertEqual(http.last.headers["Authorization"]?.hasPrefix("MediaBrowser Client=\"Lamplight\""), true)
        XCTAssertNil(http.last.headers["X-Emby-Authorization"])
        let expected = Profile(userId: "u1", name: "Ada", token: "tok", serverUrl: "https://j.example", kind: .jellyfin, serverName: "j.example")
        XCTAssertEqual(session.profiles, [expected])
        XCTAssertEqual(session.kind, .jellyfin)
    }

    func testPickingJellyfinForAnEmbyServerStillSignsIn() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.answers = [
            ("System/Info/Public", "{\"Id\": \"s1\", \"ServerName\": \"Den\"}"),
            ("/identity", "<MediaContainer machineIdentifier=\"abc\"/>"),
            ("AuthenticateByName", "{\"AccessToken\": \"tok\", \"User\": {\"Id\": \"u1\", \"Name\": \"Ada\"}}")
        ]
        try await EmbyServer(session: session, kind: .jellyfin, http: http).login(server: "e.example", username: "ada", password: "pw")
        XCTAssertEqual(http.requests[0].url, "https://e.example/System/Info/Public")
        XCTAssertEqual(http.last.url, "https://e.example/emby/Users/AuthenticateByName")
        XCTAssertEqual(http.last.headers["X-Emby-Authorization"]?.hasPrefix("Emby Client=\"Lamplight\""), true)
        XCTAssertNil(http.last.headers["Authorization"])
        XCTAssertEqual(session.kind, .emby)
        XCTAssertEqual(session.serverUrl, "https://e.example/emby")
    }

    func testAServerThatDoesNotDescribeItselfIsSignedInToAsPicked() async throws {
        for picked in [ServerKind.emby, ServerKind.jellyfin] {
            let session = Session(store: MemoryStore())
            let http = FakeTransport()
            http.failing = ["System/Info/Public"]
            http.answers = [("AuthenticateByName", "{\"AccessToken\": \"tok\", \"User\": {\"Id\": \"u1\"}}")]
            try await EmbyServer(session: session, kind: picked, http: http).login(server: "a.example", username: "ada", password: "pw")
            XCTAssertEqual(http.requests.map(\.url), [
                "https://a.example/System/Info/Public", "https://a.example/identity", http.last.url
            ])
            XCTAssertEqual(session.kind, picked)
        }
    }

    func testAPlexServerAtTheAddressIsReportedWithItsId() async {
        for publicAnswer in ["{}", "not json"] {
            let session = Session(store: MemoryStore())
            let http = FakeTransport()
            http.answers = [
                ("System/Info/Public", publicAnswer),
                ("/identity", "<MediaContainer machineIdentifier=\"abc\"/>"),
                ("AuthenticateByName", "{\"AccessToken\": \"tok\", \"User\": {\"Id\": \"u1\"}}")
            ]
            do {
                try await EmbyServer(session: session, kind: .emby, http: http).login(server: "10.0.0.5:32400", username: "ada", password: "pw")
                XCTFail("expected a failure")
            } catch {
                XCTAssertEqual(error as? PlexAddress, PlexAddress(machineId: "abc"))
                XCTAssertEqual(friendlyMessage(error), "This address is a Plex server. It signs in with a Plex account.")
            }
            XCTAssertEqual(http.last.url, "http://10.0.0.5:32400/identity")
            XCTAssertFalse(session.isLoggedIn)
        }
    }

    func testAccountsAreNotSignedInAtEmby() async {
        let (server, http, _) = signedIn(.emby)
        do {
            _ = try await server.accountServers(username: "ada", password: "pw", addressGiven: true)
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "Emby signs in at its own address.")
        }
        XCTAssertEqual(http.requests.count, 0)
    }

    func testAnAddressThatFailsToSayItIsPlexIsSignedInToAsPicked() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.failing = ["/identity"]
        http.answers = [("AuthenticateByName", "{\"AccessToken\": \"tok\", \"User\": {\"Id\": \"u1\"}}")]
        try await EmbyServer(session: session, kind: .emby, http: http).login(server: "a.example", username: "ada", password: "pw")
        XCTAssertEqual(session.kind, .emby)
    }

    func testAnAnswerWithNoTokenIsNotASignIn() async {
        let session = Session(store: MemoryStore())
        let server = EmbyServer(session: session, kind: .emby, http: FakeTransport())
        do {
            try await server.login(server: "a.example", username: "ada", password: "pw")
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "The server's answer to the sign-in could not be read.")
        }
        XCTAssertFalse(session.isLoggedIn)
    }

    func testLinkCodesAreNotForEmby() async {
        let (server, _, _) = signedIn(.emby)
        XCTAssertFalse(server.usesLinkCode)
        XCTAssertTrue(server.supportsFavorites)
        XCTAssertTrue(server.limitsFrameRate)
        do {
            _ = try await server.requestLinkCode()
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "Emby signs in with a username and password.")
        }
        do {
            try await server.signIn(to: LinkedServer(name: "n", owned: true, token: "t", addresses: [], accountId: "1", accountName: "a"))
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "Emby signs in with a username and password.")
        }
        let linked = try? await server.completeLink(LinkCode(id: "1", code: "c", url: "u"))
        XCTAssertNil(linked)
    }

    func testEmbyRequestsAreSignedAndScopedToTheUser() async throws {
        let (server, http, _) = signedIn(.emby)
        http.answers = [("/Views", "{\"Items\": [{\"Id\": \"lib\", \"Name\": \"Films\"}]}")]
        let views = try await server.views()
        XCTAssertEqual(views.map { $0.name }, ["Films"])
        XCTAssertEqual(http.last.url, "https://a.example/Users/u1/Views")
        XCTAssertEqual(http.last.query["UserId"], "u1")
        XCTAssertEqual(http.last.query["Fields"], "Overview")
        XCTAssertEqual(http.last.query["EnableImageTypes"], "Primary,Backdrop")
        XCTAssertEqual(http.last.headers["X-Emby-Token"], "tok")
        XCTAssertEqual(http.last.headers["X-Emby-Authorization"]?.hasPrefix("Emby Client=\"Lamplight\", Device=\"iPad\", DeviceId=\""), true)
        XCTAssertEqual(http.last.headers["X-Emby-Authorization"]?.hasSuffix("Version=\"1.0\""), true)
        XCTAssertNil(http.last.headers["Authorization"])
        XCTAssertEqual(server.streamHeaders, ["X-Emby-Token": "tok"])
    }

    func testJellyfinRequestsCarryTheTokenInTheIdentity() async throws {
        let (server, http, _) = signedIn(.jellyfin)
        _ = try await server.views()
        XCTAssertEqual(http.last.url, "https://a.example/UserViews")
        XCTAssertEqual(http.last.query["UserId"], "u1")
        XCTAssertEqual(http.last.headers["Authorization"]?.hasSuffix(", Token=\"tok\""), true)
        XCTAssertNil(http.last.headers["X-Emby-Token"])
        XCTAssertEqual(server.streamHeaders["Authorization"], http.last.headers["Authorization"])
        _ = try await server.resume()
        XCTAssertEqual(http.last.url, "https://a.example/UserItems/Resume")
        _ = try await server.item(id: "9")
        XCTAssertEqual(http.last.url, "https://a.example/Items/9")
        try await server.setPlayed(id: "9", played: true)
        XCTAssertEqual(http.last.url, "https://a.example/UserPlayedItems/9")
        try await server.setFavorite(id: "9", favorite: false)
        XCTAssertEqual(http.last.url, "https://a.example/UserFavoriteItems/9")
    }

    func testTheHomeRowsAskForWhatTheyShow() async throws {
        let (server, http, _) = signedIn(.emby)
        _ = try await server.resume()
        XCTAssertEqual(http.last.url, "https://a.example/Users/u1/Items/Resume")
        XCTAssertEqual(http.last.query["Fields"], "Overview,MediaSources,MediaStreams")
        XCTAssertEqual(http.last.query["MediaTypes"], "Video")
        XCTAssertEqual(http.last.query["Limit"], "16")
        _ = try await server.nextUp()
        XCTAssertEqual(http.last.url, "https://a.example/Shows/NextUp")
        XCTAssertEqual(http.last.query["Limit"], "16")
        http.answers = [("/Items/Latest", "[{\"Id\": \"new\"}]")]
        let latest = try await server.latest()
        XCTAssertEqual(latest.map { $0.id }, ["new"])
        XCTAssertEqual(http.last.url, "https://a.example/Users/u1/Items/Latest")
        http.answers = [("/Movies/Recommendations", "[{\"Items\": [{\"Id\": \"r\"}]}]")]
        let shelves = try await server.recommendations()
        XCTAssertEqual(shelves, [Shelf(title: "Recommended", items: [Item(id: "r")])])
        XCTAssertEqual(http.last.query["CategoryLimit"], "3")
        XCTAssertEqual(http.last.query["ItemLimit"], "16")
    }

    func testAGridAsksForOnePage() async throws {
        let (server, http, _) = signedIn(.emby)
        http.answers = [("/Items", "{\"Items\": [{\"Id\": \"1\"}], \"TotalRecordCount\": 200}")]
        let page = try await server.browse(BrowseQuery(parentId: "lib", term: "north"), startIndex: 60, limit: 30)
        XCTAssertEqual(page.totalRecordCount, 200)
        XCTAssertEqual(http.last.url, "https://a.example/Users/u1/Items")
        XCTAssertEqual(http.last.query["StartIndex"], "60")
        XCTAssertEqual(http.last.query["Limit"], "30")
        XCTAssertEqual(http.last.query["ParentId"], "lib")
        XCTAssertEqual(http.last.query["SearchTerm"], "north")
        http.answers = [("/Genres", "{\"Items\": [{\"Name\": \"Drama\"}, {\"Name\": \"Noir\"}]}")]
        let genres = try await server.genres(parentId: "lib")
        XCTAssertEqual(genres, ["Drama", "Noir"])
        XCTAssertEqual(http.last.query["ParentId"], "lib")
        _ = try await server.genres(parentId: nil)
        XCTAssertNil(http.last.query["ParentId"])
    }

    func testATitlePageAsksForItsParts() async throws {
        let (server, http, _) = signedIn(.emby)
        http.answers = [
            ("AdjacentTo", "{\"Items\": [{\"Id\": \"e1\"}, {\"Id\": \"e2\"}, {\"Id\": \"e3\"}]}"),
            ("/Shows/NextUp", "{\"Items\": [{\"Id\": \"up\"}]}"),
        ]
        _ = try await server.item(id: "42")
        XCTAssertEqual(http.last.url, "https://a.example/Users/u1/Items/42")
        _ = try await server.similar(itemId: "42")
        XCTAssertEqual(http.last.url, "https://a.example/Items/42/Similar")
        _ = try await server.seasons(seriesId: "7")
        XCTAssertEqual(http.last.url, "https://a.example/Shows/7/Seasons")
        _ = try await server.episodes(seriesId: "7", seasonId: "8")
        XCTAssertEqual(http.last.url, "https://a.example/Shows/7/Episodes")
        XCTAssertEqual(http.last.query["SeasonId"], "8")
        XCTAssertEqual(http.last.query["Fields"], "Overview,PremiereDate,CommunityRating")
        let next = try await server.nextUpIn(seriesId: "7")
        XCTAssertEqual(next?.id, "up")
        XCTAssertEqual(http.last.query["SeriesId"], "7")
        XCTAssertEqual(http.last.query["Limit"], "1")
        let current = Item(id: "e2", name: "", type: "Episode").with { $0.seriesId = "7" }
        let after = try await server.nextEpisode(after: current)
        XCTAssertEqual(after?.id, "e3")
        XCTAssertEqual(http.last.query["AdjacentTo"], "e2")
        let count = http.requests.count
        let none = try await server.nextEpisode(after: Item(id: "m", name: "", type: "Movie").with { $0.seriesId = "7" })
        XCTAssertNil(none)
        XCTAssertEqual(http.requests.count, count)
        _ = try await server.tracks(albumId: "al")
        XCTAssertEqual(http.last.query["ParentId"], "al")
        XCTAssertEqual(http.last.query["IncludeItemTypes"], "Audio")
        XCTAssertEqual(http.last.query["SortBy"], "ParentIndexNumber,IndexNumber")
    }

    func testWatchedAndFavoriteAreSwitchedOnAndOff() async throws {
        let (server, http, _) = signedIn(.emby)
        try await server.setPlayed(id: "9", played: true)
        XCTAssertEqual(http.last.method, "POST")
        XCTAssertEqual(http.last.url, "https://a.example/Users/u1/PlayedItems/9")
        try await server.setPlayed(id: "9", played: false)
        XCTAssertEqual(http.last.method, "DELETE")
        try await server.setFavorite(id: "9", favorite: true)
        XCTAssertEqual(http.last.method, "POST")
        XCTAssertEqual(http.last.url, "https://a.example/Users/u1/FavoriteItems/9")
        XCTAssertEqual(http.last.headers["X-Emby-Token"], "tok")
    }

    func testPicturesAreAddressedByItem() {
        let (server, _, _) = signedIn(.emby)
        XCTAssertEqual(server.posterUrl(film()), "https://a.example/Items/m1/Images/Primary?maxHeight=720&quality=90")
        XCTAssertEqual(server.posterUrl(episode()), "https://a.example/Items/s1/Images/Primary?maxHeight=720&quality=90")
        XCTAssertEqual(server.wideUrl(episode()), "https://a.example/Items/e1/Images/Primary?maxHeight=480&quality=90")
        XCTAssertEqual(server.wideUrl(film()), "https://a.example/Items/m1/Images/Backdrop?maxWidth=1920&quality=80")
        let track = Item(id: "t1").with { $0.albumId = "al" }
        XCTAssertEqual(server.squareUrl(track), "https://a.example/Items/al/Images/Primary?maxHeight=480&quality=90")
        XCTAssertEqual(server.squareUrl(film()), "https://a.example/Items/m1/Images/Primary?maxHeight=480&quality=90")
    }

    func testABackdropIsBorrowedWhenAnItemHasNone() {
        let (server, _, _) = signedIn(.emby)
        func owner(_ item: Item) -> String {
            server.backdropUrl(item).components(separatedBy: "/Items/")[1].components(separatedBy: "/")[0]
        }
        XCTAssertEqual(owner(film().with { $0.backdropImageTags = ["tag"]; $0.parentBackdropItemId = "p" }), "m1")
        XCTAssertEqual(owner(episode().with { $0.parentBackdropItemId = "p" }), "p")
        XCTAssertEqual(owner(episode()), "s1")
        XCTAssertEqual(owner(film()), "m1")
    }

    func testPicturesFromTheRequestsServerUseTheirOwnAddresses() {
        let (server, _, _) = signedIn(.emby)
        let remote = film().with { $0.remoteArt = ArtPaths(poster: "https://img/p", wide: "https://img/w", backdrop: "https://img/b") }
        XCTAssertEqual(server.posterOf(remote), "https://img/p")
        XCTAssertEqual(server.wideOf(remote), "https://img/w")
        XCTAssertEqual(server.backdropOf(remote), "https://img/b")
        XCTAssertEqual(server.posterOf(film()), server.posterUrl(film()))
        XCTAssertEqual(server.wideOf(film()), server.wideUrl(film()))
        XCTAssertEqual(server.backdropOf(film()), server.backdropUrl(film()))
    }
}

final class PlexServerTests: XCTestCase {
    private func signedIn() -> (PlexServer, FakeTransport, Session) {
        let session = Session(store: MemoryStore())
        session.signIn(Profile(userId: "p1", name: "Ada", token: "tok", serverUrl: "http://home", kind: .plex, serverName: "Den"))
        let http = FakeTransport()
        return (PlexServer(session: session, http: http), http, session)
    }

    func testALinkCodeIsAskedOfPlexItself() async throws {
        let (server, http, _) = signedIn()
        http.answers = [("/pins", "{\"id\": 77, \"code\": \"ABCD\"}")]
        let link = try await server.requestLinkCode()
        XCTAssertEqual(link, LinkCode(id: "77", code: "ABCD", url: "plex.tv/link"))
        XCTAssertEqual(http.last.method, "POST")
        XCTAssertEqual(http.last.url, "https://plex.tv/api/v2/pins")
        XCTAssertEqual(http.last.headers["Accept"], "application/json")
        XCTAssertEqual(http.last.headers["X-Plex-Product"], "Lamplight")
        XCTAssertEqual(http.last.headers["X-Plex-Device-Name"], "iPad")
        XCTAssertNil(http.last.headers["X-Plex-Token"])
        XCTAssertTrue(server.usesLinkCode)
        XCTAssertFalse(server.supportsFavorites)
        XCTAssertFalse(server.limitsFrameRate)
    }

    func testTheLinkIsNotCompleteUntilTheCodeIsEntered() async throws {
        let (server, http, _) = signedIn()
        let link = LinkCode(id: "77", code: "ABCD", url: "plex.tv/link")
        let waiting = try await server.completeLink(link)
        XCTAssertNil(waiting)
        XCTAssertEqual(http.requests.count, 1)
        XCTAssertEqual(http.last.url, "https://plex.tv/api/v2/pins/77")
        XCTAssertEqual(http.last.query["code"], "ABCD")
        http.answers = [("/pins/77", "{\"authToken\": \"\"}")]
        let stillWaiting = try await server.completeLink(link)
        XCTAssertNil(stillWaiting)
    }

    private let account = "{\"authToken\": \"acct\", \"id\": 5, \"title\": \"Ada\"}"
    private let twoServers = """
    [{"name": "Den", "provides": "server", "clientIdentifier": "d1", "connections": [{"uri": "http://home", "local": true}]},
     {"name": "Loft", "provides": "server", "clientIdentifier": "l1", "connections": [{"uri": "http://loft", "local": true}]}]
    """

    func testAnAccountSignsInAtPlexWithItsPasswordInTheBody() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.answers = [("/users/signin", account), ("/resources", twoServers)]
        let servers = try await PlexServer(session: session, http: http).accountServers(username: "ada@example.com", password: "p&w d", addressGiven: true)
        let den = LinkedServer(name: "Den", owned: true, token: "acct", addresses: ["http://home"], accountId: "5", accountName: "Ada", id: "d1")
        let loft = LinkedServer(name: "Loft", owned: true, token: "acct", addresses: ["http://loft"], accountId: "5", accountName: "Ada", id: "l1")
        XCTAssertEqual(servers, [den, loft])
        XCTAssertEqual(http.requests.count, 2)
        let sent = http.requests[0]
        XCTAssertEqual(sent.method, "POST")
        XCTAssertEqual(sent.url, "https://plex.tv/api/v2/users/signin")
        XCTAssertEqual(sent.query, [:])
        XCTAssertEqual(sent.headers["Content-Type"], "application/x-www-form-urlencoded")
        XCTAssertEqual(sent.headers["Accept"], "application/json")
        XCTAssertEqual(sent.headers["X-Plex-Product"], "Lamplight")
        XCTAssertNil(sent.headers["X-Plex-Token"])
        XCTAssertEqual(String(decoding: sent.body ?? Data(), as: UTF8.self), "login=ada%40example.com&password=p%26w%20d&rememberMe=true")
        XCTAssertEqual(http.last.url, "https://plex.tv/api/v2/resources")
        XCTAssertEqual(http.last.query, ["includeHttps": "1", "includeRelay": "1"])
        XCTAssertEqual(http.last.headers["X-Plex-Token"], "acct")
        XCTAssertFalse(session.isLoggedIn)
    }

    func testARefusedAccountSaysWhatToDoNext() async {
        let cases: [(Int, String, Bool, String)] = [
            (401, "{\"errors\":[{\"code\":1029}]}", true, "This Plex account uses two-step verification. Use a Plex link code to sign in."),
            (401, "{\"errors\":[{\"code\":1001}]}", true, "Plex did not accept that sign-in. Check the email and password, or use a Plex link code."),
            (401, "", false, "Plex did not accept that sign-in. For Emby or Jellyfin, give the server address as well."),
            (429, "", true, "Plex answered with error 429.")
        ]
        for (status, body, addressGiven, expected) in cases {
            let http = FakeTransport()
            http.failing = ["/users/signin"]
            http.failureStatus = status
            http.failureBody = body
            do {
                _ = try await PlexServer(session: Session(store: MemoryStore()), http: http).accountServers(username: "a", password: "b", addressGiven: addressGiven)
                XCTFail("expected a failure")
            } catch {
                XCTAssertEqual(friendlyMessage(error), expected)
            }
            XCTAssertEqual(http.requests.count, 1)
        }
    }

    func testAnAccountAnswerWithNoTokenIsNotASignIn() async {
        for answer in ["{}", "{\"authToken\": \"\"}"] {
            let http = FakeTransport()
            http.answers = [("/users/signin", answer)]
            do {
                _ = try await PlexServer(session: Session(store: MemoryStore()), http: http).accountServers(username: "a", password: "b", addressGiven: true)
                XCTFail("expected a failure")
            } catch {
                XCTAssertEqual(friendlyMessage(error), "Plex's answer to the sign-in could not be read.")
            }
            XCTAssertEqual(http.requests.count, 1)
        }
    }

    func testPlexDoesNotSignInAtAnAddress() async {
        let (server, http, _) = signedIn()
        do {
            try await server.login(server: "a.example", username: "ada", password: "pw")
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "Plex signs in with a Plex account or a link code.")
        }
        XCTAssertEqual(http.requests.count, 0)
    }

    /// One sign-in for every kind of server: both clients share a session and a transport, as in the app.
    private func typed(_ server: String, _ http: FakeTransport, _ session: Session) async throws -> [LinkedServer]? {
        let direct = EmbyServer(session: session, kind: .emby, http: http)
        let plex = PlexServer(session: session, http: http)
        return try await signInAnywhere(direct: direct, plex: plex, server: server, username: "ada", password: "pw")
    }

    func testAnAddressSignsInThereWithoutAskingPlex() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.answers = [
            ("System/Info/Public", "{\"ProductName\": \"Jellyfin Server\"}"),
            ("AuthenticateByName", "{\"AccessToken\": \"tok\", \"User\": {\"Id\": \"u1\"}}")
        ]
        let offered = try await typed("j.example", http, session)
        XCTAssertNil(offered)
        XCTAssertEqual(session.kind, .jellyfin)
        XCTAssertEqual(http.requests.map(\.url), ["https://j.example/System/Info/Public", "https://j.example/Users/AuthenticateByName"])
    }

    func testARefusedPasswordAtAnAddressIsNotTakenToPlex() async {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.answers = [("System/Info/Public", "{\"Id\": \"s1\"}")]
        http.failing = ["AuthenticateByName"]
        http.failureStatus = 401
        do {
            _ = try await typed("e.example", http, session)
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "The server did not accept that sign-in. Check the username and password.")
        }
        XCTAssertEqual(http.requests.count, 2)
        XCTAssertFalse(session.isLoggedIn)
    }

    func testNoAddressSignsInToThePlexAccountAndItsOnlyServer() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.answers = [
            ("/users/signin", account),
            ("/resources", "[{\"name\": \"Den\", \"provides\": \"server\", \"connections\": [{\"uri\": \"http://home\"}]}]")
        ]
        let offered = try await typed("  ", http, session)
        XCTAssertNil(offered)
        XCTAssertEqual(http.requests.map(\.url), ["https://plex.tv/api/v2/users/signin", "https://plex.tv/api/v2/resources", "http://home/identity"])
        XCTAssertEqual(session.kind, .plex)
        XCTAssertEqual(session.serverUrl, "http://home")
    }

    func testAPlexServersAddressSignsInToThatServerOfTheAccount() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.answers = [
            ("10.0.0.5:32400/identity", "<MediaContainer machineIdentifier=\"l1\"/>"),
            ("/users/signin", account),
            ("/resources", twoServers)
        ]
        let offered = try await typed("10.0.0.5:32400", http, session)
        XCTAssertNil(offered)
        XCTAssertEqual(http.requests.map(\.url), [
            "http://10.0.0.5:32400/System/Info/Public", "http://10.0.0.5:32400/identity",
            "https://plex.tv/api/v2/users/signin", "https://plex.tv/api/v2/resources", "http://loft/identity"
        ])
        XCTAssertEqual(session.profiles.map(\.serverName), ["Loft"])
        XCTAssertEqual(session.kind, .plex)
    }

    func testSeveralServersOrNoneAreOfferedAndNothingIsSignedIn() async throws {
        for (resources, names) in [(twoServers, ["Den", "Loft"]), ("[]", [])] {
            let session = Session(store: MemoryStore())
            let http = FakeTransport()
            http.answers = [
                ("10.0.0.5:32400/identity", "<MediaContainer machineIdentifier=\"zz\"/>"),
                ("/users/signin", account),
                ("/resources", resources)
            ]
            let offered = try await typed("10.0.0.5:32400", http, session)
            XCTAssertEqual(offered?.map(\.name), names)
            XCTAssertEqual(http.last.url, "https://plex.tv/api/v2/resources")
            XCTAssertFalse(session.isLoggedIn)
        }
    }

    func testARefusalFromPlexIsWordedByWhetherAnAddressWasGiven() async {
        let wanted = [
            ("", "Plex did not accept that sign-in. For Emby or Jellyfin, give the server address as well."),
            ("10.0.0.5:32400", "Plex did not accept that sign-in. Check the email and password, or use a Plex link code.")
        ]
        for (server, expected) in wanted {
            let http = FakeTransport()
            http.answers = [("/identity", "<MediaContainer machineIdentifier=\"l1\"/>")]
            http.failing = ["/users/signin"]
            http.failureStatus = 401
            do {
                _ = try await typed(server, http, Session(store: MemoryStore()))
                XCTFail("expected a failure")
            } catch {
                XCTAssertEqual(friendlyMessage(error), expected)
            }
        }
    }

    func testACompletedLinkListsTheAccountsServers() async throws {
        let (server, http, _) = signedIn()
        http.answers = [
            ("/pins/77", "{\"authToken\": \"acct\"}"),
            ("/user", "{\"id\": 5, \"title\": \"Ada\"}"),
            ("/resources", "[{\"name\": \"Den\", \"provides\": \"server\", \"connections\": [{\"uri\": \"http://home\", \"local\": true}]}]"),
        ]
        let servers = try await server.completeLink(LinkCode(id: "77", code: "ABCD", url: "plex.tv/link"))
        let expected = LinkedServer(name: "Den", owned: true, token: "acct", addresses: ["http://home"], accountId: "5", accountName: "Ada")
        XCTAssertEqual(servers, [expected])
        XCTAssertEqual(http.last.query, ["includeHttps": "1", "includeRelay": "1"])
        XCTAssertEqual(http.last.headers["X-Plex-Token"], "acct")
    }

    func testSignInUsesTheFirstAddressThatAnswers() async throws {
        let session = Session(store: MemoryStore())
        let http = FakeTransport()
        http.failing = ["http://home"]
        let server = PlexServer(session: session, http: http)
        let linked = LinkedServer(name: "Den", owned: true, token: "tok", addresses: ["http://home", "https://remote", "https://relay"], accountId: "5", accountName: "Ada")
        try await server.signIn(to: linked)
        XCTAssertEqual(http.requests.map { $0.url }, ["http://home/identity", "https://remote/identity"])
        XCTAssertEqual(http.last.headers["X-Plex-Token"], "tok")
        XCTAssertEqual(http.last.timeout, 4)
        let expected = Profile(userId: "plex-5-Den", name: "Ada", token: "tok", serverUrl: "https://remote", kind: .plex, serverName: "Den")
        XCTAssertEqual(session.profiles, [expected])
    }

    func testAServerThatNeverAnswersIsReported() async {
        let http = FakeTransport()
        http.failing = ["identity"]
        let server = PlexServer(session: Session(store: MemoryStore()), http: http)
        do {
            try await server.signIn(to: LinkedServer(name: "Den", owned: true, token: "t", addresses: ["http://home"], accountId: "5", accountName: "Ada"))
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "Can't reach Den. It may be offline, or its remote access may be off.")
        }
        do {
            try await server.login(server: "a", username: "b", password: "c")
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "Plex signs in with a Plex account or a link code.")
        }
    }

    func testOnDeckSplitsIntoResumeAndNextUp() async throws {
        let (server, http, _) = signedIn()
        http.answers = [("/library/onDeck", "{\"MediaContainer\": {\"Metadata\": [{\"ratingKey\": \"1\", \"viewOffset\": 500}, {\"ratingKey\": \"2\"}]}}")]
        let resume = try await server.resume()
        XCTAssertEqual(resume.map { $0.id }, ["1"])
        let nextUp = try await server.nextUp()
        XCTAssertEqual(nextUp.map { $0.id }, ["2"])
        XCTAssertEqual(http.last.url, "http://home/library/onDeck")
        XCTAssertEqual(http.last.query, ["X-Plex-Container-Start": "0", "X-Plex-Container-Size": "16"])
        XCTAssertEqual(http.last.headers["X-Plex-Token"], "tok")
        XCTAssertEqual(http.last.headers["Accept"], "application/json")
        XCTAssertEqual(http.last.headers["X-Plex-Platform"], "iOS")
        XCTAssertEqual(server.streamHeaders["X-Plex-Token"], "tok")
        XCTAssertNil(server.streamHeaders["Accept"])
        _ = try await server.latest()
        XCTAssertEqual(http.last.url, "http://home/library/recentlyAdded")
    }

    func testSectionsBecomeLibrariesAndGridsUseTheirType() async throws {
        let (server, http, _) = signedIn()
        http.answers = [
            ("/library/sections/2/genre", "{\"MediaContainer\": {\"Directory\": [{\"key\": \"55\", \"title\": \"Drama\"}]}}"),
            ("/library/sections/2/all", "{\"MediaContainer\": {\"size\": 1, \"totalSize\": 80, \"Metadata\": [{\"ratingKey\": \"9\", \"type\": \"show\"}]}}"),
            ("/library/sections", "{\"MediaContainer\": {\"Directory\": [{\"key\": \"1\", \"title\": \"Films\", \"type\": \"movie\"}, {\"key\": \"2\", \"title\": \"Shows\", \"type\": \"show\"}, {\"key\": \"3\", \"type\": \"photo\"}]}}"),
        ]
        let page = try await server.browse(BrowseQuery(parentId: "2", filter: ItemFilter(genre: "Drama")), startIndex: 20, limit: 10)
        XCTAssertEqual(http.requests.map { $0.url }, ["http://home/library/sections", "http://home/library/sections/2/all"])
        XCTAssertEqual(page.items.map { $0.id }, ["9"])
        XCTAssertEqual(page.totalRecordCount, 80)
        XCTAssertEqual(http.last.query["type"], "2")
        XCTAssertNil(http.last.query["genre"])
        XCTAssertEqual(http.last.query["X-Plex-Container-Start"], "20")
        XCTAssertEqual(http.last.query["X-Plex-Container-Size"], "10")
        let genres = try await server.genres(parentId: "2")
        XCTAssertEqual(genres, ["Drama"])
        _ = try await server.browse(BrowseQuery(parentId: "2", filter: ItemFilter(genre: "Drama")), startIndex: 0, limit: 10)
        XCTAssertEqual(http.last.query["genre"], "55")
        XCTAssertEqual(http.requests.count, 4)
        let views = try await server.views()
        XCTAssertEqual(views.map { $0.name }, ["Films", "Shows"])
        let none = try await server.genres(parentId: nil)
        XCTAssertEqual(none, [])
    }

    func testAGridWithNoTotalCountsWhatCame() async throws {
        let (server, http, _) = signedIn()
        http.answers = [("/library/all", "{\"MediaContainer\": {\"size\": 3, \"Metadata\": [{\"ratingKey\": \"9\"}]}}")]
        let page = try await server.browse(BrowseQuery(parentId: nil), startIndex: 0, limit: 10)
        XCTAssertEqual(page.totalRecordCount, 3)
        XCTAssertEqual(http.last.url, "http://home/library/all")
        XCTAssertEqual(http.requests.count, 1)
    }

    func testSearchAcrossTheServerComesInOneAnswer() async throws {
        let (server, http, _) = signedIn()
        http.answers = [("/hubs/search", "{\"MediaContainer\": {\"Hub\": [{\"Metadata\": [{\"ratingKey\": \"1\", \"type\": \"movie\"}, {\"ratingKey\": \"2\", \"type\": \"artist\"}]}, {\"Metadata\": [{\"ratingKey\": \"3\", \"type\": \"episode\"}, {\"ratingKey\": \"4\", \"type\": \"show\"}]}]}}")]
        let page = try await server.browse(BrowseQuery(parentId: nil, term: " north "), startIndex: 0, limit: 60)
        XCTAssertEqual(page.items.map { $0.id }, ["1", "3", "4"])
        XCTAssertEqual(page.totalRecordCount, 3)
        XCTAssertEqual(http.last.query, ["query": "north", "limit": "30"])
        let later = try await server.browse(BrowseQuery(parentId: nil, term: "north"), startIndex: 1, limit: 60)
        XCTAssertEqual(later, ItemsPage())
        XCTAssertEqual(http.requests.count, 1)
        _ = try await server.browse(BrowseQuery(parentId: "1", term: "north"), startIndex: 0, limit: 60)
        XCTAssertEqual(http.last.url, "http://home/library/sections/1/all")
        XCTAssertEqual(http.last.query["title"], "north")
        _ = try await server.browse(BrowseQuery(parentId: nil, term: "  "), startIndex: 0, limit: 60)
        XCTAssertEqual(http.last.url, "http://home/library/all")
    }

    func testSuggestionsAreTheBestOfWhatIsUnwatched() async throws {
        let (server, http, _) = signedIn()
        let empty = try await server.recommendations()
        XCTAssertEqual(empty, [])
        XCTAssertEqual(http.last.query["sort"], "rating:desc")
        XCTAssertEqual(http.last.query["unwatched"], "1")
        XCTAssertEqual(http.last.query["type"], "1")
        XCTAssertEqual(http.last.query["X-Plex-Container-Size"], "16")
        http.answers = [("/library/all", "{\"MediaContainer\": {\"Metadata\": [{\"ratingKey\": \"1\"}]}}")]
        let shelves = try await server.recommendations()
        XCTAssertEqual(shelves.map { $0.title }, ["Top rated and unwatched"])
        XCTAssertEqual(shelves.first?.items.map { $0.id }, ["1"])
    }

    func testATitlePageAsksForItsParts() async throws {
        let (server, http, _) = signedIn()
        http.answers = [
            ("/allLeaves", "{\"MediaContainer\": {\"Metadata\": [{\"ratingKey\": \"e1\", \"viewCount\": 1}, {\"ratingKey\": \"e2\"}, {\"ratingKey\": \"e3\"}]}}"),
            ("/library/metadata/42", "{\"MediaContainer\": {\"Metadata\": [{\"ratingKey\": \"42\", \"type\": \"movie\"}]}}"),
        ]
        let item = try await server.item(id: "42")
        XCTAssertEqual(item.id, "42")
        XCTAssertEqual(http.last.query, ["includeMarkers": "1"])
        _ = try await server.similar(itemId: "42")
        XCTAssertEqual(http.last.url, "http://home/library/metadata/42/similar")
        _ = try await server.seasons(seriesId: "7")
        XCTAssertEqual(http.last.url, "http://home/library/metadata/7/children")
        _ = try await server.episodes(seriesId: "7", seasonId: "8")
        XCTAssertEqual(http.last.url, "http://home/library/metadata/8/children")
        _ = try await server.tracks(albumId: "al")
        XCTAssertEqual(http.last.url, "http://home/library/metadata/al/children")
        let next = try await server.nextUpIn(seriesId: "7")
        XCTAssertEqual(next?.id, "e2")
        XCTAssertEqual(http.last.url, "http://home/library/metadata/7/allLeaves")
        let current = Item(id: "e2", name: "", type: "Episode").with { $0.seriesId = "7" }
        let after = try await server.nextEpisode(after: current)
        XCTAssertEqual(after?.id, "e3")
        let none = try await server.nextEpisode(after: Item(id: "m", name: "", type: "Movie"))
        XCTAssertNil(none)
    }

    func testATitleTheServerLostIsReported() async {
        let (server, _, _) = signedIn()
        do {
            _ = try await server.item(id: "gone")
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(friendlyMessage(error), "The server no longer has that title.")
        }
    }

    func testWatchedIsScrobbledAndFavoritesDoNothing() async throws {
        let (server, http, _) = signedIn()
        try await server.setPlayed(id: "9", played: true)
        XCTAssertEqual(http.last.url, "http://home/:/scrobble")
        XCTAssertEqual(http.last.query, ["identifier": "com.plexapp.plugins.library", "key": "9"])
        try await server.setPlayed(id: "9", played: false)
        XCTAssertEqual(http.last.url, "http://home/:/unscrobble")
        try await server.setFavorite(id: "9", favorite: true)
        XCTAssertEqual(http.requests.count, 2)
    }

    func testPicturesAreResizedByTheServer() {
        let (server, _, _) = signedIn()
        let item = film().with { $0.art = ArtPaths(poster: "/p", wide: "/w", backdrop: "/b") }
        XCTAssertEqual(server.posterUrl(item), "http://home/photo/:/transcode?X-Plex-Token=tok&height=720&minSize=1&url=%2Fp&width=720")
        XCTAssertEqual(server.squareUrl(item), server.posterUrl(item))
        XCTAssertEqual(server.wideUrl(item), "http://home/photo/:/transcode?X-Plex-Token=tok&height=960&minSize=1&url=%2Fw&width=960")
        XCTAssertEqual(server.backdropUrl(item), "http://home/photo/:/transcode?X-Plex-Token=tok&height=1920&minSize=1&url=%2Fb&width=1920")
        let noWide = film().with { $0.art = ArtPaths(poster: nil, wide: nil, backdrop: "/b") }
        XCTAssertTrue(server.wideUrl(noWide).contains("url=%2Fb"))
        XCTAssertEqual(server.posterUrl(noWide), "")
        XCTAssertEqual(server.backdropUrl(film()), "")
    }
}
