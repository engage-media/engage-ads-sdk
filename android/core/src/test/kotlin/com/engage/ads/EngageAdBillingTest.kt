package com.engage.ads

import android.os.Looper
import android.view.ViewGroup
import android.widget.FrameLayout
import com.engage.ads.render.CreativeRenderer
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger

@RunWith(RobolectricTestRunner::class)
class EngageAdBillingTest {
    @Test fun testModeBypassesBothEndpointsAndNeverCreditsRewardOrBills() {
        auctionFixture().use { fixture ->
            val url = fixture.server.url("/live").toString()
            val verified = AtomicInteger()
            for (endpoint in listOf(Endpoint.OpenRTB26(url), Endpoint.VastTag(url))) {
                val config = EngageConfiguration(endpoint, AppMetadata("app", "Demo"), DeviceCategory.MOBILE)
                assertEquals(false, config.testMode)
                val renderer = CapturingRenderer()
                val events = CopyOnWriteArrayList<AdEvent>()
                val client = EngageClient(RuntimeEnvironment.getApplication(), config.copy(testMode = true))
                client.rendererFactoryForTesting = { creative, _ ->
                    assertTrue(creative.burl == null && creative.winNotice == null)
                    assertTrue(creative.markup.contains("engage-test.mp4") && !creative.markup.contains(url))
                    assertTrue(creative.markup.contains("omid-verification.js"))
                    com.engage.ads.core.validateVastMarkup(creative.markup, rewarded = true)
                    renderer
                }
                val reward = RewardVerification("opaque-test-identifier") { verified.incrementAndGet(); true }
                val ad = client.createRewardedAd(AdRequest("real", AdFormat.REWARDED,
                    rewardVerification = if (endpoint is Endpoint.OpenRTB26) reward else null), events::add)
                ad.load(); awaitState(ad.stateProvider(), AdState.READY)
                ad.display(FrameLayout(RuntimeEnvironment.getApplication()))
                awaitRenderer(renderer)
                renderer.callback!!.apply { displayed(); adCompleted(); rewardEarned(); breakCompleted() }
                awaitState(ad.stateProvider(), AdState.FINISHED)
                assertEquals(listOf(AdEvent.Loaded, AdEvent.Displayed, AdEvent.AdCompleted, AdEvent.BreakCompleted), events)
                client.destroy()
            }
            assertEquals(0, verified.get())
            assertEquals(0, fixture.server.requestCount)
        }
    }

    @Test fun testModeUsesStaticDisplayAndNativeAssets() {
        val ads = com.engage.ads.core.TestAds
        assertTrue(ads.create(bannerRequest()).markup.contains("Test ad"))
        val native = ads.create(AdRequest("slot", AdFormat.NATIVE, native = NativeRequest(supportsVideo = true))).native!!
        assertTrue(native.assets.any { it.videoVast?.contains("engage-test.mp4") == true })
        assertTrue(native.assets.any { it.imageUrl?.endsWith("engage-test.png") == true })
        assertTrue(native.clickUrl == null && native.impressionTrackers.isEmpty())
    }

    @Test fun preloadNeverDispatchesBillingNotice() {
        auctionFixture().use { fixture ->
            val renderer = CapturingRenderer()
            val client = client(fixture, renderer)
            val ad = client.createBannerAd(bannerRequest()) { }

            ad.load()
            awaitState(ad.stateProvider(), AdState.READY)
            Thread.sleep(50)

            assertEquals(0, fixture.burlRequests.get())
            client.destroy()
        }
    }

    @Test fun duplicateDisplayedCallbackBillsAndEmitsDisplayedExactlyOnce() {
        auctionFixture().use { fixture ->
            val renderer = CapturingRenderer()
            val events = CopyOnWriteArrayList<AdEvent>()
            val client = client(fixture, renderer)
            val ad = client.createBannerAd(bannerRequest(), events::add)
            ad.load(); awaitState(ad.stateProvider(), AdState.READY)
            ad.display(FrameLayout(RuntimeEnvironment.getApplication()))
            awaitRenderer(renderer)

            renderer.callback!!.displayed()
            renderer.callback!!.displayed()
            awaitCondition { fixture.burlRequests.get() == 1 }
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(50)

            assertEquals(1, fixture.burlRequests.get())
            assertEquals(1, events.count { it == AdEvent.Displayed })
            client.destroy()
        }
    }

    @Test fun staleDisplayedCallbackAfterDestroyCannotBill() {
        auctionFixture().use { fixture ->
            val renderer = CapturingRenderer()
            val client = client(fixture, renderer)
            val ad = client.createBannerAd(bannerRequest()) { }
            ad.load(); awaitState(ad.stateProvider(), AdState.READY)
            ad.display(FrameLayout(RuntimeEnvironment.getApplication()))
            awaitRenderer(renderer)

            ad.destroy()
            shadowOf(Looper.getMainLooper()).idle()
            renderer.callback!!.displayed()
            Thread.sleep(75)

            assertEquals(0, fixture.burlRequests.get())
            client.destroy()
        }
    }

    @Test fun failedBillingNotificationIsAttemptedOnceAndDiagnosedOnce() {
        val diagnostics = CopyOnWriteArrayList<DiagnosticEvent>()
        auctionFixture(burlStatus = 500).use { fixture ->
            val renderer = CapturingRenderer()
            val client = client(fixture, renderer, DiagnosticListener(diagnostics::add))
            val ad = client.createBannerAd(bannerRequest()) { }
            ad.load(); awaitState(ad.stateProvider(), AdState.READY)
            ad.display(FrameLayout(RuntimeEnvironment.getApplication()))
            awaitRenderer(renderer)

            renderer.callback!!.displayed()
            renderer.callback!!.displayed()
            awaitCondition { diagnostics.count { it.code == "notification_failed" } == 1 }
            Thread.sleep(75)

            assertEquals(1, fixture.burlRequests.get())
            assertEquals(1, diagnostics.count { it.code == "notification_failed" })
            client.destroy()
        }
    }

    @Test fun rewardedCompletionAndRewardRequireDisplayAndIgnoreDuplicates() {
        val vast = """<VAST version="4.2"><Ad id="one"><InLine><AdSystem>fixture</AdSystem><AdTitle>fixture</AdTitle><Impression>https://track.example/imp</Impression><Creatives/></InLine></Ad></VAST>"""
        auctionFixture(markup = vast).use { fixture ->
            val renderer = CapturingRenderer()
            val events = CopyOnWriteArrayList<AdEvent>()
            val client = client(fixture, renderer)
            val request = AdRequest("reward", AdFormat.REWARDED, AdSize(640, 360), video = VideoConstraints())
            val ad = client.createRewardedAd(request, events::add)
            ad.load(); awaitState(ad.stateProvider(), AdState.READY)
            ad.display(FrameLayout(RuntimeEnvironment.getApplication()))
            awaitRenderer(renderer)

            renderer.callback!!.adCompleted()
            renderer.callback!!.rewardEarned()
            shadowOf(Looper.getMainLooper()).idle()
            assertTrue(events.none { it == AdEvent.AdCompleted || it == AdEvent.RewardEarned })

            renderer.callback!!.displayed()
            renderer.callback!!.rewardEarned()
            shadowOf(Looper.getMainLooper()).idle()
            assertTrue(events.none { it == AdEvent.RewardEarned })
            renderer.callback!!.adCompleted()
            renderer.callback!!.adCompleted()
            renderer.callback!!.rewardEarned()
            renderer.callback!!.rewardEarned()
            shadowOf(Looper.getMainLooper()).idle()

            assertEquals(1, events.count { it == AdEvent.AdCompleted })
            assertEquals(1, events.count { it == AdEvent.RewardEarned })
            client.destroy()
        }
    }

    @Test fun staleRewardAfterRendererFailureIsIgnored() {
        val vast = """<VAST version="4.2"><Ad id="one"><InLine><AdSystem>fixture</AdSystem><AdTitle>fixture</AdTitle><Impression>https://track.example/imp</Impression><Creatives/></InLine></Ad></VAST>"""
        auctionFixture(markup = vast).use { fixture ->
            val renderer = CapturingRenderer()
            val events = CopyOnWriteArrayList<AdEvent>()
            val client = client(fixture, renderer)
            val ad = client.createRewardedAd(
                AdRequest("reward", AdFormat.REWARDED, AdSize(640, 360), video = VideoConstraints()),
                events::add,
            )
            ad.load(); awaitState(ad.stateProvider(), AdState.READY)
            ad.display(FrameLayout(RuntimeEnvironment.getApplication()))
            awaitRenderer(renderer)

            renderer.callback!!.displayed()
            renderer.callback!!.adCompleted()
            renderer.callback!!.failed(EngageError(EngageError.Code.RENDER, "fixture failure"))
            shadowOf(Looper.getMainLooper()).idle()
            renderer.callback!!.rewardEarned()
            shadowOf(Looper.getMainLooper()).idle()

            assertEquals(AdState.FAILED, ad.state)
            assertEquals(0, events.count { it == AdEvent.RewardEarned })
            client.destroy()
        }
    }

    private fun client(fixture: AuctionFixture, renderer: CapturingRenderer, diagnostics: DiagnosticListener = DiagnosticListener.NONE): EngageClient =
        EngageClient(
            RuntimeEnvironment.getApplication(),
            EngageConfiguration(
                Endpoint.OpenRTB26(fixture.server.url("/auction").toString()),
                AppMetadata("com.example.billing", "Billing test"),
                diagnostics = diagnostics,
            ),
        ).also { it.rendererFactoryForTesting = { _, _ -> renderer } }

    private fun bannerRequest() = AdRequest("banner", AdFormat.BANNER, AdSize(320, 50))

    private fun auctionFixture(burlStatus: Int = 200, markup: String = "<div>fixture</div>"): AuctionFixture {
        val server = MockWebServer()
        server.start()
        val burlRequests = AtomicInteger()
        val burl = server.url("/burl").toString()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                if (request.path == "/burl") {
                    burlRequests.incrementAndGet()
                    return MockResponse().setResponseCode(burlStatus)
                }
                if (request.method != "POST") return MockResponse().setResponseCode(404)
                val bidRequest = JSONObject(request.body.readUtf8())
                val impId = bidRequest.getJSONArray("imp").getJSONObject(0).getString("id")
                val bid = JSONObject()
                    .put("id", "bid")
                    .put("impid", impId)
                    .put("price", 1.0)
                    .put("adm", markup)
                    .put("burl", burl)
                val response = JSONObject()
                    .put("id", bidRequest.getString("id"))
                    .put("seatbid", JSONArray().put(JSONObject().put("bid", JSONArray().put(bid))))
                return MockResponse().setResponseCode(200).setHeader("content-type", "application/json").setBody(response.toString())
            }
        }
        return AuctionFixture(server, burlRequests)
    }

    private fun awaitRenderer(renderer: CapturingRenderer) = awaitCondition { renderer.callback != null }

    private fun awaitState(state: () -> AdState, expected: AdState) = awaitCondition { state() == expected }

    private fun awaitCondition(condition: () -> Boolean) {
        val deadline = System.currentTimeMillis() + 2_000
        while (System.currentTimeMillis() < deadline && !condition()) {
            Thread.sleep(5)
            shadowOf(Looper.getMainLooper()).idle()
        }
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue("condition was not met before timeout", condition())
    }

    private fun BannerAd.stateProvider(): () -> AdState = { state }
    private fun RewardedAd.stateProvider(): () -> AdState = { state }

    private class AuctionFixture(val server: MockWebServer, val burlRequests: AtomicInteger) : AutoCloseable {
        override fun close() = server.close()
    }

    private class CapturingRenderer : CreativeRenderer {
        @Volatile var callback: CreativeRenderer.Callback? = null
        override fun display(creative: LoadedCreative, request: AdRequest, container: ViewGroup, callback: CreativeRenderer.Callback) {
            this.callback = callback
        }
        override fun destroy() = Unit
    }

    @Test fun billingSurvivesImmediateClientDestroy() {
        auctionFixture().use { fixture ->
            val renderer = CapturingRenderer()
            val client = client(fixture, renderer)
            val ad = client.createBannerAd(bannerRequest()) {}
            ad.load(); awaitState(ad.stateProvider(), AdState.READY)
            ad.display(FrameLayout(RuntimeEnvironment.getApplication()))
            awaitRenderer(renderer)
            renderer.callback!!.displayed()
            client.destroy()
            awaitCondition { fixture.burlRequests.get() == 1 }
        }
    }

    @Test fun serverDecisionIsRequiredOnceBeforeRewardAndBreak() {
        for (approved in listOf(true, false)) {
            auctionFixture(markup = "<VAST><Ad/></VAST>").use { fixture ->
                val renderer = CapturingRenderer()
                val client = client(fixture, renderer)
                val events = CopyOnWriteArrayList<AdEvent>()
                val calls = AtomicInteger()
                val id = "opportunity_12345678"
                val request = AdRequest("reward", AdFormat.REWARDED, rewardVerification = RewardVerification(id) {
                    calls.incrementAndGet()
                    it == id && approved
                })
                val ad = client.createRewardedAd(request, events::add)
                ad.load(); awaitState(ad.stateProvider(), AdState.READY)
                ad.display(FrameLayout(RuntimeEnvironment.getApplication()))
                awaitRenderer(renderer)
                renderer.callback!!.apply {
                    displayed(); adCompleted(); rewardEarned(); rewardEarned()
                    assertEquals(0, calls.get())
                    breakCompleted(); breakCompleted()
                }
                awaitState(ad.stateProvider(), if (approved) AdState.FINISHED else AdState.FAILED)
                assertEquals(1, calls.get())
                assertEquals(if (approved) 1 else 0, events.count { it == AdEvent.RewardEarned })
                if (approved) assertEquals(listOf(AdEvent.RewardEarned, AdEvent.BreakCompleted), events.takeLast(2))
                else assertTrue(events.last() is AdEvent.Error)
                client.destroy()
            }
        }
    }

    @Test fun teardownFromCompletionListenerCancelsVerificationBeforeItStarts() {
        auctionFixture(markup = "<VAST><Ad/></VAST>").use { fixture ->
            val renderer = CapturingRenderer()
            val client = client(fixture, renderer)
            val events = CopyOnWriteArrayList<AdEvent>()
            val calls = AtomicInteger()
            val request = AdRequest("reward", AdFormat.REWARDED,
                rewardVerification = RewardVerification("opportunity_12345678") { calls.incrementAndGet(); true })
            val ad = client.createRewardedAd(request) { event ->
                events += event
                if (event == AdEvent.AdCompleted) client.destroy()
            }
            ad.load(); awaitState(ad.stateProvider(), AdState.READY)
            ad.display(FrameLayout(RuntimeEnvironment.getApplication()))
            awaitRenderer(renderer)
            renderer.callback!!.apply { displayed(); adCompleted(); rewardEarned(); breakCompleted() }
            awaitState(ad.stateProvider(), AdState.DESTROYED)
            assertEquals(0, calls.get())
            assertTrue(AdEvent.RewardEarned !in events)
        }
    }
}
