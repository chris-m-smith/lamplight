package com.etducky.lamplight.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.etducky.lamplight.data.MediaServer
import com.etducky.lamplight.data.Item
import com.etducky.lamplight.data.MediaStream
import com.etducky.lamplight.data.SERVER_PICKS
import com.etducky.lamplight.data.TrackChoice
import com.etducky.lamplight.data.UserData
import com.etducky.lamplight.data.episodeCode
import com.etducky.lamplight.data.facts
import com.etducky.lamplight.data.factsFor
import com.etducky.lamplight.data.formatTicks
import com.etducky.lamplight.data.ownSeriesId
import com.etducky.lamplight.data.resumeTicks
import com.etducky.lamplight.data.similarSource
import com.etducky.lamplight.data.streamsOf
import com.etducky.lamplight.data.timeLeft
import com.etducky.lamplight.data.title
import androidx.compose.ui.platform.LocalContext
import com.etducky.lamplight.DeviceModes
import com.etducky.lamplight.TrailerActivity
import com.etducky.lamplight.data.hasTrailer
import com.etducky.lamplight.data.trailerAction
import kotlinx.coroutines.launch
import android.content.Context
import com.etducky.lamplight.data.TrailerAction
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

private val TEXT_COLUMN = 620.dp
private val DETAIL_TOP = 100.dp

@Composable
fun DetailScreen(itemId: String, open: (String) -> Unit) {
    val api = app().api
    var version by remember { mutableIntStateOf(0) }
    val load by rememberLoad(itemId, version, cacheKey = "item/$itemId") { api.item(itemId) }
    LoadView(load) { item ->
        if (item.type == "Series") SeriesDetail(item, open) else VideoDetail(item, open, onChanged = { version++ })
    }
}

/**
 * A movie or a single episode. The picture fills the screen, everything you can do sits at the
 * left, and titles like it wait one press down. An episode also offers the way to its series.
 */
@Composable
private fun VideoDetail(item: Item, open: (String) -> Unit, onChanged: () -> Unit) {
    val api = app().api
    var choice by remember(item.id) { mutableStateOf(TrackChoice()) }
    val similar by rememberLoad(item.similarSource, cacheKey = "similar/${item.similarSource}") { api.similar(item.similarSource) }
    Box(Modifier.fillMaxSize()) {
        Backdrop(item)
        LazyColumn(contentPadding = PaddingValues(top = DETAIL_TOP, bottom = 24.dp)) {
            item { VideoSummary(item, choice, open, onChanged, onChoice = { choice = it }) }
            item { ItemRow("More like this", (similar as? Load.Ready)?.value.orEmpty(), open) }
        }
    }
}

@Composable
private fun VideoSummary(
    item: Item,
    choice: TrackChoice,
    open: (String) -> Unit,
    onChanged: () -> Unit,
    onChoice: (TrackChoice) -> Unit,
) {
    Column(
        modifier = Modifier.padding(horizontal = SCREEN_PADDING).padding(bottom = 28.dp).widthIn(max = TEXT_COLUMN),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(item.title, style = MaterialTheme.typography.displaySmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (item.title != item.name) Text(item.name, style = MaterialTheme.typography.titleLarge)
        Text(item.factsFor(choice.version), color = Mist, style = MaterialTheme.typography.bodyMedium)
        Text(item.overview.orEmpty(), maxLines = 4, overflow = TextOverflow.Ellipsis)
        PlayButtons(item, choice, open)
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            VersionPicker(item, choice, onChoice)
            TrackPickers(item, choice, onChoice)
            ToggleChip("Convert on server", choice.convert) { onChoice(choice.copy(convert = !choice.convert)) }
            StatusButtons(item, onChanged)
        }
    }
}

/** Shown when the server holds the title more than once, for example in 4K and in 1080p. */
@Composable
private fun VersionPicker(item: Item, choice: TrackChoice, onChange: (TrackChoice) -> Unit) {
    val versions = item.mediaSources
    if (versions.size < 2) return
    val current = versions.firstOrNull { it.id == choice.version }?.label
    val others = versions.drop(1).map { it.label to it.id }
    // Audio and subtitle streams differ between versions, so those picks start over.
    PickerChip("Version", current, versions.first().label, others) { onChange(TrackChoice(version = it.orEmpty())) }
}

@Composable
private fun PlayButtons(item: Item, choice: TrackChoice, open: (String) -> Unit) {
    val focused = Modifier.initialFocus()
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        if (item.resumeTicks > 0) {
            PillButton(onClick = { open(playerRoute(item.id, item.resumeTicks, choice)) }, modifier = focused, primary = true) {
                Text("Resume from ${formatTicks(item.resumeTicks)}")
            }
            PillButton(onClick = { open(playerRoute(item.id, 0, choice)) }) { Text("Start over") }
        } else {
            PillButton(onClick = { open(playerRoute(item.id, 0, choice)) }, modifier = focused, primary = true) { Text("Play") }
        }
        item.ownSeriesId?.let { series -> PillButton(onClick = { open(itemRoute(series)) }) { Text("Go to series") } }
        TrailerButton(item, open)
    }
}

/** Plays a trailer in the app where it can, and otherwise hands its address to the device. False when nothing could show it. */
private fun showTrailer(action: TrailerAction?, context: Context, open: (String) -> Unit): Boolean {
    val onServer = action?.playItemId
    val onYouTube = action?.embedId
    when {
        onServer != null -> open(playerRoute(onServer, 0))
        onYouTube != null -> TrailerActivity.open(context, onYouTube)
        else -> return action?.openUrl?.let { DeviceModes.openWeb(context, it) } == true
    }
    return true
}

/**
 * Shown when the server lists a trailer for the title. A trailer file on the server plays in the
 * app, and so does one on YouTube. Any other web address is handed to the device.
 */
@Composable
private fun TrailerButton(item: Item, open: (String) -> Unit) {
    if (!item.hasTrailer) return
    val api = app().api
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var label by remember(item.id) { mutableStateOf("Trailer") }
    PillButton(onClick = {
        scope.launch {
            val local = if (item.localTrailerCount > 0) runCatching { api.localTrailers(item.id) }.getOrDefault(emptyList()) else emptyList()
            val action = trailerAction(item, local)
            if (!showTrailer(action, context, open)) label = "No app here can open the trailer"
        }
    }) { Text(label) }
}

/** Shown only when there is something to choose. The choice also applies when the server transcodes. */
@Composable
private fun TrackPickers(item: Item, choice: TrackChoice, onChange: (TrackChoice) -> Unit) {
    val streams = item.streamsOf(choice.version)
    val audio = streams.filter { it.type == "Audio" }
    val subtitles = streams.filter { it.type == "Subtitle" }
    if (audio.size > 1) TrackPicker("Audio", audio, choice.audioIndex) { onChange(choice.copy(audioIndex = it)) }
    TrackPicker("Subtitles", subtitles, choice.subtitleIndex) { onChange(choice.copy(subtitleIndex = it)) }
}

@Composable
private fun TrackPicker(label: String, streams: List<MediaStream>, chosen: Int, onPick: (Int) -> Unit) {
    if (streams.isEmpty()) return
    val current = streams.firstOrNull { it.index == chosen }?.label
    PickerChip(label, current, "Default", streams.map { it.label to it.index }) { onPick(it ?: SERVER_PICKS) }
}

@Composable
private fun StatusButtons(item: Item, onChanged: () -> Unit) {
    val api = app().api
    val scope = rememberCoroutineScope()
    val data = item.userData ?: UserData()
    fun change(request: suspend MediaServer.() -> Unit) {
        scope.launchSafely {
            api.request()
            onChanged()
        }
    }
    ToggleChip("Watched", data.played) { change { setPlayed(item.id, !data.played) } }
    if (api.supportsFavorites) {
        ToggleChip("Favorite", data.isFavorite) { change { setFavorite(item.id, !data.isFavorite) } }
    }
}

private data class SeriesData(val seasons: List<Item>, val nextUp: Item?)

private suspend fun loadSeries(api: MediaServer, seriesId: String): SeriesData = coroutineScope {
    val seasons = async { api.seasons(seriesId) }
    val nextUp = async { api.nextUpIn(seriesId) }
    SeriesData(seasons.await(), nextUp.await())
}

/** A show opens on the season you are in, with the next episode ready under the remote. Shows like it are below the episodes. */
@Composable
private fun SeriesDetail(series: Item, open: (String) -> Unit) {
    val api = app().api
    val load by rememberLoad(series.id, cacheKey = "series/${series.id}") { loadSeries(api, series.id) }
    val similar by rememberLoad(series.id, cacheKey = "similar/${series.id}") { api.similar(series.id) }
    Box(Modifier.fillMaxSize()) {
        Backdrop(series)
        LoadView(load) { data ->
            val current = data.seasons.firstOrNull { it.id == data.nextUp?.seasonId } ?: data.seasons.firstOrNull()
            var selected by remember(series.id) { mutableStateOf(current) }
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(top = 36.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                item { SeriesHeader(series, data.nextUp, open) }
                item { SeasonTabs(data.seasons, selected, onSelect = { selected = it }) }
                item { selected?.let { EpisodeRow(series.id, it.id, data.nextUp?.id, open) } }
                item { ItemRow("More like this", (similar as? Load.Ready)?.value.orEmpty(), open) }
            }
        }
    }
}

@Composable
private fun SeriesHeader(series: Item, nextUp: Item?, open: (String) -> Unit) {
    Column(
        modifier = Modifier.padding(horizontal = SCREEN_PADDING).widthIn(max = TEXT_COLUMN),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(series.name, style = MaterialTheme.typography.displaySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(series.facts, color = Mist, style = MaterialTheme.typography.bodyMedium)
        Text(series.overview.orEmpty(), maxLines = 2, overflow = TextOverflow.Ellipsis)
        Row(modifier = Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            if (nextUp != null) {
                PillButton(onClick = { open(playerRoute(nextUp.id, nextUp.resumeTicks)) }, modifier = Modifier.initialFocus(), primary = true) {
                    Text(listOfNotNull("Play", nextUp.episodeCode, nextUp.name).joinToString("  "))
                }
            }
            TrailerButton(series, open)
        }
    }
}

@Composable
private fun SeasonTabs(seasons: List<Item>, selected: Item?, onSelect: (Item) -> Unit) {
    LazyRow(
        contentPadding = PaddingValues(horizontal = SCREEN_PADDING),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        items(seasons) { season -> ToggleChip(season.name, season.id == selected?.id) { onSelect(season) } }
    }
}

/**
 * Episodes run left to right and the row opens at the next one to watch. Select plays the
 * episode from where you left it. Holding select opens its page.
 */
@Composable
private fun EpisodeRow(seriesId: String, seasonId: String, nextUpId: String?, open: (String) -> Unit) {
    val api = app().api
    val load by rememberLoad(seasonId, cacheKey = "episodes/$seasonId") { api.episodes(seriesId, seasonId) }
    LoadView(load) { episodes ->
        val start = episodes.indexOfFirst { it.id == nextUpId }.coerceAtLeast(0)
        var focused by remember(seasonId) { mutableStateOf(episodes.getOrNull(start)) }
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            LazyRow(
                state = rememberLazyListState(initialFirstVisibleItemIndex = start),
                contentPadding = PaddingValues(horizontal = SCREEN_PADDING, vertical = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(20.dp),
            ) {
                items(episodes) { episode ->
                    WideCard(
                        item = episode,
                        focusKey = "episode/${episode.id}",
                        caption = "${episode.indexNumber ?: ""}. ${episode.name}",
                        detail = episode.timeLeft,
                        onFocused = { focused = it },
                        onLongClick = { open(itemRoute(episode.id)) },
                        onClick = { open(playerRoute(episode.id, episode.resumeTicks)) },
                    )
                }
            }
            // When the episode under the remote aired, how long it runs and how it scored.
            Text(
                text = focused?.facts.orEmpty(),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.padding(horizontal = SCREEN_PADDING),
            )
            Text(
                text = focused?.overview.orEmpty(),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                color = Mist,
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.padding(horizontal = SCREEN_PADDING).widthIn(max = TEXT_COLUMN),
            )
        }
    }
}
