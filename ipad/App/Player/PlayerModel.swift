import AVFoundation
import LamplightCore
import Observation
import UIKit
import VideoToolbox

private let pollMs = 500
private let firstHttpError = 400

/// What this iPad decodes. Every iPad that runs the app plays H.264 and HEVC. AV1 needs a newer chip.
func deviceCodecs() -> DeviceCodecs {
    var video: Set<String> = ["h264", "hevc"]
    if VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) {
        video.insert("av1")
    }
    return DeviceCodecs(video: video, audio: ["aac", "mp3", "ac3", "eac3", "alac", "flac"])
}

/// The system player and what the screen needs to know about it, kept current twice a second.
@MainActor
@Observable
final class PlayerModel {
    let player = AVPlayer()

    private(set) var positionMs = 0
    private(set) var durationMs = 0
    private(set) var isPlaying = false
    private(set) var ended = false
    /// What went wrong, in a sentence, once a stream has failed.
    private(set) var problem: String?
    /// True while a title has been asked for and nothing has played after a few seconds.
    private(set) var waiting = false
    private(set) var pictureWidth = 0
    private(set) var pictureHeight = 0

    private var plan: StreamPlan?
    private var poll: Task<Void, Never>?
    private var endWatch: NSObjectProtocol?
    private var tracksApplied = false
    private var startedAt = Date()
    private var hasPlayed = false

    func start(plan: StreamPlan, headers: [String: String], startTicks: Int) {
        guard let url = URL(string: plan.url) else {
            problem = "The stream's address could not be read."
            return
        }
        self.plan = plan
        startedAt = Date()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: item)
        if startTicks > 0 {
            player.seek(to: time(ms: startTicks / ticksPerMs))
        }
        player.play()
        watchEnd(of: item)
        poll = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(pollMs))
            }
        }
    }

    func stop() {
        poll?.cancel()
        poll = nil
        if let endWatch {
            NotificationCenter.default.removeObserver(endWatch)
        }
        endWatch = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    func togglePlay() {
        if player.timeControlStatus == .paused {
            player.play()
        } else {
            player.pause()
        }
        isPlaying = player.timeControlStatus != .paused
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func seek(toMs target: Int) {
        positionMs = target
        player.seek(to: time(ms: target), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func seek(byMs move: Int) {
        seek(toMs: seekTarget(positionMs: positionMs, durationMs: durationMs, moveMs: move))
    }

    var report: PlaybackReport? {
        plan.map { PlaybackReport(plan: $0, positionMs: positionMs, isPaused: !isPlaying) }
    }

    private func time(ms: Int) -> CMTime {
        CMTime(value: CMTimeValue(ms), timescale: 1000)
    }

    private func milliseconds(_ time: CMTime) -> Int {
        guard time.isNumeric, time.seconds.isFinite else { return 0 }
        return Int(time.seconds * 1000)
    }

    private func watchEnd(of item: AVPlayerItem) {
        endWatch = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.ended = true
            }
        }
    }

    private func tick() {
        guard let item = player.currentItem else { return }
        positionMs = milliseconds(player.currentTime())
        durationMs = milliseconds(item.duration)
        isPlaying = player.timeControlStatus != .paused
        pictureWidth = Int(item.presentationSize.width)
        pictureHeight = Int(item.presentationSize.height)
        if item.status == .failed && problem == nil {
            problem = describe(item)
        }
        hasPlayed = hasPlayed || player.timeControlStatus == .playing
        waiting = showsWaiting(hasPlayed: hasPlayed, failed: problem != nil, waitedMs: Int(Date().timeIntervalSince(startedAt) * 1000))
        if item.status == .readyToPlay && !tracksApplied {
            tracksApplied = true
            applyTracks(item)
        }
    }

    /// The answer the address gave when it refused the request, when that is why the stream failed.
    private func describe(_ item: AVPlayerItem) -> String {
        let code = item.errorLog()?.events.last?.errorStatusCode ?? 0
        let status: Int? = code >= firstHttpError ? code : nil
        let name = item.error?.localizedDescription ?? "the stream could not be opened"
        return playbackProblem(codeName: name, status: status, local: plan?.local ?? false)
    }

    /// Switches to the picked audio and subtitle tracks once the player has read them. It acts once,
    /// so a later pick is left alone. A stream the server converted already carries what was picked.
    private func applyTracks(_ item: AVPlayerItem) {
        guard let plan else { return }
        Task {
            if let audio = try? await item.asset.loadMediaSelectionGroup(for: .audible) {
                let languages = audio.options.map { $0.extendedLanguageTag }
                if let pick = trackToSelect(languages: languages, ordinal: plan.audioOrdinal, wanted: plan.audioLanguage) {
                    item.select(audio.options[pick], in: audio)
                }
            }
            if let legible = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
                let languages = legible.options.map { $0.extendedLanguageTag }
                if plan.subtitlesOff {
                    item.select(nil, in: legible)
                } else if let pick = subtitleToSelect(languages: languages, wanted: plan.subtitleLanguage) {
                    item.select(legible.options[pick], in: legible)
                }
            }
        }
    }
}

/// The view the system player draws its picture into.
final class PlayerLayerView: UIView {
    override static var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer? {
        layer as? AVPlayerLayer
    }
}
