# Built-in test ads

Available since `2.0.0-alpha.4`. **Production is the default.** Set the boolean `testMode` to `true` to try playback without a test server or live demand. Omit it or set it to `false` to use your configured production endpoint. Recreate the client or break when switching modes. Dispose of any preloaded ads from the previous mode.

Use your usual placement, app metadata, endpoint and consent settings. The flag bypasses both OpenRTB and direct VAST requests before they leave the SDK. It never falls back to a live auction. A failed sample should leave the user able to continue playing content. Ensure any separate mediation or fallback code in your app also stays out of production during testing.

## Android, Android TV and Fire OS

Set the flag on `EngageConfiguration` before passing it to `EngageMobile.create` or `EngageTv.create`.

```kotlin
val config = EngageConfiguration(
    endpoint = Endpoint.OpenRTB26(endpointUrl),
    app = appMetadata,
    testMode = true
)
```

The separate [API 22 build](ANDROID_LEGACY.md) bundles a 480×270 H.264 Baseline version of the same silent test video. IMA and verification resources still need connectivity.

## iOS, iPadOS and tvOS

Use the factory for your target.

```swift
// iOS and iPadOS
let config = EngageConfiguration.mobile(endpoint: endpoint, app: app, testMode: true)
```

```swift
// tvOS
let config = EngageConfiguration.television(endpoint: endpoint, app: app, testMode: true)
```

## Fire TV on Vega OS

Pass the flag to each break. Use a boolean, never a string.

```js
const ad = createTvBreak({...options, testMode: true});
```

## Roku

Set the flag on the options passed to the [BrightScript adapter](../roku/README.md). It gives the player one predefined test ad and bypasses ad retrieval and backfill.

```brightscript
options.testMode = true
result = EngageRokuShowBreak(options, adView, Roku_Ads())
```

## What to expect

- Video uses one eight-second MP4 labeled **Test ad**. Normal playback, cancellation and completion events still run. TV clients retain their in-stream format restrictions. Android mobile and iOS also have sample HTML display and native creatives.
- Rewarded video requires the usual opt-in. On completion, expect `AdCompleted` and `BreakCompleted` (lower camel case on Apple). Test mode skips reward verification and suppresses `RewardEarned`. Never credit a reward from a completion event.
- The SDK sends no auction, win, billing, publisher tracking or reward verification requests. Your app still receives lifecycle callbacks. Exclude test events from your own reporting.
- Internet access is required for the player and static assets. Video, images, sample event pixels and the optional verification script use pinned [test-media-v1](https://github.com/engage-media/engage-ads-sdk/tree/test-media-v1/contracts/fixtures) files on `cdn.jsdelivr.net`. The SDK adds no placement, app, program or device identifiers to these URLs. Normal CDN access logs and player network activity can still occur.
- Android, Fire OS, iOS and Vega use the IMA player and include an OM verification script with reporting disabled. Roku and tvOS omit this verifier. For measurable OM events, wrapper behavior, no-fill, multiple ads and billing assertions, use the separate [fixture server](../contracts/mock-server/) with test mode off.

## Sample apps

- Android debug builds accept the boolean launch extra `--ez engageTestMode true`. The Android smoke runner accepts `--test-mode` with `--scenario rewarded`, `video` or `pod`. Start the local fixture server for the runner to verify that zero requests arrive.
- Set `ENGAGE_TEST_MODE=1` in the Apple example scheme. Use `scripts/check-apple-video.py --app <simulator-app-path> --test-mode-only` to check one sample break.
- Run `node vega/demo-server.mjs test-mode` and open the demo at `http://127.0.0.1:8794/tv`.
- Run `bash scripts/check-roku.sh` for a simulated Roku player and transport. Check rendering and remote behavior on a Roku device before rollout.
