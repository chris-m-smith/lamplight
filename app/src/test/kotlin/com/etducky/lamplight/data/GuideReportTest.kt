package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.IOException
import java.io.InputStream
import java.time.Instant

class GuideReportTest {
    private val now = Instant.parse("2026-12-16T10:00:00Z")
    private val channels = listOf(PlaylistChannel("One", guideId = "one"), PlaylistChannel("Two"))
    private val start = "<tv>" +
        "<programme channel=\"ONE\" start=\"20261216100000 +0000\" stop=\"20261216110000 +0000\"><title>Now</title></programme>" +
        "<programme channel=\"one\" start=\"20261215100000 +0000\" stop=\"20261215110000 +0000\"><title>Yesterday</title></programme>" +
        "<programme channel=\"other\" start=\"20261216100000 +0000\" stop=\"20261216110000 +0000\"><title>Elsewhere</title></programme>" +
        "<programme channel=\"third\" start=\"20261216100000 +0000\" stop=\"20261216110000 +0000\"><title>Elsewhere</title></programme>"

    private fun source(text: String): (String) -> InputStream = { ByteArrayInputStream(text.toByteArray()) }

    @Test
    fun `a guide is read with a count of its channels and of the ones the playlist has`() {
        val read = readGuide("http://guide", channels, now, source("$start</tv>"))
        assertEquals(listOf("Now"), read.entries.map { it.title })
        assertEquals(3, read.channels)
        assertEquals(1, read.matched)
        assertNull(read.problem)
        val late = readGuide("http://guide", channels, now.plusSeconds(13 * 3600), source("$start</tv>"))
        assertEquals(GuideRead(emptyList(), 3, 1, null), late)
        assertEquals(GuideRead(), readGuide("http://guide", channels, now, source("<tv></tv>")))
    }

    @Test
    fun `a guide that is damaged or cut off keeps what was read before`() {
        val damaged = readGuide("http://guide", channels, now, source("$start<programme channel=\"one\" start="))
        assertEquals(listOf("Now"), damaged.entries.map { it.title })
        assertEquals(3, damaged.channels)
        assertEquals("The file is damaged part way through.", damaged.problem)
        val cut = object : InputStream() {
            private val good = ByteArrayInputStream(start.toByteArray())
            var closed = false
            override fun read(): Int = good.read().takeIf { it >= 0 } ?: throw IOException("cut off")
            override fun close() {
                closed = true
            }
        }
        val stopped = readGuide("http://guide", channels, now) { cut }
        assertEquals("The download stopped part way through.", stopped.problem)
        assertEquals(listOf("Now"), stopped.entries.map { it.title })
        assertTrue(cut.closed)
    }

    @Test
    fun `each guide gets a report, and a guide that cannot be opened says why`() {
        val read = GuideRead(listOf(GuideEntry("one", now, now.plusSeconds(60), "Now")), 3, 1)
        val reports = guideReports("Home", listOf("http://a/g.xml", "http://b/g.xml", "http://c/g.xml", "nonsense")) { address ->
            when (address) {
                "http://a/g.xml" -> read
                "http://b/g.xml" -> throw AddressRefused(404)
                "http://c/g.xml" -> throw IOException("no route")
                else -> throw ClassCastException("not a web address")
            }
        }
        assertEquals(
            listOf(
                GuideReport("Home", "http://a/g.xml", read),
                GuideReport("Home", "http://b/g.xml", GuideRead(problem = "The address answered with error 404.")),
                GuideReport("Home", "http://c/g.xml", GuideRead(problem = "Can't reach the server. Check the address and your network.")),
                GuideReport("Home", "nonsense", GuideRead(problem = "The address is not one that can be opened.")),
            ),
            reports,
        )
        assertEquals(listOf(GuideReport("Home", "", GuideRead())), guideReports("Home", emptyList()) { error("opened $it") })
    }

    @Test
    fun `an address that answers with an error is told apart from one that cannot be reached`() {
        assertEquals("The address answered with error 404.", friendlyMessage(AddressRefused(404)))
        assertEquals("The address answered with error 404.", AddressRefused(404).message)
        assertEquals("Can't reach the server. Check the address and your network.", friendlyMessage(IOException("x")))
    }

    @Test
    fun `the guide screen says how each guide did`() {
        val entry = GuideEntry("one", now, now.plusSeconds(60), "Now")
        fun line(address: String, read: GuideRead) = guideSummary(GuideReport("Home", address, read))
        assertEquals("Home has no guide address. Add one under Live TV playlists.", line("", GuideRead()))
        assertEquals("Home has no guide address. Add one under Live TV playlists.", line("  ", GuideRead(listOf(entry), 3, 1)))
        assertEquals(
            "The guide from example.com could not be read. The address answered with error 404.",
            line("https://example.com/us/guide.xml.gz", GuideRead(problem = "The address answered with error 404.")),
        )
        assertEquals("The guide from example.com holds no programmes.", line("http://example.com/g.xml", GuideRead()))
        assertEquals("The guide from example.com covers 900 channels, and none of them are in Home.", line("example.com/g.xml", GuideRead(channels = 900)))
        assertEquals(
            "The guide from example.com knows 12 of the channels in Home, with nothing listed for the coming hours. It may be out of date.",
            line("http://example.com", GuideRead(channels = 900, matched = 12)),
        )
        assertEquals("The guide from example.com has programs for 12 of the channels in Home.", line("http://example.com/g", GuideRead(listOf(entry), 900, 12)))
        assertEquals(
            "The guide from example.com has programs for 12 of the channels in Home. Reading stopped early: The file is damaged part way through.",
            line("http://example.com/g", GuideRead(listOf(entry), 900, 12, "The file is damaged part way through.")),
        )
        assertEquals(
            "The guide from example.com covers 900 channels, and none of them are in Home. Reading stopped early: Cut.",
            line("http://example.com/g", GuideRead(channels = 900, problem = "Cut.")),
        )
        assertEquals(
            "The guide from example.com knows 12 of the channels in Home, with nothing listed for the coming hours. It may be out of date. Reading stopped early: Cut.",
            line("http://example.com/g", GuideRead(channels = 900, matched = 12, problem = "Cut.")),
        )
    }
}
