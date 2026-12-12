package com.etducky.lamplight.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.etducky.lamplight.data.Playlist
import com.etducky.lamplight.data.PlaylistFile
import com.etducky.lamplight.data.fetchPlaylist
import com.etducky.lamplight.data.guideNote
import com.etducky.lamplight.data.openPlaylistAddress
import com.etducky.lamplight.data.friendlyMessage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private val FIELD = Modifier.width(560.dp)

/**
 * Live TV playlists: the ones saved on this device, and a form to add another. A playlist is the
 * address of an M3U file, with the address of an XMLTV guide if there is one. Lamplight supplies
 * no channels of its own.
 */
private const val PLAYLIST_NOTE =
    "Lamplight plays playlists and does not supply any. Add only playlists and channels you have the right to watch."

@Composable
fun PlaylistsScreen(onChanged: () -> Unit) {
    val app = app()
    val save: (List<Playlist>) -> Unit = { lists ->
        app.session.playlists = lists
        app.playlists.forget()
        onChanged()
    }
    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Live TV playlists", style = MaterialTheme.typography.headlineMedium)
        Text(PLAYLIST_NOTE, color = Mist, style = MaterialTheme.typography.bodySmall)
        app.session.playlists.forEach { playlist ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(playlist.name)
                PillButton(onClick = { save(app.session.playlists - playlist) }) { Text("Remove") }
            }
        }
        AddPlaylist { added -> save(app.session.playlists + added) }
    }
}

@Composable
private fun AddPlaylist(onAdded: (Playlist) -> Unit) {
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf("") }
    var address by remember { mutableStateOf("") }
    var guide by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var warnedFor by remember { mutableStateOf("") }
    AppTextField("Name, for example Home antenna", name, FIELD) { name = it }
    AppTextField("Playlist address (M3U)", address, FIELD) { address = it }
    AppTextField("Guide addresses (XMLTV), optional", guide, FIELD) { guide = it }
    PillButton(primary = true, onClick = {
        status = "Checking the playlist"
        scope.launch {
            val found = runCatching { withContext(Dispatchers.IO) { fetchPlaylist(address, ::openPlaylistAddress) } }
            val problem = playlistProblem(found)
            // The note about guides is shown once. Pressing again with the same address adds the playlist as it is.
            val note = if (problem != null || warnedFor == address) "" else guideNote(guide, found.getOrThrow().guideUrls)
            status = problem ?: note
            warnedFor = address
            if (problem == null && note.isEmpty()) onAdded(Playlist(name.ifBlank { "Playlist" }, address.trim(), guide.trim()))
        }
    }) { Text("Add playlist") }
    if (status.isNotEmpty()) Text(status, color = Mist)
}

/** Null when the address gives at least one channel, otherwise what to tell the user. */
private fun playlistProblem(found: Result<PlaylistFile>): String? = when {
    found.isFailure -> "That address could not be read: ${friendlyMessage(found.exceptionOrNull()!!)}"
    found.getOrThrow().channels.isEmpty() -> "That address has no channels a player can open."
    else -> null
}
