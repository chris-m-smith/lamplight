import Foundation

/// The kinds of server the app can talk to. The label is what the sign-in screen shows.
public enum ServerKind: String, Codable, CaseIterable, Hashable {
    case emby = "EMBY"
    case jellyfin = "JELLYFIN"
    case plex = "PLEX"

    public var label: String {
        switch self {
        case .emby: return "Emby"
        case .jellyfin: return "Jellyfin"
        case .plex: return "Plex"
        }
    }
}

/// A signed-in user on one server. Several can be saved and switched between.
public struct Profile: Codable, Equatable, Hashable {
    public var userId: String
    public var name: String
    public var token: String
    public var serverUrl: String
    public var kind: ServerKind
    public var serverName: String

    public init(
        userId: String,
        name: String,
        token: String,
        serverUrl: String = "",
        kind: ServerKind = .emby,
        serverName: String = ""
    ) {
        self.userId = userId
        self.name = name
        self.token = token
        self.serverUrl = serverUrl
        self.kind = kind
        self.serverName = serverName
    }

    /// Which server this profile is on, for telling profiles apart: "Plex, Den".
    public var place: String {
        [kind.label, serverName].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Where the session keeps its values. The app keeps them on the device. Tests keep them in memory.
public protocol KeyValueStore: AnyObject {
    func read(_ key: String) -> String
    func write(_ key: String, _ value: String)
}

public final class MemoryStore: KeyValueStore {
    private var values: [String: String] = [:]
    private let lock = NSLock()

    public init() {}

    public func read(_ key: String) -> String {
        lock.withLock { values[key] ?? "" }
    }

    public func write(_ key: String, _ value: String) {
        lock.withLock { values[key] = value }
    }
}

/// Server address and saved profiles. Passwords are never stored.
public final class Session {
    private let store: KeyValueStore

    public init(store: KeyValueStore) {
        self.store = store
    }

    public var serverUrl: String {
        get { store.read("server") }
        set { store.write("server", newValue) }
    }

    public var userId: String {
        get { store.read("user") }
        set { store.write("user", newValue) }
    }

    public var token: String {
        get { store.read("token") }
        set { store.write("token", newValue) }
    }

    /// Which kind of server the active profile is on.
    public var kind: ServerKind {
        get { ServerKind(rawValue: store.read("kind")) ?? .emby }
        set { store.write("kind", newValue.rawValue) }
    }

    /// The saved order of the buttons along the top of Home, as entry keys.
    public var menuOrder: [String] {
        get { lines("menuOrder") }
        set { store.write("menuOrder", newValue.joined(separator: "\n")) }
    }

    /// Names this device to the server. Made once and kept.
    public var deviceId: String {
        let saved = store.read("device")
        if !saved.isEmpty { return saved }
        let made = UUID().uuidString
        store.write("device", made)
        return made
    }

    public var isLoggedIn: Bool {
        !token.isEmpty
    }

    /// Every user who has signed in on this device and not signed out.
    public private(set) var profiles: [Profile] {
        get {
            let saved: [Profile]? = decoded("profiles")
            return saved ?? []
        }
        set { store.write("profiles", encoded(newValue)) }
    }

    public var activeName: String {
        profiles.first { $0.userId == userId }?.name ?? ""
    }

    public func signIn(_ profile: Profile) {
        profiles = profiles.filter { $0.userId != profile.userId } + [profile]
        activate(profile)
    }

    public func activate(_ profile: Profile) {
        userId = profile.userId
        token = profile.token
        serverUrl = profile.serverUrl
        kind = profile.kind
    }

    /// Forgets the active profile. Other saved profiles stay.
    public func signOut() {
        profiles = profiles.filter { $0.userId != userId }
        token = ""
        userId = ""
    }

    /// A saved value that is a list, one entry to a line.
    func lines(_ key: String) -> [String] {
        store.read(key).split(separator: "\n").map { String($0) }
    }

    func text(_ key: String) -> String {
        store.read(key)
    }

    func save(_ key: String, _ value: String) {
        store.write(key, value)
    }

    func decoded<T: Decodable>(_ key: String) -> T? {
        try? JSONDecoder().decode(T.self, from: Data(store.read(key).utf8))
    }

    func encoded<T: Encodable>(_ value: T) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Turns "media.example.com" into "https://media.example.com". Emby serves its API under /emby,
/// so that is added for Emby and left off for Jellyfin and Plex.
public func normalizeServerUrl(_ input: String, kind: ServerKind) -> String {
    var trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    while trimmed.hasSuffix("/") {
        trimmed.removeLast()
    }
    let withScheme = trimmed.contains("://") ? trimmed : "\(defaultScheme(trimmed))://\(trimmed)"
    let bare = withoutSuffix(withoutSuffix(withScheme, "/emby"), "/Emby")
    return kind == .emby ? "\(bare)/emby" : bare
}

func withoutSuffix(_ text: String, _ suffix: String) -> String {
    text.hasSuffix(suffix) ? String(text.dropLast(suffix.count)) : text
}

/// Where a server describes itself without a sign-in. Emby and Jellyfin both answer at this address.
public func publicInfoUrl(_ server: String) -> String {
    "\(normalizeServerUrl(server, kind: .jellyfin))/System/Info/Public"
}

/// Which of Emby and Jellyfin a server is, from its own description, so that signing in works
/// whichever of the two was picked on the sign-in screen. Jellyfin names itself. Emby gives an id
/// and no product name. With an answer that says neither, the kind that was picked stands.
public func serverKindOf(product: String, id: String, picked: ServerKind) -> ServerKind {
    if product.lowercased().contains("jellyfin") {
        return .jellyfin
    }
    if product.isEmpty && !id.isEmpty {
        return .emby
    }
    return picked
}

/// Whether a server's description says nothing about which kind it is, as when it did not answer.
public func saysNothing(product: String, id: String) -> Bool {
    product.isEmpty && id.isEmpty
}

/// The choices on the sign-in screen. Emby and Jellyfin share one, because they sign in the same
/// way and the app finds out which of the two the server is. Plex signs in with a link code.
public enum SignInChoice: String, CaseIterable, Hashable {
    case password
    case link

    public var label: String {
        if self == .link {
            return "Plex"
        }
        return "Emby or Jellyfin"
    }

    public var kind: ServerKind {
        if self == .link {
            return .plex
        }
        return .emby
    }
}

/// The sign-in choice that goes with a kind of server, for starting on the one last used.
public func signInChoice(for kind: ServerKind) -> SignInChoice {
    if kind == .plex {
        return .link
    }
    return .password
}

/// Where a Plex server says who it is without a sign-in.
public func plexIdentityUrl(_ server: String) -> String {
    "\(normalizeServerUrl(server, kind: .plex))/identity"
}

/// Whether an answer from that address is a Plex server's.
public func isPlexIdentity(_ answer: String) -> Bool {
    answer.contains("machineIdentifier")
}

public let plexAddressNote = "This address is a Plex server. Choose Plex and sign in with a link code."

/// The host part of an address, for naming a server in the profile list.
public func hostOf(_ url: String) -> String {
    let afterScheme = url.components(separatedBy: "://").dropFirst().joined(separator: "://")
    let address = afterScheme.isEmpty ? url : afterScheme
    let host = address.split(separator: "/", omittingEmptySubsequences: false).first ?? ""
    return String(host.split(separator: ":", omittingEmptySubsequences: false).first ?? "")
}

/// No port, or port 443, means TLS. Any other port, such as 8096 or 32400, is treated as plain http.
func defaultScheme(_ address: String) -> String {
    let host = address.split(separator: "/", omittingEmptySubsequences: false).first ?? ""
    let parts = host.split(separator: ":", omittingEmptySubsequences: false)
    let port = parts.count > 1 ? String(parts[parts.count - 1]) : ""
    return port.isEmpty || port == "443" ? "https" : "http"
}
