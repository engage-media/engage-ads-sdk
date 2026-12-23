package com.engage.ads.tv

import android.content.Context
import com.engage.ads.DeviceCategory
import com.engage.ads.EngageClient
import com.engage.ads.EngageConfiguration

object EngageTv {
    @JvmStatic
    fun create(context: Context, configuration: EngageConfiguration): EngageClient {
        // TV-only integrations also run on boxes that omit the usual TV system features.
        require(configuration.deviceCategory == DeviceCategory.AUTO || configuration.deviceCategory == DeviceCategory.TV) {
            "TV artifact requires AUTO or TV"
        }
        return EngageClient(context, configuration.copy(deviceCategory = DeviceCategory.TV))
    }
}
