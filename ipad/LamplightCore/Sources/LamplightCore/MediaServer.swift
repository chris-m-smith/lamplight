import Foundation

public let clientName = "Lamplight"
public let clientVersion = "1.0"
public let deviceName = "iPad"

/// A short code the user types at a web page to connect an account, as Plex does.
public struct LinkCode: Equatable {
    public let id: String
    public let code: String
    public let url: String

    public init(id: String, code: String, url: String) {
        self.id = id
        self.code = code
        self.url = url
    }
}

/// A server a linked account can use: its own, or one a friend shares with it. Addresses are in
/// the order to try them.
public struct LinkedServer: Equatable, Hashable {
    public let name: String
    public let owned: Bool
    public let token: String
    public let addresses: [String]
    public let accountId: String
    public let accountName: String
    /// The id the server gives for itself, for telling which server is at an address.
    public let id: String

    public init(name: String, owned: Bool, token: String, addresses: [String], accountId: String, accountName: String, id: String = "") {
        self.id = id
        self.name = name
        self.owned = owned
        self.token = token
        self.addresses = addresses
        self.accountId = accountId
        self.accountName = accountName
    }
}

/// Everything the screens ask of a media server. Each kind of server has one implementation, and
/// nothing outside this package knows which one it is talking to.
public protocol MediaServer: AnyObject {
    /// False where the server has no per-item favorites. The favorite controls are then hidden.
    var supportsFavorites: Bool { get }

    /// Whether the server can drop frames to a chosen rate when it converts a stream.
    var limitsFrameRate: Bool { get }

    /// True when sign-in is by link code rather than by username and password.
    var usesLinkCode: Bool { get }

    /// Headers the video and audio player must send with every request.
    var streamHeaders: [String: String] { get }

    /// Signs in to the server at an address. Emby and Jellyfin sign in here whichever of the two the
    /// address is. A Plex server at the address is reported with `PlexAddress`.
    func login(server: String, username: String, password: String) async throws

    /// Signs an account in with its email or username and password and gives the servers it can use,
    /// as Plex does at plex.tv. `addressGiven` only shapes the words of a refusal.
    func accountServers(username: String, password: String, addressGiven: Bool) async throws -> [LinkedServer]
    func requestLinkCode() async throws -> LinkCode

    /// Checks once whether the code has been entered. Nil until it has, then the account's servers.
    func completeLink(_ link: LinkCode) async throws -> [LinkedServer]?

    /// Signs in to one of the servers a linked account can use.
    func signIn(to server: LinkedServer) async throws

    func views() async throws -> [Item]
    func resume() async throws -> [Item]
    func nextUp() async throws -> [Item]
    func latest() async throws -> [Item]
    func browse(_ query: BrowseQuery, startIndex: Int, limit: Int) async throws -> ItemsPage
    func genres(parentId: String?) async throws -> [String]

    /// Rows of suggestions drawn only from what is on the server.
    func recommendations() async throws -> [Shelf]
    func similar(itemId: String) async throws -> [Item]

    func item(id: String) async throws -> Item
    func seasons(seriesId: String) async throws -> [Item]
    func episodes(seriesId: String, seasonId: String) async throws -> [Item]
    func nextUpIn(seriesId: String) async throws -> Item?
    func nextEpisode(after episode: Item) async throws -> Item?
    func tracks(albumId: String) async throws -> [Item]

    func setPlayed(id: String, played: Bool) async throws
    func setFavorite(id: String, favorite: Bool) async throws

    /// Trailer files the server holds for a title. Servers that have no such thing return none.
    func localTrailers(itemId: String) async throws -> [Item]

    func channels() async throws -> [Item]
    func recordings() async throws -> [Item]
    func programs(windowStart: String, windowEnd: String) async throws -> [Item]

    /// How to play the item on this device. Nil means the server offered nothing playable.
    func playbackPlan(itemId: String, codecs: DeviceCodecs, choice: TrackChoice) async throws -> StreamPlan?

    /// The intro as a range of milliseconds, when the server has marked one.
    func introRange(_ item: Item) async throws -> ClosedRange<Int>?

    func report(_ event: PlaybackEvent, _ report: PlaybackReport) async throws

    func posterUrl(_ item: Item) -> String
    func wideUrl(_ item: Item) -> String
    func backdropUrl(_ item: Item) -> String
    func squareUrl(_ item: Item) -> String
    func audioUrl(_ track: Item) -> String
}

public extension MediaServer {
    /// Titles from the requests server carry their own picture addresses.
    func posterOf(_ item: Item) -> String {
        item.remoteArt?.poster ?? posterUrl(item)
    }

    func wideOf(_ item: Item) -> String {
        item.remoteArt?.wide ?? wideUrl(item)
    }

    func backdropOf(_ item: Item) -> String {
        item.remoteArt?.backdrop ?? backdropUrl(item)
    }
}

/// Keeps the most recently used values, oldest dropped first.
public final class RecentCache<Key: Hashable, Value> {
    private var values: [Key: Value] = [:]
    private var order: [Key] = []
    private let limit: Int

    public init(limit: Int) {
        self.limit = limit
    }

    public var count: Int {
        order.count
    }

    public var all: [Value] {
        order.compactMap { values[$0] }
    }

    /// The saved value for a key, or a new one made and saved. Either way it becomes the most recent.
    public func get(_ key: Key, make: () -> Value) -> Value {
        let value = values[key] ?? make()
        order.removeAll { $0 == key }
        order.append(key)
        values[key] = value
        if order.count > limit {
            values[order.removeFirst()] = nil
        }
        return value
    }

    public func clear() {
        values = [:]
        order = []
    }
}

/// What each screen last showed, so going back draws at once and refreshes underneath.
public final class ScreenCache {
    private var values: [String: Any] = [:]

    public init() {}

    public func get<T>(_ key: String?) -> T? {
        guard let key else { return nil }
        return values[key] as? T
    }

    public func put(_ key: String?, _ value: Any?) {
        guard let key, let value else { return }
        values[key] = value
    }

    public func clear() {
        values = [:]
    }
}
