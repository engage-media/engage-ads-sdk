package com.engage.ads.core

import android.net.Uri
import com.engage.ads.*
import com.engage.ads.network.VastUrlBuilder
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
class ContentTest {
    private val program = ContentMetadata(
        id = "007", title = "A + B", url = "https://example.org/show?a=1&b=2",
        series = "Roads", season = "S1", episode = 0, genre = "Cars", language = "en-US",
        contentRating = "TV-G", lengthSeconds = 1200, liveStream = false, realTime = false, firstBroadcast = true,
        category = "8", categories = listOf("8", "16", " "), categoryTaxonomy = 6,
        keywords = listOf(" auto ", "", "reviews"), channel = ContentSource(id = "ch", name = "Drive"),
        network = ContentSource(domain = "example.org"), producer = ContentSource(name = "Studio"),
        context = 1, productionQuality = 1, idRegistry = "example.org")

    @Test fun emptyAndUnknownFieldsAreOmitted() {
        assertNull(ContentMetadata(categories = listOf(" "), channel = ContentSource(), categoryTaxonomy = 6,
            lengthSeconds = -1, episode = -2, language = "not a language").openRtbContent())
        val result = ContentMetadata(language = "EN", liveStream = true, category = "IAB2").openRtbContent()!!
        assertEquals("en", result.getString("language"))
        assertFalse(result.has("langb"))
        assertEquals(1, result.getInt("livestream"))
        assertEquals("IAB2", result.getJSONArray("cat").getString(0))
    }

    @Test fun sendsPerBreakContentWithSnapshotAndNoCarryover() {
        MockWebServer().use { server ->
            server.start()
            val config = EngageConfiguration(Endpoint.OpenRTB26(server.url("/auction").toString()),
                AppMetadata("app", "App", publisherId = "pub"), DeviceCategory.TV)
            val client = EngageClient(RuntimeEnvironment.getApplication(), config)
            try {
                val categories = program.categories.toMutableList()
                val first = client.createInStreamAd(AdRequest("slot", AdFormat.INSTREAM,
                    content = program.copy(categories = categories))) {}
                categories.clear()
                server.enqueue(MockResponse().setResponseCode(204))
                first.load()
                val body = JSONObject(requireNotNull(server.takeRequest(5, TimeUnit.SECONDS)).body.readUtf8())
                assertEquals("slot", body.getJSONArray("imp").getJSONObject(0).getString("tagid"))
                val app = body.getJSONObject("app")
                assertEquals("pub", app.getJSONObject("publisher").getString("id"))
                val value = app.getJSONObject("content")
                assertEquals("007", value.getString("id"))
                assertEquals("A + B", value.getString("title"))
                assertEquals("Drive", value.getJSONObject("channel").getString("name"))
                assertEquals("example.org", value.getJSONObject("network").getString("domain"))
                assertEquals("Studio", value.getJSONObject("producer").getString("name"))
                assertEquals(1200, value.getInt("len"))
                assertEquals(0, value.get("episode"))
                assertEquals(0, value.get("livestream"))
                assertEquals(0, value.get("realtime"))
                assertEquals(1, value.get("firstbroadcast"))
                assertEquals("en-US", value.getString("langb"))
                assertFalse(value.has("language"))
                assertEquals("auto,reviews", value.getString("keywords"))
                assertEquals("[\"8\",\"16\"]", value.getJSONArray("cat").toString())
                assertEquals(6, value.getInt("cattax"))
                assertFalse(value.has("idRegistry"))
                server.enqueue(MockResponse().setResponseCode(204))
                client.createInStreamAd(AdRequest("slot", AdFormat.INSTREAM)) {}.load()
                val next = JSONObject(requireNotNull(server.takeRequest(5, TimeUnit.SECONDS)).body.readUtf8())
                assertFalse(next.getJSONObject("app").has("content"))
            } finally { client.destroy() }
        }
    }

    @Test fun vastExpandsOnlyRequestedAvailableFieldsOnce() {
        val tag = Endpoint.VastTag("https://example.org/tag?uri=[CONTENTURI]&id=[CONTENTID]&cat=[CONTENTCAT]&keep=1")
        fun build(metadata: ContentMetadata?, format: AdFormat) =
            Uri.parse(VastUrlBuilder().build(tag, PrivacySettings(), content = metadata, format = format))
        val url = build(program, AdFormat.INSTREAM)
        assertEquals(program.url, url.getQueryParameter("uri"))
        assertEquals("example.org 007", url.getQueryParameter("id"))
        assertEquals("8,16", url.getQueryParameter("cat"))
        assertEquals("keep=1", build(null, AdFormat.INSTREAM).query)
        assertEquals("keep=1", build(program.copy(categoryTaxonomy = 7), AdFormat.REWARDED).query)
    }
}
