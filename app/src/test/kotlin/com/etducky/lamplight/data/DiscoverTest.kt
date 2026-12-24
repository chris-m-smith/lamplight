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

    @Test
    fun `a title's page can put it on the watchlist and take it off`() {
        assertEquals("Add to watchlist", watchlistLabel(false))
        assertEquals("Remove from watchlist", watchlistLabel(true))
        assertEquals(false, SeerrTitle().onUserWatchlist)
        assertEquals("The requests server did not change your watchlist. It said: Not allowed.", watchlistProblem(403, "  Not allowed. "))
        val notKept = "This requests server does not take watchlist changes (error 404). Its watchlist may be kept by your media server account."
        assertEquals(notKept, watchlistProblem(404, null))
        assertEquals(notKept.replace("404", "405"), watchlistProblem(405, "   "))
        assertEquals("The requests server did not change your watchlist (error 403).", watchlistProblem(403, null))
        assertEquals("The requests server did not change your watchlist (error 406).", watchlistProblem(406, ""))
        assertEquals("The requests server did not change your watchlist (error 500).", watchlistProblem(500, null))
        // A title already on the list, or already off it, is as asked.
        assertEquals(listOf(true, true, true, true, false, false, false, false), listOf(200, 201, 299, 409, 199, 300, 404, 500).map { watchlistSettled(true, it) })
        assertEquals(listOf(true, true, true, false, false, false, false), listOf(200, 204, 404, 409, 199, 300, 400).map { watchlistSettled(false, it) })
        // An account linked to Plex is told its Plex watchlist is what the server shows.
        assertEquals("", watchlistNote(true, SeerrMe(7)))
        assertEquals("", watchlistNote(true, SeerrMe(7, plexUsername = "  ")))
        assertEquals(PLEX_WATCHLIST_NOTE, watchlistNote(true, SeerrMe(7, plexId = 12)))
        assertEquals(PLEX_WATCHLIST_NOTE, watchlistNote(true, SeerrMe(7, plexUsername = "ann")))
        assertEquals("", watchlistNote(false, SeerrMe(7, plexId = 12, plexUsername = "ann")))
        assertTrue(PLEX_WATCHLIST_NOTE.startsWith("Saved. Your account on the requests server is linked to Plex"))
    }

    @Test
    fun `the person's own requests are a filter with a list of their own`() {
        val mine = DiscoverFilter(mine = true)
        assertTrue(mine.isActive)
        assertTrue(mine.plainList)
        assertEquals("/request", discoverPath(mine))
        assertEquals("/request", discoverPath(mine.copy(mediaType = "tv")))
        assertEquals(mapOf("take" to "20", "skip" to "0", "sort" to "added", "requestedBy" to "7"), discoverParameters(mine, 1, "US", me = 7))
        assertEquals(mapOf("take" to "20", "skip" to "40", "sort" to "added", "requestedBy" to "7"), discoverParameters(mine, 3, "US", "2026-12-19", 7))
        assertEquals(20, LISTED_PAGE)
        // Turning it on keeps the kind and "on my server", and replaces the watchlist, any order, genre and service.
        val narrowed = DiscoverFilter("tv", true, SeerrNamed(35, "Comedy"), SeerrNamed(8, "Stream"), watchlist = true, sort = DiscoverSort.RATING)
        assertEquals(DiscoverFilter(mediaType = "tv", onServer = true, mine = true), narrowed.toggleMine())
        assertEquals(DiscoverFilter(mediaType = "tv", onServer = true), narrowed.toggleMine().toggleMine())
        assertEquals(DiscoverFilter(watchlist = true), mine.toggleWatchlist())
        // Changing kind keeps it on, with its order.
        assertEquals(DiscoverFilter(mediaType = "movie", mine = true), mine.toggleKind("movie"))
        assertEquals(DiscoverFilter(mediaType = "tv", sort = DiscoverSort.RATING), DiscoverFilter(sort = DiscoverSort.RATING, genre = SeerrNamed(1, "x")).toggleKind("tv"))
    }

    @Test
    fun `a discover grid can be put in an order`() {
        val plain = DiscoverFilter()
        assertEquals(listOf(false, false), listOf(plain.isActive, plain.plainList))
        assertEquals(listOf("Popular", "Recently added", "Release date", "Rating"), DiscoverSort.entries.map { it.label })
        // Any order but the usual one shows a grid, of movies unless series is chosen.
        val released = plain.sortedBy(DiscoverSort.RELEASED)
        assertTrue(released.isActive)
        assertEquals(false, released.plainList)
        assertEquals("/discover/movies", discoverPath(released))
        assertEquals("/discover/tv", discoverPath(released.copy(mediaType = "tv")))
        assertEquals("/discover/trending", discoverPath(plain.sortedBy(DiscoverSort.POPULAR)))
        assertEquals(
            mapOf("page" to "2", "sortBy" to "primary_release_date.desc", "primaryReleaseDateLte" to "2026-12-19"),
            discoverParameters(released, 2, "US", "2026-12-19"),
        )
        assertEquals(
            mapOf("page" to "1", "sortBy" to "first_air_date.desc", "firstAirDateLte" to "2026-12-19"),
            discoverParameters(released.copy(mediaType = "tv"), 1, "US", "2026-12-19"),
        )
        val rated = DiscoverFilter(genre = SeerrNamed(35, "Comedy")).sortedBy(DiscoverSort.RATING)
        assertEquals(mapOf("page" to "1", "genre" to "35", "sortBy" to "vote_average.desc", "voteCountGte" to "200"), discoverParameters(rated, 1, "US", "2026-12-19"))
        assertEquals(mapOf("page" to "1"), discoverParameters(DiscoverFilter(mediaType = "tv"), 1, "US", "2026-12-19"))
        assertEquals(mapOf("page" to "4"), discoverParameters(DiscoverFilter(watchlist = true), 4, "US", "2026-12-19", 7))
        // An order replaces the watchlist and the person's own requests, and keeps genre and service.
        val busy = DiscoverFilter("tv", true, SeerrNamed(35, "Comedy"), SeerrNamed(8, "Stream"), watchlist = true, mine = true)
        assertEquals(busy.copy(watchlist = false, mine = false, sort = DiscoverSort.RATING), busy.sortedBy(DiscoverSort.RATING))
    }

    @Test
    fun `recently added is an order with a list of its own`() {
        val busy = DiscoverFilter("tv", true, SeerrNamed(35, "Comedy"), SeerrNamed(8, "Stream"), watchlist = true, mine = true)
        val added = busy.sortedBy(DiscoverSort.ADDED)
        assertEquals(DiscoverFilter(mediaType = "tv", onServer = true, sort = DiscoverSort.ADDED), added)
        assertEquals(listOf(true, true), listOf(added.isActive, added.plainList))
        assertEquals(true, DiscoverFilter(watchlist = true).plainList)
        assertEquals("/media", discoverPath(added))
        assertEquals(mapOf("take" to "20", "skip" to "20", "filter" to "allavailable", "sort" to "mediaAdded"), discoverParameters(added, 2, "US", "2026-12-19", 7))
        // The watchlist and the person's own requests come before an order when both are somehow set.
        assertEquals("/discover/watchlist", discoverPath(added.copy(watchlist = true, mine = true)))
        assertEquals("/request", discoverPath(added.copy(mine = true)))
        assertEquals("requestedBy", discoverParameters(added.copy(mine = true), 1, "US").keys.last())
    }

    @Test
    fun `a plain list names each title once, whether it holds requests or library entries`() {
        val requests = SeerrListed(
            SeerrPageInfo(pages = 3, page = 1),
            listOf(
                SeerrListedEntry(media = SeerrListedEntry(603, "movie")),
                SeerrListedEntry(media = SeerrListedEntry(1399, "tv")),
                SeerrListedEntry(media = SeerrListedEntry(603, "movie")),
                SeerrListedEntry(media = SeerrListedEntry(0, "movie")),
                SeerrListedEntry(media = SeerrListedEntry(5, "person")),
                SeerrListedEntry(tmdbId = 9, mediaType = "movie", media = SeerrListedEntry(10, "tv")),
            ),
        )
        assertEquals(listOf("movie" to 603, "tv" to 1399, "tv" to 10), listedTitles(requests))
        val library = SeerrListed(results = listOf(SeerrListedEntry(1, "movie"), SeerrListedEntry(2, "tv"), SeerrListedEntry(1, "tv"), SeerrListedEntry(-1, "tv"), SeerrListedEntry()))
        assertEquals(listOf("movie" to 1, "tv" to 2, "tv" to 1), listedTitles(library))
        assertEquals(emptyList<Pair<String, Int>>(), listedTitles(SeerrListed()))
    }
}
