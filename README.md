# Engage Ads SDK v2

Native Android and Apple SDKs with Vega WebView and Roku BrightScript previews for server-mediated advertising. Your application supplies an OpenRTB 2.6 endpoint or a VAST ad-tag URL. The ad server runs bidding; the SDK requests, renders, and tracks the selected ad.

The current Android, Vega and Roku SDK preview is **2.0.0-alpha.5**. See the [release procedure](docs/RELEASE.md) and [validation status](docs/VALIDATION.md).

See [performance and reliability](docs/PERFORMANCE_AND_RELIABILITY.md) for the Android size budget, measurement commands, input limits, fault containment, and remaining device-validation gates.

**Production is the default.** Enable [built-in test ads](docs/TEST_MODE.md) to exercise playback without live auctions, billing or rewards. See [program metadata](docs/CONTENT.md) and the [Roku guide](roku/README.md).

See [mobile rewards and TV video](docs/VIDEO.md) for opt-in, verified rewards, HLS playback and ad breaks.

Engage includes [Open Measurement](docs/OPEN_MEASUREMENT.md) through IMA for Android and iOS video, including rewarded ads, Android TV and Android-based Fire TV. The Vega adapter loads HTML5 IMA automatically. Publishers do not need a separate OM dependency. See the platform limits for tvOS, Vega and custom display ads.

See [using other mediation SDKs](docs/OTHER_MEDIATION_SDKS.md) for host coordination, dependency checks, and the distinction between side-by-side installation and AdMob/MAX adapters.

| Platform | Formats | Minimum OS |
| --- | --- | --- |
| Android mobile | Banner, interstitial, rewarded, native image/video, in-stream video | Android 7 / API 24 |
| [Android legacy build](docs/ANDROID_LEGACY.md) | Mobile rewarded and in-stream video, Android TV and Fire OS 5 video | API 22–23, separate preview |
| iOS / iPadOS | Banner, interstitial, rewarded, native image/video, in-stream video | 15 |
| Android TV | In-stream video and ad pods | API 24 |
| [Fire TV on Fire OS](docs/AMAZON_TV.md) | Android in-stream video and ad pods, physical validation pending | Fire OS 6 / API 25 |
| [Fire TV on Vega OS](vega/README.md) | WebView preview, MP4 in-stream ads and pods | Vega OS 2.0 |
| Apple TV | In-stream video and ad pods | tvOS 15 |
| [Roku](roku/README.md) | Single in-stream video via RAF, preview | Hardware validation pending |

Mobile rich media uses a shared MRAID 3 bridge with native platform containers. Video uses Google IMA with Media3 on Android and AVPlayer on Apple. Capabilities are platform-specific; read [the capability matrix](docs/CAPABILITIES.md).

## Install

Use the [Fire TV guide](docs/CLAUDE_FIRE_TV.md) or the [Roku guide](roku/README.md) with your private placement settings.

### Android mobile, Android TV and Fire OS

For Android API 22–23 and Fire OS 5 use the [legacy Maven dependencies and separate build instructions](docs/ANDROID_LEGACY.md).

Follow the [Gradle setup](android/README.md#install-with-gradle) to enable desugaring and add this repository inside `dependencyResolutionManagement.repositories` in `settings.gradle.kts`.

```kotlin
maven {
    url = uri("https://raw.githubusercontent.com/engage-media/engage-ads-sdk/sdk-packages/maven")
    content { includeGroup("com.github.engage-media") }
}
```

Choose one dependency for the app module. Gradle fetches the SDK and its dependencies without a GitHub account.

| Target | Gradle dependency |
| --- | --- |
| Phones and tablets, including rewarded video | `implementation("com.github.engage-media:engage-ads-mobile:2.0.0-alpha.5")` |
| Android TV (API 24+) and Fire OS 6+ | `implementation("com.github.engage-media:engage-ads-tv:2.0.0-alpha.5")` |

### Fire TV on Vega OS

Run this in the [WebView project](vega/README.md) and commit your lockfile.

```sh
npm install https://raw.githubusercontent.com/engage-media/engage-ads-sdk/sdk-packages/npm/engage-media-ads-vega-2.0.0-alpha.5.tgz
```

### Apple

Add `https://github.com/engage-media/engage-ads-sdk.git` through Xcode's Swift Package Manager, choose **Exact Version** `2.0.0-alpha.4` and select **EngageAdsMobile** or **EngageAdsTV**. IMA resolves as a platform-specific package dependency.

## Configure your endpoint

Put the endpoint in your host app's build configuration, then pass an explicit `Endpoint` into `EngageConfiguration` when creating `EngageClient`. OpenRTB uses JSON POST requests; direct VAST uses the supplied tag URL and explicit query parameters. There is no hidden Engage production endpoint, automatic protocol fallback, or debug-mode endpoint substitution.

Supply privacy signals from the host app's consent flow. Missing advertising identifiers are omitted. The SDK does not generate advertising IDs or call a location service.

Ad objects are single-use. Attach event listeners, load an opportunity, display or bind the ready ad, and destroy it when its screen is disposed. Connect content pause/resume callbacks for video breaks. Sample apps live under [Android](android/) and [Apple](apple/Examples/).

## Tracking contract

- `nurl` is the OpenRTB win notice, or supplies markup when `adm` is absent.
- `burl` fires when the winning ad **first displays**, never on receipt or preload. Duplicate callbacks do not cause duplicate dispatches. There is no automatic retry after an uncertain notification result.
- Direct VAST uses player-owned VAST tracking, without a separate billing notice.
- Rewarded video grants a single app callback only after successful completion. The host owns fulfillment. With optional publisher verification, a backend credit must succeed first.

The server must return one selected winner per requested impression and resolve monetary notification macros. Read the complete [SDK/server contract](contracts/SDK_V2.md).

## Develop

```sh
npm --prefix shared ci --ignore-scripts
npm --prefix shared test
node scripts/sync-mraid.mjs --check
scripts/android-gradle.sh testDebugUnitTest assemble
swift test --package-path apple/Core
python3 -m unittest discover -s scripts/tests -v
```

The Android helper downloads checksum-verified Gradle 8.9 and uses JDK 17. Full Xcode is required to build iOS/tvOS renderers and simulator apps. The Foundation-only Apple core can be tested independently with Swift.

For local deterministic ad responses, run the [mock server](contracts/mock-server/). It serves rich-media creatives, Native 1.2 responses, VAST wrappers/pods, local media, and observable tracking endpoints without production ad traffic.

## Repository and releases

- `android/`: standalone v2 Gradle build, core, facade modules, and sample apps.
- `vega/` contains the Amazon Vega WebView adapter and demo.
- `roku/` contains the BrightScript adapter and simulated Roku tests.
- `apple/`: Swift core, mobile/TV renderers, tests, and sample projects.
- `shared/`: canonical MRAID JavaScript and tests.
- `contracts/`: wire contract, deterministic fixtures, and mock server.
- `scripts/`: build helpers, resource synchronization, consumer checks, and signed release bundles.

Android and Vega publish together on `sdk-v<version>` tags. Apple uses independent `<version>` tags. For v2 Android builds, run `scripts/android-gradle.sh`. The root Gradle project is preserved for v1 history. See the [v2 migration guide](docs/MIGRATION_V2.md) and [v1 README](docs/V1.md).
