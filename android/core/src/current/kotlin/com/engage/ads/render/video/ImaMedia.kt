package com.engage.ads.render.video

import androidx.media3.common.MediaItem
import com.google.ads.interactivemedia.v3.api.player.AdMediaInfo

internal fun AdMediaInfo.mediaItem(): MediaItem = MediaItem.Builder().setUri(url).apply {
    if (isHlsMime(videoMimeType)) setMimeType("application/x-mpegURL")
}.build()
