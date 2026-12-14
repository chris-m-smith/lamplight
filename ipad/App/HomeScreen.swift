import LamplightCore
import SwiftUI

private struct HomeData {
    let resume: [Item]
    let nextUp: [Item]
    let latest: [Item]
    let libraries: [Item]
    let shelves: [Shelf]
    let trending: [Item]

    /// What the screen is about before anything is chosen.
    var lead: Item? {
        leadItem([resume, nextUp, latest])
    }
}

/// Suggestions are extras. If a server cannot supply them the rest of Home still loads.
private func loadHome(_ api: MediaServer, _ seerr: SeerrClient) async throws -> HomeData {
    async let resume = api.resume()
    async let nextUp = api.nextUp()
    async let latest = api.latest()
    async let libraries = api.views()
    async let shelves = quietly { try await api.recommendations() }
    async let trending = quietly { try await trendingOnServer(seerr) }
    return HomeData(
        resume: oneCardPerTitle(try await resume),
        nextUp: oneCardPerTitle(try await nextUp),
        latest: try await latest,
        libraries: try await libraries,
        shelves: await shelves ?? [],
        trending: await trending ?? []
    )
}

/// What is popular right now, narrowed to what is already in the library. Empty until Discover is connected.
private func trendingOnServer(_ seerr: SeerrClient) async throws -> [Item] {
    guard seerr.isConnected else { return [] }
    return matching(try await seerr.trending(), filter: DiscoverFilter(onServer: true))
}

struct HomeScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Loader(cacheKey: "home", id: "home/\(model.changes)", load: { try await loadHome(model.api, model.seerr) }) { home in
            HomeContent(home: home)
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Libraries sit along the top edge, one tap away, and the rows below start with what you were watching.
private struct HomeContent: View {
    let home: HomeData

    var body: some View {
        ZStack {
            Backdrop(item: home.lead)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    TopBar(libraries: home.libraries)
                    Hero(item: home.lead)
                    ItemRow(title: "Continue watching", items: home.resume, wide: true)
                    ItemRow(title: "Next up", items: home.nextUp, wide: true)
                    ForEach(Array(home.shelves.enumerated()), id: \.offset) { entry in
                        ItemRow(title: entry.element.title, items: entry.element.items)
                    }
                    ItemRow(title: "Trending, and on your server", items: home.trending)
                    ItemRow(title: "Recently added", items: home.latest)
                }
                .padding(.bottom, 24)
            }
        }
    }
}

/// Search, the libraries and Discover, in the order the viewer has put them. Touch and hold a
/// button to move it along the row.
private struct TopBar: View {
    let libraries: [Item]
    @Environment(AppModel.self) private var model
    @State private var order: [String] = []

    private var entries: [MenuEntry] {
        menuEntries(libraries: libraries, hasPlaylists: model.playlists.hasPlaylists)
    }

    private var arranged: [MenuEntry] {
        let saved = order.isEmpty ? model.session.menuOrder : order
        let keys = arrangeMenu(entries.map { $0.key }, saved: saved)
        return keys.compactMap { key in entries.first { $0.key == key } }
    }

    var body: some View {
        HStack(spacing: 16) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(arranged, id: \.key) { entry in
                        Button(entry.label) { model.open(entry.route) }
                            .buttonStyle(PillButtonStyle())
                            .contextMenu {
                                Button("Move left") { move(entry.key, -1) }
                                Button("Move right") { move(entry.key, 1) }
                            }
                    }
                }
            }
            Button(model.session.activeName.isEmpty ? "Profiles" : model.session.activeName) { model.open(.profiles) }
                .buttonStyle(PillButtonStyle())
        }
        .padding(.horizontal, Layout.edge)
        .padding(.top, 16)
    }

    private func move(_ key: String, _ step: Int) {
        order = moveMenuEntry(arranged.map { $0.key }, key: key, step: step)
        model.session.menuOrder = order
    }
}

/// Title, the facts worth knowing before pressing play, and two lines of what it is about.
private struct Hero: View {
    let item: Item?
    @Environment(AppModel.self) private var model

    var body: some View {
        if let item {
            Button {
                model.open(routeFor(item))
            } label: {
                TitleBlock(title: item.title, subtitle: nil, facts: item.factsFor(""), overview: item.overview, overviewLines: 2)
                    .frame(maxWidth: .infinity, minHeight: 180, alignment: .bottomLeading)
                    .padding(.horizontal, Layout.edge)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
