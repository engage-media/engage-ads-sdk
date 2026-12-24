import {loadVideo, notice} from './auction.mjs';

// IMA includes OM for web video. Reuse the page's player and leave verification
// in IMA's default restricted access mode. Never create a second OM session.
const imaUrl = 'https://imasdk.googleapis.com/js/sdkloader/ima3.js';
let pending;
function ensureIma(signal) {
  if (globalThis.google?.ima?.AdsLoader) return;
  if (signal.aborted) throw signal.reason;
  if (!pending) {
    const existing = document.querySelector(`script[src="${imaUrl}"]`);
    const script = existing || document.createElement('script');
    if (!existing) {
      script.async = true;
      script.src = imaUrl;
    }
    pending = {script, owned: !existing, waiting: 0};
  }
  const entry = pending;
  const {script} = entry;
  return new Promise((resolve, reject) => {
    function done() {
      script.removeEventListener('load', done);
      script.removeEventListener('error', done);
      signal.removeEventListener('abort', done);
      const ready = globalThis.google?.ima?.AdsLoader;
      if (--entry.waiting === 0) {
        if (!ready && entry.owned) script.remove();
        pending = undefined;
      }
      if (ready && !signal.aborted) resolve();
      else reject(new Error('IMA unavailable'));
    }
    script.addEventListener('load', done);
    script.addEventListener('error', done);
    signal.addEventListener('abort', done);
    if (++entry.waiting === 1 && entry.owned) {
      try { document.head.append(script); } catch { done(); }
    }
  });
}

function visible(container) {
  const rect = container.getBoundingClientRect();
  if (!container.isConnected || document.hidden || !rect.width || !rect.height ||
      rect.right <= 0 || rect.bottom <= 0 || rect.left >= innerWidth || rect.top >= innerHeight) return false;
  for (let node = container; node; node = node.parentElement) {
    const style = getComputedStyle(node);
    if (style.visibility !== 'visible' || Number(style.opacity) <= 0.01) return false;
  }
  return true;
}

// One instance per content break. IMA owns the creative, skip UI and VAST trackers.
export function createTvBreak({container, content, onEvent = () => {}, timeout = 5000,
  creativeTimeout = 15000, ...options}) {
  if (!container || !content || container.contains(content) ||
      ![timeout, creativeTimeout].every(ms => Number.isInteger(ms) && ms > 0 && ms <= 2147483647)) {
    throw new Error('Expected a dedicated ad container, a content video and valid timeouts');
  }
  // Snapshot program metadata for this break, separate from the HTML video element.
  const data = options.contentMetadata;
  if (data) {
    options.contentMetadata = {...data, keywords: Array.isArray(data.keywords) ? [...data.keywords] : [],
      categories: Array.isArray(data.categories) ? [...data.categories] : [],
      channel: {...data.channel}, network: {...data.network}, producer: {...data.producer}};
  }
  const bitrate = options.maxBitrateKbps;
  if (bitrate != null && (!Number.isSafeInteger(bitrate) || bitrate <= 0)) throw new Error('Invalid bitrate');
  const controller = new AbortController();
  let state = 'idle', ad, display, loader, manager, timer, focus;
  let resume = false, billed = false, playing = false;
  const emit = event => { try { onEvent(event); } catch { /* isolate host callbacks */ } };
  function finish(event) {
    if (state === 'ended') return;
    const showing = state === 'showing';
    state = 'ended';
    clearTimeout(timer);
    controller.abort();
    if (showing) {
      document.removeEventListener('visibilitychange', visibility);
      window.removeEventListener('pagehide', cancel);
      window.removeEventListener('resize', resize);
    }
    for (const component of [manager, loader, display]) {
      try { component?.destroy(); } catch { /* continue releasing the other resources */ }
    }
    manager = loader = display = ad = null;
    if (focus?.isConnected) focus.focus();
    if (resume && !document.hidden && content.isConnected) {
      try { content.play().catch(() => {}); } catch { /* content may have been disposed */ }
    }
    if (event) emit(event);
  }
  function cancel() { finish('dismissed'); }
  function visibility() { if (document.hidden) cancel(); }
  function fail(event) {
    const code = event?.getError?.().getErrorCode();
    if (code && state !== 'ended') {
      try { options.onImaError?.(code); } catch { /* diagnostics must not prevent cleanup */ }
    }
    finish('error');
  }
  function resize() {
    try { manager?.resize(container.clientWidth, container.clientHeight); } catch { fail(); }
  }
  function watch(ms) {
    clearTimeout(timer);
    timer = setTimeout(fail, ms);
  }
  function pauseContent() {
    if (!content.paused && !content.ended) {
      resume = true;
      content.pause();
    }
  }
  function start(ima, event) {
    if (state !== 'showing' || manager) return;
    const settings = new ima.AdsRenderingSettings();
    // Vega WebView reports native HLS, but HTML5 IMA rejects HLS-only VAST.
    settings.mimeTypes = ['video/mp4'];
    if (bitrate != null) settings.bitrate = bitrate;
    settings.loadVideoTimeout = creativeTimeout;
    manager = event.getAdsManager(content, settings);
    if (state !== 'showing') { manager?.destroy(); manager = null; return; }
    const types = ima.AdEvent.Type;
    function listen(type, callback) {
      manager.addEventListener(type, event => {
        if (state !== 'showing') return;
        try { callback(event); } catch { fail(); }
      });
    }
    listen(ima.AdErrorEvent.Type.AD_ERROR, fail);
    listen(types.CONTENT_PAUSE_REQUESTED, pauseContent);
    listen(types.IMPRESSION, () => emit('impression'));
    listen(types.PAUSED, () => emit('paused'));
    listen(types.RESUMED, () => emit('resumed'));
    for (const type of [types.FIRST_QUARTILE, types.MIDPOINT, types.THIRD_QUARTILE]) {
      listen(type, () => { watch(creativeTimeout); emit(type); });
    }
    listen(types.STARTED, () => {
      if (!visible(container) || (!billed && ad.expires <= Date.now())) return fail();
      playing = true;
      watch(creativeTimeout);
      if (billed) return;
      billed = true;
      notice(ad.bill);
      emit('displayed');
    });
    listen(types.AD_PROGRESS, () => { if (playing) watch(creativeTimeout); });
    listen(types.COMPLETE, () => {
      if (!playing) return;
      playing = false;
      watch(creativeTimeout);
      emit('adCompleted');
    });
    listen(types.SKIPPED, () => { playing = false; watch(creativeTimeout); emit('skipped'); });
    listen(types.ALL_ADS_COMPLETED, () => finish(billed ? 'breakCompleted' : 'error'));
    listen(types.SKIPPABLE_STATE_CHANGED, () => {
      if (manager.getAdSkippableState()) {
        manager.focus();
        emit('skippable');
      }
    });
    manager.init(container.clientWidth, container.clientHeight);
    if (state === 'showing') manager.start();
  }
  return {
    get state() { return state; },
    async load() {
      if (state !== 'idle') throw new Error('A TV break is single-use');
      state = 'loading';
      watch(timeout);
      try {
        const result = await loadVideo({...options, timeout,
          width: container.clientWidth, height: container.clientHeight}, controller.signal);
        if (state !== 'loading') return false;
        if (!result) { finish('noFill'); return false; }
        watch(creativeTimeout);
        await ensureIma(controller.signal);
        if (state !== 'loading') return false;
        if (result.expires <= Date.now()) throw new Error('Stale ad');
        clearTimeout(timer);
        notice(result.win);
        ad = result;
        state = 'ready';
        emit('loaded');
        return state === 'ready';
      } catch { fail(); return false; }
    },
    display() {
      if (state !== 'ready') throw new Error('Load a TV break before display');
      const ima = globalThis.google?.ima;
      if (!ima || !visible(container) || ad.expires <= Date.now()) return fail();
      state = 'showing';
      focus = document.activeElement;
      document.addEventListener('visibilitychange', visibility);
      window.addEventListener('pagehide', cancel);
      window.addEventListener('resize', resize);
      watch(creativeTimeout);
      try {
        display = new ima.AdDisplayContainer(container);
        display.initialize();
        loader = new ima.AdsLoader(display);
        loader.addEventListener(ima.AdErrorEvent.Type.AD_ERROR, fail);
        loader.addEventListener(ima.AdsManagerLoadedEvent.Type.ADS_MANAGER_LOADED, event => {
          try { start(ima, event); } catch { fail(); }
        });
        const request = new ima.AdsRequest();
        request.adsResponse = ad.markup;
        request.linearAdSlotWidth = container.clientWidth;
        request.linearAdSlotHeight = container.clientHeight;
        request.setAdWillAutoPlay(false);
        request.setAdWillPlayMuted(false);
        loader.requestAds(request);
      } catch { fail(); }
    },
    cancel,
    destroy() { finish(); }
  };
}
