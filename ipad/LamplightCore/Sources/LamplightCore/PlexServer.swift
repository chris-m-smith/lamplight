import Foundation

private let plexTv = "https://plex.tv/api/v2"
private let linkUrl = "plex.tv/link"
let plexLibrary = "com.plexapp.plugins.library"
private let rowLimit = 16
private let probeSeconds = 4.0
private let searchLimit = 30
private let posterPx = 720
private let widePx = 960
private let backdropPx = 1920
private let searchable: Set<String> = ["movie", "show", "episode"]

/// Plex. Sign-in goes through plex.tv with a link code, and everything else is asked of the
/// user's own server. Plex has no per-item favorites, and its live TV is not supported here.
public final class PlexServer: MediaServer {
    let session: Session
    let http: HTTPTransport

    /// What kind of library each section is, and each section's genre ids by name. Filled as they are listed.
    private var sectionTypes: [String: String] = [:]
    private var genreKeys: [String: [String: String]] = [:]
    private let lock = NSLock()

    public init(session: Session, http: HTTPTransport) {
        self.session = session
        self.http = http
    }

    public let supportsFavorites = false
    public let limitsFrameRate = false
    public let usesLinkCode = true

    public var streamHeaders: [String: String] {
        var headers = identity
        headers["X-Plex-Token"] = session.token
        return headers
    }

    public func login(server: String, username: String, password: String) async throws {
        throw Failure("Plex signs in with a Plex account or a link code.")
    }

    /// The password goes to plex.tv in the body of the request and is not kept.
    public func accountServers(username: String, password: String, addressGiven: Bool) async throws -> [LinkedServer] {
        var request = plexTvRequest("/users/signin", method: "POST", token: nil)
        request.headers["Content-Type"] = "application/x-www-form-urlencoded"
        request.body = formBody([("login", username), ("password", password), ("rememberMe", "true")])
        let account: JSON
        do {
            account = try await http.send(request).json
        } catch let refused as HTTPStatusError {
            let said = String(decoding: refused.body, as: UTF8.self)
            throw Failure(plexSignInProblem(status: refused.status, body: said, addressGiven: addressGiven))
        }
        guard let accountToken = account["authToken"].string, !accountToken.isEmpty else {
            throw Failure("Plex's answer to the sign-in could not be read.")
        }
        return try await servers(accountToken: accountToken, account: account)
    }

    /// The servers a signed-in account can use.
    private func servers(accountToken: String, account: JSON) async throws -> [LinkedServer] {
        var list = plexTvRequest("/resources", token: accountToken)
        list.query = ["includeHttps": "1", "includeRelay": "1"]
        let resources = try await http.send(list).json.array.map { PlexResource(json: $0) }
        let user = PlexUser(id: account["id"].text ?? "", username: account["username"].string, title: account["title"].string)
        return plexLinkedServers(resources, accountToken: accountToken, user: user)
    }

    public func requestLinkCode() async throws -> LinkCode {
        let pin = try await http.send(plexTvRequest("/pins", method: "POST", token: nil)).json
        return LinkCode(id: pin["id"].text ?? "", code: pin["code"].string ?? "", url: linkUrl)
    }

    public func completeLink(_ link: LinkCode) async throws -> [LinkedServer]? {
        var check = plexTvRequest("/pins/\(link.id)", token: nil)
        check.query["code"] = link.code
        guard let accountToken = try await http.send(check).json["authToken"].string, !accountToken.isEmpty else { return nil }
        let account = try await http.send(plexTvRequest("/user", token: accountToken)).json
        return try await servers(accountToken: accountToken, account: account)
    }

    /// Uses the first of the server's addresses that answers, so the same sign-in works at home and away.
    public func signIn(to server: LinkedServer) async throws {
        guard let address = await firstAnswering(server.addresses, token: server.token) else {
            throw Failure("Can't reach \(server.name). It may be offline, or its remote access may be off.")
        }
        let profileId = "plex-\(server.accountId)-\(server.name)"
        session.signIn(Profile(userId: profileId, name: server.accountName, token: server.token, serverUrl: address, kind: .plex, serverName: server.name))
    }

    private func firstAnswering(_ addresses: [String], token: String) async -> String? {
        for address in addresses {
            if await answers(address, token: token) { return address }
        }
        return nil
    }

    private func answers(_ address: String, token: String) async -> Bool {
        let probe = HTTPRequest(url: "\(address)/identity", headers: ["X-Plex-Token": token], timeout: probeSeconds)
        return await quietly { try await self.http.send(probe) } != nil
    }

    public func views() async throws -> [Item] {
        let sections = try await container("/library/sections").directories
        remember(sections: sections)
        return sections.compactMap { $0.toLibrary() }
    }

    /// Plex keeps one "on deck" list. Items already started are the resume row and the rest are next up.
    public func resume() async throws -> [Item] {
        try await onDeck().filter { $0.resumeTicks > 0 }
    }

    public func nextUp() async throws -> [Item] {
        try await onDeck().filter { $0.resumeTicks == 0 }
    }

    private func onDeck() async throws -> [Item] {
        try await items("/library/onDeck", window(0, rowLimit))
    }

    public func latest() async throws -> [Item] {
        try await items("/library/recentlyAdded", window(0, rowLimit))
    }

    public func browse(_ query: BrowseQuery, startIndex: Int, limit: Int) async throws -> ItemsPage {
        if query.parentId == nil && !query.trimmedTerm.isEmpty {
            return try await search(query.trimmedTerm, startIndex: startIndex)
        }
        return try await list(query, startIndex: startIndex, limit: limit)
    }

    /// Search across every library. Plex returns it in one answer, so later pages are empty.
    private func search(_ term: String, startIndex: Int) async throws -> ItemsPage {
        if startIndex > 0 { return ItemsPage() }
        let hubs = try await container("/hubs/search", ["query": term, "limit": "\(searchLimit)"]).hubs
        let found = hubs.flatMap { $0 }.filter { searchable.contains($0.type) }.map { $0.toItem() }
        return ItemsPage(items: found, totalRecordCount: found.count)
    }

    private func list(_ query: BrowseQuery, startIndex: Int, limit: Int) async throws -> ItemsPage {
        let section = query.parentId
        if let section, sectionType(section) == nil {
            _ = try await views()
        }
        var parameters = plexBrowseParameters(
            query,
            sectionType: section.flatMap { sectionType($0) },
            genreKey: genreKey(section: section, genre: query.filter.genre)
        )
        parameters.merge(window(startIndex, limit)) { _, given in given }
        let path = section.map { "/library/sections/\($0)/all" } ?? "/library/all"
        let answer = try await container(path, parameters)
        return ItemsPage(items: answer.metadata.map { $0.toItem() }, totalRecordCount: answer.totalSize ?? answer.size)
    }

    private func remember(sections: [PlexDirectory]) {
        lock.withLock {
            for section in sections {
                sectionTypes[section.key] = section.type
            }
        }
    }

    private func remember(genres: [PlexDirectory], section: String) {
        var keys: [String: String] = [:]
        for genre in genres {
            keys[genre.title] = genre.key
        }
        lock.withLock { genreKeys[section] = keys }
    }

    private func sectionType(_ section: String) -> String? {
        lock.withLock { sectionTypes[section] }
    }

    private func genreKey(section: String?, genre: String?) -> String? {
        guard let section, let genre else { return nil }
        return lock.withLock { genreKeys[section]?[genre] }
    }

    /// Plex has no ready-made suggestions for a client, so this is the best-rated of what is still unwatched.
    public func recommendations() async throws -> [Shelf] {
        var parameters = ["type": "1", "unwatched": "1", "sort": "rating:desc"]
        parameters.merge(window(0, rowLimit)) { _, given in given }
        let unwatched = try await items("/library/all", parameters)
        return unwatched.isEmpty ? [] : [Shelf(title: "Top rated and unwatched", items: unwatched)]
    }

    public func similar(itemId: String) async throws -> [Item] {
        try await items("/library/metadata/\(itemId)/similar", window(0, rowLimit))
    }

    public func genres(parentId: String?) async throws -> [String] {
        guard let section = parentId else { return [] }
        let genres = try await container("/library/sections/\(section)/genre").directories
        remember(genres: genres, section: section)
        return genres.map { $0.title }
    }

    public func item(id: String) async throws -> Item {
        try await meta(id).toItem()
    }

    func meta(_ id: String) async throws -> PlexMeta {
        guard let found = try await container("/library/metadata/\(id)", ["includeMarkers": "1"]).metadata.first else {
            throw Failure("The server no longer has that title.")
        }
        return found
    }

    public func seasons(seriesId: String) async throws -> [Item] {
        try await items("/library/metadata/\(seriesId)/children")
    }

    public func episodes(seriesId: String, seasonId: String) async throws -> [Item] {
        try await items("/library/metadata/\(seasonId)/children")
    }

    public func nextUpIn(seriesId: String) async throws -> Item? {
        nextUnwatched(try await allEpisodes(seriesId))
    }

    public func nextEpisode(after episode: Item) async throws -> Item? {
        guard let seriesId = episode.ownSeriesId else { return nil }
        return nextAfter(try await allEpisodes(seriesId), currentId: episode.id)
    }

    private func allEpisodes(_ seriesId: String) async throws -> [Item] {
        try await items("/library/metadata/\(seriesId)/allLeaves")
    }

    public func tracks(albumId: String) async throws -> [Item] {
        try await items("/library/metadata/\(albumId)/children")
    }

    public func setPlayed(id: String, played: Bool) async throws {
        let path = played ? "/:/scrobble" : "/:/unscrobble"
        _ = try await http.send(plexRequest(path, ["identifier": plexLibrary, "key": id]))
    }

    public func setFavorite(id: String, favorite: Bool) async throws {}

    public func posterUrl(_ item: Item) -> String {
        picture(item.art?.poster, size: posterPx)
    }

    public func squareUrl(_ item: Item) -> String {
        picture(item.art?.poster, size: posterPx)
    }

    public func wideUrl(_ item: Item) -> String {
        picture(item.art?.wide ?? item.art?.backdrop, size: widePx)
    }

    public func backdropUrl(_ item: Item) -> String {
        picture(item.art?.backdrop, size: backdropPx)
    }

    public func localTrailers(itemId: String) async throws -> [Item] {
        []
    }

    public func channels() async throws -> [Item] {
        []
    }

    public func recordings() async throws -> [Item] {
        []
    }

    public func programs(windowStart: String, windowEnd: String) async throws -> [Item] {
        []
    }

    public func playbackPlan(itemId: String, codecs: DeviceCodecs, choice: TrackChoice) async throws -> StreamPlan? {
        plexStreamPlan(baseUrl: session.serverUrl, meta: try await meta(itemId), codecs: codecs, choice: choice, session: UUID().uuidString)
    }

    public func introRange(_ item: Item) async throws -> ClosedRange<Int>? {
        LamplightCore.introRange(item.chapters)
    }

    /// Plex takes progress as a timeline update, and a finished transcode has to be told to stop.
    public func report(_ event: PlaybackEvent, _ report: PlaybackReport) async throws {
        _ = try await http.send(plexRequest("/:/timeline", plexTimeline(event, report)))
        guard event == .stopped, let transcode = report.playSessionId else { return }
        _ = try await http.send(plexRequest("/video/:/transcode/universal/stop", ["session": transcode]))
    }

    /// The original file. Common music formats play without conversion.
    public func audioUrl(_ track: Item) -> String {
        session.serverUrl + (track.mediaPath ?? "")
    }

    /// The server resizes pictures on request. The token rides in the address because image loads carry no headers.
    private func picture(_ path: String?, size: Int) -> String {
        guard let source = path else { return "" }
        let parameters = ["width": "\(size)", "height": "\(size)", "minSize": "1", "url": source, "X-Plex-Token": session.token]
        return "\(session.serverUrl)/photo/:/transcode?\(queryString(parameters))"
    }

    func items(_ path: String, _ query: [String: String] = [:]) async throws -> [Item] {
        try await container(path, query).metadata.map { $0.toItem() }
    }

    func container(_ path: String, _ query: [String: String] = [:]) async throws -> PlexContainer {
        PlexContainer(answer: try await http.send(plexRequest(path, query)).json)
    }

    private func window(_ start: Int, _ size: Int) -> [String: String] {
        ["X-Plex-Container-Start": "\(start)", "X-Plex-Container-Size": "\(size)"]
    }

    func plexRequest(_ path: String, _ query: [String: String] = [:]) -> HTTPRequest {
        var headers = streamHeaders
        headers["Accept"] = "application/json"
        return HTTPRequest(url: session.serverUrl + path, query: query, headers: headers)
    }

    private func plexTvRequest(_ path: String, method: String = "GET", token: String?) -> HTTPRequest {
        var headers = identity
        headers["Accept"] = "application/json"
        headers["X-Plex-Token"] = token
        return HTTPRequest(method: method, url: plexTv + path, headers: headers)
    }

    /// The headers that tell Plex which app and device is asking.
    private var identity: [String: String] {
        [
            "X-Plex-Client-Identifier": session.deviceId,
            "X-Plex-Product": clientName,
            "X-Plex-Version": clientVersion,
            "X-Plex-Platform": "iOS",
            "X-Plex-Device-Name": deviceName,
        ]
    }
}
