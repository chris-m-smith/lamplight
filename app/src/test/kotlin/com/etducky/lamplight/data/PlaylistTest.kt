package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.time.Instant
import java.util.zip.GZIPOutputStream

class PlaylistTest {
    private val m3u = """
        #EXTM3U
        #EXTINF:-1 tvg-id="news.one" tvg-logo="http://x/logo.png" group-title="News, Local",News One, HD
        http://x/stream/1.ts

        #EXTVLCOPT:something
        #EXTINF:-1,Plain Channel
        http://x/stream/2.m3u8
        #EXTINF:-1 tvg-name="Named Only" group-title="",
        http://x/stream/3
        http://x/orphan
    """.trimIndent()

    @Test
    fun `channels come out of a playlist with their attributes`() {
        val channels = parseM3u(m3u.lineSequence())
        assertEquals(3, channels.size)
        assertEquals(PlaylistChannel("News One, HD", "http://x/stream/1.ts", "http://x/logo.png", "News, Local", "news.one"), channels[0])
        assertEquals(PlaylistChannel("Plain Channel", "http://x/stream/2.m3u8"), channels[1])
        assertEquals(PlaylistChannel("Named Only", "http://x/stream/3"), channels[2])
    }

    @Test
    fun `guide times are read with and without an offset`() {
        assertEquals(Instant.parse("2026-12-10T18:00:00Z"), parseXmltvTime("20261210190000 +0100"))
        assertEquals(Instant.parse("2026-12-10T19:00:00Z"), parseXmltvTime("20261210190000"))
        assertNull(parseXmltvTime("soon"))
        assertNull(parseXmltvTime(null))
    }

    private val xmltv = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE tv SYSTEM "xmltv.dtd">
        <tv>
          <channel id="news.one"><display-name>News One</display-name></channel>
          <programme start="20261210180000 +0000" stop="20261210190000 +0000" channel="news.one">
            <title lang="en">Evening News</title><title lang="es">Noticias</title><desc>Today.</desc>
          </programme>
          <programme start="20261210190000 +0000" stop="20261210200000 +0000" channel="other"><title>Elsewhere</title></programme>
          <programme start="20261209180000 +0000" stop="20261209190000 +0000" channel="news.one"><title>Yesterday</title></programme>
          <programme start="20261210190000 +0000" stop="20261210193000 +0000" channel="news.one"><title>Weather</title></programme>
          <programme start="bad" stop="20261210193000 +0000" channel="news.one"><title>Broken</title></programme>
        </tv>
    """.trimIndent()
    private val from = Instant.parse("2026-12-10T18:30:00Z")
    private val to = Instant.parse("2026-12-10T21:00:00Z")

    @Test
    fun `only wanted channels inside the window are kept from a guide`() {
        val entries = parseXmltv(ByteArrayInputStream(xmltv.toByteArray()), setOf("news.one"), from, to)
        assertEquals(listOf("Evening News", "Weather"), entries.map { it.title })
        assertEquals(Instant.parse("2026-12-10T19:30:00Z"), entries[1].end)
    }

    @Test
    fun `a programme that only touches the edge of the window is left out`() {
        val edge = Instant.parse("2026-12-10T19:00:00Z")
        assertEquals(listOf("Weather"), parseXmltv(ByteArrayInputStream(xmltv.toByteArray()), setOf("news.one"), edge, to).map { it.title })
        assertEquals(listOf("Evening News"), parseXmltv(ByteArrayInputStream(xmltv.toByteArray()), setOf("news.one"), from, edge).map { it.title })
    }

    @Test
    fun `gzipped and plain files both read as text`() {
        val zipped = ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write("hello".toByteArray()) } }.toByteArray()
        assertEquals("hello", unzipped(ByteArrayInputStream(zipped)).readBytes().decodeToString())
        assertEquals("hello", unzipped(ByteArrayInputStream("hello".toByteArray())).readBytes().decodeToString())
    }

    @Test
    fun `channels get ids and the guide is attached to every channel that shares its guide id`() {
        val channels = listOf(PlaylistChannel("A", "u1", guideId = "g"), PlaylistChannel("B", "u2"), PlaylistChannel("A HD", "u3", guideId = "g"))
        val start = Instant.parse("2026-12-10T19:00:00Z")
        val data = playlistData(channels, listOf(GuideEntry("g", start, start.plusSeconds(1800), "Show"), GuideEntry("nobody", start, start, "Lost")))
        assertEquals(listOf("iptv-0", "iptv-1", "iptv-2"), data.channels.map { it.id })
        assertEquals(listOf("iptv-0", "iptv-2"), data.programs.map { it.channelId })
        val program = data.programs.first()
        assertEquals(Item(id = "iptv-0-${start.epochSecond}", name = "Show", type = "Program", channelId = "iptv-0", startDate = "2026-12-10T19:00:00Z", endDate = "2026-12-10T19:30:00Z"), program)
        assertEquals(Item(id = "iptv-1", name = "B", type = "TvChannel"), data.channels[1].toItem())
    }

    @Test
    fun `a playlist's first line names its guides and option lines name headers`() {
        val text = """
            #EXTM3U x-tvg-url="http://g/one.xml.gz, http://g/two.xml"
            #EXTINF:-1 tvg-id="a",Alpha
            #EXTVLCOPT:http-user-agent=Player/1.0
            #EXTVLCOPT: http-referrer = http://site/
            #EXTVLCOPT:network-caching=1000
            http://tv/a.m3u8
            #EXTINF:-1,Beta
            http://tv/b.m3u8|User-Agent=Other&Referer=http://b/&junk
            #EXTVLCOPT:http-user-agent=Nobody
            #EXTINF:-1,Gamma
            http://tv/c.m3u8
        """.trimIndent()
        val file = readPlaylist(text.lineSequence())
        assertEquals(listOf("http://g/one.xml.gz", "http://g/two.xml"), file.guideUrls)
        assertEquals(listOf("Alpha", "Beta", "Gamma"), file.channels.map { it.name })
        assertEquals(mapOf("User-Agent" to "Player/1.0", "Referer" to "http://site/"), file.channels[0].headers)
        assertEquals("http://tv/b.m3u8", file.channels[1].url)
        assertEquals(mapOf("User-Agent" to "Other", "Referer" to "http://b/"), file.channels[1].headers)
        assertEquals(emptyMap<String, String>(), file.channels[2].headers)
        assertEquals(listOf("http://old/guide.xml"), readPlaylist(sequenceOf("#EXTM3U url-tvg=\"http://old/guide.xml\"")).guideUrls)
        assertEquals(listOf("x"), readPlaylist(sequenceOf("#EXTM3U x-tvg-url=\"x\" url-tvg=\"y\"")).guideUrls)
        assertEquals(emptyList<String>(), readPlaylist(sequenceOf("#EXTM3U", "#EXTINF:-1,A", "http://tv/a")).guideUrls)
        assertEquals(emptyList<String>(), readPlaylist(sequenceOf("#EXTM3U x-tvg-url=\"\"")).guideUrls)
    }

    @Test
    fun `entries no player can open are left out`() {
        val text = """
            #EXTINF:-1,Page
            https://www.youtube.com/c/News/live
            #EXTINF:-1,Short
            https://youtu.be/abc
            #EXTINF:-1,Streamer
            https://www.twitch.tv/someone
            #EXTINF:-1,Old
            rtmp://1.2.3.4/live/stream
            #EXTINF:-1,None
            [NO PUBLIC STREAM]
            #EXTINF:-1,Real
            http://1.2.3.4:8080/live/index.m3u8
            #EXTINF:-1,Secure
            https://cdn.example.com/youtube.com/master.m3u8
        """.trimIndent()
        assertEquals(listOf("Real", "Secure"), parseM3u(text.lineSequence()).map { it.name })
        assertTrue(isStream("http://tv.example/a"))
        assertTrue(isStream("https://notyoutube.com/a"))
        assertTrue(isStream("https://youtube.com.example.org/a"))
        assertFalse(isStream("https://youtube.com/a"))
        assertFalse(isStream("https://m.youtube.com:443/a"))
        assertFalse(isStream("http://twitch.tv"))
        assertFalse(isStream("ftp://tv.example/a"))
        assertFalse(isStream("tv.example/http://a"))
    }

    @Test
    fun `entered guides are used first, then a short list the playlist names itself`() {
        val own = listOf("http://g/1", "http://g/2", "http://g/3")
        assertEquals(listOf("http://a", "http://b", "http://c"), guideAddresses(" http://a, http://b\thttp://c ", own))
        assertEquals(own, guideAddresses("  ", own))
        assertEquals(emptyList<String>(), guideAddresses("", own + "http://g/4"))
        assertEquals(emptyList<String>(), guideAddresses("", emptyList()))
        assertEquals("", guideNote("", own))
        assertEquals("", guideNote("http://a", own + "http://g/4"))
        assertEquals(
            "This playlist names 4 guides, which is too many to load. Enter the guide addresses you want, or press Add playlist again to add it with no guide.",
            guideNote(" ", own + "http://g/4"),
        )
    }

    @Test
    fun `two guides covering the same programme give it once`() {
        val start = Instant.parse("2026-12-10T19:00:00Z")
        val guide = listOf(GuideEntry("g", start, start.plusSeconds(60), "First"), GuideEntry("g", start, start.plusSeconds(90), "Second"), GuideEntry("h", start, start.plusSeconds(60), "Other"))
        val data = playlistData(listOf(PlaylistChannel("A", "u", guideId = "g"), PlaylistChannel("B", "u", guideId = "h")), guide)
        assertEquals(listOf("First", "Other"), data.programs.map { it.name })
    }

    @Test
    fun `a stream that stops is explained`() {
        assertEquals("Playback failed: ERROR_CODE_DECODING_FAILED", playbackProblem("ERROR_CODE_DECODING_FAILED", null, true))
        assertEquals("Playback failed: X", playbackProblem("X", null, false))
        assertEquals(
            "This channel's address answered with error 404. Free channels often go offline, or only play in their own country.",
            playbackProblem("X", 404, true),
        )
        assertEquals("The server answered with error 500 when asked for the stream.", playbackProblem("X", 500, false))
        val plan = localPlan("iptv-1", "http://x", mapOf("User-Agent" to "P"))
        assertEquals(mapOf("User-Agent" to "P"), plan.headers)
        assertEquals(emptyMap<String, String>(), localPlan("iptv-1", "http://x").headers)
    }

    @Test
    fun `a playlist channel plays from its address with nothing asked of a server`() {
        val plan = localPlan("iptv-4", "http://x/4.ts")
        assertEquals("http://x/4.ts", plan.url)
        assertEquals(true, plan.local)
        assertEquals(false, triesConversion(plan, TrackChoice()))
        assertEquals("DirectStream", plan.playMethod)
    }
}
