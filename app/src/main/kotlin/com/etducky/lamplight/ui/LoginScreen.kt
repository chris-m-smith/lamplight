package com.etducky.lamplight.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.etducky.lamplight.data.LinkCode
import com.etducky.lamplight.data.LinkedServer
import com.etducky.lamplight.data.MediaServer
import com.etducky.lamplight.BuildConfig
import com.etducky.lamplight.data.ServerKind
import com.etducky.lamplight.data.friendlyMessage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay

private const val LINK_POLL_MS = 2_000L
private const val LINK_POLLS = 150
private val FIELD = Modifier.width(480.dp)

/**
 * Pick the kind of server, give its address, then sign in the way that server expects:
 * a username and password for Emby and Jellyfin, a link code for Plex. Emby and Jellyfin sign
 * in the same way, and the app asks the server which of the two it is, so either choice works
 * for both.
 */
@Composable
fun LoginScreen(onSignedIn: () -> Unit, open: (String) -> Unit) {
    val app = app()
    var kind by rememberSaveable { mutableStateOf(app.session.kind) }
    var server by rememberSaveable { mutableStateOf("") }
    val api = app.server(kind)

    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Connect to your server", style = MaterialTheme.typography.headlineMedium)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            ServerKind.entries.forEach { option -> ToggleChip(option.label, option == kind) { kind = option } }
        }
        if (api.usesLinkCode) {
            LinkSignIn(api, onSignedIn)
        } else {
            AppTextField("Server address, for example media.example.com", server, FIELD) { server = it }
            PasswordSignIn(api, server, onSignedIn)
        }
        if (BuildConfig.IPTV) PillButton(onClick = { open(PLAYLISTS) }) { Text("Live TV playlists") }
        if (BuildConfig.KIOSK) PillButton(onClick = { open(APPS) }) { Text("Apps") }
        if (deviceScreenOffered()) PillButton(onClick = { open(DEVICE) }) { Text("This device") }
    }
}

@Composable
private fun PasswordSignIn(api: MediaServer, server: String, onSignedIn: () -> Unit) {
    val scope = rememberCoroutineScope()
    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    AppTextField("Username", username, FIELD) { username = it }
    AppTextField("Password", password, FIELD, hidden = true) { password = it }
    PillButton(primary = true, onClick = {
        status = "Signing in…"
        scope.launchSafely(onError = { status = it }) {
            api.login(server, username, password)
            onSignedIn()
        }
    }) { Text("Sign in") }
    Text(status, color = Mist)
}

/**
 * Shows a short code to enter on another device, waits for the account to be connected, then
 * offers every server that account can use, its own and those shared by friends.
 */
@Composable
private fun LinkSignIn(api: MediaServer, onSignedIn: () -> Unit) {
    val scope = rememberCoroutineScope()
    var link by remember { mutableStateOf<LinkCode?>(null) }
    var servers by remember { mutableStateOf<List<LinkedServer>?>(null) }
    var status by remember { mutableStateOf("") }
    val choose: (LinkedServer) -> Unit = { server ->
        status = "Connecting to ${server.name}…"
        scope.launchSafely(onError = { status = it }) {
            api.signInTo(server)
            onSignedIn()
        }
    }
    PillButton(primary = true, onClick = {
        status = ""
        servers = null
        scope.launchSafely(onError = { status = it }) { link = api.requestLinkCode() }
    }) { Text(if (link == null) "Get a link code" else "Get a new code") }
    val found = servers
    val code = link
    when {
        found != null -> ServerChoices(found, choose)
        code != null -> {
            Text("On a phone or computer, open ${code.url} and enter this code.")
            Text(code.code, style = MaterialTheme.typography.displayMedium)
            LaunchedEffect(code) { waitForLink(api, code, onServers = { servers = it }, onProblem = { status = it }) }
        }
    }
    Text(status, color = Mist)
}

@Composable
private fun ServerChoices(servers: List<LinkedServer>, onChoose: (LinkedServer) -> Unit) {
    if (servers.isEmpty()) {
        Text("This account has no servers to connect to.", color = Mist)
        return
    }
    Text("Choose a server")
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        servers.forEachIndexed { index, server ->
            val start = if (index == 0) Modifier.initialFocus() else Modifier
            PillButton(onClick = { onChoose(server) }, modifier = start) {
                Text(if (server.owned) server.name else "${server.name} (shared with you)")
            }
        }
    }
}

/** Asks every couple of seconds whether the code has been entered, until it has or it expires. */
private suspend fun waitForLink(
    api: MediaServer,
    link: LinkCode,
    onServers: (List<LinkedServer>) -> Unit,
    onProblem: (String) -> Unit,
) {
    try {
        repeat(LINK_POLLS) {
            delay(LINK_POLL_MS)
            api.completeLink(link)?.let { return onServers(it) }
        }
        onProblem("That code has expired. Get a new one.")
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        onProblem(friendlyMessage(e))
    }
}
