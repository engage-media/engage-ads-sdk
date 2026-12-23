package com.engage.ads.core

import android.content.Context
import android.provider.Settings
import com.engage.ads.BuildConfig
import com.engage.ads.PrivacySettings

internal fun Context.isFireTv(): Boolean =
    BuildConfig.SIMULATE_FIRE_TV || packageManager.hasSystemFeature("amazon.hardware.fire_tv")

// Check on the load worker, before building either kind of ad request. A reset or opt-out
// must take effect on the next load even when the publisher reuses the same client.
internal fun Context.fireTvPrivacy(host: PrivacySettings): PrivacySettings {
    fun limited() = host.copy(limitAdTracking = true, advertisingId = null)
    if (host.limitAdTracking == true || host.childDirected == true) return limited()
    return try {
        if (Settings.Secure.getInt(contentResolver, "limit_ad_tracking", 1) != 0) return limited()
        // Never discover an ID on the publisher's behalf. Only validate one they supplied.
        val supplied = host.advertisingId
        if (supplied != null && (supplied.all { it == '0' || it == '-' } ||
                supplied != Settings.Secure.getString(contentResolver, "advertising_id"))) return limited()
        host
    } catch (_: RuntimeException) {
        limited()
    }
}
