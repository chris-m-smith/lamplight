package com.etducky.lamplight.data

import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.plugins.expectSuccess
import io.ktor.client.request.HttpRequestBuilder
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.parameter
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.request.url
import io.ktor.client.statement.HttpResponse
import io.ktor.http.ContentType
import io.ktor.http.contentType
import io.ktor.http.isSuccess
import io.ktor.serialization.kotlinx.json.json
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.time.LocalDate

private const val API = "/api/v1"
private const val SESSION_COOKIE = "connect.sid="
private const val TMDB_IMAGES = "https://image.tmdb.org/t/p"
private const val RECENT_REQUESTS = 12
private const val SERVICE_LIMIT = 24
private const val MAX_PAGES_PER_LOAD = 10
private const val FORBIDDEN = 403
private const val TICKS_PER_MINUTE = 600_000_000L

private val seerrJson = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
    encodeDefaults = true
    coerceInputValues = true
}

/** Where a title stands on the requests server. */
@DoNotMutate
enum class RequestState(val label: String) {
    AVAILABLE("On your server"),
    REQUESTED("Requested"),
    NOT_REQUESTED("Not on your server"),
}

/** Seerr's status numbers: 2 and 3 are pending and processing, 4 and 5 are partly and fully available. */
private val STATES = mapOf(
    2 to RequestState.REQUESTED,
    3 to RequestState.REQUESTED,
    4 to RequestState.AVAILABLE,
    5 to RequestState.AVAILABLE,
)

/** What a card needs to know about a title from the requests server. */
@DoNotMutate
data class RequestInfo(val state: RequestState, val libraryId: String?)

@DoNotMutate
@Serializable
data class SeerrPage(val page: Int = 1, val totalPages: Int = 1, val results: List<SeerrTitle> = emptyList())

/** A genre or a streaming service, as the requests server lists them. */
@DoNotMutate
@Serializable
data class SeerrNamed(val id: Int = 0, val name: String = "", val displayPriority: Int = 0)

/** The state of the Discover filter chips. The default value means "no filter", which shows the shelves. */
@Serializable
data class DiscoverFilter(
    val mediaType: String? = null,
    val onServer: Boolean = false,
    val genre: SeerrNamed? = null,
    val service: SeerrNamed? = null,
    /** Only titles on the signed-in person's watchlist on the requests server. */
    val watchlist: Boolean = false,
) {
    val isActive: Boolean get() = mediaType != null || onServer || genre != null || service != null || watchlist

    /** Genres and services are listed per kind, so a kind is always in effect. Movies unless series is chosen. */
    val kind: String get() = mediaType ?: "movie"

    /** Choosing a kind again clears it. Changing kind drops the genre and service, whose ids differ by kind. */
    fun toggleKind(type: String): DiscoverFilter =
        DiscoverFilter(mediaType = type.takeIf { it != mediaType }, onServer = onServer, watchlist = watchlist)

    /** The watchlist comes as a plain list of titles, which cannot be narrowed by genre or service, so those are dropped. */
    fun toggleWatchlist(): DiscoverFilter = DiscoverFilter(mediaType = mediaType, onServer = onServer, watchlist = !watchlist)
}

/** What a kind of title can be filtered by. */
@DoNotMutate
data class DiscoverOptions(val genres: List<SeerrNamed>, val services: List<SeerrNamed>)

/**
 * The watchlist has a list of its own. Otherwise, with only "on my server" chosen, everything
 * trending is searched, and any other filter lists one kind.
 */
fun discoverPath(filter: DiscoverFilter): String = when {
    filter.watchlist -> "/discover/watchlist"
    filter.mediaType == null && filter.genre == null && filter.service == null -> "/discover/trending"
    filter.kind == "tv" -> "/discover/tv"
    else -> "/discover/movies"
}

fun discoverParameters(filter: DiscoverFilter, page: Int, region: String): Map<String, String> = buildMap {
    put("page", page.toString())
    filter.genre?.let { put("genre", it.id.toString()) }
    filter.service?.let {
        put("watchProviders", it.id.toString())
        put("watchRegion", region)
    }
}

/**
 * Applies the filters the requests server does not: whether the title is already in the library,
 * and for a list that mixes movies and series, such as the watchlist, which kind was chosen.
 */
fun matching(titles: List<SeerrTitle>, filter: DiscoverFilter): List<Item> = titles
    .filter { !filter.onServer || it.state() == RequestState.AVAILABLE }
    .filter { filter.mediaType == null || it.mediaType == filter.mediaType }
    .map { it.toItem() }

@DoNotMutate
@Serializable
data class SeerrTitle(
    val id: Int = 0,
    val mediaType: String = "",
    val title: String? = null,
    val name: String? = null,
    val overview: String? = null,
    val posterPath: String? = null,
    val backdropPath: String? = null,
    val releaseDate: String? = null,
    val firstAirDate: String? = null,
    val mediaInfo: SeerrMediaInfo? = null,
    /** The rest is sent for one title looked up on its own, and left out of lists. */
    val voteAverage: Double? = null,
    val genres: List<SeerrNamed> = emptyList(),
    /** A film's length in minutes. */
    val runtime: Int? = null,
    val status: String? = null,
    val lastAirDate: String? = null,
    val networks: List<SeerrNamed> = emptyList(),
)

/** The library id is filled in once the title is on the media server. Its name depends on the server kind. */
@DoNotMutate
@Serializable
data class SeerrMediaInfo(
    val status: Int = 1,
    val status4k: Int = 1,
    val jellyfinMediaId: String? = null,
    val ratingKey: String? = null,
)

/** What the requests server allows: which accounts can sign in, and whether it takes 4K requests. */
@Serializable
data class SeerrSettings(
    val localLogin: Boolean = true,
    val mediaServerLogin: Boolean = true,
    val movie4kEnabled: Boolean = false,
    val series4kEnabled: Boolean = false,
    val streamingRegion: String = "US",
) {
    fun takes4k(mediaType: String): Boolean = if (mediaType == "tv") series4kEnabled else movie4kEnabled
}

@DoNotMutate
@Serializable
private data class SeerrError(val message: String? = null, val error: String? = null)

@DoNotMutate
@Serializable
private data class SeerrLocalLogin(val email: String, val password: String)

@DoNotMutate
@Serializable
private data class SeerrRequests(val results: List<SeerrRequest> = emptyList())

@DoNotMutate
@Serializable
private data class SeerrRequest(val media: SeerrRequestMedia = SeerrRequestMedia())

@DoNotMutate
@Serializable
private data class SeerrRequestMedia(val tmdbId: Int = 0, val mediaType: String = "")

/** The watchlist names its titles by id only. */
@DoNotMutate
@Serializable
private data class SeerrWatchlist(val page: Int = 1, val totalPages: Int = 1, val results: List<SeerrRequestMedia> = emptyList())

@DoNotMutate
@Serializable
private data class SeerrLogin(val username: String, val password: String)

@DoNotMutate
@Serializable
private data class SeerrPlexLogin(val authToken: String)

@DoNotMutate
@Serializable
private data class SeerrNewRequest(val mediaType: String, val mediaId: Int, val seasons: String? = null, val is4k: Boolean = false)

fun SeerrTitle.state(): RequestState = mediaInfo?.status?.let { STATES[it] } ?: RequestState.NOT_REQUESTED

fun SeerrTitle.state4k(): RequestState = mediaInfo?.status4k?.let { STATES[it] } ?: RequestState.NOT_REQUESTED

/**
 * Which sign-in to use. A local Seerr account signs in by email. A media server account signs in
 * by username, when the requests server allows that at all.
 */
fun usesLocalLogin(settings: SeerrSettings, name: String): Boolean =
    settings.localLogin && ("@" in name || !settings.mediaServerLogin)

private fun SeerrTitle.libraryId(): String? = mediaInfo?.jellyfinMediaId ?: mediaInfo?.ratingKey

private fun tmdbImage(size: String, path: String?): String? = path?.let { "$TMDB_IMAGES/$size$it" }

/** A title as a card for the Discover section. Pressing it opens the request page. */
fun SeerrTitle.toItem(): Item = Item(
    id = "$mediaType/$id",
    name = title ?: name ?: "",
    type = if (mediaType == "tv") "Series" else "Movie",
    overview = overview,
    productionYear = (releaseDate ?: firstAirDate)?.take(4)?.toIntOrNull(),
    runTimeTicks = runtime?.takeIf { it > 0 }?.let { it * TICKS_PER_MINUTE },
    endDate = lastAirDate,
    remoteArt = ArtPaths(tmdbImage("w342", posterPath), tmdbImage("w780", backdropPath), tmdbImage("w1280", backdropPath)),
    request = RequestInfo(state(), libraryId()),
    premiereDate = releaseDate ?: firstAirDate,
    communityRating = voteAverage,
    genres = genres.map { it.name },
    studios = networks.map { Studio(it.name) },
    status = status,
)

/**
 * What to say when the requests server turns a request down. Its own reason is passed on when it
 * gives one, since it knows whether the account may not ask, has asked for too much, or the title
 * is blocked.
 */
fun requestProblem(status: Int, reason: String?): String {
    val said = reason.orEmpty().trim()
    return when {
        said.isNotEmpty() -> "The requests server did not take the request. It said: $said"
        status == FORBIDDEN ->
            "The requests server did not take the request (error 403). Your account there may not be allowed to make requests, or may have reached its limit."
        else -> "The requests server did not take the request (error $status)."
    }
}

/** Picks the session cookie out of a sign-in answer. */
fun sessionCookie(setCookieHeaders: List<String>): String? =
    setCookieHeaders.firstOrNull { it.startsWith(SESSION_COOKIE) }?.substringBefore(';')

/**
 * A Seerr requests server (the successor to Overseerr and Jellyseerr). It lists what is popular,
 * knows which of it is already on the media server, and takes requests for the rest.
 */
class SeerrClient(private val session: Session) {
    private val client = HttpClient(OkHttp) {
        expectSuccess = true
        install(ContentNegotiation) { json(seerrJson) }
    }

    val isConnected: Boolean get() = session.seerrUrl.isNotEmpty() && session.seerrCookie.isNotEmpty()

    /** Reads what the server allows. Needs no sign-in. */
    suspend fun settings(base: String = session.seerrUrl): SeerrSettings =
        client.get { url("$base$API/settings/public") }.body()

    /**
     * Signs in the way the requests server allows: a Plex account by its token, a local Seerr
     * account by email, or a media server account by username.
     */
    suspend fun signIn(address: String, name: String, password: String) {
        val base = normalizeServerUrl(address, ServerKind.JELLYFIN)
        val settings = settings(base)
        val response = client.post {
            expectSuccess = false
            contentType(ContentType.Application.Json)
            when {
                session.kind == ServerKind.PLEX -> login(base, "plex", SeerrPlexLogin(session.token))
                usesLocalLogin(settings, name) -> login(base, "local", SeerrLocalLogin(name.trim(), password))
                else -> login(base, "jellyfin", SeerrLogin(name.trim(), password))
            }
        }
        if (!response.status.isSuccess()) error(signInProblem(response))
        val cookie = sessionCookie(response.headers.getAll("Set-Cookie").orEmpty())
        session.seerrUrl = base
        session.seerrCookie = cookie ?: error("The requests server did not start a session.")
    }

    private inline fun <reified T> HttpRequestBuilder.login(base: String, kind: String, body: T) {
        url("$base$API/auth/$kind")
        setBody(body)
    }

    /** The server's own explanation when it gives one, since a bare status number says little. */
    private suspend fun signInProblem(response: HttpResponse): String {
        val reason = reasonIn(response)
        val detail = reason ?: "status ${response.status.value}"
        return "The requests server did not sign you in ($detail). Check the email or username and the password."
    }

    /** The server's own words for why it said no. It uses one of two names for them, depending on what refused. */
    private suspend fun reasonIn(response: HttpResponse): String? =
        runCatching { response.body<SeerrError>() }.getOrNull()?.let { it.message ?: it.error }

    fun signOut() {
        session.seerrCookie = ""
    }

    suspend fun trending(): List<SeerrTitle> = titles("/discover/trending")

    suspend fun popularMovies(): List<SeerrTitle> = titles("/discover/movies")

    suspend fun popularSeries(): List<SeerrTitle> = titles("/discover/tv")

    suspend fun upcomingMovies(): List<SeerrTitle> =
        titles("/discover/movies") { parameter("primaryReleaseDateGte", LocalDate.now().toString()) }

    suspend fun discover(filter: DiscoverFilter, page: Int, region: String): SeerrPage {
        if (filter.watchlist) return watchlist(page)
        return client.get {
            seerr(discoverPath(filter))
            discoverParameters(filter, page, region).forEach { (name, value) -> parameter(name, value) }
        }.body()
    }

    /**
     * One page of the signed-in person's watchlist. The list holds ids only, so each title is looked
     * up, all at once. A title that can no longer be found is left out.
     */
    private suspend fun watchlist(page: Int): SeerrPage = coroutineScope {
        val listed: SeerrWatchlist = client.get {
            seerr(discoverPath(DiscoverFilter(watchlist = true)))
            parameter("page", page)
        }.body()
        val titles = listed.results.distinct().map { async { runCatching { title(it.mediaType, it.tmdbId) }.getOrNull() } }.awaitAll()
        SeerrPage(listed.page, listed.totalPages, titles.filterNotNull())
    }

    /** The genres and the best-known streaming services for movies or for series. */
    suspend fun options(kind: String, region: String): DiscoverOptions {
        val genres: List<SeerrNamed> = client.get { seerr("/genres/$kind") }.body()
        val services: List<SeerrNamed> = client.get {
            seerr("/watchproviders/${if (kind == "tv") "tv" else "movies"}")
            parameter("watchRegion", region)
        }.body()
        return DiscoverOptions(genres, services.sortedBy { it.displayPriority }.take(SERVICE_LIMIT))
    }

    suspend fun search(term: String): List<SeerrTitle> = titles("/search") { parameter("query", term.trim()) }

    suspend fun title(mediaType: String, id: Int): SeerrTitle {
        val found: SeerrTitle = client.get { seerr("/$mediaType/$id") }.body()
        return found.copy(mediaType = mediaType)
    }

    /** The request list holds ids only, so each title is looked up, all at once. */
    suspend fun recentRequests(): List<SeerrTitle> = coroutineScope {
        val requests: SeerrRequests = client.get {
            seerr("/request")
            parameter("take", RECENT_REQUESTS)
            parameter("sort", "added")
        }.body()
        requests.results.map { it.media }.distinct().map { async { title(it.mediaType, it.tmdbId) } }.awaitAll()
    }

    /** Asks for a movie, or for every season of a series, in the standard or the 4K version. */
    suspend fun request(mediaType: String, id: Int, is4k: Boolean) {
        val response = client.post {
            expectSuccess = false
            seerr("/request")
            contentType(ContentType.Application.Json)
            setBody(SeerrNewRequest(mediaType, id, seasons = "all".takeIf { mediaType == "tv" }, is4k = is4k))
        }
        if (!response.status.isSuccess()) error(requestProblem(response.status.value, reasonIn(response)))
    }

    private suspend fun titles(path: String, configure: HttpRequestBuilder.() -> Unit = {}): List<SeerrTitle> {
        val page: SeerrPage = client.get {
            seerr(path)
            configure()
        }.body()
        return page.results.filter { it.mediaType == "movie" || it.mediaType == "tv" }
    }

    private fun HttpRequestBuilder.seerr(path: String) {
        url(session.seerrUrl + API + path)
        header("Cookie", session.seerrCookie)
    }
}

/**
 * Feeds a filtered Discover grid one load at a time. Because "on my server" is checked here and not
 * by the requests server, a page can come back with nothing left in it, so each load keeps reading
 * pages until it has something to show or runs out.
 */
class DiscoverPager(private val filter: DiscoverFilter, private val fetch: suspend (page: Int) -> SeerrPage) {
    private var page = 1
    private var finished = false
    private var shown = 0

    suspend fun next(): ItemsPage {
        val found = mutableListOf<Item>()
        var read = 0
        while (found.isEmpty() && !finished && read < MAX_PAGES_PER_LOAD) {
            val answer = fetch(page)
            found += matching(answer.results, filter)
            finished = page >= answer.totalPages
            page++
            read++
        }
        if (found.isEmpty()) finished = true
        shown += found.size
        return ItemsPage(found, if (finished) shown else Int.MAX_VALUE)
    }
}
