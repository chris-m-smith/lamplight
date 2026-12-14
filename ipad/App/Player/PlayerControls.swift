import AVKit
import LamplightCore
import SwiftUI

/// What is drawn over the picture after a tap: what is playing and how, the transport buttons, and the time bar.
struct PlayerControls: View {
    let item: Item
    let plan: StreamPlan
    let player: PlayerModel
    let onClose: () -> Void
    let onOptions: () -> Void
    let onPrevious: (() -> Void)?
    let onNext: (() -> Void)?
    let onTouch: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(item: item, summary: streamSummary(plan, width: player.pictureWidth, height: player.pictureHeight), player: player, onClose: onClose, onOptions: onOptions)
            Spacer()
            TransportButtons(player: player, onPrevious: onPrevious, onNext: onNext, onTouch: onTouch)
            Spacer()
            TimeBar(player: player, onTouch: onTouch)
        }
        .background {
            LinearGradient(colors: [Palette.ink.opacity(0.85), .clear, Palette.ink.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }
}

/// The top of the screen says what is playing and how.
private struct TitleBar: View {
    let item: Item
    let summary: String
    let player: PlayerModel
    let onClose: () -> Void
    let onOptions: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            Button(action: onClose) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Palette.paper)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close")
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(Lettering.title(30))
                    .foregroundStyle(Palette.paper)
                if item.title != item.name {
                    Text(item.name)
                        .font(Lettering.text(16))
                        .foregroundStyle(Palette.mist)
                }
                Text(summary)
                    .font(Lettering.text(13))
                    .foregroundStyle(Palette.mist)
            }
            Spacer()
            PlayerClock(player: player)
            RoutePicker()
                .frame(width: 44, height: 44)
            Button("Options", action: onOptions)
                .buttonStyle(PillButtonStyle())
        }
        .padding(.horizontal, Layout.edge)
        .padding(.top, 20)
    }
}

/// The time of day and when the title ends, kept current while the player is open.
struct PlayerClock: View {
    let player: PlayerModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { moment in
            Text(playbackClock(now: moment.date, positionMs: player.positionMs, durationMs: player.durationMs, zone: .current, locale: .current))
                .font(Lettering.strong(18))
                .foregroundStyle(Palette.paper)
        }
    }
}

/// Sends the picture and sound to another screen or speaker.
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor(Palette.paper)
        view.activeTintColor = UIColor(Palette.lamp)
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

private struct TransportButtons: View {
    let player: PlayerModel
    let onPrevious: (() -> Void)?
    let onNext: (() -> Void)?
    let onTouch: () -> Void

    var body: some View {
        HStack(spacing: 56) {
            if let onPrevious {
                symbol("backward.end.fill", label: "Previous", action: onPrevious)
            }
            symbol("gobackward.10", label: "Back 10 seconds") { player.seek(byMs: -buttonSeekMs) }
            symbol(player.isPlaying ? "pause.fill" : "play.fill", label: player.isPlaying ? "Pause" : "Play", size: 52) { player.togglePlay() }
            symbol("goforward.10", label: "Forward 10 seconds") { player.seek(byMs: buttonSeekMs) }
            if let onNext {
                symbol("forward.end.fill", label: "Next", action: onNext)
            }
        }
    }

    private func symbol(_ name: String, label: String, size: CGFloat = 36, action: @escaping () -> Void) -> some View {
        Button {
            onTouch()
            action()
        } label: {
            Image(systemName: name)
                .font(.system(size: size))
                .foregroundStyle(Palette.paper)
                .frame(width: 72, height: 72)
        }
        .accessibilityLabel(label)
    }
}

/// Where you are in the title, on a bar that can be dragged.
private struct TimeBar: View {
    let player: PlayerModel
    let onTouch: () -> Void
    @State private var dragged: Double?

    private var shownMs: Int {
        dragged.map { Int($0) } ?? player.positionMs
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(positionText(positionMs: shownMs, durationMs: player.durationMs))
                .font(Lettering.strong(16))
                .foregroundStyle(Palette.paper)
            if player.durationMs > 0 {
                Slider(
                    value: Binding(get: { Double(shownMs) }, set: { dragged = $0 }),
                    in: 0...Double(player.durationMs),
                    onEditingChanged: edited
                )
            }
        }
        .padding(.horizontal, Layout.edge)
        .padding(.bottom, 24)
    }

    private func edited(_ editing: Bool) {
        onTouch()
        if !editing, let dragged {
            player.seek(toMs: Int(dragged))
            self.dragged = nil
        }
    }
}

/// Options shown over the video: audio, subtitles, how the picture is fitted to the screen, which
/// version of the title, and limits on its resolution and frame rate. Picking the option already in
/// effect just closes the panel.
struct PlayerOptions: View {
    let item: Item
    let choice: TrackChoice
    @Binding var fit: PictureFit
    let frameRates: Bool
    let onClose: () -> Void
    let onPick: (TrackChoice) -> Void

    private var streams: [MediaStream] {
        item.streamsOf(choice.version)
    }

    private var audio: [(String, Int)] {
        streams.filter { $0.type == "Audio" }.map { ($0.label, $0.index) }
    }

    private var subtitles: [(String, Int)] {
        [("Default", serverPicks), ("Off", subtitlesOff)] + streams.filter { $0.type == "Subtitle" }.map { ($0.label, $0.index) }
    }

    var body: some View {
        HStack(spacing: 0) {
            Color.black.opacity(0.01)
                .onTapGesture(perform: onClose)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if audio.count > 1 {
                        OptionList(title: "Audio", choices: audio, current: choice.audioIndex, onPick: pick { $0.audioIndex = $1 })
                    }
                    if subtitles.count > 2 {
                        OptionList(title: "Subtitles", choices: subtitles, current: choice.subtitleIndex, onPick: pick { $0.subtitleIndex = $1 })
                    }
                    OptionList(title: "Picture size", choices: PictureFit.allCases.map { ($0.label, $0) }, current: fit) { fit = $0 }
                    OptionList(title: "Resolution", choices: limitChoices(heightLimits, unit: "p"), current: choice.maxHeight, onPick: pick { $0.maxHeight = $1 })
                    if frameRates {
                        OptionList(title: "Frame rate", choices: limitChoices(frameRateLimits, unit: " fps"), current: choice.maxFrameRate, onPick: pick { $0.maxFrameRate = $1 })
                    }
                    if item.mediaSources.count > 1 {
                        OptionList(title: "Version", choices: item.mediaSources.map { ($0.label, $0.id) }, current: versionOf(item, choice: choice)) {
                            onPick(choosing(version: $0, from: choice))
                        }
                    }
                    Text("Picture size changes at once and lasts for this title. Other changes restart the picture for a moment. Default languages are set on the Profiles screen.")
                        .font(Lettering.text(14))
                        .foregroundStyle(Palette.mist)
                }
                .padding(28)
            }
            .frame(width: 440)
            .background(Palette.ink.opacity(0.97))
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack {
            Text("Options")
                .font(Lettering.title(30))
                .foregroundStyle(Palette.paper)
            Spacer()
            Button("Done", action: onClose)
                .buttonStyle(PillButtonStyle())
        }
        .padding(.top, 24)
    }

    /// Makes the action for one row: change one field of the choice and ask for the stream again.
    private func pick(_ change: @escaping (inout TrackChoice, Int) -> Void) -> (Int) -> Void {
        { value in
            var wanted = choice
            change(&wanted, value)
            onPick(wanted)
        }
    }
}

private struct OptionList<Value: Equatable>: View {
    let title: String
    let choices: [(String, Value)]
    let current: Value
    let onPick: (Value) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Lettering.text(15))
                .foregroundStyle(Palette.mist)
            ForEach(Array(choices.enumerated()), id: \.offset) { entry in
                ToggleChip(label: entry.element.0, selected: entry.element.1 == current) { onPick(entry.element.1) }
            }
        }
    }
}
