# Apple validation gaps

This note tracks build checks, automated playback coverage and remaining device qualification for Apple platforms.

## Existing build and smoke checks

The hosted Xcode 16.4 run for commit `d377337` compiled both native package products successfully on September 17, 2026. It then exposed a test-runner configuration error: individual product schemes had no test action. The runner now selects the aggregate `EngageAdsSDK-Package` scheme and the relevant platform test target. See [validation status](VALIDATION.md) for the subsequent run results.

- The workflow builds the `EngageAdsMobile` and `EngageAdsTV` package schemes for generic simulators (`.github/workflows/sdk-v2.yml`, Apple job).
- The workflow regenerates and builds `EngageMobileExample` and `EngageTVExample` (`apple/Examples/project.yml` and `apple/Examples/generate.sh`).
- `scripts/check-apple-simulators.py` runs the package test schemes on available iOS and tvOS simulators.
- The current platform tests are intentionally small compile/smoke checks: mobile configuration and the content-controller protocol in `apple/Tests/EngageAdsMobileTests/PlatformSmokeTests.swift`; TV configuration and focus eligibility in `apple/Tests/EngageAdsTVTests/PlatformSmokeTests.swift`.

These checks establish compilation, linkage, basic package test execution, and sample buildability once they pass on a full-Xcode host. They do not launch a sample or validate ad rendering.

## Updated playback coverage, 15 December 2026

The scene-based apps now include a two-step rewarded example on iOS. [The simulator harness](../scripts/check-apple-video.py) runs MP4 and HLS, pod rejection, cancellation, hiding, simulated verifier approval and denial, and IMA verification fixtures. tvOS runs MP4 and HLS pods plus an optional verification fixture. Physical devices and real campaigns still require validation.

## Remaining renderer coverage

Extend the local playback harness or use dedicated device checks for the following cases.

- Rewarded skip, media error and duplicate IMA completion
- Native image registration, readiness and tracking, plus embedded native video
- HTML and video interstitial presentation and cleanup
- Direct VAST playback, wrapper resolution, and scheduling pre-roll, mid-roll and post-roll against content
- WKWebView MRAID expansion, resizing, orientation, navigation, exposure, backgrounding and destruction
- Content interruption and restoration, scene changes and failure during the second ad of a pod
- Apple TV remote skip, Back and content focus restoration

## Foundation coverage

`apple/Core/Tests/EngageAdsCoreTests/CoreTests.swift` covers request/response validation, privacy fields and identity withdrawal, direct-VAST URL construction, native payload validation, notice separation, diagnostics, loaded-creative lifecycle, and actual `URLSession` request timeout behavior. It also deterministically covers:

- cancellation of an in-flight load and rejection of a non-cooperative stale completion;
- privacy/consent snapshot isolation while a request is pending;
- one-attempt failed `burl` delivery with a sanitized diagnostic and no retry;
- exact configured OpenRTB and VAST endpoint use without substitution.

`integration/AppleCoreConsumer` uses a real local HTTP fixture server. Its native-video check parses the Native 1.2 VAST asset; its wrapper/pod checks fetch and normalize those VAST documents; its billing check calls the Foundation loaded-creative display transition. It does not invoke UIKit, WebKit, AVPlayer, or IMA, resolve a wrapper, play a pod, or establish visible playback.

## External release gates

After full-Xcode builds pass, release acceptance still requires the missing renderer campaign above, WKWebView MRAID conformance creatives, supported physical iPhone/iPad and Apple TV checks, a clean external iOS/tvOS Swift Package consumer, and an authorized real-server campaign for consent, `nurl`, `burl`, wrappers, pods, and rewards. Results must record the Xcode version, simulator/device model and OS, commands, scenario, events, notice counts, and relevant diagnostic IDs.
