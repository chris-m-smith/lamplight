package com.etducky.lamplight.data

import io.ktor.client.HttpClient
import io.ktor.client.engine.mock.MockEngine
import io.ktor.client.engine.mock.respond
import io.ktor.client.plugins.ResponseException
import io.ktor.client.request.get
import io.ktor.http.HttpStatusCode
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException
import java.time.Instant

class LogicTest {
    private fun failureWith(status: HttpStatusCode): Throwable = runBlocking {
        val client = HttpClient(MockEngine { respond("", status) }) { expectSuccess = true }
        runCatching { client.get("http://x/") }.exceptionOrNull()!!
    }

    @Test
    fun `failures are explained in a sentence`() {
        assertTrue(failureWith(HttpStatusCode.Unauthorized) is ResponseException)
        assertEquals("The server did not accept that sign-in. Check the username and password.", friendlyMessage(failureWith(HttpStatusCode.Unauthorized)))
        assertEquals("The server answered with error 500.", friendlyMessage(failureWith(HttpStatusCode.InternalServerError)))
        assertEquals("Can't reach the server. Check the address and your network.", friendlyMessage(IOException("down")))
        assertEquals("boom", friendlyMessage(IllegalStateException("boom")))
        assertEquals("Something went wrong.", friendlyMessage(IllegalStateException()))
    }

    private val six = Instant.parse("2026-12-10T18:00:00Z")
    private val seven = Instant.parse("2026-12-10T19:00:00Z")

    private fun program(name: String, start: Instant, end: Instant) =
        Item(id = name, name = name, startDate = start.toString(), endDate = end.toString())

    @Test
    fun `a guide row that is exactly full gets no empty slot and a program ending at the window start is dropped`() {
        val full = guideSlots(listOf(program("a", six, seven)), six, seven)
        assertEquals(listOf(60), full.map { it.minutes })
        assertEquals("a", full.single().program?.name)
        val before = guideSlots(listOf(program("early", six.minusSeconds(3600), six)), six, seven)
        assertEquals(1, before.size)
        assertNull(before.single().program)
        assertEquals(60, before.single().minutes)
    }

    @Test
    fun `menu entries move one step and stop at either end`() {
        assertEquals(listOf("b", "a", "c"), moveMenuEntry(listOf("a", "b", "c"), "a", 1))
        assertEquals(listOf("b", "a", "c"), moveMenuEntry(listOf("a", "b", "c"), "b", -1))
        assertEquals(listOf("a", "c", "b"), moveMenuEntry(listOf("a", "b", "c"), "b", 1))
        assertEquals(listOf("a", "b", "c"), moveMenuEntry(listOf("a", "b", "c"), "c", 1))
        assertEquals(listOf("a", "b", "c"), moveMenuEntry(listOf("a", "b", "c"), "a", -1))
        assertEquals(listOf("a", "b", "c"), moveMenuEntry(listOf("a", "b", "c"), "z", 1))
    }

    @Test
    fun `a profile says which server it is on`() {
        val profile = Profile("u", "Ann", "t", "http://s", ServerKind.PLEX, "Den")
        assertEquals("Plex, Den", profile.place)
        assertEquals("Plex", profile.copy(serverName = "").place)
        assertEquals(listOf("u", "Ann", "t", "http://s", "Den"), listOf(profile.userId, profile.name, profile.token, profile.serverUrl, profile.serverName))
        assertEquals(ServerKind.EMBY, Profile("u", "Ann", "t").kind)
    }

    @Test
    fun `bitrates step at each height limit`() {
        assertEquals(listOf(2_000_000, 2_000_000, 5_000_000, 5_000_000, 12_000_000, 12_000_000), listOf(1, 480, 481, 720, 721, 1080).map(::bitrateFor))
        assertEquals(listOf(120_000_000, 120_000_000, 120_000_000), listOf(1081, 0, -5).map(::bitrateFor))
        assertEquals(listOf(1080, 720, 480), HEIGHT_LIMITS)
        assertEquals(listOf(30, 24), FRAME_RATE_LIMITS)
        assertEquals("English", LANGUAGES.first().name)
    }

    @Test
    fun `facts, progress and quality names`() {
        assertEquals("2020     PG", Item(productionYear = 2020, officialRating = "PG").facts)
        assertEquals("", Item().facts)
        val hour = 36_000_000_000L
        assertEquals("2020     ${formatRuntime(hour)}", Item(productionYear = 2020, runTimeTicks = hour).facts)
        assertEquals(0f, Item(runTimeTicks = 0, userData = UserData(playbackPositionTicks = 5)).progress, 0f)
        assertEquals(0f, Item().progress, 0f)
        assertEquals(0.5f, Item(runTimeTicks = 10, userData = UserData(playbackPositionTicks = 5)).progress, 0.0001f)
        assertEquals(1f, Item(runTimeTicks = 10, userData = UserData(playbackPositionTicks = 50)).progress, 0f)
        assertEquals(
            listOf("4K", "1080p", "1080p", "720p", "720p", "SD", "SD", null),
            listOf(3800, 3799, 1900, 1899, 1260, 1259, 1, 0).map(::qualityName),
        )
    }

    @Test
    fun `versions and streams are labelled for a list`() {
        val video = MediaStream(index = 0, type = "Video", width = 1920)
        assertEquals("1080p  Director's cut", MediaSource("a", "Director's cut", mediaStreams = listOf(video)).label)
        assertEquals("1080p", MediaSource("a", "1080p", mediaStreams = listOf(video)).label)
        assertEquals("1080p", MediaSource("a", mediaStreams = listOf(MediaStream(type = "Audio", width = 4000), video)).label)
        assertEquals("Version", MediaSource("a").label)
        assertEquals("Extended", MediaSource("a", "Extended").label)
        assertEquals("English 5.1", MediaStream(index = 3, language = "eng", displayTitle = "English 5.1").label)
        assertEquals("eng", MediaStream(index = 3, language = "eng").label)
        assertEquals("Track 3", MediaStream(index = 3).label)
        val source = MediaSource("a", "n", true, true, "direct", "trans", "live", listOf(video))
        assertEquals(listOf("a", "n", "direct", "trans", "live"), listOf(source.id, source.name, source.directStreamUrl, source.transcodingUrl, source.liveStreamId))
        assertTrue(source.supportsDirectPlay && source.supportsDirectStream)
        assertFalse(MediaSource("a").supportsDirectPlay || MediaSource("a").supportsDirectStream)
        val stream = MediaStream(2, "Subtitle", "eng", "English", 10, 20, "External", "/s.srt")
        assertEquals(listOf(2, "Subtitle", "eng", "English", 10, 20, "External", "/s.srt"), listOf(stream.index, stream.type, stream.language, stream.displayTitle, stream.width, stream.height, stream.deliveryMethod, stream.deliveryUrl))
        assertEquals(listOf(-1, "", null, null), listOf(MediaStream().index, MediaStream().type, MediaStream().height, MediaStream().deliveryUrl))
    }

    private val streams = listOf(
        MediaStream(index = 0, type = "Audio", language = "spa"),
        MediaStream(index = 1, type = "Audio", language = "eng"),
        MediaStream(index = 2, type = "Subtitle", language = "eng", deliveryMethod = "External", deliveryUrl = "subs/2.SRT?x=1.zip"),
        MediaStream(index = 3, type = "Subtitle", language = "fra", deliveryMethod = "External", deliveryUrl = "http://cdn/3.vtt"),
        MediaStream(index = 4, type = "Subtitle", language = "deu", deliveryMethod = "Embed", deliveryUrl = "/4.srt"),
        MediaStream(index = 5, type = "Subtitle", deliveryMethod = "External", deliveryUrl = "/5.unknown"),
        MediaStream(index = 6, type = "Subtitle", deliveryMethod = "External"),
        MediaStream(index = 7, type = "Audio", deliveryMethod = "External", deliveryUrl = "/7.srt"),
    )

    @Test
    fun `a direct stream keeps every detail the player needs`() {
        val source = MediaSource("ms", supportsDirectPlay = true, liveStreamId = "live", mediaStreams = streams)
        val plan = planStream("http://x/emby", "7", PlaybackInfo(listOf(source), "play"), TrackChoice(audioIndex = 0, subtitleIndex = SUBTITLES_OFF))!!
        assertEquals("http://x/emby/Videos/7/stream?static=true&MediaSourceId=ms&PlaySessionId=play", plan.url)
        assertEquals(listOf("7", "ms", "play", "live", "spa", null, null), listOf(plan.itemId, plan.mediaSourceId, plan.playSessionId, plan.liveStreamId, plan.audioLanguage, plan.subtitleLanguage, plan.durationTicks))
        assertTrue(plan.subtitlesOff)
        assertFalse(plan.isTranscode)
        assertFalse(plan.local)
        assertEquals("DirectStream", plan.playMethod)
        assertEquals(0, plan.audioOrdinal)
        assertEquals(
            listOf(
                ExternalSubtitle("http://x/emby/subs/2.SRT?x=1.zip", "application/x-subrip", "eng", null),
                ExternalSubtitle("http://cdn/3.vtt", "text/vtt", "fra", null),
            ),
            plan.subtitles,
        )
    }

    @Test
    fun `a stream nobody picked is left to the server and a missing session id is left blank`() {
        val unlabelled = MediaSource("ms", supportsDirectStream = true, mediaStreams = listOf(MediaStream(language = "xxx")))
        val plan = planStream("http://x", "7", PlaybackInfo(listOf(unlabelled)))!!
        assertNull(plan.audioLanguage)
        assertNull(plan.subtitleLanguage)
        assertFalse(plan.subtitlesOff)
        assertEquals("http://x/Videos/7/stream?static=true&MediaSourceId=ms&PlaySessionId=", plan.url)
        assertNull(planStream("http://x", "7", PlaybackInfo(emptyList())))
        assertNull(planStream("http://x", "7", PlaybackInfo(listOf(MediaSource("only")))))
    }

    @Test
    fun `a converted stream and a chosen version`() {
        val first = MediaSource("one", transcodingUrl = "/videos/7/master.m3u8")
        val second = MediaSource("two", supportsDirectStream = true, directStreamUrl = "http://cdn/two.mkv")
        val info = PlaybackInfo(listOf(first, second))
        val converted = planStream("http://x", "7", info)!!
        assertEquals("http://x/videos/7/master.m3u8", converted.url)
        assertTrue(converted.isTranscode)
        assertEquals("Transcode", converted.playMethod)
        assertEquals("http://cdn/two.mkv", planStream("http://x", "7", info, TrackChoice(version = "two"))!!.url)
        assertEquals("one", planStream("http://x", "7", info, TrackChoice(version = "gone"))!!.mediaSourceId)
    }

    @Test
    fun `only an episode is titled by its series, and an intro has to end after it starts`() {
        val numbered = Item(name = "Pilot", type = "Movie", seriesName = "Northbound", indexNumber = 1, parentIndexNumber = 1)
        assertEquals("Pilot", numbered.title)
        assertEquals("Northbound S1E1", numbered.copy(type = "Episode").title)
        assertNull(introRange(listOf(Chapter(50_000, "IntroStart"), Chapter(50_000, "IntroEnd"))))
        assertEquals(5L..6L, introRange(listOf(Chapter(50_000, "IntroStart"), Chapter(60_000, "IntroEnd"))))
    }

    @Test
    fun `an episode leads to its series and borrows its look-alikes`() {
        val episode = Item(id = "e1", type = "Episode", seriesId = "s1")
        assertEquals("s1", episode.ownSeriesId)
        assertEquals("s1", episode.similarSource)
        val orphan = Item(id = "e2", type = "Episode")
        assertNull(orphan.ownSeriesId)
        assertEquals("e2", orphan.similarSource)
        val movie = Item(id = "m1", type = "Movie", seriesId = "s9")
        assertNull(movie.ownSeriesId)
        assertEquals("m1", movie.similarSource)
    }

    @Test
    fun `a title held twice gets one card and says which quality it is`() {
        fun version(id: String, width: Int) = Item(
            id = id, name = "Dune", type = "Movie", productionYear = 2021, runTimeTicks = 36_000_000_000L,
            mediaSources = listOf(MediaSource(id, mediaStreams = listOf(MediaStream(type = "Audio"), MediaStream(type = "Video", width = width)))),
        )
        val uhd = version("a", 3840)
        val hd = version("b", 1920)
        val other = Item(id = "c", name = "Dune", type = "Movie", productionYear = 1984)
        val series = Item(id = "d", name = "Dune", type = "Series", productionYear = 2021)
        val first = Item(id = "e1", name = "Pilot", type = "Episode", seriesId = "s", parentIndexNumber = 1, indexNumber = 1)
        val kept = oneCardPerTitle(listOf(uhd, hd, other, series, first, first.copy(id = "e2", indexNumber = 2), first.copy(id = "e3", parentIndexNumber = 2), first.copy(id = "e4", seriesId = "t"), first.copy(id = "e5"), uhd.copy(id = "f", name = "DUNE!")))
        assertEquals(listOf("a", "c", "d", "e1", "e2", "e3", "e4"), kept.map { it.id })
        assertEquals(listOf("4K", "1080p", null), listOf(uhd.qualityOf(""), hd.qualityOf(""), other.qualityOf("")))
        val both = uhd.copy(mediaSources = uhd.mediaSources + hd.mediaSources)
        assertEquals(listOf("4K", "1080p", "4K"), listOf(both.qualityOf("a"), both.qualityOf("b"), both.qualityOf("gone")))
        assertEquals("2021     ${formatRuntime(36_000_000_000L)}     1080p", both.factsFor("b"))
        assertEquals("1984", other.factsFor(""))
        assertEquals("4K", Item(mediaStreams = listOf(MediaStream(type = "Video", width = 3840))).factsFor(""))
        assertEquals("", Item().factsFor(""))
        val started = hd.copy(userData = UserData(playbackPositionTicks = 18_000_000_000L))
        assertEquals("1080p     ${formatRuntime(18_000_000_000L)} left", started.cardDetail("Dune"))
        assertEquals("Dune     1080p     ${formatRuntime(18_000_000_000L)} left", started.cardDetail("Dune (2021)"))
        assertEquals("", Item(name = "x").cardDetail("x"))
    }

    @Test
    fun `moving through a title starts at ten seconds and speeds up while held`() {
        assertEquals(listOf(10_000L, 10_000L, 30_000L, 30_000L, 60_000L, 60_000L), listOf(0, 4, 5, 14, 15, 99).map(::seekStepMs))
        assertEquals(70_000L, seekTarget(60_000, 600_000, 10_000))
        assertEquals(600_000L, seekTarget(595_000, 600_000, 10_000))
        assertEquals(0L, seekTarget(4_000, 600_000, -10_000))
        assertEquals(0L, seekTarget(10_000, 600_000, -10_000))
        assertEquals(14_000L, seekTarget(4_000, 0, 10_000))
        assertEquals(14_000L, seekTarget(4_000, Long.MIN_VALUE + 1, 10_000))
        assertEquals(1L, seekTarget(0, 1, 10_000))
    }

    @Test
    fun `the clock gives the time and when the title ends`() {
        val now = Instant.parse("2026-12-12T06:47:30Z")
        val zone = java.time.ZoneId.of("America/Los_Angeles")
        val us = java.util.Locale.US
        assertEquals("10:47 PM", clockText(now, zone, us))
        assertEquals("6:47 AM", clockText(now, java.time.ZoneOffset.UTC, us))
        assertEquals(now.plusSeconds(3900), endsAt(now, 600_000, 4_500_000))
        assertEquals(now, endsAt(now, 4_500_000, 4_500_000))
        assertNull(endsAt(now, 4_500_001, 4_500_000))
        assertNull(endsAt(now, 0, 0))
        assertNull(endsAt(now, 0, Long.MIN_VALUE + 1))
        assertEquals(now.plusMillis(1), endsAt(now, 0, 1))
        assertEquals("10:47 PM     Ends 11:52 PM", playbackClock(now, 600_000, 4_500_000, zone, us))
        assertEquals("10:47 PM", playbackClock(now, 600_000, 0, zone, us))
        assertEquals("${formatTicks(6_000_000_000L)} / ${formatTicks(45_000_000_000L)}", positionText(600_000, 4_500_000))
        assertEquals(formatTicks(6_000_000_000L), positionText(600_000, 0))
        assertEquals("${formatTicks(0)} / ${formatTicks(10_000L)}", positionText(-5, 1))
    }

    @Test
    fun `a trailer on the server is preferred to one on the web`() {
        val web = listOf(RemoteTrailer("plugin://odd"), RemoteTrailer(" https://video.example/watch?v=1 "), RemoteTrailer("http://video.example/2"))
        val both = Item(id = "m", localTrailerCount = 1, remoteTrailers = web)
        assertEquals("https://video.example/watch?v=1", both.webTrailer)
        assertEquals("http://video.example/2", Item(remoteTrailers = listOf(RemoteTrailer("ftp://x"), RemoteTrailer("http://video.example/2"))).webTrailer)
        assertNull(Item(remoteTrailers = listOf(RemoteTrailer("plugin://odd"), RemoteTrailer(""))).webTrailer)
        assertEquals(listOf(true, true, true, false, false), listOf(
            both.hasTrailer,
            Item(localTrailerCount = 1).hasTrailer,
            Item(remoteTrailers = web).hasTrailer,
            Item().hasTrailer,
            Item(remoteTrailers = listOf(RemoteTrailer("plugin://odd"))).hasTrailer,
        ))
        assertEquals(TrailerAction(playItemId = "t1"), trailerAction(both, listOf(Item(id = ""), Item(id = "t1"), Item(id = "t2"))))
        assertEquals(TrailerAction(openUrl = "https://video.example/watch?v=1"), trailerAction(both, emptyList()))
        assertEquals(TrailerAction(openUrl = "https://video.example/watch?v=1"), trailerAction(both, listOf(Item(id = ""))))
        assertNull(trailerAction(Item(localTrailerCount = 1), emptyList()))
    }

    @Test
    fun `a trailer on YouTube is shown inside the app`() {
        val id = "dQw4w9WgXcQ"
        val addresses = listOf(
            "https://www.youtube.com/watch?v=$id", "http://youtube.com/watch?v=$id&t=4", "https://m.youtube.com/watch?feature=share&v=$id",
            "https://youtu.be/$id", "https://youtu.be/$id?t=9", "https://www.youtube.com/embed/$id", "https://www.youtube-nocookie.com/embed/$id?rel=0",
            "https://youtube.com/shorts/$id",
        )
        assertEquals(List(addresses.size) { id }, addresses.map { youtubeId(it) })
        val others = listOf(
            "https://video.example/watch?v=$id", "https://www.youtube.com/watch?v=short", "https://www.youtube.com/watch?v=${id}extra",
            "https://www.youtube.com/playlist?list=$id", "https://notyoutu.be/$id", "see https://youtu.be/$id", "",
        )
        assertEquals(List(others.size) { null }, others.map { youtubeId(it) })
        val address = "https://youtu.be/$id"
        assertEquals(TrailerAction(embedId = id, openUrl = address), trailerAction(Item(remoteTrailers = listOf(RemoteTrailer(address))), emptyList()))
        assertEquals("https://www.youtube.com/watch?v=$id", youtubeWatchAddress(id))
        val page = trailerPage(id)
        assertEquals(listOf(true, true, false, false), listOf("videoId: '$id'" in page, "origin: '$TRAILER_ORIGIN'" in page, "VIDEO_ID" in page, "PAGE_ORIGIN" in page))
    }

    @Test
    fun `a failed stream is converted once and a second failure is shown`() {
        val original = StreamPlan("i", "http://s/file", isTranscode = false, mediaSourceId = "m", playSessionId = null, liveStreamId = null, subtitles = emptyList())
        val repackaged = original.copy(isTranscode = true)
        val channel = original.copy(local = true)
        val asked = TrackChoice(convert = true)
        assertEquals(
            listOf(true, true, false, false, false),
            listOf(
                triesConversion(original, TrackChoice()), triesConversion(repackaged, TrackChoice()), triesConversion(original, asked),
                triesConversion(repackaged, asked), triesConversion(channel, TrackChoice()),
            ),
        )
        assertEquals("This did not play on this device as it is. Asking the server to convert it.", playbackNotice("Broken.", original, TrackChoice()))
        assertEquals("Broken.", playbackNotice("Broken.", repackaged, asked))
        assertEquals("Broken.", playbackNotice("Broken.", channel, TrackChoice()))
    }

    @Test
    fun `a file the player cannot open is repackaged from the start`() {
        val opens = listOf("mkv", "MP4", "mov,mp4,m4a,3gp", "matroska,webm", "mpegts", " ts ", "avi", "m4v", "webm", null, "", " , ")
        assertEquals(List(opens.size) { true }, opens.map { opensDirectly(it) })
        val refused = listOf("m2ts", "wmv", "asf", "iso", "mpeg", "rm,wmv")
        assertEquals(List(refused.size) { false }, refused.map { opensDirectly(it) })

        val device = DeviceCodecs(setOf("hevc", "h264", "vp9"), setOf("eac3", "aac", "dts"))
        assertEquals(DeviceCodecs.NONE, codecsFor(true, "mkv", device))
        assertEquals(DeviceCodecs.NONE, codecsFor(true, "m2ts", device))
        assertEquals(device, codecsFor(false, "mkv", device))
        val repack = codecsFor(false, "m2ts", device)
        assertEquals(device.copy(direct = false), repack)

        // What the device plays is named whether or not the original file is allowed, so the server copies
        // every part it can and converts only the part that needs it.
        assertEquals(listOf("h264,hevc", "aac,eac3"), listOf(streamVideoCodecs(device), streamAudioCodecs(device)))
        assertEquals(listOf("h264,hevc", "aac,eac3"), listOf(streamVideoCodecs(repack), streamAudioCodecs(repack)))
        assertEquals(listOf("h264", "aac"), listOf(streamVideoCodecs(DeviceCodecs.NONE.copy(direct = false)), streamAudioCodecs(DeviceCodecs.NONE)))
        val only = DeviceCodecs(setOf("hevc"), setOf("mp3", "ac3"), direct = false)
        assertEquals(listOf("h264,hevc", "aac,ac3,mp3"), listOf(streamVideoCodecs(only), streamAudioCodecs(only)))
        // A picture limit has the picture remade, and leaves the sound to be copied.
        assertEquals(listOf("h264", "h264,hevc"), listOf(streamVideoCodecs(device, limited = true), streamVideoCodecs(device, limited = false)))
        assertEquals(listOf(false, true, true), listOf(TrackChoice(), TrackChoice(maxHeight = 720), TrackChoice(maxFrameRate = 30)).map { it.limitsPicture })
        val open = deviceProfile(device.video, device.audio).getValue("TranscodingProfiles").jsonArray.single().jsonObject
        assertEquals(listOf("h264,hevc", "aac,eac3"), listOf("VideoCodec", "AudioCodec").map { open.getValue(it).jsonPrimitive.content })
        val limitedBuilt = planStream("http://x", "7", PlaybackInfo(listOf(MediaSource("ms1"))), TrackChoice(maxFrameRate = 30), "dev", repack)!!
        assertTrue("VideoCodec=h264&AudioCodec=aac,eac3&" in limitedBuilt.url)

        val profile = deviceProfile(device.video, device.audio, direct = false)
        assertTrue(profile.getValue("DirectPlayProfiles").jsonArray.isEmpty())
        val stream = profile.getValue("TranscodingProfiles").jsonArray.single().jsonObject
        assertEquals(listOf("h264,hevc", "aac,eac3"), listOf("VideoCodec", "AudioCodec").map { stream.getValue(it).jsonPrimitive.content })

        val item = Item(mediaSources = listOf(MediaSource("one", container = "mkv"), MediaSource("two", container = "m2ts")))
        assertEquals(listOf("m2ts", "mkv", "mkv", null), listOf(item.containerOf("two"), item.containerOf(""), item.containerOf("gone"), Item().containerOf("")))

        // The server still offers the original, and it is refused. With no stream offered, one is asked for by address.
        val source = MediaSource("ms1", supportsDirectPlay = true, directStreamUrl = "/videos/7/original.m2ts", transcodingUrl = "/videos/7/master.m3u8?x=1")
        assertEquals("http://x/videos/7/master.m3u8?x=1", planStream("http://x", "7", PlaybackInfo(listOf(source)), TrackChoice(), "dev", repack)!!.url)
        assertEquals("http://x/videos/7/original.m2ts", planStream("http://x", "7", PlaybackInfo(listOf(source)), TrackChoice(), "dev", device)!!.url)
        val built = planStream("http://x", "7", PlaybackInfo(listOf(source.copy(transcodingUrl = null)), "ps"), TrackChoice(), "dev", repack)!!
        assertTrue(built.isTranscode)
        assertTrue("MediaSourceId=ms1&PlaySessionId=ps&DeviceId=dev&VideoCodec=h264,hevc&AudioCodec=aac,eac3&SegmentContainer=ts" in built.url)
    }

    @Test
    fun `a server that will not convert for this account is named as the reason`() {
        val locked = MediaSource("ms1", supportsDirectPlay = true, container = "m2ts", supportsTranscoding = false)
        val reason = "This title has to be converted to play on this device, and the server does not allow that for your account. The server's owner can turn it on for your user."
        assertEquals("$reason File type: m2ts.", conversionRefusal(locked, true))
        assertEquals(reason, conversionRefusal(locked.copy(container = null), true))
        assertEquals(
            listOf(null, null, null),
            listOf(conversionRefusal(locked, false), conversionRefusal(locked.copy(transcodingUrl = "/t.m3u8"), true), conversionRefusal(locked.copy(supportsTranscoding = true), true)),
        )
        val thrown = runCatching { planStream("http://x", "7", PlaybackInfo(listOf(locked)), TrackChoice(convert = true)) }.exceptionOrNull()
        assertEquals("$reason File type: m2ts.", (thrown as PlaybackRefused).message)
        assertEquals("$reason File type: m2ts.", friendlyMessage(thrown))
        val original = planStream("http://x", "7", PlaybackInfo(listOf(locked)))!!
        assertEquals(listOf(false, false), listOf(original.isTranscode, original.built))

        val open = locked.copy(supportsTranscoding = true)
        val built = planStream("http://x", "7", PlaybackInfo(listOf(open)), TrackChoice(convert = true))!!
        assertTrue(built.built)
        assertFalse(planStream("http://x", "7", PlaybackInfo(listOf(open.copy(transcodingUrl = "/t.m3u8"))), TrackChoice(convert = true))!!.built)
        assertEquals("File type: m2ts. The server offered no converted stream, so Lamplight asked for one by address.", streamDetail(built))
        assertEquals("File type: m2ts.", streamDetail(built.copy(built = false)))
        assertEquals("", streamDetail(built.copy(built = false, container = null)))
        assertEquals(
            "Broken. File type: m2ts. The server offered no converted stream, so Lamplight asked for one by address.",
            playbackNotice("Broken.", built, TrackChoice(convert = true)),
        )
    }

    @Test
    fun `the next episode follows the current one`() {
        val episodes = listOf(Item(id = "a"), Item(id = "b"), Item(id = "c"))
        assertEquals("b", nextAfter(episodes, "a")?.id)
        assertEquals("c", nextAfter(episodes, "b")?.id)
        assertNull(nextAfter(episodes, "c"))
        assertNull(nextAfter(episodes, "zz"))
    }

    @Test
    fun `the device profile says what plays directly, what to convert to, and the limits`() {
        val profile = deviceProfile(setOf("h264", "hevc"), setOf("aac", "ac3"), TrackChoice(maxHeight = 720, maxFrameRate = 30))
        assertEquals(5_000_000, profile.getValue("MaxStreamingBitrate").jsonPrimitive.content.toInt())
        assertEquals(5_000_000, profile.getValue("MaxStaticBitrate").jsonPrimitive.content.toInt())
        val limits = Json.parseToJsonElement(
            """[{"Type":"Video","Conditions":[
               {"Condition":"LessThanEqual","Property":"Width","Value":"1280","IsRequired":false},
               {"Condition":"LessThanEqual","Property":"VideoFramerate","Value":"30","IsRequired":false}]}]""",
        )
        assertEquals(limits, profile.getValue("CodecProfiles"))
        val direct = profile.getValue("DirectPlayProfiles").jsonArray.single().jsonObject
        assertEquals(listOf("Video", "h264,hevc", "aac,ac3"), listOf("Type", "VideoCodec", "AudioCodec").map { direct.getValue(it).jsonPrimitive.content })
        assertEquals("mkv,mp4,m4v,mov,ts,webm,avi,matroska,mpegts,3gp", direct.getValue("Container").jsonPrimitive.content)
        val convert = Json.parseToJsonElement(
            """[{"Type":"Video","Context":"Streaming","Protocol":"hls","Container":"ts","VideoCodec":"h264",
               "AudioCodec":"aac,ac3","MaxAudioChannels":"6","MinSegments":"1","BreakOnNonKeyFrames":true}]""",
        )
        assertEquals(convert, profile.getValue("TranscodingProfiles"))
        val subtitles = profile.getValue("SubtitleProfiles").jsonArray.map { it.jsonObject.getValue("Format").jsonPrimitive.content to it.jsonObject.getValue("Method").jsonPrimitive.content }
        assertTrue(subtitles.contains("pgs" to "Embed"))
        assertTrue(subtitles.contains("srt" to "External"))
        assertEquals(
            listOf("vtt", "webvtt", "mov_text", "ttml", "dvbsub", "dvb_subtitle").map { it to "Embed" },
            subtitles.takeLast(6),
        )
        assertTrue(deviceProfile(emptySet(), setOf("aac")).getValue("DirectPlayProfiles").jsonArray.isEmpty())
    }

    @Test
    fun `streams come from the chosen version, then the first version, then the item`() {
        val own = listOf(MediaStream(index = 9))
        val one = MediaSource("one", mediaStreams = listOf(MediaStream(index = 1)))
        val two = MediaSource("two", mediaStreams = listOf(MediaStream(index = 2)))
        val item = Item(mediaStreams = own, mediaSources = listOf(one, two))
        assertEquals(listOf(2), item.streamsOf("two").map { it.index })
        assertEquals(listOf(1), item.streamsOf("").map { it.index })
        assertEquals(listOf(1), item.streamsOf("gone").map { it.index })
        assertEquals(own, Item(mediaStreams = own, mediaSources = listOf(MediaSource("bare"))).streamsOf("bare"))
        assertEquals(own, Item(mediaStreams = own).streamsOf("any"))
        assertEquals(emptyList<MediaStream>(), Item().streamsOf(""))
    }

    @Test
    fun `a track choice carries what was picked`() {
        val choice = TrackChoice(1, 2, "v", true, 720, 24)
        assertEquals(listOf(1, 2, "v", true, 720, 24, 1280), listOf(choice.audioIndex, choice.subtitleIndex, choice.version, choice.convert, choice.maxHeight, choice.maxFrameRate, choice.maxWidth))
        assertEquals(listOf(-1, -1, "", false, 0, 0, 0), TrackChoice().let { listOf(it.audioIndex, it.subtitleIndex, it.version, it.convert, it.maxHeight, it.maxFrameRate, it.maxWidth) })
    }
}
