import Foundation

private let api = "/api/v1"
private let requestsShown = 12
private let serviceLimit = 24

public extension Session {
    /// The requests server and its sign-in cookie. Empty until the Discover section is connected.
    var seerrUrl: String {
        get { text("seerrUrl") }
        set { save("seerrUrl", newValue) }
    }

    var seerrCookie: String {
        get { text("seerrCookie") }
        set { save("seerrCookie", newValue) }
    }
}

/// A Seerr requests server (the successor to Overseerr and Jellyseerr). It lists what is popular,
/// knows which of it is already on the media server, and takes requests for the rest.
public final class SeerrClient {
    private let session: Session
    private let http: HTTPTransport
    private let today: () -> Date

    public init(session: Session, http: HTTPTransport, today: @escaping () -> Date = { Date() }) {
        self.session = session
        self.http = http
        self.today = today
    }

    public var isConnected: Bool {
        !session.seerrUrl.isEmpty && !session.seerrCookie.isEmpty
    }

    /// Reads what the server allows. Needs no sign-in.
    public func settings() async throws -> SeerrSettings {
        try await settings(base: session.seerrUrl)
    }

    private func settings(base: String) async throws -> SeerrSettings {
        SeerrSettings(json: try await http.send(HTTPRequest(url: "\(base)\(api)/settings/public")).json)
    }

    /// Signs in the way the requests server allows: a Plex account by its token, a local Seerr
    /// account by email, or a media server account by username.
    public func signIn(address: String, name: String, password: String) async throws {
        let base = normalizeServerUrl(address, kind: .jellyfin)
        let login = seerrLogin(kind: session.kind, settings: try await settings(base: base), name: name, password: password, token: session.token)
        let request = HTTPRequest(method: "POST", url: "\(base)\(api)\(login.path)", headers: ["Content-Type": "application/json"], body: jsonData(login.body))
        let answer: HTTPResponse
        do {
            answer = try await http.send(request)
        } catch let refused as HTTPStatusError {
            throw Failure(signInProblem(status: refused.status, body: JSON.parse(refused.body)))
        }
        guard let cookie = sessionCookie(answer.headers["set-cookie"]) else {
            throw Failure("The requests server did not start a session.")
        }
        session.seerrUrl = base
        session.seerrCookie = cookie
    }

    public func signOut() {
        session.seerrCookie = ""
    }

    public func trending() async throws -> [SeerrTitle] {
        try await titles("/discover/trending")
    }

    public func popularMovies() async throws -> [SeerrTitle] {
        try await titles("/discover/movies")
    }

    public func popularSeries() async throws -> [SeerrTitle] {
        try await titles("/discover/tv")
    }

    public func upcomingMovies() async throws -> [SeerrTitle] {
        try await titles("/discover/movies", ["primaryReleaseDateGte": dayText(today())])
    }

    public func discover(_ filter: DiscoverFilter, page: Int, region: String) async throws -> SeerrPage {
        let listed = try await get(discoverPath(filter), discoverParameters(filter, page: page, region: region))
        if filter.watchlist {
            return await watchlist(listed)
        }
        return SeerrPage(json: listed)
    }

    /// One page of the signed-in person's watchlist. The list holds ids only, so each title is looked
    /// up. A title that can no longer be found is left out.
    private func watchlist(_ listed: JSON) async -> SeerrPage {
        var found: [SeerrTitle] = []
        for entry in listedTitles(listed) {
            if let title = await quietly({ try await self.title(mediaType: entry.mediaType, id: entry.tmdbId) }) {
                found.append(title)
            }
        }
        return SeerrPage(page: listed["page"].int ?? 1, totalPages: listed["totalPages"].int ?? 1, results: found)
    }

    /// The genres and the best-known streaming services for films or for series.
    public func options(kind: String, region: String) async throws -> DiscoverOptions {
        let genres = try await get("/genres/\(kind)").array.map { SeerrNamed(json: $0) }
        let services = try await get("/watchproviders/\(kind == "tv" ? "tv" : "movies")", ["watchRegion": region]).array.map { SeerrNamed(json: $0) }
        return DiscoverOptions(genres: genres, services: bestKnown(services))
    }

    public func search(_ term: String) async throws -> [SeerrTitle] {
        try await titles("/search", ["query": term.trimmingCharacters(in: .whitespaces)])
    }

    public func title(mediaType: String, id: Int) async throws -> SeerrTitle {
        var found = SeerrTitle(json: try await get("/\(mediaType)/\(id)"))
        found.mediaType = mediaType
        return found
    }

    /// The request list holds ids only, so each title is looked up.
    public func recentRequests() async throws -> [SeerrTitle] {
        let asked = requestedTitles(try await get("/request", ["take": "\(requestsShown)", "sort": "added"]))
        var found: [SeerrTitle] = []
        for entry in asked {
            found.append(try await title(mediaType: entry.mediaType, id: entry.tmdbId))
        }
        return found
    }

    /// Asks for a film, or for every season of a series, in the standard or the 4K version.
    public func request(mediaType: String, id: Int, is4k: Bool) async throws {
        var request = signed(HTTPRequest(method: "POST", url: session.seerrUrl + api + "/request"))
        request.headers["Content-Type"] = "application/json"
        request.body = jsonData(newRequestBody(mediaType: mediaType, id: id, is4k: is4k))
        do {
            _ = try await http.send(request)
        } catch let refused as HTTPStatusError {
            throw Failure(requestProblem(status: refused.status, reason: refusalReason(JSON.parse(refused.body))))
        }
    }

    private func titles(_ path: String, _ query: [String: String] = [:]) async throws -> [SeerrTitle] {
        SeerrPage(json: try await get(path, query)).results.filter { $0.mediaType == "movie" || $0.mediaType == "tv" }
    }

    private func get(_ path: String, _ query: [String: String] = [:]) async throws -> JSON {
        try await http.send(signed(HTTPRequest(url: session.seerrUrl + api + path, query: query))).json
    }

    private func signed(_ request: HTTPRequest) -> HTTPRequest {
        var signed = request
        signed.headers["Cookie"] = session.seerrCookie
        return signed
    }
}

/// The services with the highest standing, most prominent first.
func bestKnown(_ services: [SeerrNamed]) -> [SeerrNamed] {
    let ranked = services.enumerated().sorted { first, second in
        first.element.displayPriority == second.element.displayPriority
            ? first.offset < second.offset
            : first.element.displayPriority < second.element.displayPriority
    }
    return Array(ranked.map { $0.element }.prefix(serviceLimit))
}

/// A day as the requests server reads it: 2026-12-14.
func dayText(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}
