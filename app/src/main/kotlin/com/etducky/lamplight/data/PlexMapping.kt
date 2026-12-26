package com.etducky.lamplight.data

import java.net.URLEncoder
import java.util.UUID

// Pure translation between Plex's shapes and the app's. No network calls live in this file.

private const val VIDEO_STREAM = 1
private const val AUDIO_STREAM = 2
private const val SUBTITLE_STREAM = 3
private const val MOVIE_TYPE = "1"
private const val SHOW_TYPE = "2"
private const val EPISODE_TYPE = "4"
private const val ALBUM_TYPE = "9"

private val ITEM_TYPES = mapOf(
    "movie" to "Movie",
    "show" to "Series",
    "season" to "Season",
    "episode" to "Episode",
    "artist" to "MusicArtist",
    "album" to "MusicAlbum",
    "track" to "Audio",
    "clip" to "Video",
)
private val FOLDER_TYPES = setOf("Series", "Season", "MusicArtist", "MusicAlbum")
private val COLLECTION_TYPES = mapOf("movie" to "movies", "show" to "tvshows", "artist" to "music")
private val SECTION_ITEM_TYPE = mapOf("movie" to MOVIE_TYPE, "show" to SHOW_TYPE, "artist" to ALBUM_TYPE)
private val CHIP_TYPES = mapOf("Movie" to MOVIE_TYPE, "Series" to SHOW_TYPE, "Episode" to EPISODE_TYPE)
private val SORTS = mapOf(
    SortOption.NAME to "titleSort:asc",
    SortOption.ADDED to "addedAt:desc",
    SortOption.RELEASED to "originallyAvailableAt:desc",
    SortOption.RATING to "rating:desc",
)

/** Plex names for codecs that differ from the names the rest of the app uses. */
private val CODEC_NAMES = mapOf("dca" to "dts", "mpeg2video" to "mpeg2video", "msmpeg4v3" to "mpeg4")
private val DIRECT_CONTAINERS = setOf("mkv", "mp4", "m4v", "mov", "mpegts", "ts", "webm", "avi")
private val SUBTITLE_MIME = mapOf(
    "srt" to "application/x-subrip",
    "vtt" to "text/vtt",
    "ass" to "text/x-ssa",
    "ssa" to "text/x-ssa",
)

/** Where an item's pictures live on a Plex server. Emby and Jellyfin find pictures by item id instead. */
@DoNotMutate
data class ArtPaths(val poster: String?, val wide: String?, val backdrop: String?)

fun PlexDirectory.toLibrary(): Item? = COLLECTION_TYPES[type]?.let {
    Item(id = key, name = title, type = "CollectionFolder", collectionType = it, isFolder = true)
}

fun PlexMeta.toItem(): Item {
    val itemType = ITEM_TYPES[type] ?: "Video"
    val part = media.firstOrNull()?.parts?.firstOrNull()
    return Item(
        id = ratingKey,
        name = title,
        type = itemType,
        isFolder = itemType in FOLDER_TYPES,
        overview = summary,
        productionYear = year,
        officialRating = contentRating,
        runTimeTicks = duration?.times(TICKS_PER_MS),
        indexNumber = index,
        parentIndexNumber = parentIndex,
        userData = UserData(viewOffset * TICKS_PER_MS, played = isWatched()),
        mediaStreams = part?.streams.orEmpty().mapNotNull { it.toMediaStream() },
        mediaSources = media.withIndex().map { (position, version) -> version.toMediaSource(position) },
        chapters = markers.flatMap { it.toChapters() },
        art = artPaths(),
        mediaPath = part?.key,
        premiereDate = originallyAvailableAt,
        communityRating = audienceRating,
        studios = listOfNotNull(studio?.let(::Studio)),
    ).withParents(this)
}

/** Episodes and tracks hang two levels down. Seasons and albums hang one level down. */
private fun Item.withParents(meta: PlexMeta): Item = when (type) {
    "Episode" -> copy(seriesName = meta.grandparentTitle, seriesId = meta.grandparentRatingKey, seasonId = meta.parentRatingKey)
    "Audio" -> copy(albumArtist = meta.grandparentTitle, albumId = meta.parentRatingKey)
    "MusicAlbum" -> copy(albumArtist = meta.parentTitle)
    "Season" -> copy(seriesName = meta.parentTitle, seriesId = meta.parentRatingKey)
    else -> this
}

/** A show or season counts as watched when every episode in it is. */
private fun PlexMeta.isWatched(): Boolean {
    val episodes = leafCount ?: return viewCount > 0
    return episodes > 0 && viewedLeafCount == episodes
}

private fun PlexMeta.artPaths(): ArtPaths = when (type) {
    "episode" -> ArtPaths(poster = grandparentThumb ?: thumb, wide = thumb, backdrop = grandparentArt ?: art)
    "track" -> ArtPaths(poster = parentThumb ?: thumb, wide = art, backdrop = art)
    else -> ArtPaths(poster = thumb, wide = art, backdrop = art)
}

private val STREAM_KINDS = mapOf(VIDEO_STREAM to "Video", AUDIO_STREAM to "Audio", SUBTITLE_STREAM to "Subtitle")

private fun PlexStream.toMediaStream(): MediaStream? = STREAM_KINDS[streamType]?.let {
    MediaStream(index = id, type = it, language = languageTag, displayTitle = displayTitle, width = width, height = height)
}

/** Plex versions have no ids of their own, so a version is known by its position in the list. */
private fun PlexMedia.toMediaSource(position: Int): MediaSource {
    val streams = parts.firstOrNull()?.streams.orEmpty().mapNotNull { it.toMediaStream() }
    val video = listOf(MediaStream(type = "Video", width = width))
    return MediaSource(id = position.toString(), mediaStreams = if ("Video" in streams.map { it.type }) streams else video + streams)
}

/** Plex gives the intro as one marker. The player reads it as a start chapter and an end chapter. */
private fun PlexMarker.toChapters(): List<Chapter> =
    if (type != "intro") {
        emptyList()
    } else {
        listOf(
            Chapter(startTimeOffset * TICKS_PER_MS, "IntroStart"),
            Chapter(endTimeOffset * TICKS_PER_MS, "IntroEnd"),
        )
    }

/** The episode to offer on a show's page: the first one not yet watched. */
fun nextUnwatched(episodes: List<Item>): Item? = episodes.firstOrNull { it.userData?.played != true }

/**
 * Translates the chips and search text into Plex's library query. Plex lists one type of item at
 * a time, so the first chosen chip wins, then the section's own type, then movies.
 */
fun plexBrowseParameters(query: BrowseQuery, sectionType: String?, genreKey: String?): Map<String, String> = buildMap {
    val filter = query.filter
    put("type", plexItemType(query, sectionType))
    put("sort", SORTS.getValue(filter.sort))
    if (filter.unwatched) put("unwatched", "1")
    genreKey?.let { put("genre", it) }
    filter.decade?.let { put("decade", it.toString()) }
    query.term.trim().takeIf { it.isNotEmpty() }?.let { put("title", it) }
}

private fun plexItemType(query: BrowseQuery, sectionType: String?): String {
    val chip = query.filter.types.firstNotNullOfOrNull { CHIP_TYPES[it] }
    return if (query.music) ALBUM_TYPE else chip ?: SECTION_ITEM_TYPE[sectionType] ?: MOVIE_TYPE
}

/**
 * The servers a Plex account can use, its own and those shared with it. A shared server has its
 * own token. Each server's addresses are ordered home network first, then direct, then Plex's relay.
 */
fun plexLinkedServers(resources: List<PlexResource>, accountToken: String, user: PlexUser): List<LinkedServer> =
    resources.filter { "server" in it.provides }.map { server ->
        LinkedServer(
            name = server.name,
            owned = server.owned,
            token = server.accessToken ?: accountToken,
            addresses = server.connections.sortedBy(::connectionRank).map { it.uri },
            accountId = user.id.toString(),
            accountName = user.title ?: user.username ?: "Plex",
            id = server.clientIdentifier,
        )
    }

private fun connectionRank(connection: PlexConnection): Int = when {
    connection.relay -> 2
    connection.local -> 0
    else -> 1
}

/**
 * Decides how to play a Plex item. The file is played as it is when this device can decode its
 * container, video and audio. Otherwise the server converts it to an HLS stream.
 */
fun plexStreamPlan(baseUrl: String, meta: PlexMeta, codecs: DeviceCodecs, choice: TrackChoice): StreamPlan? {
    val wanted = choice.version.toIntOrNull() ?: 0
    val version = if (meta.media.getOrNull(wanted) == null) 0 else wanted
    val media = meta.media.getOrNull(version) ?: return null
    val part = media.parts.firstOrNull() ?: return null
    val direct = canPlayDirectly(media, codecs) && fits(media, choice)
    val session = UUID.randomUUID().toString()
    return StreamPlan(
        itemId = meta.ratingKey,
        url = if (direct) baseUrl + part.key else baseUrl + transcodePath(meta.ratingKey, session, choice, version),
        isTranscode = !direct,
        mediaSourceId = meta.ratingKey,
        playSessionId = session.takeIf { !direct },
        liveStreamId = null,
        subtitles = part.streams.mapNotNull { sidecarSubtitle(baseUrl, it) },
        audioLanguage = languageOf(part, choice.audioIndex),
        subtitleLanguage = languageOf(part, choice.subtitleIndex),
        subtitlesOff = choice.subtitleIndex == SUBTITLES_OFF,
        audioOrdinal = part.streams.filter { it.streamType == AUDIO_STREAM }.indexOfFirst { it.id == choice.audioIndex },
        durationTicks = meta.duration?.times(TICKS_PER_MS),
    )
}

private fun canPlayDirectly(media: PlexMedia, codecs: DeviceCodecs): Boolean =
    media.container in DIRECT_CONTAINERS &&
        appCodec(media.videoCodec) in codecs.video &&
        appCodec(media.audioCodec) in codecs.audio

/** A picture wider than the limit picked in the player has to be scaled down by the server. */
private fun fits(media: PlexMedia, choice: TrackChoice): Boolean =
    choice.maxHeight == 0 || (media.width ?: Int.MAX_VALUE) <= choice.maxWidth

private fun appCodec(plexCodec: String?): String? = plexCodec?.lowercase()?.let { CODEC_NAMES[it] ?: it }

private fun languageOf(part: PlexPart, streamId: Int): String? =
    part.streams.firstOrNull { streamId >= 0 && it.id == streamId }?.languageTag

private fun sidecarSubtitle(baseUrl: String, stream: PlexStream): ExternalSubtitle? {
    val key = stream.key?.takeIf { stream.streamType == SUBTITLE_STREAM } ?: return null
    val mimeType = SUBTITLE_MIME[stream.codec?.lowercase()] ?: return null
    return ExternalSubtitle(baseUrl + key, mimeType, stream.languageTag, stream.displayTitle)
}

private const val PLEX_DEFAULT_HEIGHT = 1080
private const val PLEX_WIDE = 16
private const val PLEX_TALL = 9
private const val BITS_PER_KILOBIT = 1000

private fun transcodePath(ratingKey: String, session: String, choice: TrackChoice, version: Int): String {
    val parameters = buildMap {
        put("path", "/library/metadata/$ratingKey")
        put("mediaIndex", version.toString())
        put("partIndex", "0")
        put("protocol", "hls")
        put("directPlay", "0")
        put("directStream", "1")
        put("fastSeek", "1")
        put("videoQuality", "100")
        val height = choice.maxHeight.takeIf { it > 0 } ?: PLEX_DEFAULT_HEIGHT
        put("videoResolution", "${height * PLEX_WIDE / PLEX_TALL}x$height")
        put("maxVideoBitrate", (bitrateFor(height) / BITS_PER_KILOBIT).toString())
        put("location", "lan")
        put("session", session)
        if (choice.audioIndex >= 0) put("audioStreamID", choice.audioIndex.toString())
        if (choice.subtitleIndex >= 0) {
            put("subtitleStreamID", choice.subtitleIndex.toString())
            put("subtitles", "burn")
        }
    }
    return "/video/:/transcode/universal/start.m3u8?" + queryString(parameters)
}

fun queryString(parameters: Map<String, String>): String =
    parameters.entries.joinToString("&") { (name, value) -> "$name=${URLEncoder.encode(value, "UTF-8")}" }
