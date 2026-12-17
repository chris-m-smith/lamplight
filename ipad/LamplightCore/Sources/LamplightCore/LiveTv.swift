import Foundation

private let searchLimit = 20

public extension MediaServer {
    /// Finds a title from the requests server in the media library. The requests server remembers a
    /// library id for each title, but that id can be out of date and point at something else, so it is
    /// only trusted when the item it leads to is the same title. Otherwise the library is searched by name.
    func locate(_ wanted: Item, hintId: String?) async -> Item? {
        var hinted: Item?
        if let hintId {
            hinted = await quietly { try await self.item(id: hintId) }
        }
        if let hinted, sameTitle(hinted, wanted) { return hinted }
        let query = BrowseQuery(parentId: nil, term: wanted.name, filter: ItemFilter(types: [wanted.type]))
        let found = await quietly { try await self.browse(query, startIndex: 0, limit: searchLimit).items } ?? []
        if let match = found.first(where: { sameTitle($0, wanted) }) { return match }
        guard let hinted, sameRelease(hinted, wanted) else { return nil }
        return hinted
    }
}

/// Same kind of thing, same name once spelling details are set aside, and release years within one.
public func sameTitle(_ first: Item, _ second: Item) -> Bool {
    first.type == second.type && titleKey(first.name) == titleKey(second.name) && yearsAgree(first.productionYear, second.productionYear)
}

/// A weaker match for a title the two servers spell differently: same kind and exactly the same year.
func sameRelease(_ first: Item, _ second: Item) -> Bool {
    first.type == second.type && first.productionYear != nil && first.productionYear == second.productionYear
}

private func yearsAgree(_ first: Int?, _ second: Int?) -> Bool {
    guard let first, let second else { return true }
    return abs(first - second) <= 1
}

/// What narrows the channel list in Live TV. The default shows everything.
public struct ChannelFilter: Equatable {
    public var group: String?
    public var term: String
    public var favoritesOnly: Bool

    public init(group: String? = nil, term: String = "", favoritesOnly: Bool = false) {
        self.group = group
        self.term = term
        self.favoritesOnly = favoritesOnly
    }
}

/// The channels to list in Live TV: those in the chosen group whose name has every word typed, in
/// any order and any case, and that are starred when only favorites are wanted. Channels from a
/// media server have no group, so they only show while no group is chosen.
public func channelsMatching(
    _ channels: [Item],
    filter: ChannelFilter,
    groupOf: (String) -> String?,
    isFavorite: (String) -> Bool
) -> [Item] {
    let words = filter.term.lowercased().split(whereSeparator: { $0.isWhitespace }).map { String($0) }
    return channels.filter { channel in
        let name = channel.name.lowercased()
        let inGroup = filter.group == nil || groupOf(channel.id) == filter.group
        let starred = !filter.favoritesOnly || isFavorite(channel.id)
        return inGroup && starred && words.first { !name.contains($0) } == nil
    }
}

/// What a starred channel is remembered by. A playlist channel is known by its address, because its
/// id is only its place in the playlist and moves when the playlist changes.
public func favoriteKey(id: String, playlistAddress: String?) -> String {
    playlistAddress ?? id
}

/// Stars a channel, or takes the star off one that has it.
public func toggleFavorite(_ favorites: Set<String>, key: String) -> Set<String> {
    var changed = favorites
    if favorites.contains(key) {
        changed.remove(key)
    } else {
        changed.insert(key)
    }
    return changed
}

public extension Session {
    /// The group last chosen in Live TV, so a long channel list opens already narrowed down. Empty for all.
    var liveTvGroup: String {
        get { text("liveTvGroup") }
        set { save("liveTvGroup", newValue) }
    }

    /// Starred Live TV channels, by the key from `favoriteKey`. They belong to the device, like the playlists.
    var favoriteChannels: Set<String> {
        get { Set(lines("favoriteChannels")) }
        set { save("favoriteChannels", newValue.sorted().joined(separator: "\n")) }
    }

    var liveTvFavoritesOnly: Bool {
        get { text("liveTvFavoritesOnly") == "true" }
        set { save("liveTvFavoritesOnly", newValue ? "true" : "false") }
    }
}

/// One cell of a guide row. A nil program is a stretch with no guide data.
public struct GuideSlot: Equatable {
    public var program: Item?
    public var minutes: Int

    public init(program: Item?, minutes: Int) {
        self.program = program
        self.minutes = minutes
    }
}

/// Reads a moment as servers write it: 2026-01-01T10:00:00Z, with or without fractions of a second.
public func parseInstant(_ text: String?) -> Date? {
    guard let text, let mark = text.firstIndex(of: "T") else { return nil }
    let time = text[mark...]
    let zoneStart = time.firstIndex { $0 == "Z" || $0 == "+" || $0 == "-" } ?? time.endIndex
    let seconds = time[..<zoneStart].split(separator: ".", omittingEmptySubsequences: false).first ?? ""
    let zone = time[zoneStart...].isEmpty ? "Z" : String(time[zoneStart...])
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: "\(text[..<mark])\(seconds)\(zone)")
}

/// A moment as the app writes it for itself.
public func instantText(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.string(from: date)
}

private let halfHourSeconds = 1800.0

/// Where the guide window starts: the half hour that is under way. Programs start on the hour and
/// the half hour, so the one that is on now is shown from its start and not as a sliver.
public func guideWindowStart(_ now: Date) -> Date {
    Date(timeIntervalSince1970: (now.timeIntervalSince1970 / halfHourSeconds).rounded(.down) * halfHourSeconds)
}

/// A program placed in the guide window, in whole minutes from the window's start.
private struct Span {
    var program: Item
    var from: Int
    var to: Int
}

/// Lays a channel's programs out across the guide window, each where its times put it. A stretch
/// with no program gets an empty slot, wherever it falls, so a program is never drawn earlier than
/// it starts. Programs are taken in time order, one that overlaps the one before it starts where
/// that one ends, and the slots always add up to the full window so every row lines up.
public func guideSlots(_ programs: [Item], windowStart: Date, windowEnd: Date) -> [GuideSlot] {
    let total = minutesBetween(windowStart, windowEnd)
    var filled = 0
    var slots: [GuideSlot] = []
    let spans = programs.compactMap { span($0, windowStart: windowStart, total: total) }
    for span in spans.sorted(by: { $0.from < $1.from }) {
        let from = max(span.from, filled)
        if span.to > from {
            slots += gap(from - filled) + [GuideSlot(program: span.program, minutes: span.to - from)]
            filled = span.to
        }
    }
    return slots + gap(total - filled)
}

private func gap(_ minutes: Int) -> [GuideSlot] {
    minutes > 0 ? [GuideSlot(program: nil, minutes: minutes)] : []
}

private func span(_ program: Item, windowStart: Date, total: Int) -> Span? {
    guard let start = parseInstant(program.startDate), let end = parseInstant(program.endDate) else { return nil }
    return Span(program: program, from: minuteIn(windowStart, start, total: total), to: minuteIn(windowStart, end, total: total))
}

/// How many minutes into the window a moment is, held to the window's edges.
private func minuteIn(_ windowStart: Date, _ moment: Date, total: Int) -> Int {
    min(total, max(0, minutesBetween(windowStart, moment)))
}

private func minutesBetween(_ start: Date, _ end: Date) -> Int {
    Int((end.timeIntervalSince(start) / 60).rounded(.down))
}
