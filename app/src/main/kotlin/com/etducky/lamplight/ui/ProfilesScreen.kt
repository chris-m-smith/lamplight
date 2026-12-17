package com.etducky.lamplight.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.etducky.lamplight.data.LANGUAGES
import com.etducky.lamplight.data.NO_SUBTITLES
import com.etducky.lamplight.BuildConfig
import com.etducky.lamplight.data.Session
import com.etducky.lamplight.data.TrackDefaults

/**
 * Switches between sign-ins on this device without typing a password again. Each one is a user on
 * a server, so this is also how to move between your own server and a friend's.
 */
@Composable
fun ProfilesScreen(onSwitched: () -> Unit, open: (String) -> Unit, onSignedOut: () -> Unit) {
    val session = app().session
    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(24.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Choose a profile", style = MaterialTheme.typography.headlineSmall)
        LazyRow(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            items(session.profiles) { profile ->
                PillButton(onClick = {
                    session.activate(profile)
                    onSwitched()
                }) { Text(listOf(profile.name, profile.place).joinToString("     ")) }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            PillButton(onClick = { open(LOGIN) }, modifier = Modifier.initialFocus()) { Text("Add a server or profile") }
            if (BuildConfig.IPTV) PillButton(onClick = { open(PLAYLISTS) }) { Text("Live TV playlists") }
            if (BuildConfig.KIOSK) PillButton(onClick = { open(APPS) }) { Text("Apps") }
            if (deviceScreenOffered()) PillButton(onClick = { open(DEVICE) }) { Text("This device") }
            if (session.isLoggedIn) {
                PillButton(onClick = {
                    session.signOut()
                    onSignedOut()
                }) { Text("Sign out ${session.activeName}") }
            }
        }
        TrackDefaultPickers(session)
        Text(PRIVACY_NOTE, color = Mist, style = MaterialTheme.typography.bodySmall)
        Text(BUILD_NOTE, color = Mist, style = MaterialTheme.typography.bodySmall)
    }
}

/** Televisions have no browser to open a link in, so the address is shown to be read. */
private const val PRIVACY_NOTE =
    "Lamplight collects no data. Privacy policy: github.com/chris-m-smith/lamplight/blob/main/PRIVACY.md\n" +
        "Sound is decoded with FFmpeg, under the LGPL. Details: github.com/chris-m-smith/lamplight/blob/main/SOUND-DECODER-LICENSE.md"

private val BUILD_NOTE =
    "Version ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}). " +
        if (BuildConfig.KIOSK) "GitHub build with live TV playlists. Not for app stores." else "App store build."

/**
 * The languages to start every title in, on every server. They replace the track a file or server
 * marks as its default. A track picked by hand for one title still wins.
 */
@Composable
private fun TrackDefaultPickers(session: Session) {
    var defaults by remember { mutableStateOf(session.trackDefaults) }
    val save = { changed: TrackDefaults ->
        session.trackDefaults = changed
        defaults = changed
    }
    val languages = LANGUAGES.map { it.name to it.name }
    Text("Playback defaults", color = Mist)
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        PickerChip("Audio", defaults.audio.ifEmpty { null }, "Server's choice", languages) {
            save(defaults.copy(audio = it.orEmpty()))
        }
        PickerChip("Subtitles", defaults.subtitles.ifEmpty { null }, "Server's choice", listOf(NO_SUBTITLES to NO_SUBTITLES) + languages) {
            save(defaults.copy(subtitles = it.orEmpty()))
        }
    }
}
