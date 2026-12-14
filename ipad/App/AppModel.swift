import LamplightCore
import Observation
import SwiftUI

/// Holds the app-wide objects: the session, the servers, the caches and the stack of open screens.
@MainActor
@Observable
final class AppModel {
    let features: Features
    let session: Session
    let screenCache = ScreenCache()
    let browseCache = RecentCache<BrowseQuery, PagedItems>(limit: 8)

    /// The requests server, when one has been connected in the Discover section.
    let seerr: SeerrClient
    let playlists: PlaylistClient

    /// Music keeps playing while you browse, so its player belongs to the app and not to a screen.
    let music = MusicModel()

    /// The channels Live TV last listed, in order, so the player can step through them while one plays.
    var channelLineup: [String] = []

    private let emby: MediaServer
    private let jellyfin: MediaServer
    private let plex: MediaServer

    /// The screens open on top of the first one.
    var path: [Route] = []

    /// Changes whenever the active user changes, so nothing from the previous user stays on screen.
    private(set) var generation = 0

    init(features: Features, store: KeyValueStore) {
        self.features = features
        let session = Session(store: store)
        let http = URLSessionTransport()
        self.session = session
        emby = EmbyServer(session: session, kind: .emby, http: http)
        jellyfin = EmbyServer(session: session, kind: .jellyfin, http: http)
        plex = PlexServer(session: session, http: http)
        seerr = SeerrClient(session: session, http: http)
        playlists = PlaylistClient(session: session, http: http, enabled: features.playlists)
    }

    /// The server the active profile is on.
    var api: MediaServer {
        server(session.kind)
    }

    /// A server of a given kind, for signing in before any profile is active.
    func server(_ kind: ServerKind) -> MediaServer {
        switch kind {
        case .emby: return emby
        case .jellyfin: return jellyfin
        case .plex: return plex
        }
    }

    var start: StartScreen {
        startScreen(loggedIn: session.isLoggedIn, hasProfiles: !session.profiles.isEmpty, hasPlaylists: playlists.hasPlaylists)
    }

    func open(_ route: Route) {
        path.append(route)
    }

    func back() {
        if !path.isEmpty {
            path.removeLast()
        }
    }

    /// Called whenever the active user changes.
    func restart() {
        browseCache.clear()
        screenCache.clear()
        music.stop()
        path = []
        generation += 1
    }

    /// Counts what was watched or changed, so screens underneath reload when they are returned to.
    private(set) var changes = 0

    /// Marks every loaded grid as out of date, after something was watched or changed.
    func markStale() {
        for grid in browseCache.all {
            grid.stale = true
        }
        changes += 1
    }

    /// Sent from here because the screen that was playing is already gone.
    func reportStopped(_ report: PlaybackReport) {
        let api = api
        Task {
            _ = await quietly { try await api.report(.stopped, report) }
            markStale()
        }
    }

    /// Swaps the screen on top for another, so going back from the next episode returns to the episode list.
    func replaceTop(_ route: Route) {
        if path.isEmpty {
            path = [route]
        } else {
            path[path.count - 1] = route
        }
    }
}
