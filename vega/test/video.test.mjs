import test from 'node:test';
import {getEventListeners} from 'node:events';
import assert from 'node:assert/strict';
import {buildRequest, winner, loadVideo} from '../auction.mjs';
import {createTvBreak} from '../engage-tv.mjs';
import {listen} from '../../contracts/mock-server/server.js';

const options = {app: {bundle: 'tv.demo', name: 'Example'}, placementId: 'mid', startDelay: -1, width: 1280, height: 720};
const request = buildRequest(options);
const bid = {id: 'one', impid: request.imp[0].id, price: 1, adm: '<VAST><Ad/></VAST>'};
const response = (...bids) => ({id: request.id, seatbid: [{bid: bids}]});

test('anonymous CTV request with pod limits and consent, MP4 only', () => {
  const value = buildRequest({...options, privacy: {childDirected: false, gdprApplies: true,
    consentString: 'sample', advertisingId: 'omit', limitAdTracking: false}});
  assert.notEqual(value.id, request.id);
  assert.equal(value.device.devicetype, 3);
  assert.equal(value.device.lmt, 1);
  assert.equal(value.device.ifa, undefined);
  assert.equal(value.regs.gdpr, 1);
  assert.equal(value.regs.coppa, 0);
  assert.equal(value.user.consent, 'sample');
  const video = value.imp[0].video;
  assert.deepEqual(video.api, [7]);
  assert.equal(video.skip, 0);
  assert.equal(video.startdelay, -1);
  assert.equal(video.maxseq, 3);
  assert.deepEqual(video.mimes, ['video/mp4']);
  assert.throws(() => buildRequest({...options, maxAds: 0}));
});

test('direct tags use the same TV code and preserve other query values', async t => {
  let received;
  t.mock.method(globalThis, 'fetch', async target => {
    received = target;
    return new Response(null, {status: 204});
  });
  const endpoint = 'https://ads.example/video?type=[DEVICETYPE]&type=%5BDEVICETYPE%5D&signature=a%20b%2Bc';
  await loadVideo({endpoint, protocol: 'vast'}, new AbortController().signal);
  assert.equal(received, 'https://ads.example/video?type=3&type=3&signature=a%20b%2Bc');
});

test('invalid auctions fail before win and billing notices', () => {
  assert.equal(winner(response(), request), null);
  for (const apis of [{}, {api: 7}, {apis: [7]}, {api: 7, apis: [7]}]) {
    assert.equal(winner(response({...bid, ...apis}), request).markup, bid.adm);
  }
  assert.throws(() => winner(response(bid, bid), request));
  assert.throws(() => winner({...response(bid), id: 'other'}, request));
  for (const wrong of [{impid: 'other'}, {price: true}, {price: -1}, {exp: 0},
    {api: 6}, {apis: [7, 6]}, {api: 6, apis: [7]}, {api: 7, apis: [6]}, {apis: 7}, {api: '7'},
    {apis: ['7']}, {apis: Array(65).fill(7)},
    {burl: 'http://example.com'}, {nurl: 'javascript:void(0)'}]) {
    assert.throws(() => winner(response({...bid, ...wrong}), request));
  }
});

test('HTTP no-fill and rejection fixtures never bill', async t => {
  const server = await listen();
  t.after(() => server.close());
  const load = scenario => loadVideo({...options, endpoint: server.origin + '/openrtb/2.6/' + scenario}, new AbortController().signal);
  assert.equal(await load('no-fill'), null);
  for (const scenario of ['malformed', 'ambiguous', 'wrong-request-id']) await assert.rejects(load(scenario));
  assert.deepEqual(server.state.notices, []);
  assert.equal(server.state.requests[0].headers['x-openrtb-version'], '2.6');
});

test('cancelled load suppresses late responses and duplicate terminal callbacks', async t => {
  const server = await listen();
  t.after(() => server.close());
  const events = [];
  const ad = createTvBreak({...options, container: {contains: () => false, clientWidth: 1280, clientHeight: 720},
    content: {}, onEvent: event => events.push(event), endpoint: server.origin + '/openrtb/2.6/delayed?fixture=pod'});
  const loading = ad.load();
  ad.cancel();
  ad.cancel();
  assert.equal(await loading, false);
  assert.deepEqual(events, ['dismissed']);
  assert.deepEqual(server.state.notices, []);
  await assert.rejects(ad.load());
  assert.throws(() => ad.display());
});

test('two IMA creatives share a bill, release once and resume playing content', async t => {
  const server = await listen();
  t.after(() => server.close());
  const events = [], callbacks = new Map();
  let lastMarkup;
  const globals = {
    window: new EventTarget(), document: Object.assign(new EventTarget(), {hidden: false}),
    innerWidth: 1280, innerHeight: 720, getComputedStyle: () => ({visibility: 'visible', opacity: 1}),
    DOMParser: class {
      parseFromString() {
        const media = {textContent: 'video', getAttribute: () => 'video/mp4', hasAttribute: () => false};
        const linear = {querySelectorAll: () => [media], hasAttribute: () => false};
        const item = {localName: 'Ad', querySelector: name => name === 'InLine Linear' ? linear : null};
        return {documentElement: {localName: 'VAST', children: [item, item], querySelector: () => null}};
      }
    },
    google: {ima: {
      AdEvent: {Type: new Proxy({}, {get: (_, key) => key})},
      AdErrorEvent: {Type: {AD_ERROR: 'error'}},
      AdsManagerLoadedEvent: {Type: {ADS_MANAGER_LOADED: 'loaded'}},
      AdsRenderingSettings: class {},
      AdsRequest: class { setAdWillAutoPlay() {} setAdWillPlayMuted() {} },
      AdDisplayContainer: class { initialize() {} destroy() {} },
      AdsLoader: class {
        addEventListener(name, listener) { this[name] = listener; }
        requestAds(request) {
          lastMarkup = request.adsResponse;
          assert.match(request.adsResponse, /<AdVerifications>/);
          assert.match(request.adsResponse, /omid-verification[.]js/);
          this.loaded({getAdsManager: () => manager});
        }
        destroy() {}
      }
    }}
  };
  for (const [key, value] of Object.entries(globals)) {
    const descriptor = Object.getOwnPropertyDescriptor(globalThis, key);
    Object.assign(globalThis, {[key]: value});
    t.after(() => descriptor ? Object.defineProperty(globalThis, key, descriptor) : delete globalThis[key]);
  }
  let releases = 0, resumes = 0;
  const manager = {
    addEventListener(type, handler) { callbacks.set(type, handler); },
    init() {}, start() {}, destroy() { releases++; }
  };
  const container = {isConnected: true, contains: () => false, clientWidth: 1280, clientHeight: 720,
    getBoundingClientRect: () => ({width: 1280, height: 720, left: 0, top: 0, right: 1280, bottom: 720})};
  const content = {paused: false, isConnected: true, pause() { this.paused = true; }, async play() { resumes++; }};
  const ad = createTvBreak({...options, container, content, onEvent: name => events.push(name),
    endpoint: server.origin + '/openrtb/2.6/omid-pod'});
  assert.ok(await ad.load());
  assert.equal(server.state.notices.filter(n => n.kind === 'burl').length, 0);
  ad.display();
  for (const type of ['CONTENT_PAUSE_REQUESTED', 'STARTED', 'STARTED', 'COMPLETE', 'COMPLETE', 'STARTED',
    'COMPLETE', 'ALL_ADS_COMPLETED', 'ALL_ADS_COMPLETED', 'STARTED']) callbacks.get(type)();
  ad.destroy();
  assert.deepEqual(events, ['loaded', 'displayed', 'adCompleted', 'adCompleted', 'breakCompleted']);
  assert.equal(releases, 1);
  assert.equal(resumes, 1);
  for (let i = 0; i < 100 && server.state.notices.length < 2; i++) await new Promise(resolve => setTimeout(resolve, 10));
  assert.deepEqual(server.state.notices.map(n => n.kind).sort(), ['burl', 'nurl']);

  // Reuse the simulated player to check test mode against both live endpoint types.
  const attempted = [];
  t.mock.method(globalThis, 'fetch', async target => { attempted.push(target); throw new Error('Live request'); });
  for (const protocol of ['openrtb26', 'vast']) {
    const sampleEvents = [];
    const ad = createTvBreak({...options, container, content, onEvent: e => sampleEvents.push(e),
      endpoint: server.origin + '/private', protocol, testMode: true});
    assert.ok(await ad.load());
    ad.display();
    assert.match(lastMarkup, /engage-test[.]mp4/);
    assert.doesNotMatch(lastMarkup, /private|tv[.]demo/);
    for (const type of ['STARTED', 'COMPLETE', 'ALL_ADS_COMPLETED']) callbacks.get(type)();
    assert.deepEqual(sampleEvents, ['loaded', 'displayed', 'adCompleted', 'breakCompleted']);
  }
  await assert.rejects(loadVideo({testMode:'true', endpoint:server.origin}, new AbortController().signal), /boolean/);
  assert.deepEqual(attempted, []);
});

test('SDK shares the IMA download, isolates cancellation and retries a failed load', async t => {
  const server = await listen();
  t.after(() => server.close());
  const scripts = [];
  globalThis.document = {
    querySelector: () => scripts[0],
    createElement: () => Object.assign(new EventTarget(), {remove() { scripts.splice(scripts.indexOf(this), 1); }}),
    head: {append: script => scripts.push(script)}
  };
  globalThis.DOMParser = class {
    parseFromString() {
      const wrapper = {localName: 'Ad', querySelector: key => key === 'Wrapper'};
      return {documentElement: {localName: 'VAST', children: [wrapper], querySelector: () => null}};
    }
  };
  t.after(() => { delete globalThis.document; delete globalThis.DOMParser; delete globalThis.google; });
  const make = (scenario = 'omid-pod?optional=1', creativeTimeout = 3000) => createTvBreak({
    ...options, container: {contains: () => false, clientWidth: 1280, clientHeight: 720},
    content: {}, creativeTimeout, endpoint: server.origin + '/openrtb/2.6/' + scenario
  });
  async function scriptReady() {
    for (let i = 0; i < 200 && !scripts.length; i++) await new Promise(resolve => setTimeout(resolve, 5));
    assert.equal(scripts.length, 1);
    assert.equal(scripts[0].src, 'https://imasdk.googleapis.com/js/sdkloader/ima3.js');
    return scripts[0];
  }
  assert.equal(await make('no-fill').load(), false);
  assert.equal(scripts.length, 0);
  const failed = make().load();
  (await scriptReady()).dispatchEvent(new Event('error'));
  assert.equal(await failed, false);
  assert.equal(scripts.length, 0);
  assert.equal(await make('omid-pod?optional=1', 100).load(), false);
  assert.equal(scripts.length, 0);
  assert.deepEqual(server.state.notices, []);

  const first = make(), second = make();
  const a = first.load();
  const script = await scriptReady();
  const b = second.load();
  for (let i = 0; i < 200 && getEventListeners(script, 'load').length < 2; i++) {
    await new Promise(resolve => setTimeout(resolve, 5));
  }
  assert.equal(getEventListeners(script, 'load').length, 2);
  first.cancel();
  assert.equal(await a, false);
  assert.deepEqual(scripts, [script]);
  globalThis.google = {ima: {AdsLoader: class {}}};
  script.dispatchEvent(new Event('load'));
  assert.equal(await b, true);
  second.destroy();
  for (let i = 0; i < 100 && !server.state.notices.length; i++) await new Promise(resolve => setTimeout(resolve, 10));
  assert.deepEqual(server.state.notices.map(n => n.kind), ['nurl']);
});

test('program metadata is per break, allowlisted and distinct from the video element', async t => {
  const server = await listen();
  t.after(() => server.close());
  const data = {id: '007', title: 'A + B', series: 'Roads', season: 'S1', genre: 'Cars', episode: 0,
    contentRating: 'TV-G', lengthSeconds: 1200, liveStream: false, realTime: false, firstBroadcast: true,
    channel: {name: 'Drive', private: 'omit'}, network: {domain: 'example.org'}, producer: {name: 'Studio'},
    category: '8', categories: ['8', '16', ''], categoryTaxonomy: 6, language: 'en-US', context: 1,
    keywords: [' auto ', '', 'reviews'], productionQuality: 1, viewer: 'omit'};
  const ad = createTvBreak({...options, contentMetadata: data, content: {src: 'private'},
    container: {contains: () => false, clientWidth: 1280, clientHeight: 720},
    endpoint: server.origin + '/openrtb/2.6/no-fill'});
  data.channel.name = 'Next';
  data.categories.push('new');
  assert.equal(await ad.load(), false);
  const body = server.state.requests[0].body;
  assert.deepEqual(body.app.content, {id: '007', title: 'A + B', series: 'Roads', season: 'S1',
    genre: 'Cars', episode: 0, contentrating: 'TV-G', len: 1200, livestream: 0, realtime: 0, firstbroadcast: 1,
    channel: {name: 'Drive'}, network: {domain: 'example.org'}, producer: {name: 'Studio'}, cat: ['8', '16'],
    cattax: 6, langb: 'en-US', keywords: 'auto,reviews', context: 1, prodq: 1});
  assert.equal(body.imp[0].tagid, options.placementId);
  assert.equal(buildRequest({...options, contentMetadata: {lengthSeconds: -1, title: ' ', channel: {}}}).app.content, undefined);
  assert.deepEqual(buildRequest({...options, contentMetadata: {language: 'EN', liveStream: true}}).app.content,
    {language: 'en', livestream: 1});
});

test('VAST content query macros encode values and omit unavailable parameters', async t => {
  let received;
  t.mock.method(globalThis, 'fetch', async target => { received = target; return new Response(null, {status: 204}); });
  const tag = {endpoint: 'https://ads.example/video?id=[CONTENTID]&uri=%5BCONTENTURI%5D&cat=[CONTENTCAT]&keep=yes', protocol: 'vast'};
  const contentMetadata = {id: '007', idRegistry: 'example.org', url: 'https://example.org/show?a=1&b=a+b',
    categories: ['8', '16'], categoryTaxonomy: 6};
  await loadVideo({...tag, contentMetadata}, new AbortController().signal);
  const params = new URL(received).searchParams;
  assert.equal(params.get('id'), 'example.org 007');
  assert.equal(params.get('uri'), contentMetadata.url);
  assert.equal(params.get('cat'), '8,16');
  await loadVideo(tag, new AbortController().signal);
  assert.equal(received, 'https://ads.example/video?keep=yes');
});
