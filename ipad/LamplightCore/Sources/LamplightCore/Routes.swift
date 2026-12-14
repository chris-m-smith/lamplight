import Foundation

/// What to play and how, as chosen on a title page.
public struct PlayRequest: Equatable, Hashable {
    public var itemId: String
    public var startTicks: Int
    public var choice: TrackChoice

    public init(itemId: String, startTicks: Int = 0, choice: TrackChoice = TrackChoice()) {
        self.itemId = itemId
        self.startTicks = startTicks
        self.choice = choice
    }
}

/// Every screen the app can open on top of its first one.
public enum Route: Equatable, Hashable {
    case login
    case profiles
    case playlists
    case browseAll
    case library(String)
    case music(String)
    case album(String)
    case item(String)
    case player(PlayRequest)
    case request(type: String, tmdb: Int)
    case liveTv
    case discover
    case nowPlaying
}

/// Where a tap on a card goes. Folders and collections open as grids, and anything else opens its title page.
public func routeFor(_ item: Item) -> Route {
    if item.request != nil { return requestRoute(item) }
    if let special = collectionRoute(item) ?? typeRoute(item) { return special }
    return item.isFolder ? .library(item.id) : .item(item.id)
}

/// Titles from the requests server carry their kind and number in the id, as in movie/603.
private func requestRoute(_ item: Item) -> Route {
    let parts = item.id.split(separator: "/", omittingEmptySubsequences: false)
    let number = parts.count > 1 ? Int(parts[1]) : nil
    return .request(type: String(parts.first ?? ""), tmdb: number ?? 0)
}

private func collectionRoute(_ item: Item) -> Route? {
    switch item.collectionType {
    case "music": return .music(item.id)
    case "livetv": return .liveTv
    default: return nil
    }
}

private func typeRoute(_ item: Item) -> Route? {
    switch item.type {
    case "MusicAlbum": return .album(item.id)
    case "TvChannel": return .player(PlayRequest(itemId: item.id))
    case "Series": return .item(item.id)
    default: return nil
    }
}

/// The screen the app opens on.
public enum StartScreen: Equatable {
    case home
    case profiles
    case liveTv
    case login
}

/// Home when someone is signed in, the profile list when only saved profiles exist, otherwise sign-in.
/// Playlists alone are enough to use the app, with no media server at all.
public func startScreen(loggedIn: Bool, hasProfiles: Bool, hasPlaylists: Bool) -> StartScreen {
    if loggedIn { return .home }
    if hasProfiles { return .profiles }
    return hasPlaylists ? .liveTv : .login
}
