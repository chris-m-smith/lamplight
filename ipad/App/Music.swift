import AVFoundation
import LamplightCore
import Observation
import SwiftUI

/// Plays an album track by track. It belongs to the app, so music carries on while you browse.
@MainActor
@Observable
final class MusicModel {
    private(set) var queue = MusicQueue()
    private(set) var playing = false

    private let player = AVPlayer()
    private var api: MediaServer?
    private var endWatch: NSObjectProtocol?

    var current: Item? {
        queue.current
    }

    func play(_ album: [Item], startIndex: Int, api: MediaServer) {
        stop()
        self.api = api
        queue = MusicQueue(tracks: album, index: startIndex)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        startCurrent()
    }

    func toggle() {
        if playing {
            player.pause()
        } else {
            player.play()
        }
        playing.toggle()
    }

    func pause() {
        player.pause()
        playing = false
    }

    /// Moves to the track after or before this one. At either end the music stays where it is.
    func step(_ by: Int) {
        report(.stopped)
        if queue.step(by) {
            startCurrent()
        }
    }

    func stop() {
        report(.stopped)
        if let endWatch {
            NotificationCenter.default.removeObserver(endWatch)
        }
        endWatch = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = MusicQueue()
        playing = false
    }

    private func startCurrent() {
        guard let track = queue.current, let api, let url = URL(string: api.audioUrl(track)) else { return }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": api.streamHeaders])
        let item = AVPlayerItem(asset: asset)
        if let endWatch {
            NotificationCenter.default.removeObserver(endWatch)
        }
        endWatch = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.trackEnded()
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        playing = true
        report(.start)
    }

    private func trackEnded() {
        report(.stopped)
        if queue.step(1) {
            startCurrent()
        } else {
            playing = false
        }
    }

    /// Tells the server what is playing, so the track counts as played. A failed report never stops the music.
    private func report(_ event: PlaybackEvent) {
        guard let track = queue.current, let api else { return }
        var plan = StreamPlan(itemId: track.id, url: "", isTranscode: false, mediaSourceId: track.id)
        plan.durationTicks = track.runTimeTicks
        let seconds = player.currentTime().seconds
        let position = seconds.isFinite ? Int(seconds * 1000) : 0
        let report = PlaybackReport(plan: plan, positionMs: position, isPaused: !playing)
        Task {
            _ = await quietly { try await api.report(event, report) }
        }
    }
}

private struct AlbumData {
    let album: Item
    let tracks: [Item]
}

private func loadAlbum(_ api: MediaServer, _ albumId: String) async throws -> AlbumData {
    async let album = api.item(id: albumId)
    async let tracks = api.tracks(albumId: albumId)
    return AlbumData(album: try await album, tracks: try await tracks)
}

/// An album: its cover, and its tracks in order. A tap on a track plays from there to the end.
struct AlbumScreen: View {
    let albumId: String
    @Environment(AppModel.self) private var model

    var body: some View {
        Loader(cacheKey: "album/\(albumId)", id: albumId, load: { try await loadAlbum(model.api, albumId) }) { data in
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 12) {
                    Artwork(url: model.api.squareUrl(data.album))
                        .aspectRatio(1, contentMode: .fit)
                        .frame(width: 280)
                        .clipShape(RoundedRectangle(cornerRadius: Layout.corner))
                    Text(data.album.name)
                        .font(Lettering.title(30))
                        .foregroundStyle(Palette.paper)
                    Text(albumFacts(data.album))
                        .font(Lettering.text(16))
                        .foregroundStyle(Palette.mist)
                    Button("Play album") { model.music.play(data.tracks, startIndex: 0, api: model.api) }
                        .buttonStyle(PillButtonStyle(primary: true))
                }
                .frame(width: 280)
                TrackList(tracks: data.tracks) { model.music.play(data.tracks, startIndex: $0, api: model.api) }
            }
            .padding(Layout.edge)
        }
    }
}

private struct TrackList: View {
    let tracks: [Item]
    let onPlay: (Int) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(Array(tracks.enumerated()), id: \.offset) { entry in
                    Button {
                        onPlay(entry.offset)
                    } label: {
                        HStack {
                            Text(trackLine(entry.element, position: entry.offset))
                                .foregroundStyle(entry.element.id == model.music.current?.id ? Palette.lamp : Palette.paper)
                            Spacer()
                            Text(entry.element.runTimeTicks.map(formatTicks) ?? "")
                                .foregroundStyle(Palette.mist)
                        }
                        .font(Lettering.text(17))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Palette.slate, in: RoundedRectangle(cornerRadius: Layout.corner))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// A bar along the bottom while music plays, on every screen but the ones that are about playing.
struct MiniPlayer: View {
    @Environment(AppModel.self) private var model

    private var hidden: Bool {
        switch model.path.last {
        case .player, .nowPlaying: return true
        default: return false
        }
    }

    var body: some View {
        if let track = model.music.current, !hidden {
            HStack(spacing: 12) {
                Artwork(url: model.api.squareUrl(track))
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                Text([track.name, track.albumArtist].compactMap { $0 }.joined(separator: factGap))
                    .font(Lettering.strong(16))
                    .foregroundStyle(Palette.paper)
                    .lineLimit(1)
                Spacer()
                Button(model.music.playing ? "Pause" : "Play") { model.music.toggle() }
                    .buttonStyle(PillButtonStyle())
                Button("Now playing") { model.open(.nowPlaying) }
                    .buttonStyle(PillButtonStyle())
                Button("Stop") { model.music.stop() }
                    .buttonStyle(PillButtonStyle())
            }
            .padding(.horizontal, Layout.edge)
            .padding(.vertical, 10)
            .background(Palette.slate.opacity(0.96))
        }
    }
}

/// The track that is playing, large, with the buttons to move through the album.
struct NowPlayingScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let track = model.music.current {
            VStack(spacing: 20) {
                Artwork(url: model.api.squareUrl(track))
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 360)
                    .clipShape(RoundedRectangle(cornerRadius: Layout.corner))
                Text(track.name)
                    .font(Lettering.title(36))
                    .foregroundStyle(Palette.paper)
                Text(track.albumArtist ?? "")
                    .font(Lettering.strong(18))
                    .foregroundStyle(Palette.mist)
                HStack(spacing: 12) {
                    Button("Previous") { model.music.step(-1) }
                        .buttonStyle(PillButtonStyle())
                        .disabled(!model.music.queue.hasPrevious)
                    Button(model.music.playing ? "Pause" : "Play") { model.music.toggle() }
                        .buttonStyle(PillButtonStyle(primary: true))
                    Button("Next") { model.music.step(1) }
                        .buttonStyle(PillButtonStyle())
                        .disabled(!model.music.queue.hasNext)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Message(text: "Nothing is playing.")
        }
    }
}
