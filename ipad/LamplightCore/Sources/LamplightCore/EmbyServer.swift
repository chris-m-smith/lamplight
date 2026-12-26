import Foundation

private let rowLimit = 16
private let shelfLimit = 3
private let posterHeightPx = 720
private let squareHeightPx = 480
private let wideHeightPx = 480
private let backdropWidthPx = 1920

/// Emby and Jellyfin. Jellyfin began as a copy of Emby and still answers almost the same calls,
/// so one class serves both. The differences are the sign-in header and a handful of user-scoped
/// paths. Each is decided by the kind in one small function below.
public final class EmbyServer: MediaServer {
    let session: Session
    let kind: ServerKind
    let http: HTTPTransport

    public init(session: Session, kind: ServerKind, http: HTTPTransport) {
        self.session = session
        self.kind = kind
        self.http = http
    }

    var isJellyfin: Bool {
        kind == .jellyfin
    }

    public let supportsFavorites = true
    public let limitsFrameRate = true
    public let usesLinkCode = false

    public var streamHeaders: [String: String] {
        isJellyfin ? ["Authorization": identity(token: session.token)] : ["X-Emby-Token": session.token]
    }

    /// Signs in to the server at the address, as the kind of server it turns out to be. Emby and
    /// Jellyfin take the same username and password, so picking the other one of the two on the
    /// sign-in screen still signs in, and the profile is saved as what the server is.
    public func login(server: String, username: String, password: String) async throws {
        let said = await described(server)
        // A Plex server at the address is reported, so the sign-in can go on at plex.tv.
        if saysNothing(product: said.product, id: said.id), let machineId = await plexAt(server) {
            throw PlexAddress(machineId: machineId)
        }
        let found = serverKindOf(product: said.product, id: said.id, picked: kind)
        let base = normalizeServerUrl(server, kind: found)
        var identityHeader = "X-Emby-Authorization"
        if found == .jellyfin {
            identityHeader = "Authorization"
        }
        let request = HTTPRequest(
            method: "POST",
            url: "\(base)/Users/AuthenticateByName",
            headers: [identityHeader: identity(token: "", of: found), "Content-Type": "application/json"],
            body: jsonData(["Username": username, "Pw": password])
        )
        let result = try await http.send(request).json
        guard let token = result["AccessToken"].string, let userId = result["User"]["Id"].text else {
            throw Failure("The server's answer to the sign-in could not be read.")
        }
        let name = result["User"]["Name"].string ?? username
        session.signIn(Profile(userId: userId, name: name, token: token, serverUrl: base, kind: found, serverName: hostOf(base)))
    }

    /// What the server at an address says about itself: its product name and its id, both empty with no answer.
    func described(_ server: String) async -> (product: String, id: String) {
        guard let info = try? await http.send(HTTPRequest(url: publicInfoUrl(server))).json else {
            return ("", "")
        }
        return (info["ProductName"].string ?? "", info["Id"].text ?? "")
    }

    /// The id of the Plex server at the address. Nothing when it is not one, or could not be asked.
    func plexAt(_ server: String) async -> String? {
        guard let answer = try? await http.send(HTTPRequest(url: plexIdentityUrl(server))) else {
            return nil
        }
        return plexMachineId(String(decoding: answer.body, as: UTF8.self))
    }

    public func accountServers(username: String, password: String, addressGiven: Bool) async throws -> [LinkedServer] {
        throw Failure("\(kind.label) signs in at its own address.")
    }

    public func requestLinkCode() async throws -> LinkCode {
        throw Failure("\(kind.label) signs in with a username and password.")
    }

    public func completeLink(_ link: LinkCode) async throws -> [LinkedServer]? {
        nil
    }

    public func signIn(to server: LinkedServer) async throws {
        throw Failure("\(kind.label) signs in with a username and password.")
    }

    public func views() async throws -> [Item] {
        try await page(userPath("/Views", jellyfin: "/UserViews")).items
    }

    /// The versions come along so that a card can say which picture quality it resumes.
    public func resume() async throws -> [Item] {
        try await page(
            userPath("/Items/Resume", jellyfin: "/UserItems/Resume"),
            ["MediaTypes": "Video", "Recursive": "true", "Limit": "\(rowLimit)", "Fields": "Overview,MediaSources,MediaStreams"]
        ).items
    }

    public func nextUp() async throws -> [Item] {
        try await page("/Shows/NextUp", ["Limit": "\(rowLimit)"]).items
    }

    public func nextUpIn(seriesId: String) async throws -> Item? {
        try await page("/Shows/NextUp", ["SeriesId": seriesId, "Limit": "1"]).items.first
    }

    public func latest() async throws -> [Item] {
        try await page(userPath("/Items/Latest", jellyfin: "/Items/Latest"), ["Limit": "\(rowLimit)"]).items
    }

    public func browse(_ query: BrowseQuery, startIndex: Int, limit: Int) async throws -> ItemsPage {
        var parameters = browseParameters(query)
        parameters["StartIndex"] = "\(startIndex)"
        parameters["Limit"] = "\(limit)"
        return try await page(itemsPath, parameters)
    }

    public func recommendations() async throws -> [Shelf] {
        embyShelves(try await get("/Movies/Recommendations", ["CategoryLimit": "\(shelfLimit)", "ItemLimit": "\(rowLimit)"]))
    }

    public func similar(itemId: String) async throws -> [Item] {
        try await page("/Items/\(itemId)/Similar", ["Limit": "\(rowLimit)"]).items
    }

    public func genres(parentId: String?) async throws -> [String] {
        var parameters: [String: String] = [:]
        parameters["ParentId"] = parentId
        return try await page("/Genres", parameters).items.map { $0.name }
    }

    public func item(id: String) async throws -> Item {
        Item(emby: try await get("\(itemsPath)/\(id)"))
    }

    public func seasons(seriesId: String) async throws -> [Item] {
        try await page("/Shows/\(seriesId)/Seasons").items
    }

    public func episodes(seriesId: String, seasonId: String) async throws -> [Item] {
        // The fields are asked for by name so that each episode's line can show when it aired and how it scored.
        try await page("/Shows/\(seriesId)/Episodes", ["SeasonId": seasonId, "Fields": "Overview,PremiereDate,CommunityRating"]).items
    }

    public func nextEpisode(after episode: Item) async throws -> Item? {
        guard let seriesId = episode.ownSeriesId else { return nil }
        let nearby = try await page("/Shows/\(seriesId)/Episodes", ["AdjacentTo": episode.id]).items
        return nextAfter(nearby, currentId: episode.id)
    }

    public func tracks(albumId: String) async throws -> [Item] {
        try await page(
            itemsPath,
            ["ParentId": albumId, "IncludeItemTypes": "Audio", "SortBy": "ParentIndexNumber,IndexNumber"]
        ).items
    }

    public func setPlayed(id: String, played: Bool) async throws {
        try await toggle(userPath("/PlayedItems/\(id)", jellyfin: "/UserPlayedItems/\(id)"), on: played)
    }

    public func setFavorite(id: String, favorite: Bool) async throws {
        try await toggle(userPath("/FavoriteItems/\(id)", jellyfin: "/UserFavoriteItems/\(id)"), on: favorite)
    }

    public func posterUrl(_ item: Item) -> String {
        primaryUrl(item.ownSeriesId ?? item.id, maxHeight: posterHeightPx)
    }

    /// Tracks rarely have a picture of their own, so they borrow their album's.
    public func squareUrl(_ item: Item) -> String {
        primaryUrl(item.albumId ?? item.id, maxHeight: squareHeightPx)
    }

    /// An episode's own still, or the backdrop for anything else.
    public func wideUrl(_ item: Item) -> String {
        item.isEpisode ? primaryUrl(item.id, maxHeight: wideHeightPx) : backdropUrl(item)
    }

    /// Episodes and seasons borrow their show's backdrop.
    public func backdropUrl(_ item: Item) -> String {
        let own = item.backdropImageTags.isEmpty ? nil : item.id
        let owner = own ?? item.parentBackdropItemId ?? item.seriesId ?? item.id
        return "\(session.serverUrl)/Items/\(owner)/Images/Backdrop?maxWidth=\(backdropWidthPx)&quality=80"
    }

    private func primaryUrl(_ itemId: String, maxHeight: Int) -> String {
        "\(session.serverUrl)/Items/\(itemId)/Images/Primary?maxHeight=\(maxHeight)&quality=90"
    }

    /// Emby scopes these paths under the user. Jellyfin 10.9 and later take the user as a parameter instead.
    func userPath(_ emby: String, jellyfin: String) -> String {
        isJellyfin ? jellyfin : "/Users/\(session.userId)\(emby)"
    }

    var itemsPath: String {
        userPath("/Items", jellyfin: "/Items")
    }

    func page(_ path: String, _ query: [String: String] = [:]) async throws -> ItemsPage {
        var parameters = ["Fields": "Overview", "EnableImageTypes": "Primary,Backdrop"]
        parameters.merge(query) { _, given in given }
        return ItemsPage(emby: try await get(path, parameters))
    }

    func get(_ path: String, _ query: [String: String] = [:]) async throws -> JSON {
        try await http.send(signed(HTTPRequest(url: session.serverUrl + path, query: query))).json
    }

    func post(_ path: String, query: [String: String] = [:], body: [String: Any]? = nil) async throws -> JSON {
        var request = HTTPRequest(method: "POST", url: session.serverUrl + path, query: query)
        if let body {
            request.headers["Content-Type"] = "application/json"
            request.body = jsonData(body)
        }
        return try await http.send(signed(request)).json
    }

    private func toggle(_ path: String, on: Bool) async throws {
        _ = try await http.send(signed(HTTPRequest(method: on ? "POST" : "DELETE", url: session.serverUrl + path)))
    }

    /// Every signed-in request: who is asking, and the user the answer is for.
    func signed(_ request: HTTPRequest) -> HTTPRequest {
        var signed = request
        signed.query["UserId"] = session.userId
        if isJellyfin {
            signed.headers["Authorization"] = identity(token: session.token)
        } else {
            signed.headers["X-Emby-Authorization"] = identity(token: "")
            signed.headers["X-Emby-Token"] = session.token
        }
        return signed
    }

    /// The line that names this app and device. Jellyfin also carries the token in it.
    func identity(token: String, of found: ServerKind? = nil) -> String {
        let scheme = (found ?? kind) == .jellyfin ? "MediaBrowser" : "Emby"
        let base = "\(scheme) Client=\"\(clientName)\", Device=\"\(deviceName)\", DeviceId=\"\(session.deviceId)\", Version=\"\(clientVersion)\""
        return token.isEmpty ? base : "\(base), Token=\"\(token)\""
    }
}
