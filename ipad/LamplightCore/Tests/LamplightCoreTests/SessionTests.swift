import XCTest
@testable import LamplightCore

final class SessionTests: XCTestCase {
    private func ada() -> Profile {
        Profile(userId: "u1", name: "Ada", token: "t1", serverUrl: "https://a.example/emby", kind: .emby, serverName: "a.example")
    }

    private func ben() -> Profile {
        Profile(userId: "u2", name: "Ben", token: "t2", serverUrl: "https://b.example", kind: .plex, serverName: "Den")
    }

    func testANewSessionIsSignedOut() {
        let session = Session(store: MemoryStore())
        XCTAssertFalse(session.isLoggedIn)
        XCTAssertTrue(session.profiles.isEmpty)
        XCTAssertEqual(session.kind, .emby)
        XCTAssertEqual(session.activeName, "")
        XCTAssertEqual(session.menuOrder, [])
    }

    func testSigningInSavesAndActivatesTheProfile() {
        let session = Session(store: MemoryStore())
        session.signIn(ada())
        XCTAssertTrue(session.isLoggedIn)
        XCTAssertEqual(session.userId, "u1")
        XCTAssertEqual(session.token, "t1")
        XCTAssertEqual(session.serverUrl, "https://a.example/emby")
        XCTAssertEqual(session.kind, .emby)
        XCTAssertEqual(session.activeName, "Ada")
        XCTAssertEqual(session.profiles, [ada()])
    }

    func testSigningInAgainReplacesTheSameUser() {
        let session = Session(store: MemoryStore())
        session.signIn(ada())
        session.signIn(ben())
        var renewed = ada()
        renewed.token = "t9"
        session.signIn(renewed)
        XCTAssertEqual(session.profiles, [ben(), renewed])
        XCTAssertEqual(session.token, "t9")
    }

    func testSwitchingActivatesAnotherSavedProfile() {
        let session = Session(store: MemoryStore())
        session.signIn(ada())
        session.signIn(ben())
        XCTAssertEqual(session.kind, .plex)
        XCTAssertEqual(session.activeName, "Ben")
        session.activate(ada())
        XCTAssertEqual(session.kind, .emby)
        XCTAssertEqual(session.activeName, "Ada")
        XCTAssertEqual(session.profiles.count, 2)
    }

    func testSigningOutForgetsOnlyTheActiveProfile() {
        let session = Session(store: MemoryStore())
        session.signIn(ada())
        session.signIn(ben())
        session.signOut()
        XCTAssertEqual(session.profiles, [ada()])
        XCTAssertFalse(session.isLoggedIn)
        XCTAssertEqual(session.userId, "")
    }

    func testTheDeviceIdIsMadeOnceAndKept() {
        let store = MemoryStore()
        let first = Session(store: store).deviceId
        XCTAssertFalse(first.isEmpty)
        XCTAssertEqual(Session(store: store).deviceId, first)
        XCTAssertNotEqual(Session(store: MemoryStore()).deviceId, first)
    }

    func testListsAreSavedOneEntryToALine() {
        let session = Session(store: MemoryStore())
        session.menuOrder = ["search", "discover"]
        XCTAssertEqual(session.menuOrder, ["search", "discover"])
        session.menuOrder = []
        XCTAssertEqual(session.menuOrder, [])
    }

    func testPlaybackDefaultsAreKept() {
        let session = Session(store: MemoryStore())
        XCTAssertEqual(session.trackDefaults, TrackDefaults())
        session.trackDefaults = TrackDefaults(audio: "English", subtitles: "Off")
        XCTAssertEqual(session.trackDefaults, TrackDefaults(audio: "English", subtitles: "Off"))
    }

    func testAProfileSaysWhereItIs() {
        XCTAssertEqual(ben().place, "Plex, Den")
        XCTAssertEqual(Profile(userId: "u", name: "n", token: "t").place, "Emby")
        XCTAssertEqual(ServerKind.jellyfin.label, "Jellyfin")
        XCTAssertEqual(ServerKind.allCases.map { $0.label }, ["Emby", "Jellyfin", "Plex"])
    }

    func testAnAddressGetsASchemeAndEmbyItsPath() {
        XCTAssertEqual(normalizeServerUrl("media.example.com", kind: .emby), "https://media.example.com/emby")
        XCTAssertEqual(normalizeServerUrl(" media.example.com/ ", kind: .jellyfin), "https://media.example.com")
        XCTAssertEqual(normalizeServerUrl("media.example.com:443", kind: .jellyfin), "https://media.example.com:443")
        XCTAssertEqual(normalizeServerUrl("10.0.0.5:8096", kind: .jellyfin), "http://10.0.0.5:8096")
        XCTAssertEqual(normalizeServerUrl("10.0.0.5:8096/emby", kind: .emby), "http://10.0.0.5:8096/emby")
        XCTAssertEqual(normalizeServerUrl("https://a.example/Emby//", kind: .emby), "https://a.example/emby")
        XCTAssertEqual(normalizeServerUrl("http://a.example", kind: .plex), "http://a.example")
        XCTAssertEqual(normalizeServerUrl("a.example/emby", kind: .jellyfin), "https://a.example")
        XCTAssertEqual(normalizeServerUrl("a.example/path:9", kind: .plex), "https://a.example/path:9")
    }

    func testAsksAServerWhatItIsAtTheSameAddressForEmbyAndJellyfin() {
        XCTAssertEqual(publicInfoUrl("media.example.com"), "https://media.example.com/System/Info/Public")
        XCTAssertEqual(publicInfoUrl("media.example.com/emby/"), "https://media.example.com/System/Info/Public")
        XCTAssertEqual(publicInfoUrl(" 10.0.0.5:8096 "), "http://10.0.0.5:8096/System/Info/Public")
    }

    func testKnowsAPlexServerByItsOwnAnswer() {
        XCTAssertEqual(plexIdentityUrl("10.0.0.5:32400/"), "http://10.0.0.5:32400/identity")
        XCTAssertEqual(plexIdentityUrl("media.example.com/emby"), "https://media.example.com/identity")
        XCTAssertEqual(plexMachineId("<MediaContainer size=\"0\" machineIdentifier=\"abc-1\" version=\"1.40\"/>"), "abc-1")
        XCTAssertNil(plexMachineId("<MediaContainer machineIdentifier=\"\"/>"))
        XCTAssertNil(plexMachineId("<html>Not found</html>"))
        XCTAssertNil(plexMachineId(""))
        XCTAssertEqual(PlexAddress(machineId: "abc-1").machineId, "abc-1")
    }

    func testOffersTheServerAtTheAddressWhenTheAccountCanUseItAndEveryServerOtherwise() {
        func server(_ name: String, _ id: String) -> LinkedServer {
            LinkedServer(name: name, owned: true, token: "t", addresses: ["a"], accountId: "1", accountName: "Ada", id: id)
        }
        let all = [server("Den", "d1"), server("Loft", "l1"), server("Old", "")]
        XCTAssertEqual(serversAt(all, machineId: "l1").map(\.name), ["Loft"])
        XCTAssertEqual(serversAt(all, machineId: "").map(\.name), ["Den", "Loft", "Old"])
        XCTAssertEqual(serversAt(all, machineId: "zz").map(\.name), ["Den", "Loft", "Old"])
        XCTAssertEqual(serversAt([], machineId: "d1"), [])
        XCTAssertEqual(LinkedServer(name: "Den", owned: true, token: "t", addresses: [], accountId: "1", accountName: "Ada").id, "")
    }

    func testSaysWhyPlexDidNotSignAnAccountIn() {
        let twoStep = "{\"errors\":[{\"code\":1029,\"status\":401}]}"
        XCTAssertEqual(plexSignInProblem(status: 401, body: twoStep, addressGiven: true), "This Plex account uses two-step verification. Use a Plex link code to sign in.")
        XCTAssertEqual(plexSignInProblem(status: 401, body: twoStep, addressGiven: false), "This Plex account uses two-step verification. Use a Plex link code to sign in.")
        XCTAssertEqual(plexSignInProblem(status: 401, body: "", addressGiven: true), "Plex did not accept that sign-in. Check the email and password, or use a Plex link code.")
        XCTAssertEqual(plexSignInProblem(status: 401, body: "", addressGiven: false), "Plex did not accept that sign-in. For Emby or Jellyfin, give the server address as well.")
        XCTAssertEqual(plexSignInProblem(status: 429, body: twoStep, addressGiven: true), "Plex answered with error 429.")
        XCTAssertEqual(plexSignInProblem(status: 400, body: "", addressGiven: false), "Plex answered with error 400.")
    }

    func testAFormBodyKeepsItsOrderAndEncodesWhatItCarries() {
        let body = formBody([("login", "ada@example.com"), ("password", "p&w=d +"), ("rememberMe", "true")])
        XCTAssertEqual(String(decoding: body, as: UTF8.self), "login=ada%40example.com&password=p%26w%3Dd%20%2B&rememberMe=true")
        XCTAssertEqual(formBody([]), Data())
    }

    func testTellsADescriptionThatNamesNoKindFromOneThatDoes() {
        XCTAssertTrue(saysNothing(product: "", id: ""))
        XCTAssertFalse(saysNothing(product: "", id: "a"))
        XCTAssertFalse(saysNothing(product: "Jellyfin Server", id: ""))
        XCTAssertFalse(saysNothing(product: "Jellyfin Server", id: "a"))
    }

    func testAServerIsTheKindItSaysItIs() {
        XCTAssertEqual(serverKindOf(product: "Jellyfin Server", id: "a", picked: .emby), .jellyfin)
        XCTAssertEqual(serverKindOf(product: "Jellyfin Server", id: "a", picked: .jellyfin), .jellyfin)
        XCTAssertEqual(serverKindOf(product: "JELLYFIN", id: "", picked: .emby), .jellyfin)
        XCTAssertEqual(serverKindOf(product: "", id: "a", picked: .jellyfin), .emby)
        XCTAssertEqual(serverKindOf(product: "", id: "a", picked: .emby), .emby)
        XCTAssertEqual(serverKindOf(product: "", id: "", picked: .jellyfin), .jellyfin)
        XCTAssertEqual(serverKindOf(product: "Other", id: "a", picked: .jellyfin), .jellyfin)
        XCTAssertEqual(serverKindOf(product: "Other", id: "", picked: .emby), .emby)
    }

    func testTheHostNamesAServer() {
        XCTAssertEqual(hostOf("https://media.example.com:8920/emby"), "media.example.com")
        XCTAssertEqual(hostOf("http://10.0.0.5"), "10.0.0.5")
        XCTAssertEqual(hostOf("media.example.com/emby"), "media.example.com")
        XCTAssertEqual(hostOf(""), "")
    }

    func testASuffixIsRemovedOnlyWhenPresent() {
        XCTAssertEqual(withoutSuffix("a/emby", "/emby"), "a")
        XCTAssertEqual(withoutSuffix("a/other", "/emby"), "a/other")
    }
}

final class BrowseTests: XCTestCase {
    func testALibraryListsFilmsShowsAndVideosByName() {
        XCTAssertEqual(browseParameters(BrowseQuery(parentId: "lib")), [
            "Recursive": "true",
            "IncludeItemTypes": "Movie,Series,Video",
            "SortBy": "SortName",
            "SortOrder": "Ascending",
            "ParentId": "lib",
        ])
    }

    func testASearchAlsoFindsEpisodes() {
        let parameters = browseParameters(BrowseQuery(parentId: nil, term: "  north "))
        XCTAssertEqual(parameters["IncludeItemTypes"], "Movie,Series,Video,Episode")
        XCTAssertEqual(parameters["SearchTerm"], "north")
        XCTAssertNil(parameters["ParentId"])
        XCTAssertNil(browseParameters(BrowseQuery(parentId: nil, term: "   "))["SearchTerm"])
        XCTAssertEqual(browseParameters(BrowseQuery(parentId: nil, term: "   "))["IncludeItemTypes"], "Movie,Series,Video")
    }

    func testChipsNarrowTheGrid() {
        let filter = ItemFilter(types: ["Series", "Movie"], unwatched: true, favorites: true, genre: "Drama", decade: 1990, sort: .rating)
        let parameters = browseParameters(BrowseQuery(parentId: nil, term: "x", filter: filter))
        XCTAssertEqual(parameters["IncludeItemTypes"], "Movie,Series")
        XCTAssertEqual(parameters["Filters"], "IsUnplayed,IsFavorite")
        XCTAssertEqual(parameters["Genres"], "Drama")
        XCTAssertEqual(parameters["Years"], "1990,1991,1992,1993,1994,1995,1996,1997,1998,1999")
        XCTAssertEqual(parameters["SortBy"], "CommunityRating")
        XCTAssertEqual(parameters["SortOrder"], "Descending")
    }

    func testEachStatusChipStandsAlone() {
        XCTAssertEqual(browseParameters(BrowseQuery(parentId: nil, filter: ItemFilter(unwatched: true)))["Filters"], "IsUnplayed")
        XCTAssertEqual(browseParameters(BrowseQuery(parentId: nil, filter: ItemFilter(favorites: true)))["Filters"], "IsFavorite")
        XCTAssertNil(browseParameters(BrowseQuery(parentId: nil))["Filters"])
        XCTAssertNil(browseParameters(BrowseQuery(parentId: nil))["Genres"])
        XCTAssertNil(browseParameters(BrowseQuery(parentId: nil))["Years"])
    }

    func testAMusicLibraryListsAlbumsWhateverTheChipsSay() {
        let query = BrowseQuery(parentId: "m", filter: ItemFilter(types: ["Movie"]), music: true)
        XCTAssertEqual(browseParameters(query)["IncludeItemTypes"], "MusicAlbum")
    }

    func testEverySortHasItsOwnFieldAndLabel() {
        XCTAssertEqual(SortOption.allCases.map { $0.sortBy }, ["SortName", "DateCreated", "PremiereDate", "CommunityRating"])
        XCTAssertEqual(SortOption.allCases.map { $0.order }, ["Ascending", "Descending", "Descending", "Descending"])
        XCTAssertEqual(SortOption.allCases.map { $0.label }, ["A to Z", "Recently added", "Release date", "Rating"])
        XCTAssertEqual(sortChoices, [.added, .released, .rating])
    }

    func testATypeChipTogglesOnAndOff() {
        let on = ItemFilter().toggling(type: "Movie")
        XCTAssertEqual(on.types, ["Movie"])
        XCTAssertEqual(on.toggling(type: "Series").types, ["Movie", "Series"])
        XCTAssertEqual(on.toggling(type: "Movie").types, [])
    }

    func testTheChipChoicesAreInOrder() {
        XCTAssertEqual(typeChips.map { $0.1 }, ["Movie", "Series", "Episode"])
        XCTAssertEqual(decadeChoices.first?.0, "2020s")
        XCTAssertEqual(decadeChoices.first?.1, 2020)
        XCTAssertEqual(decadeChoices.last?.1, 1950)
        XCTAssertEqual(decadeChoices.count, 8)
    }

    func testTheNextEpisodeFollowsTheCurrentOne() {
        let episodes = [Item(id: "a"), Item(id: "b"), Item(id: "c")]
        XCTAssertEqual(nextAfter(episodes, currentId: "a")?.id, "b")
        XCTAssertEqual(nextAfter(episodes, currentId: "b")?.id, "c")
        XCTAssertNil(nextAfter(episodes, currentId: "c"))
        XCTAssertNil(nextAfter(episodes, currentId: "z"))
        XCTAssertNil(nextAfter([], currentId: "a"))
    }

    func testTheFirstUnwatchedEpisodeIsOffered() {
        let watched = Item(id: "a").with { $0.userData = UserData(played: true) }
        let started = Item(id: "b").with { $0.userData = UserData(playbackPositionTicks: 5) }
        XCTAssertEqual(nextUnwatched([watched, started, Item(id: "c")])?.id, "b")
        XCTAssertEqual(nextUnwatched([watched, Item(id: "c")])?.id, "c")
        XCTAssertNil(nextUnwatched([watched]))
    }
}

final class MenuTests: XCTestCase {
    func testTheSavedOrderIsUsedAndNewEntriesFollow() {
        XCTAssertEqual(arrangeMenu(["a", "b", "c"], saved: ["c", "a"]), ["c", "a", "b"])
        XCTAssertEqual(arrangeMenu(["a", "b", "c"], saved: []), ["a", "b", "c"])
        XCTAssertEqual(arrangeMenu(["a", "b", "c", "d"], saved: ["d", "gone", "b"]), ["d", "b", "a", "c"])
        XCTAssertEqual(arrangeMenu(["c", "b", "a"], saved: ["b"]), ["b", "c", "a"])
    }

    func testAnEntryMovesOneStep() {
        XCTAssertEqual(moveMenuEntry(["a", "b", "c"], key: "a", step: 1), ["b", "a", "c"])
        XCTAssertEqual(moveMenuEntry(["a", "b", "c"], key: "c", step: -1), ["a", "c", "b"])
        XCTAssertEqual(moveMenuEntry(["a", "b", "c"], key: "b", step: 1), ["a", "c", "b"])
        XCTAssertEqual(moveMenuEntry(["a", "b", "c"], key: "b", step: -1), ["b", "a", "c"])
    }

    func testAMoveOffEitherEndChangesNothing() {
        XCTAssertEqual(moveMenuEntry(["a", "b", "c"], key: "a", step: -1), ["a", "b", "c"])
        XCTAssertEqual(moveMenuEntry(["a", "b", "c"], key: "c", step: 1), ["a", "b", "c"])
        XCTAssertEqual(moveMenuEntry(["a", "b", "c"], key: "z", step: 1), ["a", "b", "c"])
    }

    func testHomeLeadsWithTheFirstCardThereIs() {
        XCTAssertEqual(leadItem([[], [Item(id: "b"), Item(id: "c")], [Item(id: "d")]])?.id, "b")
        XCTAssertEqual(leadItem([[Item(id: "a")], [Item(id: "b")]])?.id, "a")
        XCTAssertNil(leadItem([[], []]))
        XCTAssertNil(leadItem([]))
    }

    private func library(_ id: String, _ name: String, _ collection: String?) -> Item {
        Item(id: id, name: name, type: "CollectionFolder").with {
            $0.collectionType = collection
            $0.isFolder = true
        }
    }

    func testTheMenuListsSearchTheLibrariesAndDiscover() {
        let entries = menuEntries(libraries: [library("1", "Films", "movies"), library("2", "Songs", "music")], hasPlaylists: false)
        XCTAssertEqual(entries.map { $0.key }, ["search", "library/1", "library/2", "discover"])
        XCTAssertEqual(entries.map { $0.label }, ["Search", "Films", "Songs", "Discover"])
        XCTAssertEqual(entries.map { $0.route }, [.browseAll, .library("1"), .music("2"), .discover])
    }

    func testLiveTvIsOneEntryWhereverItsChannelsComeFrom() {
        let server = menuEntries(libraries: [library("1", "Films", "movies"), library("9", "TV", "livetv")], hasPlaylists: false)
        XCTAssertEqual(server.map { $0.key }, ["search", "library/1", "livetv", "discover"])
        XCTAssertEqual(server[2].route, .liveTv)
        XCTAssertEqual(server[2].label, "Live TV")
        let playlists = menuEntries(libraries: [library("1", "Films", "movies")], hasPlaylists: true)
        XCTAssertEqual(playlists.map { $0.key }, ["search", "library/1", "livetv", "discover"])
        let both = menuEntries(libraries: [library("9", "TV", "livetv")], hasPlaylists: true)
        XCTAssertEqual(both.map { $0.key }, ["search", "livetv", "discover"])
    }
}

final class RoutesTests: XCTestCase {
    private func item(_ type: String, folder: Bool = false, collection: String? = nil) -> Item {
        Item(id: "x", name: "n", type: type).with {
            $0.isFolder = folder
            $0.collectionType = collection
        }
    }

    func testATapGoesWhereTheCardBelongs() {
        XCTAssertEqual(routeFor(item("Movie")), .item("x"))
        XCTAssertEqual(routeFor(item("Series", folder: true)), .item("x"))
        XCTAssertEqual(routeFor(item("MusicAlbum", folder: true)), .album("x"))
        XCTAssertEqual(routeFor(item("TvChannel")), .player(PlayRequest(itemId: "x")))
        XCTAssertEqual(routeFor(item("Folder", folder: true)), .library("x"))
        XCTAssertEqual(routeFor(item("CollectionFolder", folder: true, collection: "music")), .music("x"))
        XCTAssertEqual(routeFor(item("CollectionFolder", folder: true, collection: "livetv")), .liveTv)
        XCTAssertEqual(routeFor(item("CollectionFolder", folder: true, collection: "movies")), .library("x"))
        XCTAssertEqual(routeFor(item("MusicAlbum", collection: "music")), .music("x"))
    }

    func testAPlayRequestStartsAtTheBeginningWithNoPicks() {
        let request = PlayRequest(itemId: "x")
        XCTAssertEqual(request.startTicks, 0)
        XCTAssertEqual(request.choice, TrackChoice())
    }

    func testTheAppOpensWhereItIsMostUseful() {
        XCTAssertEqual(startScreen(loggedIn: true, hasProfiles: true, hasPlaylists: true), .home)
        XCTAssertEqual(startScreen(loggedIn: true, hasProfiles: false, hasPlaylists: false), .home)
        XCTAssertEqual(startScreen(loggedIn: false, hasProfiles: true, hasPlaylists: true), .profiles)
        XCTAssertEqual(startScreen(loggedIn: false, hasProfiles: false, hasPlaylists: true), .liveTv)
        XCTAssertEqual(startScreen(loggedIn: false, hasProfiles: false, hasPlaylists: false), .login)
    }
}

final class DefaultsTests: XCTestCase {
    private let streams = [
        MediaStream(index: 0, type: "Video", width: 3840),
        MediaStream(index: 1, type: "Audio", language: "jpn"),
        MediaStream(index: 2, type: "Audio", language: "en-US"),
        MediaStream(index: 3, type: "Subtitle", language: "ENG"),
        MediaStream(index: 4, type: "Subtitle", language: "spa"),
    ]

    func testDefaultsFillInWhatWasNotPickedByHand() {
        let choice = TrackChoice().withDefaults(streams: streams, defaults: TrackDefaults(audio: "English", subtitles: "Spanish"))
        XCTAssertEqual(choice.audioIndex, 2)
        XCTAssertEqual(choice.subtitleIndex, 4)
    }

    func testAPickMadeByHandWins() {
        let picked = TrackChoice(audioIndex: 1, subtitleIndex: 3)
        let choice = picked.withDefaults(streams: streams, defaults: TrackDefaults(audio: "English", subtitles: "Spanish"))
        XCTAssertEqual(choice, picked)
        let off = TrackChoice(subtitleIndex: subtitlesOff).withDefaults(streams: streams, defaults: TrackDefaults(subtitles: "Spanish"))
        XCTAssertEqual(off.subtitleIndex, subtitlesOff)
    }

    func testALanguageTheTitleLacksLeavesThePickToTheServer() {
        let choice = TrackChoice().withDefaults(streams: streams, defaults: TrackDefaults(audio: "German", subtitles: "Klingon"))
        XCTAssertEqual(choice.audioIndex, serverPicks)
        XCTAssertEqual(choice.subtitleIndex, serverPicks)
        XCTAssertEqual(TrackChoice().withDefaults(streams: streams, defaults: TrackDefaults()), TrackChoice())
    }

    func testSubtitlesCanDefaultToOff() {
        let choice = TrackChoice().withDefaults(streams: streams, defaults: TrackDefaults(subtitles: noSubtitles))
        XCTAssertEqual(choice.subtitleIndex, subtitlesOff)
        XCTAssertEqual(choice.audioIndex, serverPicks)
    }

    func testALanguageIsMatchedWithinItsOwnKindOfStream() {
        let onlySubtitle = [MediaStream(index: 7, type: "Subtitle", language: "eng")]
        let choice = TrackChoice().withDefaults(streams: onlySubtitle, defaults: TrackDefaults(audio: "English", subtitles: "English"))
        XCTAssertEqual(choice.audioIndex, serverPicks)
        XCTAssertEqual(choice.subtitleIndex, 7)
        let unnamed = [MediaStream(index: 1, type: "Audio")]
        XCTAssertEqual(TrackChoice().withDefaults(streams: unnamed, defaults: TrackDefaults(audio: "English")).audioIndex, serverPicks)
    }

    private func twoVersions() -> Item {
        film().with {
            $0.mediaStreams = [MediaStream(index: 0, type: "Video", width: 1280)]
            $0.mediaSources = [
                MediaSource(id: "a", mediaStreams: [MediaStream(index: 0, type: "Video", width: 3840)], container: "mkv"),
                MediaSource(id: "b", mediaStreams: [MediaStream(index: 0, type: "Video", width: 1920)], container: "mp4"),
                MediaSource(id: "c", container: "avi"),
            ]
        }
    }

    func testStreamsComeFromTheChosenVersion() {
        XCTAssertEqual(twoVersions().qualityOf("b"), "1080p")
        XCTAssertEqual(twoVersions().qualityOf(""), "4K")
        XCTAssertEqual(twoVersions().qualityOf("missing"), "4K")
        XCTAssertEqual(twoVersions().qualityOf("c"), "720p")
        XCTAssertEqual(film().with { $0.mediaStreams = [MediaStream(type: "Video", width: 700)] }.qualityOf(""), "SD")
        XCTAssertNil(film().qualityOf(""))
    }

    func testTheKindOfFileComesFromTheChosenVersion() {
        XCTAssertEqual(twoVersions().containerOf("b"), "mp4")
        XCTAssertEqual(twoVersions().containerOf(""), "mkv")
        XCTAssertNil(film().containerOf(""))
    }

    func testFactsEndWithTheQualityWhenItIsKnown() {
        XCTAssertEqual(twoVersions().factsFor("b"), "2019     1080p")
        XCTAssertEqual(film().factsFor(""), "2019")
        XCTAssertEqual(twoVersions().with { $0.productionYear = nil }.factsFor(""), "4K")
    }

    func testACardsSecondLineLeavesOutWhatTheFirstSays() {
        let item = twoVersions().with { $0.runTimeTicks = 36_000_000_000 }
        XCTAssertEqual(item.cardDetail(caption: "Harbor Lights"), "4K     1 h 0 min")
        XCTAssertEqual(item.cardDetail(caption: "Other"), "Harbor Lights     4K     1 h 0 min")
        XCTAssertEqual(film().cardDetail(caption: "Harbor Lights"), "")
    }

    func testNamesCompareBySpellingAlone() {
        XCTAssertEqual(titleKey("Harbor & Lights: Part 2!"), "harborandlightspart2")
        XCTAssertEqual(titleKey("  "), "")
    }

    func testATitleHeldTwiceGetsOneCard() {
        let again = film("m2")
        let other = film("m3", name: "Harbor Lights", year: 1955)
        XCTAssertEqual(oneCardPerTitle([film(), again, other]).map { $0.id }, ["m1", "m3"])
        let first = episode("e1")
        let second = episode("e2", number: 6)
        let sameAgain = episode("e3")
        XCTAssertEqual(oneCardPerTitle([first, second, sameAgain]).map { $0.id }, ["e1", "e2"])
        XCTAssertEqual(oneCardPerTitle([film(), film("s", name: "Harbor Lights").with { $0.type = "Series" }]).count, 2)
    }

    func testEveryLanguageHasAName() {
        XCTAssertEqual(languages.count, 13)
        XCTAssertEqual(languages.first?.name, "English")
        XCTAssertTrue(languages.first?.codes.contains("en") ?? false)
    }
}
