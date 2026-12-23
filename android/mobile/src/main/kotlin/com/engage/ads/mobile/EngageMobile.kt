package com.engage.ads.mobile

import android.content.Context
import com.engage.ads.DeviceCategory
import com.engage.ads.EngageClient
import com.engage.ads.EngageConfiguration

object EngageMobile {
    @JvmStatic
    fun create(context: Context, configuration: EngageConfiguration): EngageClient {
        require(configuration.deviceCategory != DeviceCategory.TV) { "Use the TV artifact for a TV configuration" }
        return EngageClient(context, configuration)
    }
}
