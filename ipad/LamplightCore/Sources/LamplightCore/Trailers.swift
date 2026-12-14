import Foundation

/// What the Trailer button does: play a trailer the server holds, show a YouTube trailer inside the
/// app, or hand any other web address to the device.
public struct TrailerAction: Equatable {
    public var playItemId: String?
    public var embedId: String?
    public var openUrl: String?

    public init(playItemId: String? = nil, embedId: String? = nil, openUrl: String? = nil) {
        self.playItemId = playItemId
        self.embedId = embedId
        self.openUrl = openUrl
    }
}

/// The page the embedded player is loaded under. YouTube refuses an embed that does not say where it runs.
public let trailerOrigin = "https://com.etducky.lamplight"

private let youtubeAddresses = [
    "^https?://(?:www\\.|m\\.)?youtube\\.com/watch\\?(?:[^#]*&)?v=([\\w-]{11})(?![\\w-])",
    "^https?://youtu\\.be/([\\w-]{11})(?![\\w-])",
    "^https?://(?:www\\.)?youtube(?:-nocookie)?\\.com/(?:embed|shorts)/([\\w-]{11})(?![\\w-])",
]

/// The video id inside a YouTube address, or nil when the address is anything else.
public func youtubeId(_ address: String) -> String? {
    youtubeAddresses.compactMap { firstGroup($0, in: address) }.first
}

private func firstGroup(_ pattern: String, in text: String) -> String? {
    guard let expression = try? NSRegularExpression(pattern: pattern) else { return nil }
    let whole = NSRange(text.startIndex..., in: text)
    guard let match = expression.firstMatch(in: text, range: whole), let range = Range(match.range(at: 1), in: text) else { return nil }
    return String(text[range])
}

/// The ordinary address of a YouTube video, used when the embedded player cannot show it.
public func youtubeWatchAddress(_ videoId: String) -> String {
    "https://www.youtube.com/watch?v=\(videoId)"
}

/// The page shown inside the app for a YouTube trailer. It holds YouTube's own embedded player.
/// It tells the app when the trailer ends and when something goes wrong.
public func trailerPage(_ videoId: String) -> String {
    trailerPageText.replacingOccurrences(of: "VIDEO_ID", with: videoId).replacingOccurrences(of: "PAGE_ORIGIN", with: trailerOrigin)
}

private let trailerPageText = """
<!doctype html>
<html><head><meta name="referrer" content="strict-origin-when-cross-origin">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>html,body,#p{margin:0;width:100%;height:100%;background:#000;overflow:hidden}</style></head>
<body><div id="p"></div>
<script>
var player, ready = false;
function tell(kind, text) { window.webkit.messageHandlers.lamplight.postMessage({kind: kind, text: String(text)}); }
window.onerror = function (message) { tell('failed', 'Page error: ' + message); };
function onYouTubeIframeAPIReady() {
  player = new YT.Player('p', {
    width: '100%', height: '100%', videoId: 'VIDEO_ID',
    playerVars: { autoplay: 1, playsinline: 1, rel: 0, origin: 'PAGE_ORIGIN' },
    events: {
      onReady: function (e) { ready = true; e.target.playVideo(); },
      onStateChange: function (e) { if (e.data === 0) tell('ended', ''); },
      onError: function (e) { tell('failed', 'YouTube error ' + e.data); }
    }
  });
}
setTimeout(function () { if (!ready) tell('failed', 'YouTube did not answer'); }, 15000);
</script>
<script src="https://www.youtube.com/iframe_api"></script>
</body></html>
"""

public extension Item {
    /// The first trailer address that is an ordinary web address. Servers sometimes list entries that are not.
    var webTrailer: String? {
        remoteTrailers
            .map { $0.url.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("https://") || $0.hasPrefix("http://") }
    }

    /// Whether the title's page should offer a trailer at all.
    var hasTrailer: Bool {
        localTrailerCount > 0 || webTrailer != nil
    }
}

/// A trailer file on the server is preferred, because it plays inside the app. `local` is what the
/// server returned for the title's own trailer files, which is empty when it has none or the
/// request failed. Nil means there is nothing to play after all.
public func trailerAction(_ item: Item, local: [Item]) -> TrailerAction? {
    if let onServer = local.first(where: { !$0.id.isEmpty }) {
        return TrailerAction(playItemId: onServer.id)
    }
    return item.webTrailer.map { TrailerAction(embedId: youtubeId($0), openUrl: $0) }
}

/// The tracks lined up to play, and which one is playing.
public struct MusicQueue: Equatable {
    public private(set) var tracks: [Item]
    public private(set) var index: Int

    public init(tracks: [Item] = [], index: Int = 0) {
        self.tracks = tracks
        self.index = tracks.isEmpty ? 0 : min(max(0, index), tracks.count - 1)
    }

    public var current: Item? {
        index < tracks.count ? tracks[index] : nil
    }

    public var hasNext: Bool {
        index + 1 < tracks.count
    }

    public var hasPrevious: Bool {
        index > 0
    }

    /// Moves a step forward or back. False when there is nowhere to go, and the queue stays where it is.
    public mutating func step(_ by: Int) -> Bool {
        let target = index + by
        guard target >= 0, target < tracks.count else { return false }
        index = target
        return true
    }
}

/// The line under an album's name: who made it and when.
public func albumFacts(_ album: Item) -> String {
    [album.albumArtist, album.productionYear.map { "\($0)" }].compactMap { $0 }.joined(separator: factGap)
}

/// A track as a line in its album: "3. Low Tide".
public func trackLine(_ track: Item, position: Int) -> String {
    "\(track.indexNumber ?? position + 1). \(track.name)"
}
