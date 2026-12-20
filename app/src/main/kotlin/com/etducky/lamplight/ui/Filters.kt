package com.etducky.lamplight.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.tv.material3.Border
import androidx.tv.material3.FilterChip
import androidx.tv.material3.FilterChipDefaults
import androidx.tv.material3.Surface
import androidx.tv.material3.Text
import com.etducky.lamplight.data.ItemFilter
import com.etducky.lamplight.data.SortOption

private val TYPE_CHIPS = listOf("Movies" to "Movie", "Shows" to "Series", "Episodes" to "Episode")
private val DECADES = (2020 downTo 1950 step 10).map { "${it}s" to it }
private val SORTS = SortOption.entries.filter { it != SortOption.NAME }.map { it.label to it }

/** One always-visible row of filters. Each press changes the grid straight away. */
@Composable
fun FilterBar(
    filter: ItemFilter,
    genres: List<String>,
    showTypes: Boolean,
    showFavorites: Boolean,
    onChange: (ItemFilter) -> Unit,
) {
    LazyRow(
        contentPadding = PaddingValues(horizontal = SCREEN_PADDING, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        // The order comes first, where it is seen without moving along the row.
        item {
            val current = filter.sort.label.takeIf { filter.sort != SortOption.NAME }
            PickerChip("Sort by", current, SortOption.NAME.label, SORTS) {
                onChange(filter.copy(sort = it ?: SortOption.NAME))
            }
        }
        if (showTypes) {
            items(TYPE_CHIPS) { (label, type) ->
                ToggleChip(label, type in filter.types) { onChange(filter.toggleType(type)) }
            }
        }
        item { ToggleChip("Unwatched", filter.unwatched) { onChange(filter.copy(unwatched = !filter.unwatched)) } }
        if (showFavorites) {
            item { ToggleChip("Favorites", filter.favorites) { onChange(filter.copy(favorites = !filter.favorites)) } }
        }
        item {
            PickerChip("Genre", filter.genre, "Any", genres.map { it to it }) { onChange(filter.copy(genre = it)) }
        }
        item {
            PickerChip("Decade", filter.decade?.let { "${it}s" }, "Any", DECADES) { onChange(filter.copy(decade = it)) }
        }
    }
}

/**
 * A chip under the remote is paper white with a lamp-yellow edge, or solid lamp yellow when it is
 * also switched on. Both stand out over a film as well as over the app's dark screens.
 */
@Composable
private fun chipColors() = FilterChipDefaults.colors(
    containerColor = Slate,
    contentColor = Paper,
    focusedContainerColor = Paper,
    focusedContentColor = Ink,
    focusedSelectedContainerColor = Lamp,
    focusedSelectedContentColor = Ink,
)

@Composable
private fun chipBorder() = FilterChipDefaults.border(
    focusedBorder = Border(BorderStroke(3.dp, Lamp)),
    focusedSelectedBorder = Border(BorderStroke(3.dp, Paper)),
)

@Composable
private fun chipScale() = FilterChipDefaults.scale(focusedScale = 1.12f)

@Composable
fun ToggleChip(label: String, selected: Boolean, onClick: () -> Unit) {
    val click = rememberClick(onClick)
    FilterChip(selected = selected, onClick = click, modifier = Modifier.tap(click), colors = chipColors(), border = chipBorder(), scale = chipScale()) {
        Text(label)
    }
}

/**
 * A chip that opens a list to choose from. [current] is null while the default is in effect,
 * and picking the default entry reports null.
 */
@Composable
fun <T> PickerChip(
    label: String,
    current: String?,
    defaultLabel: String,
    options: List<Pair<String, T>>,
    onPick: (T?) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    val click = rememberClick { open = true }
    FilterChip(selected = current != null, onClick = click, modifier = Modifier.tap(click), colors = chipColors(), border = chipBorder(), scale = chipScale()) {
        Text("$label: ${current ?: defaultLabel}")
    }
    if (open) {
        PickerDialog(defaultLabel, options, onDismiss = { open = false }) {
            open = false
            onPick(it)
        }
    }
}

@Composable
private fun <T> PickerDialog(
    defaultLabel: String,
    options: List<Pair<String, T>>,
    onDismiss: () -> Unit,
    onPick: (T?) -> Unit,
) {
    Dialog(onDismissRequest = onDismiss) {
        FreshFocus { PickerList(defaultLabel, options, onPick) }
    }
}

@Composable
private fun <T> PickerList(defaultLabel: String, options: List<Pair<String, T>>, onPick: (T?) -> Unit) {
    Surface(Modifier.width(360.dp).heightIn(max = 480.dp), shape = CARD_SHAPE) {
        LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item {
                PillButton(onClick = { onPick(null) }, modifier = Modifier.fillMaxWidth().initialFocus()) {
                    Text(defaultLabel)
                }
            }
            items(options) { (label, value) ->
                PillButton(onClick = { onPick(value) }, modifier = Modifier.fillMaxWidth()) { Text(label) }
            }
        }
    }
}
