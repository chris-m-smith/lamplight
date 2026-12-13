package com.etducky.lamplight.ui

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebViewClient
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
import androidx.compose.runtime.mutableStateListOf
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
import java.io.ByteArrayInputStream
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

/** What to say for each state YouTube's player reports. Nothing is said while it plays. */
private val PLAYER_STATES: Map<Int, String?> = mapOf(
    -1 to "Waiting for YouTube to start the trailer. Press Select if it does not start.",
    1 to null,
    2 to "Paused.",
    3 to "Buffering.",
    5 to "Press Select to play.",
)

/**
 * Receives the page's messages and keeps the line shown over the picture until the trailer plays.
 * The page calls these off the main thread, so they are posted to it.
 */
private class TrailerBridge(private val onEnded: () -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    var onFailed: (String) -> Unit = {}
    /** The last few things that happened, newest last, so one look shows how far the trailer got. */
    val steps = mutableStateListOf("Opening the trailer.")

    fun note(text: String?) {
        if (text == null) steps.clear() else steps += text
        while (steps.size > MAX_STEPS) steps.removeAt(0)
    }

    @JavascriptInterface
    fun status(text: String) {
        main.post { note(text) }
    }

    @JavascriptInterface
    fun state(code: Int) {
        main.post { if (code in PLAYER_STATES) note(PLAYER_STATES[code]) }
    }

    @JavascriptInterface
    fun ended() {
        main.post(onEnded)
    }

    @JavascriptInterface
    fun failed(reason: String) {
        main.post { onFailed(reason) }
    }
}

/** Puts a page that could not be loaded into words, so a black screen always comes with a reason. */
private class TrailerLoads(private val bridge: TrailerBridge) : WebViewClient() {
    // The page's own address only says which app is asking. Nothing lives there, so anything the web
    // view goes looking for at it, such as a page icon, is answered here with nothing.
    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
        if (request.url.host == OWN_HOST) WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0))) else null

    override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
        if (request.url.host != OWN_HOST) bridge.note("Could not load ${request.url.host}: ${error.description}")
    }

    override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
        if (request.url.host != OWN_HOST) bridge.note("${request.url.host} answered ${response.statusCode}.")
    }
}

private val OWN_HOST = TRAILER_ORIGIN.substringAfter("://")
private const val MAX_STEPS = 5

/** Null when the device has no web view to show the page in. */
@SuppressLint("SetJavaScriptEnabled")
private fun trailerView(context: Context, videoId: String, bridge: TrailerBridge): WebView? = runCatching {
    WebView(context).apply {
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.mediaPlaybackRequiresUserGesture = false
        // Keys go to the screen around the page, which turns them into play, pause and skip.
        isFocusable = false
        // No layer type is set here. Drawing the page into a layer of its own leaves the picture
        // black on a Fire TV, with only the sound coming through.
        setBackgroundColor(android.graphics.Color.BLACK)
        webChromeClient = WebChromeClient()
        webViewClient = TrailerLoads(bridge)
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

/** What the trailer is doing, shown until it plays so the screen is never black without a reason. */
@Composable
private fun BoxScope.TrailerStatus(text: String) {
    Text(
        text,
        modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 48.dp)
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
    val bridge = remember(videoId) { TrailerBridge(onEnded = onDone) }
    // A trailer that cannot be shown here goes to the YouTube app or a browser. With neither on the
    // device, the reason stays on screen.
    bridge.onFailed = { reason ->
        if (DeviceModes.openWeb(context, youtubeWatchAddress(videoId))) {
            onDone()
        } else {
            bridge.note("$reason. No app on this device can open the trailer either.")
        }
    }
    val view = remember(videoId) { trailerView(context, videoId, bridge) }
    LaunchedEffect(videoId) {
        music.pause()
        if (view == null) bridge.onFailed("This device has no web view to show YouTube in")
        runCatching { focus.requestFocus() }
    }
    DisposableEffect(view) { onDispose { view?.destroy() } }
    Box(
        Modifier.fillMaxSize().background(Color.Black).onSizeChanged { pointer.bounds = it }
            .focusRequester(focus).onPreviewKeyEvent { trailerKey(it, view, pointer) }.focusable(),
    ) {
        if (view != null) AndroidView(factory = { view }, modifier = Modifier.fillMaxSize())
        if (bridge.steps.isNotEmpty()) TrailerStatus(bridge.steps.joinToString("\n"))
        pointer.at?.let { PointerDot(it) }
        TrailerHint(pointing = pointer.at != null)
    }
}
