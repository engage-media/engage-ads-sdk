package com.engage.ads.core

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import com.engage.ads.DeviceCategory

// Resolve once per client from application resources. TV signals take precedence over
// width because a television or streaming stick can also have a large display.
@Suppress("DEPRECATION") // Older boxes can advertise FEATURE_TELEVISION without Leanback.
internal fun Context.detectDeviceCategory(fireTv: Boolean): DeviceCategory {
    val config = resources.configuration
    val television = fireTv ||
        (config.uiMode and Configuration.UI_MODE_TYPE_MASK) == Configuration.UI_MODE_TYPE_TELEVISION ||
        (getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager)?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
        packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
        (Build.VERSION.SDK_INT >= 26 && packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK_ONLY)) ||
        packageManager.hasSystemFeature(PackageManager.FEATURE_TELEVISION)
    return when {
        television -> DeviceCategory.TV
        config.smallestScreenWidthDp >= 600 -> DeviceCategory.TABLET
        else -> DeviceCategory.MOBILE
    }
}
