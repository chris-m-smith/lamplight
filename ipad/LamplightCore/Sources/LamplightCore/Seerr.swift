import Foundation

private let tmdbImages = "https://image.tmdb.org/t/p"
private let maxPagesPerLoad = 10

/// Where a title stands on the requests server.
public enum RequestState: Equatable, Hashable {
    case available
    case requested
    case notRequested

    public var label: String {
        switch self {
        case .available: return "On your server"
        case .requested: return "Requested"
        case .notRequested: return "Not on your server"
        }
    }

    /// Seerr's status numbers: 2 and 3 are pending and processing, 4 and 5 are partly and fully available.
    init(status: Int) {
        switch status {
        case 2, 3: self = .requested
        case 4, 5: self = .available
        default: self = .notRequested
        }
    }
}

/// What a card needs to know about a title from the requests server.
public struct RequestInfo: Equatable, Hashable {
    public var state: RequestState
    public var libraryId: String?

    public init(state: RequestState, libraryId: String? = nil) {
        self.state = state
        self.libraryId = libraryId
    }
}

/// A genre or a streaming service, as the requests server lists them.
public struct SeerrNamed: Equatable, Hashable {
    public var id: Int
    public var name: String
    public var displayPriority: Int

    public init(id: Int = 0, name: String = "", displayPriority: Int = 0) {
        self.id = id
        self.name = name
        self.displayPriority = displayPriority
    }

    init(json: JSON) {
        self.init(id: json["id"].int ?? 0, name: json["name"].string ?? "", displayPriority: json["displayPriority"].int ?? 0)
    }
}

/// The state of the Discover filter chips. The default value means "no filter", which shows the shelves.
public struct DiscoverFilter: Equatable, Hashable {
    public var mediaType: String?
    public var onServer: Bool
    public var genre: SeerrNamed?
    public var service: SeerrNamed?

    public init(mediaType: String? = nil, onServer: Bool = false, genre: SeerrNamed? = nil, service: SeerrNamed? = nil) {
        self.mediaType = mediaType
        self.onServer = onServer
        self.genre = genre
        self.service = service
    }

    public var isActive: Bool {
        mediaType != nil || onServer || genre != nil || service != nil
    }

    /// Genres and services are listed per kind, so a kind is always in effect. Films unless series is chosen.
    public var kind: String {
        mediaType ?? "movie"
    }

    /// Choosing a kind again clears it. Changing kind drops the genre and service, whose ids differ by kind.
    public func togglingKind(_ type: String) -> DiscoverFilter {
        DiscoverFilter(mediaType: type == mediaType ? nil : type, onServer: onServer)
    }
}

/// What a kind of title can be filtered by.
public struct DiscoverOptions: Equatable {
    public var genres: [SeerrNamed]
    public var services: [SeerrNamed]

    public init(genres: [SeerrNamed] = [], services: [SeerrNamed] = []) {
        self.genres = genres
        self.services = services
    }
}

/// With only "on my server" chosen, everything trending is searched. Any other filter lists one kind.
func discoverPath(_ filter: DiscoverFilter) -> String {
    if filter.mediaType == nil && filter.genre == nil && filter.service == nil { return "/discover/trending" }
    return filter.kind == "tv" ? "/discover/tv" : "/discover/movies"
}

func discoverParameters(_ filter: DiscoverFilter, page: Int, region: String) -> [String: String] {
    var parameters = ["page": "\(page)"]
    parameters["genre"] = filter.genre.map { "\($0.id)" }
    parameters["watchProviders"] = filter.service.map { "\($0.id)" }
    parameters["watchRegion"] = filter.service == nil ? nil : region
    return parameters
}

public struct SeerrTitle: Equatable {
    public var id: Int
    public var mediaType: String
    public var title: String?
    public var name: String?
    public var overview: String?
    public var posterPath: String?
    public var backdropPath: String?
    public var releaseDate: String?
    public var firstAirDate: String?
    public var hasMediaInfo: Bool
    public var status: Int
    public var status4k: Int
    /// The library id is filled in once the title is on the media server. Its name depends on the server kind.
    public var jellyfinMediaId: String?
    public var ratingKey: String?

    public init(id: Int = 0, mediaType: String = "", title: String? = nil, name: String? = nil) {
        self.id = id
        self.mediaType = mediaType
        self.title = title
        self.name = name
        hasMediaInfo = false
        status = 1
        status4k = 1
    }

    init(json: JSON) {
        self.init(id: json["id"].int ?? 0, mediaType: json["mediaType"].string ?? "", title: json["title"].string, name: json["name"].string)
        overview = json["overview"].string
        posterPath = json["posterPath"].string
        backdropPath = json["backdropPath"].string
        releaseDate = json["releaseDate"].string
        firstAirDate = json["firstAirDate"].string
        let info = json["mediaInfo"]
        hasMediaInfo = info.exists
        status = info["status"].int ?? 1
        status4k = info["status4k"].int ?? 1
        jellyfinMediaId = info["jellyfinMediaId"].string
        ratingKey = info["ratingKey"].text
    }

    public var state: RequestState {
        hasMediaInfo ? RequestState(status: status) : .notRequested
    }

    public var state4k: RequestState {
        hasMediaInfo ? RequestState(status: status4k) : .notRequested
    }

    var libraryId: String? {
        jellyfinMediaId ?? ratingKey
    }

    /// A title as a card for the Discover section. A tap opens the request page.
    public func toItem() -> Item {
        var item = Item(id: "\(mediaType)/\(id)", name: title ?? name ?? "", type: mediaType == "tv" ? "Series" : "Movie")
        item.overview = overview
        item.productionYear = Int((releaseDate ?? firstAirDate ?? "").prefix(4))
        item.remoteArt = ArtPaths(poster: tmdbImage("w342", posterPath), wide: tmdbImage("w780", backdropPath), backdrop: tmdbImage("w1280", backdropPath))
        item.request = RequestInfo(state: state, libraryId: libraryId)
        return item
    }
}

private func tmdbImage(_ size: String, _ path: String?) -> String? {
    path.map { "\(tmdbImages)/\(size)\($0)" }
}

/// One page of titles from the requests server.
public struct SeerrPage: Equatable {
    public var page: Int
    public var totalPages: Int
    public var results: [SeerrTitle]

    public init(page: Int = 1, totalPages: Int = 1, results: [SeerrTitle] = []) {
        self.page = page
        self.totalPages = totalPages
        self.results = results
    }

    init(json: JSON) {
        self.init(page: json["page"].int ?? 1, totalPages: json["totalPages"].int ?? 1, results: json["results"].array.map { SeerrTitle(json: $0) })
    }
}

/// Applies the one filter the requests server cannot: whether the title is already in the library.
public func matching(_ titles: [SeerrTitle], filter: DiscoverFilter) -> [Item] {
    titles.filter { !filter.onServer || $0.state == .available }.map { $0.toItem() }
}

/// What the requests server allows: which accounts can sign in, and whether it takes 4K requests.
public struct SeerrSettings: Equatable {
    public var localLogin: Bool
    public var mediaServerLogin: Bool
    public var movie4kEnabled: Bool
    public var series4kEnabled: Bool
    public var streamingRegion: String

    public init(localLogin: Bool = true, mediaServerLogin: Bool = true, movie4kEnabled: Bool = false, series4kEnabled: Bool = false, streamingRegion: String = "US") {
        self.localLogin = localLogin
        self.mediaServerLogin = mediaServerLogin
        self.movie4kEnabled = movie4kEnabled
        self.series4kEnabled = series4kEnabled
        self.streamingRegion = streamingRegion
    }

    init(json: JSON) {
        self.init(
            localLogin: json["localLogin"].bool ?? true,
            mediaServerLogin: json["mediaServerLogin"].bool ?? true,
            movie4kEnabled: json["movie4kEnabled"].bool ?? false,
            series4kEnabled: json["series4kEnabled"].bool ?? false,
            streamingRegion: json["streamingRegion"].string ?? "US"
        )
    }

    public func takes4k(_ mediaType: String) -> Bool {
        mediaType == "tv" ? series4kEnabled : movie4kEnabled
    }
}

/// Which sign-in to use. A local Seerr account signs in by email. A media server account signs in
/// by username, when the requests server allows that at all.
func usesLocalLogin(_ settings: SeerrSettings, name: String) -> Bool {
    settings.localLogin && (name.contains("@") || !settings.mediaServerLogin)
}

/// Picks the session cookie out of a sign-in answer. Several cookies can arrive on one line.
func sessionCookie(_ header: String?) -> String? {
    let cookies = (header ?? "").components(separatedBy: ",").flatMap { $0.components(separatedBy: ";") }
    return cookies.map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.hasPrefix("connect.sid=") }
}

/// The sign-in to send: where, and with what.
func seerrLogin(kind: ServerKind, settings: SeerrSettings, name: String, password: String, token: String) -> (path: String, body: [String: Any]) {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    if kind == .plex { return ("/auth/plex", ["authToken": token]) }
    if usesLocalLogin(settings, name: name) { return ("/auth/local", ["email": trimmed, "password": password]) }
    return ("/auth/jellyfin", ["username": trimmed, "password": password])
}

/// The server's own explanation when it gives one, since a bare status number says little.
func signInProblem(status: Int, body: JSON) -> String {
    let detail = body["message"].string ?? "status \(status)"
    return "The requests server did not sign you in (\(detail)). Check the email or username and the password."
}

/// The body that asks for a film, or for every season of a series, in the standard or the 4K version.
func newRequestBody(mediaType: String, id: Int, is4k: Bool) -> [String: Any] {
    var body: [String: Any] = ["mediaType": mediaType, "mediaId": id, "is4k": is4k]
    body["seasons"] = mediaType == "tv" ? "all" : nil
    return body
}

/// The titles of the requests in a list, each once, in the order they were asked for.
func requestedTitles(_ json: JSON) -> [(mediaType: String, tmdbId: Int)] {
    var seen = Set<String>()
    return json["results"].array
        .map { (mediaType: $0["media"]["mediaType"].string ?? "", tmdbId: $0["media"]["tmdbId"].int ?? 0) }
        .filter { seen.insert("\($0.mediaType)/\($0.tmdbId)").inserted }
}

/// Feeds a filtered Discover grid one load at a time. Because "on my server" is checked here and not
/// by the requests server, a page can come back with nothing left in it, so each load keeps reading
/// pages until it has something to show or runs out.
public final class DiscoverPager {
    private let filter: DiscoverFilter
    private let fetch: (Int) async throws -> SeerrPage
    private var page = 1
    private var finished = false
    private var shown = 0

    public init(filter: DiscoverFilter, fetch: @escaping (Int) async throws -> SeerrPage) {
        self.filter = filter
        self.fetch = fetch
    }

    public func next() async throws -> ItemsPage {
        var found: [Item] = []
        var read = 0
        while found.isEmpty && !finished && read < maxPagesPerLoad {
            let answer = try await fetch(page)
            found += matching(answer.results, filter: filter)
            finished = page >= answer.totalPages
            page += 1
            read += 1
        }
        if found.isEmpty {
            finished = true
        }
        shown += found.count
        return ItemsPage(items: found, totalRecordCount: finished ? shown : Int.max)
    }
}
