package com.engage.ads.core

import com.engage.ads.*
import java.util.UUID

/** Only static test-media-v1 resources. No publisher, device or opportunity values enter the markup. */
internal object TestAds {
    private const val base = "https://cdn.jsdelivr.net/gh/engage-media/engage-ads-sdk@c715e557f4aa78691143cf482793c2c516aa8cba/contracts/fixtures"
    const val videoUrl = "$base/media/engage-test.mp4"
    private const val html = """<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1"><style>
body{margin:0;display:grid;place-items:center;height:100vh;background:#0c1931;color:#61ebcd;font:bold 18px sans-serif}
</style>Engage · Test ad"""
    private const val vast = """<VAST version="4.2" xmlns="http://www.iab.com/VAST"><Ad id="engage-test"><InLine>
<AdSystem version="1.0">Engage Test</AdSystem><AdTitle>Test ad</AdTitle>
<Impression>$base/media/event.png?impression</Impression>
<AdServingId>engage-test</AdServingId>
<AdVerifications><Verification vendor="engage-fixture">
<JavaScriptResource apiFramework="omid" browserOptional="true">$base/verification/omid-verification.js</JavaScriptResource>
<VerificationParameters>mode=test</VerificationParameters>
</Verification></AdVerifications>
<Creatives><Creative id="test"><UniversalAdId idRegistry="unknown">engage-test</UniversalAdId>
<Linear><Duration>00:00:08</Duration><TrackingEvents>
<Tracking event="start">$base/media/event.png?start</Tracking>
<Tracking event="complete">$base/media/event.png?complete</Tracking>
</TrackingEvents><MediaFiles>
<MediaFile delivery="progressive" type="video/mp4" width="1280" height="720">$videoUrl</MediaFile>
</MediaFiles></Linear></Creative></Creatives></InLine></Ad></VAST>"""

    fun create(request: AdRequest): LoadedCreative {
        val native = request.native?.let { spec ->
            val assets = spec.effectiveAssets().map { asset ->
                when (asset.type) {
                    NativeAssetType.TITLE -> NativeAsset(asset.id, title = "Engage test ad")
                    NativeAssetType.DATA -> NativeAsset(asset.id, text = "Sample playback · No charge")
                    NativeAssetType.IMAGE -> NativeAsset(asset.id, imageUrl = "$base/media/engage-test.png")
                    NativeAssetType.VIDEO -> NativeAsset(asset.id, videoVast = vast)
                }
            }
            NativeCreative(assets, null, emptyList(), emptyList(), emptyMap())
        }
        val kind = when (request.format) {
            AdFormat.NATIVE -> CreativeKind.NATIVE
            AdFormat.BANNER -> CreativeKind.HTML
            AdFormat.INTERSTITIAL -> if (request.video == null) CreativeKind.HTML else CreativeKind.VAST
            AdFormat.INSTREAM, AdFormat.REWARDED -> CreativeKind.VAST
        }
        return LoadedCreative(
            markup = when (kind) {
                CreativeKind.VAST -> vast
                CreativeKind.HTML -> html
                CreativeKind.NATIVE -> ""
            },
            kind = kind, requestId = UUID.randomUUID().toString(), impId = UUID.randomUUID().toString(),
            bidId = null, burl = null, expiresAt = null, native = native,
        )
    }
}
