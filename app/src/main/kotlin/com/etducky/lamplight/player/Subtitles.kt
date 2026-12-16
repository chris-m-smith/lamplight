package com.etducky.lamplight.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.produceState
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import com.etducky.lamplight.data.subtitleName

/** One choice of subtitles for the options panel: a track the player holds, or none. */
class SubtitleOption(val label: String, val selected: Boolean, val pick: () -> Unit)

/**
 * The subtitles that can be shown for what is playing, with a choice of none first. Empty when the
 * title has no subtitles. Picking one takes effect at once, with no restart.
 */
fun subtitleOptions(player: Player): List<SubtitleOption> {
    val tracks = player.currentTracks.groups.filter { it.type == C.TRACK_TYPE_TEXT }.flatMap { group ->
        (0 until group.length).filter { group.isTrackSupported(it) }.map { index -> group to index }
    }
    val shown = tracks.withIndex().map { (place, track) ->
        val (group, index) = track
        val format = group.getTrackFormat(index)
        SubtitleOption(subtitleName(format.label, format.language, place), group.isTrackSelected(index)) { player.showSubtitles(group, index) }
    }
    val off = SubtitleOption("Off", shown.firstOrNull { it.selected } == null) { player.hideSubtitles() }
    return if (shown.isEmpty()) emptyList() else listOf(off) + shown
}

private fun Player.showSubtitles(group: Tracks.Group, index: Int) {
    trackSelectionParameters = trackSelectionParameters.buildUpon()
        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
        .setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, index))
        .build()
}

private fun Player.hideSubtitles() {
    trackSelectionParameters = trackSelectionParameters.buildUpon()
        .clearOverridesOfType(C.TRACK_TYPE_TEXT)
        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
        .build()
}

/** The subtitle choices, kept up to date as the player finds tracks and as one is picked. */
@Composable
fun rememberSubtitleOptions(player: Player): State<List<SubtitleOption>> = produceState(subtitleOptions(player), player) {
    val listener = object : Player.Listener {
        override fun onTracksChanged(tracks: Tracks) {
            value = subtitleOptions(player)
        }
    }
    player.addListener(listener)
    awaitDispose { player.removeListener(listener) }
}
