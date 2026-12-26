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
import com.etducky.lamplight.data.PlexAddress
import com.etducky.lamplight.data.ServerKind
import com.etducky.lamplight.data.serversAt
import com.etducky.lamplight.data.friendlyMessage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay

private const val LINK_POLL_MS = 2_000L
private const val LINK_POLLS = 150
private val FIELD = Modifier.width(480.dp)

/**
 * One sign-in for every kind of server. An address with a username and password signs in to
 * Emby or Jellyfin, whichever the address is. A Plex server's address, or no address, signs in
 * with a Plex account and offers the servers it can use. A Plex link code is there for accounts
 * that have no password or use two-step verification.
 */
@Composable
fun LoginScreen(onSignedIn: () -> Unit, open: (String) -> Unit) {
    val app = app()
    val plex = app.server(ServerKind.PLEX)
    var byCode by rememberSaveable { mutableStateOf(false) }

    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Connect to your server", style = MaterialTheme.typography.headlineMedium)
        if (byCode) {
            LinkSignIn(plex, onSignedIn)
            PillButton(onClick = { byCode = false }) { Text("Sign in with a password") }
        } else {
            PasswordSignIn(app.server(ServerKind.EMBY), plex, onUseCode = { byCode = true }, onSignedIn)
        }
        if (BuildConfig.IPTV) PillButton(onClick = { open(PLAYLISTS) }) { Text("Live TV playlists") }
        if (BuildConfig.KIOSK) PillButton(onClick = { open(APPS) }) { Text("Apps") }
        if (deviceScreenOffered()) PillButton(onClick = { open(DEVICE) }) { Text("This device") }
    }
}

/** What was typed on the sign-in screen. */
private data class Typed(val server: String, val username: String, val password: String)

@Composable
private fun PasswordSignIn(direct: MediaServer, plex: MediaServer, onUseCode: () -> Unit, onSignedIn: () -> Unit) {
    val scope = rememberCoroutineScope()
    var server by rememberSaveable { mutableStateOf("") }
    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var offered by remember { mutableStateOf<List<LinkedServer>?>(null) }
    val start: (String, suspend () -> List<LinkedServer>?) -> Unit = { doing, work ->
        status = doing
        scope.launchSafely(onError = { status = it }) {
            offered = work()
            if (offered == null) onSignedIn() else status = ""
        }
    }
    Text("Emby, Jellyfin and Plex sign in here. Leave the address empty to sign in with a Plex account.", color = Mist)
    AppTextField("Server address, for example media.example.com", server, FIELD) { server = it }
    AppTextField("Username or email", username, FIELD) { username = it }
    AppTextField("Password", password, FIELD, hidden = true) { password = it }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        PillButton(primary = true, onClick = {
            start("Signing in…") { signIn(direct, plex, Typed(server, username, password)) }
        }) { Text("Sign in") }
        PillButton(onClick = onUseCode) { Text("Use a Plex link code") }
    }
    offered?.let { found ->
        ServerChoices(found) { chosen ->
            start("Connecting to ${chosen.name}…") {
                plex.signInTo(chosen)
                null
            }
        }
    }
    Text(status, color = Mist)
}

/**
 * Signs in with what was typed, to whatever kind of server it is for. Gives nothing when that
 * signed in, and the servers to choose from when a Plex account can use more than one.
 */
private suspend fun signIn(direct: MediaServer, plex: MediaServer, typed: Typed): List<LinkedServer>? {
    val machineId = if (typed.server.isBlank()) "" else plexAddressOf(direct, typed) ?: return null
    val servers = serversAt(plex.accountServers(typed.username, typed.password, typed.server.isNotBlank()), machineId)
    val only = servers.singleOrNull() ?: return servers
    plex.signInTo(only)
    return null
}

/** Signs in at the address. Gives nothing when that worked, and the Plex server's id when the address is a Plex server. */
private suspend fun plexAddressOf(direct: MediaServer, typed: Typed): String? = try {
    direct.login(typed.server, typed.username, typed.password)
    null
} catch (found: PlexAddress) {
    found.machineId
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
