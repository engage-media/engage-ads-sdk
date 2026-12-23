package com.engage.ads.core

import android.content.pm.PackageManager
import android.net.Uri
import com.engage.ads.*
import com.engage.ads.network.VastUrlBuilder
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
class DeviceDetectionTest {
    private val context = RuntimeEnvironment.getApplication()
    private val config = EngageConfiguration(Endpoint.OpenRTB26("https://ads.example/bid"), AppMetadata("example", "App"))

    private fun checkType(expected: DeviceCategory, code: Int, settings: EngageConfiguration = config) {
        val client = EngageClient(context, settings)
        try {
            val resolved = client.configuration
            assertEquals(expected, resolved.deviceCategory)
            val privacy = PrivacySettings()
            val format = if (expected == DeviceCategory.TV) AdFormat.INSTREAM else AdFormat.REWARDED
            val wire = OpenRtbRequestBuilder(resolved, "agent").build(AdRequest("slot", format), privacy)
            assertEquals(code, JSONObject(wire.body).getJSONObject("device").getInt("devicetype"))
            val tag = Endpoint.VastTag("https://ads.example/tag?type=[DEVICETYPE]")
            assertEquals(code.toString(), Uri.parse(VastUrlBuilder().build(tag, privacy, resolved)).getQueryParameter("type"))
            if (expected == DeviceCategory.TV) {
                assertThrows(EngageError::class.java) { client.createRewardedAd(AdRequest("reward", AdFormat.REWARDED)) {} }
            }
        } finally {
            client.destroy()
        }
    }

    @Test @Config(qualifiers = "sw599dp-land")
    fun phoneAndExplicitOverrides() {
        checkType(DeviceCategory.MOBILE, 4)
        checkType(DeviceCategory.TABLET, 5, config.copy(deviceCategory = DeviceCategory.TABLET))
        checkType(DeviceCategory.TV, 3, config.copy(deviceCategory = DeviceCategory.TV))
    }

    @Test @Config(qualifiers = "sw600dp")
    fun tabletAndPhoneOverride() {
        checkType(DeviceCategory.TABLET, 5)
        checkType(DeviceCategory.MOBILE, 4, config.copy(deviceCategory = DeviceCategory.MOBILE))
    }

    @Test @Config(qualifiers = "sw720dp-television")
    fun televisionModeWinsOverTabletWidth() = checkType(DeviceCategory.TV, 3)

    @Suppress("DEPRECATION")
    @Test @Config(qualifiers = "sw720dp", sdk = [35])
    fun boxesAndSticksWinOverTabletWidth() {
        val pm = shadowOf(context.packageManager)
        for (feature in listOf(PackageManager.FEATURE_LEANBACK, PackageManager.FEATURE_LEANBACK_ONLY,
                PackageManager.FEATURE_TELEVISION, "amazon.hardware.fire_tv")) {
            pm.setSystemFeature(feature, true)
            checkType(DeviceCategory.TV, 3)
            pm.setSystemFeature(feature, false)
        }
        checkType(DeviceCategory.TABLET, 5)
    }
}
