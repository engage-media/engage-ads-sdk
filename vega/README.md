# Engage Ads for Fire TV on Vega OS 2.0

Production is the default. See [built-in test ads](../docs/TEST_MODE.md) to try playback with `testMode` enabled.

This preview runs in a Vega WebView. It plays non-skippable linear MP4 ads and ordered pods through Google HTML5 IMA. The host schedules the break. The WebView must contain both the content video and a dedicated ad container. A Vega app with a separate native video surface needs host integration to pause and restore that player.

## Integration

Install the preview in the WebView project using npm. This versioned URL is public and needs no registry login.

```sh
npm install https://raw.githubusercontent.com/engage-media/engage-ads-sdk/sdk-packages/npm/engage-media-ads-vega-2.0.0-alpha.4.tgz
```

Use the package import below in a bundled project. For an unbundled WebView, serve both `auction.mjs` and `engage-tv.mjs` from one HTTPS directory and import from `./engage-tv.mjs`.

After a valid ad response, Engage loads [Google HTML5 IMA with Open Measurement](https://developers.google.com/interactive-media-ads/docs/sdks/html5/client-side/omsdk) from Google's HTTPS loader. An existing IMA installation is reused. Allow the Google loader in the page's content security policy and call `load()` only once the user’s privacy choices allow it. The package needs network access for IMA. Your app needs the WebView and media services from Amazon's `vegaWebview` template. Enable JavaScript and give the page TV focus. The demo uses a loopback-only HTTP exception for development. Keep production pages, media, wrapper and tracking URLs on HTTPS.

```html
<video id="content" playsinline></video>
<div id="ads" style="position:absolute;inset:0"></div>
<button id="play" disabled>Play ad break</button>
<script type="module">
  import {createTvBreak} from '@engage-media/ads-vega';
  const play = document.querySelector('#play');
  const ad = createTvBreak({
    container: document.querySelector('#ads'),
    content: document.querySelector('#content'),
    endpoint: 'https://ads.example.com/openrtb/2.6',
    app: {bundle: 'your-store-id', name: 'Your TV App'},
    placementId: 'preroll', startDelay: 0, maxAds: 3, podDuration: 120,
    onEvent: event => console.info(event)
  });
  play.onclick = () => { play.disabled = true; ad.display(); };
  play.disabled = !(await ad.load());
</script>
```

Size and position the container over the video before calling `load()`. Place the play button outside the overlay. Call `display()` from the user's Select action. Route Back to `cancel()` and call `destroy()` on disposal. Each instance is single-use. The SDK releases IMA and restores focus on exit. Only content that was playing resumes, and a hidden page leaves resumption to its host.

- OpenRTB 2.6 requires one winning bid. The SDK validates the VAST, sends one win notice or fetches markup from `nurl`, and attempts `burl` once on visible playback. Direct VAST uses `protocol: 'vast'` and an explicit tag URL, with no OpenRTB notices. IMA handles VAST tracking and wrappers. Configure CORS for your WebView origin, JSON POST, the `x-openrtb-version` header and VAST GETs. Use final URLs for SDK fetches, which reject HTTP redirects.
- For OpenRTB, pass `privacy` with applicable `gdprApplies`, `consentString`, `childDirected`, `usPrivacy`, `gpp` and `gppSid`. Requests use limited tracking and omit advertising IDs. Pass direct-tag consent parameters explicitly. VAST verification resources pass through to IMA with its default limited access. The adapter advertises OMID (API 7) for video and accepts OMID-required VAST. Do not start a second OM session or inject a verification script into the host page. Rewards and standalone OM sessions are unavailable.
- `timeout` bounds the auction (5000 ms by default). `creativeTimeout` bounds IMA loading and playback stalls (15000 ms by default). `maxBitrateKbps` is optional. It sets both OpenRTB `maxbitrate` and IMA's bitrate preference. The sample uses 155 kbps to exercise a lower-resolution rendition on the virtual device. Choose a tested profile for physical models. Supply MP4 even when the main program uses HLS. The tested HTML5 IMA rejected HLS-only VAST with code 403 despite the WebView reporting HLS capability. It also rejected skippable ads with code 200. The adapter requests MP4 with `skip: 0` and checks inline inventory before sending the win notice.
- Use `adCompleted` per completed creative and `breakCompleted` for the whole break. Handle `error`, `noFill` and `dismissed` as other terminal events. The optional `onImaError` receives a numeric IMA code. Never replay a failed opportunity automatically.

## Device checks

From the repository root with Node 22 and [Amazon's Vega SDK](https://developer.amazon.com/docs/vega/latest/install-vega-sdk) installed, run the following commands on a dedicated test environment.

```sh
source ~/vega/env
scripts/build-vega-sample.sh
vega virtual-device start
vega device start-port-forwarding --device VirtualDevice --port 8794 --forward false
vega run-app dist/vega/engagetv_aarch64.vpkg com.engage.example.vegatv.main --deviceId VirtualDevice
python3 scripts/check-vega.py --device VirtualDevice --google
vega device stop-port-forwarding --device VirtualDevice --port 8794 --forward false
vega virtual-device stop
```

Use the matching architecture and device ID for physical models. The harness launches a loopback server for each case and uses Select and Back on the installed sample. Omit `--google` to skip the external [IMA sample tags](https://developers.google.com/interactive-media-ads/docs/sdks/html5/client-side/tags). All cases require internet access for IMA itself. For manual playback, run `node vega/demo-server.mjs` before launching the app and keep reverse forwarding active. Select twice to load and play.

The local tests check IMA events and actual OpenRTB notices. Both optional and OMID-required verification pods must produce two distinct sessions with support, start, impression and finish events from the IAB verification client. WebView blocks requests from Google's public iframe to loopback VAST trackers. Use an authorized HTTPS measurement endpoint to verify third-party receipts. Results apply to the virtual device. Hardware, production demand and certification remain unverified.
