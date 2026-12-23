package com.engage.ads.core

import android.provider.Settings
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
import org.robolectric.Shadows.shadowOf
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
class FireTvTest {
    private val context = RuntimeEnvironment.getApplication()
    private val resolver = context.contentResolver
    private val host = PrivacySettings(limitAdTracking = false, advertisingId = "publisher-id", consentString = "consent")
    private val request = AdRequest("break", AdFormat.INSTREAM)

    @Test fun missingOptOutOrStaleIdFailsClosed() {
        assertTrue(context.fireTvPrivacy(host).limitAdTracking == true)
        Settings.Secure.putInt(resolver, "limit_ad_tracking", 0)
        Settings.Secure.putString(resolver, "advertising_id", "replacement")
        val restricted = context.fireTvPrivacy(host)
        assertNull(restricted.advertisingId)
        assertEquals("consent", restricted.consentString)
        val tag = Endpoint.VastTag("https://ads.example/vast?IFA=stale&rdid=old&lmt=[LIMITADTRACKING]&slot=a",
            mapOf("adid" to "literal", "other" to "[IFA]"))
        assertEquals("https://ads.example/vast?lmt=1&slot=a", VastUrlBuilder().build(tag, restricted))
    }

    @Test fun neverAddsIdentityOrOverridesPublisherRestrictions() {
        Settings.Secure.putInt(resolver, "limit_ad_tracking", 0)
        Settings.Secure.putString(resolver, "advertising_id", host.advertisingId)
        assertNull(context.fireTvPrivacy(PrivacySettings()).advertisingId)
        assertNull(context.fireTvPrivacy(host.copy(limitAdTracking = true)).advertisingId)
        assertNull(context.fireTvPrivacy(host.copy(childDirected = true)).advertisingId)
        assertEquals(host, context.fireTvPrivacy(host))
    }

    @Test fun fireTvRechecksOptOutForEachLoadAndAdvertisesImaOmid() {
        shadowOf(context.packageManager).setSystemFeature("amazon.hardware.fire_tv", true)
        Settings.Secure.putString(resolver, "advertising_id", host.advertisingId)
        MockWebServer().use { server ->
            server.start()
            val client = EngageClient(context, EngageConfiguration(Endpoint.OpenRTB26(server.url("/auction").toString()),
                AppMetadata("com.example.tv", "TV")))
            try {
                client.updatePrivacy(host)
                for (limit in listOf(0, 1)) {
                    Settings.Secure.putInt(resolver, "limit_ad_tracking", limit)
                    server.enqueue(MockResponse().setResponseCode(204))
                    client.createInStreamAd(request) {}.load()
                    val body = JSONObject(requireNotNull(server.takeRequest(5, TimeUnit.SECONDS)).body.readUtf8())
                    val device = body.getJSONObject("device")
                    assertEquals(3, device.getInt("devicetype"))
                    assertEquals(limit, device.getInt("lmt"))
                    assertEquals(limit == 0, device.has("ifa"))
                    assertEquals("[7]", body.getJSONArray("imp").getJSONObject(0).getJSONObject("video").getJSONArray("api").toString())
                }
            } finally { client.destroy() }
        }
    }

    @Test fun categoryOverrideDoesNotDisableFireTvPrivacy() {
        shadowOf(context.packageManager).setSystemFeature("amazon.hardware.fire_tv", true)
        Settings.Secure.putInt(resolver, "limit_ad_tracking", 1)
        MockWebServer().use { server ->
            server.start()
            val client = EngageClient(context, EngageConfiguration(Endpoint.OpenRTB26(server.url("/auction").toString()),
                AppMetadata("com.example.tv", "TV"), DeviceCategory.MOBILE))
            try {
                client.updatePrivacy(host)
                server.enqueue(MockResponse().setResponseCode(204))
                client.createInStreamAd(request) {}.load()
                val body = JSONObject(requireNotNull(server.takeRequest(5, TimeUnit.SECONDS)).body.readUtf8())
                val device = body.getJSONObject("device")
                assertEquals(4, device.getInt("devicetype"))
                assertEquals(1, device.getInt("lmt"))
                assertFalse(device.has("ifa"))
            } finally { client.destroy() }
        }
    }

    @Test fun preservesVerificationAndAcceptsOnlySupportedVideoApis() {
        val parser = OpenRtbResponseParser(DiagnosticListener.NONE)
        val xml = "<VAST><Ad><InLine><AdVerifications/></InLine></Ad></VAST>"
        fun parse(api: String) = parser.parse(
            """{"id":"r","seatbid":[{"bid":[{"id":"b","impid":"i","price":1,"adm":"$xml"$api}]}]}""",
            "r", "i", request)
        assertEquals(xml, (parse("") as AuctionResult.Ready).creative.markup)
        for (api in listOf(",\"api\":7", ",\"apis\":[7]")) {
            assertEquals(xml, (parse(api) as AuctionResult.Ready).creative.markup)
        }
        assertEquals(EngageError.Code.UNSUPPORTED_CREATIVE, assertThrows(EngageError::class.java) {
            parse(""","apis":[7,999]""")
        }.code)
    }
}
