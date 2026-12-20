import LamplightCore
import SwiftUI

/// A picture from a server, on a quiet tile until it arrives.
struct Artwork: View {
    let url: String?

    private var address: URL? {
        guard let url, !url.isEmpty else { return nil }
        return URL(string: url)
    }

    var body: some View {
        Palette.slate
            .overlay {
                AsyncImage(url: address) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    }
                }
            }
            .clipped()
    }
}

/// The picture behind a screen, dimmed toward the bottom and the left so words stay readable.
struct Backdrop: View {
    let item: Item?
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Palette.ink
            if let item {
                Artwork(url: model.api.backdropOf(item))
                    .opacity(0.55)
            }
            LinearGradient(colors: [Palette.ink.opacity(0.2), Palette.ink], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [Palette.ink.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
        }
        .ignoresSafeArea()
    }
}

/// A check mark for watched, or a bar for how far along.
struct CardMarks: View {
    let item: Item

    var body: some View {
        ZStack(alignment: .bottom) {
            if item.userData?.played == true {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Palette.lamp, Palette.ink)
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
            if item.progress > 0 {
                GeometryReader { space in
                    Rectangle()
                        .fill(Palette.lamp)
                        .frame(width: space.size.width * item.progress, height: 4)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
    }
}

/// An upright card: a film, a show, or an album when it is square.
struct PosterCard: View {
    let item: Item
    var square = false
    let action: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Artwork(url: square ? model.api.squareUrl(item) : model.api.posterOf(item))
                    .aspectRatio(square ? 1 : 2 / 3, contentMode: .fit)
                    .overlay { CardMarks(item: item) }
                    .clipShape(RoundedRectangle(cornerRadius: Layout.corner))
                Text(item.title)
                    .font(Lettering.strong(14))
                    .foregroundStyle(Palette.paper)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A landscape card: an episode, or something to carry on watching.
struct WideCard: View {
    let item: Item
    let caption: String
    let detail: String
    let action: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Artwork(url: model.api.wideOf(item))
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { CardMarks(item: item) }
                    .clipShape(RoundedRectangle(cornerRadius: Layout.corner))
                Text(caption)
                    .font(Lettering.strong(14))
                    .foregroundStyle(Palette.paper)
                    .lineLimit(1)
                Text(detail)
                    .font(Lettering.text(12))
                    .foregroundStyle(Palette.mist)
                    .lineLimit(1)
            }
            .frame(width: Layout.wideWidth)
        }
        .buttonStyle(.plain)
    }
}

struct RowTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Lettering.strong(18))
            .foregroundStyle(Palette.paper)
            .padding(.horizontal, Layout.edge)
    }
}

/// A titled row of cards that scrolls sideways. A row with nothing in it takes no space.
struct ItemRow: View {
    let title: String
    let items: [Item]
    var wide = false
    @Environment(AppModel.self) private var model

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                RowTitle(text: title)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(Array(items.enumerated()), id: \.offset) { entry in
                            card(entry.element)
                        }
                    }
                    .padding(.horizontal, Layout.edge)
                }
            }
        }
    }

    @ViewBuilder
    private func card(_ item: Item) -> some View {
        if wide {
            WideCard(item: item, caption: item.title, detail: item.cardDetail(caption: item.title)) {
                model.open(routeFor(item))
            }
        } else {
            PosterCard(item: item) { model.open(routeFor(item)) }
                .frame(width: Layout.posterWidth)
        }
    }
}

/// Title, the facts worth knowing, and a few lines of what it is about.
struct TitleBlock: View {
    let title: String
    let subtitle: String?
    let facts: String
    let overview: String?
    var overviewLines = 4
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Lettering.title(44))
                .foregroundStyle(Palette.paper)
                .lineLimit(2)
            if let subtitle {
                Text(subtitle)
                    .font(Lettering.strong(22))
                    .foregroundStyle(Palette.paper)
            }
            if !facts.isEmpty {
                Text(facts)
                    .font(Lettering.text(15))
                    .foregroundStyle(Palette.mist)
            }
            if let overview, !overview.isEmpty {
                Text(overview)
                    .font(Lettering.text(16))
                    .foregroundStyle(Palette.paper)
                    .lineLimit(expanded ? nil : overviewLines)
                    .contentShape(Rectangle())
                    .onTapGesture { expanded.toggle() }
                    .accessibilityHint(expanded ? "Shows less" : "Shows the whole description")
            }
        }
        .frame(maxWidth: Layout.textColumn, alignment: .leading)
        .onChange(of: overview) { _, _ in expanded = false }
    }
}
