package com.etducky.lamplight.player

import android.graphics.Color
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import androidx.media3.ui.DefaultTimeBar
import androidx.media3.ui.R
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.PlayerView

/**
 * The one video view, placed in the activity underneath the interface instead of inside it.
 * Some televisions do not show a video surface that is nested in the interface's own drawing,
 * so the interface turns see-through while [showing] and the picture is seen through it.
 */
@OptIn(UnstableApi::class)
class VideoStage(private val view: PlayerView, private val front: View) {
    var showing by mutableStateOf(false)
        private set

    /** How the picture is fitted to the screen. Changing it takes effect at once, with no restart. */
    var picture: PictureFit = PictureFit.ORIGINAL
        set(value) {
            field = value
            pictureShown = value
            view.resizeMode = value.mode
            view.videoSurfaceView?.apply {
                scaleX = value.zoom
                scaleY = value.zoom
            }
        }

    /** The same value, readable by the interface so the options panel marks the one in effect. */
    var pictureShown by mutableStateOf(PictureFit.ORIGINAL)
        private set

    /** Sees every remote button before the player does while a video is up. True means the button was used. */
    var keys: ((KeyEvent) -> Boolean)? = null

    init {
        styleControls()
        view.setShowSubtitleButton(true)
        view.setBackgroundColor(Color.BLACK)
        view.isFocusable = true
        view.isFocusableInTouchMode = true
        view.visibility = View.GONE
    }

    /**
     * [onNext] is what the controls' next button does. Without it the button is left out, since a
     * single title has nothing to move on to and the button would only sit there greyed out.
     */
    fun show(player: Player, onNext: (() -> Unit)?, onControls: (Boolean) -> Unit) {
        view.setControllerVisibilityListener(PlayerView.ControllerVisibilityListener { onControls(it == View.VISIBLE) })
        view.setShowNextButton(onNext != null)
        view.player = if (onNext == null) player else WithNext(player, onNext)
        view.visibility = View.VISIBLE
        view.keepScreenOn = true
        showing = true
        focus()
    }

    fun onKey(event: KeyEvent): Boolean = showing && keys?.invoke(event) == true

    fun hideControls() = view.hideController()

    /** Hands the remote to the interface, for a panel drawn over the video. */
    fun yieldFocus() {
        view.hideController()
        front.requestFocus()
    }

    fun hide() {
        keys = null
        view.setControllerVisibilityListener(null as PlayerView.ControllerVisibilityListener?)
        view.player = null
        view.keepScreenOn = false
        view.visibility = View.GONE
        showing = false
        front.requestFocus()
    }

    fun focus() {
        view.post { view.requestFocus() }
    }

    /**
     * Makes the stock controls easier to follow with a remote. The button in focus grows, the
     * rewind and fast-forward buttons get the same lamp-yellow frame as the rest, and the time bar
     * is lamp yellow and moves five seconds for each press of Left or Right.
     */
    private fun styleControls() {
        focusable(view).forEach { button ->
            button.setOnFocusChangeListener { changed, focused ->
                val scale = if (focused) FOCUS_SCALE else 1f
                changed.animate().scaleX(scale).scaleY(scale).setDuration(FOCUS_MS).start()
            }
        }
        // These two carry their icon as their background, so the frame goes in front of it.
        listOf(R.id.exo_rew_with_amount, R.id.exo_ffwd_with_amount).forEach { id ->
            view.findViewById<View>(id)?.foreground = view.context.getDrawable(com.etducky.lamplight.R.drawable.player_focus)
        }
        view.findViewById<DefaultTimeBar>(R.id.exo_progress)?.apply {
            setKeyTimeIncrement(BAR_STEP_MS)
            setPlayedColor(LAMP)
            setScrubberColor(LAMP)
        }
    }

    private fun focusable(root: View): List<View> {
        val group = root as? ViewGroup
        val children = (0 until (group?.childCount ?: 0)).flatMap { focusable(group!!.getChildAt(it)) }
        return if (root.isFocusable && root !== view && root !is DefaultTimeBar) children + root else children
    }
}

/** The same player, with the next button of the controls switched on and given something to do. */
@OptIn(UnstableApi::class)
private class WithNext(player: Player, private val onNext: () -> Unit) : ForwardingPlayer(player) {
    override fun getAvailableCommands(): Player.Commands =
        super.getAvailableCommands().buildUpon().add(Player.COMMAND_SEEK_TO_NEXT).build()

    override fun isCommandAvailable(command: Int): Boolean =
        command == Player.COMMAND_SEEK_TO_NEXT || super.isCommandAvailable(command)

    override fun seekToNext() = onNext()
}

private const val FOCUS_SCALE = 1.2f
private const val FOCUS_MS = 120L
private const val BAR_STEP_MS = 5_000L
private val LAMP = Color.rgb(0xF2, 0xB4, 0x5C)

val LocalVideoStage = staticCompositionLocalOf<VideoStage> { error("No video stage") }
