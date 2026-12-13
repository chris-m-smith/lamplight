package com.etducky.lamplight.data

/**
 * What the Trailer button does: play a trailer the server holds, show a YouTube trailer inside the
 * app, or hand any other web address to the device.
 */
@DoNotMutate
data class TrailerAction(val playItemId: String? = null, val embedId: String? = null, val openUrl: String? = null)

/** The page the embedded player is loaded under. YouTube refuses an embed that does not say where it runs. */
const val TRAILER_ORIGIN = "https://com.etducky.lamplight"

private val YOUTUBE_ADDRESSES = listOf(
    Regex("""^https?://(?:www\.|m\.)?youtube\.com/watch\?(?:[^#]*&)?v=([\w-]{11})(?![\w-])"""),
    Regex("""^https?://youtu\.be/([\w-]{11})(?![\w-])"""),
    Regex("""^https?://(?:www\.)?youtube(?:-nocookie)?\.com/(?:embed|shorts)/([\w-]{11})(?![\w-])"""),
)

/** The video id inside a YouTube address, or null when the address is anything else. */
fun youtubeId(address: String): String? = YOUTUBE_ADDRESSES.firstNotNullOfOrNull { it.find(address)?.groupValues?.get(1) }

/** The ordinary address of a YouTube video, used when the embedded player cannot show it. */
fun youtubeWatchAddress(videoId: String): String = "https://www.youtube.com/watch?v=$videoId"

/**
 * The page shown inside the app for a YouTube trailer. It holds YouTube's own embedded player and
 * hooks for the remote: toggle() and skip(seconds). It tells the app what the player is doing, when
 * the trailer ends, and when it cannot be shown here.
 */
fun trailerPage(videoId: String): String = TRAILER_PAGE.replace("VIDEO_ID", videoId).replace("PAGE_ORIGIN", TRAILER_ORIGIN)

private const val TRAILER_PAGE = """<!doctype html>
<html><head><meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,#p{margin:0;width:100%;height:100%;background:#000;overflow:hidden}</style></head>
<body><div id="p"></div>
<script>
var player, ready = false;
function say(text) { Lamplight.status(String(text)); }
window.onerror = function (message) { say('Page error: ' + message); };
say('Loading the YouTube player.');
function onYouTubeIframeAPIReady() {
  player = new YT.Player('p', {
    width: '100%', height: '100%', videoId: 'VIDEO_ID',
    playerVars: { autoplay: 1, playsinline: 1, rel: 0, fs: 0, origin: 'PAGE_ORIGIN' },
    events: {
      onReady: function (e) { ready = true; say('Starting the trailer.'); e.target.playVideo(); },
      onStateChange: function (e) { Lamplight.state(e.data); if (e.data === 0) Lamplight.ended(); },
      onError: function (e) { Lamplight.failed('YouTube error ' + e.data); }
    }
  });
}
function toggle() { if (ready) { if (player.getPlayerState() === 1) player.pauseVideo(); else player.playVideo(); } }
function skip(s) { if (ready) player.seekTo(Math.max(0, player.getCurrentTime() + s), true); }
setTimeout(function () { if (!ready) Lamplight.failed('YouTube did not answer'); }, 15000);
</script>
<script src="https://www.youtube.com/iframe_api"></script>
</body></html>"""

/** The first trailer address that is an ordinary web address. Servers sometimes list entries that are not. */
val Item.webTrailer: String?
    get() = remoteTrailers.map { it.url.trim() }.firstOrNull { it.startsWith("https://") || it.startsWith("http://") }

/** Whether the title's page should offer a trailer at all. */
val Item.hasTrailer: Boolean get() = localTrailerCount > 0 || webTrailer != null

/**
 * A trailer file on the server is preferred, because it plays inside the app. [local] is what the
 * server returned for the title's own trailer files, which is empty when it has none or the
 * request failed. Null means there is nothing to play after all.
 */
fun trailerAction(item: Item, local: List<Item>): TrailerAction? {
    val onServer = local.firstOrNull { it.id.isNotEmpty() }
    if (onServer != null) return TrailerAction(playItemId = onServer.id)
    return item.webTrailer?.let { TrailerAction(embedId = youtubeId(it), openUrl = it) }
}
