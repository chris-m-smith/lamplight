package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Test

class ChannelsTest {
    @Test
    fun `changing channel steps through the list and wraps at both ends`() {
        val lineup = listOf("a", "b", "c")
        assertEquals(listOf("b", "c", "a"), lineup.map { neighbourChannel(lineup, it, 1) })
        assertEquals(listOf("c", "a", "b"), lineup.map { neighbourChannel(lineup, it, -1) })
        assertEquals("c", neighbourChannel(lineup, "a", 2))
        assertEquals(listOf("y", "x"), listOf("x", "y").map { neighbourChannel(listOf("x", "y"), it, 1) })
        assertEquals(listOf(null, null, null), listOf(neighbourChannel(lineup, "z", 1), neighbourChannel(listOf("a"), "a", 1), neighbourChannel(emptyList(), "a", -1)))
    }

    private val channels = listOf(
        Item(id = "s1", name = "Local News"),
        Item(id = "p1", name = "ABC News"),
        Item(id = "p2", name = "ABC Kids"),
        Item(id = "p3", name = "News 24 France"),
    )
    private val groups = mapOf("p1" to "USA", "p2" to "USA", "p3" to "France")

    private val starred = setOf("s1", "p2")

    private fun names(group: String?, term: String, favoritesOnly: Boolean = false) =
        channelsMatching(channels, ChannelFilter(group, term, favoritesOnly), { groups[it] }, { it in starred }).map { it.name }

    @Test
    fun `with nothing chosen every channel is listed`() {
        assertEquals(channels, channelsMatching(channels, ChannelFilter(), { groups[it] }, { false }))
        assertEquals(channels.map { it.name }, names(null, "   "))
    }

    @Test
    fun `a group keeps only its own channels`() {
        assertEquals(listOf("ABC News", "ABC Kids"), names("USA", ""))
        assertEquals(listOf("News 24 France"), names("France", ""))
        assertEquals(emptyList<String>(), names("Spain", ""))
    }

    @Test
    fun `typed words must all be in the name, in any order and any case`() {
        assertEquals(listOf("Local News", "ABC News", "News 24 France"), names(null, "news"))
        assertEquals(listOf("ABC News"), names(null, " NEWS  abc "))
        assertEquals(listOf("ABC News", "ABC Kids"), names(null, "abc"))
        assertEquals(emptyList<String>(), names(null, "abc sports"))
        assertEquals(listOf("ABC News"), names("USA", "news"))
        assertEquals(emptyList<String>(), names("France", "abc"))
    }

    @Test
    fun `favorites only keeps starred channels, together with the other filters`() {
        assertEquals(listOf("Local News", "ABC Kids"), names(null, "", favoritesOnly = true))
        assertEquals(listOf("ABC Kids"), names("USA", "", favoritesOnly = true))
        assertEquals(listOf("Local News"), names(null, "news", favoritesOnly = true))
        assertEquals(emptyList<String>(), names("France", "", favoritesOnly = true))
    }

    @Test
    fun `a star is added, taken off, and kept by address for playlist channels`() {
        assertEquals(setOf("a", "b"), toggleFavorite(setOf("a"), "b"))
        assertEquals(setOf("a"), toggleFavorite(setOf("a", "b"), "b"))
        assertEquals(setOf("b"), toggleFavorite(emptySet(), "b"))
        assertEquals("http://tv/1", favoriteKey("iptv-4", "http://tv/1"))
        assertEquals("ch9", favoriteKey("ch9", null))
    }
}
