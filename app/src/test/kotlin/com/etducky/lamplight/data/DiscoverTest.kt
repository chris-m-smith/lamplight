package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DiscoverTest {
    private val available = SeerrTitle(
        id = 603, mediaType = "movie", title = "The Long Orbit", releaseDate = "1997-05-02",
        posterPath = "/p.jpg", mediaInfo = SeerrMediaInfo(status = 5, jellyfinMediaId = "8812"),
    )

    @Test
    fun `a title becomes a card that opens its request page`() {
        val item = available.toItem()
        assertEquals("movie/603", item.id)
        assertEquals("Movie", item.type)
        assertEquals(1997, item.productionYear)
        assertEquals("https://image.tmdb.org/t/p/w342/p.jpg", item.remoteArt?.poster)
        assertEquals(RequestState.AVAILABLE, item.request?.state)
        assertEquals("8812", item.request?.libraryId)
    }

    @Test
    fun `on my server keeps only titles that are available`() {
        val requested = available.copy(id = 7, mediaInfo = SeerrMediaInfo(status = 2))
        val titles = listOf(available, requested, available.copy(id = 9, mediaInfo = null))
        assertEquals(listOf("movie/603"), matching(titles, DiscoverFilter(onServer = true)).map { it.id })
        assertEquals(3, matching(titles, DiscoverFilter()).size)
    }

    @Test
    fun `filters choose the list and its parameters`() {
        assertEquals("/discover/trending", discoverPath(DiscoverFilter(onServer = true)))
        assertEquals("/discover/tv", discoverPath(DiscoverFilter(mediaType = "tv")))
        val netflixComedy = DiscoverFilter(genre = SeerrNamed(35, "Comedy"), service = SeerrNamed(8, "Netflix"))
        assertEquals("/discover/movies", discoverPath(netflixComedy))
        assertEquals(mapOf("page" to "2", "genre" to "35", "watchProviders" to "8", "watchRegion" to "US"), discoverParameters(netflixComedy, 2, "US"))
        assertEquals(DiscoverFilter(onServer = true), netflixComedy.copy(mediaType = "movie", onServer = true).toggleKind("movie"))
    }

    @Test
    fun `a library item is matched by kind, name and year`() {
        val wanted = Item(id = "tv/1", name = "Ben & Holly's Little Kingdom", type = "Series", productionYear = 2009)
        assertEquals(true, sameTitle(Item(name = "Ben and Holly's Little Kingdom", type = "Series", productionYear = 2009), wanted))
        assertEquals(true, sameTitle(Item(name = "Ben & Holly's Little Kingdom", type = "Series", productionYear = 2010), wanted))
        assertEquals(false, sameTitle(Item(name = "Landline", type = "Movie", productionYear = 2017), wanted))
        assertEquals(false, sameTitle(Item(name = "Ben & Holly's Little Kingdom", type = "Series", productionYear = 2020), wanted))
    }

    @Test
    fun `the menu keeps its saved order and moves one step at a time`() {
        val keys = listOf("search", "library/1", "library/2", "discover")
        assertEquals(listOf("discover", "search", "library/1", "library/2"), arrangeMenu(keys, listOf("discover", "search")))
        assertEquals(keys, arrangeMenu(keys, emptyList()))
        assertEquals(listOf("search", "library/1", "discover", "library/2"), moveMenuEntry(keys, "discover", -1))
        assertEquals(keys, moveMenuEntry(keys, "discover", 1))
        assertEquals(keys, moveMenuEntry(keys, "missing", 1))
    }

    @Test
    fun `status numbers map to three states`() {
        assertEquals(RequestState.REQUESTED, available.copy(mediaInfo = SeerrMediaInfo(status = 3)).state())
        assertEquals(RequestState.AVAILABLE, available.copy(mediaInfo = SeerrMediaInfo(status = 4)).state())
        assertEquals(RequestState.NOT_REQUESTED, available.copy(mediaInfo = SeerrMediaInfo(status = 1)).state())
        assertEquals(RequestState.NOT_REQUESTED, available.copy(mediaInfo = null).state())
    }

    @Test
    fun `the session cookie is picked out of the sign-in answer`() {
        val headers = listOf("other=1; Path=/", "connect.sid=s%3Aabc.def; Path=/; HttpOnly")
        assertEquals("connect.sid=s%3Aabc.def", sessionCookie(headers))
        assertNull(sessionCookie(listOf("other=1")))
    }

    @Test
    fun `the requests server's settings decide how to sign in`() {
        val localOnly = SeerrSettings(localLogin = true, mediaServerLogin = false)
        val both = SeerrSettings(localLogin = true, mediaServerLogin = true)
        val mediaOnly = SeerrSettings(localLogin = false, mediaServerLogin = true)
        assertEquals(true, usesLocalLogin(localOnly, "chris"))
        assertEquals(true, usesLocalLogin(both, "chris@example.com"))
        assertEquals(false, usesLocalLogin(both, "chris"))
        assertEquals(false, usesLocalLogin(mediaOnly, "chris@example.com"))
        assertEquals(true, SeerrSettings(series4kEnabled = true).takes4k("tv"))
        assertEquals(false, SeerrSettings(series4kEnabled = true).takes4k("movie"))
    }

    @Test
    fun `versions are named by picture width and picked by id`() {
        val uhd = MediaSource(id = "a", name = "Remux", mediaStreams = listOf(MediaStream(type = "Video", width = 3840)))
        val hd = MediaSource(id = "b", supportsDirectStream = true, mediaStreams = listOf(MediaStream(type = "Video", width = 1920)))
        assertEquals("4K  Remux", uhd.label)
        assertEquals("1080p", hd.label)
        assertEquals("Version", MediaSource(id = "c").label)
        val plan = planStream("http://x/emby", "7", PlaybackInfo(listOf(uhd.copy(supportsDirectStream = true), hd)), TrackChoice(version = "b"))!!
        assertEquals("b", plan.mediaSourceId)
    }

    @Test
    fun `the watchlist is a filter with a list of its own`() {
        val on = DiscoverFilter(watchlist = true)
        assertTrue(on.isActive)
        assertEquals("/discover/watchlist", discoverPath(on))
        assertEquals("/discover/watchlist", discoverPath(on.copy(mediaType = "tv")))
        // Turning it on keeps the kind and "on my server", and drops genre and service.
        val narrowed = DiscoverFilter(mediaType = "tv", onServer = true, genre = SeerrNamed(35, "Comedy"), service = SeerrNamed(8, "Stream"))
        assertEquals(DiscoverFilter(mediaType = "tv", onServer = true, watchlist = true), narrowed.toggleWatchlist())
        assertEquals(DiscoverFilter(mediaType = "tv", onServer = true), narrowed.toggleWatchlist().toggleWatchlist())
        // Changing kind keeps the watchlist on.
        assertEquals(DiscoverFilter(mediaType = "movie", watchlist = true), on.toggleKind("movie"))
        assertEquals(on, on.toggleKind("movie").toggleKind("movie"))
    }

    @Test
    fun `a mixed list is narrowed to the kind that was chosen`() {
        val mixed = listOf(
            SeerrTitle(id = 1, mediaType = "movie", title = "Film"),
            SeerrTitle(id = 2, mediaType = "tv", name = "Show", mediaInfo = SeerrMediaInfo(status = 5)),
            SeerrTitle(id = 3, mediaType = "movie", title = "Owned", mediaInfo = SeerrMediaInfo(status = 5)),
        )
        assertEquals(listOf("movie/1", "tv/2", "movie/3"), matching(mixed, DiscoverFilter(watchlist = true)).map { it.id })
        assertEquals(listOf("movie/1", "movie/3"), matching(mixed, DiscoverFilter(mediaType = "movie", watchlist = true)).map { it.id })
        assertEquals(listOf("tv/2"), matching(mixed, DiscoverFilter(mediaType = "tv", watchlist = true)).map { it.id })
        assertEquals(listOf("movie/3"), matching(mixed, DiscoverFilter(mediaType = "movie", onServer = true, watchlist = true)).map { it.id })
    }
}
