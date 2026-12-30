package com.engage.ads

import android.os.Build
import com.engage.ads.core.TestAds
import com.engage.ads.network.platformTls
import com.engage.ads.render.video.mediaItem
import com.google.ads.interactivemedia.v3.api.player.AdMediaInfo
import okhttp3.OkHttpClient
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.security.MessageDigest

@RunWith(RobolectricTestRunner::class)
class LegacyCompatibilityTest {
    @Test fun legacySuiteRunsOnAndroid51AndOnlyRedirectsTheSdkSample() {
        assertEquals(22, Build.VERSION.SDK_INT)
        fun media(url: String) = AdMediaInfo(url).mediaItem().localConfiguration!!.uri.toString()
        assertEquals("asset:///engage/engage-test.mp4", media(TestAds.videoUrl))
        for (url in listOf("https://ads.example/engage-test.mp4", "https://ads.example/ad.m3u8?x=1")) {
            assertEquals(url, media(url))
        }
    }

    @Test fun sdkTrustIncludesIsrgRootX1AndKeepsHostnameChecks() {
        val sdk = OkHttpClient.Builder().platformTls().build()
        assertSame(OkHttpClient().hostnameVerifier, sdk.hostnameVerifier)
        val expected = "96bcec06264976f37460779acf28c5a7cfe8a3c0aae11a8ffcee05c0bddf08c6"
        assertTrue(sdk.x509TrustManager!!.acceptedIssuers.any { issuer ->
            MessageDigest.getInstance("SHA-256").digest(issuer.encoded).joinToString("") { "%02x".format(it) } == expected
        })
    }
}
