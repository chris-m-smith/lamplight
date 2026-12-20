package com.etducky.lamplight.player

import android.content.Context
import android.view.View
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.ui.PlayerView
import com.etducky.lamplight.LamplightApp
import com.etducky.lamplight.data.MediaServer
import com.etducky.lamplight.data.PlaybackEvent
import com.etducky.lamplight.data.PlaybackReport
import com.etducky.lamplight.data.shiftedClockUs
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val PROGRESS_INTERVAL_MS = 10_000L

/** A player whose every request carries the server's sign-in headers, so stream URLs never contain a token. */
@OptIn(UnstableApi::class)
fun buildPlayer(context: Context, headers: Map<String, String>, delay: AudioDelay = AudioDelay()): ExoPlayer {
    val http = DefaultHttpDataSource.Factory()
        .setAllowCrossProtocolRedirects(true)
        .setDefaultRequestProperties(headers)
    val sources = DefaultMediaSourceFactory(context).setDataSourceFactory(DefaultDataSource.Factory(context, http))
    // Try a second decoder when the first one fails, and attempt video the device only partly claims to support.
    // The bundled software sound decoder is used for sound the device has no decoder of its own for.
    val renderers = DelayedRenderers(context, delay)
        .setEnableDecoderFallback(true)
        .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON)
    val selector = DefaultTrackSelector(context).apply {
        setParameters(buildUponParameters().setExceedRendererCapabilitiesIfNecessary(true))
    }
    return ExoPlayer.Builder(context, renderers)
        .setTrackSelector(selector)
        .setMediaSourceFactory(sources)
        .setAudioAttributes(AudioAttributes.DEFAULT, true)
        .setSeekBackIncrementMs(BUTTON_SEEK_MS)
        .setSeekForwardIncrementMs(BUTTON_SEEK_MS)
        .build()
}

/** How far the sound is moved against the picture. It can change while the title plays. */
class AudioDelay {
    @Volatile var ms: Int = 0
}

/** The stock renderers, with every audio renderer playing through a sink that applies [delay]. */
@OptIn(UnstableApi::class)
private class DelayedRenderers(context: Context, private val delay: AudioDelay) : DefaultRenderersFactory(context) {
    override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink? =
        super.buildAudioSink(context, enableFloatOutput, enableAudioTrackPlaybackParams)?.let { DelayedSink(it, delay) }
}

/**
 * The sound sets the clock the pictures follow. Reporting its time moved ahead by the delay shows
 * each picture that much sooner against the sound, which is the same as playing the sound later.
 */
@OptIn(UnstableApi::class)
private class DelayedSink(sink: AudioSink, private val delay: AudioDelay) : ForwardingAudioSink(sink) {
    override fun getCurrentPositionUs(sourceEnded: Boolean): Long {
        val heard = super.getCurrentPositionUs(sourceEnded)
        return if (heard == AudioSink.CURRENT_POSITION_NOT_SET) heard else shiftedClockUs(heard, delay.ms)
    }
}

/** How far the rewind and fast-forward buttons move. The time bar moves in finer steps. */
private const val BUTTON_SEEK_MS = 10_000L

/** The stock Media3 view supplies the D-pad transport controls and the audio and subtitle menus. */
@OptIn(UnstableApi::class)
fun playerView(context: Context, player: Player, onControls: (Boolean) -> Unit = {}): PlayerView = PlayerView(context).apply {
    this.player = player
    setControllerVisibilityListener(PlayerView.ControllerVisibilityListener { onControls(it == View.VISIBLE) })
    setShowSubtitleButton(true)
    keepScreenOn = true
    isFocusable = true
    isFocusableInTouchMode = true
    post { requestFocus() }
}

/**
 * Switches to the audio stream at [ordinal] among the file's audio streams once the player has read
 * them. It acts once, so a later pick from the player's own audio menu is left alone. A stream with
 * a single audio track, such as one the server converted, already carries the picked audio.
 */
fun audioPicker(player: Player, ordinal: Int) = object : Player.Listener {
    private var done = false

    override fun onTracksChanged(tracks: Tracks) {
        val audio = tracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
        val wanted = audio.getOrNull(ordinal)?.takeIf { !done && audio.size > 1 } ?: return
        done = true
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setOverrideForType(TrackSelectionOverride(wanted.mediaTrackGroup, 0))
            .build()
    }
}

/** Reports the start, then a progress update every few seconds until the caller is cancelled. */
suspend fun reportWhilePlaying(api: MediaServer, current: () -> PlaybackReport) {
    quietly { api.report(PlaybackEvent.START, current()) }
    while (true) {
        delay(PROGRESS_INTERVAL_MS)
        quietly { api.report(PlaybackEvent.PROGRESS, current()) }
    }
}

/** Sent from the app scope because the screen that was playing is already gone. */
fun LamplightApp.reportStopped(report: PlaybackReport) {
    scope.launch { quietly { api.report(PlaybackEvent.STOPPED, report) } }
}

/** A failed report must never interrupt playback. */
private suspend fun quietly(block: suspend () -> Unit) {
    runCatching { block() }
}
