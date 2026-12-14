import LamplightCore
import SwiftUI

enum LoadState<Value> {
    case loading
    case ready(Value)
    case failed(String)
}

private struct LoadKey: Hashable {
    let id: AnyHashable
    let attempt: Int
}

/// Runs a request when the screen opens, when its id changes, and when the viewer asks to try
/// again. With a cache key the previous result is shown straight away while the new one loads.
struct Loader<Value, Content: View>: View {
    let cacheKey: String?
    let id: AnyHashable
    /// Words to show while the first answer is on its way. Nil shows outlines of cards instead.
    var waiting: String?
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content

    @Environment(AppModel.self) private var model
    @State private var state: LoadState<Value> = .loading
    @State private var attempt = 0

    var body: some View {
        Group {
            if let value = shown {
                content(value)
            } else if case .failed(let message) = state {
                ErrorView(message: message) { attempt += 1 }
            } else if let waiting {
                Message(text: waiting)
            } else {
                Skeleton()
            }
        }
        .task(id: LoadKey(id: id, attempt: attempt)) { await run() }
    }

    private var cached: Value? {
        model.screenCache.get(cacheKey)
    }

    /// What there is to show: the fresh answer, or what this screen showed last time.
    private var shown: Value? {
        if case .ready(let value) = state { return value }
        return cached
    }

    private func run() async {
        do {
            let value = try await load()
            model.screenCache.put(cacheKey, value)
            state = .ready(value)
        } catch {
            // A failed refresh keeps showing what was there before.
            if Task.isCancelled || cached != nil { return }
            state = .failed(friendlyMessage(error))
        }
    }
}

/// Says what went wrong and offers the one thing that can fix it.
struct ErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text(message)
                .font(Lettering.text(18))
                .foregroundStyle(Palette.paper)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
            Button("Try again", action: retry)
                .buttonStyle(PillButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Message: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Lettering.text(18))
            .foregroundStyle(Palette.mist)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Still outlines of the cards that are about to arrive. Nothing spins.
struct Skeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: 20) {
                    ForEach(0..<6, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: Layout.corner)
                            .fill(Palette.slate)
                            .frame(width: Layout.posterWidth, height: Layout.posterWidth)
                    }
                }
            }
        }
        .padding(Layout.edge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// Runs a request from a button press and routes a failure to a sentence, so it cannot go unseen.
@MainActor
func perform(onError: @escaping @MainActor (String) -> Void = { _ in }, _ work: @escaping @MainActor () async throws -> Void) {
    Task {
        do {
            try await work()
        } catch {
            onError(friendlyMessage(error))
        }
    }
}
