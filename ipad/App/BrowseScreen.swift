import LamplightCore
import Observation
import SwiftUI

private let pageSize = 60
private let typingPauseMs = 400

/// Loads a grid one page at a time as it scrolls.
@MainActor
@Observable
final class PagedItems {
    private(set) var items: [Item] = []
    private(set) var total = Int.max
    private(set) var error: String?

    /// Set after something was watched, so check marks and progress bars get refreshed in place.
    var stale = false

    private var busy = false
    private let fetch: (Int, Int) async throws -> ItemsPage

    init(fetch: @escaping (Int, Int) async throws -> ItemsPage) {
        self.fetch = fetch
    }

    var isLoading: Bool {
        items.isEmpty && error == nil && total != 0
    }

    /// Shown in place of an empty grid.
    var emptyMessage: String {
        error ?? "Nothing matches. Clear a filter or try another search."
    }

    /// Reloads what is already on screen without moving it.
    func refresh() async {
        guard stale, !items.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        stale = false
        do {
            items = try await fetch(0, items.count).items
        } catch {
            stale = true
        }
    }

    func loadMore() async {
        guard !busy, items.count < total else { return }
        busy = true
        defer { busy = false }
        do {
            let page = try await fetch(items.count, pageSize)
            items += page.items
            // A page with nothing in it is the end, whatever total the server gave.
            total = page.items.isEmpty ? items.count : page.totalRecordCount
        } catch {
            if Task.isCancelled { return }
            self.error = friendlyMessage(error)
            total = items.count
        }
    }

    /// Asks for more when the card at a position is near the end of what is loaded.
    func reached(_ position: Int) {
        if position >= items.count - pageSize / 2 {
            Task { await loadMore() }
        }
    }
}

/// One screen for every grid: a video library, a music library, or the whole server when the
/// parent is nil. Search text and filter chips narrow the same grid.
struct BrowseScreen: View {
    let parentId: String?
    let music: Bool

    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var term = ""
    @State private var filter = ItemFilter()
    @State private var genres: [String] = []

    private var query: BrowseQuery {
        BrowseQuery(parentId: parentId, term: term, filter: filter, music: music)
    }

    var body: some View {
        VStack(spacing: 0) {
            AppTextField(label: "Search by title", text: $typed)
                .padding(.horizontal, Layout.edge)
                .padding(.top, 12)
            FilterBar(filter: $filter, genres: genres, showTypes: !music, showFavorites: model.api.supportsFavorites)
            PagedGrid(query: query, square: music)
                .id(query)
        }
        .task(id: typed) {
            // The grid only reloads after a pause in typing.
            try? await Task.sleep(for: .milliseconds(typingPauseMs))
            if !Task.isCancelled {
                term = typed
            }
        }
        .task {
            genres = await quietly { try await model.api.genres(parentId: parentId) } ?? []
        }
    }
}

private struct PagedGrid: View {
    let query: BrowseQuery
    let square: Bool
    @Environment(AppModel.self) private var model

    private var paged: PagedItems {
        let api = model.api
        let query = query
        return model.browseCache.get(query) {
            PagedItems { start, limit in try await api.browse(query, startIndex: start, limit: limit) }
        }
    }

    var body: some View {
        PosterGrid(paged: paged, square: square)
    }
}

/// A poster grid that asks for more as the viewer nears the end of what is loaded.
struct PosterGrid: View {
    let paged: PagedItems
    var square = false
    @Environment(AppModel.self) private var model

    private let columns = [GridItem(.adaptive(minimum: Layout.posterWidth), spacing: 16)]

    var body: some View {
        Group {
            if !paged.items.isEmpty {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(Array(paged.items.enumerated()), id: \.offset) { entry in
                            PosterCard(item: entry.element, square: square) { model.open(routeFor(entry.element)) }
                                .onAppear { paged.reached(entry.offset) }
                        }
                    }
                    .padding(Layout.edge)
                }
            } else if paged.isLoading {
                Skeleton()
            } else {
                Message(text: paged.emptyMessage)
            }
        }
        .task {
            await paged.loadMore()
            await paged.refresh()
        }
    }
}

/// One always-visible row of filters. Each tap changes the grid straight away.
struct FilterBar: View {
    @Binding var filter: ItemFilter
    let genres: [String]
    let showTypes: Bool
    let showFavorites: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if showTypes {
                    ForEach(Array(typeChips.enumerated()), id: \.offset) { chip in
                        ToggleChip(label: chip.element.0, selected: filter.types.contains(chip.element.1)) {
                            filter = filter.toggling(type: chip.element.1)
                        }
                    }
                }
                ToggleChip(label: "Unwatched", selected: filter.unwatched) { filter.unwatched.toggle() }
                if showFavorites {
                    ToggleChip(label: "Favorites", selected: filter.favorites) { filter.favorites.toggle() }
                }
                PickerChip(label: "Genre", current: filter.genre, defaultLabel: "Any", options: genres.map { ($0, $0) }) {
                    filter.genre = $0
                }
                PickerChip(label: "Decade", current: filter.decade.map { "\($0)s" }, defaultLabel: "Any", options: decadeChoices) {
                    filter.decade = $0
                }
                PickerChip(
                    label: "Sort",
                    current: filter.sort == .name ? nil : filter.sort.label,
                    defaultLabel: SortOption.name.label,
                    options: sortChoices.map { ($0.label, $0) }
                ) {
                    filter.sort = $0 ?? .name
                }
            }
            .padding(.horizontal, Layout.edge)
            .padding(.vertical, 10)
        }
    }
}
