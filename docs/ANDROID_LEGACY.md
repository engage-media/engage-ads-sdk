# Android 5.1, Android 6 and Fire OS 5 video

The optional legacy build uses the same configuration, consent, test mode, automatic device detection, rewarded callbacks and TV break API as the [standard Android SDK](../android/README.md). It supports Android API 22–23. These artifacts are available from the public Engage Maven repository starting with `2.0.0-alpha.5`.

| Build | Mobile | TV | Google IMA |
| --- | --- | --- | --- |
| API 22–23, including Fire OS 5 | `engage-ads-mobile-legacy` | `engage-ads-tv-legacy` | 3.37.0 with Open Measurement |
| API 24+, including Fire OS 6+ | `engage-ads-mobile` | `engage-ads-tv` | 3.40.0 with Open Measurement |

[Google deprecated IMA 3.37.0](https://developers.google.com/interactive-media-ads/docs/sdks/android/client-side/history) on October 7, 2026. [Ongoing ad serving is not guaranteed](https://developers.google.com/interactive-media-ads/docs/sdks/android/client-side/deprecation). Keep a remote switch to turn off legacy demand if the player stops working. Resume content on no-fill or player failure. Never grant rewards on an error or an incomplete watch.

## Integrate with Gradle

Follow the standard repository, JDK 17 and desugaring setup. Keep any higher minimum already required by your application. If distributing separate APKs, use mutually exclusive dependencies per target. For example, in a TV app with an API 22 minimum, use the following Kotlin DSL. Adapt existing flavor names and version codes to the app's distribution scheme.

```kotlin
android {
    flavorDimensions += "api"
    productFlavors {
        create("legacy") { dimension = "api"; minSdk = 22 }
        create("modern") { dimension = "api"; minSdk = 24 }
    }
}

val engageVersion = "2.0.0-alpha.5"
dependencies {
    add("legacyImplementation", "com.github.engage-media:engage-ads-tv-legacy:$engageVersion")
    add("modernImplementation", "com.github.engage-media:engage-ads-tv:$engageVersion")
}
```

For mobile, replace both TV artifacts with their mobile equivalents. Share the integration code between flavors. Remove any unconditional Engage dependency and keep any newer IMA dependency out of the legacy graph. Never override manifest minimums. A runtime API check cannot switch IMA versions in a single APK.

Configure store targeting so only API 22–23 devices receive the legacy APK. Where APKs overlap, the modern build must have the higher compatible version code. Check your store's delivery rules before rollout. If the listing accepts only one bundle, these two builds alone do not implement conditional delivery. See [Android build variants](https://developer.android.com/build/build-variants) and [Fire OS versions](https://developer.amazon.com/docs/fire-tv/fire-os-overview).

## Compatibility and verification

- Prefer progressive MP4 with H.264 Baseline. The stock Android 5.1.1 ARM64 emulator played MP3 audio but its system AAC decoder stalled. Verify AAC and higher profiles on the actual TV model before relying on those creatives. For HLS use URLs ending in `.m3u8` because this version of IMA omits the selected MIME type.
- The legacy SDK's OkHttp client on API 22–23 includes the public [ISRG Root X1](https://letsencrypt.org/certs/isrgrootx1.pem) alongside the platform anchors. Certificate and hostname checks remain active. This does not change the app's global trust store, WebView, IMA or the media player's connections. Check the full HTTPS creative and tracking chain on the target device.
- The silent test video is a 480×270 Baseline encode of `contracts/fixtures/media/engage-test.mp4`. Only that exact pinned sample URL selects the packaged file. All live media uses its original URL.

From the repository root, stage the SDK and compile clean consumers.

```sh
scripts/android-gradle.sh -PengageLegacy=true testDebugUnitTest lintDebug assembleRelease publishAllPublicationsToStagingRepository
python3 scripts/check-android-consumer.py --legacy
```

To reproduce the Fire TV simulation, use an isolated copy of the fixture server and convert the audio of its two-second test clip. This leaves the standard fixtures unchanged.

```sh
temp=$(mktemp -d)
cp -R contracts "$temp/"
ffmpeg -v error -y -i contracts/fixtures/media/test-card.mp4 -c:v copy -c:a libmp3lame "$temp/contracts/fixtures/media/test-card.mp4"
node "$temp/contracts/mock-server/server.js" --port 8787
```

In another shell, set `ANDROID_SERIAL` to your API 22 emulator and run each sample separately.

```sh
scripts/android-gradle.sh -PengageLegacy=true -PengageSimulateFireTv=true :sample-tv:assembleDebug \
  -PengageSamplePodEndpoint=http://10.0.2.2:8787/openrtb/2.6/omid-pod
python3 scripts/check-android-emulator.py --serial "$ANDROID_SERIAL" --legacy --scenario pod \
  --remote --require-omid --tracker-id omid-pod-1 --tracker-id omid-pod-2
scripts/android-gradle.sh -PengageLegacy=true :sample-mobile:assembleDebug \
  -PengageSampleOpenRtbEndpoint=http://10.0.2.2:8787/openrtb/2.6/omid-inline
python3 scripts/check-android-emulator.py --serial "$ANDROID_SERIAL" --legacy --scenario rewarded \
  --require-omid --tracker-id omid-inline-1
python3 scripts/check-android-emulator.py --serial "$ANDROID_SERIAL" --legacy --scenario rewarded --test-mode
```
