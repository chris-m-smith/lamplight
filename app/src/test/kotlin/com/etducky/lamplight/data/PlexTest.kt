package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val BASE = "https://plex.example.com"
private val CODECS = DeviceCodecs(video = setOf("h264", "hevc"), audio = setOf("aac", "ac3", "dts"))

class PlexTest {
    private val episodeJson = """{"MediaContainer":{"size":1,"Metadata":[{"ratingKey":"501","type":"episode",
        "title":"Ice Road","summary":"The lake road.","year":2024,"contentRating":"TV-14","duration":3120000,
        "viewOffset":600000,"index":5,"parentIndex":2,"grandparentTitle":"Northbound","parentRatingKey":"40",
        "grandparentRatingKey":"4","thumb":"/library/metadata/501/thumb/1","grandparentThumb":"/library/metadata/4/thumb/1",
        "grandparentArt":"/library/metadata/4/art/1",
        "Media":[{"container":"mkv","videoCodec":"hevc","audioCodec":"dca","Part":[{"key":"/library/parts/9/1/file.mkv",
        "Stream":[{"id":11,"streamType":1,"codec":"hevc"},{"id":12,"streamType":2,"codec":"dca","languageTag":"en",
        "displayTitle":"English (DTS 5.1)"},{"id":13,"streamType":3,"codec":"srt","languageTag":"es",
        "displayTitle":"Spanish","key":"/library/streams/13"}]}]}],
        "Marker":[{"type":"intro","startTimeOffset":60000,"endTimeOffset":120000}]}]}}"""

    private val meta get() = plexJson.decodeFromString<PlexEnvelope>(episodeJson).container.metadata.single()

    @Test
    fun `an episode is translated into the app's item`() {
        val item = meta.toItem()
        assertEquals("Episode", item.type)
        assertEquals("Northbound S2E5", item.title)
        assertEquals("4", item.seriesId)
        assertEquals("40", item.seasonId)
        assertEquals(52 * 600_000_000L, item.runTimeTicks)
        assertEquals(10 * 600_000_000L, item.resumeTicks)
        assertEquals("/library/metadata/4/thumb/1", item.art?.poster)
        assertEquals("/library/metadata/501/thumb/1", item.art?.wide)
        assertEquals(listOf("Video", "Audio", "Subtitle"), item.mediaStreams.map { it.type })
        assertEquals(60_000L..120_000L, introRange(item.chapters))
    }

    @Test
    fun `a file the device can decode plays directly`() {
        val plan = plexStreamPlan(BASE, meta, CODECS, TrackChoice(audioIndex = 12, subtitleIndex = 13))!!
        assertFalse(plan.isTranscode)
        assertEquals("$BASE/library/parts/9/1/file.mkv", plan.url)
        assertEquals("en", plan.audioLanguage)
        assertEquals("es", plan.subtitleLanguage)
        assertEquals("$BASE/library/streams/13", plan.subtitles.single().url)
        assertNull(plan.playSessionId)
    }

    @Test
    fun `an undecodable file is transcoded with the chosen tracks`() {
        val noDts = CODECS.copy(audio = setOf("aac"))
        val plan = plexStreamPlan(BASE, meta, noDts, TrackChoice(audioIndex = 12))!!
        assertTrue(plan.isTranscode)
        assertTrue(plan.url.startsWith("$BASE/video/:/transcode/universal/start.m3u8?"))
        assertTrue("path=%2Flibrary%2Fmetadata%2F501" in plan.url)
        assertTrue("audioStreamID=12" in plan.url)
        assertTrue("session=${plan.playSessionId}" in plan.url)
    }

    @Test
    fun `chips become a Plex library query`() {
        val filter = ItemFilter(unwatched = true, decade = 1990, sort = SortOption.RATING)
        val params = plexBrowseParameters(BrowseQuery("3", " orbit ", filter), sectionType = "show", genreKey = "45")
        assertEquals("2", params["type"])
        assertEquals("rating:desc", params["sort"])
        assertEquals("1", params["unwatched"])
        assertEquals("45", params["genre"])
        assertEquals("1990", params["decade"])
        assertEquals("orbit", params["title"])
        assertEquals("9", plexBrowseParameters(BrowseQuery("3", music = true), "artist", null)["type"])
        assertEquals("4", plexBrowseParameters(BrowseQuery("3", filter = ItemFilter().toggleType("Episode")), "show", null)["type"])
    }

    @Test
    fun `an account's own and shared servers are listed with their addresses in order`() {
        val den = PlexResource(
            "Den", "server", owned = true, accessToken = "den-token",
            connections = listOf(
                PlexConnection("https://relay.example", relay = true),
                PlexConnection("https://remote.example:32400"),
                PlexConnection("http://10.0.0.5:32400", local = true),
            ),
        )
        val cabin = PlexResource("Cabin", "server", owned = false, accessToken = null)
        val servers = plexLinkedServers(listOf(den, PlexResource("Phone", "client,player"), cabin), "account", PlexUser(42, title = "Chris"))
        assertEquals(listOf("Den", "Cabin"), servers.map { it.name })
        assertEquals(listOf("http://10.0.0.5:32400", "https://remote.example:32400", "https://relay.example"), servers[0].addresses)
        assertEquals("den-token", servers[0].token)
        assertEquals("account", servers[1].token)
        assertFalse(servers[1].owned)
        assertEquals("Chris", servers[1].accountName)
        assertEquals(listOf("", ""), servers.map { it.id })
        val named = plexLinkedServers(listOf(PlexResource("Den", "server", clientIdentifier = "d1")), "account", PlexUser(42))
        assertEquals("d1", named.single().id)
    }

    @Test
    fun `a show offers its first unwatched episode`() {
        val episodes = listOf(Item(id = "1", userData = UserData(played = true)), Item(id = "2"), Item(id = "3"))
        assertEquals("2", nextUnwatched(episodes)?.id)
    }
}
