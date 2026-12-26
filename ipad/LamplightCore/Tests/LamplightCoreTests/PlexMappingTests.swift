import XCTest
@testable import LamplightCore

final class PlexMappingTests: XCTestCase {
    private func meta(_ text: String) -> PlexMeta {
        PlexMeta(json: JSON.parse(text))
    }

    func testAFilmIsTranslated() {
        let item = meta("""
        {"ratingKey": "10", "type": "movie", "title": "Harbor Lights", "summary": "A port town.", "year": 2019,
         "contentRating": "PG", "duration": 6000000, "viewOffset": 1500, "viewCount": 0, "thumb": "/t", "art": "/a",
         "Media": [{"width": 3840, "container": "mkv", "videoCodec": "hevc", "audioCodec": "eac3",
                    "Part": [{"key": "/file.mkv", "Stream": [
                        {"id": 1, "streamType": 1, "codec": "hevc", "width": 3840, "height": 2160},
                        {"id": 2, "streamType": 2, "codec": "eac3", "languageTag": "en", "displayTitle": "English"},
                        {"id": 3, "streamType": 3, "codec": "srt", "languageTag": "es", "key": "/sub/3"},
                        {"id": 4, "streamType": 9}]}]}],
         "Marker": [{"type": "intro", "startTimeOffset": 1000, "endTimeOffset": 61000}, {"type": "credits", "startTimeOffset": 5, "endTimeOffset": 6}]}
        """).toItem()
        XCTAssertEqual(item.id, "10")
        XCTAssertEqual(item.type, "Movie")
        XCTAssertFalse(item.isFolder)
        XCTAssertEqual(item.overview, "A port town.")
        XCTAssertEqual(item.productionYear, 2019)
        XCTAssertEqual(item.officialRating, "PG")
        XCTAssertEqual(item.runTimeTicks, 60_000_000_000)
        XCTAssertEqual(item.userData, UserData(playbackPositionTicks: 15_000_000, played: false))
        XCTAssertEqual(item.mediaStreams.map { $0.type }, ["Video", "Audio", "Subtitle"])
        XCTAssertEqual(item.mediaStreams[1], MediaStream(index: 2, type: "Audio", language: "en", displayTitle: "English", codec: "eac3"))
        XCTAssertEqual(item.mediaStreams[0].width, 3840)
        XCTAssertEqual(item.mediaStreams[0].height, 2160)
        XCTAssertEqual(item.mediaSources.map { $0.id }, ["0"])
        XCTAssertEqual(item.mediaSources[0].container, "mkv")
        XCTAssertEqual(item.mediaSources[0].label, "4K")
        XCTAssertEqual(item.chapters, [
            Chapter(startPositionTicks: 10_000_000, markerType: "IntroStart"),
            Chapter(startPositionTicks: 610_000_000, markerType: "IntroEnd"),
        ])
        XCTAssertEqual(item.art, ArtPaths(poster: "/t", wide: "/a", backdrop: "/a"))
        XCTAssertEqual(item.mediaPath, "/file.mkv")
    }

    func testAnEpisodeHangsTwoLevelsDown() {
        let item = meta("""
        {"ratingKey": "30", "type": "episode", "title": "The Crossing", "index": 5, "parentIndex": 2,
         "grandparentTitle": "Northbound", "grandparentRatingKey": "7", "parentRatingKey": "8",
         "thumb": "/still", "grandparentThumb": "/show", "art": "/own", "grandparentArt": "/showart", "viewCount": 1}
        """).toItem()
        XCTAssertEqual(item.title, "Northbound S2E5")
        XCTAssertEqual(item.seriesId, "7")
        XCTAssertEqual(item.seasonId, "8")
        XCTAssertEqual(item.art, ArtPaths(poster: "/show", wide: "/still", backdrop: "/showart"))
        XCTAssertEqual(item.userData?.played, true)
        XCTAssertNil(item.albumId)
    }

    func testAnEpisodeWithoutShowPicturesUsesItsOwn() {
        let item = meta("{\"type\": \"episode\", \"thumb\": \"/still\", \"art\": \"/own\"}").toItem()
        XCTAssertEqual(item.art, ArtPaths(poster: "/still", wide: "/still", backdrop: "/own"))
    }

    func testMusicAndSeasonsFindTheirParents() {
        let track = meta("""
        {"ratingKey": "50", "type": "track", "title": "Low Tide", "grandparentTitle": "The Gulls", "parentRatingKey": "40",
         "thumb": "/own", "parentThumb": "/album", "art": "/art"}
        """).toItem()
        XCTAssertEqual(track.type, "Audio")
        XCTAssertEqual(track.albumArtist, "The Gulls")
        XCTAssertEqual(track.albumId, "40")
        XCTAssertEqual(track.art, ArtPaths(poster: "/album", wide: "/art", backdrop: "/art"))
        XCTAssertNil(track.seriesId)
        XCTAssertEqual(meta("{\"type\": \"track\", \"thumb\": \"/own\"}").toItem().art?.poster, "/own")
        let album = meta("{\"ratingKey\": \"40\", \"type\": \"album\", \"parentTitle\": \"The Gulls\"}").toItem()
        XCTAssertEqual(album.type, "MusicAlbum")
        XCTAssertEqual(album.albumArtist, "The Gulls")
        XCTAssertTrue(album.isFolder)
        XCTAssertNil(album.albumId)
        let season = meta("{\"ratingKey\": \"8\", \"type\": \"season\", \"parentTitle\": \"Northbound\", \"parentRatingKey\": \"7\"}").toItem()
        XCTAssertEqual(season.seriesName, "Northbound")
        XCTAssertEqual(season.seriesId, "7")
        XCTAssertTrue(season.isFolder)
        XCTAssertNil(season.seasonId)
        XCTAssertEqual(meta("{\"type\": \"show\"}").toItem().type, "Series")
        XCTAssertEqual(meta("{\"type\": \"artist\"}").toItem().type, "MusicArtist")
        XCTAssertEqual(meta("{\"type\": \"clip\"}").toItem().type, "Video")
        XCTAssertEqual(meta("{\"type\": \"photo\"}").toItem().type, "Video")
        XCTAssertNil(meta("{\"type\": \"show\"}").toItem().seriesId)
    }

    func testAShowIsWatchedWhenEveryEpisodeIs() {
        XCTAssertTrue(meta("{\"leafCount\": 3, \"viewedLeafCount\": 3}").isWatched)
        XCTAssertFalse(meta("{\"leafCount\": 3, \"viewedLeafCount\": 2, \"viewCount\": 5}").isWatched)
        XCTAssertFalse(meta("{\"leafCount\": 0, \"viewedLeafCount\": 0}").isWatched)
        XCTAssertFalse(meta("{\"leafCount\": 3}").isWatched)
        XCTAssertTrue(meta("{\"viewCount\": 1}").isWatched)
        XCTAssertFalse(meta("{\"viewCount\": 0}").isWatched)
    }

    func testAVersionWithoutStreamDetailsStillSaysItsWidth() {
        let item = meta("""
        {"type": "movie", "Media": [{"width": 1920, "Part": [{"key": "/a"}]},
                                     {"width": 3840, "Part": [{"key": "/b", "Stream": [{"id": 9, "streamType": 2}]}]}]}
        """).toItem()
        XCTAssertEqual(item.mediaSources.map { $0.id }, ["0", "1"])
        XCTAssertEqual(item.mediaSources.map { $0.label }, ["1080p", "4K"])
        XCTAssertEqual(item.mediaSources[1].mediaStreams.map { $0.type }, ["Video", "Audio"])
        XCTAssertEqual(item.mediaPath, "/a")
    }

    func testOnlySectionsTheAppCanShowBecomeLibraries() {
        let films = PlexDirectory(key: "1", title: "Films", type: "movie").toLibrary()
        XCTAssertEqual(films?.id, "1")
        XCTAssertEqual(films?.name, "Films")
        XCTAssertEqual(films?.collectionType, "movies")
        XCTAssertEqual(films?.isFolder, true)
        XCTAssertEqual(films?.type, "CollectionFolder")
        XCTAssertEqual(PlexDirectory(key: "2", title: "Shows", type: "show").toLibrary()?.collectionType, "tvshows")
        XCTAssertEqual(PlexDirectory(key: "3", title: "Songs", type: "artist").toLibrary()?.collectionType, "music")
        XCTAssertNil(PlexDirectory(key: "4", title: "Photos", type: "photo").toLibrary())
    }

    func testChipsBecomeAPlexQuery() {
        let plain = plexBrowseParameters(BrowseQuery(parentId: "1"), sectionType: "show", genreKey: nil)
        XCTAssertEqual(plain, ["type": "2", "sort": "titleSort:asc"])
        let filter = ItemFilter(types: ["Episode", "Series"], unwatched: true, genre: "Drama", decade: 1990, sort: .added)
        let narrowed = plexBrowseParameters(BrowseQuery(parentId: "1", term: " north ", filter: filter), sectionType: "movie", genreKey: "55")
        XCTAssertEqual(narrowed, ["type": "4", "sort": "addedAt:desc", "unwatched": "1", "genre": "55", "decade": "1990", "title": "north"])
    }

    func testThePlexItemTypeFallsBackInOrder() {
        func itemType(_ query: BrowseQuery, _ section: String?) -> String? {
            plexBrowseParameters(query, sectionType: section, genreKey: nil)["type"]
        }
        XCTAssertEqual(itemType(BrowseQuery(parentId: nil), nil), "1")
        XCTAssertEqual(itemType(BrowseQuery(parentId: nil), "artist"), "9")
        XCTAssertEqual(itemType(BrowseQuery(parentId: nil), "photo"), "1")
        XCTAssertEqual(itemType(BrowseQuery(parentId: nil, filter: ItemFilter(types: ["Movie"])), "show"), "1")
        XCTAssertEqual(itemType(BrowseQuery(parentId: nil, filter: ItemFilter(types: ["Other"])), "show"), "2")
        XCTAssertEqual(itemType(BrowseQuery(parentId: nil, filter: ItemFilter(types: ["Movie"]), music: true), "show"), "9")
        let sorts = SortOption.allCases.map { plexBrowseParameters(BrowseQuery(parentId: nil, filter: ItemFilter(sort: $0)), sectionType: nil, genreKey: nil)["sort"] }
        XCTAssertEqual(sorts, ["titleSort:asc", "addedAt:desc", "originallyAvailableAt:desc", "rating:desc"])
    }

    func testALinkedAccountListsItsServersNearestAddressFirst() {
        let resources = [
            PlexResource(name: "Den", provides: "server,player", owned: true, accessToken: nil, connections: [
                PlexConnection(uri: "https://relay", local: false, relay: true),
                PlexConnection(uri: "https://remote", local: false, relay: false),
                PlexConnection(uri: "http://home", local: true, relay: false),
                PlexConnection(uri: "http://home2", local: true, relay: false),
                PlexConnection(uri: "https://localrelay", local: true, relay: true),
            ]),
            PlexResource(name: "Friend", provides: "server", owned: false, accessToken: "shared"),
            PlexResource(name: "Phone", provides: "player", owned: true),
        ]
        let servers = plexLinkedServers(resources, accountToken: "mine", user: PlexUser(id: "5", username: "ada", title: "Ada"))
        XCTAssertEqual(servers.map { $0.name }, ["Den", "Friend"])
        XCTAssertEqual(servers[0].addresses, ["http://home", "http://home2", "https://remote", "https://relay", "https://localrelay"])
        XCTAssertEqual(servers[0].token, "mine")
        XCTAssertTrue(servers[0].owned)
        XCTAssertEqual(servers[0].accountId, "5")
        XCTAssertEqual(servers[0].accountName, "Ada")
        XCTAssertEqual(servers[1].token, "shared")
        XCTAssertFalse(servers[1].owned)
        let named = plexLinkedServers(resources, accountToken: "mine", user: PlexUser(id: "5", username: "ada", title: nil))
        XCTAssertEqual(named[0].accountName, "ada")
        let unnamed = plexLinkedServers(resources, accountToken: "mine", user: PlexUser(id: "5", username: nil, title: nil))
        XCTAssertEqual(unnamed[0].accountName, "Plex")
    }

    func testAnAnswerIsReadThroughItsEnvelope() {
        let container = PlexContainer(answer: JSON.parse("""
        {"MediaContainer": {"size": 2, "totalSize": 40, "Metadata": [{"ratingKey": "1"}],
          "Directory": [{"key": "5", "title": "Films", "type": "movie"}],
          "Hub": [{"Metadata": [{"ratingKey": "2"}, {"ratingKey": "3"}]}, {}]}}
        """))
        XCTAssertEqual(container.size, 2)
        XCTAssertEqual(container.totalSize, 40)
        XCTAssertEqual(container.metadata.map { $0.ratingKey }, ["1"])
        XCTAssertEqual(container.directories, [PlexDirectory(key: "5", title: "Films", type: "movie")])
        XCTAssertEqual(container.hubs.map { $0.count }, [2, 0])
        XCTAssertEqual(PlexContainer(answer: JSON.parse("{}")).size, 0)
        XCTAssertNil(PlexContainer(answer: JSON.parse("{}")).totalSize)
    }

    func testAResourceIsReadWithItsConnections() {
        let resource = PlexResource(json: JSON.parse("""
        {"name": "Den", "provides": "server", "owned": false, "accessToken": "tok", "clientIdentifier": "d1",
         "connections": [{"uri": "http://home", "local": true, "relay": false}, {"uri": "https://relay", "relay": true}]}
        """))
        XCTAssertEqual(resource.name, "Den")
        XCTAssertFalse(resource.owned)
        XCTAssertEqual(resource.accessToken, "tok")
        XCTAssertEqual(resource.connections.map { $0.uri }, ["http://home", "https://relay"])
        XCTAssertEqual(resource.connections.map { $0.local }, [true, false])
        XCTAssertEqual(resource.connections.map { $0.relay }, [false, true])
        XCTAssertTrue(PlexResource(json: JSON.parse("{}")).owned)
        XCTAssertEqual(resource.clientIdentifier, "d1")
        XCTAssertEqual(PlexResource(json: JSON.parse("{}")).clientIdentifier, "")
        let user = PlexUser(id: "5", username: "ada", title: "Ada")
        XCTAssertEqual(plexLinkedServers([resource], accountToken: "mine", user: user).map(\.id), ["d1"])
        XCTAssertEqual(plexLinkedServers([PlexResource(name: "Old", provides: "server")], accountToken: "mine", user: user).map(\.id), [""])
    }
}
