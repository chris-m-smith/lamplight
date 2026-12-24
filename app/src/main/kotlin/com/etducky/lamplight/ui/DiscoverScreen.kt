package com.etducky.lamplight.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.etducky.lamplight.data.DiscoverFilter
import com.etducky.lamplight.data.DiscoverOptions
import com.etducky.lamplight.data.DiscoverPager
import com.etducky.lamplight.data.DiscoverSort
import com.etducky.lamplight.data.Item
import com.etducky.lamplight.data.locate
import com.etducky.lamplight.data.matching
import com.etducky.lamplight.data.RequestState
import com.etducky.lamplight.data.SeerrClient
import com.etducky.lamplight.data.SeerrTitle
import com.etducky.lamplight.data.watchlistLabel
import com.etducky.lamplight.data.ServerKind
import com.etducky.lamplight.data.Shelf
import com.etducky.lamplight.data.facts
import com.etducky.lamplight.data.state
import com.etducky.lamplight.data.state4k
import com.etducky.lamplight.data.toItem
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

private const val TYPING_PAUSE_MS = 400L
private val TEXT_COLUMN = 620.dp

/**
 * What is popular beyond your own library, from a Seerr requests server. Titles already on the
 * media server open to watch. Anything else can be requested, and never appears elsewhere in the
 * app until it has arrived.
 */
@Composable
fun DiscoverScreen(open: (String) -> Unit) {
    val seerr = app().seerr
    var connected by remember { mutableStateOf(seerr.isConnected) }
    if (connected) {
        DiscoverContent(seerr, open, onDisconnect = {
            seerr.signOut()
            connected = false
        })
    } else {
        ConnectRequests(seerr, onConnected = { connected = true })
    }
}

private suspend fun loadShelves(seerr: SeerrClient): List<Shelf> = coroutineScope {
    val rows = listOf(
        "Trending" to async { seerr.trending() },
        "Popular movies" to async { seerr.popularMovies() },
        "Popular series" to async { seerr.popularSeries() },
        "Upcoming movies" to async { seerr.upcomingMovies() },
        "Recent requests" to async { seerr.recentRequests() },
    )
    rows.map { (title, titles) -> Shelf(title, titles.await().map { it.toItem() }) }
}

@Composable
private fun DiscoverContent(seerr: SeerrClient, open: (String) -> Unit, onDisconnect: () -> Unit) {
    var typed by rememberSaveable { mutableStateOf("") }
    var term by rememberSaveable { mutableStateOf("") }
    var filter by rememberSaveable(stateSaver = DiscoverFilterSaver) { mutableStateOf(DiscoverFilter()) }
    LaunchedEffect(typed) {
        delay(TYPING_PAUSE_MS)
        term = typed
    }
    Column(Modifier.fillMaxSize()) {
        Row(
            modifier = Modifier.padding(start = SCREEN_PADDING, end = SCREEN_PADDING, top = 24.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            VoiceButton(onHeard = { typed = it })
            AppTextField("Search for something to request", typed, Modifier.weight(1f)) { typed = it }
            PillButton(onClick = onDisconnect) { Text("Disconnect") }
        }
        DiscoverFilterBar(seerr, filter, onChange = { filter = it })
        when {
            term.isNotBlank() -> DiscoverResults(seerr, term, filter, open)
            filter.isActive -> key(filter) { FilteredGrid(seerr, filter, open) }
            else -> DiscoverShelves(seerr, open)
        }
    }
}

/** Lets the chips survive a trip to a title's page and back. */
private val DiscoverFilterSaver = Saver<DiscoverFilter, String>(
    save = { Json.encodeToString(it) },
    restore = { Json.decodeFromString<DiscoverFilter>(it) },
)

private suspend fun loadOptions(seerr: SeerrClient, kind: String): DiscoverOptions =
    seerr.options(kind, seerr.settings().streamingRegion)

/**
 * Narrow Discover to movies or series, to what is already on the server, to a genre, or to what
 * a streaming service carries. Any chip replaces the shelves with one grid of matches.
 */
@Composable
private fun DiscoverFilterBar(seerr: SeerrClient, filter: DiscoverFilter, onChange: (DiscoverFilter) -> Unit) {
    val load by rememberLoad(filter.kind, cacheKey = "discoverOptions/${filter.kind}") { loadOptions(seerr, filter.kind) }
    val options = (load as? Load.Ready)?.value
    val genres = options?.genres.orEmpty().map { it.name to it }
    val services = options?.services.orEmpty().map { it.name to it }
    LazyRow(
        contentPadding = PaddingValues(horizontal = SCREEN_PADDING, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        item {
            val current = filter.sort.label.takeIf { filter.sort != DiscoverSort.POPULAR }
            PickerChip("Sort by", current, DiscoverSort.POPULAR.label, SORTS) { onChange(filter.sortedBy(it ?: DiscoverSort.POPULAR)) }
        }
        item { ToggleChip("Movies", filter.mediaType == "movie") { onChange(filter.toggleKind("movie")) } }
        item { ToggleChip("Series", filter.mediaType == "tv") { onChange(filter.toggleKind("tv")) } }
        item { ToggleChip("On my server", filter.onServer) { onChange(filter.copy(onServer = !filter.onServer)) } }
        item { ToggleChip("My requests", filter.mine) { onChange(filter.toggleMine()) } }
        item { ToggleChip("Watchlist", filter.watchlist) { onChange(filter.toggleWatchlist()) } }
        // A plain list cannot be narrowed by genre or service, so those two step aside while one is shown.
        if (!filter.plainList) {
            item { PickerChip("Genre", filter.genre?.name, "Any", genres) { onChange(filter.copy(genre = it)) } }
            item { PickerChip("Service", filter.service?.name, "Any", services) { onChange(filter.copy(service = it)) } }
        }
    }
}

private val SORTS = DiscoverSort.entries.filter { it != DiscoverSort.POPULAR }.map { it.label to it }

private suspend fun newPager(seerr: SeerrClient, filter: DiscoverFilter): DiscoverPager {
    val region = seerr.settings().streamingRegion
    return DiscoverPager(filter) { page -> seerr.discover(filter, page, region) }
}

private fun newGrid(seerr: SeerrClient, filter: DiscoverFilter): PagedItems {
    var pager: DiscoverPager? = null
    return PagedItems { _, _ ->
        val current = pager ?: newPager(seerr, filter).also { pager = it }
        current.next()
    }
}

@Composable
private fun FilteredGrid(seerr: SeerrClient, filter: DiscoverFilter, open: (String) -> Unit) {
    // Kept for the session, so coming Back from a title finds the grid as it was left: the same
    // titles loaded, the same place in them, and the next page still to come.
    val cache = app().screenCache
    val cacheKey = "discoverGrid/$filter"
    val paged = remember {
        cache.get<PagedItems>(cacheKey) ?: newGrid(seerr, filter).also { cache.put(cacheKey, it) }
    }
    PagedPosterGrid(paged, open)
}

@Composable
private fun DiscoverShelves(seerr: SeerrClient, open: (String) -> Unit) {
    val load by rememberLoad(cacheKey = "discover") { loadShelves(seerr) }
    LoadView(load) { shelves ->
        LazyColumn(
            contentPadding = PaddingValues(vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            items(shelves.size) { index -> ItemRow(shelves[index].title, shelves[index].items, open) }
        }
    }
}

@Composable
private fun DiscoverResults(seerr: SeerrClient, term: String, filter: DiscoverFilter, open: (String) -> Unit) {
    val load by rememberLoad(term, filter.onServer, cacheKey = "discoverSearch/$term/$filter") { matching(seerr.search(term), filter) }
    LoadView(load) { found ->
        if (found.isEmpty()) Message("Nothing found for \"$term\".") else PosterGrid(found, open)
    }
}

/** One title from the requests server: watch it if it is here, request it if it is not. */
@Composable
fun RequestScreen(mediaType: String, tmdbId: Int, open: (String) -> Unit) {
    val seerr = app().seerr
    val load by rememberLoad(mediaType, tmdbId) {
        coroutineScope {
            val title = async { seerr.title(mediaType, tmdbId) }
            val settings = async { seerr.settings() }
            title.await() to settings.await().takes4k(mediaType)
        }
    }
    LoadView(load) { (title, offers4k) ->
        val item = title.toItem()
        Box(Modifier.fillMaxSize()) {
            Backdrop(item)
            Column(
                modifier = Modifier.align(Alignment.BottomStart).padding(SCREEN_PADDING).widthIn(max = TEXT_COLUMN),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(item.name, style = MaterialTheme.typography.displaySmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(item.facts, color = Mist, style = MaterialTheme.typography.bodyMedium)
                Overview(item.overview.orEmpty(), maxLines = 5, title = item.name)
                RequestAction(seerr, item, title, offers4k, open)
            }
        }
    }
}

@Composable
private fun RequestAction(seerr: SeerrClient, item: Item, title: SeerrTitle, offers4k: Boolean, open: (String) -> Unit) {
    var problem by remember { mutableStateOf("") }
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        if (title.state() == RequestState.AVAILABLE) {
            WatchButton(item, open, onProblem = { problem = it })
        } else {
            RequestButton(seerr, title, title.state(), "Request", is4k = false, onProblem = { problem = it })
        }
        if (offers4k) RequestButton(seerr, title, title.state4k(), "Request in 4K", is4k = true, onProblem = { problem = it })
        WatchlistButton(seerr, title, onProblem = { problem = it })
    }
    Text(problem, color = Mist)
}

/** Puts the title on the person's watchlist on the requests server, or takes it off. The label says which. */
@Composable
private fun WatchlistButton(seerr: SeerrClient, title: SeerrTitle, onProblem: (String) -> Unit) {
    val cache = app().screenCache
    val scope = rememberCoroutineScope()
    var listed by remember(title.mediaType, title.id) { mutableStateOf(title.onUserWatchlist) }
    PillButton(onClick = {
        scope.launchSafely(onError = onProblem) {
            val note = seerr.setOnWatchlist(title, !listed)
            listed = !listed
            onProblem(note)
            // A watchlist grid that was kept for coming Back to would show the list as it was.
            cache.forget { it.startsWith("discoverGrid/") && "watchlist=true" in it }
        }
    }) { Text(watchlistLabel(listed)) }
}

/** Finds the title in the library first, so Watch always opens the title that was chosen. */
@Composable
private fun WatchButton(item: Item, open: (String) -> Unit, onProblem: (String) -> Unit) {
    val api = app().api
    val scope = rememberCoroutineScope()
    PillButton(primary = true, modifier = Modifier.initialFocus(), onClick = {
        scope.launchSafely(onError = onProblem) {
            val found = api.locate(item, item.request?.libraryId)
            if (found == null) onProblem("Lamplight could not find this title in your library. Try searching for it from Home.")
            found?.let { open(itemRoute(it.id)) }
        }
    }) { Text("Watch") }
}

/** A button while the title can still be asked for, and a plain line once it has been or has arrived. */
@Composable
private fun RequestButton(
    seerr: SeerrClient,
    title: SeerrTitle,
    initial: RequestState,
    label: String,
    is4k: Boolean,
    onProblem: (String) -> Unit,
) {
    val scope = rememberCoroutineScope()
    var state by remember(title.id, is4k) { mutableStateOf(initial) }
    if (state != RequestState.NOT_REQUESTED) {
        Text(if (is4k) "4K: ${state.label.lowercase()}" else state.label, color = Mist)
        return
    }
    PillButton(primary = !is4k, modifier = if (is4k) Modifier else Modifier.initialFocus(), onClick = {
        scope.launchSafely(onError = onProblem) {
            seerr.request(title.mediaType, title.id, is4k)
            state = RequestState.REQUESTED
        }
    }) { Text(label) }
}

/**
 * Connects the Discover section to a requests server. The server decides which kinds of account
 * may sign in, so one box takes either an email address or a media server username.
 */
@Composable
private fun ConnectRequests(seerr: SeerrClient, onConnected: () -> Unit) {
    val session = app().session
    val scope = rememberCoroutineScope()
    val usesPassword = session.kind != ServerKind.PLEX
    var address by rememberSaveable { mutableStateOf(session.seerrUrl) }
    var name by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    val field = Modifier.width(480.dp)
    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Connect a requests server", style = MaterialTheme.typography.headlineMedium)
        Text("Use the account you sign in to Seerr with in a browser.", color = Mist)
        AppTextField("Requests address, for example requests.example.com", address, field) { address = it }
        if (usesPassword) {
            AppTextField("Email or username", name, field) { name = it }
            AppTextField("Password", password, field, hidden = true) { password = it }
        }
        PillButton(primary = true, onClick = {
            status = "Connecting…"
            scope.launchSafely(onError = { status = it }) {
                seerr.signIn(address, name, password)
                onConnected()
            }
        }) { Text("Connect") }
        Text(status, color = Mist)
    }
}
