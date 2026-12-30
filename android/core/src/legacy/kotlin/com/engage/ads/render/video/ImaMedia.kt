package com.engage.ads.render.video

import androidx.media3.common.MediaItem
import com.engage.ads.core.TestAds
import com.google.ads.interactivemedia.v3.api.player.AdMediaInfo

// IMA 3.37 exposes only the URL. Media3 detects standard .m3u8 paths itself.
// Use the bundled Baseline encode only for our pinned silent sample.
internal fun AdMediaInfo.mediaItem(): MediaItem =
    MediaItem.fromUri(if (url == TestAds.videoUrl) "asset:///engage/engage-test.mp4" else url)
