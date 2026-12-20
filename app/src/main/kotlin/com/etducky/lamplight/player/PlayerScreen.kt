package com.etducky.lamplight.player

import android.net.Uri
import androidx.annotation.OptIn
import android.view.KeyEvent
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.etducky.lamplight.data.DeviceCodecs
import com.etducky.lamplight.data.ExternalSubtitle
import com.etducky.lamplight.data.Item
import com.etducky.lamplight.data.isEpisode
import com.etducky.lamplight.data.playingFacts
import com.etducky.lamplight.data.neighbourChannel
import com.etducky.lamplight.data.PlaybackReport
import com.etducky.lamplight.LamplightApp
import com.etducky.lamplight.data.StreamPlan
import com.etducky.lamplight.data.TICKS_PER_MS
import com.etducky.lamplight.data.TrackChoice
import com.etducky.lamplight.data.playbackClock
import com.etducky.lamplight.data.playbackProblem
import com.etducky.lamplight.data.positionText
import com.etducky.lamplight.data.seekStepMs
import com.etducky.lamplight.data.seekTarget
import com.etducky.lamplight.data.streamsOf
import com.etducky.lamplight.data.withDefaults
import com.etducky.lamplight.data.title
import com.etducky.lamplight.ui.Ink
import com.etducky.lamplight.ui.Load
import com.etducky.lamplight.ui.LoadView
import com.etducky.lamplight.ui.Message
import com.etducky.lamplight.ui.Mist
import com.etducky.lamplight.ui.LocalIsTv
import com.etducky.lamplight.ui.PillButton
import com.etducky.lamplight.ui.app
import com.etducky.lamplight.ui.initialFocus
import com.etducky.lamplight.ui.rememberLoad
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.foundation.layout.widthIn
import com.etducky.lamplight.data.playbackNotice
import com.etducky.lamplight.data.triesConversion
import com.etducky.lamplight.data.waitingFor
import com.etducky.lamplight.data.codecsFor
import com.etducky.lamplight.data.containerOf
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import java.time.Instant
import java.time.ZoneId
import java.util.Locale

private const val POSITION_POLL_MS = 500L
private const val SEEK_READOUT_MS = 1500L
private const val COUNTDOWN_SECONDS = 10
private const val ONE_SECOND_MS = 1000L
private const val WAIT_BEFORE_NOTICE_MS = 4000L
private const val WAIT_CHECK_MS = 500L
private const val OPTIONS_HINT = "Audio, subtitles, picture size, resolution and frame rate: pick the gear, press Menu, or press Up once these controls have gone."

private val TOP_SCRIM = Brush.verticalGradient(listOf(Ink.copy(alpha = 0.85f), Color.Transparent))

private data class PlayerData(val item: Item, val plan: StreamPlan?, val intro: LongRange?, val choice: TrackChoice)

/** Plays a movie, episode, recording or live channel. Episodes roll on to the next one. */
@Composable
fun PlayerScreen(
    itemId: String,
    startTicks: Long,
    choice: TrackChoice,
    onFinished: () -> Unit,
    onPlayNext: (String) -> Unit,
) {
    val app = app()
    val context = LocalContext.current
    // Starts as what was picked on the detail page. It changes when the original file turns out not to
    // play here, and when something is picked in the player's options. Either way the stream is asked for again.
    var picked by remember(itemId) { mutableStateOf(choice) }
    var startAt by rememberSaveable(itemId) { mutableLongStateOf(startTicks) }
    val stage = LocalVideoStage.current
    // A picture size is picked for one title. The next title starts as it was made.
    DisposableEffect(itemId) {
        stage.picture = PictureFit.ORIGINAL
        onDispose {}
    }
    val load by rememberLoad(itemId, picked) {
        app.playlists.stream(itemId)?.let { (channel, plan) -> PlayerData(channel, plan, null, picked) } ?: coroutineScope {
            val loaded = app.api.item(itemId)
            // A file the player cannot open is sent for repackaging from the start, with no failed attempt first.
            val codecs = codecsFor(picked.convert, loaded.containerOf(picked.version), deviceCodecs(context))
            // Streams not picked by hand follow the viewer's default languages before the server is asked.
            val wanted = picked.withDefaults(loaded.streamsOf(picked.version), app.session.trackDefaults)
            val plan = async { app.api.playbackPlan(itemId, codecs, wanted) }
            val intro = async { app.api.introRange(loaded) }
            PlayerData(loaded, plan.await(), intro.await(), wanted)
        }
    }
    LoadView(load) { data ->
        var ended by remember { mutableStateOf(false) }
        when {
            data.plan == null -> Message("The server offered no playable stream.")
            ended -> UpNext(data.item, onPlayNext, onFinished)
            // Keyed on the choice as well, so asking again always starts a new player, even for the same stream.
            else -> key(data.plan, data.choice) {
                val leave = Leave(onEnded = { ended = true }, onZap = channelZap(app.channelLineup, itemId, onPlayNext))
                Playback(data.item, data.plan, data.intro, startAt, data.choice, leave) { wanted, positionTicks ->
                    startAt = positionTicks
                    picked = wanted
                }
            }
        }
    }
}

@OptIn(UnstableApi::class)
@Composable
private fun Playback(
    item: Item,
    plan: StreamPlan,
    intro: LongRange?,
    startTicks: Long,
    choice: TrackChoice,
    leave: Leave,
    onChoice: (TrackChoice, positionTicks: Long) -> Unit,
) {
    val onEnded = leave.onEnded
    val app = app()
    val context = LocalContext.current
    val stage = LocalVideoStage.current
    val delay = rememberAudioDelay(item)
    val player = remember {
        app.music.stop()
        buildPlayer(context, app.headersFor(plan), delay).apply { start(plan, startTicks) }
    }
    var error by remember { mutableStateOf<String?>(null) }
    var controlsShown by remember { mutableStateOf(false) }
    var decoder by remember { mutableStateOf("") }
    var optionsOpen by remember { mutableStateOf(false) }
    var lastSeek by remember { mutableLongStateOf(0L) }
    var details by remember { mutableStateOf(app.session.playbackDetails) }
    val series by seriesOf(item)
    val restartWith = { wanted: TrackChoice -> onChoice(wanted, player.currentPosition * TICKS_PER_MS) }

    DisposableEffect(player) {
        // A problem with a stream is answered once by switching to a fully converted stream at the same
        // position. A problem with that one has no further fallback, so it is shown.
        val listener = playerListener(plan.local, onEnded = onEnded) { problem ->
            error = playbackNotice(problem, plan, choice)
            if (triesConversion(plan, choice)) restartWith(choice.copy(convert = true))
        }
        val decoderWatch = decoderListener { decoder = it }
        val audioPick = audioPicker(player, plan.audioOrdinal)
        player.addListener(listener)
        player.addListener(audioPick)
        player.addAnalyticsListener(decoderWatch)
        stage.show(player, stepsFor(item, leave)) { shown -> controlsShown = shown }
        stage.keys = { event ->
            skipsIntro(event, introOffered(intro, player.currentPosition, controlsShown, optionsOpen)) { player.skipPast(intro) } ||
                zaps(event, controlsShown, optionsOpen, leave.onZap) ||
                playerKey(event, optionsOpen, controlsShown, player, onOptions = { optionsOpen = true }, onSeek = { lastSeek = it })
        }
        stage.onOptions = { optionsOpen = true }
        onDispose {
            stage.hide(player)
            player.removeAnalyticsListener(decoderWatch)
            player.removeListener(audioPick)
            app.reportEnd(plan, report(plan, player))
            app.browseCache.markStale()
            player.removeListener(listener)
            player.release()
        }
    }
    LaunchedEffect(player) { app.reportPlaying(plan) { report(plan, player) } }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { player.pause() }

    val position by positionOf(player)
    val clock by clockOf(player)
    val waiting by waitingNotice(player, plan)
    val subtitles by rememberSubtitleOptions(player)
    Box(Modifier.fillMaxSize()) {
        if (controlsShown) {
            TitleOverlay(item, playingFacts(item, series), detailsLine(details, plan, player, decoder), clock) { optionsOpen = true }
        }
        SeekLayer(lastSeek, controlsShown, positionText(position, player.duration), clock)
        if (introOffered(intro, position, controlsShown, optionsOpen)) SkipIntroButton(onSkip = { player.skipPast(intro) })
        ChannelBanner(item.name.takeIf { leave.onZap != null })
        (error ?: waiting)?.let { Notice(it) }
        val detailsToggle = Toggle(details) {
            details = it
            app.session.playbackDetails = it
        }
        val panel = PanelState(clock, subtitles, optionsOpen, controlsShown, detailsToggle, timingOf(item, delay))
        OptionsLayer(item, choice, panel, onClose = { optionsOpen = false }, onPick = restartWith)
    }
}

/**
 * The options panel and the Back button's part in it. Back closes whatever is drawn over the
 * picture first. Only a bare picture leaves the player.
 */
@Composable
private fun OptionsLayer(
    item: Item,
    choice: TrackChoice,
    panel: PanelState,
    onClose: () -> Unit,
    onPick: (TrackChoice) -> Unit,
) {
    val (clock, subtitles, open, controlsShown) = panel
    val stage = LocalVideoStage.current
    val close = {
        onClose()
        stage.focus()
    }
    BackHandler(enabled = controlsShown && !open) { stage.hideControls() }
    BackHandler(enabled = open, onBack = close)
    if (open) {
        PlayerOptions(item, choice, clock, app().api.limitsFrameRate, subtitles, panel.details, panel.timing) { wanted ->
            if (wanted == choice) close() else onPick(wanted)
        }
    }
}

/** What the options panel shows that comes from the player and the screen around it. */
private data class PanelState(
    val clock: String,
    val subtitles: List<SubtitleOption>,
    val open: Boolean,
    val controlsShown: Boolean,
    val details: Toggle,
    val timing: AudioTiming,
)

/** The sound delay for [item], starting from the one used the last time it played since the app opened. */
@Composable
private fun rememberAudioDelay(item: Item): AudioDelay {
    val app = app()
    return remember(item.id) { AudioDelay().apply { ms = app.audioDelays[item.id] ?: 0 } }
}

/** The sound delay as the options panel shows it. A change takes effect at once and is kept for the title. */
@Composable
private fun timingOf(item: Item, delay: AudioDelay): AudioTiming {
    val app = app()
    var shown by remember(delay) { mutableIntStateOf(delay.ms) }
    return AudioTiming(shown) {
        shown = it
        delay.ms = it
        app.audioDelays[item.id] = it
    }
}

/**
 * The series an episode belongs to, for the rating and studio an episode often leaves out.
 * Null for anything else, and while it loads or when the server does not answer.
 */
@Composable
private fun seriesOf(item: Item): State<Item?> {
    val api = app().api
    val id = item.seriesId.takeIf { item.isEpisode }
    return produceState<Item?>(null, id) { value = id?.let { runCatching { api.item(it) }.getOrNull() } }
}

private fun streamSource(plan: StreamPlan): String = when {
    plan.local -> "Playlist channel"
    plan.isTranscode -> "Converted by the server"
    else -> listOfNotNull("Original file", plan.container).joinToString(", ")
}

// A playlist channel has nothing to do with the media server: no sign-in is sent to it, and nothing about it is reported.

private fun LamplightApp.headersFor(plan: StreamPlan): Map<String, String> =
    if (plan.local) plan.headers else api.streamHeaders

private suspend fun LamplightApp.reportPlaying(plan: StreamPlan, current: () -> PlaybackReport) {
    if (!plan.local) reportWhilePlaying(api, current)
}

private fun LamplightApp.reportEnd(plan: StreamPlan, report: PlaybackReport) {
    if (!plan.local) reportStopped(report)
}

/** Menu opens the options at any time. Up opens them while the player's own controls are out of the way. */
/**
 * What a remote button does while a video is up, before the stock controls get it: open the
 * options, or move through the title. True means the button was used here.
 */
private fun playerKey(
    event: KeyEvent,
    optionsOpen: Boolean,
    controlsShown: Boolean,
    player: Player,
    onOptions: () -> Unit,
    onSeek: (Long) -> Unit,
): Boolean {
    if (optionsOpen) return false
    if (opensOptions(event, controlsShown)) {
        onOptions()
        return true
    }
    val moved = seeks(event, controlsShown, player)
    if (moved) onSeek(event.eventTime)
    return moved
}

/** The ways out of a title while it plays: reaching its end, and for a channel, stepping to the one before or after. */
private class Leave(val onEnded: () -> Unit, val onZap: ((Int) -> Unit)?)

/** Stepping between channels, offered when the one playing is in the list Live TV last showed and is not alone there. */
private fun channelZap(lineup: List<String>, id: String, play: (String) -> Unit): ((Int) -> Unit)? {
    if (neighbourChannel(lineup, id, 1) == null) return null
    return { step -> neighbourChannel(lineup, id, step)?.let(play) }
}

/**
 * What the next and previous buttons of the controls do. On a channel they change channel. An
 * episode's next button ends it, which leads on to the episode after. Anything else has no next button.
 */
private fun stepsFor(item: Item, leave: Leave): StageSteps {
    val zap = leave.onZap
    return when {
        zap != null -> StageSteps(next = { zap(1) }, previous = { zap(-1) })
        item.isEpisode -> StageSteps(next = leave.onEnded)
        else -> StageSteps()
    }
}

private val NEXT_CHANNEL_KEYS = setOf(KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_MEDIA_NEXT)
private val PREVIOUS_CHANNEL_KEYS = setOf(KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_MEDIA_PREVIOUS)

/** Which way a button steps through the channels, or zero. Left and Right only count while nothing is drawn over the picture. */
private fun channelStep(keyCode: Int, covered: Boolean): Int = when {
    keyCode in NEXT_CHANNEL_KEYS -> 1
    keyCode in PREVIOUS_CHANNEL_KEYS -> -1
    covered -> 0
    keyCode == KeyEvent.KEYCODE_DPAD_RIGHT -> 1
    keyCode == KeyEvent.KEYCODE_DPAD_LEFT -> -1
    else -> 0
}

/** Changes channel on the channel buttons, and on Left and Right. True means the button was used. */
private fun zaps(event: KeyEvent, controlsShown: Boolean, optionsOpen: Boolean, onZap: ((Int) -> Unit)?): Boolean {
    val step = channelStep(event.keyCode, controlsShown || optionsOpen)
    if (onZap == null || step == 0) return false
    if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) onZap(step)
    return true
}

private const val BANNER_MS = 5000L

/** Names the channel for a few seconds when it starts, with how to change it. Shown only for a channel that can be stepped from. */
@Composable
private fun BoxScope.ChannelBanner(name: String?) {
    var shown by remember(name) { mutableStateOf(name != null) }
    LaunchedEffect(name) {
        delay(BANNER_MS)
        shown = false
    }
    if (name == null || !shown) return
    Column(
        Modifier.align(Alignment.TopStart).padding(48.dp).background(Ink.copy(alpha = 0.9f), RoundedCornerShape(12.dp)).padding(horizontal = 24.dp, vertical = 14.dp),
    ) {
        Text(name, style = MaterialTheme.typography.headlineSmall)
        if (LocalIsTv.current) Text("Left and right change the channel", color = Mist, style = MaterialTheme.typography.bodySmall)
    }
}

private val SELECT_KEYS = setOf(KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER)

/** Skip intro is offered while the intro plays and neither the controls nor the options are drawn over the picture. */
private fun introOffered(intro: LongRange?, position: Long, controlsShown: Boolean, optionsOpen: Boolean): Boolean =
    intro != null && !controlsShown && !optionsOpen && position in intro

private fun Player.skipPast(intro: LongRange?) {
    if (intro != null) seekTo(intro.last)
}

/** While Skip intro is offered, Select skips. True means the button was used. */
private fun skipsIntro(event: KeyEvent, offered: Boolean, onSkip: () -> Unit): Boolean {
    if (!offered || event.keyCode !in SELECT_KEYS) return false
    if (event.action == KeyEvent.ACTION_UP) onSkip()
    return true
}

private val BACKWARD_KEYS = setOf(KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_MEDIA_REWIND)
private val FORWARD_KEYS = setOf(KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.KEYCODE_MEDIA_FAST_FORWARD)

/**
 * Left and Right move through the title while nothing is drawn over the picture. One press is ten
 * seconds, and holding the button moves faster. With the controls up, the same buttons move
 * between the controls instead. True means the button was used.
 */
private fun seeks(event: KeyEvent, controlsShown: Boolean, player: Player): Boolean {
    val direction = when (event.keyCode) {
        in BACKWARD_KEYS -> -1
        in FORWARD_KEYS -> 1
        else -> return false
    }
    if (controlsShown || !player.isCurrentMediaItemSeekable) return false
    if (event.action == KeyEvent.ACTION_DOWN) {
        player.seekTo(seekTarget(player.currentPosition, player.duration, direction * seekStepMs(event.repeatCount)))
    }
    return true
}

private fun opensOptions(event: KeyEvent, controlsShown: Boolean): Boolean {
    val pressed = event.action == KeyEvent.ACTION_DOWN
    val up = event.keyCode == KeyEvent.KEYCODE_DPAD_UP && !controlsShown
    return pressed && (event.keyCode == KeyEvent.KEYCODE_MENU || up)
}

/**
 * One line on how the stream is being played: where it comes from, its format and size, its
 * dynamic range, and which decoder is showing it. Enough to tell a decoding problem from a server one.
 */
@OptIn(UnstableApi::class)
private fun streamSummary(plan: StreamPlan, video: Format?, decoder: String, frames: Int): String {
    val source = streamSource(plan)
    val picture = video?.let { "${it.codecs ?: it.sampleMimeType.orEmpty()}  ${it.width}x${it.height}     ${dynamicRange(it)}" }
    return listOf(source, picture ?: "no video playing", decoder, "$frames frames shown").filter { it.isNotEmpty() }.joinToString("     ")
}

/** The stream summary when Playback details is on, and nothing when it is off. */
private fun detailsLine(details: Boolean, plan: StreamPlan, player: ExoPlayer, decoder: String): String =
    if (details) streamSummary(plan, player.videoFormat, decoder, framesShown(player)) else ""

/** How many pictures the decoder has handed to the screen. Zero with sound playing means no picture is arriving. */
@OptIn(UnstableApi::class)
private fun framesShown(player: ExoPlayer): Int =
    player.videoDecoderCounters?.also { it.ensureUpdated() }?.renderedOutputBufferCount ?: 0

@OptIn(UnstableApi::class)
private fun dynamicRange(video: Format): String = when {
    video.sampleMimeType == MimeTypes.VIDEO_DOLBY_VISION -> "Dolby Vision"
    video.colorInfo?.colorTransfer == C.COLOR_TRANSFER_ST2084 -> "HDR10"
    video.colorInfo?.colorTransfer == C.COLOR_TRANSFER_HLG -> "HLG"
    else -> "SDR"
}

@OptIn(UnstableApi::class)
private fun decoderListener(onDecoder: (String) -> Unit) = object : AnalyticsListener {
    override fun onVideoDecoderInitialized(
        eventTime: AnalyticsListener.EventTime,
        decoderName: String,
        initializedTimestampMs: Long,
        initializationDurationMs: Long,
    ) = onDecoder(decoderName)
}

/**
 * With the controls up, the top of the screen says what is playing, its rating and who made it.
 * How the stream is played is added when Playback details is on in the options.
 */
@Composable
private fun TitleOverlay(item: Item, facts: String, summary: String, clock: String, onOptions: () -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth().background(TOP_SCRIM).padding(horizontal = 48.dp, vertical = 28.dp),
        horizontalArrangement = Arrangement.spacedBy(24.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(item.title, style = MaterialTheme.typography.headlineMedium)
            if (item.title != item.name) Text(item.name, color = Mist)
            if (facts.isNotEmpty()) Text(facts, style = MaterialTheme.typography.bodyMedium)
            if (summary.isNotEmpty()) Text(summary, color = Mist, style = MaterialTheme.typography.bodySmall)
            if (LocalIsTv.current) Text(OPTIONS_HINT, color = Mist, style = MaterialTheme.typography.bodySmall)
        }
        // A remote opens the options with Menu or Up. A touch screen has neither, so it gets a button.
        if (!LocalIsTv.current) PillButton(onClick = onOptions) { Text("Options") }
        Text(clock, style = MaterialTheme.typography.titleLarge)
    }
}

/**
 * Says what the player is waiting for when a title has not started after a few seconds, so a slow
 * start is explained. It goes away once the title plays, ends or fails.
 */
@Composable
private fun waitingNotice(player: Player, plan: StreamPlan): State<String?> = produceState<String?>(null, player) {
    delay(WAIT_BEFORE_NOTICE_MS)
    while (player.playbackState == Player.STATE_BUFFERING && player.playerError == null) {
        value = waitingFor(plan)
        delay(WAIT_CHECK_MS)
    }
    value = null
}

/** A playback problem, on a panel so it reads over the picture and beside the player's controls. */
@Composable
private fun BoxScope.Notice(text: String) {
    Text(
        text,
        textAlign = TextAlign.Center,
        modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 132.dp).widthIn(max = 720.dp)
            .background(Ink.copy(alpha = 0.92f), RoundedCornerShape(12.dp)).padding(horizontal = 28.dp, vertical = 16.dp),
    )
}

/** Keeps the position readout up for a moment after the last press of Left or Right. */
@Composable
private fun BoxScope.SeekLayer(lastSeek: Long, controlsShown: Boolean, position: String, clock: String) {
    var seeking by remember { mutableStateOf(false) }
    LaunchedEffect(lastSeek) {
        seeking = lastSeek != 0L
        delay(SEEK_READOUT_MS)
        seeking = false
    }
    if (seeking && !controlsShown) SeekReadout(position, clock)
}

/** Shown while moving through the title with the controls hidden: where you are, and the time. */
@Composable
private fun BoxScope.SeekReadout(position: String, clock: String) {
    Column(
        modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 56.dp)
            .background(Ink.copy(alpha = 0.85f), RoundedCornerShape(12.dp)).padding(horizontal = 28.dp, vertical = 14.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(position, style = MaterialTheme.typography.headlineMedium)
        Text(clock, color = Mist)
    }
}

/** The time of day and when the title ends, kept current while the player is open. */
@Composable
private fun clockOf(player: Player): State<String> = produceState("", player) {
    while (true) {
        value = playbackClock(Instant.now(), player.currentPosition, player.duration, ZoneId.systemDefault(), Locale.getDefault())
        delay(ONE_SECOND_MS)
    }
}

private fun ExoPlayer.start(plan: StreamPlan, startTicks: Long) {
    trackSelectionParameters = trackSelectionParameters.buildUpon()
        .setPreferredAudioLanguage(plan.audioLanguage)
        .setPreferredTextLanguage(plan.subtitleLanguage)
        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, plan.subtitlesOff)
        .build()
    setMediaItem(mediaItem(plan), startTicks / TICKS_PER_MS)
    playWhenReady = true
    prepare()
}

@Composable
private fun positionOf(player: Player): State<Long> = produceState(0L, player) {
    while (true) {
        value = player.currentPosition
        delay(POSITION_POLL_MS)
    }
}

/**
 * Offered while the intro plays. Select skips it whatever has focus, because the remote belongs to
 * the video underneath and never reaches a button drawn over it. A touch screen can tap it.
 */
@Composable
private fun BoxScope.SkipIntroButton(onSkip: () -> Unit) {
    PillButton(onClick = onSkip, modifier = Modifier.align(Alignment.BottomEnd).padding(48.dp), primary = true) {
        Text("Skip intro: press Select")
    }
}

/** After an episode ends: find the next one and count down to it. Anything else just closes. */
@Composable
private fun UpNext(item: Item, onPlayNext: (String) -> Unit, onFinished: () -> Unit) {
    val api = app().api
    val load by rememberLoad(item.id) { api.nextEpisode(item) }
    val next = (load as? Load.Ready)?.value
    when {
        next != null -> Countdown(next, onPlayNext, onFinished)
        load is Load.Loading -> Message("Loading…")
        else -> LaunchedEffect(Unit) { onFinished() }
    }
}

@Composable
private fun Countdown(next: Item, onPlayNext: (String) -> Unit, onCancel: () -> Unit) {
    var seconds by remember { mutableIntStateOf(COUNTDOWN_SECONDS) }
    LaunchedEffect(next.id) {
        while (seconds > 0) {
            delay(ONE_SECOND_MS)
            seconds--
        }
        onPlayNext(next.id)
    }
    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Up next in $seconds", color = Mist, style = MaterialTheme.typography.titleMedium)
        Text(next.title, style = MaterialTheme.typography.displaySmall)
        Text(next.name)
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            PillButton(onClick = { onPlayNext(next.id) }, modifier = Modifier.initialFocus(), primary = true) { Text("Play now") }
            PillButton(onClick = onCancel) { Text("Cancel") }
        }
    }
}

private fun report(plan: StreamPlan, player: Player) = PlaybackReport(
    itemId = plan.itemId,
    mediaSourceId = plan.mediaSourceId,
    playSessionId = plan.playSessionId,
    positionTicks = player.currentPosition * TICKS_PER_MS,
    isPaused = !player.isPlaying,
    playMethod = plan.playMethod,
    liveStreamId = plan.liveStreamId,
    runTimeTicks = plan.durationTicks,
)

private fun playerListener(local: Boolean, onEnded: () -> Unit, onProblem: (String) -> Unit) = object : Player.Listener {
    override fun onPlaybackStateChanged(playbackState: Int) {
        if (playbackState == Player.STATE_ENDED) onEnded()
    }

    override fun onPlayerError(error: PlaybackException) {
        val status = (error.cause as? HttpDataSource.InvalidResponseCodeException)?.responseCode
        onProblem(playbackProblem(error.errorCodeName, status, local))
    }

    /** Sound with no picture is a failure too, even though the player itself reports no error. */
    override fun onTracksChanged(tracks: Tracks) {
        if (hasVideoThatIsNotPlaying(tracks)) onProblem("This device could not show the video in this stream.")
    }
}

private fun hasVideoThatIsNotPlaying(tracks: Tracks): Boolean {
    val video = tracks.groups.filter { it.type == C.TRACK_TYPE_VIDEO }
    return video.isNotEmpty() && video.none { it.isSelected }
}

private fun mediaItem(plan: StreamPlan): MediaItem =
    MediaItem.Builder()
        .setUri(plan.url)
        .setMimeType(if (plan.isTranscode) MimeTypes.APPLICATION_M3U8 else null)
        .setSubtitleConfigurations(plan.subtitles.map(::subtitleConfiguration))
        .build()

private fun subtitleConfiguration(subtitle: ExternalSubtitle): MediaItem.SubtitleConfiguration =
    MediaItem.SubtitleConfiguration.Builder(Uri.parse(subtitle.url))
        .setMimeType(subtitle.mimeType)
        .setLanguage(subtitle.language)
        .setLabel(subtitle.label)
        .build()
