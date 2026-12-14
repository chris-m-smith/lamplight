import LamplightCore
import SwiftUI

/// The first screen and everything opened on top of it.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            StartView()
                .navigationDestination(for: Route.self) { route in
                    RouteView(route: route)
                        .background(Palette.ink.ignoresSafeArea())
                        .toolbarBackground(.hidden, for: .navigationBar)
                        .navigationBarTitleDisplayMode(.inline)
                }
                .background(Palette.ink.ignoresSafeArea())
        }
        .id(model.generation)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayer()
        }
    }
}

/// Home when someone is signed in, the profile list when only saved profiles exist, otherwise sign-in.
private struct StartView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.start {
        case .home:
            HomeScreen()
        case .profiles:
            ProfilesScreen()
        case .liveTv:
            LiveTvScreen()
        case .login:
            LoginScreen()
        }
    }
}

/// Routes are drawn in three groups, so no one list of them grows long.
private struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .browseAll, .library, .music, .album:
            LibraryRoute(route: route)
        case .item, .player, .request, .nowPlaying:
            TitleRoute(route: route)
        default:
            PlaceRoute(route: route)
        }
    }
}

/// Grids and albums.
private struct LibraryRoute: View {
    let route: Route

    var body: some View {
        switch route {
        case .library(let id):
            BrowseScreen(parentId: id, music: false)
        case .music(let id):
            BrowseScreen(parentId: id, music: true)
        case .album(let id):
            AlbumScreen(albumId: id)
        default:
            BrowseScreen(parentId: nil, music: false)
        }
    }
}

/// One title: its page, its player, or its request.
private struct TitleRoute: View {
    let route: Route

    var body: some View {
        switch route {
        case .item(let id):
            DetailScreen(itemId: id)
        case .player(let request):
            PlayerScreen(request: request)
        case .request(let type, let tmdb):
            RequestScreen(mediaType: type, tmdbId: tmdb)
        default:
            NowPlayingScreen()
        }
    }
}

/// The sections that are not about one title.
private struct PlaceRoute: View {
    let route: Route

    var body: some View {
        switch route {
        case .profiles:
            ProfilesScreen()
        case .discover:
            DiscoverScreen()
        case .liveTv:
            LiveTvScreen()
        case .playlists:
            PlaylistsScreen()
        default:
            LoginScreen()
        }
    }
}
