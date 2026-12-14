import Foundation

// Live TV from a playlist, with no media server involved. A playlist is an M3U file of channels,
// optionally with an XMLTV file that says what is on. A build can leave this out. See Features.

public let playlistIdPrefix = "iptv-"
private let timeDigits = 14
private let optionLine = "#EXTVLCOPT:"
private let optionHeaders = ["http-user-agent": "User-Agent", "http-referrer": "Referer"]
private let pageSites: Set<String> = ["youtube.com", "youtu.be", "twitch.tv"]
private let mostOwnGuides = 3

public struct Playlist: Codable, Equatable, Hashable {
    public var name: String
    public var playlistUrl: String
    public var guideUrl: String

    public init(name: String, playlistUrl: String, guideUrl: String = "") {
        self.name = name
        self.playlistUrl = playlistUrl
        self.guideUrl = guideUrl
    }
}

public extension Session {
    /// Live TV playlists. They belong to the device, not to a profile, so they stay through sign-in and sign-out.
    var playlists: [Playlist] {
        get {
            let saved: [Playlist]? = decoded("playlists")
            return saved ?? []
        }
        set { save("playlists", encoded(newValue)) }
    }
}

public struct PlaylistChannel: Equatable {
    public var name: String
    public var url: String
    public var logo: String?
    public var group: String?
    public var guideId: String?
    public var id: String
    /// Headers the channel's address asks for, such as a player name.
    public var headers: [String: String]

    public init(name: String, url: String = "", logo: String? = nil, group: String? = nil, guideId: String? = nil, id: String = "", headers: [String: String] = [:]) {
        self.name = name
        self.url = url
        self.logo = logo
        self.group = group
        self.guideId = guideId
        self.id = id
        self.headers = headers
    }

    public func toItem() -> Item {
        Item(id: id, name: name, type: "TvChannel")
    }
}

public struct GuideEntry: Equatable {
    public var channel: String
    public var start: Date
    public var end: Date
    public var title: String

    public init(channel: String, start: Date, end: Date, title: String = "") {
        self.channel = channel
        self.start = start
        self.end = end
        self.title = title
    }
}

/// What a playlist file holds: its channels, and the guide addresses its first line names.
public struct PlaylistFile: Equatable {
    public var channels: [PlaylistChannel]
    public var guideUrls: [String]
}

public struct PlaylistData: Equatable {
    public var channels: [PlaylistChannel]
    public var programs: [Item]

    public init(channels: [PlaylistChannel] = [], programs: [Item] = []) {
        self.channels = channels
        self.programs = programs
    }
}

/// Reads an M3U playlist. A channel is an #EXTINF line followed by its address. The first line can
/// name guide addresses, and an #EXTVLCOPT line can name a header the channel's address asks for.
public func readPlaylist(_ text: String) -> PlaylistFile {
    var file = PlaylistFile(channels: [], guideUrls: [])
    var pending: PlaylistChannel?
    for raw in text.split(whereSeparator: { $0.isNewline }) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("#EXTM3U") {
            file.guideUrls = guidesNamedIn(line)
        } else if line.hasPrefix("#EXTINF") {
            pending = channelFrom(line)
        } else if line.hasPrefix(optionLine) {
            pending = pending.map { withOption($0, String(line.dropFirst(optionLine.count))) }
        } else if !line.isEmpty && !line.hasPrefix("#") {
            file.channels += [pending.flatMap { placed($0, at: line) }].compactMap { $0 }
            pending = nil
        }
    }
    return file
}

/// Every name="value" pair on a line.
func attributes(_ line: String) -> [String: String] {
    var found: [String: String] = [:]
    let parts = line.components(separatedBy: "\"")
    var index = 0
    while index + 1 < parts.count {
        let before = parts[index]
        if before.hasSuffix("=") {
            let name = before.dropLast().split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }).last
            found[String(name ?? "")] = parts[index + 1]
        }
        index += 2
    }
    return found
}

private func separated(_ text: String) -> [String] {
    text.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map { String($0) }
}

private func guidesNamedIn(_ firstLine: String) -> [String] {
    let named = attributes(firstLine)
    return separated(named["x-tvg-url"] ?? named["url-tvg"] ?? "")
}

private func withOption(_ channel: PlaylistChannel, _ option: String) -> PlaylistChannel {
    let parts = option.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2, let header = optionHeaders[parts[0].trimmingCharacters(in: .whitespaces)] else { return channel }
    var changed = channel
    changed.headers[header] = parts[1].trimmingCharacters(in: .whitespaces)
    return changed
}

/// The channel at its address, or nil when the address is not one a player can open. Headers can
/// follow the address after a bar, as in http://host/stream|User-Agent=Name.
private func placed(_ channel: PlaylistChannel, at line: String) -> PlaylistChannel? {
    let parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
    let address = String(parts.first ?? "")
    guard isStream(address) else { return nil }
    var changed = channel
    changed.url = address
    for pair in (parts.count > 1 ? String(parts[1]) : "").split(separator: "&") {
        let sides = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        if sides.count == 2 {
            changed.headers[String(sides[0])] = String(sides[1])
        }
    }
    return changed
}

/// Playlists also list web pages, such as a channel's page on a video site, which no player can open.
public func isStream(_ address: String) -> Bool {
    let site = hostOf(address).split(separator: ".").suffix(2).joined(separator: ".")
    return (address.hasPrefix("http://") || address.hasPrefix("https://")) && !pageSites.contains(site)
}

/// The guides to read for a playlist: the ones entered for it, otherwise the ones the playlist names
/// itself. A playlist that names a long list of guides gets none, because reading them all takes minutes.
public func guideAddresses(entered: String, own: [String]) -> [String] {
    let typed = separated(entered)
    if !typed.isEmpty { return typed }
    return own.count <= mostOwnGuides ? own : []
}

/// What to tell someone adding a playlist about its guide, before it is added. Empty when there is nothing to say.
public func guideNote(entered: String, own: [String]) -> String {
    if separated(entered).isEmpty && own.count > mostOwnGuides {
        return "This playlist names \(own.count) guides, which is too many to load. "
            + "Enter the guide addresses you want, or tap Add playlist again to add it with no guide."
    }
    return ""
}

/// The name is whatever follows the comma after the last quoted attribute.
private func channelFrom(_ line: String) -> PlaylistChannel {
    let named = attributes(line)
    let afterQuotes = line.components(separatedBy: "\"").last ?? ""
    let afterComma = afterQuotes.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
    let name = (afterComma.count > 1 ? String(afterComma[1]) : afterQuotes).trimmingCharacters(in: .whitespaces)
    return PlaylistChannel(
        name: name.isEmpty ? named["tvg-name"] ?? "" : name,
        logo: nonEmpty(named["tvg-logo"]),
        group: nonEmpty(named["group-title"]),
        guideId: nonEmpty(named["tvg-id"])
    )
}

private func nonEmpty(_ text: String?) -> String? {
    text == "" ? nil : text
}

/// XMLTV writes times as 20261210190000 +0100. A time with no offset is taken as UTC.
public func parseXmltvTime(_ text: String?) -> Date? {
    let trimmed = (text ?? "").trimmingCharacters(in: .whitespaces)
    let offset = trimmed.dropFirst(timeDigits).trimmingCharacters(in: .whitespaces)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyyMMddHHmmss Z"
    return formatter.date(from: "\(trimmed.prefix(timeDigits)) \(offset.isEmpty ? "+0000" : offset)")
}

/// Reads the programmes for the wanted channels that fall inside the window out of an XMLTV guide.
public func parseXmltv(_ data: Data, wanted: Set<String>, from: Date, to: Date) -> [GuideEntry] {
    let reader = GuideReader(wanted: wanted, from: from, to: to)
    let parser = XMLParser(data: data)
    parser.shouldResolveExternalEntities = false
    parser.delegate = reader
    parser.parse()
    return reader.entries
}

private final class GuideReader: NSObject, XMLParserDelegate {
    var entries: [GuideEntry] = []
    private let wanted: Set<String>
    private let from: Date
    private let to: Date
    private var current: GuideEntry?
    private var inTitle = false
    private var title = ""

    init(wanted: Set<String>, from: Date, to: Date) {
        self.wanted = wanted
        self.from = from
        self.to = to
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if name == "programme" {
            current = entry(attributes)
        } else if name == "title" {
            // Only the first title of a programme is kept.
            inTitle = current?.title.isEmpty == true
            title = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTitle {
            title += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "title" {
            if inTitle {
                current?.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            inTitle = false
        } else if name == "programme" {
            entries += [current].compactMap { $0 }
            current = nil
        }
    }

    private func entry(_ attributes: [String: String]) -> GuideEntry? {
        guard let channel = attributes["channel"], wanted.contains(channel) else { return nil }
        guard let start = parseXmltvTime(attributes["start"]), let end = parseXmltvTime(attributes["stop"]) else { return nil }
        return end > from && start < to ? GuideEntry(channel: channel, start: start, end: end) : nil
    }
}

/// Gives every channel an id of its own and turns the guide into programs the guide screen can lay out.
public func playlistData(_ channels: [PlaylistChannel], guide: [GuideEntry]) -> PlaylistData {
    let numbered = channels.enumerated().map { entry -> PlaylistChannel in
        var channel = entry.element
        channel.id = "\(playlistIdPrefix)\(entry.offset)"
        return channel
    }
    // Two guides can both cover a channel. The first one read wins.
    var seen = Set<String>()
    let once = guide.filter { seen.insert("\($0.channel)@\($0.start.timeIntervalSince1970)").inserted }
    let programs = once.flatMap { entry in
        numbered.filter { $0.guideId == entry.channel }.map { program(for: $0, entry) }
    }
    return PlaylistData(channels: numbered, programs: programs)
}

private func program(for channel: PlaylistChannel, _ entry: GuideEntry) -> Item {
    Item(id: "\(channel.id)-\(Int(entry.start.timeIntervalSince1970))", name: entry.title, type: "Program").with {
        $0.channelId = channel.id
        $0.startDate = instantText(entry.start)
        $0.endDate = instantText(entry.end)
    }
}

private let gzipFirst: UInt8 = 0x1f
private let gzipSecond: UInt8 = 0x8b
private let gzipHeaderBytes = 10
private let gzipTrailerBytes = 8

/// Guide files are often gzipped whatever their name says, so the first two bytes decide.
public func isGzip(_ bytes: [UInt8]) -> Bool {
    bytes.count >= 2 && bytes[0] == gzipFirst && bytes[1] == gzipSecond
}

/// Where the packed data begins in a gzip file, after its header and whatever optional parts the
/// header says it has. Nil when the file is cut short.
func gzipBodyStart(_ bytes: [UInt8]) -> Int? {
    guard bytes.count >= gzipHeaderBytes else { return nil }
    let flags = bytes[3]
    var index = gzipHeaderBytes
    if flags & 4 != 0 {
        guard index + 2 <= bytes.count else { return nil }
        index += 2 + Int(bytes[index]) + Int(bytes[index + 1]) * 256
    }
    for flag in [UInt8(8), UInt8(16)] where flags & flag != 0 {
        guard let end = bytes[min(index, bytes.count)...].firstIndex(of: 0) else { return nil }
        index = end + 1
    }
    if flags & 2 != 0 {
        index += 2
    }
    return index <= bytes.count ? index : nil
}

/// The contents of a file that may be gzipped. A file that is not gzipped is returned as it is, and
/// one that cannot be unpacked comes back empty.
public func unzipped(_ data: Data) -> Data {
    let bytes = [UInt8](data.prefix(4096))
    guard isGzip(bytes) else { return data }
    guard let start = gzipBodyStart(bytes), data.count >= start + gzipTrailerBytes else { return Data() }
    let body = data.subdata(in: start..<(data.count - gzipTrailerBytes))
    return inflated(body) ?? Data()
}

/// Loads the saved playlists and keeps the result for a few hours.
public final class PlaylistClient {
    private let session: Session
    private let http: HTTPTransport
    private let enabled: Bool
    private let now: () -> Date
    private var loaded: PlaylistData?
    private var loadedAt = Date.distantPast
    private var loadedFrom: [Playlist] = []
    private let lock = NSLock()

    public init(session: Session, http: HTTPTransport, enabled: Bool, now: @escaping () -> Date = { Date() }) {
        self.session = session
        self.http = http
        self.enabled = enabled
        self.now = now
    }

    public var hasPlaylists: Bool {
        enabled && !session.playlists.isEmpty
    }

    public func forget() {
        remember(nil, from: [])
    }

    public func load() async throws -> PlaylistData {
        let playlists = enabled ? session.playlists : []
        if let fresh = kept(for: playlists) { return fresh }
        let data = try await fetchAll(playlists)
        remember(data, from: playlists)
        return data
    }

    /// What the player needs for a playlist channel, or nil when the id belongs to a media server.
    public func stream(id: String) async throws -> (Item, StreamPlan)? {
        guard id.hasPrefix(playlistIdPrefix) else { return nil }
        guard let channel = try await load().channels.first(where: { $0.id == id }) else { return nil }
        return (channel.toItem(), localPlan(id: id, url: channel.url, headers: channel.headers))
    }

    /// Reads the playlist at an address. Used when adding a playlist too, to check the address works.
    public func fetchPlaylist(_ url: String) async throws -> PlaylistFile {
        readPlaylist(String(decoding: unzipped(try await open(url)), as: UTF8.self))
    }

    private func kept(for playlists: [Playlist]) -> PlaylistData? {
        lock.withLock {
            let fresh = playlists == loadedFrom && now().timeIntervalSince(loadedAt) < freshSeconds
            return fresh ? loaded : nil
        }
    }

    private func remember(_ data: PlaylistData?, from playlists: [Playlist]) {
        lock.withLock {
            loaded = data
            loadedAt = data == nil ? Date.distantPast : now()
            loadedFrom = playlists
        }
    }

    private func fetchAll(_ playlists: [Playlist]) async throws -> PlaylistData {
        var channels: [PlaylistChannel] = []
        var guide: [GuideEntry] = []
        for playlist in playlists {
            let file = try await fetchPlaylist(playlist.playlistUrl)
            channels += file.channels
            // A guide that fails to load costs the guide, not the channels.
            for address in guideAddresses(entered: playlist.guideUrl, own: file.guideUrls) {
                guide += await quietly { try await self.fetchGuide(address, channels: file.channels) } ?? []
            }
        }
        return playlistData(channels, guide: guide)
    }

    /// Reads the part of a guide that covers the channels from an hour ago to twelve hours ahead.
    private func fetchGuide(_ url: String, channels: [PlaylistChannel]) async throws -> [GuideEntry] {
        let wanted = Set(channels.compactMap { $0.guideId })
        let moment = now()
        return parseXmltv(unzipped(try await open(url)), wanted: wanted, from: moment.addingTimeInterval(-guideBehindSeconds), to: moment.addingTimeInterval(guideAheadSeconds))
    }

    private func open(_ url: String) async throws -> Data {
        let address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await http.send(HTTPRequest(url: address, headers: ["User-Agent": clientName], timeout: readTimeoutSeconds)).body
    }
}

private let freshSeconds = 3.0 * 3600
private let guideBehindSeconds = 3600.0
private let guideAheadSeconds = 12.0 * 3600
private let readTimeoutSeconds = 30.0

/// Unpacks raw deflate data, which is what a gzip file holds between its header and its trailer.
func inflated(_ data: Data) -> Data? {
    try? (data as NSData).decompressed(using: .zlib) as Data
}
