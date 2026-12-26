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

/// Where a Plex server says who it is without a sign-in.
public func plexIdentityUrl(_ server: String) -> String {
    "\(normalizeServerUrl(server, kind: .plex))/identity"
}

/// The id a Plex server gives for itself in its answer at that address, or nothing when the answer is not a Plex server's.
public func plexMachineId(_ answer: String) -> String? {
    let parts = answer.components(separatedBy: "machineIdentifier=\"")
    guard parts.count > 1, let id = parts[1].components(separatedBy: "\"").first, !id.isEmpty else {
        return nil
    }
    return id
}

/// An address given with a username and password turned out to be a Plex server. Plex accounts
/// sign in at plex.tv, so the sign-in goes there next and comes back to the server with this id.
public struct PlexAddress: Error, Equatable {
    public let machineId: String

    public init(machineId: String) {
        self.machineId = machineId
    }
}

/// The servers to offer after a Plex account has signed in. An address was given when the machine id
/// is set, and the server at it is the only one offered when the account can use it. Otherwise every
/// server of the account is offered.
public func serversAt(_ servers: [LinkedServer], machineId: String) -> [LinkedServer] {
    let there = servers.filter { !machineId.isEmpty && $0.id == machineId }
    if there.isEmpty {
        return servers
    }
    return there
}

/// Why plex.tv did not sign an account in, in words that say what to do next.
public func plexSignInProblem(status: Int, body: String, addressGiven: Bool) -> String {
    if status != unauthorized {
        return "Plex answered with error \(status)."
    }
    if body.contains("1029") {
        return "This Plex account uses two-step verification. Use a Plex link code to sign in."
    }
    if addressGiven {
        return "Plex did not accept that sign-in. Check the email and password, or use a Plex link code."
    }
    return "Plex did not accept that sign-in. For Emby or Jellyfin, give the server address as well."
}

/// Name and value pairs as the body of a form, in the order given.
public func formBody(_ fields: [(String, String)]) -> Data {
    Data(fields.map { "\(percentEncoded($0.0))=\(percentEncoded($0.1))" }.joined(separator: "&").utf8)
}

/// Signs in with what was typed, to whatever kind of server it is for. An address signs in to Emby
/// or Jellyfin there. A Plex server's address, or no address, signs in to the Plex account. Gives
/// nothing when that signed in, and the servers to choose from when the account can use several or none.
public func signInAnywhere(direct: MediaServer, plex: MediaServer, server: String, username: String, password: String) async throws -> [LinkedServer]? {
    let addressGiven = !server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    var machineId = ""
    if addressGiven {
        do {
            try await direct.login(server: server, username: username, password: password)
            return nil
        } catch let found as PlexAddress {
            machineId = found.machineId
        }
    }
    let account = try await plex.accountServers(username: username, password: password, addressGiven: addressGiven)
    let servers = serversAt(account, machineId: machineId)
    guard servers.count == 1 else {
        return servers
    }
    try await plex.signIn(to: servers[0])
    return nil
}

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
