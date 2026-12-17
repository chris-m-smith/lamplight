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
    /// How each guide did, for the guide screen.
    public var guides: [GuideReport]

    public init(channels: [PlaylistChannel] = [], programs: [Item] = [], guides: [GuideReport] = []) {
        self.channels = channels
        self.programs = programs
        self.guides = guides
    }
}

/// What came of reading one guide file: the programmes kept, and enough about the rest to say why there are few or none.
public struct GuideRead: Equatable {
    public var entries: [GuideEntry]
    /// How many channels the guide has programmes for.
    public var channels: Int
    /// How many of those are channels of the playlist.
    public var matched: Int
    /// Why reading stopped early, when it did.
    public var problem: String?
    /// The guide channel found under each name a playlist channel goes by. See `nameKey` and `baseKey`.
    public var aliases: [String: String]
    /// For each name in `aliases`, how many hours after the main feed its guide channel runs. See `feedHours`.
    public var feedHours: [String: Int]

    public init(
        entries: [GuideEntry] = [],
        channels: Int = 0,
        matched: Int = 0,
        problem: String? = nil,
        aliases: [String: String] = [:],
        feedHours: [String: Int] = [:]
    ) {
        self.entries = entries
        self.channels = channels
        self.matched = matched
        self.problem = problem
        self.aliases = aliases
        self.feedHours = feedHours
    }
}

/// One guide a playlist was given, and what came of reading it. An empty address stands for a playlist with no guide at all.
public struct GuideReport: Equatable {
    public var playlist: String
    public var address: String
    public var read: GuideRead

    public init(playlist: String, address: String, read: GuideRead = GuideRead()) {
        self.playlist = playlist
        self.address = address
        self.read = read
    }
}

/// One line that says how a guide did, for the guide screen. It tells apart the ways a guide comes
/// up empty: no address, an address that does not answer, a guide for other channels, and a guide
/// with nothing scheduled now.
public func guideSummary(_ report: GuideReport) -> String {
    let read = report.read
    let guide = "The guide from \(hostOf(report.address))"
    if report.address.trimmingCharacters(in: .whitespaces).isEmpty {
        return "\(report.playlist) has no guide address. Add one under Live TV playlists."
    }
    if read.channels == 0 {
        return read.problem.map { "\(guide) could not be read. \($0)" } ?? "\(guide) holds no programmes."
    }
    let stopped = read.problem.map { " Reading stopped early: \($0)" } ?? ""
    if read.matched == 0 {
        return "\(guide) covers \(read.channels) channels, and none of them are in \(report.playlist).\(stopped)"
    }
    if read.entries.isEmpty {
        return "\(guide) knows \(read.matched) of the channels in \(report.playlist), with nothing listed for the coming hours. It may be out of date.\(stopped)"
    }
    return "\(guide) has programs for \(read.matched) of the channels in \(report.playlist).\(stopped)"
}

private let bracketed = try! NSRegularExpression(pattern: #"\([^)]*\)|\[[^\]]*\]"#)
private let plusHours = try! NSRegularExpression(pattern: #"\+(\d)(?!\d)"#)
private let nameKeyPrefix = "name:"
private let baseKeyPrefix = "base:"
// Only feeds whose schedule is known from another feed's are here. A Mountain or Central feed keeps
// no fixed distance from East, so it is not matched to one.
private let feedWords: Set<String> = ["hd", "sd", "fhd", "uhd", "4k", "east", "west", "pacific", "feed"]
private let lateFeeds: Set<String> = ["west", "pacific"]
private let westHours = 3
private let hourSeconds = 3600

private func replacing(_ pattern: NSRegularExpression, in text: String, with filler: String) -> String {
    pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: filler)
}

private func lettersAndDigits(_ text: String) -> String {
    text.lowercased().filter { $0.isLetter || $0.isNumber }
}

private func keyed(_ prefix: String, _ text: String) -> String? {
    text.isEmpty ? nil : prefix + text
}

/// A guide id as it is compared. Playlists and guides write the same channel's id in different
/// ways: in different case, with or without dots between the words, as in "ABCNews.us" and
/// "ABC.News.us", and with the feed added after an at sign, as in "News.us@East". Only the letters
/// and digits before any at sign are compared.
public func guideKey(_ id: String?) -> String? {
    let main = (id ?? "").split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
    return keyed("", lettersAndDigits(String(main)))
}

/// A channel's name as it is compared, for a channel the guide knows under another id. Notes in
/// brackets, such as "(720p)", and everything but letters and digits are set aside.
public func nameKey(_ name: String?) -> String? {
    keyed(nameKeyPrefix, lettersAndDigits(replacing(bracketed, in: name ?? "", with: "")))
}

private func wordsOf(_ name: String?) -> [String] {
    let plain = replacing(plusHours, in: replacing(bracketed, in: name ?? "", with: " "), with: " ")
    return plain.lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map { String($0) }
}

/// A channel's name without the words at its end that say which feed it is, such as East, HD or +1.
/// The feeds of one channel share this, so a feed the guide does not list can take the schedule of
/// one it does, moved by the hours between them. See `feedHours`.
public func baseKey(_ name: String?) -> String? {
    let kept = Array(wordsOf(name).reversed().drop(while: { feedWords.contains($0) }).reversed())
    return keyed(baseKeyPrefix, kept.joined())
}

/// How many hours after the main feed a channel shows the same schedule, going by its name. A West
/// or Pacific feed runs three hours after East, and a "+1" channel one hour after its parent.
public func feedHours(_ name: String?) -> Int {
    let plain = replacing(bracketed, in: name ?? "", with: " ")
    var hours = 0
    if let match = plusHours.firstMatch(in: plain, range: NSRange(plain.startIndex..., in: plain)), let digit = Range(match.range(at: 1), in: plain) {
        hours = Int(plain[digit]) ?? 0
    }
    let ending = wordsOf(name).reversed().prefix(while: { feedWords.contains($0) })
    if ending.first(where: { lateFeeds.contains($0) }) != nil {
        hours += westHours
    }
    return hours
}

/// Everything the channels can be found under in a guide: their ids, their names, and their names without the feed.
public func guideKeys(_ channels: [PlaylistChannel]) -> Set<String> {
    Set(channels.flatMap { [guideKey($0.guideId), nameKey($0.name), baseKey($0.name)].compactMap { $0 } })
}

/// Which guide channel each channel name stands for, and for a name without its feed, how many hours
/// after the main feed that guide channel runs.
public struct GuideNames: Equatable {
    public var aliases: [String: String]
    public var feedHours: [String: Int]

    public init(aliases: [String: String] = [:], feedHours: [String: Int] = [:]) {
        self.aliases = aliases
        self.feedHours = feedHours
    }
}

private func firstOfEach<Value>(_ maps: [[String: Value]]) -> [String: Value] {
    var merged: [String: Value] = [:]
    for map in maps {
        merged.merge(map) { first, _ in first }
    }
    return merged
}

/// The names found in several guides, as one list. The first guide to give a name keeps it.
public func mergedNames(_ reads: [GuideRead]) -> GuideNames {
    GuideNames(aliases: firstOfEach(reads.map { $0.aliases }), feedHours: firstOfEach(reads.map { $0.feedHours }))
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
/// `wanted` holds the keys from `guideKeys`. A guide channel is matched by its id, or else by a name
/// the guide gives it.
public func parseXmltv(_ data: Data, wanted: Set<String>, from: Date, to: Date) -> [GuideEntry] {
    readXmltv(data, wanted: wanted, from: from, to: to).entries
}

/// Reads a guide as `parseXmltv` does, and keeps what was read when the file turns out to be damaged
/// or cut short. Large guides from the web often are, and the part before the damage is still good.
public func readXmltv(_ data: Data, wanted: Set<String>, from: Date, to: Date) -> GuideRead {
    let reader = GuideReader(wanted: wanted, from: from, to: to)
    let parser = XMLParser(data: data)
    parser.shouldResolveExternalEntities = false
    parser.delegate = reader
    var problem: String?
    if !parser.parse() {
        problem = "The file is damaged part way through."
    }
    return GuideRead(
        entries: reader.entries,
        channels: reader.seen.count,
        matched: reader.matched.count,
        problem: problem,
        aliases: reader.aliases,
        feedHours: reader.hoursBehind
    )
}

private final class GuideReader: NSObject, XMLParserDelegate {
    var entries: [GuideEntry] = []
    /// Every channel the guide has programmes for, and the ones among them that the playlist has.
    var seen = Set<String>()
    var matched = Set<String>()
    /// The first guide channel found under each name the playlist's channels go by.
    var aliases: [String: String] = [:]
    var hoursBehind: [String: Int] = [:]
    private var wantedByName = Set<String>()
    private var channel: String?
    private let wanted: Set<String>
    private let from: Date
    private let to: Date
    private var current: GuideEntry?
    private var reading = false
    private var text = ""

    init(wanted: Set<String>, from: Date, to: Date) {
        self.wanted = wanted
        self.from = from
        self.to = to
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch name {
        case "channel":
            channel = guideKey(attributes["id"])
        case "display-name":
            read(channel != nil)
        case "programme":
            current = entry(attributes)
        case "title":
            // Only the first title of a programme is kept.
            read(current?.title.isEmpty == true)
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if reading {
            text += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "display-name":
            named()
        case "channel":
            channel = nil
        case "title":
            titled()
        case "programme":
            entries += [current].compactMap { $0 }
            current = nil
        default:
            break
        }
    }

    private func read(_ wantedNow: Bool) {
        reading = wantedNow
        text = ""
    }

    /// A guide channel can carry several names. Each one a playlist channel goes by, whole or without
    /// its feed, points at this guide channel unless an earlier guide channel already took that name.
    private func named() {
        let id = reading ? channel : nil
        reading = false
        guard let id else { return }
        for key in [nameKey(text), baseKey(text)].compactMap({ $0 }) where wanted.contains(key) && aliases[key] == nil {
            aliases[key] = id
            wantedByName.insert(id)
            hoursBehind[key] = feedHours(text)
        }
    }

    private func titled() {
        if reading {
            current?.title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        reading = false
    }

    private func keyFor(_ id: String?) -> String? {
        guard let key = guideKey(id) else { return nil }
        seen.insert(key)
        guard wanted.contains(key) || wantedByName.contains(key) else { return nil }
        matched.insert(key)
        return key
    }

    private func entry(_ attributes: [String: String]) -> GuideEntry? {
        guard let channel = keyFor(attributes["channel"]) else { return nil }
        guard let start = parseXmltvTime(attributes["start"]), let end = parseXmltvTime(attributes["stop"]) else { return nil }
        return end > from && start < to ? GuideEntry(channel: channel, start: start, end: end) : nil
    }
}

/// Gives every channel an id of its own and turns the guide into programs the guide screen can lay
/// out. `names` says which guide channel each channel name stands for.
public func playlistData(_ channels: [PlaylistChannel], guide: [GuideEntry], names: GuideNames = GuideNames()) -> PlaylistData {
    let numbered = channels.enumerated().map { entry -> PlaylistChannel in
        var channel = entry.element
        channel.id = "\(playlistIdPrefix)\(entry.offset)"
        return channel
    }
    // Two guides can both cover a channel. The first one read wins.
    var seen = Set<String>()
    let once = guide.filter { seen.insert("\($0.channel)@\($0.start.timeIntervalSince1970)").inserted }
    let byKey = Dictionary(grouping: once) { $0.channel }
    let programs = numbered.flatMap { channel in
        entriesFor(channel, byKey, names).map { program(for: channel, $0) }
    }
    return PlaylistData(channels: numbered, programs: programs)
}

/// A channel's guide is the one under its id. A channel whose id finds nothing takes the guide
/// channel of the same name, and failing that the schedule of another feed of the same channel.
private func entriesFor(_ channel: PlaylistChannel, _ byKey: [String: [GuideEntry]], _ names: GuideNames) -> [GuideEntry] {
    if let byId = guideKey(channel.guideId).flatMap({ byKey[$0] }) {
        return byId
    }
    if let byName = nameKey(channel.name).flatMap({ names.aliases[$0] }).flatMap({ byKey[$0] }) {
        return byName
    }
    return fromOtherFeed(channel, byKey, names)
}

/// Another feed's schedule, moved to when this feed shows it. A West feed given the East schedule
/// shows each program three hours later, and an East feed given the West schedule three hours earlier.
private func fromOtherFeed(_ channel: PlaylistChannel, _ byKey: [String: [GuideEntry]], _ names: GuideNames) -> [GuideEntry] {
    guard let key = baseKey(channel.name), let listed = names.aliases[key].flatMap({ byKey[$0] }) else { return [] }
    let later = Double((feedHours(channel.name) - (names.feedHours[key] ?? 0)) * hourSeconds)
    return listed.map {
        GuideEntry(channel: $0.channel, start: $0.start.addingTimeInterval(later), end: $0.end.addingTimeInterval(later), title: $0.title)
    }
}

private func program(for channel: PlaylistChannel, _ entry: GuideEntry) -> Item {
    Item(id: "\(channel.id)-\(Int(entry.start.timeIntervalSince1970))", name: entry.title, type: "Program").with {
        $0.channelId = channel.id
        $0.startDate = instantText(entry.start)
        $0.endDate = instantText(entry.end)
    }
}

/// Why a playlist or guide address could not be read. An address that answers with an error is
/// reported as that, not as a server that cannot be reached.
func addressProblem(_ error: Error) -> String {
    if let refused = error as? HTTPStatusError {
        return "The address answered with error \(refused.status)."
    }
    return friendlyMessage(error)
}

/// Reads each of a playlist's guides and says how each did. A guide that fails to load costs the
/// guide, not the channels, and the failure is kept so the guide screen can say what happened. A
/// playlist with no guide gets one report with an empty address.
func guideReports(playlist: String, addresses: [String], read: (String) async throws -> GuideRead) async -> [GuideReport] {
    var reports: [GuideReport] = []
    for address in addresses {
        do {
            reports.append(GuideReport(playlist: playlist, address: address, read: try await read(address)))
        } catch {
            reports.append(GuideReport(playlist: playlist, address: address, read: GuideRead(problem: addressProblem(error))))
        }
    }
    if reports.isEmpty {
        reports.append(GuideReport(playlist: playlist, address: ""))
    }
    return reports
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
        var reports: [GuideReport] = []
        for playlist in playlists {
            let file = try await fetchPlaylist(playlist.playlistUrl)
            channels += file.channels
            reports += await guideReports(playlist: playlist.name, addresses: guideAddresses(entered: playlist.guideUrl, own: file.guideUrls)) { address in
                try await self.readGuide(address, channels: file.channels)
            }
        }
        let reads = reports.map { $0.read }
        var data = playlistData(channels, guide: reads.flatMap { $0.entries }, names: mergedNames(reads))
        data.guides = reports
        return data
    }

    /// Reads the part of a guide that covers the channels from four hours ago to twelve hours ahead,
    /// keeping what was read if the file gives out.
    private func readGuide(_ url: String, channels: [PlaylistChannel]) async throws -> GuideRead {
        let moment = now()
        return readXmltv(
            unzipped(try await open(url)),
            wanted: guideKeys(channels),
            from: moment.addingTimeInterval(-guideBehindSeconds),
            to: moment.addingTimeInterval(guideAheadSeconds)
        )
    }

    private func open(_ url: String) async throws -> Data {
        let address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await http.send(HTTPRequest(url: address, headers: ["User-Agent": clientName], timeout: readTimeoutSeconds)).body
    }
}

private let freshSeconds = 3.0 * 3600
// Far enough back that a feed shown some hours later than the one the guide lists still has its current program.
private let guideBehindSeconds = 4.0 * 3600
private let guideAheadSeconds = 12.0 * 3600
private let readTimeoutSeconds = 30.0

/// Unpacks raw deflate data, which is what a gzip file holds between its header and its trailer.
func inflated(_ data: Data) -> Data? {
    try? (data as NSData).decompressed(using: .zlib) as Data
}
