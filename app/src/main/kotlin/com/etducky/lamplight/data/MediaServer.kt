package com.etducky.lamplight.data

/** The kinds of server the app can talk to. The label is what the sign-in screen shows. */
@DoNotMutate
enum class ServerKind(val label: String) {
    EMBY("Emby"),
    JELLYFIN("Jellyfin"),
    PLEX("Plex"),
}

/** What this device can decode or pass through, in the codec names Emby and Jellyfin use. */
@DoNotMutate
data class DeviceCodecs(
    val video: Set<String>,
    val audio: Set<String>,
    /** False when the original file must not be played as it is, because the player cannot open that kind of file. */
    val direct: Boolean = true,
) {
    companion object {
        /** Claims no decoders at all, which makes every server convert the stream to plain H.264 and AAC. */
        val NONE = DeviceCodecs(emptySet(), emptySet())
    }
}

@DoNotMutate
enum class PlaybackEvent { START, PROGRESS, STOPPED }

/** A short code the user types at a web page to connect an account, as Plex does on TVs. */
@DoNotMutate
data class LinkCode(val id: String, val code: String, val url: String)

/**
 * A server a linked account can use: its own, or one a friend shares with it. Addresses are in
 * the order to try them.
 */
@DoNotMutate
data class LinkedServer(
    val name: String,
    val owned: Boolean,
    val token: String,
    val addresses: List<String>,
    val accountId: String,
    val accountName: String,
    /** The id the server gives for itself, for telling which server is at an address. */
    val id: String = "",
)

/**
 * Everything the screens and the player ask of a media server. Each kind of server has one
 * implementation, and nothing outside the data package knows which one it is talking to.
 * Items come back in one shape whatever the server calls its fields.
 */
interface MediaServer {
    /** False where the server has no per-item favorites. The favorite controls are then hidden. */
    val supportsFavorites: Boolean

    /** Whether the server can drop frames to a chosen rate when it converts a stream. */
    val limitsFrameRate: Boolean

    /** True when sign-in is by link code rather than by username and password. */
    val usesLinkCode: Boolean

    /** Headers the video and audio player must send with every request. */
    val streamHeaders: Map<String, String>

    /**
     * Signs in to the server at an address. Emby and Jellyfin sign in here whichever of the two the
     * address is. A Plex server at the address is reported with [PlexAddress].
     */
    suspend fun login(server: String, username: String, password: String)

    /**
     * Signs an account in with its email or username and password and gives the servers it can
     * use, as Plex does at plex.tv. [addressGiven] only shapes the words of a refusal.
     */
    suspend fun accountServers(username: String, password: String, addressGiven: Boolean): List<LinkedServer>

    suspend fun requestLinkCode(): LinkCode

    /** Checks once whether the code has been entered. Null until it has, then the account's servers. */
    suspend fun completeLink(link: LinkCode): List<LinkedServer>?

    /** Signs in to one of the servers a linked account can use. */
    suspend fun signInTo(server: LinkedServer)

    suspend fun views(): List<Item>
    suspend fun resume(): List<Item>
    suspend fun nextUp(): List<Item>
    suspend fun latest(): List<Item>
    suspend fun browse(query: BrowseQuery, startIndex: Int, limit: Int): ItemsPage
    suspend fun genres(parentId: String?): List<String>

    /** Rows of suggestions drawn only from what is on the server. */
    suspend fun recommendations(): List<Shelf>

    suspend fun similar(itemId: String): List<Item>

    /** Trailer files the server holds for a title. Servers that have no such thing return none. */
    suspend fun localTrailers(itemId: String): List<Item> = emptyList()

    suspend fun item(id: String): Item
    suspend fun seasons(seriesId: String): List<Item>
    suspend fun episodes(seriesId: String, seasonId: String): List<Item>
    suspend fun nextUpIn(seriesId: String): Item?
    suspend fun nextEpisode(episode: Item): Item?
    suspend fun tracks(albumId: String): List<Item>

    suspend fun channels(): List<Item>
    suspend fun recordings(): List<Item>
    suspend fun programs(windowStart: String, windowEnd: String): List<Item>

    suspend fun setPlayed(id: String, played: Boolean)
    suspend fun setFavorite(id: String, favorite: Boolean)

    /** How to play the item on this device. Null means the server offered nothing playable. */
    suspend fun playbackPlan(itemId: String, codecs: DeviceCodecs, choice: TrackChoice): StreamPlan?

    /** The intro as a range of milliseconds, when the server has marked one. */
    suspend fun introRange(item: Item): LongRange?

    suspend fun report(event: PlaybackEvent, report: PlaybackReport)

    fun posterUrl(item: Item): String
    fun wideUrl(item: Item): String
    fun backdropUrl(item: Item): String
    fun squareUrl(item: Item): String
    fun audioUrl(track: Item): String
}
