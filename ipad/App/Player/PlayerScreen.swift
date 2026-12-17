import AVKit
import LamplightCore
import SwiftUI

private let controlsSeconds = 4.0

private struct PlayerData {
    let item: Item
    let plan: StreamPlan?
    let intro: ClosedRange<Int>?
    let choice: TrackChoice
}

private struct PlaybackKey: Hashable {
    let plan: StreamPlan
    let choice: TrackChoice
}

/// A file the player cannot open is sent for repackaging from the start, with no failed attempt
/// first. Streams not picked by hand follow the viewer's default languages before the server is asked.
@MainActor
private func loadPlayer(_ model: AppModel, itemId: String, picked: TrackChoice) async throws -> PlayerData {
    // A playlist channel plays straight from its address, with no media server involved.
    if let channel = try await model.playlists.stream(id: itemId) {
        return PlayerData(item: channel.0, plan: channel.1, intro: nil, choice: picked)
    }
    let api = model.api
    let loaded = try await api.item(id: itemId)
    let codecs = codecsFor(convert: picked.convert, container: loaded.containerOf(picked.version), device: deviceCodecs())
    let wanted = picked.withDefaults(streams: loaded.streamsOf(picked.version), defaults: model.session.trackDefaults)
    async let plan = api.playbackPlan(itemId: itemId, codecs: codecs, choice: wanted)
    async let intro = quietly { try await api.introRange(loaded) }
    return PlayerData(item: loaded, plan: try await plan, intro: (await intro) ?? nil, choice: wanted)
}

/// Plays a film, an episode, a recording or a live channel. Episodes roll on to the next one.
struct PlayerScreen: View {
    let request: PlayRequest
    @Environment(AppModel.self) private var model
    @State private var picked: TrackChoice
    @State private var startAt: Int
    @State private var ended = false

    init(request: PlayRequest) {
        self.request = request
        // Starts as what was picked on the title page. It changes when the original file turns out not
        // to play here, and when something is picked in the player's options.
        _picked = State(initialValue: request.choice)
        _startAt = State(initialValue: request.startTicks)
    }

    var body: some View {
        Loader(
            cacheKey: nil,
            id: AnyHashable(picked),
            waiting: "Loading…",
            load: { try await loadPlayer(model, itemId: request.itemId, picked: picked) }
        ) { data in
            stage(data)
        }
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    @ViewBuilder
    private func stage(_ data: PlayerData) -> some View {
        if let plan = data.plan {
            if ended {
                UpNext(item: data.item)
            } else {
                // Keyed on the choice as well, so asking again always starts a new player, even for the same stream.
                Playback(data: data, plan: plan, startTicks: startAt, onEnded: { ended = true }) { wanted, positionTicks in
                    startAt = positionTicks
                    picked = wanted
                }
                .id(PlaybackKey(plan: plan, choice: data.choice))
            }
        } else {
            Message(text: "The server offered no playable stream.")
        }
    }
}

private struct Playback: View {
    let data: PlayerData
    let plan: StreamPlan
    let startTicks: Int
    let onEnded: () -> Void
    let onChoice: (TrackChoice, Int) -> Void

    @Environment(AppModel.self) private var model
    @State private var player = PlayerModel()
    @State private var controlsShown = true
    @State private var optionsOpen = false
    @State private var fit = PictureFit.original
    @State private var notice: String?
    @State private var touches = 0

    var body: some View {
        ZStack {
            VideoSurface(player: player.player, fit: fit)
                .scaleEffect(fit.zoom)
                .ignoresSafeArea()
                .onTapGesture { showControls(!controlsShown) }
            if controlsShown {
                PlayerControls(item: data.item, plan: plan, player: player, onClose: { model.back() }, onOptions: { optionsOpen = true }, onPrevious: previousAction, onNext: nextAction, onTouch: { touches += 1 })
            }
            if introOffered(data.intro, positionMs: player.positionMs, optionsOpen: optionsOpen) {
                SkipIntroButton { skipIntro() }
            }
            if let notice {
                Notice(text: notice)
            } else if player.waiting {
                Notice(text: waitingFor(plan))
            }
            if optionsOpen {
                PlayerOptions(item: data.item, choice: data.choice, fit: $fit, frameRates: model.api.limitsFrameRate, onClose: { optionsOpen = false }, onPick: restart)
            }
        }
        .onAppear(perform: begin)
        .onDisappear(perform: finish)
        .task { await reportWhilePlaying() }
        .task(id: touches) { await hideControlsAfterAPause() }
        .onChange(of: player.ended) { _, isOver in
            if isOver { onEnded() }
        }
        .onChange(of: player.problem) { _, problem in
            if let problem { failed(problem) }
        }
    }

    /// On a channel the next and previous buttons change channel. An episode's next button ends it,
    /// which leads on to the episode after. Anything else has neither button.
    private var nextAction: (() -> Void)? {
        if let channel = neighbourChannel(model.channelLineup, current: data.item.id, step: 1) {
            return { model.replaceTop(.player(PlayRequest(itemId: channel))) }
        }
        return data.item.isEpisode ? onEnded : nil
    }

    private var previousAction: (() -> Void)? {
        guard let channel = neighbourChannel(model.channelLineup, current: data.item.id, step: -1) else { return nil }
        return { model.replaceTop(.player(PlayRequest(itemId: channel))) }
    }

    private func begin() {
        model.music.stop()
        UIApplication.shared.isIdleTimerDisabled = true
        let headers = plan.local ? plan.headers : model.api.streamHeaders
        player.start(plan: plan, headers: headers, startTicks: startTicks)
    }

    private func finish() {
        UIApplication.shared.isIdleTimerDisabled = false
        let last = player.report
        player.stop()
        // A playlist channel has nothing to do with the media server, so nothing about it is reported.
        if let last, !plan.local {
            model.reportStopped(last)
        }
    }

    private func showControls(_ shown: Bool) {
        controlsShown = shown
        touches += 1
    }

    private func hideControlsAfterAPause() async {
        try? await Task.sleep(for: .seconds(controlsSeconds))
        if !Task.isCancelled && player.isPlaying && !optionsOpen {
            controlsShown = false
        }
    }

    private func skipIntro() {
        if let intro = data.intro {
            player.seek(toMs: intro.upperBound)
        }
    }

    private func restart(_ wanted: TrackChoice) {
        optionsOpen = false
        if wanted != data.choice {
            onChoice(wanted, player.positionMs * ticksPerMs)
        }
    }

    /// A problem with a stream is answered once by switching to a fully converted stream at the same
    /// position. A problem with that one has no further fallback, so it is shown.
    private func failed(_ problem: String) {
        notice = playbackNotice(problem: problem, plan: plan, choice: data.choice)
        if triesConversion(plan, choice: data.choice) {
            var converted = data.choice
            converted.convert = true
            onChoice(converted, max(startTicks, player.positionMs * ticksPerMs))
        }
    }

    /// Reports the start, then a progress update every few seconds until the screen closes.
    private func reportWhilePlaying() async {
        if plan.local { return }
        let api = model.api
        var event = PlaybackEvent.start
        while !Task.isCancelled {
            if let report = player.report {
                _ = await quietly { try await api.report(event, report) }
                event = .progress
            }
            try? await Task.sleep(for: .seconds(progressIntervalSeconds))
        }
    }
}

private struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    let fit: PictureFit

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.backgroundColor = .black
        view.playerLayer?.player = player
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        view.playerLayer?.videoGravity = gravity
    }

    private var gravity: AVLayerVideoGravity {
        switch fit {
        case .fill: return .resizeAspectFill
        case .stretch: return .resize
        default: return .resizeAspect
        }
    }
}

/// Offered while the intro plays.
private struct SkipIntroButton: View {
    let action: () -> Void

    var body: some View {
        Button("Skip intro", action: action)
            .buttonStyle(PillButtonStyle(primary: true))
            .padding(48)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.bottom, 70)
    }
}

/// A playback problem, on a panel so it reads over the picture.
private struct Notice: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Lettering.text(17))
            .foregroundStyle(Palette.paper)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
            .background(Palette.ink.opacity(0.92), in: RoundedRectangle(cornerRadius: 12))
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 150)
            .allowsHitTesting(false)
    }
}

/// After an episode ends: find the next one and count down to it. Anything else just closes.
private struct UpNext: View {
    let item: Item
    @Environment(AppModel.self) private var model
    @State private var next: Item?

    var body: some View {
        Group {
            if let next {
                Countdown(next: next)
            } else {
                Message(text: "Loading…")
            }
        }
        .task {
            next = await quietly { try await model.api.nextEpisode(after: item) } ?? nil
            if next == nil {
                model.back()
            }
        }
    }
}

private struct Countdown: View {
    let next: Item
    @Environment(AppModel.self) private var model
    @State private var seconds = countdownSeconds

    var body: some View {
        VStack(spacing: 16) {
            Text("Up next in \(seconds)")
                .font(Lettering.strong(18))
                .foregroundStyle(Palette.mist)
            Text(next.title)
                .font(Lettering.title(44))
                .foregroundStyle(Palette.paper)
            Text(next.name)
                .font(Lettering.text(18))
                .foregroundStyle(Palette.paper)
            HStack(spacing: 12) {
                Button("Play now", action: playNext)
                    .buttonStyle(PillButtonStyle(primary: true))
                Button("Cancel") { model.back() }
                    .buttonStyle(PillButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            while seconds > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                seconds -= 1
            }
            playNext()
        }
    }

    private func playNext() {
        model.replaceTop(.player(PlayRequest(itemId: next.id)))
    }
}
