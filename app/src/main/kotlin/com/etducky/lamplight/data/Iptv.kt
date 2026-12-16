package com.etducky.lamplight.data

import com.etducky.lamplight.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.helpers.DefaultHandler
import java.io.BufferedInputStream
import java.io.IOException
import java.io.InputStream
import java.io.StringReader
import java.time.Duration
import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.util.zip.GZIPInputStream
import javax.xml.parsers.SAXParserFactory

// Live TV from a playlist, with no media server involved. A playlist is an M3U file of channels,
// optionally with an XMLTV file that says what is on. This is only in builds made outside the app stores.

const val PLAYLIST_ID_PREFIX = "iptv-"
private const val GZIP_FIRST = 0x1f
private const val GZIP_SECOND = 0x8b
private const val TIME_DIGITS = 14
private val FRESH_FOR = Duration.ofHours(3)
private val GUIDE_BEHIND = Duration.ofHours(1)
private val GUIDE_AHEAD = Duration.ofHours(12)
private val ATTRIBUTE = Regex("""([\w-]+)="([^"]*)"""")
private val SEPARATORS = Regex("""[,\s]+""")
private const val OPTION_LINE = "#EXTVLCOPT:"
private val OPTION_HEADERS = mapOf("http-user-agent" to "User-Agent", "http-referrer" to "Referer")
private val PAGE_SITES = setOf("youtube.com", "youtu.be", "twitch.tv")
private const val MOST_OWN_GUIDES = 3
private val XMLTV_TIME = DateTimeFormatter.ofPattern("yyyyMMddHHmmss Z")

@DoNotMutate
@Serializable
data class Playlist(val name: String, val playlistUrl: String, val guideUrl: String = "")

data class PlaylistChannel(
    val name: String,
    val url: String = "",
    val logo: String? = null,
    val group: String? = null,
    val guideId: String? = null,
    val id: String = "",
    /** Headers the channel's address asks for, such as a player name. */
    val headers: Map<String, String> = emptyMap(),
) {
    fun toItem() = Item(id = id, name = name, type = "TvChannel")
}

@DoNotMutate
data class GuideEntry(val channel: String, val start: Instant, val end: Instant, val title: String = "")

/** What a playlist file holds: its channels, and the guide addresses its first line names. */
@DoNotMutate
class PlaylistFile(val channels: List<PlaylistChannel>, val guideUrls: List<String>)

@DoNotMutate
class PlaylistData(val channels: List<PlaylistChannel>, val programs: List<Item>, val guides: List<GuideReport> = emptyList())

/** What came of reading one guide file: the programmes kept, and enough about the rest to say why there are few or none. */
@DoNotMutate
data class GuideRead(
    val entries: List<GuideEntry> = emptyList(),
    /** How many channels the guide has programmes for. */
    val channels: Int = 0,
    /** How many of those are channels of the playlist. */
    val matched: Int = 0,
    /** Why reading stopped early, when it did. */
    val problem: String? = null,
)

/** One guide a playlist was given, and what came of reading it. An empty address stands for a playlist with no guide at all. */
@DoNotMutate
data class GuideReport(val playlist: String, val address: String, val read: GuideRead)

/** The site a guide comes from, which is enough to tell guides apart on screen. */
private fun siteOf(address: String): String = address.substringAfter("://").substringBefore('/')

/**
 * One line that says how a guide did, for the guide screen. It tells apart the ways a guide comes
 * up empty: no address, an address that does not answer, a guide for other channels, and a guide
 * with nothing scheduled now.
 */
fun guideSummary(report: GuideReport): String {
    val read = report.read
    val guide = "The guide from ${siteOf(report.address)}"
    val stopped = read.problem?.let { " Reading stopped early: $it" }.orEmpty()
    return when {
        report.address.isBlank() -> "${report.playlist} has no guide address. Add one under Live TV playlists."
        read.channels == 0 && read.problem != null -> "$guide could not be read. ${read.problem}"
        read.channels == 0 -> "$guide holds no programmes."
        read.matched == 0 -> "$guide covers ${read.channels} channels, and none of them are in ${report.playlist}.$stopped"
        read.entries.isEmpty() -> "$guide knows ${read.matched} of the channels in ${report.playlist}, with nothing listed for the coming hours. It may be out of date.$stopped"
        else -> "$guide has programs for ${read.matched} of the channels in ${report.playlist}.$stopped"
    }
}

/**
 * Reads an M3U playlist. A channel is an #EXTINF line followed by its address. The first line can
 * name guide addresses, and an #EXTVLCOPT line can name a header the channel's address asks for.
 */
fun readPlaylist(lines: Sequence<String>): PlaylistFile {
    val reader = PlaylistReader()
    lines.map { it.trim() }.forEach(reader::read)
    return PlaylistFile(reader.channels, reader.guideUrls)
}

fun parseM3u(lines: Sequence<String>): List<PlaylistChannel> = readPlaylist(lines).channels

private class PlaylistReader {
    val channels = mutableListOf<PlaylistChannel>()
    var guideUrls = emptyList<String>()
    private var pending: PlaylistChannel? = null

    fun read(line: String) {
        when {
            line.startsWith("#EXTM3U") -> guideUrls = guidesNamedIn(line)
            line.startsWith("#EXTINF") -> pending = channelFrom(line)
            line.startsWith(OPTION_LINE) -> pending = pending?.withOption(line.removePrefix(OPTION_LINE))
            line.isEmpty() || line.startsWith("#") -> Unit
            else -> {
                pending?.at(line)?.let { channels += it }
                pending = null
            }
        }
    }
}

private fun guidesNamedIn(firstLine: String): List<String> {
    val attributes = ATTRIBUTE.findAll(firstLine).associate { it.groupValues[1] to it.groupValues[2] }
    return (attributes["x-tvg-url"] ?: attributes["url-tvg"]).orEmpty().split(SEPARATORS).filter { it.isNotBlank() }
}

private fun PlaylistChannel.withOption(option: String): PlaylistChannel {
    val header = OPTION_HEADERS[option.substringBefore('=').trim()] ?: return this
    return copy(headers = headers + (header to option.substringAfter('=').trim()))
}

/**
 * The channel at its address, or null when the address is not one a player can open. Headers can
 * follow the address after a bar, as in http://host/stream|User-Agent=Name.
 */
private fun PlaylistChannel.at(line: String): PlaylistChannel? {
    val address = line.substringBefore('|')
    val extra = line.substringAfter('|', "").split('&').filter { '=' in it }.associate { it.substringBefore('=') to it.substringAfter('=') }
    return copy(url = address, headers = headers + extra).takeIf { isStream(address) }
}

/** Playlists also list web pages, such as a channel's page on a video site, which no player can open. */
fun isStream(address: String): Boolean {
    val host = address.substringAfter("://").substringBefore('/').substringBefore(':')
    val site = host.split('.').takeLast(2).joinToString(".")
    return (address.startsWith("http://") || address.startsWith("https://")) && site !in PAGE_SITES
}

/**
 * The guides to read for a playlist: the ones entered for it, otherwise the ones the playlist names
 * itself. A playlist that names a long list of guides gets none, because reading them all takes minutes.
 */
fun guideAddresses(entered: String, own: List<String>): List<String> =
    entered.split(SEPARATORS).filter { it.isNotBlank() }.ifEmpty { own.takeIf { it.size <= MOST_OWN_GUIDES }.orEmpty() }

/** What to tell someone adding a playlist about its guide, before it is added. Empty when there is nothing to say. */
fun guideNote(entered: String, own: List<String>): String =
    if (entered.isBlank() && own.size > MOST_OWN_GUIDES) {
        "This playlist names ${own.size} guides, which is too many to load. " +
            "Enter the guide addresses you want, or press Add playlist again to add it with no guide."
    } else {
        ""
    }

/** The name is whatever follows the comma after the last quoted attribute. */
private fun channelFrom(line: String): PlaylistChannel {
    val attributes = ATTRIBUTE.findAll(line).associate { it.groupValues[1] to it.groupValues[2] }
    val name = line.substringAfterLast('"').substringAfter(',').trim()
    return PlaylistChannel(
        name = name.ifEmpty { attributes["tvg-name"].orEmpty() },
        logo = attributes["tvg-logo"]?.takeIf { it.isNotEmpty() },
        group = attributes["group-title"]?.takeIf { it.isNotEmpty() },
        guideId = attributes["tvg-id"]?.takeIf { it.isNotEmpty() },
    )
}

private val BRACKETED = Regex("""\([^)]*\)|\[[^\]]*]""")
private const val NAME_KEY = "name:"

/**
 * A guide id as it is compared. Playlists and guides write the same channel's id in different
 * ways: in different case, with or without dots between the words, as in "ABCNews.us" and
 * "ABC.News.us", and with the feed added after an at sign, as in "News.us@East". Only the letters
 * and digits before any at sign are compared.
 */
fun guideKey(id: String?): String? =
    id?.substringBefore('@')?.lowercase()?.filter { it.isLetterOrDigit() }?.takeIf { it.isNotEmpty() }

/**
 * A channel's name as it is compared, for a channel the guide knows under another id. Notes in
 * brackets, such as "(720p)", and everything but letters and digits are set aside.
 */
fun nameKey(name: String?): String? =
    name.orEmpty().replace(BRACKETED, "").lowercase().filter { it.isLetterOrDigit() }.takeIf { it.isNotEmpty() }?.let { NAME_KEY + it }

/** Everything the channels can be found under in a guide: their ids and their names. */
fun guideKeys(channels: List<PlaylistChannel>): Set<String> =
    channels.flatMap { listOfNotNull(guideKey(it.guideId), nameKey(it.name)) }.toSet()

/** XMLTV writes times as 20261210190000 +0100. A time with no offset is taken as UTC. */
fun parseXmltvTime(text: String?): Instant? {
    val trimmed = text?.trim().orEmpty()
    val offset = trimmed.drop(TIME_DIGITS).trim().ifEmpty { "+0000" }
    return runCatching { OffsetDateTime.parse("${trimmed.take(TIME_DIGITS)} $offset", XMLTV_TIME).toInstant() }.getOrNull()
}

/**
 * Reads the programmes for the [wanted] channels that fall inside the window out of an XMLTV guide.
 * [wanted] holds the keys from [guideKeys]. A guide channel is matched by its id, or else by a name
 * the guide gives it. The file is read as it arrives and never held whole, because guides run to
 * tens of megabytes.
 */
fun parseXmltv(stream: InputStream, wanted: Set<String>, from: Instant, to: Instant): List<GuideEntry> {
    val reader = GuideReader(wanted, from, to)
    SAXParserFactory.newInstance().newSAXParser().parse(stream, reader)
    return reader.entries
}

/**
 * Reads a guide as [parseXmltv] does, and keeps what was read when the file turns out to be damaged
 * or the download stops part way. Large guides from the web often are, and the part before the
 * damage is still good.
 */
fun readXmltv(stream: InputStream, wanted: Set<String>, from: Instant, to: Instant): GuideRead {
    val reader = GuideReader(wanted, from, to)
    val problem = try {
        SAXParserFactory.newInstance().newSAXParser().parse(stream, reader)
        null
    } catch (e: SAXException) {
        "The file is damaged part way through."
    } catch (e: IOException) {
        "The download stopped part way through."
    }
    return GuideRead(reader.entries, reader.seen.size, reader.matched.size, problem)
}

private class GuideReader(private val wanted: Set<String>, private val from: Instant, private val to: Instant) : DefaultHandler() {
    val entries = mutableListOf<GuideEntry>()

    /** Every channel the guide has programmes for, and the ones among them that the playlist has. */
    val seen = HashSet<String>()
    val matched = HashSet<String>()

    /** Guide channels that are wanted by name and not by id, each with the name key it is wanted under. */
    private val byName = HashMap<String, String>()
    private var channel: String? = null
    private var current: GuideEntry? = null
    private var reading = false
    private val text = StringBuilder()

    /** Guides name a DTD the parser would otherwise try to fetch. Nothing outside the file is read. */
    override fun resolveEntity(publicId: String?, systemId: String?) = InputSource(StringReader(""))

    override fun startElement(uri: String?, localName: String?, qName: String?, attributes: Attributes) {
        when (qName) {
            "channel" -> channel = guideKey(attributes.getValue("id"))
            "display-name" -> read(channel != null)
            "programme" -> current = entryFrom(attributes)
            "title" -> read(current?.title?.isEmpty() == true)
        }
    }

    private fun read(wantedNow: Boolean) {
        reading = wantedNow
        text.setLength(0)
    }

    override fun characters(ch: CharArray, start: Int, length: Int) {
        if (reading) text.append(ch, start, length)
    }

    override fun endElement(uri: String?, localName: String?, qName: String?) {
        when (qName) {
            "display-name" -> named()
            "channel" -> channel = null
            "title" -> titled()
            "programme" -> {
                current?.let(entries::add)
                current = null
            }
        }
    }

    /** A guide channel can carry several names. The first one a playlist channel goes by is kept. */
    private fun named() {
        val key = nameKey(text.toString())?.takeIf { reading && it in wanted }
        val id = channel
        if (key != null && id != null) byName.putIfAbsent(id, key)
        reading = false
    }

    private fun titled() {
        if (reading) current = current?.copy(title = text.toString().trim())
        reading = false
    }

    private fun keyFor(id: String?): String? {
        val key = guideKey(id) ?: return null
        seen += key
        val found = key.takeIf { it in wanted } ?: byName[key]
        found?.let(matched::add)
        return found
    }

    private fun entryFrom(attributes: Attributes): GuideEntry? {
        val channel = keyFor(attributes.getValue("channel")) ?: return null
        val start = parseXmltvTime(attributes.getValue("start")) ?: return null
        val end = parseXmltvTime(attributes.getValue("stop")) ?: return null
        return GuideEntry(channel, start, end).takeIf { end > from && start < to }
    }
}

/** Guide files are often gzipped whatever their name says, so the first two bytes decide. */
fun unzipped(stream: InputStream): InputStream {
    val buffered = BufferedInputStream(stream)
    buffered.mark(2)
    val gzip = buffered.read() == GZIP_FIRST && buffered.read() == GZIP_SECOND
    buffered.reset()
    return if (gzip) GZIPInputStream(buffered) else buffered
}

/** Gives every channel an id of its own and turns the guide into programs the guide screen can lay out. */
fun playlistData(channels: List<PlaylistChannel>, guide: List<GuideEntry>): PlaylistData {
    val numbered = channels.withIndex().map { (index, channel) -> channel.copy(id = "$PLAYLIST_ID_PREFIX$index") }
    // Two guides can both cover a channel. The first one read wins.
    val byKey = guide.distinctBy { it.channel to it.start }.groupBy { it.channel }
    val programs = numbered.flatMap { channel -> entriesFor(channel, byKey).map { programFor(channel, it) } }
    return PlaylistData(numbered, programs)
}

/** A channel's guide is the one under its id. Only a channel whose id finds nothing is looked up by name. */
private fun entriesFor(channel: PlaylistChannel, byKey: Map<String, List<GuideEntry>>): List<GuideEntry> {
    val byId = guideKey(channel.guideId)?.let { byKey[it] }.orEmpty()
    return byId.ifEmpty { nameKey(channel.name)?.let { byKey[it] }.orEmpty() }
}

private fun programFor(channel: PlaylistChannel, entry: GuideEntry) = Item(
    id = "${channel.id}-${entry.start.epochSecond}",
    name = entry.title,
    type = "Program",
    channelId = channel.id,
    startDate = entry.start.toString(),
    endDate = entry.end.toString(),
)

/** Loads the saved playlists and keeps the result for a few hours. */
class PlaylistClient(private val session: Session) {
    private var loaded: PlaylistData? = null
    private var loadedAt: Instant = Instant.EPOCH
    private var loadedFrom: List<Playlist> = emptyList()

    val hasPlaylists: Boolean get() = BuildConfig.IPTV && session.playlists.isNotEmpty()

    fun forget() {
        loaded = null
    }

    suspend fun load(): PlaylistData {
        val playlists = session.playlists.takeIf { BuildConfig.IPTV }.orEmpty()
        val fresh = loaded?.takeIf { playlists == loadedFrom && Duration.between(loadedAt, Instant.now()) < FRESH_FOR }
        return fresh ?: withContext(Dispatchers.IO) { fetchAll(playlists) }.also {
            loaded = it
            loadedAt = Instant.now()
            loadedFrom = playlists
        }
    }

    /** What the player needs for a playlist channel, or null when the id belongs to a media server. */
    suspend fun stream(id: String): Pair<Item, StreamPlan>? {
        if (!id.startsWith(PLAYLIST_ID_PREFIX)) return null
        val channel = load().channels.firstOrNull { it.id == id } ?: return null
        return channel.toItem() to localPlan(id, channel.url, channel.headers)
    }

    private fun fetchAll(playlists: List<Playlist>): PlaylistData {
        val now = Instant.now()
        val channels = mutableListOf<PlaylistChannel>()
        val reports = mutableListOf<GuideReport>()
        playlists.forEach { playlist ->
            val file = fetchPlaylist(playlist.playlistUrl, ::openPlaylistAddress)
            channels += file.channels
            reports += guideReports(playlist.name, guideAddresses(playlist.guideUrl, file.guideUrls)) { address ->
                readGuide(address, file.channels, now, ::openPlaylistAddress)
            }
        }
        val data = playlistData(channels, reports.flatMap { it.read.entries })
        return PlaylistData(data.channels, data.programs, reports)
    }
}

/** Reads the playlist at an address. Used when adding a playlist too, to check the address works. */
fun fetchPlaylist(url: String, open: (String) -> InputStream): PlaylistFile =
    open(url).use { stream -> readPlaylist(unzipped(stream).bufferedReader().lineSequence()) }

/**
 * Reads each of a playlist's guides and says how each did. A guide that fails to load costs the
 * guide, not the channels, and the failure is kept so the guide screen can say what happened. A
 * playlist with no guide gets one report with an empty address.
 */
fun guideReports(playlist: String, addresses: List<String>, read: (String) -> GuideRead): List<GuideReport> {
    val reports = addresses.map { address ->
        val result = try {
            read(address)
        } catch (e: IOException) {
            GuideRead(problem = friendlyMessage(e))
        } catch (e: RuntimeException) {
            GuideRead(problem = "The address is not one that can be opened.")
        }
        GuideReport(playlist, address, result)
    }
    return reports.ifEmpty { listOf(GuideReport(playlist, "", GuideRead())) }
}

/** Reads the part of a guide that covers the channels from an hour ago to twelve hours ahead, keeping what was read if the file gives out. */
fun readGuide(url: String, channels: List<PlaylistChannel>, now: Instant, open: (String) -> InputStream): GuideRead =
    open(url).use { stream -> readXmltv(unzipped(stream), guideKeys(channels), now.minus(GUIDE_BEHIND), now.plus(GUIDE_AHEAD)) }

/** Reads the part of a playlist's guide that covers its channels from an hour ago to twelve hours ahead. */
fun fetchGuide(url: String, channels: List<PlaylistChannel>, now: Instant, open: (String) -> InputStream): List<GuideEntry> {
    val wanted = guideKeys(channels)
    // A playlist with no guide address has no guide, and nothing is opened for it.
    return listOfNotNull(url.takeIf { it.isNotBlank() }).flatMap { address ->
        open(address).use { stream -> parseXmltv(unzipped(stream), wanted, now.minus(GUIDE_BEHIND), now.plus(GUIDE_AHEAD)) }
    }
}
