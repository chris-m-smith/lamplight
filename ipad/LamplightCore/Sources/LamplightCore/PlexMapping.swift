import Foundation

// Pure translation between Plex's shapes and the app's. No network calls live in this file.

let plexVideoStream = 1
let plexAudioStream = 2
let plexSubtitleStream = 3
private let movieType = "1"
private let showType = "2"
private let episodeType = "4"
private let albumType = "9"

private let itemTypes = [
    "movie": "Movie",
    "show": "Series",
    "season": "Season",
    "episode": "Episode",
    "artist": "MusicArtist",
    "album": "MusicAlbum",
    "track": "Audio",
    "clip": "Video",
]
private let folderTypes: Set<String> = ["Series", "Season", "MusicArtist", "MusicAlbum"]
private let collectionTypes = ["movie": "movies", "show": "tvshows", "artist": "music"]
private let sectionItemType = ["movie": movieType, "show": showType, "artist": albumType]
private let chipTypes = ["Movie": movieType, "Series": showType, "Episode": episodeType]
private let streamKinds = [plexVideoStream: "Video", plexAudioStream: "Audio", plexSubtitleStream: "Subtitle"]

private func plexSort(_ sort: SortOption) -> String {
    switch sort {
    case .name: return "titleSort:asc"
    case .added: return "addedAt:desc"
    case .released: return "originallyAvailableAt:desc"
    case .rating: return "rating:desc"
    }
}

extension PlexDirectory {
    /// A section the app can show as a library. Photo sections and the like give nil.
    func toLibrary() -> Item? {
        guard let collection = collectionTypes[type] else { return nil }
        return Item(id: key, name: title, type: "CollectionFolder").with {
            $0.collectionType = collection
            $0.isFolder = true
        }
    }
}

extension PlexMeta {
    func toItem() -> Item {
        let itemType = itemTypes[type] ?? "Video"
        let part = media.first?.parts.first
        var item = Item(id: ratingKey, name: title, type: itemType)
        item.isFolder = folderTypes.contains(itemType)
        item.overview = summary
        item.productionYear = year
        item.officialRating = contentRating
        item.runTimeTicks = duration.map { $0 * ticksPerMs }
        item.indexNumber = index
        item.parentIndexNumber = parentIndex
        item.userData = UserData(playbackPositionTicks: viewOffset * ticksPerMs, played: isWatched)
        item.mediaStreams = (part?.streams ?? []).compactMap { $0.toMediaStream() }
        item.mediaSources = media.enumerated().map { $0.element.toMediaSource(position: $0.offset) }
        item.chapters = markers.flatMap { $0.toChapters() }
        item.art = artPaths
        item.mediaPath = part?.key
        return withParents(item)
    }

    /// Episodes and tracks hang two levels down. Seasons and albums hang one level down.
    private func withParents(_ item: Item) -> Item {
        var placed = item
        switch item.type {
        case "Episode":
            placed.seriesName = grandparentTitle
            placed.seriesId = grandparentRatingKey
            placed.seasonId = parentRatingKey
        case "Audio":
            placed.albumArtist = grandparentTitle
            placed.albumId = parentRatingKey
        case "MusicAlbum":
            placed.albumArtist = parentTitle
        case "Season":
            placed.seriesName = parentTitle
            placed.seriesId = parentRatingKey
        default:
            break
        }
        return placed
    }

    /// A show or season counts as watched when every episode in it is.
    var isWatched: Bool {
        guard let episodes = leafCount else { return viewCount > 0 }
        return episodes > 0 && viewedLeafCount == episodes
    }

    var artPaths: ArtPaths {
        switch type {
        case "episode": return ArtPaths(poster: grandparentThumb ?? thumb, wide: thumb, backdrop: grandparentArt ?? art)
        case "track": return ArtPaths(poster: parentThumb ?? thumb, wide: art, backdrop: art)
        default: return ArtPaths(poster: thumb, wide: art, backdrop: art)
        }
    }
}

extension PlexStream {
    func toMediaStream() -> MediaStream? {
        guard let kind = streamKinds[streamType] else { return nil }
        return MediaStream(index: id, type: kind, language: languageTag, displayTitle: displayTitle, width: width, height: height, codec: codec)
    }
}

extension PlexMedia {
    /// Plex versions have no ids of their own, so a version is known by its position in the list.
    func toMediaSource(position: Int) -> MediaSource {
        let streams = (parts.first?.streams ?? []).compactMap { $0.toMediaStream() }
        let hasVideo = streams.map { $0.type }.contains("Video")
        let all = hasVideo ? streams : [MediaStream(type: "Video", width: width)] + streams
        return MediaSource(id: "\(position)", mediaStreams: all, container: container)
    }
}

extension PlexMarker {
    /// Plex gives the intro as one marker. The player reads it as a start chapter and an end chapter.
    func toChapters() -> [Chapter] {
        guard type == "intro" else { return [] }
        return [
            Chapter(startPositionTicks: startTimeOffset * ticksPerMs, markerType: "IntroStart"),
            Chapter(startPositionTicks: endTimeOffset * ticksPerMs, markerType: "IntroEnd"),
        ]
    }
}

/// Translates the chips and search text into Plex's library query. Plex lists one type of item at
/// a time, so the first chosen chip wins, then the section's own type, then movies.
func plexBrowseParameters(_ query: BrowseQuery, sectionType: String?, genreKey: String?) -> [String: String] {
    let filter = query.filter
    var result = ["type": plexItemType(query, sectionType: sectionType), "sort": plexSort(filter.sort)]
    result["unwatched"] = filter.unwatched ? "1" : nil
    result["genre"] = genreKey
    result["decade"] = filter.decade.map { "\($0)" }
    result["title"] = query.trimmedTerm.isEmpty ? nil : query.trimmedTerm
    return result
}

private func plexItemType(_ query: BrowseQuery, sectionType: String?) -> String {
    if query.music { return albumType }
    let chip = query.filter.types.sorted().compactMap { chipTypes[$0] }.first
    return chip ?? sectionItemType[sectionType ?? ""] ?? movieType
}

/// The servers a Plex account can use, its own and those shared with it. A shared server has its
/// own token. Each server's addresses are ordered home network first, then direct, then Plex's relay.
func plexLinkedServers(_ resources: [PlexResource], accountToken: String, user: PlexUser) -> [LinkedServer] {
    resources
        .filter { $0.provides.contains("server") }
        .map { server in
            LinkedServer(
                name: server.name,
                owned: server.owned,
                token: server.accessToken ?? accountToken,
                addresses: rankedAddresses(server.connections),
                accountId: user.id,
                accountName: user.title ?? user.username ?? "Plex"
            )
        }
}

/// Sorted by rank, and in the order given within a rank.
private func rankedAddresses(_ connections: [PlexConnection]) -> [String] {
    [0, 1, 2].flatMap { rank in connections.filter { connectionRank($0) == rank }.map { $0.uri } }
}

private func connectionRank(_ connection: PlexConnection) -> Int {
    if connection.relay { return 2 }
    return connection.local ? 0 : 1
}
