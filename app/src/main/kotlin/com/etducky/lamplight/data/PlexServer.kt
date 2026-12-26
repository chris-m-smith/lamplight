package com.etducky.lamplight.data

import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.plugins.timeout
import io.ktor.client.request.HttpRequestBuilder
import io.ktor.client.plugins.ResponseException
import io.ktor.client.request.forms.FormDataContent
import io.ktor.client.request.get
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.Parameters
import io.ktor.client.request.header
import io.ktor.client.request.parameter
import io.ktor.client.request.post
import io.ktor.client.request.url
import io.ktor.serialization.kotlinx.json.json
import kotlinx.coroutines.CancellationException

private const val PLEX_TV = "https://plex.tv/api/v2"
private const val LINK_URL = "plex.tv/link"
private const val LIBRARY = "com.plexapp.plugins.library"
private const val ROW_LIMIT = 16
private const val PROBE_MS = 4_000L
private const val SEARCH_LIMIT = 30
private const val POSTER_PX = 480
private const val WIDE_PX = 640
private const val BACKDROP_PX = 1280
private val SEARCHABLE = setOf("movie", "show", "episode")

/**
 * Plex. Sign-in goes through plex.tv with a link code, and everything else is asked of the
 * user's own server. Plex has no per-item favorites, and its live TV is not supported here.
 */
class PlexServer(private val session: Session) : MediaServer {
    private val client = HttpClient(OkHttp) {
        expectSuccess = true
        install(HttpTimeout)
        install(ContentNegotiation) { json(plexJson) }
    }

    /** What kind of library each section is, and each section's genre ids by name. Filled as they are listed. */
    private val sectionTypes = HashMap<String, String>()
    private val genreKeys = HashMap<String, Map<String, String>>()

    override val supportsFavorites = false
    override val limitsFrameRate = false
    override val usesLinkCode = true

    override val streamHeaders: Map<String, String> get() = identity() + ("X-Plex-Token" to session.token)

    override suspend fun login(server: String, username: String, password: String): Unit =
        error("Plex signs in with a Plex account or a link code.")

    /** The password goes to plex.tv in the body of the request and is not kept. */
    override suspend fun accountServers(username: String, password: String, addressGiven: Boolean): List<LinkedServer> {
        val user: PlexUser = try {
            client.post {
                plexTv("/users/signin", token = null)
                setBody(FormDataContent(Parameters.build {
                    append("login", username)
                    append("password", password)
                    append("rememberMe", "true")
                }))
            }.body<PlexUser>()
        } catch (e: ResponseException) {
            error(plexSignInProblem(e.response.status.value, e.response.bodyAsText(), addressGiven))
        }
        val accountToken = user.authToken ?: error("Plex's answer to the sign-in could not be read.")
        return servers(accountToken, user)
    }

    override suspend fun requestLinkCode(): LinkCode {
        val pin: PlexPin = client.post { plexTv("/pins", token = null) }.body()
        return LinkCode(pin.id.toString(), pin.code, LINK_URL)
    }

    override suspend fun completeLink(link: LinkCode): List<LinkedServer>? {
        val pin: PlexPin = client.get {
            plexTv("/pins/${link.id}", token = null)
            parameter("code", link.code)
        }.body()
        val accountToken = pin.authToken ?: return null
        val user: PlexUser = client.get { plexTv("/user", accountToken) }.body()
        return servers(accountToken, user)
    }

    /** The servers a signed-in account can use. */
    private suspend fun servers(accountToken: String, user: PlexUser): List<LinkedServer> {
        val resources: List<PlexResource> = client.get {
            plexTv("/resources", accountToken)
            parameter("includeHttps", 1)
            parameter("includeRelay", 1)
        }.body()
        return plexLinkedServers(resources, accountToken, user)
    }

    /** Uses the first of the server's addresses that answers, so the same sign-in works at home and away. */
    override suspend fun signInTo(server: LinkedServer) {
        val address = server.addresses.firstOrNull { answers(it, server.token) }
            ?: error("Can't reach ${server.name}. It may be offline, or its remote access may be off.")
        val profileId = "plex-${server.accountId}-${server.name}"
        session.signIn(Profile(profileId, server.accountName, server.token, address, ServerKind.PLEX, server.name))
    }

    private suspend fun answers(address: String, token: String): Boolean = try {
        client.get {
            url("$address/identity")
            header("X-Plex-Token", token)
            timeout { requestTimeoutMillis = PROBE_MS }
        }
        true
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        false
    }

    override suspend fun views(): List<Item> {
        val sections = container("/library/sections").directories
        sections.forEach { sectionTypes[it.key] = it.type }
        return sections.mapNotNull { it.toLibrary() }
    }

    /** Plex keeps one "on deck" list. Items already started are the resume row and the rest are next up. */
    override suspend fun resume(): List<Item> = onDeck().filter { it.resumeTicks > 0 }

    override suspend fun nextUp(): List<Item> = onDeck().filter { it.resumeTicks == 0L }

    private suspend fun onDeck(): List<Item> = items("/library/onDeck") { window(0, ROW_LIMIT) }

    override suspend fun latest(): List<Item> = items("/library/recentlyAdded") { window(0, ROW_LIMIT) }

    override suspend fun browse(query: BrowseQuery, startIndex: Int, limit: Int): ItemsPage =
        if (query.parentId == null && query.term.isNotBlank()) search(query.term, startIndex) else list(query, startIndex, limit)

    /** Search across every library. Plex returns it in one answer, so later pages are empty. */
    private suspend fun search(term: String, startIndex: Int): ItemsPage {
        if (startIndex > 0) return ItemsPage()
        val hubs = container("/hubs/search") {
            parameter("query", term.trim())
            parameter("limit", SEARCH_LIMIT)
        }.hubs
        val found = hubs.flatMap { it.metadata }.filter { it.type in SEARCHABLE }.map { it.toItem() }
        return ItemsPage(found, found.size)
    }

    private suspend fun list(query: BrowseQuery, startIndex: Int, limit: Int): ItemsPage {
        val section = query.parentId
        if (section != null && section !in sectionTypes) views()
        val parameters = plexBrowseParameters(query, section?.let { sectionTypes[it] }, genreKey(section, query.filter.genre))
        val answer = container(section?.let { "/library/sections/$it/all" } ?: "/library/all") {
            parameters.forEach { (name, value) -> parameter(name, value) }
            window(startIndex, limit)
        }
        return ItemsPage(answer.metadata.map { it.toItem() }, answer.totalSize ?: answer.size)
    }

    private fun genreKey(section: String?, genre: String?): String? {
        val keys = genreKeys[section ?: return null] ?: return null
        return keys[genre ?: return null]
    }

    /** Plex has no ready-made suggestions for a client, so this is the best-rated of what is still unwatched. */
    override suspend fun recommendations(): List<Shelf> {
        val unwatched = items("/library/all") {
            parameter("type", 1)
            parameter("unwatched", 1)
            parameter("sort", "rating:desc")
            window(0, ROW_LIMIT)
        }
        return listOf(Shelf("Top rated and unwatched", unwatched)).filter { it.items.isNotEmpty() }
    }

    override suspend fun similar(itemId: String): List<Item> =
        items("/library/metadata/$itemId/similar") { window(0, ROW_LIMIT) }

    override suspend fun genres(parentId: String?): List<String> {
        val section = parentId ?: return emptyList()
        val genres = container("/library/sections/$section/genre").directories
        genreKeys[section] = genres.associate { it.title to it.key }
        return genres.map { it.title }
    }

    override suspend fun item(id: String): Item = meta(id).toItem()

    private suspend fun meta(id: String): PlexMeta =
        container("/library/metadata/$id") { parameter("includeMarkers", 1) }.metadata.first()

    override suspend fun seasons(seriesId: String): List<Item> = items("/library/metadata/$seriesId/children")

    override suspend fun episodes(seriesId: String, seasonId: String): List<Item> = items("/library/metadata/$seasonId/children")

    override suspend fun nextUpIn(seriesId: String): Item? = nextUnwatched(allEpisodes(seriesId))

    override suspend fun nextEpisode(episode: Item): Item? {
        val seriesId = episode.seriesId.takeIf { episode.isEpisode } ?: return null
        return nextAfter(allEpisodes(seriesId), episode.id)
    }

    private suspend fun allEpisodes(seriesId: String): List<Item> = items("/library/metadata/$seriesId/allLeaves")

    override suspend fun tracks(albumId: String): List<Item> = items("/library/metadata/$albumId/children")

    override suspend fun channels(): List<Item> = emptyList()

    override suspend fun recordings(): List<Item> = emptyList()

    override suspend fun programs(windowStart: String, windowEnd: String): List<Item> = emptyList()

    override suspend fun setPlayed(id: String, played: Boolean) {
        client.get {
            plex(if (played) "/:/scrobble" else "/:/unscrobble")
            parameter("identifier", LIBRARY)
            parameter("key", id)
        }
    }

    override suspend fun setFavorite(id: String, favorite: Boolean) = Unit

    override suspend fun playbackPlan(itemId: String, codecs: DeviceCodecs, choice: TrackChoice): StreamPlan? =
        plexStreamPlan(session.serverUrl, meta(itemId), codecs, choice)

    override suspend fun introRange(item: Item): LongRange? = introRange(item.chapters)

    /** Plex takes progress as a timeline update, and a finished transcode has to be told to stop. */
    override suspend fun report(event: PlaybackEvent, report: PlaybackReport) {
        client.get {
            plex("/:/timeline")
            parameter("identifier", LIBRARY)
            parameter("ratingKey", report.itemId)
            parameter("key", "/library/metadata/${report.itemId}")
            parameter("state", timelineState(event, report.isPaused))
            parameter("time", report.positionTicks / TICKS_PER_MS)
            parameter("duration", report.runTimeTicks?.div(TICKS_PER_MS))
        }
        val transcode = report.playSessionId.takeIf { event == PlaybackEvent.STOPPED } ?: return
        client.get {
            plex("/video/:/transcode/universal/stop")
            parameter("session", transcode)
        }
    }

    private fun timelineState(event: PlaybackEvent, paused: Boolean): String = when {
        event == PlaybackEvent.STOPPED -> "stopped"
        paused -> "paused"
        else -> "playing"
    }

    override fun posterUrl(item: Item): String = picture(item.art?.poster, POSTER_PX, POSTER_PX)

    override fun squareUrl(item: Item): String = picture(item.art?.poster, POSTER_PX, POSTER_PX)

    override fun wideUrl(item: Item): String = picture(item.art?.wide ?: item.art?.backdrop, WIDE_PX, WIDE_PX)

    override fun backdropUrl(item: Item): String = picture(item.art?.backdrop, BACKDROP_PX, BACKDROP_PX)

    /** The original file. Common music formats play without conversion. */
    override fun audioUrl(track: Item): String = session.serverUrl + track.mediaPath.orEmpty()

    /** The server resizes pictures on request. The token rides in the address because image loads carry no headers. */
    private fun picture(path: String?, width: Int, height: Int): String {
        val source = path ?: return ""
        val parameters = mapOf(
            "width" to width.toString(),
            "height" to height.toString(),
            "minSize" to "1",
            "url" to source,
            "X-Plex-Token" to session.token,
        )
        return "${session.serverUrl}/photo/:/transcode?${queryString(parameters)}"
    }

    private suspend fun items(path: String, configure: HttpRequestBuilder.() -> Unit = {}): List<Item> =
        container(path, configure).metadata.map { it.toItem() }

    private suspend fun container(path: String, configure: HttpRequestBuilder.() -> Unit = {}): PlexContainer {
        val envelope: PlexEnvelope = client.get {
            plex(path)
            configure()
        }.body()
        return envelope.container
    }

    private fun HttpRequestBuilder.window(start: Int, size: Int) {
        parameter("X-Plex-Container-Start", start)
        parameter("X-Plex-Container-Size", size)
    }

    private fun HttpRequestBuilder.plex(path: String) {
        url(session.serverUrl + path)
        streamHeaders.forEach { (name, value) -> header(name, value) }
        header("Accept", "application/json")
    }

    private fun HttpRequestBuilder.plexTv(path: String, token: String?) {
        url(PLEX_TV + path)
        identity().forEach { (name, value) -> header(name, value) }
        header("Accept", "application/json")
        token?.let { header("X-Plex-Token", it) }
    }

    /** The headers that tell Plex which app and device is asking. */
    private fun identity(): Map<String, String> = mapOf(
        "X-Plex-Client-Identifier" to session.deviceId,
        "X-Plex-Product" to CLIENT_NAME,
        "X-Plex-Version" to CLIENT_VERSION,
        "X-Plex-Platform" to "Android",
        "X-Plex-Device-Name" to "Android TV",
    )
}
