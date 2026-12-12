package com.etducky.lamplight.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.navigation.NavBackStackEntry
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.etducky.lamplight.data.Item
import com.etducky.lamplight.BuildConfig
import com.etducky.lamplight.data.Session
import com.etducky.lamplight.data.TrackChoice
import com.etducky.lamplight.player.NowPlayingScreen
import com.etducky.lamplight.player.PlayerScreen

const val LOGIN = "login"
const val PLAYLISTS = "playlists"
const val DEVICE = "device"
const val APPS = "apps"
private const val HOME = "home"
const val LIVE_TV = "livetv"
private const val PLAYER = "player/{id}/{start}/{audio}/{subtitle}/{version}/{convert}"
private const val DEFAULT_VERSION = "-"
const val DISCOVER = "discover"
const val PROFILES = "profiles"
const val BROWSE_ALL = "browse"
const val NOW_PLAYING = "nowplaying"

fun libraryRoute(id: String) = "library/$id"
fun musicRoute(id: String) = "music/$id"
fun albumRoute(id: String) = "album/$id"
fun itemRoute(id: String) = "item/$id"
fun trailerRoute(videoId: String) = "trailer/$videoId"
fun playerRoute(id: String, startTicks: Long, choice: TrackChoice = TrackChoice()) =
    "player/$id/$startTicks/${choice.audioIndex}/${choice.subtitleIndex}/${choice.version.ifEmpty { DEFAULT_VERSION }}/${if (choice.convert) 1 else 0}"

/** Titles from the requests server carry their kind and number in the id, as in movie/603. */
fun requestRoute(item: Item) = "request/${item.id}"

private val ROUTE_BY_COLLECTION: Map<String, (Item) -> String> = mapOf(
    "music" to { item -> musicRoute(item.id) },
    "livetv" to { _ -> LIVE_TV },
)

private val ROUTE_BY_TYPE: Map<String, (Item) -> String> = mapOf(
    "MusicAlbum" to { item -> albumRoute(item.id) },
    "TvChannel" to { item -> playerRoute(item.id, 0) },
    "Series" to { item -> itemRoute(item.id) },
)

/** Where pressing a card goes. Folders and collections open as grids, and anything else opens its detail page. */
fun routeFor(item: Item): String {
    if (item.request != null) return requestRoute(item)
    val special = ROUTE_BY_COLLECTION[item.collectionType] ?: ROUTE_BY_TYPE[item.type]
    return special?.invoke(item) ?: if (item.isFolder) libraryRoute(item.id) else itemRoute(item.id)
}

/** Home when someone is signed in, the profile list when only saved profiles exist, otherwise sign-in. */
private fun startRoute(session: Session): String = when {
    session.isLoggedIn -> HOME
    session.profiles.isNotEmpty() -> PROFILES
    // Playlists alone are enough to use the app, with no media server at all.
    BuildConfig.IPTV && session.playlists.isNotEmpty() -> LIVE_TV
    else -> LOGIN
}

@Composable
fun AppNav() {
    val nav = rememberNavController()
    val app = app()
    val open: (String) -> Unit = { nav.navigate(it) }
    // Called whenever the active user changes, so nothing from the previous user stays on screen.
    val restart: () -> Unit = {
        app.browseCache.clear()
        app.screenCache.clear()
        app.music.stop()
        nav.restartAt(startRoute(app.session))
    }
    val entry by nav.currentBackStackEntryAsState()
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { app.music.pause() }

    Column(Modifier.fillMaxSize()) {
        NavHost(nav, startDestination = startRoute(app.session), modifier = Modifier.weight(1f)) {
            composable(LOGIN) { RememberFocus { LoginScreen(onSignedIn = restart, open = open) } }
            composable(PROFILES) { RememberFocus { ProfilesScreen(onSwitched = restart, open = open, onSignedOut = restart) } }
            composable(PLAYLISTS) { RememberFocus { PlaylistsScreen(onChanged = restart) } }
            composable(DEVICE) { RememberFocus { DeviceScreen() } }
            composable(APPS) { RememberFocus { AppsScreen() } }
            composable(HOME) { RememberFocus { HomeScreen(open) } }
            composable(BROWSE_ALL) { RememberFocus { BrowseScreen(parentId = null, music = false, open = open) } }
            composable("library/{id}") { RememberFocus { BrowseScreen(it.arg("id"), music = false, open = open) } }
            composable("music/{id}") { RememberFocus { BrowseScreen(it.arg("id"), music = true, open = open) } }
            composable("album/{id}") { RememberFocus { AlbumScreen(it.arg("id"), open) } }
            composable(NOW_PLAYING) { RememberFocus { NowPlayingScreen() } }
            composable(DISCOVER) { RememberFocus { DiscoverScreen(open) } }
            composable("request/{type}/{tmdb}") { RememberFocus { RequestScreen(it.arg("type"), it.intArg("tmdb"), open) } }
            composable(LIVE_TV) { RememberFocus { LiveTvScreen(open) } }
            composable("item/{id}") { RememberFocus { DetailScreen(it.arg("id"), open) } }
            composable("trailer/{video}") { entry -> FreshFocus { TrailerScreen(entry.arg("video"), onDone = { nav.popBackStack() }) } }
            composable(PLAYER) { FreshFocus { PlayerRoute(it, nav) } }
        }
        MiniPlayer(entry?.destination?.route, onOpen = { open(NOW_PLAYING) })
    }
}

@Composable
private fun PlayerRoute(entry: NavBackStackEntry, nav: NavHostController) {
    PlayerScreen(
        itemId = entry.arg("id"),
        startTicks = entry.arg("start").toLongOrNull() ?: 0L,
        choice = TrackChoice(entry.intArg("audio"), entry.intArg("subtitle"), entry.arg("version").takeIf { it != DEFAULT_VERSION }.orEmpty(), entry.intArg("convert") == 1),
        onFinished = { nav.popBackStack() },
        onPlayNext = { nextId -> nav.replaceTop(playerRoute(nextId, 0)) },
    )
}

private fun NavBackStackEntry.arg(name: String): String = arguments?.getString(name).orEmpty()

private fun NavBackStackEntry.intArg(name: String): Int = arg(name).toIntOrNull() ?: -1

private fun NavHostController.restartAt(route: String) {
    navigate(route) { popUpTo(graph.id) { inclusive = true } }
}

/** Swaps the screen on top for another, so Back from the next episode returns to the episode list. */
private fun NavHostController.replaceTop(route: String) {
    val top = currentBackStackEntry?.destination?.id ?: graph.id
    navigate(route) { popUpTo(top) { inclusive = true } }
}
