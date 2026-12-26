package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import kotlinx.serialization.decodeFromString
import org.junit.Test

private const val BASE = "http://tv.local:8096/emby"

class PlaybackTest {
    @Test
    fun `uses the original file when the server allows direct stream`() {
        val source = MediaSource(id = "ms1", supportsDirectStream = true, directStreamUrl = "/videos/7/original.mkv")
        val plan = planStream(BASE, "7", PlaybackInfo(listOf(source), "ps1"))!!
        assertFalse(plan.isTranscode)
        assertEquals("$BASE/videos/7/original.mkv", plan.url)
        assertEquals("DirectStream", plan.playMethod)
    }

    @Test
    fun `builds a static url when the server gives no direct url`() {
        val source = MediaSource(id = "ms1", supportsDirectPlay = true)
        val plan = planStream(BASE, "7", PlaybackInfo(listOf(source), "ps1"))!!
        assertEquals("$BASE/Videos/7/stream?static=true&MediaSourceId=ms1&PlaySessionId=ps1", plan.url)
    }

    @Test
    fun `falls back to the transcode url`() {
        val source = MediaSource(id = "ms1", transcodingUrl = "/videos/7/master.m3u8?x=1")
        val plan = planStream(BASE, "7", PlaybackInfo(listOf(source), "ps1"))!!
        assertTrue(plan.isTranscode)
        assertEquals("$BASE/videos/7/master.m3u8?x=1", plan.url)
    }

    @Test
    fun `a request to convert never gets the original file`() {
        val both = MediaSource(id = "ms1", supportsDirectStream = true, supportsDirectPlay = true, directStreamUrl = "/videos/7/original.m2ts", transcodingUrl = "/videos/7/master.m3u8?x=1", container = "m2ts")
        val offered = planStream(BASE, "7", PlaybackInfo(listOf(both), "ps1"), TrackChoice(convert = true))!!
        assertTrue(offered.isTranscode)
        assertEquals("$BASE/videos/7/master.m3u8?x=1", offered.url)
        assertEquals("m2ts", offered.container)
        assertEquals("$BASE/videos/7/original.m2ts", planStream(BASE, "7", PlaybackInfo(listOf(both), "ps1"))!!.url)

        // The server offered only the original, so the address of a converted stream is built here.
        val only = MediaSource(id = "ms1", supportsDirectPlay = true)
        val video = bitrateFor(0) - 192_000
        val common = "$BASE/Videos/7/master.m3u8?MediaSourceId=ms1&PlaySessionId=ps1&DeviceId=dev&VideoCodec=h264&AudioCodec=aac&SegmentContainer=ts&MaxAudioChannels=6"
        val built = planStream(BASE, "7", PlaybackInfo(listOf(only), "ps1"), TrackChoice(convert = true), "dev")!!
        assertTrue(built.isTranscode)
        assertEquals("$common&VideoBitRate=$video&AudioBitRate=192000", built.url)
        val picked = TrackChoice(audioIndex = 0, subtitleIndex = 0, convert = true, maxHeight = 720)
        assertEquals(
            "$BASE/Videos/7/master.m3u8?MediaSourceId=ms1&PlaySessionId=&DeviceId=&VideoCodec=h264&AudioCodec=aac&SegmentContainer=ts&MaxAudioChannels=6" +
                "&VideoBitRate=${bitrateFor(720) - 192_000}&AudioBitRate=192000&MaxWidth=${picked.maxWidth}&AudioStreamIndex=0&SubtitleStreamIndex=0&SubtitleMethod=Encode",
            planStream(BASE, "7", PlaybackInfo(listOf(only)), picked)!!.url,
        )
        assertNull(planStream(BASE, "7", PlaybackInfo(listOf(MediaSource(id = "ms1"))), TrackChoice(convert = false)))
    }

    @Test
    fun `returns null when nothing is playable`() {
        assertNull(planStream(BASE, "7", PlaybackInfo()))
        assertNull(planStream(BASE, "7", PlaybackInfo(listOf(MediaSource(id = "ms1")))))
    }

    @Test
    fun `keeps only external subtitles in a supported format`() {
        val streams = listOf(
            MediaStream(type = "Subtitle", deliveryMethod = "External", deliveryUrl = "/videos/7/ms1/Subtitles/3/Stream.srt?k=1"),
            MediaStream(type = "Subtitle", deliveryMethod = "Embed"),
            MediaStream(type = "Subtitle", deliveryMethod = "External", deliveryUrl = "/videos/7/ms1/Subtitles/4/Stream.sup"),
            MediaStream(type = "Audio"),
        )
        val source = MediaSource(id = "ms1", supportsDirectStream = true, mediaStreams = streams)
        val plan = planStream(BASE, "7", PlaybackInfo(listOf(source)))!!
        assertEquals(1, plan.subtitles.size)
        assertEquals("application/x-subrip", plan.subtitles.single().mimeType)
        assertEquals("$BASE/videos/7/ms1/Subtitles/3/Stream.srt?k=1", plan.subtitles.single().url)
    }

    @Test
    fun `normalizes server addresses`() {
        assertEquals("http://192.168.1.10:8096/emby", normalizeServerUrl(" 192.168.1.10:8096/ ", ServerKind.EMBY))
        assertEquals("https://media.example.com/emby", normalizeServerUrl("media.example.com", ServerKind.EMBY))
        assertEquals("https://media.example.com:443/emby", normalizeServerUrl("media.example.com:443", ServerKind.EMBY))
        assertEquals("https://media.example.com", normalizeServerUrl("media.example.com/emby/", ServerKind.JELLYFIN))
        assertEquals("http://10.0.0.5:32400", normalizeServerUrl("10.0.0.5:32400", ServerKind.PLEX))
        assertEquals("https://media.example.com/emby", normalizeServerUrl("https://media.example.com/emby", ServerKind.EMBY))
    }

    @Test
    fun `asks a server what it is at the same address for Emby and Jellyfin`() {
        assertEquals("https://media.example.com/System/Info/Public", publicInfoUrl("media.example.com"))
        assertEquals("https://media.example.com/System/Info/Public", publicInfoUrl("media.example.com/emby/"))
        assertEquals("http://192.168.1.10:8096/System/Info/Public", publicInfoUrl(" 192.168.1.10:8096 "))
    }

    @Test
    fun `knows a Plex server by its own answer`() {
        assertEquals("http://10.0.0.5:32400/identity", plexIdentityUrl("10.0.0.5:32400/"))
        assertEquals("https://media.example.com/identity", plexIdentityUrl("media.example.com/emby"))
        assertEquals("abc-1", plexMachineId("<MediaContainer size=\"0\" machineIdentifier=\"abc-1\" version=\"1.40\"/>"))
        assertEquals(null, plexMachineId("<MediaContainer machineIdentifier=\"\"/>"))
        assertEquals(null, plexMachineId("<html>Not found</html>"))
        assertEquals(null, plexMachineId(""))
        val found = PlexAddress("abc-1")
        assertEquals("abc-1", found.machineId)
        assertEquals("This address is a Plex server. It signs in with a Plex account.", found.message)
    }

    @Test
    fun `offers the server at the address when the account can use it, and every server otherwise`() {
        fun server(name: String, id: String) = LinkedServer(name, true, "t", listOf("a"), "1", "Ada", id)
        val den = server("Den", "d1")
        val loft = server("Loft", "l1")
        val unnamed = server("Old", "")
        assertEquals(listOf(loft), serversAt(listOf(den, loft, unnamed), "l1"))
        assertEquals(listOf(den, loft, unnamed), serversAt(listOf(den, loft, unnamed), ""))
        assertEquals(listOf(den, loft), serversAt(listOf(den, loft), "zz"))
        assertEquals(emptyList<LinkedServer>(), serversAt(emptyList(), "d1"))
        assertEquals("", LinkedServer("Den", true, "t", listOf("a"), "1", "Ada").id)
    }

    @Test
    fun `says why Plex did not sign an account in`() {
        val twoStep = "{\"errors\":[{\"code\":1029,\"message\":\"Please enter the verification code\",\"status\":401}]}"
        val wrong = "{\"errors\":[{\"code\":1001,\"message\":\"User could not be authenticated\",\"status\":401}]}"
        assertEquals("This Plex account uses two-step verification. Use a Plex link code to sign in.", plexSignInProblem(401, twoStep, true))
        assertEquals("This Plex account uses two-step verification. Use a Plex link code to sign in.", plexSignInProblem(401, twoStep, false))
        assertEquals("Plex did not accept that sign-in. Check the email and password, or use a Plex link code.", plexSignInProblem(401, wrong, true))
        assertEquals("Plex did not accept that sign-in. For Emby or Jellyfin, give the server address as well.", plexSignInProblem(401, wrong, false))
        assertEquals("Plex answered with error 429.", plexSignInProblem(429, twoStep, true))
        assertEquals("Plex answered with error 400.", plexSignInProblem(400, "", false))
    }

    @Test
    fun `tells a description that names no kind from one that does`() {
        assertEquals(true, saysNothing(null))
        assertEquals(true, saysNothing(PublicInfo()))
        assertEquals(false, saysNothing(PublicInfo(id = "abc")))
        assertEquals(false, saysNothing(PublicInfo(productName = "Jellyfin Server")))
        assertEquals(false, saysNothing(PublicInfo(id = "abc", productName = "Jellyfin Server")))
    }

    @Test
    fun `signs in as the kind of server that answers, whichever of the two was picked`() {
        val jellyfin = PublicInfo(id = "abc", productName = "Jellyfin Server")
        val emby = PublicInfo(id = "abc")
        assertEquals(ServerKind.JELLYFIN, serverKindOf(jellyfin, ServerKind.EMBY))
        assertEquals(ServerKind.JELLYFIN, serverKindOf(jellyfin, ServerKind.JELLYFIN))
        assertEquals(ServerKind.JELLYFIN, serverKindOf(PublicInfo(productName = "JELLYFIN"), ServerKind.EMBY))
        assertEquals(ServerKind.EMBY, serverKindOf(emby, ServerKind.JELLYFIN))
        assertEquals(ServerKind.EMBY, serverKindOf(emby, ServerKind.EMBY))
        // No answer, an empty one, or one from something else leaves the picked kind as it is.
        assertEquals(ServerKind.JELLYFIN, serverKindOf(null, ServerKind.JELLYFIN))
        assertEquals(ServerKind.EMBY, serverKindOf(null, ServerKind.EMBY))
        assertEquals(ServerKind.JELLYFIN, serverKindOf(PublicInfo(), ServerKind.JELLYFIN))
        assertEquals(ServerKind.JELLYFIN, serverKindOf(PublicInfo(id = "abc", productName = "Other"), ServerKind.JELLYFIN))
        assertEquals(ServerKind.EMBY, serverKindOf(PublicInfo(productName = "Other"), ServerKind.EMBY))
    }

    @Test
    fun `decodes PascalCase responses`() {
        val json = """{"Items":[{"Id":"5","Name":"Pilot","Type":"Episode","SeriesName":"Show","IndexNumber":1,
            "ParentIndexNumber":2,"UserData":{"PlaybackPositionTicks":600000000,"Played":false}}],"TotalRecordCount":1}"""
        val item = embyJson.decodeFromString<ItemsPage>(json).items.single()
        assertEquals("Show S2E1", item.title)
        assertEquals(600_000_000L, item.userData?.playbackPositionTicks)
    }
}
