package com.etducky.lamplight

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import android.app.Application
import com.etducky.lamplight.data.EmbyServer
import com.etducky.lamplight.data.MediaServer
import com.etducky.lamplight.data.PlexServer
import com.etducky.lamplight.data.PlaylistClient
import com.etducky.lamplight.data.SeerrClient
import com.etducky.lamplight.data.ServerKind
import com.etducky.lamplight.data.Session
import com.etducky.lamplight.player.MusicPlayer
import com.etducky.lamplight.ui.BrowseCache
import com.etducky.lamplight.ui.ScreenCache
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob

/** Holds the app-wide objects. No DI framework needed at this size. */
class LamplightApp : Application() {
    lateinit var session: Session
        private set

    private val servers: Map<ServerKind, MediaServer> by lazy {
        mapOf(
            ServerKind.EMBY to EmbyServer(session, ServerKind.EMBY),
            ServerKind.JELLYFIN to EmbyServer(session, ServerKind.JELLYFIN),
            ServerKind.PLEX to PlexServer(session),
        )
    }

    /** The server the active profile is on. */
    val api: MediaServer get() = server(session.kind)

    /** A server of a given kind, for signing in before any profile is active. */
    fun server(kind: ServerKind): MediaServer = servers.getValue(kind)

    /** Keeps loaded grids so coming back from a detail page does not reload or lose your place. */
    val browseCache = BrowseCache()

    /** How far the sound was moved for each title played since the app opened, by item id. */
    val audioDelays = mutableMapOf<String, Int>()

    /** The requests server, when one has been connected in the Discover section. */
    val seerr by lazy { SeerrClient(session) }
    val playlists by lazy { PlaylistClient(session) }

    /** The last content of each screen, shown at once on the way back while it refreshes. */
    val screenCache = ScreenCache()

    /** The channels Live TV last listed, in order, so the remote can step through them while one plays. */
    var channelLineup: List<String> = emptyList()

    /** Counts presses of Home while the app is the device's home app. Each one returns to the first screen. */
    var homePresses by mutableIntStateOf(0)

    /** Music keeps playing while you browse, so its player belongs to the app and not to a screen. */
    val music by lazy { MusicPlayer(this) }

    /** Outlives screens, so the final "stopped" report still goes out after the player closes. */
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onCreate() {
        super.onCreate()
        session = Session(this)
    }
}
