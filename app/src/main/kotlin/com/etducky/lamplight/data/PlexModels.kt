package com.etducky.lamplight.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Plex wraps every answer in a MediaContainer and names lists after what they hold. */
val plexJson = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
    isLenient = true
    coerceInputValues = true
}

@DoNotMutate
@Serializable
data class PlexEnvelope(@SerialName("MediaContainer") val container: PlexContainer = PlexContainer())

@DoNotMutate
@Serializable
data class PlexContainer(
    val size: Int = 0,
    val totalSize: Int? = null,
    @SerialName("Metadata") val metadata: List<PlexMeta> = emptyList(),
    @SerialName("Directory") val directories: List<PlexDirectory> = emptyList(),
    @SerialName("Hub") val hubs: List<PlexHub> = emptyList(),
)

@DoNotMutate
@Serializable
data class PlexHub(@SerialName("Metadata") val metadata: List<PlexMeta> = emptyList())

/** A library section, or a tag such as a genre. */
@DoNotMutate
@Serializable
data class PlexDirectory(val key: String = "", val title: String = "", val type: String = "")

@DoNotMutate
@Serializable
data class PlexMeta(
    val ratingKey: String = "",
    val type: String = "",
    val title: String = "",
    val summary: String? = null,
    val year: Int? = null,
    val contentRating: String? = null,
    val duration: Long? = null,
    val viewOffset: Long = 0,
    val viewCount: Int = 0,
    val leafCount: Int? = null,
    val viewedLeafCount: Int? = null,
    val index: Int? = null,
    val parentIndex: Int? = null,
    val parentTitle: String? = null,
    val grandparentTitle: String? = null,
    val parentRatingKey: String? = null,
    val grandparentRatingKey: String? = null,
    val thumb: String? = null,
    val art: String? = null,
    val parentThumb: String? = null,
    val grandparentThumb: String? = null,
    val grandparentArt: String? = null,
    @SerialName("Media") val media: List<PlexMedia> = emptyList(),
    @SerialName("Marker") val markers: List<PlexMarker> = emptyList(),
    val originallyAvailableAt: String? = null,
    val audienceRating: Double? = null,
    val studio: String? = null,
)

@DoNotMutate
@Serializable
data class PlexMedia(
    val videoResolution: String? = null,
    val width: Int? = null,
    val container: String? = null,
    val videoCodec: String? = null,
    val audioCodec: String? = null,
    @SerialName("Part") val parts: List<PlexPart> = emptyList(),
)

@DoNotMutate
@Serializable
data class PlexPart(val key: String = "", @SerialName("Stream") val streams: List<PlexStream> = emptyList())

/** streamType is 1 for video, 2 for audio and 3 for subtitles. A subtitle with a key is a separate file. */
@DoNotMutate
@Serializable
data class PlexStream(
    val id: Int = -1,
    val streamType: Int = 0,
    val codec: String? = null,
    val displayTitle: String? = null,
    val languageTag: String? = null,
    val width: Int? = null,
    val height: Int? = null,
    val key: String? = null,
)

/** Offsets are in milliseconds. */
@DoNotMutate
@Serializable
data class PlexMarker(val type: String = "", val startTimeOffset: Long = 0, val endTimeOffset: Long = 0)

@DoNotMutate
@Serializable
data class PlexPin(val id: Long = 0, val code: String = "", val authToken: String? = null)

@DoNotMutate
@Serializable
data class PlexUser(val id: Long = 0, val username: String? = null, val title: String? = null, val authToken: String? = null)

@DoNotMutate
@Serializable
data class PlexResource(
    val name: String = "",
    val provides: String = "",
    val owned: Boolean = true,
    val accessToken: String? = null,
    val connections: List<PlexConnection> = emptyList(),
    val clientIdentifier: String = "",
)

@DoNotMutate
@Serializable
data class PlexConnection(val uri: String = "", val local: Boolean = false, val relay: Boolean = false)
