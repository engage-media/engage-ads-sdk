# Mobile rewards and connected TV playback

See [program metadata](CONTENT.md) for optional publisher-supplied context on each ad request. Roku developers should use the [RAF integration](../roku/README.md) for in-stream playback.

## Loading and showing a reward

Ask the user to opt in to a specific reward. Preload the auction result in advance. Readiness means the SDK has validated the markup. IMA resolves wrappers and loads the actual media when the offer is presented, so presentation can still fail.

- Android apps call `createRewardedAd(...)`, then `load()`. Enable the watch action on `AdEvent.Loaded` and call `display(container)` from that action. See the [mobile sample](../android/sample-mobile/src/main/kotlin/com/engage/ads/sample/mobile/MainActivity.kt).
- iOS apps call `try await client.load(request)`, then create and retain an `EngageRewardedAd`. Call `present()` from the watch action. Its older `load()` method remains an alias for presentation. The later IMA `.loaded` event is informational. See the [iOS sample](../apple/Examples/MobileDemo/AppDelegate.swift).

Use a dedicated visible foreground container. Retain the ad through the terminal event, then destroy it. Destroy before removing or reusing the host view. On iOS, hiding the rewarded video or deactivating the scene during playback cancels the opportunity. Android pauses on window focus loss and checks visibility again during playback and at completion. Visibility checks are safeguards against accidental hidden playback. They cannot establish attention or detect every possible overlay.

Use a single VAST ad for a reward. The SDK rejects pod duration and multi-ad request settings, multiple top-level VAST ads, and wrapper-resolved pods reported by IMA. A single winning bid is billed once on confirmed display, including when a displayed ad is later cancelled. A rejected pod with multiple top-level ads does not trigger a win or billing notice.

A successful watch produces `adCompleted`, then `rewardEarned`, then `breakCompleted`. Never grant on load, display, a VAST tracker, OMID events or break completion. Treat dismissals and errors as terminal for a rewarded offer. In local mode the host credits the user on the single reward callback. Use the server flow below for valuable rewards.

## Optional server verification

The publisher must provide an authenticated backend and a trusted source of independent completion evidence. IMA VAST playback does not automatically provide a signed server receipt. The [reference ledger](../integration/reward-server/ledger.js) runs inside a publisher service using Node 22.13+ and SQLite. It is an example of a custom protocol and has no public network listener. Run its tests with `node --test integration/reward-server/ledger.test.js`.

1. On the server, call `rewardLedger(databasePath, key)` with a persistent database and a dedicated random secret of at least 32 bytes shared only with the trusted signer. Call `issue(account, placement, points)` using the signed-in account and a server-configured offer. Return the fresh random ID to the app. The sample offer expires after 15 minutes.
2. Supply the ID and the authenticated claim function as part of the SDK request. The SDK includes only the opaque ID in OpenRTB `imp.ext.engage_reward_id`. Have your auction service bind the ID to the served ad and forward it only to the verification provider. For direct VAST, explicitly bind it through the publisher's tag parameters. The SDK never invents ad-server query parameters.
3. Have the trusted provider deliver a signed, server-to-server completion. The reference `confirm(raw, signature)` accepts the original UTF-8 JSON bytes and a lowercase hex HMAC-SHA256 over those bytes using [Node crypto](https://nodejs.org/api/crypto.html). The JSON contains `event` equal to `complete`, `id`, `placement`, a globally unique `receipt` and a Unix millisecond `timestamp`. Use HTTPS, limit the body to 4096 bytes and keep the key off devices. Never sign an app's self-reported completion. If the provider uses its own signature format, implement its authenticated callback adapter instead.
4. On completed playback, the SDK calls your verifier once. Submit the ID to an authenticated publisher endpoint. Derive the account from the session and call `claim(account, id)`. A successful conditional database update credits the account once. Duplicates cannot create a second credit. If the provider callback may arrive late, allow a bounded wait within the request timeout. No approval, error or timeout means no SDK reward callback.
5. In verified mode, refresh the balance on `rewardEarned`. The server already credited it. After cancellation or a lost response, reconcile the balance from the server. Client destruction suppresses outstanding callbacks but cannot reverse a committed grant. Use a fresh ID per offer and never downgrade a failed verification to a local credit.

The snippets assume that the host supplies `offerID` and an authenticated asynchronous `claim` function.

```kotlin
val request = AdRequest(
    placementId = "level", format = AdFormat.REWARDED,
    rewardVerification = RewardVerification(offerID) { id -> claim(id) }
)
```

```swift
let request = AdRequest(
    placementID: "level", format: .rewarded,
    rewardVerification: RewardVerification(opportunityID: offerID) { id in
        try await claim(id)
    }
)
```

## Video and TV integration

Use an instream placement for content breaks. The host schedules the break and passes its content controller. Start delay communicates pre-roll, mid-roll or post-roll intent to the auction. It does not schedule player actions. Use `0` for pre-roll, `-1` or a positive second offset for mid-roll and `-2` for post-roll. Resume only content that was playing. Keep a stable focus target for the TV remote and dispose of the ad on exit. Use the break terminal event for the entire pod. Each creative can complete individually.

Both MP4 and HLS are supported on the tested IMA paths. Provide a valid streaming HLS MediaFile with the correct MIME type, compatible codecs and a .m3u8 playlist URL. On Android the SDK includes the [Media3 HLS module](https://developer.android.com/media/media3/exoplayer/hls) and configures IMA media selection from the requested types. Use MP4-only constraints when appropriate. Test real manifests on target hardware.

[Open Measurement](OPEN_MEASUREMENT.md) runs through IMA where supported. Include VAST AdVerifications and register eligible friendly obstructions only. Neither a script download nor a VAST completion is evidence of an OM impression.
