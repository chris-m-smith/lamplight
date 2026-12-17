import Foundation
import LamplightCore

/// Signs in to a demo server and opens one screen, so the iPad screenshots workflow can capture it
/// for the store listing. It acts only in a debug build that was started with LAMPLIGHT_SHOT_SERVER
/// set. The build for the App Store does nothing here.
@MainActor
func prepareScreenshot(_ model: AppModel) async {
    #if DEBUG
    let asked = ProcessInfo.processInfo.environment
    guard let server = asked["LAMPLIGHT_SHOT_SERVER"], !server.isEmpty else { return }
    do {
        try await model.server(.jellyfin).login(server: server, username: asked["LAMPLIGHT_SHOT_USER"] ?? "", password: "")
        model.restart()
        if let route = try await shotRoute(asked["LAMPLIGHT_SHOT_SCREEN"] ?? "", term: asked["LAMPLIGHT_SHOT_TITLE"] ?? "", api: model.api) {
            model.open(route)
        }
    } catch {
        print("Screenshot: \(error)")
    }
    #endif
}

#if DEBUG
/// The screen a screenshot is taken of. Home needs no route, since it is where the app starts.
private func shotRoute(_ screen: String, term: String, api: MediaServer) async throws -> Route? {
    switch screen {
    case "browse":
        return .browseAll
    case "title":
        let found = try await api.browse(BrowseQuery(parentId: nil, term: term), startIndex: 0, limit: 1)
        return found.items.first.map { .item($0.id) }
    default:
        return nil
    }
}
#endif
