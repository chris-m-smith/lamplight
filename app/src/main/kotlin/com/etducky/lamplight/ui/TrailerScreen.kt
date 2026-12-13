package com.etducky.lamplight.ui

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebView
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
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

private val SELECT_KEYS = setOf(Key.DirectionCenter, Key.Enter, Key.NumPadEnter)

/** Which way each arrow moves the pointer. */
private val POINTER_MOVES: Map<Key, Offset> = mapOf(
    Key.DirectionLeft to Offset(-1f, 0f),
    Key.DirectionRight to Offset(1f, 0f),
    Key.DirectionUp to Offset(0f, -1f),
    Key.DirectionDown to Offset(0f, 1f),
)

private const val POINTER_STEPS_ACROSS = 30f
private const val TAP_MS = 60L
private const val HINT_MS = 8000L
private const val PLAIN_HINT = "Select plays and pauses. Left and right skip. Press Down for a pointer, to press Skip or any other button on the page."
private const val POINTER_HINT = "Move the pointer with the arrows. Select presses what is under it. Back puts the pointer away."

/**
 * A pointer for the buttons YouTube draws on its own page, such as Skip on an advert. A remote
 * cannot reach those any other way, because the page belongs to YouTube and takes touches only.
 */
private class TrailerPointer {
    var at by mutableStateOf<Offset?>(null)
    var bounds = IntSize.Zero

    fun show() {
        at = Offset(bounds.width / 2f, bounds.height / 2f)
    }

    fun move(direction: Offset) {
        val step = bounds.width / POINTER_STEPS_ACROSS
        at = at?.let {
            Offset(
                (it.x + direction.x * step).coerceIn(0f, bounds.width.toFloat()),
                (it.y + direction.y * step).coerceIn(0f, bounds.height.toFloat()),
            )
        }
    }
}

/** Presses the page at a point, the way a finger would. */
private fun tap(view: WebView?, at: Offset) {
    val start = SystemClock.uptimeMillis()
    listOf(MotionEvent.ACTION_DOWN to start, MotionEvent.ACTION_UP to start + TAP_MS).forEach { (action, time) ->
        val event = MotionEvent.obtain(start, time, action, at.x, at.y, 0)
        event.source = InputDevice.SOURCE_TOUCHSCREEN
        view?.dispatchTouchEvent(event)
        event.recycle()
    }
}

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
        setLayerType(View.LAYER_TYPE_HARDWARE, null)
        setBackgroundColor(android.graphics.Color.BLACK)
        webChromeClient = WebChromeClient()
        addJavascriptInterface(bridge, "Lamplight")
        loadDataWithBaseURL(TRAILER_ORIGIN, trailerPage(videoId), "text/html", "utf-8", null)
    }
}.getOrNull()

private fun trailerKey(event: KeyEvent, view: WebView?, pointer: TrailerPointer): Boolean =
    if (pointer.at == null) plainKey(event, view, pointer) else pointerKey(event, view, pointer)

private fun pageKey(event: KeyEvent, view: WebView?): Boolean {
    val command = TRAILER_KEYS[event.key] ?: return false
    if (event.type == KeyEventType.KeyDown) view?.evaluateJavascript(command, null)
    return true
}

private fun plainKey(event: KeyEvent, view: WebView?, pointer: TrailerPointer): Boolean {
    if (event.key != Key.DirectionDown && event.key != Key.DirectionUp) return pageKey(event, view)
    if (event.type == KeyEventType.KeyDown) pointer.show()
    return true
}

/** With the pointer out, the arrows move it, Select presses the page under it, and Back puts it away. */
private fun pointerKey(event: KeyEvent, view: WebView?, pointer: TrailerPointer): Boolean {
    val move = POINTER_MOVES[event.key]
    val released = event.type == KeyEventType.KeyUp
    when {
        move != null -> if (!released) pointer.move(move)
        event.key in SELECT_KEYS -> if (released) pointer.at?.let { tap(view, it) }
        event.key == Key.Back -> if (released) pointer.at = null
        else -> return pageKey(event, view)
    }
    return true
}

@Composable
private fun BoxScope.TrailerHint(pointing: Boolean) {
    var shown by remember(pointing) { mutableStateOf(true) }
    LaunchedEffect(pointing) {
        delay(HINT_MS)
        shown = false
    }
    if (!shown) return
    Text(
        if (pointing) POINTER_HINT else PLAIN_HINT,
        modifier = Modifier.align(Alignment.TopCenter).padding(top = 28.dp)
            .background(Ink.copy(alpha = 0.9f), RoundedCornerShape(12.dp)).padding(horizontal = 24.dp, vertical = 12.dp),
    )
}

@Composable
private fun PointerDot(at: Offset) {
    Box(
        Modifier.offset { IntOffset(at.x.roundToInt() - POINTER_SIZE.roundToPx() / 2, at.y.roundToInt() - POINTER_SIZE.roundToPx() / 2) }
            .size(POINTER_SIZE).background(Color.White, CircleShape).border(3.dp, Ink, CircleShape),
    )
}

private val POINTER_SIZE = 26.dp

/**
 * A YouTube trailer in YouTube's embedded player, filling the screen. Select plays and pauses, left
 * and right skip ten seconds, and Back returns to the title. Down brings out a pointer for the
 * page's own buttons. A trailer that cannot be shown here is
 * handed to the device instead, which opens it in the YouTube app or a browser.
 */
@Composable
fun TrailerScreen(videoId: String, onDone: () -> Unit) {
    val context = LocalContext.current
    val music = app().music
    val focus = remember { FocusRequester() }
    val pointer = remember { TrailerPointer() }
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
        Modifier.fillMaxSize().background(Color.Black).onSizeChanged { pointer.bounds = it }
            .focusRequester(focus).onPreviewKeyEvent { trailerKey(it, view, pointer) }.focusable(),
    ) {
        if (view != null) AndroidView(factory = { view }, modifier = Modifier.fillMaxSize())
        pointer.at?.let { PointerDot(it) }
        TrailerHint(pointing = pointer.at != null)
    }
}
