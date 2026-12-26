package com.etducky.lamplight.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import kotlinx.serialization.json.JsonObject

/** Emby measures time in 100 ns ticks. */
const val TICKS_PER_MS = 10_000L
private const val TICKS_PER_SECOND = 10_000_000L
private const val SECONDS_PER_MINUTE = 60L
private const val MINUTES_PER_HOUR = 60L

/** A position, as on a player: 1:04:09. */
fun formatTicks(ticks: Long): String {
    val seconds = ticks / TICKS_PER_SECOND
    val minutes = seconds / SECONDS_PER_MINUTE
    return "%d:%02d:%02d".format(minutes / MINUTES_PER_HOUR, minutes % MINUTES_PER_HOUR, seconds % SECONDS_PER_MINUTE)
}

/** A length, as people say it: 52 min, or 1 h 52 min. */
fun formatRuntime(ticks: Long): String {
    val minutes = (ticks / TICKS_PER_SECOND / SECONDS_PER_MINUTE).coerceAtLeast(1)
    val hours = minutes / MINUTES_PER_HOUR
    return if (hours > 0) "$hours h ${minutes % MINUTES_PER_HOUR} min" else "$minutes min"
}

// Property names are camelCase here and PascalCase on the wire. See embyJson in EmbyServer.kt.
// Plex answers are translated into these same shapes in PlexMapping.kt.

@DoNotMutate
@Serializable
data class LoginRequest(val username: String, val pw: String)

/** What a server says about itself before anyone has signed in. Only Jellyfin gives a product name. */
@DoNotMutate
@Serializable
data class PublicInfo(val id: String = "", val productName: String = "")

@DoNotMutate
@Serializable
data class AuthResult(val user: User, val accessToken: String)

@DoNotMutate
@Serializable
data class User(val id: String, val name: String = "")

@DoNotMutate
@Serializable
data class ItemsPage(val items: List<Item> = emptyList(), val totalRecordCount: Int = 0)

@DoNotMutate
@Serializable
data class UserData(
    val playbackPositionTicks: Long = 0,
    val played: Boolean = false,
    val isFavorite: Boolean = false,
)

@DoNotMutate
@Serializable
data class Item(
    val id: String = "",
    val name: String = "",
    val type: String = "",
    val collectionType: String? = null,
    val isFolder: Boolean = false,
    val overview: String? = null,
    val seriesName: String? = null,
    val seriesId: String? = null,
    val seasonId: String? = null,
    val backdropImageTags: List<String> = emptyList(),
    val parentBackdropItemId: String? = null,
    val indexNumber: Int? = null,
    val parentIndexNumber: Int? = null,
    val productionYear: Int? = null,
    val officialRating: String? = null,
    val runTimeTicks: Long? = null,
    val userData: UserData? = null,
    val albumArtist: String? = null,
    val albumId: String? = null,
    val channelNumber: String? = null,
    val channelId: String? = null,
    val currentProgram: Item? = null,
    val startDate: String? = null,
    val endDate: String? = null,
    val mediaStreams: List<MediaStream> = emptyList(),
    /** More than one entry means the server holds several versions, such as 4K and 1080p. */
    val mediaSources: List<MediaSource> = emptyList(),
    val chapters: List<Chapter> = emptyList(),
    /** Trailer files kept on the server beside the title. */
    val localTrailerCount: Int = 0,
    /** Trailers on the web, usually on a video site. */
    val remoteTrailers: List<RemoteTrailer> = emptyList(),
    /** Set only for Plex, which addresses pictures and files by path. */
    @Transient val art: ArtPaths? = null,
    @Transient val mediaPath: String? = null,
    /** Set only for titles from the requests server, whose pictures are full web addresses. */
    @Transient val remoteArt: ArtPaths? = null,
    @Transient val request: RequestInfo? = null,
    /** The day a film was released or an episode first aired, as the server sends it. */
    val premiereDate: String? = null,
    /** The audience score out of ten. */
    val communityRating: Double? = null,
    val genres: List<String> = emptyList(),
    /** For a series, the networks it is shown on. */
    val studios: List<Studio> = emptyList(),
    /** For a series, whether it has ended or is still being made. */
    val status: String? = null,
)

@DoNotMutate
@Serializable
data class Studio(val name: String = "")

/** A titled row of items, such as "Because you watched Northbound". */
@DoNotMutate
data class Shelf(val title: String, val items: List<Item>)

@DoNotMutate
@Serializable
data class RemoteTrailer(val url: String = "", val name: String? = null)

@DoNotMutate
@Serializable
data class Chapter(val startPositionTicks: Long = 0, val markerType: String? = null)

/** A signed-in user on one server. Several can be saved and switched between. */
@Serializable
data class Profile(
    val userId: String,
    val name: String,
    val token: String,
    val serverUrl: String = "",
    val kind: ServerKind = ServerKind.EMBY,
    val serverName: String = "",
) {
    /** Which server this profile is on, for telling profiles apart: "Plex, Den". */
    val place: String get() = listOf(kind.label, serverName).filter { it.isNotEmpty() }.joinToString(", ")
}

/**
 * What was picked on the detail page before playing. -1 leaves a stream to the server, and an
 * empty version means the first one the server lists.
 */
data class TrackChoice(
    val audioIndex: Int = -1,
    val subtitleIndex: Int = -1,
    val version: String = "",
    /** Ask the server for a converted stream even if the device says it can play the original. */
    val convert: Boolean = false,
    /** Picked in the player. 0 keeps the original. Anything else has the server scale the picture down to fit. */
    val maxHeight: Int = 0,
    /** Picked in the player. 0 keeps the original. Anything else has the server drop frames to fit. */
    val maxFrameRate: Int = 0,
) {
    /** Limits are named by height, and applied by width because films are often cropped in height. */
    val maxWidth: Int get() = maxHeight * WIDE_NUMERATOR / WIDE_DENOMINATOR
}

/** A stream index that leaves the pick to the server. */
const val SERVER_PICKS = -1

/** A subtitle index that asks for no subtitles at all. */
const val SUBTITLES_OFF = -2

private const val WIDE_NUMERATOR = 16
private const val WIDE_DENOMINATOR = 9
private const val FULL_BITRATE = 120_000_000
private val BITRATE_BY_HEIGHT = listOf(480 to 2_000_000, 720 to 5_000_000, 1080 to 12_000_000)

/** Heights and frame rates offered in the player, largest first. */
val HEIGHT_LIMITS = listOf(1080, 720, 480)
val FRAME_RATE_LIMITS = listOf(30, 24)

/** A sensible bitrate, in bits a second, for a picture limited to [maxHeight]. No limit gets the full rate. */
fun bitrateFor(maxHeight: Int): Int =
    BITRATE_BY_HEIGHT.firstOrNull { maxHeight in 1..it.first }?.second ?: FULL_BITRATE

val Item.isEpisode: Boolean get() = type == "Episode"

/** The series an episode belongs to, when the server says which. Null for anything else. */
val Item.ownSeriesId: String? get() = seriesId.takeIf { isEpisode }

/** The title to ask the server about for "More like this". Single episodes have no look-alikes, so an episode asks for its series. */
val Item.similarSource: String get() = ownSeriesId ?: id

val Item.episodeCode: String? get() = indexNumber?.let { "S${parentIndexNumber ?: 1}E$it" }

val Item.resumeTicks: Long get() = userData?.playbackPositionTicks ?: 0L

/** "20 min left" for something started, otherwise its length. */
val Item.timeLeft: String
    get() {
        val total = runTimeTicks ?: return ""
        return if (resumeTicks > 0) "${formatRuntime(total - resumeTicks)} left" else formatRuntime(total)
    }

/** How far through the item the user is, from 0 to 1. */
val Item.progress: Float
    get() {
        val total = runTimeTicks?.takeIf { it > 0 } ?: return 0f
        val position = userData?.playbackPositionTicks ?: 0L
        return (position.toFloat() / total).coerceIn(0f, 1f)
    }

val Item.title: String
    get() = if (isEpisode) listOfNotNull(seriesName, episodeCode).joinToString(" ").ifEmpty { name } else name

@DoNotMutate
@Serializable
data class PlaybackInfoRequest(
    val deviceProfile: JsonObject,
    /** Newer servers read the picked streams from the body. Older ones read them from the address. Both are sent. */
    val audioStreamIndex: Int? = null,
    val subtitleStreamIndex: Int? = null,
    val mediaSourceId: String? = null,
)

@DoNotMutate
@Serializable
data class PlaybackInfo(
    val mediaSources: List<MediaSource> = emptyList(),
    val playSessionId: String? = null,
    /** Set by the server when it will not play the title for this account at all. */
    val errorCode: String? = null,
)

@Serializable
data class MediaSource(
    val id: String,
    val name: String? = null,
    val supportsDirectPlay: Boolean = false,
    val supportsDirectStream: Boolean = false,
    val directStreamUrl: String? = null,
    val transcodingUrl: String? = null,
    val liveStreamId: String? = null,
    val mediaStreams: List<MediaStream> = emptyList(),
    val container: String? = null,
    /** False when the server will not convert or repackage this title for the signed-in account. */
    val supportsTranscoding: Boolean = true,
) {
    /** What to call this version in a list: its picture quality, plus its own name when that adds something. */
    val label: String
        get() {
            val quality = qualityName(mediaStreams.firstOrNull { it.type == "Video" }?.width ?: 0)
            return listOfNotNull(quality, name?.takeIf { it != quality }).joinToString("  ").ifEmpty { "Version" }
        }
}

private val QUALITY_BY_WIDTH = listOf(3800 to "4K", 1900 to "1080p", 1260 to "720p", 1 to "SD")

/** The everyday name for a picture width. Widths are used because films are often cropped in height. */
fun qualityName(width: Int): String? = QUALITY_BY_WIDTH.firstOrNull { width >= it.first }?.second

@Serializable
data class MediaStream(
    val index: Int = -1,
    val type: String = "",
    val language: String? = null,
    val displayTitle: String? = null,
    val width: Int? = null,
    val height: Int? = null,
    val deliveryMethod: String? = null,
    val deliveryUrl: String? = null,
) {
    val label: String get() = displayTitle ?: language ?: "Track $index"
}

@DoNotMutate
@Serializable
data class PlaybackReport(
    val itemId: String,
    val mediaSourceId: String,
    val playSessionId: String?,
    val positionTicks: Long,
    val isPaused: Boolean,
    val playMethod: String,
    val liveStreamId: String? = null,
    val runTimeTicks: Long? = null,
    val canSeek: Boolean = true,
)
