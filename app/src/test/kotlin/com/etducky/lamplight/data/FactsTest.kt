package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FactsTest {
    private val gap = "     "

    @Test
    fun `a date is written as a day, whatever time comes with it`() {
        assertEquals("Mar 5, 2021", formatDay("2021-03-05T00:00:00.0000000Z"))
        assertEquals("Dec 31, 1999", formatDay("1999-12-31"))
        assertEquals("Jan 1, 2000", formatDay("2000-01-01T23:59:59+10:00"))
        assertNull(formatDay(null))
        assertNull(formatDay(""))
        assertNull(formatDay("2021-13-05"))
        assertNull(formatDay("soon"))
        assertNull(formatDay("2021-03-0"))
    }

    @Test
    fun `a series gives the years it ran`() {
        assertEquals("2011 to 2019", seriesYears(2011, "Ended", "2019-05-19T00:00:00Z"))
        assertEquals("2011 to 2012", seriesYears(2011, "canceled", "2012-01-01"))
        assertEquals("2011 to 2019", seriesYears(2011, "Cancelled", "2019"))
        assertEquals("2011", seriesYears(2011, "Ended", "2011-12-01"))
        assertEquals("2011", seriesYears(2011, "Ended", "2010-12-01"))
        assertEquals("2011", seriesYears(2011, "Ended", null))
        assertEquals("2011", seriesYears(2011, "Ended", "x"))
        assertEquals("2011 to present", seriesYears(2011, "Continuing", null))
        assertEquals("2011 to present", seriesYears(2011, "Returning Series", "2024-01-01"))
        assertEquals("2011 to present", seriesYears(2011, "In Production", null))
        assertEquals("2011", seriesYears(2011, null, "2019-05-19"))
        assertEquals("2011", seriesYears(2011, "Planned", "2019-05-19"))
        assertNull(seriesYears(null, "Ended", "2019-05-19"))
    }

    @Test
    fun `a film or an episode gives its day, or its year when the day is not known`() {
        assertEquals("Oct 22, 2021", Item(type = "Movie", productionYear = 2021, premiereDate = "2021-10-22T00:00:00Z").facts)
        assertEquals("Mar 5, 2021", Item(type = "Episode", premiereDate = "2021-03-05").facts)
        assertEquals("2021", Item(type = "Movie", productionYear = 2021, premiereDate = "unknown").facts)
        assertEquals("2021", Item(productionYear = 2021).facts)
        assertEquals("", Item(type = "Movie").facts)
    }

    @Test
    fun `a series gives its years and its network, and a film leaves its studio out`() {
        val show = Item(
            type = "Series", productionYear = 2011, premiereDate = "2011-04-17", endDate = "2019-05-19", status = "Ended",
            studios = listOf(Studio("HBO"), Studio("Other")),
        )
        assertEquals("2011 to 2019${gap}HBO", show.facts)
        assertEquals("2011 to 2019", show.copy(studios = listOf(Studio(""))).facts)
        assertEquals("2011 to 2019", show.copy(studios = emptyList()).facts)
        assertEquals("Apr 17, 2011", show.copy(type = "Movie").facts)
        assertEquals("", Item(type = "Series").facts)
    }

    @Test
    fun `the player shows the rating, the score and the studio`() {
        val film = Item(type = "Movie", officialRating = "PG-13", communityRating = 7.25, studios = listOf(Studio(""), Studio("Legendary"), Studio("Warner")))
        assertEquals("PG-13$gap★ 7.3${gap}Legendary", playingFacts(film, null))
        assertEquals("", playingFacts(Item(), null))
        assertEquals("", playingFacts(Item(officialRating = "", studios = listOf(Studio(""))), null))
    }

    @Test
    fun `an episode takes the rating and the studio from its series when it has none`() {
        val series = Item(type = "Series", officialRating = "TV-MA", communityRating = 9.0, studios = listOf(Studio("HBO")))
        val episode = Item(type = "Episode", communityRating = 8.0)
        assertEquals("TV-MA$gap★ 8.0${gap}HBO", playingFacts(episode, series))
        assertEquals("TV-MA${gap}HBO", playingFacts(Item(type = "Episode", officialRating = ""), series))
        assertEquals("TV-14$gap★ 8.0${gap}AMC", playingFacts(episode.copy(officialRating = "TV-14", studios = listOf(Studio("AMC"))), series))
        assertEquals("", playingFacts(Item(), Item(officialRating = "", studios = listOf(Studio("")))))
    }

    @Test
    fun `the line runs date, rating, length, score, genres, network`() {
        val hour = 36_000_000_000L
        val item = Item(
            type = "Episode", premiereDate = "2021-03-05", officialRating = "TV-MA", runTimeTicks = hour, communityRating = 8.25,
            genres = listOf("Drama", "Crime", "Thriller", "Mystery"),
        )
        assertEquals("Mar 5, 2021${gap}TV-MA$gap${formatRuntime(hour)}$gap★ 8.3${gap}Drama, Crime, Thriller", item.facts)
        assertEquals("★ 7.0", Item(communityRating = 7.0).facts)
        assertEquals("★ 0.1", Item(communityRating = 0.1).facts)
        assertEquals("", Item(communityRating = 0.0).facts)
        assertEquals("", Item(communityRating = -1.0).facts)
        assertEquals("Drama", Item(genres = listOf("Drama")).facts)
        assertEquals("2020${gap}PG", Item(productionYear = 2020, officialRating = "PG").facts)
    }

    @Test
    fun `a title from the requests server carries what its page shows`() {
        val film = SeerrTitle(
            id = 7, mediaType = "movie", title = "Film", releaseDate = "2021-10-22", voteAverage = 7.84, runtime = 155,
            genres = listOf(SeerrNamed(1, "Science Fiction"), SeerrNamed(2, "Adventure")),
        ).toItem()
        assertEquals("Oct 22, 2021$gap${formatRuntime(155 * 600_000_000L)}$gap★ 7.8${gap}Science Fiction, Adventure", film.facts)
        assertEquals(93_000_000_000L, film.runTimeTicks)
        val show = SeerrTitle(
            id = 8, mediaType = "tv", name = "Show", firstAirDate = "2011-04-17", lastAirDate = "2019-05-19", status = "Ended",
            networks = listOf(SeerrNamed(9, "HBO")),
        ).toItem()
        assertEquals("2011 to 2019${gap}HBO", show.facts)
        assertEquals("2011-04-17", show.premiereDate)
        assertNull(SeerrTitle(mediaType = "movie", runtime = 0).toItem().runTimeTicks)
        assertNull(SeerrTitle(mediaType = "movie", runtime = -5).toItem().runTimeTicks)
        assertEquals(600_000_000L, SeerrTitle(mediaType = "movie", runtime = 1).toItem().runTimeTicks)
        assertNull(SeerrTitle(mediaType = "movie").toItem().runTimeTicks)
        assertEquals("2020-01-02", SeerrTitle(releaseDate = "2020-01-02", firstAirDate = "2019-01-01").toItem().premiereDate)
    }

    @Test
    fun `a Plex title carries its day and score`() {
        val item = PlexMeta(ratingKey = "1", type = "movie", title = "Film", year = 2020, originallyAvailableAt = "2020-01-02", audienceRating = 7.5).toItem()
        assertEquals("2020-01-02", item.premiereDate)
        assertEquals(7.5, item.communityRating!!, 0.0)
        assertEquals("Jan 2, 2020$gap★ 7.5", item.facts)
    }

    @Test
    fun `a refused request passes on the requests server's reason`() {
        assertEquals(
            "The requests server did not take the request. It said: Series Quota exceeded.",
            requestProblem(403, "  Series Quota exceeded. "),
        )
        assertEquals(
            "The requests server did not take the request (error 403). Your account there may not be allowed to make requests, or may have reached its limit.",
            requestProblem(403, null),
        )
        assertEquals(requestProblem(403, null), requestProblem(403, "   "))
        assertEquals("The requests server did not take the request (error 500).", requestProblem(500, ""))
        assertEquals("The requests server did not take the request (error 404).", requestProblem(404, null))
    }

    @Test
    fun `a subtitle track goes by its name, or its language, or its place`() {
        assertEquals("English (SDH)", subtitleName(" English (SDH) ", "eng", 0))
        assertEquals("English", subtitleName(null, "eng", 0))
        assertEquals("English", subtitleName("", "en", 3))
        assertEquals("Spanish", subtitleName("   ", " es ", 0))
        assertEquals("Subtitles 1", subtitleName(null, null, 0))
        assertEquals("Subtitles 3", subtitleName(null, "und", 2))
        assertEquals("Subtitles 2", subtitleName("", "  ", 1))
        assertEquals("Subtitles 1", subtitleName(null, "not a language", 0))
    }

    @Test
    fun `a slow start says what is being waited for`() {
        val plan = StreamPlan("7", "https://media.example.com/v", false, "ms", null, null, emptyList())
        assertEquals("Waiting for the server to send the file.", waitingFor(plan))
        assertEquals(
            "The server is converting this title for this device. It starts once the first part is ready.",
            waitingFor(plan.copy(isTranscode = true)),
        )
        assertEquals("Waiting for the channel to answer.", waitingFor(plan.copy(local = true)))
        assertEquals("Waiting for the channel to answer.", waitingFor(plan.copy(local = true, isTranscode = true)))
        assertEquals(
            "The server is converting this title because this device cannot play its sound format. It starts once the first part is ready.",
            waitingFor(plan.copy(isTranscode = true, reasons = listOf("AudioCodecNotSupported"))),
        )
        assertEquals(
            "The server is converting this title because its bitrate is over the limit the server allows and secondary audio not supported. It starts once the first part is ready.",
            waitingFor(plan.copy(isTranscode = true, reasons = listOf("ContainerBitrateExceedsLimit", "VideoBitrateNotSupported", "SecondaryAudioNotSupported"))),
        )
        assertEquals("Waiting for the server to send the file.", waitingFor(plan.copy(reasons = listOf("AudioCodecNotSupported"))))
    }

    @Test
    fun `the server's reasons for converting are read from the address of the converted stream`() {
        assertEquals(
            listOf("ContainerNotSupported", "AudioCodecNotSupported"),
            transcodeReasons("/videos/7/master.m3u8?DeviceId=d&TranscodeReasons=ContainerNotSupported,AudioCodecNotSupported&x=1"),
        )
        assertEquals(listOf("VideoCodecNotSupported", "DirectPlayError"), transcodeReasons("/v/master.m3u8?transcodereasons=VideoCodecNotSupported%2c%20DirectPlayError"))
        assertEquals(listOf("A", "B"), transcodeReasons("/v?TranscodeReasons=A%2CB,,"))
        assertEquals(listOf("A%zz"), transcodeReasons("/v?TranscodeReasons=A%zz"))
        val none = listOf(null, "", "/v/master.m3u8", "/v/master.m3u8?x=1", "/v?TranscodeReasons=", "/v?TranscodeReasons", "/TranscodeReasons=A", "/v?NotTranscodeReasons=A", "/v?TranscodeReasonsNot=A")
        assertEquals(List(none.size) { emptyList<String>() }, none.map { transcodeReasons(it) })
        assertEquals("this device cannot open that kind of file", reasonWords("ContainerNotSupported"))
        assertEquals("this device cannot play its video format", reasonWords("VideoCodecNotSupported"))
        assertEquals("its subtitles have to be drawn into the picture", reasonWords("SubtitleCodecNotSupported"))
        assertEquals("its picture is larger than the limit", reasonWords("VideoResolutionNotSupported"))
        assertEquals("its sound has more channels than this device takes", reasonWords("AudioChannelsNotSupported"))
        assertEquals("it did not play as it is", reasonWords("DirectPlayError"))
        assertEquals("video level not supported", reasonWords("VideoLevelNotSupported"))
        assertEquals("ref frames2 high", reasonWords("RefFrames2High"))
        assertEquals("unknown", reasonWords("unknown"))

        val source = MediaSource("ms1", supportsDirectPlay = true, directStreamUrl = "/o.mkv", transcodingUrl = "/m.m3u8?TranscodeReasons=AudioCodecNotSupported")
        val codecs = DeviceCodecs(setOf("h264"), setOf("aac"))
        assertEquals(emptyList<String>(), planStream("http://x", "7", PlaybackInfo(listOf(source)), TrackChoice(), "dev", codecs)!!.reasons)
        val converted = planStream("http://x", "7", PlaybackInfo(listOf(source.copy(supportsDirectPlay = false))), TrackChoice(), "dev", codecs)!!
        assertEquals(listOf("AudioCodecNotSupported"), converted.reasons)
    }
}
