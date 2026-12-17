import Foundation

// Decisions the player screen makes, kept apart from the screen so they can be tested.

/// How the picture is fitted to the screen. Zoom enlarges the picture from its centre, which is
/// what removes black bars that are part of the video itself and so cannot be fitted away.
public enum PictureFit: String, CaseIterable, Hashable {
    case original
    case fill
    case stretch
    case zoomSmall
    case zoomMedium
    case zoomLarge

    public var label: String {
        switch self {
        case .original: return "Original"
        case .fill: return "Fill the screen, cropping the edges"
        case .stretch: return "Stretch to the screen"
        case .zoomSmall: return "Zoom 115%"
        case .zoomMedium: return "Zoom 133%"
        case .zoomLarge: return "Zoom 150%"
        }
    }

    public var zoom: Double {
        switch self {
        case .zoomSmall: return 1.15
        case .zoomMedium: return 1.33
        case .zoomLarge: return 1.5
        default: return 1
        }
    }
}

/// Skip intro is offered while the intro plays and the options are not drawn over the picture.
public func introOffered(_ intro: ClosedRange<Int>?, positionMs: Int, optionsOpen: Bool) -> Bool {
    guard let intro, !optionsOpen else { return false }
    return intro.contains(positionMs)
}

/// Where a stream comes from, for the line that says how it is being played.
public func streamSource(_ plan: StreamPlan) -> String {
    if plan.local { return "Playlist channel" }
    if plan.isTranscode { return "Converted by the server" }
    return ["Original file", plan.container].compactMap { $0 }.joined(separator: ", ")
}

/// One line on how the stream is being played: where it comes from and the size of its picture.
/// Enough to tell a decoding problem from a server one.
public func streamSummary(_ plan: StreamPlan, width: Int, height: Int) -> String {
    let picture = width > 0 && height > 0 ? "\(width)x\(height)" : "no video playing"
    return [streamSource(plan), picture].joined(separator: factGap)
}

/// "Original", then each limit with its unit.
public func limitChoices(_ limits: [Int], unit: String) -> [(String, Int)] {
    [("Original", 0)] + limits.map { ("\($0)\(unit)", $0) }
}

/// The version in effect. No version picked means the first one the server lists.
public func versionOf(_ item: Item, choice: TrackChoice) -> String {
    choice.version.isEmpty ? item.mediaSources.first?.id ?? "" : choice.version
}

/// The choice after another version is picked. Audio and subtitle streams differ between versions,
/// so those picks start over. Limits on the picture stay.
public func choosing(version: String, from choice: TrackChoice) -> TrackChoice {
    TrackChoice(version: version, maxHeight: choice.maxHeight, maxFrameRate: choice.maxFrameRate)
}

/// How far the back and forward buttons move, in milliseconds.
public let buttonSeekMs = 10_000

/// How long the countdown to the next episode runs, in seconds.
public let countdownSeconds = 10

/// How often the server is told where playback has got to, in seconds.
public let progressIntervalSeconds = 10

/// The label of the main button on a title page.
public func playLabel(resumeTicks: Int) -> String {
    resumeTicks > 0 ? "Resume from \(formatTicks(resumeTicks))" : "Play"
}

/// The label of the play button on a show's page: "Play  S2E5  The Crossing".
public func nextUpLabel(_ episode: Item) -> String {
    ["Play", episode.episodeCode, episode.name.isEmpty ? nil : episode.name].compactMap { $0 }.joined(separator: "  ")
}

/// The channel a step away from the current one in the list Live TV last showed. The list wraps
/// around at both ends. Nil when the current channel is not in the list or is alone there.
public func neighbourChannel(_ lineup: [String], current: String, step: Int) -> String? {
    guard let position = lineup.firstIndex(of: current), lineup.count >= 2 else { return nil }
    let wrapped = ((position + step) % lineup.count + lineup.count) % lineup.count
    return lineup[wrapped]
}

/// Which of a stream's tracks to switch to once the player has read them. Nil leaves the player's own pick.
/// A track is found by its place among the tracks when one was picked by hand, and by language otherwise.
public func trackToSelect(languages: [String?], ordinal: Int, wanted: String?) -> Int? {
    if languages.count < 2 { return nil }
    if ordinal >= 0 && ordinal < languages.count { return ordinal }
    guard let wanted = wanted?.lowercased(), !wanted.isEmpty else { return nil }
    return languages.firstIndex { sameLanguage($0, wanted) }
}

/// A subtitle track by language. Subtitles are optional, so one track is enough to choose from.
public func subtitleToSelect(languages: [String?], wanted: String?) -> Int? {
    guard let wanted = wanted?.lowercased(), !wanted.isEmpty else { return nil }
    return languages.firstIndex { sameLanguage($0, wanted) }
}

/// Servers and files name one language several ways: "en", "eng" and "en-US" are the same.
func sameLanguage(_ code: String?, _ wanted: String) -> Bool {
    let first = languageFamily(code ?? "")
    let second = languageFamily(wanted)
    return !first.isEmpty && first == second
}

private func languageFamily(_ code: String) -> String {
    let short = String(code.lowercased().split(separator: "-", omittingEmptySubsequences: false).first ?? "")
    return languages.first { $0.codes.contains(short) }?.name ?? short
}

/// How long a title may take to start before the player says what it is waiting for.
public let waitBeforeNoticeMs = 4000

/// Whether to say what the player is waiting for: a title that has not started after a few seconds
/// and has not failed. The notice goes away once the title plays or fails.
public func showsWaiting(hasPlayed: Bool, failed: Bool, waitedMs: Int) -> Bool {
    !hasPlayed && !failed && waitedMs >= waitBeforeNoticeMs
}
