# Engage video for Roku

Production is the default. See [built-in test ads](../docs/TEST_MODE.md) to try playback with `testMode` enabled.

This is a **BrightScript preview** for a SceneGraph app using the [Roku Advertising Framework](https://developer.roku.com/dev/docs/integrating-roku-advertising-framework) (RAF). It supports one client-side in-stream video ad at a scheduled break, through OpenRTB 2.6 or a direct VAST URL. Use a Roku-specific app ID and listing supplied by your publisher. Confirm registration and demand for Roku before routing live inventory.

## Install

Run this command from the Roku app directory to download the [single BrightScript file](EngageAds.brs). No SDK checkout, ZIP or GitHub credentials are needed.

```sh
mkdir -p source
curl -fsSL "https://raw.githubusercontent.com/engage-media/engage-ads-sdk/sdk-packages/roku/engage-ads-roku-2.0.0-alpha.5.brs" -o source/EngageAds.brs
```

Add `roku_ads_lib` to the existing manifest entry, preserving other libraries.

```ini
bs_libs_required=roku_ads_lib
```

Load `pkg:/source/EngageAds.brs` in the script scope where you run the break. For a SceneGraph Task, add `<script type="text/brightscript" uri="pkg:/source/EngageAds.brs" />` to its component. Put the RAF library declaration at the top of the calling BrightScript file.

## Show a break

Run this on a Task or the main BrightScript thread. Keep the SceneGraph render thread free. Stop content playback first, retaining the playback position, whether content was playing and the prior focus. Use a visible, full-size, persistent SceneGraph node as `adView`. Serialize breaks and avoid overlapping calls to the shared RAF instance.

```brightscript
Library "Roku_Ads.brs"

function PlayScheduledBreak(config as object, adView as object, privacy as object) as object
    options = {
        endpoint: config.endpoint
        protocol: "openrtb26"
        app: {
            bundle: config.rokuAppId
            name: config.appName
            storeUrl: config.storeUrl
            publisherId: config.publisherId
        }
        placementId: config.placementId
        privacy: privacy
        startDelay: 0
        contentMetadata: {
            id: "ep-007"
            title: "Weekend Road Test"
            series: "Road Notes"
            episode: 7
            genre: "Automotive"
            lengthSeconds: 1320
            liveStream: false
            channel: {name: "Drive"}
        }
    }
    return EngageRokuShowBreak(options, adView, Roku_Ads())
end function
```

Use strings for IDs. Set `startDelay` to 0 for pre-roll, -1 for mid-roll or -2 for post-roll. Pass `width` and `height` together when known. Replace the example [content metadata](../docs/CONTENT.md) with the current program, or omit it. For a direct tag use `protocol: "vast"` and pass the full HTTPS tag as `endpoint`. The adapter fetches a VAST document and gives RAF a temporary file for parsing. Use absolute URLs in VAST.

## After the ad

Check the returned object after every call. Remove the ad overlay and restore focus. When `resumeContent` is false, honor Back and leave playback. Otherwise restore the previous playback state or start pending pre-roll content once. `status` is `breakEnded`, `dismissed`, `noFill` or `error`. `displayed` records the first impression or start callback. It does not establish ad completion.

## Scope and validation

- The adapter requests Connected TV type 3, MP4, VAST 2/3 and wrappers. It uses one OpenRTB winner, accepts inline `adm` or a GET of `nurl` for markup, checks response IDs and expiry, and rejects bids requiring unsupported APIs. RAF handles playback and VAST tracking. Engage attempts the win notice once and the billing notice once on the first RAF impression or start callback. Never fire them separately.
- This preview supports neither rewarded video, pods, server-side stitching nor OMID-required bids. It makes no Roku Open Measurement claim. The host owns consent and scheduling. OpenRTB requests set limited tracking, omit advertising IDs and accept `gdprApplies`, `consentString`, `usPrivacy`, `gpp`, `gppSid` and `childDirected` under `privacy`. Supply permitted signals explicitly for direct VAST. Do not put user IDs, consent strings or signed playback URLs in content metadata.
- The adapter configures the shared RAF instance for limited tracking and requests no backfill with one attempt. The fallback flag is deprecated in the [RAF API](https://developer.roku.com/dev/docs/raf-api). Verify the account's backfill behavior. Reapply your app's RAF configuration and tracking callback before using RAF elsewhere.
- Run `bash scripts/check-roku.sh` from the SDK root with Node 22 and npm. This validates BrightScript and simulates auction responses and RAF callbacks. It does not exercise Roku hardware, the actual RAF library, its network stack or certification. Before live use, sideload a test build on Roku with a test endpoint. Check HTTPS, metadata, no-fill, ad rendering, wrapper resolution, Back, focus, one billing notice per displayed ad, and no charge before playback.

## Claude Code prompt

```text
Inspect this Roku app's SceneGraph player, ad scheduling, privacy and existing RAF integration.
Use the Engage Roku guide and supplied Roku setup sheet. Integrate one scheduled opportunity
behind a disabled-by-default switch. Run EngageRokuShowBreak outside the render thread.
Use only the approved Roku app ID, publisher, placement and HTTPS endpoint. Send current
catalog metadata when permitted. Preserve Back navigation, focus and playback state.
Use test inventory only. Build, report the checks and missing hardware validation, and do not publish.
```
