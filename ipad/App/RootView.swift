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
        case .liveTv, .login:
            LoginScreen()
        }
    }
}

private struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .login:
            LoginScreen()
        case .profiles:
            ProfilesScreen()
        case .browseAll:
            BrowseScreen(parentId: nil, music: false)
        case .library(let id):
            BrowseScreen(parentId: id, music: false)
        case .music(let id):
            BrowseScreen(parentId: id, music: true)
        case .item(let id):
            DetailScreen(itemId: id)
        case .player(let request):
            PlayerScreen(request: request)
        default:
            Message(text: "This part of Lamplight for iPad is not built yet.")
        }
    }
}
