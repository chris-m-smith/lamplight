package com.etducky.lamplight

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.TextView
import com.etducky.lamplight.data.TRAILER_ORIGIN
import com.etducky.lamplight.data.trailerPage
import com.etducky.lamplight.data.youtubeWatchAddress
import java.io.ByteArrayInputStream

private const val VIDEO = "video"
private const val MAX_STEPS = 5
private const val STATUS_TEXT_SP = 18f
private const val STATUS_PADDING = 28
private const val STATUS_BOTTOM = 56
private const val STATUS_BACKGROUND = 0xE610131A.toInt()
private val OWN_HOST = TRAILER_ORIGIN.substringAfter("://")

/** What each remote key asks the page to do. The page defines toggle() and skip(seconds). */
private val TRAILER_KEYS: Map<Int, String> = mapOf(
    KeyEvent.KEYCODE_DPAD_CENTER to "toggle()",
    KeyEvent.KEYCODE_ENTER to "toggle()",
    KeyEvent.KEYCODE_NUMPAD_ENTER to "toggle()",
    KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE to "toggle()",
    KeyEvent.KEYCODE_MEDIA_PLAY to "toggle()",
    KeyEvent.KEYCODE_MEDIA_PAUSE to "toggle()",
    KeyEvent.KEYCODE_DPAD_LEFT to "skip(-10)",
    KeyEvent.KEYCODE_MEDIA_REWIND to "skip(-10)",
    KeyEvent.KEYCODE_DPAD_RIGHT to "skip(10)",
    KeyEvent.KEYCODE_MEDIA_FAST_FORWARD to "skip(10)",
)

/** What to say for each state YouTube's player reports. Nothing is said while it plays. */
private val PLAYER_STATES: Map<Int, String?> = mapOf(
    -1 to "Waiting for YouTube to start the trailer. Press Select if it does not start.",
    1 to null,
    2 to "Paused.",
    3 to "Buffering.",
    5 to "Press Select to play.",
)

/**
 * A YouTube trailer in YouTube's embedded player, filling the screen. Select plays and pauses, left
 * and right skip ten seconds, and Back returns to the title. A trailer that cannot be shown here is
 * handed to the YouTube app or a browser.
 *
 * It is a screen of its own, holding nothing but the web view, because that is the arrangement web
 * views are built for. Inside the rest of the interface a Fire TV played the sound with no picture.
 */
class TrailerActivity : Activity() {
    private var page: WebView? = null
    private lateinit var status: TextView
    private val steps = ArrayDeque(listOf("Opening the trailer."))
    private val videoId: String get() = intent.getStringExtra(VIDEO).orEmpty()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        (applicationContext as LamplightApp).music.pause()
        status = statusLine()
        page = trailerView()
        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        page?.let { root.addView(it, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT)) }
        val place = FrameLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL)
        place.bottomMargin = STATUS_BOTTOM
        root.addView(status, place)
        setContentView(root)
        showSteps()
        if (page == null) failed("This device has no web view to show YouTube in")
    }

    private fun statusLine() = TextView(this).apply {
        setTextColor(Color.WHITE)
        textSize = STATUS_TEXT_SP
        gravity = Gravity.CENTER
        setBackgroundColor(STATUS_BACKGROUND)
        setPadding(STATUS_PADDING, STATUS_PADDING / 2, STATUS_PADDING, STATUS_PADDING / 2)
    }

    /** Null when the device has no web view to show the page in. */
    @SuppressLint("SetJavaScriptEnabled")
    private fun trailerView(): WebView? = runCatching {
        WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            // Keys go to this screen, which turns them into play, pause and skip.
            isFocusable = false
            setBackgroundColor(Color.BLACK)
            webChromeClient = WebChromeClient()
            webViewClient = Loads()
            addJavascriptInterface(Bridge(), "Lamplight")
            loadDataWithBaseURL(TRAILER_ORIGIN, trailerPage(videoId), "text/html", "utf-8", null)
        }
    }.getOrNull()

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val command = TRAILER_KEYS[event.keyCode] ?: return super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_DOWN) page?.evaluateJavascript(command, null)
        return true
    }

    /** Leaving the screen for any reason ends the trailer, so its sound never carries on unseen. */
    override fun onStop() {
        super.onStop()
        finish()
    }

    override fun onDestroy() {
        page?.destroy()
        page = null
        super.onDestroy()
    }

    /** Keeps the last few things that happened, newest last. Null means the trailer is playing. */
    private fun note(text: String?) {
        if (text == null) steps.clear() else steps.addLast(text)
        while (steps.size > MAX_STEPS) steps.removeFirst()
        showSteps()
    }

    private fun showSteps() {
        status.text = steps.joinToString("\n")
        status.visibility = if (steps.isEmpty()) View.GONE else View.VISIBLE
    }

    /** With no other app to open the trailer, the reason stays on screen. */
    private fun failed(reason: String) {
        if (DeviceModes.openWeb(this, youtubeWatchAddress(videoId))) finish() else note("$reason. No app on this device can open the trailer either.")
    }

    /** The page's messages. The page calls these off the main thread, so they are posted to it. */
    private inner class Bridge {
        @JavascriptInterface
        fun status(text: String) = runOnUiThread { note(text) }

        @JavascriptInterface
        fun state(code: Int) = runOnUiThread { if (code in PLAYER_STATES) note(PLAYER_STATES[code]) }

        @JavascriptInterface
        fun ended() = runOnUiThread { finish() }

        @JavascriptInterface
        fun failed(reason: String) = runOnUiThread { this@TrailerActivity.failed(reason) }
    }

    /** Puts a page that could not be loaded into words, so a black screen always comes with a reason. */
    private inner class Loads : WebViewClient() {
        // The page's own address only says which app is asking. Nothing lives there, so anything the
        // web view goes looking for at it, such as a page icon, is answered here with nothing.
        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
            if (request.url.host == OWN_HOST) WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0))) else null

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (request.url.host != OWN_HOST) note("Could not load ${request.url.host}: ${error.description}")
        }

        override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
            if (request.url.host != OWN_HOST) note("${request.url.host} answered ${response.statusCode}.")
        }
    }

    companion object {
        fun open(context: Context, videoId: String) {
            context.startActivity(Intent(context, TrailerActivity::class.java).putExtra(VIDEO, videoId))
        }
    }
}
