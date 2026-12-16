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
// Far enough back that a feed shown some hours later than the one the guide lists still has its current program.
private val GUIDE_BEHIND = Duration.ofHours(4)
private const val HOUR_SECONDS = 3600L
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
    /** The guide channel found under each name a playlist channel goes by. See [nameKey] and [baseKey]. */
    val aliases: Map<String, String> = emptyMap(),
    /** For each name in [aliases], how many hours after the main feed its guide channel runs. See [feedHours]. */
    val feedHours: Map<String, Int> = emptyMap(),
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

// Only feeds whose schedule is known from another feed's are here. A Mountain or Central feed keeps
// no fixed distance from East, so it is not matched to one.
private val FEED_WORDS = setOf("hd", "sd", "fhd", "uhd", "4k", "east", "west", "pacific", "feed")
private val LATE_FEEDS = setOf("west", "pacific")
private const val WEST_HOURS = 3
private val WORD_BREAK = Regex("""[^\p{L}\p{N}]+""")
private val PLUS_HOURS = Regex("""\+(\d)(?!\d)""")
private const val BASE_KEY = "base:"

private fun wordsOf(name: String?): List<String> =
    name.orEmpty().replace(BRACKETED, " ").replace(PLUS_HOURS, " ").lowercase().split(WORD_BREAK).filter { it.isNotEmpty() }

/**
 * A channel's name without the words at its end that say which feed it is, such as East, HD or +1.
 * The feeds of one channel share this, so a feed the guide does not list can take the schedule of
 * one it does, moved by the hours between them. See [feedHours].
 */
fun baseKey(name: String?): String? =
    wordsOf(name).dropLastWhile { it in FEED_WORDS }.joinToString("").takeIf { it.isNotEmpty() }?.let { BASE_KEY + it }

/**
 * How many hours after the main feed a channel shows the same schedule, going by its name. A West
 * or Pacific feed runs three hours after East, and a "+1" channel one hour after its parent.
 */
fun feedHours(name: String?): Int {
    val plus = PLUS_HOURS.find(name.orEmpty().replace(BRACKETED, " "))?.groupValues?.get(1)?.toInt() ?: 0
    val late = wordsOf(name).takeLastWhile { it in FEED_WORDS }.firstOrNull { it in LATE_FEEDS }
    return plus + if (late != null) WEST_HOURS else 0
}

/** Everything the channels can be found under in a guide: their ids, their names, and their names without the feed. */
fun guideKeys(channels: List<PlaylistChannel>): Set<String> =
    channels.flatMap { listOfNotNull(guideKey(it.guideId), nameKey(it.name), baseKey(it.name)) }.toSet()

/** The site whose index of guide files is read to find a guide for a playlist that names none. */
const val GUIDE_INDEX = "https://epgshare01.online/epgshare01/"
private val COUNTRY_ID = Regex("""\.([a-z]{2})$""")
private val GUIDE_FILE = Regex("""epg_ripper_([A-Z]{2})\d+\.xml\.gz""")
private const val MOST_COUNTRIES = 3
private const val FEWEST_CHANNELS = 5

/**
 * The countries a playlist's channels are from, read from the country code that ends a channel's
 * id, as in "News.us". Those with the most channels come first. A country with only a few channels
 * is left out, as is everything past the third, so that a guide is not fetched for a handful of channels.
 */
fun playlistCountries(channels: List<PlaylistChannel>): List<String> =
    channels.mapNotNull { COUNTRY_ID.find(it.guideId.orEmpty().substringBefore('@').lowercase())?.groupValues?.get(1) }
        .groupingBy { it }.eachCount().entries
        .filter { it.value >= FEWEST_CHANNELS }.sortedByDescending { it.value }.take(MOST_COUNTRIES).map { it.key }

/**
 * The addresses of the guide files for some countries, out of the text of the site's index. A
 * country's file is named for its code and a number, which the site changes from time to time, so
 * the name is read from the index and never assumed.
 */
fun guidesIn(index: String, countries: List<String>): List<String> {
    val files = GUIDE_FILE.findAll(index).distinctBy { it.value }.toList()
    return countries.flatMap { country -> files.filter { it.groupValues[1] == country.uppercase() } }.map { GUIDE_INDEX + it.value }
}

/** Finds guides for a playlist that names none, from the countries of its channels. Nothing is opened for a playlist with no country to go on. */
fun findGuides(channels: List<PlaylistChannel>, open: (String) -> InputStream): List<String> {
    val countries = playlistCountries(channels)
    return listOfNotNull(GUIDE_INDEX.takeIf { countries.isNotEmpty() }).flatMap { address ->
        open(address).use { stream -> guidesIn(stream.bufferedReader().readText(), countries) }
    }
}

/**
 * Which guide channel each channel name stands for, and for a name without its feed, how many hours
 * after the main feed that guide channel runs.
 */
@DoNotMutate
data class GuideNames(val aliases: Map<String, String> = emptyMap(), val feedHours: Map<String, Int> = emptyMap())

private fun <V> firstOfEach(maps: List<Map<String, V>>): Map<String, V> {
    val merged = LinkedHashMap<String, V>()
    maps.forEach { map -> map.forEach { (name, value) -> merged.putIfAbsent(name, value) } }
    return merged
}

/** The names found in several guides, as one list. The first guide to give a name keeps it. */
fun mergedNames(reads: List<GuideRead>): GuideNames =
    GuideNames(firstOfEach(reads.map { it.aliases }), firstOfEach(reads.map { it.feedHours }))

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
    return GuideRead(reader.entries, reader.seen.size, reader.matched.size, problem, reader.aliases, reader.hoursBehind)
}

private class GuideReader(private val wanted: Set<String>, private val from: Instant, private val to: Instant) : DefaultHandler() {
    val entries = mutableListOf<GuideEntry>()

    /** Every channel the guide has programmes for, and the ones among them that the playlist has. */
    val seen = HashSet<String>()
    val matched = HashSet<String>()

    /** The first guide channel found under each name the playlist's channels go by, and those guide channels. */
    val aliases = LinkedHashMap<String, String>()
    val hoursBehind = LinkedHashMap<String, Int>()
    private val wantedByName = HashSet<String>()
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

    /**
     * A guide channel can carry several names. Each one a playlist channel goes by, whole or without
     * its feed, points at this guide channel unless an earlier guide channel already took that name.
     */
    private fun named() {
        val id = channel.takeIf { reading }
        val name = text.toString()
        reading = false
        if (id == null) return
        listOfNotNull(nameKey(name), baseKey(name)).filter { it in wanted }.forEach { key ->
            if (aliases.putIfAbsent(key, id) == null) {
                wantedByName += id
                hoursBehind[key] = feedHours(name)
            }
        }
    }

    private fun titled() {
        if (reading) current = current?.copy(title = text.toString().trim())
        reading = false
    }

    private fun keyFor(id: String?): String? {
        val key = guideKey(id) ?: return null
        seen += key
        return key.takeIf { it in wanted || it in wantedByName }?.also { matched += it }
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

/**
 * Gives every channel an id of its own and turns the guide into programs the guide screen can lay
 * out. [names] says which guide channel each channel name stands for.
 */
fun playlistData(channels: List<PlaylistChannel>, guide: List<GuideEntry>, names: GuideNames = GuideNames()): PlaylistData {
    val numbered = channels.withIndex().map { (index, channel) -> channel.copy(id = "$PLAYLIST_ID_PREFIX$index") }
    // Two guides can both cover a channel. The first one read wins.
    val byKey = guide.distinctBy { it.channel to it.start }.groupBy { it.channel }
    val programs = numbered.flatMap { channel -> entriesFor(channel, byKey, names).map { programFor(channel, it) } }
    return PlaylistData(numbered, programs)
}

/**
 * A channel's guide is the one under its id. A channel whose id finds nothing takes the guide
 * channel of the same name, and failing that the schedule of another feed of the same channel.
 */
private fun entriesFor(channel: PlaylistChannel, byKey: Map<String, List<GuideEntry>>, names: GuideNames): List<GuideEntry> {
    val byId = guideKey(channel.guideId)?.let { byKey[it] }.orEmpty()
    val byName = nameKey(channel.name)?.let { names.aliases[it] }?.let { byKey[it] }.orEmpty()
    return byId.ifEmpty { byName }.ifEmpty { fromOtherFeed(channel, byKey, names) }
}

/**
 * Another feed's schedule, moved to when this feed shows it. A West feed given the East schedule
 * shows each program three hours later, and an East feed given the West schedule three hours earlier.
 */
private fun fromOtherFeed(channel: PlaylistChannel, byKey: Map<String, List<GuideEntry>>, names: GuideNames): List<GuideEntry> {
    val key = baseKey(channel.name) ?: return emptyList()
    val later = (feedHours(channel.name) - (names.feedHours[key] ?: 0)) * HOUR_SECONDS
    val listed = names.aliases[key]?.let { byKey[it] }.orEmpty()
    return listed.map { it.copy(start = it.start.plusSeconds(later), end = it.end.plusSeconds(later)) }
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
            reports += guideReports(playlist.name, guidesFor(playlist, file)) { address ->
                readGuide(address, file.channels, now, ::openPlaylistAddress)
            }
        }
        val reads = reports.map { it.read }
        val data = playlistData(channels, reads.flatMap { it.entries }, mergedNames(reads))
        return PlaylistData(data.channels, data.programs, reports)
    }

    /**
     * The guides to read for a playlist: the ones entered or named in it, and otherwise, in the build
     * made outside the app stores, the ones found for the countries of its channels. A lookup that
     * fails costs the guide, not the channels.
     */
    private fun guidesFor(playlist: Playlist, file: PlaylistFile): List<String> {
        val given = guideAddresses(playlist.guideUrl, file.guideUrls)
        if (given.isNotEmpty() || !BuildConfig.KIOSK) return given
        return runCatching { findGuides(file.channels, ::openPlaylistAddress) }.getOrDefault(emptyList())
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

/** Reads the part of a guide that covers the channels from four hours ago to twelve hours ahead, keeping what was read if the file gives out. */
fun readGuide(url: String, channels: List<PlaylistChannel>, now: Instant, open: (String) -> InputStream): GuideRead =
    open(url).use { stream -> readXmltv(unzipped(stream), guideKeys(channels), now.minus(GUIDE_BEHIND), now.plus(GUIDE_AHEAD)) }

/** Reads the part of a playlist's guide that covers its channels from four hours ago to twelve hours ahead. */
fun fetchGuide(url: String, channels: List<PlaylistChannel>, now: Instant, open: (String) -> InputStream): List<GuideEntry> {
    val wanted = guideKeys(channels)
    // A playlist with no guide address has no guide, and nothing is opened for it.
    return listOfNotNull(url.takeIf { it.isNotBlank() }).flatMap { address ->
        open(address).use { stream -> parseXmltv(unzipped(stream), wanted, now.minus(GUIDE_BEHIND), now.plus(GUIDE_AHEAD)) }
    }
}
