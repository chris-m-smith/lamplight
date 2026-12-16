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
        assertEquals(setOf("newsone", "name:newsone", "base:newsone", "name:two", "base:two", "three"), guideKeys(channels))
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
    fun `a guide channel is kept when the playlist has it by id or by a name the guide gives it`() {
        val channels = listOf(PlaylistChannel("News One", guideId = "news.one@East"), PlaylistChannel("Channel Two HD (1080p)", guideId = "unknown.id"))
        assertEquals(listOf("newsone" to "By id", "x9" to "By name"), read(guideKeys(channels)))
        assertEquals(listOf("x9" to "By name"), read(setOf("name:third")))
        assertEquals(listOf("x9" to "By name"), read(setOf("name:third", "name:channeltwohd")))
        assertEquals(listOf("x9" to "By name"), read(setOf("x9", "name:channeltwohd")))
        assertEquals(listOf("x9" to "By name"), read(setOf("base:channeltwo")))
        assertEquals(emptyList<Pair<String, String>>(), read(setOf("name:ignored2", "name:nobody2", "name:channeltwo")))
        assertEquals(listOf("newsone" to "By id"), read(setOf("name:ignored")))
        val found = readXmltv(ByteArrayInputStream(guide.toByteArray()), guideKeys(channels), nine.minusSeconds(60), noon)
        assertEquals(mapOf("name:channeltwohd" to "x9", "base:channeltwo" to "x9"), found.aliases)
        assertEquals(3, found.channels)
        assertEquals(2, found.matched)
    }

    @Test
    fun `a name without its feed goes to the first guide channel that has it`() {
        val feeds = """
            <tv>
              <channel id="toon.east"><display-name>Toon Network East</display-name></channel>
              <channel id="toon.west"><display-name>Toon Network West</display-name></channel>
              <programme start="20261216090000 +0000" stop="20261216100000 +0000" channel="toon.east"><title>East show</title></programme>
              <programme start="20261216090000 +0000" stop="20261216100000 +0000" channel="toon.west"><title>West show</title></programme>
            </tv>
        """.trimIndent()
        fun found(vararg wanted: String) = readXmltv(ByteArrayInputStream(feeds.toByteArray()), wanted.toSet(), nine.minusSeconds(60), noon)
        val base = found("base:toonnetwork")
        assertEquals(mapOf("base:toonnetwork" to "tooneast"), base.aliases)
        assertEquals(mapOf("base:toonnetwork" to 0), base.feedHours)
        assertEquals(listOf("East show"), base.entries.map { it.title })
        assertEquals(1, base.matched)
        val both = found("base:toonnetwork", "name:toonnetworkwest")
        assertEquals(mapOf("base:toonnetwork" to "tooneast", "name:toonnetworkwest" to "toonwest"), both.aliases)
        assertEquals(mapOf("base:toonnetwork" to 0, "name:toonnetworkwest" to 3), both.feedHours)
        assertEquals(listOf("East show", "West show"), both.entries.map { it.title })
    }

    @Test
    fun `a channel's name without its feed drops the feed words at its end and nothing else`() {
        assertEquals("base:cartoonnetwork", baseKey("Cartoon Network East (720p)"))
        assertEquals("base:cartoonnetwork", baseKey("Cartoon-Network HD West [Geo-blocked]"))
        assertEquals("base:cnn", baseKey("CNN 4K UHD"))
        assertEquals("base:eastenders", baseKey("East Enders"))
        assertEquals("base:hdnet", baseKey("HD Net"))
        assertEquals("base:channel4", baseKey("Channel 4"))
        assertEquals("base:channel4", baseKey("Channel 4 +1"))
        assertEquals("base:channel4", baseKey("Channel 4 +1 HD"))
        assertEquals("base:channel410", baseKey("Channel 4 +10"))
        assertEquals("base:toonmountain", baseKey("Toon Mountain"))
        assertEquals("base:tooncentral", baseKey("Toon Central"))
        assertNull(baseKey("HD"))
        assertNull(baseKey("East (West)"))
        assertNull(baseKey(" - "))
        assertNull(baseKey(""))
        assertNull(baseKey(null))
    }

    @Test
    fun `a feed's name says how many hours after the main feed it runs`() {
        assertEquals(3, feedHours("Toon Network West (720p)"))
        assertEquals(3, feedHours("Toon Network Pacific HD"))
        assertEquals(3, feedHours("Toon Network HD West"))
        assertEquals(0, feedHours("Toon Network East"))
        assertEquals(0, feedHours("Toon Network"))
        assertEquals(0, feedHours("West Coast News"))
        assertEquals(0, feedHours("Toon (West)"))
        assertEquals(1, feedHours("Channel 4 +1"))
        assertEquals(2, feedHours("Channel 4 +2 HD"))
        assertEquals(0, feedHours("Channel 4 +10"))
        assertEquals(0, feedHours("Channel 4 [+1]"))
        assertEquals(4, feedHours("Odd +1 West"))
        assertEquals(0, feedHours(""))
        assertEquals(0, feedHours(null))
    }

    @Test
    fun `a channel takes the guide under its id, then the guide channel of its name, then another feed's schedule`() {
        val start = nine
        val entries = listOf(
            GuideEntry("one", start, start.plusSeconds(60), "By id"),
            GuideEntry("g1", start, start.plusSeconds(60), "By name"),
            GuideEntry("g2", start, start.plusSeconds(60), "By feed"),
        )
        val names = GuideNames(mapOf("name:one" to "g1", "base:two" to "g2", "name:twowest" to "gone", "base:one" to "g2"))
        val channels = listOf(
            PlaylistChannel("One", guideId = "ONE@West"), PlaylistChannel("One (HD)"), PlaylistChannel("Two HD [x]", guideId = "missing"),
            PlaylistChannel("Three", guideId = "none"), PlaylistChannel(""),
        )
        val data = playlistData(channels, entries, names)
        assertEquals(listOf("iptv-0" to "By id", "iptv-1" to "By name", "iptv-2" to "By feed"), data.programs.map { it.channelId to it.name })
        assertEquals(listOf(start.toString(), start.toString(), start.toString()), data.programs.map { it.startDate })
        assertEquals(listOf("iptv-0"), playlistData(channels, entries).programs.map { it.channelId })
    }

    @Test
    fun `another feed's schedule is moved by the hours between the feeds`() {
        val entries = listOf(GuideEntry("g", nine, nine.plusSeconds(1800), "Show"))
        fun shown(channel: String, guideFeedHours: Int?): List<String?> {
            val hours = listOfNotNull(guideFeedHours?.let { "base:toon" to it }).toMap()
            val program = playlistData(listOf(PlaylistChannel(channel)), entries, GuideNames(mapOf("base:toon" to "g"), hours)).programs.single()
            return listOf(program.startDate, program.endDate, program.id)
        }
        val threeLater = nine.plusSeconds(3 * 3600)
        assertEquals(listOf(threeLater.toString(), threeLater.plusSeconds(1800).toString(), "iptv-0-${threeLater.epochSecond}"), shown("Toon West", 0))
        assertEquals(shown("Toon West", 0), shown("Toon Pacific HD", null))
        assertEquals(listOf(nine.toString(), nine.plusSeconds(1800).toString(), "iptv-0-${nine.epochSecond}"), shown("Toon HD", 0))
        assertEquals(shown("Toon HD", 0), shown("Toon West", 3))
        val threeEarlier = nine.minusSeconds(3 * 3600)
        assertEquals(threeEarlier.toString(), shown("Toon East", 3)[0])
        assertEquals(nine.plusSeconds(3600).toString(), shown("Toon +1", 0)[0])
        assertEquals(nine.plusSeconds(2 * 3600).toString(), shown("Toon West", 1)[0])
    }

    @Test
    fun `names found in several guides are kept from the first guide that gives them`() {
        val first = GuideRead(aliases = mapOf("name:a" to "x", "base:b" to "y"), feedHours = mapOf("name:a" to 0, "base:b" to 3))
        val second = GuideRead(aliases = mapOf("base:b" to "other", "name:c" to "z"), feedHours = mapOf("base:b" to 0, "name:c" to 1))
        assertEquals(
            GuideNames(mapOf("name:a" to "x", "base:b" to "y", "name:c" to "z"), mapOf("name:a" to 0, "base:b" to 3, "name:c" to 1)),
            mergedNames(listOf(first, second)),
        )
        assertEquals(GuideNames(), mergedNames(listOf(GuideRead())))
        assertEquals(GuideNames(), mergedNames(emptyList()))
    }

    private fun country(code: String, count: Int) = (1..count).map { PlaylistChannel("C", guideId = "Channel$it.$code@SD") }

    @Test
    fun `a playlist's countries are read from its channel ids, most channels first`() {
        val channels = country("us", 9) + country("UK", 12) + country("ca", 5) + country("mx", 4) + country("fr", 6) +
            listOf(PlaylistChannel("No id"), PlaylistChannel("Odd", guideId = "nodots"), PlaylistChannel("Long", guideId = "a.info"), PlaylistChannel("Digit", guideId = "a.u2"))
        assertEquals(listOf("uk", "us", "fr"), playlistCountries(channels))
        assertEquals(listOf("us"), playlistCountries(country("us", 5)))
        assertEquals(emptyList<String>(), playlistCountries(country("us", 4)))
        assertEquals(emptyList<String>(), playlistCountries(emptyList()))
    }

    private val index = """
        <a href="epg_ripper_US2.xml.gz">epg_ripper_US2.xml.gz</a> <a href="epg_ripper_US2.txt">epg_ripper_US2.txt</a>
        <a href="epg_ripper_US_LOCALS1.xml.gz">epg_ripper_US_LOCALS1.xml.gz</a> <a href="epg_ripper_UK1.xml.gz">epg_ripper_UK1.xml.gz</a>
        <a href="epg_ripper_UK10.xml.gz">x</a> <a href="epg_ripper_ALL_SOURCES1.xml.gz">x</a> <a href="epg_ripper_CA2.xml">x</a> <a href="epg_ripper_us9.xml.gz">x</a>
    """.trimIndent()

    @Test
    fun `a country's guide files are picked out of the site's index by name`() {
        assertEquals(listOf(GUIDE_INDEX + "epg_ripper_US2.xml.gz"), guidesIn(index, listOf("us")))
        assertEquals(
            listOf("epg_ripper_UK1.xml.gz", "epg_ripper_UK10.xml.gz", "epg_ripper_US2.xml.gz").map { GUIDE_INDEX + it },
            guidesIn(index, listOf("uk", "US")),
        )
        assertEquals(emptyList<String>(), guidesIn(index, listOf("ca", "al", "lo")))
        assertEquals(emptyList<String>(), guidesIn(index, emptyList()))
        assertEquals(emptyList<String>(), guidesIn("", listOf("us")))
        assertEquals("https://epgshare01.online/epgshare01/", GUIDE_INDEX)
    }

    @Test
    fun `guides are looked up only for a playlist with a country to go on`() {
        val opened = mutableListOf<String>()
        var closed = 0
        val open: (String) -> java.io.InputStream = { address ->
            opened += address
            object : ByteArrayInputStream(index.toByteArray()) {
                override fun close() {
                    closed++
                }
            }
        }
        assertEquals(listOf(GUIDE_INDEX + "epg_ripper_US2.xml.gz"), findGuides(country("us", 6), open))
        assertEquals(listOf(GUIDE_INDEX), opened)
        assertEquals(1, closed)
        assertEquals(emptyList<String>(), findGuides(country("us", 2) + listOf(PlaylistChannel("x")), open))
        assertEquals(1, opened.size)
    }
}
