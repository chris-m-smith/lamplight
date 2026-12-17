import LamplightCore
import SwiftUI

// Six hours of guide are loaded. Two are on screen at a time, so short programs have room for their
// names, and the Earlier and Later buttons move through the rest an hour at a time.
private let guideHours = 6
private let shownHours = 2
private let hourSeconds = 3600.0
private let guideRefreshSeconds = 300
private let guideRowHeight: CGFloat = 84

private struct LiveTv {
    var channels: [Item] = []
    var programs: [String: [Item]] = [:]
    var recordings: [Item] = []
    var start = Date()
    var end = Date()
    /// Playlist channels by id, for their logos and groups. Server channels are not in here.
    var fromPlaylists: [String: PlaylistChannel] = [:]
    /// Set when the playlists could not be loaded. The server's channels still show.
    var playlistProblem: String?
    /// One line for each playlist guide, saying how it did.
    var guideNotes: [String] = []

    /// How many channels the guide has anything for.
    var covered: Int {
        channels.filter { !(programs[$0.id] ?? []).isEmpty }.count
    }

    var groups: [String] {
        Array(Set(fromPlaylists.values.compactMap { $0.group })).sorted()
    }

    func keyOf(_ id: String) -> String {
        favoriteKey(id: id, playlistAddress: fromPlaylists[id]?.url)
    }

    /// A remembered group that no playlist has any more is ignored.
    func matching(_ filter: ChannelFilter, favorites: Set<String>) -> [Item] {
        var checked = filter
        checked.group = groups.contains(filter.group ?? "") ? filter.group : nil
        return channelsMatching(channels, filter: checked, groupOf: { fromPlaylists[$0]?.group }, isFavorite: { favorites.contains(keyOf($0)) })
    }
}

/// Channels from the media server, when one is signed in, followed by channels from playlists.
/// A server with no guide or no recordings answers those calls with an error. The channel list still works.
@MainActor
private func loadLiveTv(_ model: AppModel) async -> LiveTv {
    let api = model.api
    let signedIn = model.session.isLoggedIn
    var tv = LiveTv()
    tv.start = guideWindowStart(Date())
    tv.end = tv.start.addingTimeInterval(Double(guideHours) * hourSeconds)
    let window = (instantText(tv.start), instantText(tv.end))
    async let channels = orNone(signedIn) { try await api.channels() }
    async let programs = orNone(signedIn) { try await api.programs(windowStart: window.0, windowEnd: window.1) }
    async let recordings = orNone(signedIn) { try await api.recordings() }
    var extra = PlaylistData()
    do {
        extra = try await model.playlists.load()
    } catch {
        tv.playlistProblem = "The playlists could not be loaded: \(friendlyMessage(error))"
    }
    tv.channels = await channels + extra.channels.map { $0.toItem() }
    for program in await programs + extra.programs {
        tv.programs[program.channelId ?? "", default: []].append(program)
    }
    tv.recordings = await recordings
    tv.guideNotes = extra.guides.map(guideSummary)
    for channel in extra.channels {
        tv.fromPlaylists[channel.id] = channel
    }
    return tv
}

/// Asks the server only when someone is signed in. A request that fails gives nothing.
private func orNone(_ signedIn: Bool, _ request: () async throws -> [Item]) async -> [Item] {
    guard signedIn else { return [] }
    return await quietly(request) ?? []
}

/// Recordings on top, then one guide row per channel covering the next few hours.
struct LiveTvScreen: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ChannelFilter()
    @State private var favorites: Set<String> = []
    /// How many hours past the start of the guide the part on screen begins.
    @State private var shift = 0
    @State private var turn = 0

    var body: some View {
        Loader(cacheKey: "livetv", id: "livetv/\(turn)", load: { await loadLiveTv(model) }) { tv in
            guide(tv, shown: tv.matching(filter, favorites: favorites))
        }
        // The guide is read again every few minutes while it is on screen, so it keeps up with the clock.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(guideRefreshSeconds))
                turn += 1
            }
        }
        .onAppear {
            let session = model.session
            filter = ChannelFilter(group: session.liveTvGroup.isEmpty ? nil : session.liveTvGroup, term: "", favoritesOnly: session.liveTvFavoritesOnly)
            favorites = session.favoriteChannels
        }
    }

    private func guide(_ tv: LiveTv, shown: [Item]) -> some View {
        let from = tv.start.addingTimeInterval(Double(shift) * hourSeconds)
        let to = from.addingTimeInterval(Double(shownHours) * hourSeconds)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                LiveTvBar(tv: tv, filter: filter, onChange: change)
                ItemRow(title: "Recordings", items: tv.recordings)
                ChannelSearch(term: filter.term, shown: shown.count, all: tv.channels.count) { term in
                    filter.term = term
                }
                GuideHeader(tv: tv, from: from, to: to, shift: $shift, noFavorites: filter.favoritesOnly && shown.isEmpty)
                ForEach(shown) { channel in
                    GuideRow(
                        channel: channel,
                        logo: tv.fromPlaylists[channel.id]?.logo,
                        slots: guideSlots(tv.programs[channel.id] ?? [], windowStart: from, windowEnd: to),
                        starred: favorites.contains(tv.keyOf(channel.id)),
                        onStar: { star(tv.keyOf(channel.id)) },
                        onPlay: { play(channel, among: shown) }
                    )
                }
            }
            .padding(.vertical, 16)
        }
    }

    /// The group and the favorites switch are remembered, so a long channel list opens already narrowed down.
    private func change(_ changed: ChannelFilter) {
        filter = changed
        model.session.liveTvGroup = changed.group ?? ""
        model.session.liveTvFavoritesOnly = changed.favoritesOnly
    }

    private func star(_ key: String) {
        favorites = toggleFavorite(favorites, key: key)
        model.session.favoriteChannels = favorites
    }

    /// The list as it stands now is what the player steps through while a channel plays.
    private func play(_ channel: Item, among shown: [Item]) {
        model.channelLineup = shown.map { $0.id }
        model.open(.player(PlayRequest(itemId: channel.id)))
    }
}

/// The group filter for playlist channels, and the ways to add channels or a media server.
private struct LiveTvBar: View {
    let tv: LiveTv
    let filter: ChannelFilter
    let onChange: (ChannelFilter) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    Text("Live TV")
                        .font(Lettering.title(30))
                        .foregroundStyle(Palette.paper)
                    ToggleChip(label: "Favorites only", selected: filter.favoritesOnly) { onChange(changed { $0.favoritesOnly.toggle() }) }
                    if !tv.groups.isEmpty {
                        PickerChip(label: "Group", current: tv.groups.contains(filter.group ?? "") ? filter.group : nil, defaultLabel: "All", options: tv.groups.map { ($0, $0) }) { group in
                            onChange(changed { $0.group = group })
                        }
                    }
                    if model.features.playlists {
                        Button("Playlists") { model.open(.playlists) }
                            .buttonStyle(PillButtonStyle())
                    }
                    if !model.session.isLoggedIn {
                        Button("Add a media server") { model.open(.login) }
                            .buttonStyle(PillButtonStyle())
                    }
                }
            }
            if let problem = tv.playlistProblem {
                note(problem)
            }
            if tv.channels.isEmpty {
                note("No channels yet.")
            }
        }
        .padding(.horizontal, Layout.edge)
    }

    private func changed(_ change: (inout ChannelFilter) -> Void) -> ChannelFilter {
        var copy = filter
        change(&copy)
        return copy
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Lettering.text(16))
            .foregroundStyle(Palette.mist)
    }
}

/// Narrows the channel list by name. A playlist can hold thousands of channels.
private struct ChannelSearch: View {
    let term: String
    let shown: Int
    let all: Int
    let onChange: (String) -> Void

    var body: some View {
        HStack(spacing: 12) {
            AppTextField(label: "Search channels", text: Binding(get: { term }, set: onChange))
                .frame(maxWidth: 420)
            if !term.isEmpty {
                Button("Clear") { onChange("") }
                    .buttonStyle(PillButtonStyle())
            }
            Text("\(shown) of \(all) channels")
                .font(Lettering.text(16))
                .foregroundStyle(Palette.mist)
        }
        .padding(.horizontal, Layout.edge)
    }
}

private func clockTime(_ date: Date) -> String {
    clockText(date, zone: .current, locale: .current)
}

private struct GuideHeader: View {
    let tv: LiveTv
    let from: Date
    let to: Date
    @Binding var shift: Int
    let noFavorites: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("Guide   \(clockTime(from)) to \(clockTime(to))")
                    .font(Lettering.strong(18))
                    .foregroundStyle(Palette.paper)
                Button("Earlier") { shift -= 1 }
                    .buttonStyle(PillButtonStyle())
                    .disabled(shift <= 0)
                Button("Later") { shift += 1 }
                    .buttonStyle(PillButtonStyle())
                    .disabled(shift >= guideHours - shownHours)
            }
            if noFavorites {
                note("No favorite channels here yet. Turn off Favorites only, then tap the star beside a channel.")
            }
            if tv.covered < tv.channels.count {
                note("The guide has programs for \(tv.covered) of \(tv.channels.count) channels.")
                ForEach(tv.guideNotes, id: \.self) { note($0) }
            }
        }
        .padding(.horizontal, Layout.edge)
        .padding(.vertical, 8)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Lettering.text(16))
            .foregroundStyle(Palette.mist)
    }
}

/// Every cell tunes the channel. Cell width is proportional to the program's share of the window.
private struct GuideRow: View {
    let channel: Item
    let logo: String?
    let slots: [GuideSlot]
    let starred: Bool
    let onStar: () -> Void
    let onPlay: () -> Void
    @Environment(AppModel.self) private var model

    private var total: Int {
        max(1, slots.reduce(0) { $0 + $1.minutes })
    }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onStar) {
                Image(systemName: starred ? "star.fill" : "star")
                    .foregroundStyle(starred ? Palette.lamp : Palette.mist)
                    .frame(width: 56, height: guideRowHeight)
                    .background(Palette.slate, in: RoundedRectangle(cornerRadius: Layout.corner))
            }
            .accessibilityLabel(starred ? "Remove from favorites" : "Add to favorites")
            Button(action: onPlay) {
                HStack(spacing: 10) {
                    Artwork(url: logo ?? model.api.squareUrl(channel))
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    Text([channel.channelNumber, channel.name].compactMap { $0 }.joined(separator: "  "))
                        .font(Lettering.strong(15))
                        .foregroundStyle(Palette.paper)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(8)
                .frame(width: 200, height: guideRowHeight)
                .background(Palette.slate, in: RoundedRectangle(cornerRadius: Layout.corner))
            }
            GeometryReader { space in
                HStack(spacing: 6) {
                    ForEach(Array(slots.enumerated()), id: \.offset) { entry in
                        ProgramCell(slot: entry.element, action: onPlay)
                            .frame(width: max(0, (space.size.width - CGFloat(slots.count - 1) * 6) * CGFloat(entry.element.minutes) / CGFloat(total)))
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .frame(height: guideRowHeight)
        .padding(.horizontal, Layout.edge)
    }
}

private struct ProgramCell: View {
    let slot: GuideSlot
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(slot.program?.name ?? "No guide data")
                    .font(Lettering.strong(15))
                    .foregroundStyle(Palette.paper)
                    .lineLimit(2)
                Text(parseInstant(slot.program?.startDate).map(clockTime) ?? "")
                    .font(Lettering.text(12))
                    .foregroundStyle(Palette.mist)
                    .lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.slate, in: RoundedRectangle(cornerRadius: Layout.corner))
        }
    }
}

private let playlistNote = "Lamplight plays playlists and does not supply any. Add only playlists and channels you have the right to watch."

/// Live TV playlists: the ones saved on this device, and a form to add another. A playlist is the
/// address of an M3U file, with the address of an XMLTV guide if there is one.
struct PlaylistsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var saved: [Playlist] = []

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Live TV playlists")
                    .font(Lettering.title(36))
                    .foregroundStyle(Palette.paper)
                Text(playlistNote)
                    .font(Lettering.text(14))
                    .foregroundStyle(Palette.mist)
                    .multilineTextAlignment(.center)
                ForEach(saved, id: \.self) { playlist in
                    HStack(spacing: 12) {
                        Text(playlist.name)
                            .font(Lettering.text(18))
                            .foregroundStyle(Palette.paper)
                        Button("Remove") { save(saved.filter { $0 != playlist }) }
                            .buttonStyle(PillButtonStyle())
                    }
                }
                AddPlaylist { save(saved + [$0]) }
            }
            .frame(maxWidth: 560)
            .padding(Layout.edge)
            .frame(maxWidth: .infinity)
        }
        .onAppear { saved = model.session.playlists }
    }

    private func save(_ lists: [Playlist]) {
        model.session.playlists = lists
        model.playlists.forget()
        model.restart()
    }
}

private struct AddPlaylist: View {
    let onAdded: (Playlist) -> Void
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var address = ""
    @State private var guide = ""
    @State private var status = ""
    @State private var warnedFor = ""

    var body: some View {
        AppTextField(label: "Name, for example Home antenna", text: $name)
        AppTextField(label: "Playlist address (M3U)", text: $address)
            .keyboardType(.URL)
        AppTextField(label: "Guide addresses (XMLTV), optional", text: $guide)
            .keyboardType(.URL)
        Button("Add playlist", action: add)
            .buttonStyle(PillButtonStyle(primary: true))
        if !status.isEmpty {
            Text(status)
                .font(Lettering.text(16))
                .foregroundStyle(Palette.mist)
                .multilineTextAlignment(.center)
        }
    }

    private func add() {
        status = "Checking the playlist"
        perform(onError: { status = "That address could not be read: \($0)" }) {
            let found = try await model.playlists.fetchPlaylist(address)
            checked(found)
        }
    }

    /// The note about guides is shown once. Adding again with the same address adds the playlist as it is.
    private func checked(_ found: PlaylistFile) {
        if found.channels.isEmpty {
            status = "That address has no channels a player can open."
            return
        }
        let note = warnedFor == address ? "" : guideNote(entered: guide, own: found.guideUrls)
        status = note
        warnedFor = address
        if note.isEmpty {
            let title = name.trimmingCharacters(in: .whitespaces)
            onAdded(Playlist(name: title.isEmpty ? "Playlist" : title, playlistUrl: address.trimmingCharacters(in: .whitespaces), guideUrl: guide.trimmingCharacters(in: .whitespaces)))
        }
    }
}
