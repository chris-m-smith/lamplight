package com.etducky.lamplight.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** The kinds of file the player opens itself. Anything else is repackaged by the server before it is played. */
private val PLAYER_CONTAINERS = listOf("mkv", "mp4", "m4v", "mov", "ts", "webm", "avi")

/** Other names servers use for the same kinds of file. */
private val CONTAINER_ALIASES = listOf("matroska", "mpegts", "3gp")

/** Every name is sent, so the server and the app agree on which files are played as they are. */
private val CONTAINERS = (PLAYER_CONTAINERS + CONTAINER_ALIASES).joinToString(",")

/** Video and audio that can be copied into a repackaged stream untouched. The first of each is what the server converts to. */
private val STREAM_VIDEO = listOf("h264", "hevc")
private val STREAM_AUDIO = listOf("aac", "ac3", "eac3", "mp3")

/**
 * Whether the player can open a file of this kind. A server may name several kinds at once, and one
 * the player opens is enough. A file whose kind the server did not give is tried as it is.
 */
fun opensDirectly(container: String?): Boolean {
    val kinds = container.orEmpty().lowercase().split(',').map { it.trim() }.filter { it.isNotEmpty() }
    return kinds.isEmpty() || kinds.firstOrNull { it in PLAYER_CONTAINERS + CONTAINER_ALIASES } != null
}

/**
 * What to tell the server for one title. Asking to convert claims no decoders, so everything is
 * converted. A file the player cannot open keeps the device's decoders but rules the original file
 * out, so the server repackages it and copies whatever the device can already play.
 */
fun codecsFor(convert: Boolean, container: String?, device: DeviceCodecs): DeviceCodecs = when {
    convert -> DeviceCodecs.NONE
    opensDirectly(container) -> device
    else -> device.copy(direct = false)
}

/** The kind of file the chosen version of a title is, or of its first version when none was chosen. */
fun Item.containerOf(version: String): String? =
    (mediaSources.firstOrNull { it.id == version } ?: mediaSources.firstOrNull())?.container

/**
 * The codecs a converted stream may carry, as a list for the server. The first is what every device
 * plays, and what the server converts to. The ones the device has are added, so that when only one
 * part of a file needs converting, such as its sound, the server copies the rest untouched. That
 * starts sooner and keeps the picture as it was made. With a picture limit picked, only the first is
 * named, so the server always remakes the picture to fit.
 */
fun streamCodecs(wanted: List<String>, have: Set<String>, limited: Boolean = false): String =
    (listOf(wanted.first()) + wanted.filter { !limited && it in have }).distinct().joinToString(",")

fun streamVideoCodecs(codecs: DeviceCodecs, limited: Boolean = false): String = streamCodecs(STREAM_VIDEO, codecs.video, limited)

/** Sound is copied even under a picture limit, which has no bearing on it. */
fun streamAudioCodecs(codecs: DeviceCodecs): String = streamCodecs(STREAM_AUDIO, codecs.audio)

/** Whether a limit on the picture was picked in the player. */
val TrackChoice.limitsPicture: Boolean get() = pictureLimits(this).isNotEmpty()

/** Subtitle formats the player renders itself. Anything else is burned in by the server. */
private val SUBTITLE_PROFILES = listOf(
    "srt" to "External",
    "vtt" to "External",
    "ass" to "External",
    "ssa" to "External",
    "srt" to "Embed",
    "subrip" to "Embed",
    "ass" to "Embed",
    "ssa" to "Embed",
    "pgssub" to "Embed",
    "pgs" to "Embed",
    "vtt" to "Embed",
    "webvtt" to "Embed",
    "mov_text" to "Embed",
    "ttml" to "Embed",
    "dvbsub" to "Embed",
    "dvb_subtitle" to "Embed",
)

/** The picture limits picked in the player, as the server names them. A file over a limit is converted. */
fun pictureLimits(choice: TrackChoice): List<Pair<String, Int>> = listOfNotNull(
    ("Width" to choice.maxWidth).takeIf { choice.maxHeight > 0 },
    ("VideoFramerate" to choice.maxFrameRate).takeIf { choice.maxFrameRate > 0 },
)

/**
 * Tells the server what this device can play, so it only transcodes when it has to.
 * Codec names are Emby's (h264, hevc, eac3 and so on).
 */
fun deviceProfile(
    videoCodecs: Set<String>,
    audioCodecs: Set<String>,
    choice: TrackChoice = TrackChoice(),
    direct: Boolean = true,
): JsonObject = profileFor(DeviceCodecs(videoCodecs, audioCodecs, direct), choice)

private fun profileFor(codecs: DeviceCodecs, choice: TrackChoice): JsonObject = JsonObject(
    mapOf(
        "MaxStreamingBitrate" to JsonPrimitive(bitrateFor(choice.maxHeight)),
        "MaxStaticBitrate" to JsonPrimitive(bitrateFor(choice.maxHeight)),
        "CodecProfiles" to JsonArray(codecProfiles(pictureLimits(choice))),
        "DirectPlayProfiles" to JsonArray(directPlayProfiles(codecs)),
        "TranscodingProfiles" to JsonArray(listOf(transcodingProfile(codecs, choice.limitsPicture))),
        "SubtitleProfiles" to JsonArray(SUBTITLE_PROFILES.map { (format, method) -> texts("Format" to format, "Method" to method) }),
    ),
)

private fun texts(vararg fields: Pair<String, String>): JsonObject = JsonObject(fields.associate { (name, value) -> name to JsonPrimitive(value) })

private fun transcodingProfile(codecs: DeviceCodecs, limited: Boolean) = JsonObject(
    texts(
        "Type" to "Video",
        "Context" to "Streaming",
        "Protocol" to "hls",
        "Container" to "ts",
        "VideoCodec" to streamVideoCodecs(codecs, limited),
        "AudioCodec" to streamAudioCodecs(codecs),
        "MaxAudioChannels" to "6",
        "MinSegments" to "1",
    ) + ("BreakOnNonKeyFrames" to JsonPrimitive(true)),
)

/** One profile holding every limit, or no profile at all when nothing is limited. */
private fun codecProfiles(limits: List<Pair<String, Int>>): List<JsonObject> =
    listOfNotNull(limits.takeIf { it.isNotEmpty() }).map { set ->
        JsonObject(mapOf("Type" to JsonPrimitive("Video"), "Conditions" to JsonArray(set.map(::condition))))
    }

private fun condition(limit: Pair<String, Int>): JsonObject = JsonObject(
    texts("Condition" to "LessThanEqual", "Property" to limit.first, "Value" to limit.second.toString()) +
        ("IsRequired" to JsonPrimitive(false)),
)

/**
 * With no codecs to offer there is nothing the device can play directly, so the list stays empty.
 * It is empty too when the original file is ruled out.
 */
private fun directPlayProfiles(codecs: DeviceCodecs): List<JsonObject> =
    listOfNotNull(codecs.video.takeIf { codecs.direct && it.isNotEmpty() }).map { video ->
        texts(
            "Type" to "Video",
            "Container" to CONTAINERS,
            "VideoCodec" to video.joinToString(","),
            "AudioCodec" to codecs.audio.joinToString(","),
        )
    }
