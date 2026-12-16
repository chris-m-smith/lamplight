package com.etducky.lamplight.ui

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.etducky.lamplight.LamplightApp
import com.etducky.lamplight.BuildConfig
import com.etducky.lamplight.data.PlaylistChannel
import com.etducky.lamplight.data.ChannelFilter
import com.etducky.lamplight.data.channelsMatching
import com.etducky.lamplight.data.favoriteKey
import com.etducky.lamplight.data.toggleFavorite
import com.etducky.lamplight.data.friendlyMessage
import com.etducky.lamplight.data.GuideSlot
import com.etducky.lamplight.data.Item
import com.etducky.lamplight.data.guideSlots
import com.etducky.lamplight.data.guideSummary
import com.etducky.lamplight.data.guideWindowStart
import com.etducky.lamplight.data.parseInstant
import coil3.compose.AsyncImage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private const val GUIDE_HOURS = 6L

// The guide is a timeline wider than the screen. Every row moves along it together, so the same
// time is in the same place in each row.
private val MINUTE_WIDTH = 8.dp
private val CELL_GAP = 6.dp
private val SHORTEST_CELL = 48.dp
private val GUIDE_ROW_HEIGHT = 84.dp
private const val GUIDE_REFRESH_MS = 5 * 60_000L
private val CLOCK = DateTimeFormatter.ofPattern("h:mm a")

private data class LiveTv(
    val channels: List<Item>,
    val programs: Map<String?, List<Item>>,
    val recordings: List<Item>,
    val start: Instant,
    val end: Instant,
    /** Playlist channels by id, for their logos and groups. Server channels are not in here. */
    val fromPlaylists: Map<String, PlaylistChannel> = emptyMap(),
    /** Set when the playlists could not be loaded. The server's channels still show. */
    val playlistProblem: String? = null,
    /** One line for each playlist guide, saying how it did. */
    val guideNotes: List<String> = emptyList(),
) {
    val groups: List<String> get() = fromPlaylists.values.mapNotNull { it.group }.distinct().sorted()

    fun keyOf(id: String): String = favoriteKey(id, fromPlaylists[id]?.url)

    /** A remembered group that no playlist has any more is ignored. */
    fun matching(filter: ChannelFilter, favorites: Set<String>): List<Item> = channelsMatching(
        channels,
        filter.copy(group = filter.group?.takeIf { it in groups }),
        groupOf = { fromPlaylists[it]?.group },
        isFavorite = { keyOf(it) in favorites },
    )
}

/** Channels from the media server, when one is signed in, followed by channels from playlists. */
private suspend fun loadLiveTv(app: LamplightApp): LiveTv = coroutineScope {
    val api = app.api
    val signedIn = app.session.isLoggedIn
    val start = guideWindowStart(Instant.now())
    val end = start.plus(Duration.ofHours(GUIDE_HOURS))
    val channels = async { orNone { if (signedIn) api.channels() else emptyList() } }
    val programs = async { orNone { if (signedIn) api.programs(start.toString(), end.toString()) else emptyList() } }
    val recordings = async { orNone { if (signedIn) api.recordings() else emptyList() } }
    val playlists = async { runCatching { app.playlists.load() } }
    val lists = playlists.await()
    val extra = lists.getOrNull()
    LiveTv(
        channels = channels.await() + extra?.channels.orEmpty().map { it.toItem() },
        programs = (programs.await() + extra?.programs.orEmpty()).groupBy { it.channelId },
        recordings = recordings.await(),
        start = start,
        end = end,
        fromPlaylists = extra?.channels.orEmpty().associateBy { it.id },
        guideNotes = extra?.guides.orEmpty().map(::guideSummary),
        playlistProblem = lists.exceptionOrNull()?.let { "The playlists could not be loaded: ${friendlyMessage(it)}" },
    )
}

/** A server with no guide or no DVR answers these calls with an error. The channel list still works. */
private suspend fun orNone(request: suspend () -> List<Item>): List<Item> = try {
    request()
} catch (e: CancellationException) {
    throw e
} catch (e: Exception) {
    emptyList()
}

/** Recordings on top, then one guide row per channel covering the next few hours. */
@Composable
fun LiveTvScreen(open: (String) -> Unit) {
    val app = app()
    // The guide is read again every few minutes while it is on screen, so it keeps up with the clock.
    val turn by produceState(0) {
        while (true) {
            delay(GUIDE_REFRESH_MS)
            value++
        }
    }
    val load by rememberLoad(turn, cacheKey = "livetv") { loadLiveTv(app) }
    val session = app.session
    var filter by remember { mutableStateOf(ChannelFilter(session.liveTvGroup.ifEmpty { null }, "", session.liveTvFavoritesOnly)) }
    var favorites by remember { mutableStateOf(session.favoriteChannels) }
    // The group and the favorites switch are remembered, so a long channel list opens already narrowed down.
    val change: (ChannelFilter) -> Unit = {
        filter = it
        session.liveTvGroup = it.group.orEmpty()
        session.liveTvFavoritesOnly = it.favoritesOnly
    }
    val star: (String) -> Unit = { key ->
        favorites = toggleFavorite(favorites, key)
        session.favoriteChannels = favorites
    }
    LoadView(load) { tv ->
        val shown = tv.matching(filter, favorites)
        val timeline = rememberScrollState()
        LazyColumn(
            contentPadding = PaddingValues(vertical = 24.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            item { LiveTvBar(tv, filter, session.isLoggedIn, open, change) }
            item { ItemRow("Recordings", tv.recordings, open) }
            item { ChannelSearch(filter.term, shown.size, tv.channels.size) { change(filter.copy(term = it)) } }
            item { GuideHeader(tv, noFavorites = filter.favoritesOnly && shown.isEmpty()) }
            items(shown, key = { it.id }) { channel ->
                val slots = guideSlots(tv.programs[channel.id].orEmpty(), tv.start, tv.end)
                val key = tv.keyOf(channel.id)
                GuideRow(
                    channel = channel,
                    logo = tv.fromPlaylists[channel.id]?.logo,
                    slots = slots,
                    timeline = timeline,
                    starred = key in favorites,
                    onStar = { star(key) },
                    onPlay = {
                        // The list as it stands now is what the remote steps through while a channel plays.
                        app.channelLineup = shown.map { it.id }
                        open(playerRoute(channel.id, 0))
                    },
                )
            }
        }
    }
}

/** The group filter for playlist channels, and the ways to add channels or a media server. */
@Composable
private fun LiveTvBar(tv: LiveTv, filter: ChannelFilter, signedIn: Boolean, open: (String) -> Unit, onChange: (ChannelFilter) -> Unit) {
    val group = filter.group?.takeIf { it in tv.groups }
    Column(
        modifier = Modifier.padding(horizontal = SCREEN_PADDING),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Live TV", style = MaterialTheme.typography.headlineSmall)
            ToggleChip("Favorites only", filter.favoritesOnly) { onChange(filter.copy(favoritesOnly = !filter.favoritesOnly)) }
            if (tv.groups.isNotEmpty()) {
                PickerChip<String>("Group", group, "All", tv.groups.map { it to it }) { onChange(filter.copy(group = it)) }
            }
            if (BuildConfig.IPTV) PillButton(onClick = { open(PLAYLISTS) }) { Text("Playlists") }
            if (BuildConfig.KIOSK) PillButton(onClick = { open(APPS) }) { Text("Apps") }
            if (deviceScreenOffered()) PillButton(onClick = { open(DEVICE) }) { Text("This device") }
            if (!signedIn) PillButton(onClick = { open(LOGIN) }) { Text("Add a media server") }
        }
        tv.playlistProblem?.let { Text(it, color = Mist) }
        if (tv.channels.isEmpty()) Text("No channels yet.", color = Mist)
    }
}

/** Narrows the channel list by name. A playlist can hold thousands of channels. */
@Composable
private fun ChannelSearch(term: String, shown: Int, all: Int, onChange: (String) -> Unit) {
    Row(
        modifier = Modifier.padding(horizontal = SCREEN_PADDING),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        AppTextField("Search channels", term, Modifier.width(420.dp), onChange = onChange)
        VoiceButton(onHeard = onChange)
        if (term.isNotEmpty()) PillButton(onClick = { onChange("") }) { Text("Clear") }
        Text("$shown of $all channels", color = Mist)
    }
}

@Composable
private fun GuideHeader(tv: LiveTv, noFavorites: Boolean) {
    Column(Modifier.padding(horizontal = SCREEN_PADDING, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Guide   ${clockTime(tv.start)} to ${clockTime(tv.end)}", style = MaterialTheme.typography.titleMedium)
        val covered = tv.channels.filter { tv.programs[it.id].orEmpty().isNotEmpty() }.size
        if (covered < tv.channels.size) {
            Text("The guide has programs for $covered of ${tv.channels.size} channels.", color = Mist)
            tv.guideNotes.forEach { Text(it, color = Mist) }
        }
        if (noFavorites) Text("No favorite channels here yet. Turn off Favorites only, then press the star beside a channel.", color = Mist)
    }
}

/**
 * Every cell tunes the channel. A cell is as wide as its program is long, and the row moves along
 * the timeline as the remote moves through it.
 */
@Composable
private fun GuideRow(
    channel: Item,
    logo: String?,
    slots: List<GuideSlot>,
    timeline: ScrollState,
    starred: Boolean,
    onStar: () -> Unit,
    onPlay: () -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth().height(GUIDE_ROW_HEIGHT).padding(horizontal = SCREEN_PADDING),
        horizontalArrangement = Arrangement.spacedBy(CELL_GAP),
    ) {
        StarCell(starred, onStar)
        ChannelCell(channel, logo, onPlay)
        Row(
            // The room above and below keeps the highlight of the cell under the remote from being cut off.
            modifier = Modifier.weight(1f).fillMaxHeight().horizontalScroll(timeline).padding(vertical = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(CELL_GAP),
        ) {
            slots.forEach { slot -> ProgramCell(slot, onPlay) }
        }
    }
}

/** A filled star marks a favorite. Pressing it adds or removes the star. */
@Composable
private fun StarCell(starred: Boolean, onStar: () -> Unit) {
    AppCard(onClick = onStar, modifier = Modifier.width(56.dp).fillMaxHeight()) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Text(if (starred) "\u2605" else "\u2606", style = MaterialTheme.typography.headlineSmall, color = if (starred) Lamp else Mist)
        }
    }
}

@Composable
private fun ChannelCell(channel: Item, logo: String?, onPlay: () -> Unit) {
    val api = app().api
    AppCard(onClick = onPlay, modifier = Modifier.width(190.dp).fillMaxHeight()) {
        Row(
            modifier = Modifier.padding(8.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            AsyncImage(
                model = logo ?: api.squareUrl(channel),
                contentDescription = null,
                contentScale = ContentScale.Fit,
                modifier = Modifier.size(48.dp),
            )
            Text(
                text = listOfNotNull(channel.channelNumber, channel.name).joinToString("  "),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun ProgramCell(slot: GuideSlot, onPlay: () -> Unit) {
    val start = parseInstant(slot.program?.startDate)?.let(::clockTime).orEmpty()
    // The gap between cells comes out of each cell, so a program's left edge stays at its start time.
    val width = (MINUTE_WIDTH * slot.minutes - CELL_GAP).coerceAtLeast(SHORTEST_CELL)
    AppCard(onClick = onPlay, modifier = Modifier.width(width).fillMaxHeight()) {
        Column(Modifier.padding(8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(slot.program?.name ?: "No guide data", maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(start, maxLines = 1, style = MaterialTheme.typography.bodySmall)
        }
    }
}

private fun clockTime(instant: Instant): String = CLOCK.format(instant.atZone(ZoneId.systemDefault()))
