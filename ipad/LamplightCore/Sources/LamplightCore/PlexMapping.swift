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
        item.premiereDate = originallyAvailableAt
        item.communityRating = audienceRating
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
        if hasVideo {
            return MediaSource(id: "\(position)", mediaStreams: streams, container: container)
        }
        return MediaSource(id: "\(position)", mediaStreams: [MediaStream(type: "Video", width: width)] + streams, container: container)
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
                accountName: user.title ?? user.username ?? "Plex",
                id: server.clientIdentifier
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

/// Plex names for codecs that differ from the names the rest of the app uses.
private let codecNames = ["dca": "dts", "msmpeg4v3": "mpeg4"]
private let subtitleStreamKinds: Set<String> = ["mov_text", "tx3g"]

/// Decides how to play a Plex item. The file is played as it is when the system player can open
/// its container and decode its video and audio. Otherwise the server converts it to an HLS stream.
func plexStreamPlan(baseUrl: String, meta: PlexMeta, codecs: DeviceCodecs, choice: TrackChoice, session: String) -> StreamPlan? {
    let wanted = Int(choice.version) ?? 0
    let version = wanted >= 0 && wanted < meta.media.count ? wanted : 0
    guard version < meta.media.count, let part = meta.media[version].parts.first else { return nil }
    let media = meta.media[version]
    let direct = canPlayDirectly(media, codecs: codecs) && fits(media, choice: choice) && subtitleFits(part, choice: choice)
    let audio = part.streams.filter { $0.streamType == plexAudioStream }
    return StreamPlan(
        itemId: meta.ratingKey,
        url: baseUrl + plexPath(direct: direct, part: part, meta: meta, session: session, choice: choice, version: version),
        isTranscode: !direct,
        mediaSourceId: meta.ratingKey,
        playSessionId: direct ? nil : session,
        audioLanguage: plexLanguage(part, streamId: choice.audioIndex),
        subtitleLanguage: plexLanguage(part, streamId: choice.subtitleIndex),
        durationTicks: meta.duration.map { $0 * ticksPerMs },
        subtitlesOff: choice.subtitleIndex == subtitlesOff,
        audioOrdinal: audio.firstIndex { $0.id == choice.audioIndex } ?? -1,
        container: media.container
    )
}

private func plexPath(direct: Bool, part: PlexPart, meta: PlexMeta, session: String, choice: TrackChoice, version: Int) -> String {
    if direct { return part.key }
    return transcodePath(ratingKey: meta.ratingKey, session: session, choice: choice, version: version)
}

private func canPlayDirectly(_ media: PlexMedia, codecs: DeviceCodecs) -> Bool {
    codecs.direct
        && playerContainers.contains((media.container ?? "").lowercased())
        && codecs.video.contains(appCodec(media.videoCodec))
        && codecs.audio.contains(appCodec(media.audioCodec))
}

/// A picture wider than the limit picked in the player has to be scaled down by the server.
private func fits(_ media: PlexMedia, choice: TrackChoice) -> Bool {
    choice.maxHeight == 0 || (media.width ?? Int.max) <= choice.maxWidth
}

/// The system player shows only the subtitles an MP4 file carries inside it. Any other picked
/// subtitle has to be burned in by the server.
private func subtitleFits(_ part: PlexPart, choice: TrackChoice) -> Bool {
    guard choice.subtitleIndex >= 0, let picked = part.streams.first(where: { $0.id == choice.subtitleIndex }) else { return true }
    return picked.key == nil && subtitleStreamKinds.contains((picked.codec ?? "").lowercased())
}

private func appCodec(_ plexCodec: String?) -> String {
    let name = (plexCodec ?? "").lowercased()
    return codecNames[name] ?? name
}

private func plexLanguage(_ part: PlexPart, streamId: Int) -> String? {
    part.streams.first { streamId >= 0 && $0.id == streamId }?.languageTag
}

private let plexDefaultHeight = 1080
private let bitsPerKilobit = 1000

private func transcodePath(ratingKey: String, session: String, choice: TrackChoice, version: Int) -> String {
    let height = choice.maxHeight > 0 ? choice.maxHeight : plexDefaultHeight
    var parameters = [
        "path": "/library/metadata/\(ratingKey)",
        "mediaIndex": "\(version)",
        "partIndex": "0",
        "protocol": "hls",
        "directPlay": "0",
        "directStream": "1",
        "fastSeek": "1",
        "videoQuality": "100",
        "videoResolution": "\(height * 16 / 9)x\(height)",
        "maxVideoBitrate": "\(bitrateFor(height) / bitsPerKilobit)",
        "location": "lan",
        "session": session,
    ]
    if choice.audioIndex >= 0 {
        parameters["audioStreamID"] = "\(choice.audioIndex)"
    }
    if choice.subtitleIndex >= 0 {
        parameters["subtitleStreamID"] = "\(choice.subtitleIndex)"
        parameters["subtitles"] = "burn"
    }
    return "/video/:/transcode/universal/start.m3u8?" + queryString(parameters)
}

/// A progress report as Plex's timeline reads it.
func plexTimeline(_ event: PlaybackEvent, _ report: PlaybackReport) -> [String: String] {
    var parameters = [
        "identifier": plexLibrary,
        "ratingKey": report.itemId,
        "key": "/library/metadata/\(report.itemId)",
        "state": timelineState(event, paused: report.isPaused),
        "time": "\(report.positionTicks / ticksPerMs)",
    ]
    parameters["duration"] = report.runTimeTicks.map { "\($0 / ticksPerMs)" }
    return parameters
}

private func timelineState(_ event: PlaybackEvent, paused: Bool) -> String {
    if event == .stopped { return "stopped" }
    return paused ? "paused" : "playing"
}
