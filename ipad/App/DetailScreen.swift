import LamplightCore
import SwiftUI

struct DetailScreen: View {
    let itemId: String
    @Environment(AppModel.self) private var model
    @State private var version = 0

    var body: some View {
        Loader(cacheKey: "item/\(itemId)", id: "\(itemId)/\(version)", load: { try await model.api.item(id: itemId) }) { item in
            if item.type == "Series" {
                SeriesDetail(series: item)
            } else {
                VideoDetail(item: item, onChanged: { version += 1 })
            }
        }
    }
}

/// A row of cards under a title page: titles like the one on show.
private struct SimilarRow: View {
    let sourceId: String
    @Environment(AppModel.self) private var model
    @State private var items: [Item] = []

    var body: some View {
        ItemRow(title: "More like this", items: items)
            .task(id: sourceId) {
                let cached: [Item]? = model.screenCache.get("similar/\(sourceId)")
                items = cached ?? []
                if let fresh = await quietly({ try await model.api.similar(itemId: sourceId) }) {
                    model.screenCache.put("similar/\(sourceId)", fresh)
                    items = fresh
                }
            }
    }
}

/// A film or a single episode. The picture fills the screen, everything you can do sits at the
/// left, and titles like it wait below. An episode also offers the way to its series.
private struct VideoDetail: View {
    let item: Item
    let onChanged: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Backdrop(item: item)
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 14) {
                        TitleBlock(
                            title: item.title,
                            subtitle: item.title == item.name ? nil : item.name,
                            facts: item.factsFor(""),
                            overview: item.overview
                        )
                        HStack(spacing: 12) {
                            if let series = item.ownSeriesId {
                                Button("Go to series") { model.open(.item(series)) }
                                    .buttonStyle(PillButtonStyle())
                            }
                            StatusButtons(item: item, onChanged: onChanged)
                        }
                    }
                    .padding(.horizontal, Layout.edge)
                    .padding(.top, 60)
                    SimilarRow(sourceId: item.similarSource)
                }
                .padding(.bottom, 24)
            }
        }
    }
}

/// Watched, and Favorite where the server has favorites.
struct StatusButtons: View {
    let item: Item
    let onChanged: () -> Void
    @Environment(AppModel.self) private var model

    private var data: UserData {
        item.userData ?? UserData()
    }

    var body: some View {
        ToggleChip(label: "Watched", selected: data.played) {
            change { try await $0.setPlayed(id: item.id, played: !data.played) }
        }
        if model.api.supportsFavorites {
            ToggleChip(label: "Favorite", selected: data.isFavorite) {
                change { try await $0.setFavorite(id: item.id, favorite: !data.isFavorite) }
            }
        }
    }

    private func change(_ request: @escaping (MediaServer) async throws -> Void) {
        let api = model.api
        perform {
            try await request(api)
            model.markStale()
            onChanged()
        }
    }
}

private struct SeriesData {
    let seasons: [Item]
    let nextUp: Item?

    /// The season the viewer is in, or the first one.
    var current: Item? {
        seasons.first { $0.id == nextUp?.seasonId } ?? seasons.first
    }
}

private func loadSeries(_ api: MediaServer, _ seriesId: String) async throws -> SeriesData {
    async let seasons = api.seasons(seriesId: seriesId)
    async let nextUp = api.nextUpIn(seriesId: seriesId)
    return SeriesData(seasons: try await seasons, nextUp: try await nextUp)
}

/// A show opens on the season you are in. Shows like it are below the episodes.
private struct SeriesDetail: View {
    let series: Item
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Backdrop(item: series)
            Loader(cacheKey: "series/\(series.id)", id: series.id, load: { try await loadSeries(model.api, series.id) }) { data in
                SeriesContent(series: series, data: data)
            }
        }
    }
}

private struct SeriesContent: View {
    let series: Item
    let data: SeriesData
    @State private var selected: Item?

    private var season: Item? {
        selected ?? data.current
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TitleBlock(title: series.name, subtitle: nil, facts: series.facts, overview: series.overview, overviewLines: 3)
                    .padding(.horizontal, Layout.edge)
                    .padding(.top, 40)
                SeasonTabs(seasons: data.seasons, selectedId: season?.id) { selected = $0 }
                if let season {
                    EpisodeRow(seriesId: series.id, seasonId: season.id, nextUpId: data.nextUp?.id)
                }
                SimilarRow(sourceId: series.id)
            }
            .padding(.bottom, 24)
        }
    }
}

private struct SeasonTabs: View {
    let seasons: [Item]
    let selectedId: String?
    let onSelect: (Item) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(seasons.enumerated()), id: \.offset) { entry in
                    ToggleChip(label: entry.element.name, selected: entry.element.id == selectedId) { onSelect(entry.element) }
                }
            }
            .padding(.horizontal, Layout.edge)
        }
    }
}

/// Episodes run left to right and the row opens at the next one to watch.
private struct EpisodeRow: View {
    let seriesId: String
    let seasonId: String
    let nextUpId: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        Loader(
            cacheKey: "episodes/\(seasonId)",
            id: seasonId,
            load: { try await model.api.episodes(seriesId: seriesId, seasonId: seasonId) }
        ) { episodes in
            ScrollViewReader { scroller in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(Array(episodes.enumerated()), id: \.offset) { entry in
                            EpisodeCard(episode: entry.element)
                                .id(entry.element.id)
                        }
                    }
                    .padding(.horizontal, Layout.edge)
                }
                .onAppear {
                    if let nextUpId {
                        scroller.scrollTo(nextUpId, anchor: .leading)
                    }
                }
            }
        }
        .frame(minHeight: 230)
    }
}

private struct EpisodeCard: View {
    let episode: Item
    @Environment(AppModel.self) private var model

    private var caption: String {
        "\(episode.indexNumber.map { "\($0). " } ?? "")\(episode.name)"
    }

    var body: some View {
        WideCard(item: episode, caption: caption, detail: episode.timeLeft) {
            model.open(.item(episode.id))
        }
    }
}
