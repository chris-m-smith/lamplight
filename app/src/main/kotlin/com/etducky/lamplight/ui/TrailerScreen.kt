package com.etducky.lamplight.ui

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebView
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import com.etducky.lamplight.DeviceModes
import com.etducky.lamplight.data.TRAILER_ORIGIN
import com.etducky.lamplight.data.trailerPage
import com.etducky.lamplight.data.youtubeWatchAddress

/** What each remote key asks the page to do. The page defines toggle() and skip(seconds). */
private val TRAILER_KEYS: Map<Key, String> = mapOf(
    Key.DirectionCenter to "toggle()",
    Key.Enter to "toggle()",
    Key.NumPadEnter to "toggle()",
    Key.MediaPlayPause to "toggle()",
    Key.MediaPlay to "toggle()",
    Key.MediaPause to "toggle()",
    Key.DirectionLeft to "skip(-10)",
    Key.MediaRewind to "skip(-10)",
    Key.DirectionRight to "skip(10)",
    Key.MediaFastForward to "skip(10)",
)

/** Receives the page's two messages. The page calls these off the main thread, so they are posted to it. */
private class TrailerBridge(private val onEnded: () -> Unit, private val onFailed: () -> Unit) {
    private val main = Handler(Looper.getMainLooper())

    @JavascriptInterface
    fun ended() {
        main.post(onEnded)
    }

    @JavascriptInterface
    fun failed() {
        main.post(onFailed)
    }
}

/** Null when the device has no web view to show the page in. */
@SuppressLint("SetJavaScriptEnabled")
private fun trailerView(context: Context, videoId: String, bridge: TrailerBridge): WebView? = runCatching {
    WebView(context).apply {
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.mediaPlaybackRequiresUserGesture = false
        // Keys go to the screen around the page, which turns them into play, pause and skip.
        isFocusable = false
        setBackgroundColor(Color.BLACK)
        webChromeClient = WebChromeClient()
        addJavascriptInterface(bridge, "Lamplight")
        loadDataWithBaseURL(TRAILER_ORIGIN, trailerPage(videoId), "text/html", "utf-8", null)
    }
}.getOrNull()

private fun trailerKey(event: KeyEvent, view: WebView?): Boolean {
    val command = TRAILER_KEYS[event.key] ?: return false
    if (event.type == KeyEventType.KeyDown) view?.evaluateJavascript(command, null)
    return true
}

/**
 * A YouTube trailer in YouTube's embedded player, filling the screen. Select plays and pauses, left
 * and right skip ten seconds, and Back returns to the title. A trailer that cannot be shown here is
 * handed to the device instead, which opens it in the YouTube app or a browser.
 */
@Composable
fun TrailerScreen(videoId: String, onDone: () -> Unit) {
    val context = LocalContext.current
    val music = app().music
    val focus = remember { FocusRequester() }
    val handOver = {
        DeviceModes.openWeb(context, youtubeWatchAddress(videoId))
        onDone()
    }
    val view = remember(videoId) { trailerView(context, videoId, TrailerBridge(onEnded = onDone, onFailed = handOver)) }
    LaunchedEffect(videoId) {
        music.pause()
        if (view == null) handOver() else runCatching { focus.requestFocus() }
    }
    DisposableEffect(view) { onDispose { view?.destroy() } }
    Box(
        Modifier.fillMaxSize().background(androidx.compose.ui.graphics.Color.Black)
            .focusRequester(focus).onPreviewKeyEvent { trailerKey(it, view) }.focusable(),
    ) {
        if (view != null) AndroidView(factory = { view }, modifier = Modifier.fillMaxSize())
    }
}
