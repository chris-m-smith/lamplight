package com.etducky.lamplight.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.etducky.lamplight.data.FRAME_RATE_LIMITS
import com.etducky.lamplight.data.HEIGHT_LIMITS
import com.etducky.lamplight.data.Item
import com.etducky.lamplight.data.TrackChoice
import com.etducky.lamplight.data.foldLabel
import com.etducky.lamplight.data.foldsUp
import com.etducky.lamplight.data.shownChoices
import com.etducky.lamplight.data.streamsOf
import com.etducky.lamplight.ui.Ink
import com.etducky.lamplight.ui.Mist
import com.etducky.lamplight.ui.ToggleChip
import com.etducky.lamplight.data.nudged
import com.etducky.lamplight.data.timingLabel

private const val PANEL_ALPHA = 0.97f

/**
 * Options shown over the video: the audio track, subtitles, how the picture is fitted to the screen, which
 * version of the title, and limits on its resolution and frame rate. Picking the option already in effect just closes the panel.
 */
@Composable
fun PlayerOptions(
    item: Item,
    choice: TrackChoice,
    clock: String,
    frameRates: Boolean,
    subtitles: List<SubtitleOption>,
    details: Toggle,
    timing: AudioTiming,
    onPick: (TrackChoice) -> Unit,
) {
    val stage = LocalVideoStage.current
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        stage.yieldFocus()
        first.requestFocus()
    }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.CenterEnd) {
        Column(
            modifier = Modifier.width(460.dp).fillMaxHeight().background(Ink.copy(alpha = PANEL_ALPHA)).padding(32.dp)
                .focusRequester(first).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            Text("Options", style = MaterialTheme.typography.headlineSmall)
            Text(clock, color = Mist)
            val audio = item.streamsOf(choice.version).filter { it.type == "Audio" }
            if (audio.size > 1) {
                OptionColumn("Audio", audio.map { it.label to it.index }, choice.audioIndex) { onPick(choice.copy(audioIndex = it)) }
            }
            if (subtitles.isNotEmpty()) {
                val places = subtitles.withIndex().map { (place, option) -> option.label to place }
                OptionColumn("Subtitles", places, subtitles.indexOfFirst { it.selected }) { subtitles[it].pick() }
            }
            OptionColumn("Picture size", PictureFit.entries.map { it.label to it }, stage.pictureShown) { stage.picture = it }
            OptionRow("Resolution", limitChoices(HEIGHT_LIMITS, "p"), choice.maxHeight) { onPick(choice.copy(maxHeight = it)) }
            if (frameRates) {
                OptionRow("Frame rate", limitChoices(FRAME_RATE_LIMITS, " fps"), choice.maxFrameRate) {
                    onPick(choice.copy(maxFrameRate = it))
                }
            }
            if (item.mediaSources.size > 1) {
                // Audio and subtitle streams differ between versions, so those picks start over.
                OptionColumn("Version", item.mediaSources.map { it.label to it.id }, versionOf(item, choice)) {
                    onPick(TrackChoice(version = it, maxHeight = choice.maxHeight, maxFrameRate = choice.maxFrameRate))
                }
            }
            TimingRow(timing)
            OptionRow("Playback details", listOf("Hidden" to false, "Shown" to true), details.on, details.onChange)
            Text("Subtitles, picture size and sound timing change at once. Picture size lasts for this title. Sound timing is kept for this title until the app closes. Other changes restart the picture for a moment. Default languages are set on the Profiles screen.", color = Mist)
        }
    }
}

/** A setting that is on or off, and what to do when it changes. */
class Toggle(val on: Boolean, val onChange: (Boolean) -> Unit)

/** The sound delay in milliseconds, positive for later, and what to do when it changes. */
class AudioTiming(val delayMs: Int, val onChange: (Int) -> Unit)

/** Moves the sound against the picture in small steps, to line up sound that is out of step. */
@Composable
private fun TimingRow(timing: AudioTiming) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Sound timing", color = Mist)
        Text(timingLabel(timing.delayMs))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ToggleChip("Earlier", false) { timing.onChange(nudged(timing.delayMs, -1)) }
            ToggleChip("Later", false) { timing.onChange(nudged(timing.delayMs, 1)) }
            ToggleChip("Reset", false) { timing.onChange(0) }
        }
    }
}

private fun limitChoices(limits: List<Int>, unit: String): List<Pair<String, Int>> =
    listOf("Original" to 0) + limits.map { "$it$unit" to it }

/** No version picked means the first one the server lists. */
private fun versionOf(item: Item, choice: TrackChoice): String =
    choice.version.ifEmpty { item.mediaSources.first().id }

@Composable
private fun <T> OptionRow(title: String, choices: List<Pair<String, T>>, current: T, onPick: (T) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, color = Mist)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            choices.forEach { (label, value) -> ToggleChip(label, value == current) { onPick(value) } }
        }
    }
}

/**
 * A list of choices, one to a line. A long list is folded up to the choice in effect, with a button
 * that opens it, so the options below stay within reach. Picking from an opened list folds it again.
 */
@Composable
private fun <T> OptionColumn(title: String, choices: List<Pair<String, T>>, current: T, onPick: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, color = Mist)
        if (foldsUp(choices.size)) ToggleChip(foldLabel(open, choices.size), false) { open = !open }
        shownChoices(choices, open) { it.second == current }.forEach { (label, value) ->
            ToggleChip(label, value == current) {
                open = false
                onPick(value)
            }
        }
    }
}
