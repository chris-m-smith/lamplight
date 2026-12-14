import Foundation

// The order of the buttons along the top of Home. Entries are known by a key, and only keys are saved.

/// Puts the entries in the saved order. Anything not seen before keeps its place after the rest.
public func arrangeMenu(_ keys: [String], saved: [String]) -> [String] {
    func rank(_ key: String) -> Int {
        saved.firstIndex(of: key) ?? (saved.count + (keys.firstIndex(of: key) ?? 0))
    }
    return keys.sorted { rank($0) < rank($1) }
}

/// Moves one entry a step left (-1) or right (+1). A move off either end leaves the order alone.
public func moveMenuEntry(_ keys: [String], key: String, step: Int) -> [String] {
    guard let from = keys.firstIndex(of: key) else { return keys }
    let destination = from + step
    guard destination >= 0, destination < keys.count else { return keys }
    var moved = keys
    moved.remove(at: from)
    moved.insert(key, at: destination)
    return moved
}

/// One button along the top of Home.
public struct MenuEntry: Equatable, Hashable {
    public let key: String
    public let label: String
    public let route: Route

    public init(key: String, label: String, route: Route) {
        self.key = key
        self.label = label
        self.route = route
    }
}

private let liveTvCollection = "livetv"

/// Live TV is one entry of its own, whether the channels come from the media server, from playlists
/// or from both. The server's own live TV library is folded into it.
public func menuEntries(libraries: [Item], hasPlaylists: Bool) -> [MenuEntry] {
    let others = libraries.filter { $0.collectionType != liveTvCollection }
    let serverHasLiveTv = others.count < libraries.count
    let live = serverHasLiveTv || hasPlaylists ? [MenuEntry(key: "livetv", label: "Live TV", route: .liveTv)] : []
    return [MenuEntry(key: "search", label: "Search", route: .browseAll)]
        + others.map { MenuEntry(key: "library/\($0.id)", label: $0.name, route: routeFor($0)) }
        + live
        + [MenuEntry(key: "discover", label: "Discover", route: .discover)]
}

/// What Home is about before anything is chosen: the first card of the first row that has any.
public func leadItem(_ rows: [[Item]]) -> Item? {
    rows.first { !$0.isEmpty }?.first
}
