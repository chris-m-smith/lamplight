package com.etducky.lamplight.data

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

@DoNotMutate
data class ExternalSubtitle(val url: String, val mimeType: String, val language: String?, val label: String?)

/** Everything the player needs to start a stream and report on it. */
data class StreamPlan(
    val itemId: String,
    val url: String,
    val isTranscode: Boolean,
    val mediaSourceId: String,
    val playSessionId: String?,
    val liveStreamId: String?,
    val subtitles: List<ExternalSubtitle>,
    val audioLanguage: String? = null,
    val subtitleLanguage: String? = null,
    val durationTicks: Long? = null,
    val subtitlesOff: Boolean = false,
    /**
     * Where the picked audio stream sits among the file's audio streams, counting from 0, or -1 when
     * none was picked. The player picks by position, because two streams can share a language and a
     * file can leave the language out.
     */
    val audioOrdinal: Int = -1,
    /** True for a playlist channel, which plays straight from its address with no media server involved. */
    val local: Boolean = false,
    /** Headers a playlist channel's address asks for. A media server's sign-in headers are added by the player instead. */
    val headers: Map<String, String> = emptyMap(),
    /** The kind of file the original is, as the server names it, such as mkv. Shown beside "Original file". */
    val container: String? = null,
    /** True when the server offered no converted stream and its address was put together here. */
    val built: Boolean = false,
) {
    val playMethod: String get() = if (isTranscode) "Transcode" else "DirectStream"
}

private val SUBTITLE_MIME_BY_EXTENSION = mapOf(
    "srt" to "application/x-subrip",
    "vtt" to "text/vtt",
    "ass" to "text/x-ssa",
    "ssa" to "text/x-ssa",
)

/** A stream that is just an address, as a playlist channel is. */
private val SEEK_STEPS = listOf(15 to 60_000L, 5 to 30_000L, 0 to 10_000L)

/** How far one press of Left or Right moves: ten seconds, growing to thirty and then sixty while the button is held. */
fun seekStepMs(repeats: Int): Long = SEEK_STEPS.first { repeats >= it.first }.second

/** Where a move lands. It stays inside the title, or at least at or after its start when the length is not known. */
fun seekTarget(positionMs: Long, durationMs: Long, moveMs: Long): Long {
    val moved = maxOf(0L, positionMs + moveMs)
    return if (durationMs > 0) minOf(moved, durationMs) else moved
}

/** When the title will finish if it plays on from here. Null for live channels and anything else with no known length. */
fun endsAt(now: Instant, positionMs: Long, durationMs: Long): Instant? =
    if (durationMs <= 0 || positionMs > durationMs) null else now.plusMillis(durationMs - positionMs)

fun clockText(time: Instant, zone: ZoneId, locale: Locale): String =
    DateTimeFormatter.ofPattern("h:mm a", locale).format(time.atZone(zone))

/** The time of day, and when the title ends when that is known: "10:47 PM     Ends 11:52 PM". */
fun playbackClock(now: Instant, positionMs: Long, durationMs: Long, zone: ZoneId, locale: Locale): String {
    val end = endsAt(now, positionMs, durationMs)?.let { "Ends ${clockText(it, zone, locale)}" }
    return listOfNotNull(clockText(now, zone, locale), end).joinToString("     ")
}

/** "42:10 / 2:35:00", or the position alone when the length is not known. */
fun positionText(positionMs: Long, durationMs: Long): String {
    val length = durationMs.takeIf { it > 0 }?.let { formatTicks(it * TICKS_PER_MS) }
    return listOfNotNull(formatTicks(maxOf(0L, positionMs) * TICKS_PER_MS), length).joinToString(" / ")
}

fun localPlan(id: String, url: String, headers: Map<String, String> = emptyMap()) = StreamPlan(
    itemId = id,
    url = url,
    isTranscode = false,
    mediaSourceId = "",
    playSessionId = null,
    liveStreamId = null,
    subtitles = emptyList(),
    local = true,
    headers = headers,
)

/**
 * Whether a stream that failed is answered by asking the server to convert the title fully. That is
 * tried once, for the original file and for a stream the server repackaged or converted on its own.
 * A stream that was asked for as converted, and a playlist channel, have nothing further to fall back on.
 */
fun triesConversion(plan: StreamPlan, choice: TrackChoice): Boolean = !plan.local && !choice.convert

/** What the player says when a stream fails: that a converted stream is on its way, or what went wrong. */
fun playbackNotice(problem: String, plan: StreamPlan, choice: TrackChoice): String =
    if (triesConversion(plan, choice)) {
        "This did not play on this device as it is. Asking the server to convert it."
    } else {
        listOf(problem, streamDetail(plan)).filter { it.isNotEmpty() }.joinToString(" ")
    }

/** What is known about a stream that failed, for working out why: the kind of file and how the stream was asked for. */
fun streamDetail(plan: StreamPlan): String = listOfNotNull(
    plan.container?.let { "File type: $it." },
    "The server offered no converted stream, so Lamplight asked for one by address.".takeIf { plan.built },
).joinToString(" ")

/**
 * What to call a subtitle track in the options panel: the name the file gives it, or else its
 * language, or else its place in the list. Files often leave the name out, and write the language
 * as a code such as "eng" or "und" for unknown.
 */
fun subtitleName(label: String?, language: String?, place: Int): String {
    val code = language.orEmpty().trim().takeIf { it.isNotEmpty() && it != "und" }
    val spoken = code?.let { Locale.forLanguageTag(it).getDisplayLanguage(Locale.ENGLISH) }?.takeIf { it.isNotBlank() }
    return label?.trim()?.takeIf { it.isNotEmpty() } ?: spoken ?: "Subtitles ${place + 1}"
}

/**
 * What the player is waiting for when a title has been asked for and nothing has played yet. A
 * converted stream starts only once the server has made the first part of it, which is slow for
 * large files and on a busy server.
 */
fun waitingFor(plan: StreamPlan): String = when {
    plan.local -> "Waiting for the channel to answer."
    plan.isTranscode -> "The server is converting this title for this device. It starts once the first part is ready."
    else -> "Waiting for the server to send the file."
}

/** Raised when the server's answer rules playback out, with a sentence that says why. */
class PlaybackRefused(message: String) : Exception(message)

/**
 * Why a title that needs converting cannot be played, or null when it can. The server says so
 * itself when the signed-in account is not allowed to have video converted.
 */
fun conversionRefusal(source: MediaSource, converts: Boolean): String? {
    val refused = converts && source.transcodingUrl == null && !source.supportsTranscoding
    val kind = source.container?.let { " File type: $it." }.orEmpty()
    return "This title has to be converted to play on this device, and the server does not allow that for your account. The server's owner can turn it on for your user.$kind".takeIf { refused }
}

/**
 * Picks the stream the server offered. The original file is used whenever the server
 * says this device can play it. Otherwise the server's HLS transcode is used.
 */
fun planStream(
    baseUrl: String,
    itemId: String,
    info: PlaybackInfo,
    choice: TrackChoice = TrackChoice(),
    deviceId: String = "",
    codecs: DeviceCodecs = DeviceCodecs.NONE,
): StreamPlan? {
    val source = info.mediaSources.firstOrNull { it.id == choice.version } ?: info.mediaSources.firstOrNull() ?: return null
    // Asking for a converted stream rules the original file out, even when the server still offers it.
    // So does a file the player cannot open.
    val converts = choice.convert || !codecs.direct
    conversionRefusal(source, converts)?.let { throw PlaybackRefused(it) }
    val direct = playsOriginal(source, converts)
    val built = !direct && source.transcodingUrl == null
    val asked = convertedPath(itemId, source, info.playSessionId, choice, deviceId to codecs).takeIf { converts }
    val path = if (direct) directPath(itemId, source, info.playSessionId) else source.transcodingUrl ?: asked
    return path?.let {
        StreamPlan(
            itemId = itemId,
            url = absolute(baseUrl, it),
            isTranscode = !direct,
            mediaSourceId = source.id,
            container = source.container,
            built = built,
            playSessionId = info.playSessionId,
            liveStreamId = source.liveStreamId,
            subtitles = externalSubtitles(baseUrl, source),
            audioLanguage = languageOf(source, choice.audioIndex),
            subtitleLanguage = languageOf(source, choice.subtitleIndex),
            subtitlesOff = choice.subtitleIndex == SUBTITLES_OFF,
            audioOrdinal = source.mediaStreams.filter { it.type == "Audio" }.indexOfFirst { it.index == choice.audioIndex },
        )
    }
}

private fun playsOriginal(source: MediaSource, converts: Boolean): Boolean =
    (source.supportsDirectStream || source.supportsDirectPlay) && !converts

private const val CONVERTED_AUDIO_BITRATE = 192_000

/**
 * The address of a converted stream, built here for a server that was asked to convert and offered
 * none. A full conversion asks for H.264 video and AAC sound, which every device plays. A
 * repackaged stream also names what the device already plays, so the server copies it.
 */
private fun convertedPath(
    itemId: String,
    source: MediaSource,
    playSessionId: String?,
    choice: TrackChoice,
    device: Pair<String, DeviceCodecs>,
): String {
    val fields = listOf(
        "MediaSourceId" to source.id,
        "PlaySessionId" to playSessionId.orEmpty(),
        "DeviceId" to device.first,
        "VideoCodec" to streamVideoCodecs(device.second),
        "AudioCodec" to streamAudioCodecs(device.second),
        "SegmentContainer" to "ts",
        "MaxAudioChannels" to "6",
        "VideoBitRate" to (bitrateFor(choice.maxHeight) - CONVERTED_AUDIO_BITRATE).toString(),
        "AudioBitRate" to CONVERTED_AUDIO_BITRATE.toString(),
    ) + listOfNotNull(
        ("MaxWidth" to choice.maxWidth.toString()).takeIf { choice.maxHeight > 0 },
        ("AudioStreamIndex" to choice.audioIndex.toString()).takeIf { choice.audioIndex >= 0 },
        ("SubtitleStreamIndex" to choice.subtitleIndex.toString()).takeIf { choice.subtitleIndex >= 0 },
        ("SubtitleMethod" to "Encode").takeIf { choice.subtitleIndex >= 0 },
    )
    return "/Videos/$itemId/master.m3u8?" + fields.joinToString("&") { (name, value) -> "$name=$value" }
}

private fun directPath(itemId: String, source: MediaSource, playSessionId: String?): String =
    source.directStreamUrl
        ?: "/Videos/$itemId/stream?static=true&MediaSourceId=${source.id}&PlaySessionId=${playSessionId.orEmpty()}"

private fun absolute(baseUrl: String, path: String): String = when {
    "://" in path -> path
    path.startsWith("/") -> baseUrl + path
    else -> "$baseUrl/$path"
}

private fun externalSubtitles(baseUrl: String, source: MediaSource): List<ExternalSubtitle> =
    source.mediaStreams
        .filter { it.type == "Subtitle" && it.deliveryMethod == "External" }
        .mapNotNull { externalSubtitle(baseUrl, it) }

private fun externalSubtitle(baseUrl: String, stream: MediaStream): ExternalSubtitle? {
    val url = stream.deliveryUrl ?: return null
    val extension = url.substringBefore('?').substringAfterLast('.').lowercase()
    val mimeType = SUBTITLE_MIME_BY_EXTENSION[extension] ?: return null
    return ExternalSubtitle(absolute(baseUrl, url), mimeType, stream.language, stream.displayTitle)
}

/** The player selects embedded tracks by language, so a chosen stream is passed on as its language. */
private fun languageOf(source: MediaSource, streamIndex: Int): String? =
    source.mediaStreams.firstOrNull { streamIndex >= 0 && it.index == streamIndex }?.language

/** The intro as a range of milliseconds, when the server has marked one. */
fun introRange(chapters: List<Chapter>): LongRange? {
    val start = chapters.firstOrNull { it.markerType == "IntroStart" }?.startPositionTicks ?: return null
    val end = chapters.firstOrNull { it.markerType == "IntroEnd" && it.startPositionTicks > start } ?: return null
    return (start / TICKS_PER_MS)..(end.startPositionTicks / TICKS_PER_MS)
}

/** The episode that follows [currentId] in a list that is already in viewing order. */
fun nextAfter(episodes: List<Item>, currentId: String): Item? {
    val position = episodes.indexOfFirst { it.id == currentId }
    return if (position < 0) null else episodes.getOrNull(position + 1)
}
