// The Vega WebView uses the same single-winner contract as the native clients.
// The Vega adapter runs only on Fire TV, including streaming sticks.
const deviceType = 3;
const MiB = 1024 * 1024;
const encoder = new TextEncoder();

function url(value) {
  const parsed = new URL(value);
  const local = ['localhost', '127.0.0.1', '[::1]'].includes(parsed.hostname);
  if (parsed.username || parsed.password ||
      !(parsed.protocol === 'https:' || (local && parsed.protocol === 'http:'))) {
    throw new Error('An HTTPS endpoint is required');
  }
  return parsed.href;
}

export function notice(target) {
  if (target) fetch(target, {mode: 'no-cors', credentials: 'omit', cache: 'no-store',
    keepalive: true, redirect: 'error', referrerPolicy: 'no-referrer'}).catch(() => {});
}

async function read(target, limit, signal, options = {}) {
  const response = await fetch(url(target), {signal, credentials: 'omit', redirect: 'error',
    cache: 'no-store', referrerPolicy: 'no-referrer', ...options});
  if (response.status === 204) return null;
  if (!response.ok) throw new Error('Ad request failed');
  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let result = '';
  while (true) {
    const {value, done} = await reader.read();
    if (done) return result + decoder.decode();
    limit -= value.byteLength;
    if (limit < 0) {
      await reader.cancel();
      throw new Error('Ad response too large');
    }
    result += decoder.decode(value, {stream: true});
  }
}

function id() {
  return Array.from(crypto.getRandomValues(new Uint8Array(16)), byte => byte.toString(16).padStart(2, '0')).join('');
}

function text(value) {
  return typeof value === 'string' && value.trim() || undefined;
}

function strings(values) {
  return Array.isArray(values) ? values.map(text).filter(Boolean) : [];
}

function programFields(data) {
  if (!data) return undefined;
  const fields = {};
  for (const key of ['id', 'title', 'url', 'series', 'season', 'genre', 'artist', 'album']) {
    if (text(data[key])) fields[key] = text(data[key]);
  }
  if (text(data.contentRating)) fields.contentrating = text(data.contentRating);
  for (const key of ['channel', 'network', 'producer']) {
    const source = data[key];
    const entries = {};
    for (const field of ['id', 'name', 'domain']) {
      if (text(source?.[field])) entries[field] = text(source[field]);
    }
    if (Object.keys(entries).length) fields[key] = entries;
  }
  const categories = [...new Set([text(data.category), ...strings(data.categories)].filter(Boolean))];
  if (categories.length) {
    fields.cat = categories;
    if (Number.isSafeInteger(data.categoryTaxonomy) && data.categoryTaxonomy > 0) fields.cattax = data.categoryTaxonomy;
  }
  const keywords = strings(data.keywords);
  if (keywords.length) fields.keywords = keywords.join(',');
  const language = text(data.language);
  if (language && /^[a-z]{2}$/i.test(language)) fields.language = language.toLowerCase();
  else if (language && /^[a-z]{2,8}(-[a-z0-9]{1,8})*$/i.test(language)) fields.langb = language;
  for (const [key, value] of Object.entries({episode: data.episode, len: data.lengthSeconds,
    prodq: data.productionQuality, context: data.context})) {
    if (Number.isSafeInteger(value) && value >= (key === 'context' ? 1 : 0)) fields[key] = value;
  }
  for (const [key, value] of Object.entries({livestream: data.liveStream, realtime: data.realTime,
    firstbroadcast: data.firstBroadcast})) {
    if (typeof value === 'boolean') fields[key] = Number(value);
  }
  return Object.keys(fields).length ? fields : undefined;
}

function vastTag(endpoint, data) {
  const tag = new URL(url(endpoint));
  if (!tag.search) return tag.href;
  const fields = programFields(data);
  const registry = text(data?.idRegistry);
  const values = {
    DEVICETYPE: String(deviceType),
    CONTENTID: registry && fields?.id ? registry + ' ' + fields.id : undefined,
    CONTENTURI: fields?.url,
    CONTENTCAT: [2, 5, 6].includes(fields?.cattax) ? fields.cat.join(',') : undefined
  };
  // Expand only query values. Preserve unrelated parameters and their original encoding.
  tag.search = tag.search.slice(1).split('&').flatMap(pair => {
    const start = pair.indexOf('=') + 1;
    if (!start) return [pair];
    let missing = false;
    const value = pair.slice(start).replace(/(?:\[|%5[Bb])(DEVICETYPE|CONTENTID|CONTENTURI|CONTENTCAT)(?:\]|%5[Dd])/g,
      (_, key) => {
        if (values[key] === undefined) missing = true;
        return encodeURIComponent(values[key] ?? '');
      });
    return missing ? [] : [pair.slice(0, start) + value];
  }).join('&');
  return tag.href;
}

export function buildRequest({app, contentMetadata, placementId, width, height, startDelay = 0, maxAds = 3,
  podDuration = 240, maxBitrateKbps, privacy = {}, timeout = 5000}) {
  if (!app?.bundle?.trim() || !app.name?.trim() || !placementId?.trim() ||
      ![width, height, maxAds, podDuration, timeout].every(x => Number.isSafeInteger(x) && x > 0) ||
      !Number.isSafeInteger(startDelay) || startDelay < -2) throw new Error('Invalid TV opportunity');
  const bit = value => typeof value === 'boolean' ? Number(value) : undefined;
  const {bundle, name, storeUrl, publisherId} = app;
  const {gdprApplies, childDirected, usPrivacy, gpp, gppSid, consentString} = privacy;
  return {
    id: id(), at: 1, tmax: timeout,
    imp: [{id: id(), tagid: placementId, secure: 1, video: {
      w: width, h: height, linearity: 1, plcmt: 1, skip: 0, startdelay: startDelay,
      poddur: podDuration, maxseq: maxAds, protocols: [2, 3, 5, 6, 7, 8, 11, 12, 13, 14],
      api: [7], maxbitrate: maxBitrateKbps, mimes: ['video/mp4']
    }}],
    app: {id: bundle, bundle, name, storeurl: storeUrl, publisher: publisherId ? {id: publisherId} : undefined,
      content: programFields(contentMetadata)},
    // OM measurement does not require a device identifier.
    device: {devicetype: deviceType, make: 'Amazon', os: 'Vega OS', ua: navigator.userAgent, js: 1, lmt: 1},
    regs: {gdpr: bit(gdprApplies), coppa: bit(childDirected), us_privacy: usPrivacy, gpp, gpp_sid: gppSid},
    user: consentString ? {consent: consentString} : undefined
  };
}

export function winner(response, request) {
  const seats = response.seatbid ?? [];
  if (response.id !== request.id || !Array.isArray(seats) || seats.some(seat => !Array.isArray(seat.bid))) {
    throw new Error('Invalid auction response');
  }
  const bids = seats.flatMap(seat => seat.bid);
  if (!bids.length) return null;
  const [bid] = bids;
  if (bids.length !== 1 || bid.impid !== request.imp[0].id || typeof bid.id !== 'string' || !bid.id.trim() ||
      !Number.isFinite(bid.price) || bid.price < 0 || (bid.exp != null && (!Number.isSafeInteger(bid.exp) || bid.exp <= 0))) {
    throw new Error('Invalid winner');
  }
  // IMA owns verification. Accept only OMID, including when both API fields are sent.
  if ((bid.api != null && bid.api !== 7) ||
      (bid.apis != null && (!Array.isArray(bid.apis) || bid.apis.length > 64 || bid.apis.some(api => api !== 7)))) {
    throw new Error('Unsupported required API');
  }
  return {markup: bid.adm, win: bid.nurl == null ? null : url(bid.nurl),
    bill: bid.burl == null ? null : url(bid.burl), expires: bid.exp == null ? Infinity : Date.now() + bid.exp * 1000};
}

// Static test-media-v1. No publisher input is interpolated into the sample.
const testBase = 'https://cdn.jsdelivr.net/gh/engage-media/engage-ads-sdk@c715e557f4aa78691143cf482793c2c516aa8cba/contracts/fixtures';
const testVideo = `<VAST version="4.2" xmlns="http://www.iab.com/VAST"><Ad id="engage-test"><InLine>
<AdSystem version="1.0">Engage Test</AdSystem><AdTitle>Test ad</AdTitle>
<Impression>${testBase}/media/event.png?impression</Impression>
<AdServingId>engage-test</AdServingId>
<AdVerifications><Verification vendor="engage-fixture">
<JavaScriptResource apiFramework="omid" browserOptional="true">${testBase}/verification/omid-verification.js</JavaScriptResource>
<VerificationParameters>mode=test</VerificationParameters>
</Verification></AdVerifications>
<Creatives><Creative id="test"><UniversalAdId idRegistry="unknown">engage-test</UniversalAdId>
<Linear><Duration>00:00:08</Duration><TrackingEvents>
<Tracking event="start">${testBase}/media/event.png?start</Tracking>
<Tracking event="complete">${testBase}/media/event.png?complete</Tracking>
</TrackingEvents><MediaFiles>
<MediaFile delivery="progressive" type="video/mp4" width="1280" height="720">${testBase}/media/engage-test.mp4</MediaFile>
</MediaFiles></Linear></Creative></Creatives></InLine></Ad></VAST>`;

export async function loadVideo(options, signal) {
  const {endpoint, protocol = 'openrtb26', testMode = false} = options;
  if (typeof testMode !== 'boolean') throw new TypeError('testMode must be a boolean');
  let ad;
  if (testMode) {
    ad = {markup: testVideo, expires: Infinity, win: null, bill: null};
  } else if (protocol === 'vast') {
    ad = {markup: await read(vastTag(endpoint, options.contentMetadata), MiB, signal), expires: Infinity};
    if (!ad.markup?.trim()) return null;
  } else if (protocol === 'openrtb26') {
    const request = buildRequest(options);
    const body = JSON.stringify(request);
    if (encoder.encode(body).length > MiB) throw new Error('Ad request too large');
    const raw = await read(endpoint, 2 * MiB, signal, {method: 'POST', body,
      headers: {'content-type': 'application/json', 'x-openrtb-version': '2.6'}});
    if (raw === null) return null;
    ad = winner(JSON.parse(raw), request);
    if (!ad) return null;
    if (!ad.markup && ad.win) {
      ad.markup = await read(ad.win, MiB, signal);
      ad.win = null;
    }
  } else throw new Error('Unknown ad protocol');
  const xml = ad.markup;
  if (typeof xml !== 'string' || encoder.encode(xml).length > MiB || /<!DOCTYPE|<!ENTITY/i.test(xml)) {
    throw new Error('Invalid VAST markup');
  }
  const root = new DOMParser().parseFromString(xml, 'application/xml').documentElement;
  if (root.localName !== 'VAST' || root.querySelector('parsererror')) throw new Error('Invalid VAST document');
  const items = Array.from(root.children).filter(node => node.localName === 'Ad');
  if (!items.length) return null;
  for (const item of items) {
    // Leave wrapper resolution to IMA. Reject known unsupported inline inventory before nurl.
    if (item.querySelector('Wrapper')) continue;
    const linear = item.querySelector('InLine Linear');
    const playable = linear && Array.from(linear.querySelectorAll('MediaFile')).some(media =>
      media.getAttribute('type')?.toLowerCase() === 'video/mp4' && !media.hasAttribute('apiFramework')
        && media.textContent.trim());
    if (!playable || linear.hasAttribute('skipoffset')) throw new Error('Unsupported inline TV creative');
  }
  if (signal.aborted || ad.expires <= Date.now()) throw new Error('Stale ad');
  return ad;
}
