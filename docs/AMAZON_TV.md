# Amazon Fire TV video

Choose the integration by [device operating system](https://developer.amazon.com/docs/fire-tv/fire-os-overview). Sticks, Cubes and TVs with Fire TV built in can have different runtimes.

| Runtime | Integration | Tested scope |
| --- | --- | --- |
| Fire OS 6 and later Android-based releases | `engage-ads-tv` and `engage-ads-core` | Android TV emulator playback, Fire TV feature and privacy simulations. Physical Fire OS validation pending |
| Vega OS 2.0 | [Vega WebView preview](../vega/README.md) | Amazon Vega Virtual Device, non-skippable MP4, OpenRTB pods and direct VAST |
| Fire OS 5 | [Separate API 22 TV build](ANDROID_LEGACY.md) | Simulated Fire TV on Android 5.1.1, H.264 Baseline with MP3 audio. Physical validation pending |

## Android-based Fire TV

Use the [Android installation instructions](../android/README.md). Add the public Engage Maven repository alongside `google()` and `mavenCentral()`. Install `com.github.engage-media:engage-ads-tv:2.0.0-alpha.5` and enable core library desugaring. Supply the correct Amazon store identifier and listing URL agreed with your ad server. The SDK does not infer the store identifier from the Android package name.

```kotlin
val client = EngageTv.create(context, EngageConfiguration(
    endpoint = Endpoint.OpenRTB26(auctionUrl),
    app = AppMetadata(storeId, appName, storeUrl)
))
client.updatePrivacy(publisherPrivacy)
```

Request instream video and use a stable focus target. See the [TV sample](../android/sample-tv/src/main/kotlin/com/engage/ads/sample/tv/MainActivity.kt) and [playback guide](VIDEO.md). Register the appropriate TV launcher actions in the application. The sample supports both launcher categories and makes touch and Leanback features optional.

The TV client uses [Amazon's device feature](https://developer.amazon.com/docs/device-specs/identify-fire-tv-devices) to detect Fire OS. Before each load it checks the [system tracking preference](https://developer.amazon.com/docs/policy-center/advertising-id) on the worker thread. Missing or unreadable settings, opt-out, child-directed requests, or a stale publisher ID force limited tracking and suppress the SDK's ID. A publisher-supplied ID is checked against the current Amazon advertising ID. The SDK never populates an absent ID. Use `[IFA]` and `[LIMITADTRACKING]` in direct tag query values. Keep raw identifiers out of URLs, headers, custom extensions and creative markup.

The TV dependency brings in Android IMA and its OM runtime. Android-based Fire TV advertises `video.api: [7]` and accepts OMID-required VAST. Preserve `AdVerifications` in your VAST response and let IMA manage one session per creative. Do not install another OM runtime for these ads. An Android TV emulator with Play services disabled exercised the Fire TV privacy and measurement code. Amazon firmware and hardware remain unverified.

## Vega OS

Use the [Vega WebView adapter](../vega/README.md). Engage loads Google HTML5 IMA, including OM, after it validates the ad. The adapter advertises API 7 and limits requests to non-skippable MP4. Keep the content video and ad overlay in the same WebView. Do not register a second measurement session.

## Validation

Use a dedicated device with debugging enabled. The runner installs the debug sample, resets logcat, drives the remote, and uses a temporary reverse port to a loopback fixture server. It rebuilds the local default APK after the run. The installed validation build has a temporary endpoint and is intended only for this run.

```sh
adb devices
python3 scripts/check-fire-tv.py --serial "$SERIAL"
```

Use `--probe-omid` to require one complete measurement session per creative. On a dedicated Android TV emulator with no Amazon tracking settings, run the following command.

```sh
python3 scripts/check-fire-tv.py --serial "$SERIAL" --simulate-fire-tv --probe-omid
```

The debug build forces the SDK's Fire TV branch. The emulator supplies Android's player, WebView and system services. The runner checks limited tracking, absence of an advertising ID, OMID signaling and playback. It leaves system settings and Play services unchanged. For the closest reproduction, use an isolated read-only emulator with Google Play services disabled. Use `--android-tv` for the standard control run. Release builds always use real device detection.

For the prebuilt Fire OS demo, run `node vega/demo-server.mjs`, reverse TCP port 8794 with `adb -s "$SERIAL" reverse tcp:8794 tcp:8794`, and install the demo APK. Remove the forwarding with `adb -s "$SERIAL" reverse --remove tcp:8794` after testing.

The release matrix still needs physical Fire TV Stick, Cube and built-in TV checks, including older supported Fire OS devices, production media profiles, content pause and restoration, remote control, privacy changes, and independent tracker and billing reconciliation. Use an authorized test campaign for that work.
