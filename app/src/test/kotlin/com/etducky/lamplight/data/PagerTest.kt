package com.etducky.lamplight.data

import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.time.Instant
import java.util.zip.GZIPOutputStream

class PagerTest {
    private val onServer = SeerrTitle(id = 1, mediaType = "movie", title = "Here", mediaInfo = SeerrMediaInfo(status = 5))
    private val elsewhere = SeerrTitle(id = 2, mediaType = "tv", name = "There")

    /** Answers with the given pages in order, after a real wait, and notes which pages were asked for. */
    private class Pages(private val totalPages: Int, private val results: (Int) -> List<SeerrTitle>) {
        val asked = mutableListOf<Int>()
        suspend fun fetch(page: Int): SeerrPage {
            delay(1)
            asked += page
            return SeerrPage(page, totalPages, results(page))
        }
    }

    @Test
    fun `each load reads one page and the last page gives the final count`() = runBlocking<Unit> {
        val pages = Pages(2) { listOf(onServer, elsewhere) }
        val pager = DiscoverPager(DiscoverFilter(), pages::fetch)
        val first = pager.next()
        assertEquals(listOf("movie/1", "tv/2"), first.items.map { it.id })
        assertEquals(Int.MAX_VALUE, first.totalRecordCount)
        assertEquals(listOf(1), pages.asked)
        val second = pager.next()
        assertEquals(2, second.items.size)
        assertEquals(4, second.totalRecordCount)
        assertEquals(listOf(1, 2), pages.asked)
        val third = pager.next()
        assertEquals(ItemsPage(emptyList(), 4), third)
        assertEquals(listOf(1, 2), pages.asked)
    }

    @Test
    fun `pages with nothing left after filtering are skipped`() = runBlocking<Unit> {
        val pages = Pages(5) { if (it == 3) listOf(elsewhere, onServer) else listOf(elsewhere) }
        val pager = DiscoverPager(DiscoverFilter(onServer = true), pages::fetch)
        val first = pager.next()
        assertEquals(listOf("movie/1"), first.items.map { it.id })
        assertEquals(Int.MAX_VALUE, first.totalRecordCount)
        assertEquals(listOf(1, 2, 3), pages.asked)
        assertEquals(ItemsPage(emptyList(), 1), pager.next())
        assertEquals(listOf(1, 2, 3, 4, 5), pages.asked)
    }

    @Test
    fun `one load reads at most ten pages, then the grid ends`() = runBlocking<Unit> {
        val pages = Pages(50) { emptyList() }
        val pager = DiscoverPager(DiscoverFilter(), pages::fetch)
        assertEquals(ItemsPage(emptyList(), 0), pager.next())
        assertEquals((1..10).toList(), pages.asked)
        pager.next()
        assertEquals(10, pages.asked.size)
    }

    @Test
    fun `a failed page fails the load`() = runBlocking<Unit> {
        val pager = DiscoverPager(DiscoverFilter()) { delay(1); error("offline") }
        try {
            pager.next()
            fail("the failure was swallowed")
        } catch (e: IllegalStateException) {
            assertEquals("offline", e.message)
        }
    }

    @Test
    fun `a filter is active once anything is chosen`() {
        assertFalse(DiscoverFilter().isActive)
        assertTrue(DiscoverFilter(mediaType = "tv").isActive)
        assertTrue(DiscoverFilter(onServer = true).isActive)
        assertTrue(DiscoverFilter(genre = SeerrNamed(1, "Drama")).isActive)
        assertTrue(DiscoverFilter(service = SeerrNamed(8, "Stream")).isActive)
        assertTrue(DiscoverFilter(watchlist = true).isActive)
        assertTrue(DiscoverFilter(mine = true).isActive)
        assertTrue(DiscoverFilter(sort = DiscoverSort.RELEASED).isActive)
    }

    @Test
    fun `requests cards and settings`() {
        assertEquals(listOf(false, false), listOf(SeerrSettings().movie4kEnabled, SeerrSettings().series4kEnabled))
        assertEquals(listOf(true, true), SeerrSettings(movie4kEnabled = true, series4kEnabled = true).let { listOf(it.movie4kEnabled, it.series4kEnabled) })
        assertEquals("Series", elsewhere.toItem().type)
        assertEquals("There", elsewhere.toItem().name)
        assertEquals("", SeerrTitle(mediaType = "movie").toItem().name)
        assertEquals("Movie", onServer.toItem().type)
        assertEquals(RequestState.NOT_REQUESTED, onServer.state4k())
        assertEquals(RequestState.AVAILABLE, onServer.copy(mediaInfo = SeerrMediaInfo(status4k = 5)).state4k())
        assertEquals(RequestState.NOT_REQUESTED, elsewhere.state4k())
        assertEquals(RequestState.NOT_REQUESTED, onServer.copy(mediaInfo = SeerrMediaInfo(status4k = 99)).state4k())
        val settings = Json.decodeFromString<SeerrSettings>("""{"movie4kEnabled":true,"streamingRegion":"GB","localLogin":false}""")
        assertEquals(listOf(true, false, "GB", false, true), listOf(settings.movie4kEnabled, settings.series4kEnabled, settings.streamingRegion, settings.localLogin, settings.mediaServerLogin))
        assertTrue(settings.takes4k("movie"))
        assertFalse(settings.takes4k("tv"))
        val series = SeerrSettings(series4kEnabled = true)
        assertTrue(series.takes4k("tv"))
        assertFalse(series.takes4k("movie"))
        assertEquals("US", SeerrSettings().streamingRegion)
    }

    /** A stream that notes whether it was closed. */
    private class Source(bytes: ByteArray) : ByteArrayInputStream(bytes) {
        var closed = false
        override fun close() {
            closed = true
        }
    }

    private fun gzip(text: String): ByteArray = ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write(text.toByteArray()) } }.toByteArray()

    private val playlist = """
        #EXTM3U
        #EXTINF:-1 tvg-id="one" tvg-logo="http://l/1.png" group-title="News",Channel One
        http://tv/1
        #EXTINF:-1 tvg-id="" tvg-logo="" group-title="" tvg-name="Named",
        http://tv/2
    """.trimIndent()

    @Test
    fun `channels are read from the playlist address, plain or gzipped, and the connection is closed`() {
        listOf(playlist.toByteArray(), gzip(playlist)).forEach { bytes ->
            val source = Source(bytes)
            val opened = mutableListOf<String>()
            val channels = fetchPlaylist("http://list") { opened += it; source }.channels
            assertEquals(listOf("http://list"), opened)
            assertTrue(source.closed)
            assertEquals(2, channels.size)
            val one = channels[0]
            assertEquals(listOf("Channel One", "http://tv/1", "http://l/1.png", "News", "one", ""), listOf(one.name, one.url, one.logo, one.group, one.guideId, one.id))
            val two = channels[1]
            assertEquals(listOf("Named", "http://tv/2", null, null, null), listOf(two.name, two.url, two.logo, two.group, two.guideId))
        }
    }

    @Test
    fun `the guide is read for the playlist's channels from an hour back to twelve hours ahead`() {
        val now = Instant.parse("2026-12-10T12:00:00Z")
        val guide = """<tv>
            <programme channel="one" start="20261210070000 +0000" stop="20261210080000 +0000"><title>Too early</title></programme>
            <programme channel="one" start="20261210070000 +0000" stop="20261210080001 +0000"><title>Just ending</title></programme>
            <programme channel="one" start="20261210235959 +0000" stop="20261211010000 +0000"><title>Late</title></programme>
            <programme channel="one" start="20261211000000 +0000" stop="20261211010000 +0000"><title>Too late</title></programme>
            <programme channel="two" start="20261210120000 +0000" stop="20261210130000 +0000"><title>Other channel</title></programme>
        </tv>"""
        val channels = listOf(PlaylistChannel("One", guideId = "one"), PlaylistChannel("None"))
        listOf(guide.toByteArray(), gzip(guide)).forEach { bytes ->
            val source = Source(bytes)
            val opened = mutableListOf<String>()
            val entries = fetchGuide("http://guide", channels, now) { opened += it; source }
            assertEquals(listOf("http://guide"), opened)
            assertTrue(source.closed)
            assertEquals(listOf("Just ending", "Late"), entries.map { it.title })
            assertEquals(listOf("one", "one"), entries.map { it.channel })
        }
        val broken = object : ByteArrayInputStream(ByteArray(0)) {
            var closed = false
            override fun read(): Int = throw IOException("cut off")
            override fun read(b: ByteArray, off: Int, len: Int): Int = throw IOException("cut off")
            override fun close() {
                closed = true
            }
        }
        assertEquals("cut off", runCatching { fetchGuide("http://guide", channels, now) { broken } }.exceptionOrNull()?.message)
        assertTrue(broken.closed)
        val unopened: (String) -> InputStream = { error("opened $it") }
        assertEquals(emptyList<GuideEntry>(), fetchGuide("", channels, now, unopened))
        assertEquals(emptyList<GuideEntry>(), fetchGuide("  ", channels, now, unopened))
    }

    @Test
    fun `a channel becomes an item and ids count up from zero`() {
        val data = playlistData(listOf(PlaylistChannel("A", "http://a"), PlaylistChannel("B"), PlaylistChannel("C")), emptyList())
        assertEquals(listOf("iptv-0", "iptv-1", "iptv-2"), data.channels.map { it.id })
        assertEquals(Item(id = "iptv-0", name = "A", type = "TvChannel"), data.channels[0].toItem())
    }
}
