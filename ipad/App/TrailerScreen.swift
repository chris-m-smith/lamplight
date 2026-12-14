import LamplightCore
import SwiftUI
import WebKit

/// A YouTube trailer, shown inside the app.
struct TrailerRequest: Identifiable {
    let id: String
}

/// Shown when the server lists a trailer for the title. A trailer file on the server plays in the
/// app, and so does one on YouTube. Any other web address is handed to the device.
struct TrailerButton: View {
    let item: Item
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var label = "Trailer"
    @State private var showing: TrailerRequest?

    var body: some View {
        if item.hasTrailer {
            Button(label, action: show)
                .buttonStyle(PillButtonStyle())
                .fullScreenCover(item: $showing) { trailer in
                    TrailerScreen(videoId: trailer.id) { showing = nil }
                }
        }
    }

    private func show() {
        perform {
            var local: [Item] = []
            if item.localTrailerCount > 0 {
                local = await quietly { try await model.api.localTrailers(itemId: item.id) } ?? []
            }
            open(trailerAction(item, local: local))
        }
    }

    private func open(_ action: TrailerAction?) {
        if let onServer = action?.playItemId {
            model.open(.player(PlayRequest(itemId: onServer)))
        } else if let onYouTube = action?.embedId {
            showing = TrailerRequest(id: onYouTube)
        } else if let address = action?.openUrl, let url = URL(string: address) {
            openURL(url)
        } else {
            label = "This trailer cannot be opened here"
        }
    }
}

private struct TrailerScreen: View {
    let videoId: String
    let onClose: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var problem: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            TrailerPage(videoId: videoId, onEnded: onClose, onProblem: { problem = $0 })
                .ignoresSafeArea(edges: .bottom)
            if let problem {
                VStack(spacing: 16) {
                    Text("The trailer did not play here. \(problem).")
                        .font(Lettering.text(18))
                        .foregroundStyle(Palette.paper)
                        .multilineTextAlignment(.center)
                    Button("Open it on YouTube", action: openOutside)
                        .buttonStyle(PillButtonStyle(primary: true))
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.ink)
            }
            Button("Close", action: onClose)
                .buttonStyle(PillButtonStyle())
                .padding(20)
        }
    }

    private func openOutside() {
        if let url = URL(string: youtubeWatchAddress(videoId)) {
            openURL(url)
        }
        onClose()
    }
}

/// The page that holds YouTube's own player. It tells the app when the trailer ends and when something goes wrong.
private struct TrailerPage: UIViewRepresentable {
    let videoId: String
    let onEnded: () -> Void
    let onProblem: (String) -> Void

    func makeCoordinator() -> Listener {
        Listener(onEnded: onEnded, onProblem: onProblem)
    }

    func makeUIView(context: Context) -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.allowsInlineMediaPlayback = true
        settings.mediaTypesRequiringUserActionForPlayback = []
        settings.userContentController.add(context.coordinator, name: "lamplight")
        let view = WKWebView(frame: .zero, configuration: settings)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.loadHTMLString(trailerPage(videoId), baseURL: URL(string: trailerOrigin))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    @MainActor
    final class Listener: NSObject, WKScriptMessageHandler {
        private let onEnded: () -> Void
        private let onProblem: (String) -> Void

        init(onEnded: @escaping () -> Void, onProblem: @escaping (String) -> Void) {
            self.onEnded = onEnded
            self.onProblem = onProblem
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            let body = message.body as? [String: Any] ?? [:]
            let text = body["text"] as? String ?? ""
            if body["kind"] as? String == "ended" {
                onEnded()
            } else {
                onProblem(text)
            }
        }
    }
}
