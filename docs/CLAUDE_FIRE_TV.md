# Install Engage video on Fire TV with Claude Code

Open Claude Code in **one app repository at a time**. Give it this guide and the private setup sheet from Engage. The sheet supplies the OpenRTB URL, publisher ID, placement ID and store metadata. A shared placement can serve several apps. Each app sends its own Amazon store ID, name and listing URL.

## Prompt to paste into Claude Code

```text
Implement Engage in-stream video in this app using the supplied setup sheet and this guide.
Inspect the build, store identity, content player, consent flow and existing ads first.
Identify the platform and the exact app row. If either is unclear, stop and ask.
Use the matching Fire OS or Vega integration below. Skip unrelated targets, including Roku.
Keep the existing ad schedule. Replace only the selected ad opportunity and prevent
overlap with other SDKs. If there is no existing opportunity, add a debug-only test
control and leave production scheduling unchanged.

Keep the change behind a switch that defaults off. Use the local fixture in debug,
and configure the supplied HTTPS URL for the live environment. Never send a test
request to live inventory. Do not commit the private sheet or credentials.
Build the affected target and run the checks below. Report changed files, commands,
results, any unverified behavior and how to disable the integration. Do not publish.
```

## Before editing

- Match the app to its Amazon listing. Keep IDs as strings, including any leading zeros. Use the supplied endpoint verbatim. The SDK sends the placement as `imp[0].tagid` and the publisher as `app.publisher.id`. It does not add routing parameters to the URL.
- Both Fire TV adapters report Connected TV (`device.devicetype = 3`) automatically. Use one in-stream opportunity per scheduled break. Set start delay to `0` for pre-roll, `-1` for mid-roll or `-2` for post-roll. Leave rewarded flows alone.
- Apply the app's current privacy choices before loading. Leave advertising IDs unset. Do not log consent, identifiers, full request bodies or ad URLs. IMA handles OM verification and VAST tracking. Engage handles auction notices. Do not duplicate any of them.

## Fire OS on Android

Use the public Engage Maven repository. No SDK checkout, local files or login are required. Merge these entries into the existing Gradle configuration. The example uses Kotlin DSL, JDK 17, compile SDK 35 and a minimum of API 24. Keep higher app requirements. For Fire OS 5, follow the [legacy build guide](ANDROID_LEGACY.md) and keep the standard dependency in the Fire OS 6+ build.

```kotlin
// settings.gradle.kts, inside dependencyResolutionManagement.repositories
maven {
    url = uri("https://raw.githubusercontent.com/engage-media/engage-ads-sdk/sdk-packages/maven")
    content { includeGroup("com.github.engage-media") }
}
google()
mavenCentral()
```

```kotlin
// App module build.gradle.kts
android {
    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}
dependencies {
    implementation("com.github.engage-media:engage-ads-tv:2.0.0-alpha.5")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
```

Use the [TV sample](../android/sample-tv/src/main/kotlin/com/engage/ads/sample/tv/MainActivity.kt) for the view lifecycle. The following function prepares one break. Retain the returned ad, then call `load()` on the main thread at the selected break. Give it a dedicated, attached, visible overlay above the player. The SDK clears the overlay's children.

```kotlin
import android.view.ViewGroup
import com.engage.ads.*
import com.engage.ads.render.ContentController
import com.engage.ads.tv.EngageTv

fun createTvClient(slot: ViewGroup, url: String, asin: String, title: String,
                   listing: String, publisher: String): EngageClient =
    EngageTv.create(slot.context, EngageConfiguration(
        endpoint = Endpoint.OpenRTB26(url),
        app = AppMetadata(asin, title, storeUrl = listing, publisherId = publisher)
    ))

fun prepareBreak(client: EngageClient, slot: ViewGroup, controller: ContentController,
                 privacy: PrivacySettings, placement: String, delaySeconds: Int,
                 onEnd: (AdEvent) -> Unit): InStreamAd {
    require(slot.width > 0 && slot.height > 0)
    client.updatePrivacy(privacy)
    lateinit var ad: InStreamAd
    ad = client.createInStreamAd(AdRequest(
        placementId = placement, format = AdFormat.INSTREAM,
        size = AdSize(slot.width, slot.height),
        video = VideoConstraints(startDelaySeconds = delaySeconds, maxAdsInPod = 1)
    )) { event ->
        when (event) {
            AdEvent.Loaded -> ad.display(slot, controller)
            AdEvent.NoFill, AdEvent.Dismissed, AdEvent.BreakCompleted, is AdEvent.Error -> {
                ad.destroy()
                onEnd(event)
            }
            else -> Unit
        }
    }
    return ad
}
```

Implement `ContentController.pauseContent()` and `resumeContent()` against the existing player. Remember whether content was playing and resume it only when appropriate. For pre-roll, start the pending program once on terminal exit, including no-fill. Clear the retained ad, hide the overlay and restore remote focus. A creative's `AdCompleted` is not the end of a break. On Back, cancel via `ad.destroy()` and perform cleanup directly. Destroy the client when its owner goes away.

## Vega OS WebView

Use the [Vega guide](../vega/README.md). Run this in the WebView project and commit the updated dependency and lock files.

```sh
npm install https://raw.githubusercontent.com/engage-media/engage-ads-sdk/sdk-packages/npm/engage-media-ads-vega-2.0.0-alpha.5.tgz
```

Import `createTvBreak` from `@engage-media/ads-vega`. Both the content video and overlay must be in this WebView. A separate native surface requires player coordination.

```js
import {createTvBreak} from '@engage-media/ads-vega';

export function prepareBreak({container, content, endpoint, placementId, bundle,
  name, storeUrl, publisherId, privacy, startDelay, onEvent}) {
  return createTvBreak({
    container, content, endpoint, placementId, protocol: 'openrtb26',
    app: {bundle, name, storeUrl, publisherId},
    privacy, startDelay, maxAds: 1, onEvent
  });
}
```

Await `ad.load()` before enabling Select. Call `ad.display()` from the user action. Route Back to `ad.cancel()` and disposal to `ad.destroy()`. Handle `breakCompleted`, `dismissed`, `noFill` and `error` once. Use non-skippable MP4. Engage loads HTML5 IMA automatically. Allow its HTTPS loader in the page policy.

## Checks before enabling traffic

For local playback tests, use Node 22 and a simulator or dedicated test device. Keep loopback HTTP exceptions in debug builds only. In a separate terminal, prepare the test server and demo in a temporary directory. This step is only for testing. Leave the app dependencies as installed above.

```sh
cd "$(mktemp -d)" || exit 1
curl -fsSL https://codeload.github.com/engage-media/engage-ads-sdk/tar.gz/refs/tags/sdk-v2.0.0-alpha.5 |
  tar -xz --strip-components=1 engage-ads-sdk-sdk-v2.0.0-alpha.5/contracts engage-ads-sdk-sdk-v2.0.0-alpha.5/vega
```

Run the server from this directory.

- **Fire OS**. Start `node contracts/mock-server/server.js --port 8787`. In another shell, run `adb -s "$SERIAL" reverse tcp:8787 tcp:8787`. Use port 8787 in the checks below.
- **Vega**. Start `node vega/demo-server.mjs` and use the [reverse forwarding instructions](../vega/README.md) for port 8794. Open `http://127.0.0.1:8794/tv?test&case=omid` in the test WebView to smoke-test the bundled demo with two ads and sample IDs. For your own app test, serve the debug WebView page on the fixture origin and substitute 8794 for 8787 below. The demo alone does not verify the app’s configuration.

1. Reset the test server with `curl -X POST http://127.0.0.1:8787/_reset` before testing the app.
2. Use `http://127.0.0.1:8787/openrtb/2.6/omid-inline` for a measured test ad. In `/_inspect`, verify the app metadata, placement, `device.devicetype = 3`, one win notice, one billing notice after visible playback and one matching OM session. Google IMA still needs internet access. Use test data only.
3. Reset between runs. Test `/openrtb/2.6/no-fill`, `/openrtb/2.6/malformed`, Back, navigation away and a second break. Confirm no stuck overlay, double playback, duplicate charge or lost focus. Remove forwarding with `adb -s "$SERIAL" reverse --remove tcp:8787` or the equivalent Vega stop command and stop the server.
4. Build the release variant with the switch off. Verify HTTPS, correct per-app identity, no test controls or loopback fallback, and a working rollback switch. Coordinate a controlled live test with Engage before enabling traffic.
