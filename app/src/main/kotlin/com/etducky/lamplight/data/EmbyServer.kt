package com.etducky.lamplight.data

import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.request.HttpRequestBuilder
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import io.ktor.client.request.header
import io.ktor.client.request.parameter
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.request.url
import io.ktor.http.ContentType
import io.ktor.http.contentType
import io.ktor.serialization.kotlinx.json.json
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNamingStrategy

const val CLIENT_NAME = "Lamplight"
const val CLIENT_VERSION = "1.0"
private const val ROW_LIMIT = 16
private const val GUIDE_LIMIT = 2000
private const val SHELF_LIMIT = 3
private const val POSTER_HEIGHT_PX = 480
private const val SQUARE_HEIGHT_PX = 320
private const val WIDE_HEIGHT_PX = 320
private const val BACKDROP_WIDTH_PX = 1280
private const val AUDIO_QUERY = "MaxStreamingBitrate=320000&Container=mp3,aac,m4a,flac,ogg,opus,wav" +
    "&TranscodingContainer=mp3&TranscodingProtocol=http&AudioCodec=mp3"

/** Emby and Jellyfin use PascalCase keys. This maps them to camelCase properties in both directions. */
@OptIn(ExperimentalSerializationApi::class)
val embyJson = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
    encodeDefaults = true
    namingStrategy = JsonNamingStrategy { _, _, name -> name.replaceFirstChar { it.uppercase() } }
}

@DoNotMutate
@Serializable
private data class Recommendation(
    val baselineItemName: String? = null,
    val recommendationType: String = "",
    val items: List<Item> = emptyList(),
)

@DoNotMutate
@Serializable
private data class MediaSegments(val items: List<MediaSegment> = emptyList())

@DoNotMutate
@Serializable
private data class MediaSegment(val type: String = "", val startTicks: Long = 0, val endTicks: Long = 0)

/**
 * Emby and Jellyfin. Jellyfin began as a copy of Emby and still answers almost the same calls,
 * so one class serves both. The differences are the sign-in header, a handful of user-scoped
 * paths, and where intro markers live. Each is decided by [kind] in one small function below.
 */
class EmbyServer(private val session: Session, private val kind: ServerKind) : MediaServer {
    private val client = HttpClient(OkHttp) {
        expectSuccess = true
        install(ContentNegotiation) { json(embyJson) }
    }

    private val isJellyfin: Boolean get() = kind == ServerKind.JELLYFIN

    override val supportsFavorites = true
    override val limitsFrameRate = true
    override val usesLinkCode = false

    override val streamHeaders: Map<String, String>
        get() = if (isJellyfin) mapOf("Authorization" to identity(session.token)) else mapOf("X-Emby-Token" to session.token)

    /**
     * Signs in to the server at the address, as the kind of server it turns out to be. Emby and
     * Jellyfin take the same username and password, so picking the other one of the two on the
     * sign-in screen still signs in, and the profile is saved as what the server is.
     */
    override suspend fun login(server: String, username: String, password: String) {
        val info = publicInfo(server)
        // A Plex server at the address is reported, so the sign-in can go on at plex.tv.
        if (saysNothing(info)) plexAt(server)?.let { throw PlexAddress(it) }
        val found = serverKindOf(info, kind)
        val base = normalizeServerUrl(server, found)
        val result: AuthResult = client.post {
            url("$base/Users/AuthenticateByName")
            header(if (found == ServerKind.JELLYFIN) "Authorization" else "X-Emby-Authorization", identity(token = "", found))
            jsonBody(LoginRequest(username, password))
        }.body()
        session.signIn(Profile(result.user.id, result.user.name, result.accessToken, base, found, hostOf(base)))
    }

    /** The server's own description, or nothing when it does not answer or the answer cannot be read. */
    private suspend fun publicInfo(server: String): PublicInfo? = try {
        client.get(publicInfoUrl(server)).body<PublicInfo>()
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }

    override suspend fun accountServers(username: String, password: String, addressGiven: Boolean): List<LinkedServer> =
        error("${kind.label} signs in at its own address.")

    override suspend fun requestLinkCode(): LinkCode = error("${kind.label} signs in with a username and password.")

    override suspend fun completeLink(link: LinkCode): List<LinkedServer>? = null

    override suspend fun signInTo(server: LinkedServer): Unit = error("${kind.label} signs in with a username and password.")

    override suspend fun views(): List<Item> = page(userPath("/Views", "/UserViews")).items

    override suspend fun resume(): List<Item> = page(userPath("/Items/Resume", "/UserItems/Resume")) {
        parameter("MediaTypes", "Video")
        parameter("Recursive", true)
        parameter("Limit", ROW_LIMIT)
        // The versions come along so that a card can say which picture quality it resumes.
        url.parameters["Fields"] = "Overview,MediaSources,MediaStreams"
    }.items

    override suspend fun nextUp(): List<Item> = page("/Shows/NextUp") { parameter("Limit", ROW_LIMIT) }.items

    override suspend fun nextUpIn(seriesId: String): Item? = page("/Shows/NextUp") {
        parameter("SeriesId", seriesId)
        parameter("Limit", 1)
    }.items.firstOrNull()

    override suspend fun latest(): List<Item> = client.get {
        emby(userPath("/Items/Latest", "/Items/Latest"))
        parameter("Limit", ROW_LIMIT)
    }.body()

    override suspend fun browse(query: BrowseQuery, startIndex: Int, limit: Int): ItemsPage = page(itemsPath()) {
        browseParameters(query).forEach { (name, value) -> parameter(name, value) }
        parameter("StartIndex", startIndex)
        parameter("Limit", limit)
    }

    /** The server groups its suggestions by what they are based on. Each group becomes one row. */
    override suspend fun recommendations(): List<Shelf> {
        val groups: List<Recommendation> = client.get {
            emby("/Movies/Recommendations")
            parameter("CategoryLimit", SHELF_LIMIT)
            parameter("ItemLimit", ROW_LIMIT)
        }.body()
        return groups.filter { it.items.isNotEmpty() }.map { Shelf(shelfTitle(it), it.items) }
    }

    private fun shelfTitle(group: Recommendation): String {
        val basis = group.baselineItemName ?: return "Recommended"
        return if (group.recommendationType.startsWith("Similar")) "Because you watched $basis" else "Related to $basis"
    }

    override suspend fun similar(itemId: String): List<Item> =
        page("/Items/$itemId/Similar") { parameter("Limit", ROW_LIMIT) }.items

    override suspend fun genres(parentId: String?): List<String> =
        page("/Genres") { parameter("ParentId", parentId) }.items.map { it.name }

    override suspend fun item(id: String): Item = client.get { emby("${itemsPath()}/$id") }.body()

    override suspend fun localTrailers(itemId: String): List<Item> = client.get { emby("${itemsPath()}/$itemId/LocalTrailers") }.body()

    override suspend fun seasons(seriesId: String): List<Item> = page("/Shows/$seriesId/Seasons").items

    override suspend fun episodes(seriesId: String, seasonId: String): List<Item> =
        page("/Shows/$seriesId/Episodes") {
            parameter("SeasonId", seasonId)
            // Asked for by name so that each episode's line can show when it aired and how it scored.
            url.parameters["Fields"] = "Overview,PremiereDate,CommunityRating"
        }.items

    override suspend fun nextEpisode(episode: Item): Item? {
        val seriesId = episode.seriesId.takeIf { episode.isEpisode } ?: return null
        val nearby = page("/Shows/$seriesId/Episodes") { parameter("AdjacentTo", episode.id) }.items
        return nextAfter(nearby, episode.id)
    }

    override suspend fun tracks(albumId: String): List<Item> = page(itemsPath()) {
        parameter("ParentId", albumId)
        parameter("IncludeItemTypes", "Audio")
        parameter("SortBy", "ParentIndexNumber,IndexNumber")
    }.items

    override suspend fun channels(): List<Item> =
        page("/LiveTv/Channels") { parameter("AddCurrentProgram", true) }.items

    override suspend fun recordings(): List<Item> = page("/LiveTv/Recordings") { parameter("Limit", ROW_LIMIT) }.items

    override suspend fun programs(windowStart: String, windowEnd: String): List<Item> = page("/LiveTv/Programs") {
        parameter("MinEndDate", windowStart)
        parameter("MaxStartDate", windowEnd)
        parameter("SortBy", "StartDate")
        parameter("Limit", GUIDE_LIMIT)
    }.items

    override suspend fun setPlayed(id: String, played: Boolean) =
        toggle(userPath("/PlayedItems/$id", "/UserPlayedItems/$id"), played)

    override suspend fun setFavorite(id: String, favorite: Boolean) =
        toggle(userPath("/FavoriteItems/$id", "/UserFavoriteItems/$id"), favorite)

    override suspend fun playbackPlan(itemId: String, codecs: DeviceCodecs, choice: TrackChoice): StreamPlan? {
        val info: PlaybackInfo = client.post {
            emby("/Items/$itemId/PlaybackInfo")
            parameter("IsPlayback", true)
            parameter("AutoOpenLiveStream", true)
            parameter("AudioStreamIndex", choice.audioIndex.takeIf { it >= 0 })
            // The server reads -1 as no subtitles, and a missing value as its own pick.
            val subtitle = choice.subtitleIndex.takeIf { it >= 0 || it == SUBTITLES_OFF }?.coerceAtLeast(-1)
            val audio = choice.audioIndex.takeIf { it >= 0 }
            val version = choice.version.ifEmpty { null }
            parameter("SubtitleStreamIndex", subtitle)
            parameter("MediaSourceId", version)
            parameter("MaxStreamingBitrate", bitrateFor(choice.maxHeight))
            jsonBody(PlaybackInfoRequest(deviceProfile(codecs.video, codecs.audio, choice, codecs.direct), audio, subtitle, version))
        }.body()
        return planStream(session.serverUrl, itemId, info, choice, session.deviceId, codecs)
    }

    /** Emby marks the intro in the item's chapters. Jellyfin keeps it in a separate list of segments. */
    override suspend fun introRange(item: Item): LongRange? =
        if (isJellyfin) jellyfinIntro(item.id) else introRange(item.chapters)

    private suspend fun jellyfinIntro(itemId: String): LongRange? = try {
        val segments: MediaSegments = client.get {
            emby("/MediaSegments/$itemId")
            parameter("includeSegmentTypes", "Intro")
        }.body()
        segments.items.firstOrNull { it.type == "Intro" }?.let { (it.startTicks / TICKS_PER_MS)..(it.endTicks / TICKS_PER_MS) }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null // Older servers have no segments endpoint. Playback goes on without a skip button.
    }

    override suspend fun report(event: PlaybackEvent, report: PlaybackReport) {
        client.post {
            emby("/Sessions/Playing${REPORT_PATHS.getValue(event)}")
            jsonBody(report)
        }
    }

    override fun posterUrl(item: Item): String = primaryUrl(item.seriesId.takeIf { item.isEpisode } ?: item.id, POSTER_HEIGHT_PX)

    /** Tracks rarely have a picture of their own, so they borrow their album's. */
    override fun squareUrl(item: Item): String = primaryUrl(item.albumId ?: item.id, SQUARE_HEIGHT_PX)

    /** An episode's own still, or the backdrop for anything else. */
    override fun wideUrl(item: Item): String = if (item.isEpisode) primaryUrl(item.id, WIDE_HEIGHT_PX) else backdropUrl(item)

    /** Episodes and seasons borrow their show's backdrop. */
    override fun backdropUrl(item: Item): String {
        val own = item.id.takeIf { item.backdropImageTags.isNotEmpty() }
        val owner = own ?: item.parentBackdropItemId ?: item.seriesId ?: item.id
        return "${session.serverUrl}/Items/$owner/Images/Backdrop?maxWidth=$BACKDROP_WIDTH_PX&quality=80"
    }

    /** The server plays the file as is when it can and converts to mp3 when it cannot. */
    override fun audioUrl(track: Item): String =
        "${session.serverUrl}/Audio/${track.id}/universal?UserId=${session.userId}&DeviceId=${session.deviceId}&$AUDIO_QUERY"

    private fun primaryUrl(itemId: String, maxHeight: Int): String =
        "${session.serverUrl}/Items/$itemId/Images/Primary?maxHeight=$maxHeight&quality=90"

    /** Emby scopes these paths under the user. Jellyfin 10.9 and later take the user as a parameter instead. */
    private fun userPath(emby: String, jellyfin: String): String =
        if (isJellyfin) jellyfin else "/Users/${session.userId}$emby"

    private fun itemsPath(): String = userPath("/Items", "/Items")

    private suspend fun page(path: String, configure: HttpRequestBuilder.() -> Unit = {}): ItemsPage = client.get {
        emby(path)
        parameter("Fields", "Overview")
        parameter("EnableImageTypes", "Primary,Backdrop")
        configure()
    }.body()

    private suspend fun toggle(path: String, on: Boolean) {
        if (on) client.post { emby(path) } else client.delete { emby(path) }
    }

    /** Every signed-in request: address, who is asking, and the user the answer is for. */
    private fun HttpRequestBuilder.emby(path: String) {
        url(session.serverUrl + path)
        parameter("UserId", session.userId)
        if (isJellyfin) {
            header("Authorization", identity(session.token))
        } else {
            header("X-Emby-Authorization", identity(token = ""))
            header("X-Emby-Token", session.token)
        }
    }

    /** The line that names this app and device. Jellyfin also carries the token in it. */
    /** The id of the Plex server at the address. Nothing when it is not one, or could not be asked. */
    private suspend fun plexAt(server: String): String? = try {
        plexMachineId(client.get(plexIdentityUrl(server)).bodyAsText())
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }

    private fun identity(token: String, of: ServerKind = kind): String {
        val scheme = if (of == ServerKind.JELLYFIN) "MediaBrowser" else "Emby"
        val base = "$scheme Client=\"$CLIENT_NAME\", Device=\"Android TV\", DeviceId=\"${session.deviceId}\", Version=\"$CLIENT_VERSION\""
        return if (token.isEmpty()) base else "$base, Token=\"$token\""
    }

    private inline fun <reified T> HttpRequestBuilder.jsonBody(body: T) {
        contentType(ContentType.Application.Json)
        setBody(body)
    }

    private companion object {
        val REPORT_PATHS = mapOf(
            PlaybackEvent.START to "",
            PlaybackEvent.PROGRESS to "/Progress",
            PlaybackEvent.STOPPED to "/Stopped",
        )
    }
}
