package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val HOST = "http://plex"
private val ALL = DeviceCodecs(video = setOf("h264"), audio = setOf("aac", "dts"))

class PlexMappingTest {
    private val video = PlexStream(id = 1, streamType = 1, codec = "h264", width = 1920, height = 1080)
    private val spanish = PlexStream(id = 0, streamType = 2, codec = "aac", languageTag = "es", displayTitle = "Spanish")
    private val english = PlexStream(id = 5, streamType = 2, codec = "aac", languageTag = "en")
    private val subtitle = PlexStream(id = 7, streamType = 3, codec = "SRT", languageTag = "fr", displayTitle = "French", key = "/s/7")
    private val part = PlexPart("/parts/a.mkv", listOf(video, spanish, english, subtitle))
    private val media = PlexMedia(width = 1920, container = "mkv", videoCodec = "H264", audioCodec = "aac", parts = listOf(part))
    private val movie = PlexMeta(ratingKey = "9", type = "movie", title = "Dune", duration = 2000, media = listOf(media))

    private fun plan(meta: PlexMeta = movie, codecs: DeviceCodecs = ALL, choice: TrackChoice = TrackChoice()) =
        plexStreamPlan(HOST, meta, codecs, choice)!!

    private fun parameters(url: String): Map<String, String> =
        url.substringAfter('?').split('&').associate { it.substringBefore('=') to it.substringAfter('=') }

    @Test
    fun `a movie carries every field across`() {
        val meta = movie.copy(
            summary = "Sand", year = 2021, contentRating = "PG-13", viewOffset = 3, viewCount = 1, index = 4, parentIndex = 2,
            thumb = "/t", art = "/a", markers = listOf(PlexMarker("credits", 1, 2), PlexMarker("intro", 5, 9)),
            media = listOf(media, media.copy(parts = emptyList(), width = 1280)),
        )
        val item = meta.toItem()
        assertEquals(listOf("9", "Dune", "Movie", "Sand", 2021, "PG-13"), listOf(item.id, item.name, item.type, item.overview, item.productionYear, item.officialRating))
        assertEquals(20_000_000L, item.runTimeTicks)
        assertEquals(UserData(30_000, played = true), item.userData)
        assertEquals(listOf(4, 2), listOf(item.indexNumber, item.parentIndexNumber))
        assertFalse(item.isFolder)
        assertEquals("/parts/a.mkv", item.mediaPath)
        assertEquals(ArtPaths("/t", "/a", "/a"), item.art)
        assertEquals(listOf(Chapter(50_000, "IntroStart"), Chapter(90_000, "IntroEnd")), item.chapters)
        assertEquals(listOf("0", "1"), item.mediaSources.map { it.id })
        assertEquals(
            listOf(
                MediaStream(1, "Video", null, null, 1920, 1080),
                MediaStream(0, "Audio", "es", "Spanish"),
                MediaStream(5, "Audio", "en"),
                MediaStream(7, "Subtitle", "fr", "French"),
            ),
            item.mediaStreams,
        )
        assertEquals(item.mediaStreams, item.mediaSources[0].mediaStreams)
        assertEquals(listOf(MediaStream(type = "Video", width = 1280)), item.mediaSources[1].mediaStreams)
        assertEquals(listOf(null, null, null, null), listOf(item.seriesName, item.seriesId, item.albumArtist, item.albumId))
    }

    @Test
    fun `a version with no video stream listed gets one from its width, and unknown streams are dropped`() {
        val odd = PlexStream(id = 3, streamType = 9)
        val bare = movie.copy(media = listOf(media.copy(width = 3840, parts = listOf(PlexPart("/k", listOf(spanish, odd))))))
        val streams = bare.toItem().mediaSources.single().mediaStreams
        assertEquals(listOf(MediaStream(type = "Video", width = 3840), MediaStream(0, "Audio", "es", "Spanish")), streams)
        assertEquals(listOf("Audio"), bare.toItem().mediaStreams.map { it.type })
        val empty = movie.copy(duration = null, media = emptyList()).toItem()
        assertNull(empty.mediaPath)
        assertNull(empty.runTimeTicks)
        assertEquals(emptyList<MediaStream>(), empty.mediaStreams)
    }

    @Test
    fun `each kind of item hangs from the right parents`() {
        val meta = PlexMeta(
            ratingKey = "1", title = "x", parentTitle = "parent", grandparentTitle = "grand", parentRatingKey = "p", grandparentRatingKey = "g",
            thumb = "/t", art = "/a", parentThumb = "/pt", grandparentThumb = "/gt", grandparentArt = "/ga",
        )
        val season = meta.copy(type = "season").toItem()
        assertEquals(listOf("Season", "parent", "p", null, null), listOf(season.type, season.seriesName, season.seriesId, season.seasonId, season.albumArtist))
        assertTrue(season.isFolder)
        assertEquals(ArtPaths("/t", "/a", "/a"), season.art)
        val track = meta.copy(type = "track").toItem()
        assertEquals(listOf("Audio", "grand", "p", null, null), listOf(track.type, track.albumArtist, track.albumId, track.seriesName, track.seriesId))
        assertEquals(ArtPaths("/pt", "/a", "/a"), track.art)
        assertEquals(ArtPaths("/t", "/a", "/a"), meta.copy(type = "track", parentThumb = null).toItem().art)
        val album = meta.copy(type = "album").toItem()
        assertEquals(listOf("MusicAlbum", "parent", null, null), listOf(album.type, album.albumArtist, album.albumId, album.seriesName))
        val episode = meta.copy(type = "episode").toItem()
        assertEquals(listOf("Episode", "grand", "g", "p", null), listOf(episode.type, episode.seriesName, episode.seriesId, episode.seasonId, episode.albumArtist))
        assertEquals(ArtPaths("/gt", "/t", "/ga"), episode.art)
        assertEquals(ArtPaths("/t", "/t", "/a"), meta.copy(type = "episode", grandparentThumb = null, grandparentArt = null).toItem().art)
        assertFalse(episode.isFolder)
        val other = meta.copy(type = "photo").toItem()
        assertEquals(listOf("Video", null, null), listOf(other.type, other.seriesName, other.albumArtist))
        assertEquals(listOf("Series", "MusicArtist", "Video"), listOf("show", "artist", "clip").map { meta.copy(type = it).toItem().type })
        assertTrue(meta.copy(type = "show").toItem().isFolder)
    }

    @Test
    fun `a Plex title carries its studio`() {
        assertEquals(listOf(Studio("A24")), movie.copy(studio = "A24").toItem().studios)
        assertEquals(emptyList<Studio>(), movie.toItem().studios)
    }

    @Test
    fun `watched means played once, or every episode played`() {
        fun played(meta: PlexMeta) = meta.toItem().userData?.played
        assertEquals(false, played(movie))
        assertEquals(true, played(movie.copy(viewCount = 1)))
        assertEquals(true, played(movie.copy(leafCount = 3, viewedLeafCount = 3)))
        assertEquals(false, played(movie.copy(leafCount = 3, viewedLeafCount = 2, viewCount = 4)))
        assertEquals(false, played(movie.copy(leafCount = 3, viewCount = 4)))
        assertEquals(false, played(movie.copy(leafCount = 0, viewedLeafCount = 0, viewCount = 4)))
        assertEquals(true, played(movie.copy(leafCount = 1, viewedLeafCount = 1)))
    }

    @Test
    fun `sections become libraries only for kinds the app shows`() {
        assertEquals(
            Item(id = "/s/1", name = "Films", type = "CollectionFolder", collectionType = "movies", isFolder = true),
            PlexDirectory("/s/1", "Films", "movie").toLibrary(),
        )
        assertEquals(listOf("tvshows", "music"), listOf("show", "artist").map { PlexDirectory("k", "t", it).toLibrary()?.collectionType })
        assertNull(PlexDirectory("k", "Photos", "photo").toLibrary())
    }

    @Test
    fun `a direct stream reports the picked tracks`() {
        val direct = plan(choice = TrackChoice(audioIndex = 5, subtitleIndex = 7))
        assertEquals(listOf("9", "$HOST/parts/a.mkv", "9", null, null), listOf(direct.itemId, direct.url, direct.mediaSourceId, direct.playSessionId, direct.liveStreamId))
        assertFalse(direct.isTranscode)
        assertFalse(direct.subtitlesOff)
        assertEquals(listOf("en", "fr", 1, 20_000_000L), listOf(direct.audioLanguage, direct.subtitleLanguage, direct.audioOrdinal, direct.durationTicks))
        assertEquals(listOf(ExternalSubtitle("$HOST/s/7", "application/x-subrip", "fr", "French")), direct.subtitles)
        val first = plan(choice = TrackChoice(audioIndex = 0, subtitleIndex = SUBTITLES_OFF))
        assertEquals(listOf("es", null, 0), listOf(first.audioLanguage, first.subtitleLanguage, first.audioOrdinal))
        assertTrue(first.subtitlesOff)
        val unnumbered = PlexStream(streamType = 2, languageTag = "de")
        val unpicked = plan(movie.copy(duration = null, media = listOf(media.copy(parts = listOf(PlexPart("/k", listOf(unnumbered)))))))
        assertEquals(listOf(null, null, null), listOf(unpicked.audioLanguage, unpicked.subtitleLanguage, unpicked.durationTicks))
        assertEquals(-1, plan().audioOrdinal)
        assertEquals(-1, plan(choice = TrackChoice(audioIndex = 7)).audioOrdinal)
    }

    @Test
    fun `only separate subtitle files in a known format are offered to the player`() {
        val streams = listOf(
            subtitle.copy(key = null),
            subtitle.copy(codec = "pgs"),
            subtitle.copy(codec = null),
            english.copy(codec = "srt", key = "/audio"),
            subtitle.copy(codec = "vtt", key = "/v"),
        )
        val found = plan(movie.copy(media = listOf(media.copy(parts = listOf(PlexPart("/k", streams)))))).subtitles
        assertEquals(listOf(ExternalSubtitle("$HOST/v", "text/vtt", "fr", "French")), found)
    }

    @Test
    fun `a file plays directly only when container, video and audio can all be handled`() {
        fun direct(version: PlexMedia, codecs: DeviceCodecs = ALL) = !plan(movie.copy(media = listOf(version)), codecs).isTranscode
        assertTrue(direct(media))
        assertTrue(direct(media.copy(audioCodec = "DCA")))
        assertFalse(direct(media.copy(container = "wmv")))
        assertFalse(direct(media.copy(container = null)))
        assertFalse(direct(media.copy(videoCodec = "hevc")))
        assertFalse(direct(media.copy(videoCodec = null)))
        assertFalse(direct(media.copy(audioCodec = "eac3")))
        assertFalse(direct(media.copy(audioCodec = "dca"), ALL.copy(audio = setOf("aac"))))
        assertFalse(direct(media.copy(videoCodec = "msmpeg4v3")))
        assertTrue(direct(media.copy(videoCodec = "msmpeg4v3"), ALL.copy(video = setOf("mpeg4"))))
    }

    @Test
    fun `a picture wider than the picked limit is converted`() {
        fun direct(width: Int?, height: Int) = !plan(movie.copy(media = listOf(media.copy(width = width))), choice = TrackChoice(maxHeight = height)).isTranscode
        assertTrue(direct(1280, 720))
        assertTrue(direct(1279, 720))
        assertFalse(direct(1281, 720))
        assertFalse(direct(null, 720))
        assertTrue(direct(null, 0))
        assertTrue(direct(9000, 0))
    }

    @Test
    fun `a converted stream asks for the picked version, tracks and size`() {
        val none = DeviceCodecs.NONE
        val standard = plan(codecs = none)
        assertTrue(standard.isTranscode)
        assertTrue(standard.url.startsWith("$HOST/video/:/transcode/universal/start.m3u8?"))
        val asked = parameters(standard.url)
        assertEquals(
            mapOf(
                "path" to "%2Flibrary%2Fmetadata%2F9", "mediaIndex" to "0", "partIndex" to "0", "protocol" to "hls", "directPlay" to "0",
                "directStream" to "1", "fastSeek" to "1", "videoQuality" to "100", "videoResolution" to "1920x1080",
                "maxVideoBitrate" to "12000", "location" to "lan", "session" to standard.playSessionId,
            ),
            asked,
        )
        assertEquals(36, standard.playSessionId?.length)
        val picked = parameters(plan(codecs = none, choice = TrackChoice(audioIndex = 0, subtitleIndex = 0, maxHeight = 720)).url)
        assertEquals(listOf("0", "0", "burn", "1280x720", "5000"), listOf("audioStreamID", "subtitleStreamID", "subtitles", "videoResolution", "maxVideoBitrate").map { picked[it] })
        val small = parameters(plan(codecs = none, choice = TrackChoice(maxHeight = 1)).url)
        assertEquals(listOf("1x1", "2000"), listOf(small["videoResolution"], small["maxVideoBitrate"]))
        val off = parameters(plan(codecs = none, choice = TrackChoice(subtitleIndex = SUBTITLES_OFF)).url)
        assertFalse("subtitleStreamID" in off || "subtitles" in off || "audioStreamID" in off)
    }

    @Test
    fun `the picked version is used when it exists, otherwise the first`() {
        val second = media.copy(parts = listOf(PlexPart("/parts/b.mkv")))
        val two = movie.copy(media = listOf(media, second))
        assertEquals("$HOST/parts/b.mkv", plan(two, choice = TrackChoice(version = "1")).url)
        listOf("0", "2", "-1", "x", "").forEach { assertEquals("$HOST/parts/a.mkv", plan(two, choice = TrackChoice(version = it)).url) }
        assertEquals("1", parameters(plan(two, DeviceCodecs.NONE, TrackChoice(version = "1")).url)["mediaIndex"])
        assertEquals("0", parameters(plan(two, DeviceCodecs.NONE, TrackChoice(version = "2")).url)["mediaIndex"])
        assertNull(plexStreamPlan(HOST, movie.copy(media = emptyList()), ALL, TrackChoice()))
        assertNull(plexStreamPlan(HOST, movie.copy(media = listOf(media.copy(parts = emptyList()))), ALL, TrackChoice()))
    }

    @Test
    fun `a library query carries the search text only when there is some`() {
        assertFalse("title" in plexBrowseParameters(BrowseQuery(null, "   "), "movie", null))
        assertFalse("title" in plexBrowseParameters(BrowseQuery(null), "movie", null))
        assertEquals("dune", plexBrowseParameters(BrowseQuery(null, " dune "), "movie", null)["title"])
        assertEquals("a=b+c&d=%26", queryString(linkedMapOf("a" to "b c", "d" to "&")))
    }

    @Test
    fun `an account is named by its title, then its username`() {
        fun name(user: PlexUser) = plexLinkedServers(listOf(PlexResource("Den", "server")), "t", user).single().accountName
        assertEquals("Ann", name(PlexUser(4, "ann", "Ann")))
        assertEquals("ann", name(PlexUser(4, "ann")))
        assertEquals("Plex", name(PlexUser(4)))
        val shared = PlexResource("Loft", "client,server", owned = false, accessToken = "own", connections = listOf(PlexConnection("r", relay = true, local = true), PlexConnection("d"), PlexConnection("l", local = true)))
        val servers = plexLinkedServers(listOf(PlexResource("Phone", "player"), shared), "account", PlexUser(4))
        assertEquals(listOf(LinkedServer("Loft", false, "own", listOf("l", "d", "r"), "4", "Plex")), servers)
        assertEquals("account", plexLinkedServers(listOf(PlexResource("Den", "server")), "account", PlexUser(4)).single().token)
    }
}
