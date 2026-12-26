package com.etducky.lamplight.data

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** A server that knows a few items by id and answers every search with the same list, after a real wait. */
private class Library(
    private val byId: Map<String, Item> = emptyMap(),
    private val found: List<Item> = emptyList(),
    private val itemFailure: Exception? = null,
    private val browseFailure: Exception? = null,
    private val waits: Boolean = true,
) : MediaServer {
    val asked = mutableListOf<String>()
    val searches = mutableListOf<Triple<BrowseQuery, Int, Int>>()

    override suspend fun item(id: String): Item {
        if (waits) delay(1)
        asked += id
        itemFailure?.let { throw it }
        return byId.getValue(id)
    }

    override suspend fun browse(query: BrowseQuery, startIndex: Int, limit: Int): ItemsPage {
        if (waits) delay(1)
        searches += Triple(query, startIndex, limit)
        browseFailure?.let { throw it }
        return ItemsPage(found, found.size)
    }

    override val supportsFavorites get() = error("unused")
    override val limitsFrameRate get() = error("unused")
    override val usesLinkCode get() = error("unused")
    override val streamHeaders get() = error("unused")
    override suspend fun login(server: String, username: String, password: String) = error("unused")
    override suspend fun accountServers(username: String, password: String, addressGiven: Boolean) = error("unused")
    override suspend fun requestLinkCode() = error("unused")
    override suspend fun completeLink(link: LinkCode) = error("unused")
    override suspend fun signInTo(server: LinkedServer) = error("unused")
    override suspend fun views() = error("unused")
    override suspend fun resume() = error("unused")
    override suspend fun nextUp() = error("unused")
    override suspend fun latest() = error("unused")
    override suspend fun genres(parentId: String?) = error("unused")
    override suspend fun recommendations() = error("unused")
    override suspend fun similar(itemId: String) = error("unused")
    override suspend fun seasons(seriesId: String) = error("unused")
    override suspend fun episodes(seriesId: String, seasonId: String) = error("unused")
    override suspend fun nextUpIn(seriesId: String) = error("unused")
    override suspend fun nextEpisode(episode: Item) = error("unused")
    override suspend fun tracks(albumId: String) = error("unused")
    override suspend fun channels() = error("unused")
    override suspend fun recordings() = error("unused")
    override suspend fun programs(windowStart: String, windowEnd: String) = error("unused")
    override suspend fun setPlayed(id: String, played: Boolean) = error("unused")
    override suspend fun setFavorite(id: String, favorite: Boolean) = error("unused")
    override suspend fun playbackPlan(itemId: String, codecs: DeviceCodecs, choice: TrackChoice) = error("unused")
    override suspend fun introRange(item: Item) = error("unused")
    override suspend fun report(event: PlaybackEvent, report: PlaybackReport) = error("unused")
    override fun posterUrl(item: Item) = error("unused")
    override fun wideUrl(item: Item) = error("unused")
    override fun backdropUrl(item: Item) = error("unused")
    override fun squareUrl(item: Item) = error("unused")
    override fun audioUrl(track: Item) = error("unused")
}

class LocateTest {
    private val wanted = Item(id = "movie/1", name = "Tom & Jerry", type = "Movie", productionYear = 1992)
    private val inLibrary = Item(id = "77", name = "Tom and Jerry!", type = "Movie", productionYear = 1993)
    private val unrelated = Item(id = "5", name = "Heat", type = "Movie", productionYear = 1995)

    private fun locate(library: Library, hint: String?) = runBlocking { library.locate(wanted, hint) }

    @Test
    fun `a remembered id is trusted when it leads to the same title`() {
        val library = Library(mapOf("77" to inLibrary))
        assertEquals(inLibrary, locate(library, "77"))
        assertEquals(listOf("77"), library.asked)
        assertEquals(emptyList<Any>(), library.searches)
    }

    @Test
    fun `with no remembered id the library is searched by name and kind`() {
        val library = Library(found = listOf(unrelated, inLibrary, inLibrary.copy(id = "78")))
        assertEquals(inLibrary, locate(library, null))
        assertEquals(emptyList<String>(), library.asked)
        val expected = BrowseQuery(parentId = null, term = "Tom & Jerry", filter = ItemFilter(types = setOf("Movie")))
        assertEquals(listOf(Triple(expected, 0, 20)), library.searches)
    }

    @Test
    fun `a remembered id that leads elsewhere gives way to the search`() {
        assertEquals(inLibrary, locate(Library(mapOf("5" to unrelated), listOf(inLibrary)), "5"))
        assertNull(locate(Library(mapOf("5" to unrelated), listOf(unrelated)), "5"))
        assertNull(locate(Library(found = listOf(unrelated)), null))
    }

    @Test
    fun `when the search finds nothing, a remembered item of the same kind and year is accepted`() {
        val respelled = Item(id = "9", name = "Tom et Jerry", type = "Movie", productionYear = 1992)
        assertEquals(respelled, locate(Library(mapOf("9" to respelled)), "9"))
        assertEquals(inLibrary, locate(Library(mapOf("9" to respelled), listOf(inLibrary)), "9"))
        assertNull(locate(Library(mapOf("9" to respelled.copy(productionYear = 1993))), "9"))
        assertNull(locate(Library(mapOf("9" to respelled.copy(type = "Series"))), "9"))
        val undated = respelled.copy(productionYear = null)
        assertNull(runBlocking { Library(mapOf("9" to undated)).locate(wanted.copy(productionYear = null), "9") })
    }

    @Test
    fun `a request that fails counts as nothing found`() {
        val brokenLookup = Library(found = listOf(inLibrary), itemFailure = IllegalStateException("gone"))
        assertEquals(inLibrary, locate(brokenLookup, "77"))
        assertEquals(listOf("77"), brokenLookup.asked)
        val brokenSearch = Library(mapOf("5" to unrelated), browseFailure = IllegalStateException("down"))
        assertNull(locate(brokenSearch, "5"))
        assertEquals(1, brokenSearch.searches.size)
    }

    @Test
    fun `a server that answers at once is handled the same way`() {
        assertEquals(inLibrary, locate(Library(mapOf("77" to inLibrary), waits = false), "77"))
        assertEquals(inLibrary, locate(Library(mapOf("5" to unrelated), listOf(inLibrary), waits = false), "5"))
        assertNull(locate(Library(itemFailure = IllegalStateException("gone"), browseFailure = IllegalStateException("down"), waits = false), "5"))
    }

    @Test
    fun `leaving the screen stops the lookup`() {
        listOf(Library(itemFailure = CancellationException("left")), Library(browseFailure = CancellationException("left"))).forEach {
            try {
                locate(it, "77")
                fail("the lookup carried on")
            } catch (e: CancellationException) {
                assertEquals("left", e.message)
            }
        }
    }

    @Test
    fun `titles match across spelling details and a year either side`() {
        assertEquals("tomandjerry2themovie", titleKey("Tom & Jerry 2: The Movie!"))
        assertEquals("", titleKey("!?"))
        val base = Item(name = "Heat", type = "Movie", productionYear = 1995)
        assertTrue(sameTitle(base, base.copy(name = "HEAT.", productionYear = 1996)))
        assertTrue(sameTitle(base, base.copy(productionYear = 1994)))
        assertFalse(sameTitle(base, base.copy(productionYear = 1997)))
        assertFalse(sameTitle(base, base.copy(productionYear = 1993)))
        assertTrue(sameTitle(base, base.copy(productionYear = null)))
        assertTrue(sameTitle(base.copy(productionYear = null), base))
        assertFalse(sameTitle(base, base.copy(type = "Series")))
        assertFalse(sameTitle(base, base.copy(name = "Heat 2")))
    }
}
