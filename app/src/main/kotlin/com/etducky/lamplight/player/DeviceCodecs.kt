package com.etducky.lamplight.player

import android.content.Context
import android.media.MediaCodecList
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.AudioCapabilities
import com.etducky.lamplight.data.DeviceCodecs

private val VIDEO_CODEC_BY_MIME = mapOf(
    "video/avc" to "h264",
    "video/hevc" to "hevc",
    "video/x-vnd.on2.vp9" to "vp9",
    "video/x-vnd.on2.vp8" to "vp8",
    "video/av01" to "av1",
    "video/mpeg2" to "mpeg2video",
    "video/mp4v-es" to "mpeg4",
    "video/wvc1" to "vc1",
)

/** Servers name uncompressed sound by its sample format, so one decoder answers to several names. */
private val AUDIO_CODECS_BY_MIME = mapOf(
    "audio/mp4a-latm" to listOf("aac"),
    "audio/mpeg" to listOf("mp3"),
    "audio/mpeg-l2" to listOf("mp2"),
    "audio/flac" to listOf("flac"),
    "audio/alac" to listOf("alac"),
    "audio/opus" to listOf("opus"),
    "audio/vorbis" to listOf("vorbis"),
    "audio/raw" to listOf("pcm", "pcm_s16le", "pcm_s24le"),
    "audio/ac3" to listOf("ac3"),
    "audio/eac3" to listOf("eac3"),
    "audio/eac3-joc" to listOf("eac3"),
    "audio/vnd.dts" to listOf("dts"),
    "audio/vnd.dts.hd" to listOf("dts"),
    "audio/true-hd" to listOf("truehd"),
)

/** Formats the TV or receiver can take as a raw bitstream even without a decoder on this device. */
private val AUDIO_CODEC_BY_PASSTHROUGH = mapOf(
    C.ENCODING_AC3 to "ac3",
    C.ENCODING_E_AC3 to "eac3",
    C.ENCODING_E_AC3_JOC to "eac3",
    C.ENCODING_DTS to "dts",
    C.ENCODING_DOLBY_TRUEHD to "truehd",
)

/** Sound the bundled software decoder plays when the device has no decoder of its own for it. */
private val AUDIO_CODEC_BY_SOFTWARE_MIME = mapOf(
    "audio/ac3" to "ac3",
    "audio/eac3" to "eac3",
    "audio/eac3-joc" to "eac3",
    "audio/vnd.dts" to "dts",
    "audio/vnd.dts.hd" to "dts",
    "audio/true-hd" to "truehd",
)

/** What this device reports it can decode or pass through, with what the app's own decoder adds. Each server turns it into its own request. */
fun deviceCodecs(context: Context): DeviceCodecs {
    val mimes = decoderMimes()
    val video = VIDEO_CODEC_BY_MIME.filterKeys { it in mimes }.values.toSet()
    val audio = AUDIO_CODECS_BY_MIME.filterKeys { it in mimes }.values.flatten().toSet()
    return DeviceCodecs(video, audio + passthroughCodecs(context) + softwareCodecs())
}

/**
 * The sound formats the bundled software decoder can play. The decoder is asked by name and not
 * linked against, so a build made without it, or a device that cannot load it, simply has none.
 */
private fun softwareCodecs(): Set<String> = try {
    val supports = Class.forName("androidx.media3.decoder.ffmpeg.FfmpegLibrary").getMethod("supportsFormat", String::class.java)
    AUDIO_CODEC_BY_SOFTWARE_MIME.filterKeys { supports.invoke(null, it) == true }.values.toSet()
} catch (e: ReflectiveOperationException) {
    emptySet()
} catch (e: LinkageError) {
    emptySet()
}

private fun decoderMimes(): Set<String> =
    MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
        .filterNot { it.isEncoder }
        .flatMap { it.supportedTypes.asList() }
        .map { it.lowercase() }
        .toSet()

@OptIn(UnstableApi::class)
private fun passthroughCodecs(context: Context): Set<String> {
    val capabilities = AudioCapabilities.getCapabilities(context, AudioAttributes.DEFAULT, null)
    return AUDIO_CODEC_BY_PASSTHROUGH.filterKeys { capabilities.supportsEncoding(it) }.values.toSet()
}
