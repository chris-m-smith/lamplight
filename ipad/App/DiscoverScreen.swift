import LamplightCore
import SwiftUI

private let typingPauseMs = 400

/// What is popular beyond your own library, from a Seerr requests server. Titles already on the
/// media server open to watch. Anything else can be requested, and never appears elsewhere in the
/// app until it has arrived.
struct DiscoverScreen: View {
    @Environment(AppModel.self) private var model
    @State private var connected = false

    var body: some View {
        Group {
            if connected {
                DiscoverContent(onDisconnect: disconnect)
            } else {
                ConnectRequests(onConnected: { connected = true })
            }
        }
        .onAppear { connected = model.seerr.isConnected }
    }

    private func disconnect() {
        model.seerr.signOut()
        connected = false
    }
}

private func loadShelves(_ seerr: SeerrClient) async throws -> [Shelf] {
    async let trending = seerr.trending()
    async let movies = seerr.popularMovies()
    async let series = seerr.popularSeries()
    async let upcoming = seerr.upcomingMovies()
    async let recent = seerr.recentRequests()
    let rows = [
        ("Trending", try await trending),
        ("Popular movies", try await movies),
        ("Popular series", try await series),
        ("Upcoming movies", try await upcoming),
        ("Recent requests", try await recent),
    ]
    return rows.map { Shelf(title: $0.0, items: $0.1.map { $0.toItem() }) }
}

private struct DiscoverContent: View {
    let onDisconnect: () -> Void
    @State private var typed = ""
    @State private var term = ""
    @State private var filter = DiscoverFilter()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AppTextField(label: "Search for something to request", text: $typed)
                Button("Disconnect", action: onDisconnect)
                    .buttonStyle(PillButtonStyle())
            }
            .padding(.horizontal, Layout.edge)
            .padding(.top, 12)
            DiscoverFilterBar(filter: $filter)
            results
        }
        .task(id: typed) {
            try? await Task.sleep(for: .milliseconds(typingPauseMs))
            if !Task.isCancelled {
                term = typed
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        if !term.trimmingCharacters(in: .whitespaces).isEmpty {
            DiscoverResults(term: term, filter: filter)
        } else if filter.isActive {
            FilteredGrid(filter: filter)
                .id(filter)
        } else {
            DiscoverShelves()
        }
    }
}

/// Narrow Discover to films or series, to what is already on the server, to a genre, or to what
/// a streaming service carries. Any chip replaces the shelves with one grid of matches.
private struct DiscoverFilterBar: View {
    @Binding var filter: DiscoverFilter
    @Environment(AppModel.self) private var model
    @State private var options = DiscoverOptions()

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ToggleChip(label: "Movies", selected: filter.mediaType == "movie") { filter = filter.togglingKind("movie") }
                ToggleChip(label: "Series", selected: filter.mediaType == "tv") { filter = filter.togglingKind("tv") }
                ToggleChip(label: "On my server", selected: filter.onServer) { filter.onServer.toggle() }
                ToggleChip(label: "Watchlist", selected: filter.watchlist) { filter = filter.togglingWatchlist() }
                // The watchlist cannot be narrowed by genre or service, so those two step aside while it is on.
                if !filter.watchlist {
                    PickerChip(label: "Genre", current: filter.genre?.name, defaultLabel: "Any", options: options.genres.map { ($0.name, $0) }) {
                        filter.genre = $0
                    }
                    PickerChip(label: "Service", current: filter.service?.name, defaultLabel: "Any", options: options.services.map { ($0.name, $0) }) {
                        filter.service = $0
                    }
                }
            }
            .padding(.horizontal, Layout.edge)
            .padding(.vertical, 10)
        }
        .task(id: filter.kind) {
            let seerr = model.seerr
            let kind = filter.kind
            let loaded = await quietly { try await seerr.options(kind: kind, region: try await seerr.settings().streamingRegion) }
            options = loaded ?? DiscoverOptions()
        }
    }
}

/// Kept for the session, so coming back from a title finds the grid as it was left: the same
/// titles loaded, the same place in them, and the next page still to come.
private struct FilteredGrid: View {
    let filter: DiscoverFilter
    @Environment(AppModel.self) private var model

    private var paged: PagedItems {
        let key = "discoverGrid/\(filter.hashValue)"
        if let kept: PagedItems = model.screenCache.get(key) { return kept }
        let made = newGrid(model.seerr, filter)
        model.screenCache.put(key, made)
        return made
    }

    var body: some View {
        PosterGrid(paged: paged)
    }
}

@MainActor
private func newGrid(_ seerr: SeerrClient, _ filter: DiscoverFilter) -> PagedItems {
    var pager: DiscoverPager?
    return PagedItems { _, _ in
        if pager == nil {
            let region = try await seerr.settings().streamingRegion
            pager = DiscoverPager(filter: filter) { page in try await seerr.discover(filter, page: page, region: region) }
        }
        return try await pager?.next() ?? ItemsPage()
    }
}

private struct DiscoverShelves: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Loader(cacheKey: "discover", id: "discover", load: { try await loadShelves(model.seerr) }) { shelves in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(shelves.enumerated()), id: \.offset) { entry in
                        ItemRow(title: entry.element.title, items: entry.element.items)
                    }
                }
                .padding(.vertical, 20)
            }
        }
    }
}

private struct DiscoverResults: View {
    let term: String
    let filter: DiscoverFilter
    @Environment(AppModel.self) private var model

    var body: some View {
        Loader(
            cacheKey: "discoverSearch/\(term)/\(filter.onServer)",
            id: "\(term)/\(filter.onServer)",
            load: { matching(try await model.seerr.search(term), filter: filter) }
        ) { found in
            if found.isEmpty {
                Message(text: "Nothing found for \"\(term)\".")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Layout.posterWidth), spacing: 16)], spacing: 20) {
                        ForEach(Array(found.enumerated()), id: \.offset) { entry in
                            PosterCard(item: entry.element) { model.open(routeFor(entry.element)) }
                        }
                    }
                    .padding(Layout.edge)
                }
            }
        }
    }
}

private struct RequestData {
    let title: SeerrTitle
    let offers4k: Bool
}

private func loadRequest(_ seerr: SeerrClient, _ mediaType: String, _ tmdbId: Int) async throws -> RequestData {
    async let title = seerr.title(mediaType: mediaType, id: tmdbId)
    async let settings = seerr.settings()
    return RequestData(title: try await title, offers4k: (try await settings).takes4k(mediaType))
}

/// One title from the requests server: watch it if it is here, request it if it is not.
struct RequestScreen: View {
    let mediaType: String
    let tmdbId: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        Loader(cacheKey: nil, id: "\(mediaType)/\(tmdbId)", load: { try await loadRequest(model.seerr, mediaType, tmdbId) }) { data in
            ZStack {
                Backdrop(item: data.title.toItem())
                VStack(alignment: .leading, spacing: 14) {
                    TitleBlock(title: data.title.toItem().name, subtitle: nil, facts: data.title.toItem().facts, overview: data.title.toItem().overview, overviewLines: 5)
                    RequestAction(title: data.title, offers4k: data.offers4k)
                }
                .padding(Layout.edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
    }
}

private struct RequestAction: View {
    let title: SeerrTitle
    let offers4k: Bool
    @State private var problem = ""

    var body: some View {
        HStack(spacing: 12) {
            if title.state == .available {
                WatchButton(item: title.toItem(), onProblem: { problem = $0 })
            } else {
                RequestButton(title: title, initial: title.state, label: "Request", is4k: false, onProblem: { problem = $0 })
            }
            if offers4k {
                RequestButton(title: title, initial: title.state4k, label: "Request in 4K", is4k: true, onProblem: { problem = $0 })
            }
        }
        Text(problem)
            .font(Lettering.text(16))
            .foregroundStyle(Palette.mist)
    }
}

/// Finds the title in the library first, so Watch always opens the title that was chosen.
private struct WatchButton: View {
    let item: Item
    let onProblem: (String) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Watch") {
            perform(onError: onProblem) {
                if let found = await model.api.locate(item, hintId: item.request?.libraryId) {
                    model.open(.item(found.id))
                } else {
                    onProblem("Lamplight could not find this title in your library. Try searching for it from Home.")
                }
            }
        }
        .buttonStyle(PillButtonStyle(primary: true))
    }
}

/// A button while the title can still be asked for, and a plain line once it has been or has arrived.
private struct RequestButton: View {
    let title: SeerrTitle
    let initial: RequestState
    let label: String
    let is4k: Bool
    let onProblem: (String) -> Void
    @Environment(AppModel.self) private var model
    @State private var requested = false

    private var state: RequestState {
        requested ? .requested : initial
    }

    var body: some View {
        if state == .notRequested {
            Button(label) {
                perform(onError: onProblem) {
                    try await model.seerr.request(mediaType: title.mediaType, id: title.id, is4k: is4k)
                    requested = true
                }
            }
            .buttonStyle(PillButtonStyle(primary: !is4k))
        } else {
            Text(is4k ? "4K: \(state.label.lowercased())" : state.label)
                .font(Lettering.text(16))
                .foregroundStyle(Palette.mist)
        }
    }
}

/// Connects the Discover section to a requests server. The server decides which kinds of account
/// may sign in, so one box takes either an email address or a media server username.
private struct ConnectRequests: View {
    let onConnected: () -> Void
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var name = ""
    @State private var password = ""
    @State private var status = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Connect a requests server")
                    .font(Lettering.title(36))
                    .foregroundStyle(Palette.paper)
                Text("Use the account you sign in to Seerr with in a browser.")
                    .font(Lettering.text(16))
                    .foregroundStyle(Palette.mist)
                AppTextField(label: "Requests address, for example requests.example.com", text: $address)
                    .keyboardType(.URL)
                if model.session.kind != .plex {
                    AppTextField(label: "Email or username", text: $name)
                    AppTextField(label: "Password", text: $password, hidden: true)
                }
                Button("Connect", action: connect)
                    .buttonStyle(PillButtonStyle(primary: true))
                Text(status)
                    .font(Lettering.text(16))
                    .foregroundStyle(Palette.mist)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 480)
            .padding(Layout.edge)
            .frame(maxWidth: .infinity)
        }
        .onAppear { address = model.session.seerrUrl }
    }

    private func connect() {
        status = "Connecting…"
        perform(onError: { status = $0 }) {
            try await model.seerr.signIn(address: address, name: name, password: password)
            onConnected()
        }
    }
}
