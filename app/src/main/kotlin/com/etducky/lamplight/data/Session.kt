package com.etducky.lamplight.data

import android.content.Context
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.util.UUID

/** Server address and saved profiles, kept in app-private preferences. Passwords are never stored. */
class Session(context: Context) {
    private val prefs = context.getSharedPreferences("session", Context.MODE_PRIVATE)

    var serverUrl: String
        get() = read("server")
        set(value) = write("server", value)

    var userId: String
        get() = read("user")
        set(value) = write("user", value)

    var token: String
        get() = read("token")
        set(value) = write("token", value)

    /** Which kind of server the active profile is on. */
    var kind: ServerKind
        get() = ServerKind.entries.firstOrNull { it.name == read("kind") } ?: ServerKind.EMBY
        set(value) = write("kind", value.name)

    /** The requests server and its sign-in cookie. Empty until the Discover section is connected. */
    var seerrUrl: String
        get() = read("seerrUrl")
        set(value) = write("seerrUrl", value)

    var seerrCookie: String
        get() = read("seerrCookie")
        set(value) = write("seerrCookie", value)

    /** The saved order of the buttons along the top of Home, as entry keys. */
    var trackDefaults: TrackDefaults
        get() = TrackDefaults(read("audioDefault"), read("subtitleDefault"))
        set(value) {
            write("audioDefault", value.audio)
            write("subtitleDefault", value.subtitles)
        }

    /** Live TV playlists. They belong to the device, not to a profile, so they stay through sign-in and sign-out. */
    var playlists: List<Playlist>
        get() = runCatching { Json.decodeFromString<List<Playlist>>(read("playlists")) }.getOrDefault(emptyList())
        set(value) = write("playlists", Json.encodeToString(value))

    /** The group last chosen in Live TV, so a long channel list opens already narrowed down. Empty for all. */
    var liveTvGroup: String
        get() = read("liveTvGroup")
        set(value) = write("liveTvGroup", value)

    /** Starred Live TV channels, by the key from favoriteKey. They belong to the device, like the playlists. */
    var favoriteChannels: Set<String>
        get() = read("favoriteChannels").split('\n').filter { it.isNotEmpty() }.toSet()
        set(value) = write("favoriteChannels", value.joinToString("\n"))

    var liveTvFavoritesOnly: Boolean
        get() = read("liveTvFavoritesOnly") == "true"
        set(value) = write("liveTvFavoritesOnly", value.toString())

    /** Whether the player shows how the stream is played (source, format, decoder) with its controls. Off by default. */
    var playbackDetails: Boolean
        get() = read("playbackDetails") == "true"
        set(value) = write("playbackDetails", value.toString())

    /** Whether to open the app after the device restarts. Off unless turned on from the device screen. */
    var startAtBoot: Boolean
        get() = read("startAtBoot") == "true"
        set(value) = write("startAtBoot", value.toString())

    /** The apps picked for the Apps section, by package name, in the order they were picked. */
    var chosenApps: List<String>
        get() = read("chosenApps").split('\n').filter { it.isNotEmpty() }
        set(value) = write("chosenApps", value.joinToString("\n"))

    var menuOrder: List<String>
        get() = read("menuOrder").split('\n').filter { it.isNotEmpty() }
        set(value) = write("menuOrder", value.joinToString("\n"))

    val deviceId: String
        get() = read("device").ifEmpty { UUID.randomUUID().toString().also { write("device", it) } }

    val isLoggedIn: Boolean get() = token.isNotEmpty()

    /** Every user who has signed in on this device and not signed out. */
    var profiles: List<Profile>
        get() = runCatching { Json.decodeFromString<List<Profile>>(read("profiles")) }.getOrDefault(emptyList())
        private set(value) = write("profiles", Json.encodeToString(value))

    val activeName: String get() = profiles.firstOrNull { it.userId == userId }?.name.orEmpty()

    fun signIn(profile: Profile) {
        profiles = profiles.filterNot { it.userId == profile.userId } + profile
        activate(profile)
    }

    fun activate(profile: Profile) {
        userId = profile.userId
        token = profile.token
        serverUrl = profile.serverUrl
        kind = profile.kind
    }

    /** Forgets the active profile. Other saved profiles stay. */
    fun signOut() {
        profiles = profiles.filterNot { it.userId == userId }
        token = ""
        userId = ""
    }

    private fun read(key: String): String = prefs.getString(key, "").orEmpty()

    private fun write(key: String, value: String) = prefs.edit().putString(key, value).apply()
}

/**
 * Turns "media.example.com" into "https://media.example.com". Emby serves its API under /emby,
 * so that is added for Emby and left off for Jellyfin and Plex.
 */
fun normalizeServerUrl(input: String, kind: ServerKind): String {
    val trimmed = input.trim().trimEnd('/')
    val withScheme = if ("://" in trimmed) trimmed else "${defaultScheme(trimmed)}://$trimmed"
    val bare = withScheme.removeSuffix("/emby").removeSuffix("/Emby")
    return if (kind == ServerKind.EMBY) "$bare/emby" else bare
}

/** Where a server describes itself without a sign-in. Emby and Jellyfin both answer at this address. */
fun publicInfoUrl(server: String): String = "${normalizeServerUrl(server, ServerKind.JELLYFIN)}/System/Info/Public"

/**
 * Which of Emby and Jellyfin a server is, from its own description, so that signing in works
 * whichever of the two was picked on the sign-in screen. Jellyfin names itself. Emby gives an id
 * and no product name. With no answer, or one that says neither, the kind that was picked stands.
 */
fun serverKindOf(info: PublicInfo?, picked: ServerKind): ServerKind {
    val product = info?.productName.orEmpty()
    val id = info?.id.orEmpty()
    return when {
        product.contains("jellyfin", ignoreCase = true) -> ServerKind.JELLYFIN
        product.isEmpty() && id.isNotEmpty() -> ServerKind.EMBY
        else -> picked
    }
}

/** Whether a server's description says nothing about which kind it is, as when it did not answer. */
fun saysNothing(info: PublicInfo?): Boolean = info?.productName.orEmpty().isEmpty() && info?.id.orEmpty().isEmpty()

/** Where a Plex server says who it is without a sign-in. */
fun plexIdentityUrl(server: String): String = "${normalizeServerUrl(server, ServerKind.PLEX)}/identity"

private val MACHINE_ID = Regex("machineIdentifier=\"([^\"]+)\"")

/** The id a Plex server gives for itself in its answer at that address, or nothing when the answer is not a Plex server's. */
fun plexMachineId(answer: String): String? = MACHINE_ID.find(answer)?.groupValues?.get(1)

/**
 * An address given with a username and password turned out to be a Plex server. Plex accounts
 * sign in at plex.tv, so the sign-in goes there next and comes back to the server with this id.
 */
class PlexAddress(val machineId: String) : Exception("This address is a Plex server. It signs in with a Plex account.")

/**
 * The servers to offer after a Plex account has signed in. An address was given when [machineId]
 * is set, and the server at it is the only one offered when the account can use it. Otherwise
 * every server of the account is offered.
 */
fun serversAt(servers: List<LinkedServer>, machineId: String): List<LinkedServer> {
    val there = servers.filter { machineId.isNotEmpty() && it.id == machineId }
    return there.ifEmpty { servers }
}

private const val TWO_STEP_CODE = "1029"
private const val REFUSED = 401

/** Why plex.tv did not sign an account in, in words that say what to do next. */
fun plexSignInProblem(status: Int, body: String, addressGiven: Boolean): String = when {
    status != REFUSED -> "Plex answered with error $status."
    TWO_STEP_CODE in body -> "This Plex account uses two-step verification. Use a Plex link code to sign in."
    addressGiven -> "Plex did not accept that sign-in. Check the email and password, or use a Plex link code."
    else -> "Plex did not accept that sign-in. For Emby or Jellyfin, give the server address as well."
}

/** The host part of an address, for naming a server in the profile list. */
fun hostOf(url: String): String = url.substringAfter("://").substringBefore('/').substringBefore(':')

/** No port, or port 443, means TLS. Any other port, such as 8096 or 32400, is treated as plain http. */
private fun defaultScheme(address: String): String {
    val port = address.substringBefore('/').substringAfterLast(':', "")
    return if (port.isEmpty() || port == "443") "https" else "http"
}
