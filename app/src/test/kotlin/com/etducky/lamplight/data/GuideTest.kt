package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.ByteArrayInputStream
import java.time.Instant

class GuideTest {
    private val nine = Instant.parse("2026-12-16T09:00:00Z")
    private val noon = Instant.parse("2026-12-16T12:00:00Z")

    private fun program(name: String, startMinute: Long, endMinute: Long) =
        Item(id = name, name = name, startDate = nine.plusSeconds(startMinute * 60).toString(), endDate = nine.plusSeconds(endMinute * 60).toString())

    private fun laidOut(programs: List<Item>, start: Instant = nine, end: Instant = noon) =
        guideSlots(programs, start, end).map { (it.program?.name ?: "-") to it.minutes }

    @Test
    fun `the guide starts at the half hour that is under way`() {
        assertEquals(Instant.parse("2026-12-16T12:00:00Z"), guideWindowStart(Instant.parse("2026-12-16T12:29:59Z")))
        assertEquals(Instant.parse("2026-12-16T12:30:00Z"), guideWindowStart(Instant.parse("2026-12-16T12:30:00Z")))
        assertEquals(Instant.parse("2026-12-16T12:30:00Z"), guideWindowStart(Instant.parse("2026-12-16T12:59:59.999Z")))
        assertEquals(Instant.parse("2026-12-16T00:00:00Z"), guideWindowStart(Instant.parse("2026-12-16T00:00:01Z")))
    }

    @Test
    fun `a program is drawn where its times put it, with empty slots around it`() {
        assertEquals(listOf("-" to 30, "a" to 30, "-" to 120), laidOut(listOf(program("a", 30, 60))))
        assertEquals(listOf("a" to 30, "-" to 60, "b" to 30, "-" to 60), laidOut(listOf(program("a", 0, 30), program("b", 90, 120))))
        assertEquals(listOf("-" to 179, "a" to 1), laidOut(listOf(program("a", 179, 400))))
        assertEquals(listOf("a" to 1, "-" to 179), laidOut(listOf(program("a", -50, 1))))
        assertEquals(listOf("a" to 180), laidOut(listOf(program("a", -10, 190))))
    }

    @Test
    fun `programs are taken in time order whatever order the guide lists them in`() {
        val shuffled = listOf(program("c", 120, 180), program("a", 0, 60), program("b", 60, 120))
        assertEquals(listOf("a" to 60, "b" to 60, "c" to 60), laidOut(shuffled))
    }

    @Test
    fun `a program that overlaps the one before starts where that one ends`() {
        assertEquals(listOf("a" to 60, "b" to 30, "-" to 90), laidOut(listOf(program("a", 0, 60), program("b", 30, 90))))
        assertEquals(listOf("a" to 60, "-" to 120), laidOut(listOf(program("a", 0, 60), program("inside", 10, 50))))
        assertEquals(listOf("a" to 60, "-" to 120), laidOut(listOf(program("a", 0, 60), program("same", 0, 60))))
        assertEquals(listOf("a" to 90, "c" to 30, "-" to 60), laidOut(listOf(program("a", 0, 90), program("b", 10, 20), program("c", 80, 120))))
    }

    @Test
    fun `programs outside the window, with no length or with no times are left out`() {
        val odd = listOf(
            program("before", -60, 0), program("after", 180, 240), program("nothing", 30, 30), program("backwards", 60, 30),
            Item(id = "x", name = "untimed"), Item(id = "y", name = "half", startDate = nine.toString()),
            Item(id = "z", name = "other half", endDate = noon.toString()),
        )
        assertEquals(listOf("-" to 180), laidOut(odd))
        assertEquals(listOf("-" to 180), laidOut(emptyList()))
    }

    @Test
    fun `a row always adds up to the window, even when times fall between minutes`() {
        val start = nine.plusSeconds(30)
        val programs = listOf(program("a", 0, 60), program("b", 60, 120), program("c", 120, 240))
        val row = guideSlots(programs, start, start.plusSeconds(180 * 60))
        assertEquals(180, row.sumOf { it.minutes })
        assertEquals(listOf("a", "b", "c"), row.map { it.program?.name })
        assertEquals(listOf(59, 60, 61), row.map { it.minutes })
        assertEquals(emptyList<GuideSlot>(), guideSlots(programs, nine, nine))
    }

    @Test
    fun `guide ids are compared by their letters and digits, without the feed a playlist adds`() {
        assertEquals("abcnewsus", guideKey("ABCNews.us@SD"))
        assertEquals("abcnewsus", guideKey("  abcnews.us "))
        assertEquals(guideKey("ABCNewsLive.us@East"), guideKey("ABC.News.Live.us"))
        assertEquals("abcnewsliveus", guideKey("ABC.News.Live.us"))
        assertEquals("a1", guideKey("A-1 @x"))
        assertEquals("a", guideKey("A@b@c"))
        assertNull(guideKey("@East"))
        assertNull(guideKey("   "))
        assertNull(guideKey(""))
        assertNull(guideKey(null))
    }

    @Test
    fun `channel names are compared by their letters and digits, without notes in brackets`() {
        assertEquals("name:abcnewslive", nameKey("ABC News Live (720p) [Geo-blocked]"))
        assertEquals("name:channel4", nameKey(" Channel-4 "))
        assertEquals("name:ab", nameKey("A (x) (y) B"))
        assertNull(nameKey("(720p)"))
        assertNull(nameKey("[x]"))
        assertNull(nameKey(" - "))
        assertNull(nameKey(""))
        assertNull(nameKey(null))
        val channels = listOf(PlaylistChannel("News One (HD)", guideId = "News.One@East"), PlaylistChannel("Two"), PlaylistChannel("", guideId = "three"), PlaylistChannel(""))
        assertEquals(setOf("newsone", "name:newsone", "name:two", "three"), guideKeys(channels))
    }

    private val guide = """
        <tv>
          <channel id="News.One"><display-name>Ignored</display-name></channel>
          <channel id="x9"><display-name>Elsewhere</display-name><display-name>Channel Two HD</display-name><display-name>Third (alt)</display-name></channel>
          <channel id="x10"><display-name>Nobody</display-name></channel>
          <channel><display-name>Third</display-name></channel>
          <display-name>Channel Two HD</display-name>
          <programme start="20261216090000 +0000" stop="20261216100000 +0000" channel="NEWS.ONE"><title>By id</title></programme>
          <programme start="20261216090000 +0000" stop="20261216100000 +0000" channel="X9"><title>By name</title></programme>
          <programme start="20261216090000 +0000" stop="20261216100000 +0000" channel="x10"><title>Unwanted</title></programme>
          <programme start="20261216090000 +0000" stop="20261216100000 +0000" channel="@"><title>No id</title></programme>
          <programme start="20261216090000 +0000" stop="20261216100000 +0000"><title>No channel</title></programme>
        </tv>
    """.trimIndent()

    private fun read(wanted: Set<String>) =
        parseXmltv(ByteArrayInputStream(guide.toByteArray()), wanted, nine.minusSeconds(60), noon).map { it.channel to it.title }

    @Test
    fun `a guide channel is matched by id, or else by a name the guide gives it`() {
        val channels = listOf(PlaylistChannel("News One", guideId = "news.one@East"), PlaylistChannel("Channel Two HD (1080p)", guideId = "unknown.id"))
        assertEquals(listOf("newsone" to "By id", "name:channeltwohd" to "By name"), read(guideKeys(channels)))
        assertEquals(listOf("name:third" to "By name"), read(setOf("name:third")))
        assertEquals(listOf("name:channeltwohd" to "By name"), read(setOf("name:third", "name:channeltwohd")))
        assertEquals(listOf("x9" to "By name"), read(setOf("x9", "name:channeltwohd")))
        assertEquals(emptyList<Pair<String, String>>(), read(setOf("name:ignored2", "name:nobody2")))
        assertEquals(listOf("name:ignored" to "By id"), read(setOf("name:ignored")))
    }

    @Test
    fun `a channel takes the guide under its id, and the one under its name only when its id finds nothing`() {
        val start = nine
        val entries = listOf(
            GuideEntry("one", start, start.plusSeconds(60), "By id"),
            GuideEntry("name:one", start, start.plusSeconds(60), "By name"),
            GuideEntry("name:two", start, start.plusSeconds(60), "Two by name"),
        )
        val channels = listOf(
            PlaylistChannel("One", guideId = "ONE@West"), PlaylistChannel("One (HD)"), PlaylistChannel("Two [x]", guideId = "missing"),
            PlaylistChannel("Three", guideId = "none"), PlaylistChannel(""),
        )
        val data = playlistData(channels, entries)
        assertEquals(listOf("iptv-0" to "By id", "iptv-1" to "By name", "iptv-2" to "Two by name"), data.programs.map { it.channelId to it.name })
    }
}
