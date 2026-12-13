#!/usr/bin/env node
// Evaluate the shipped inline JavaScript, with deterministic async browser stubs.
// This does not contact a browser, upload photos, or mutate a real save.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

const root = process.env.PP_WEB_TEST_SOURCE_ROOT || path.resolve(__dirname, '..');
const { webcrypto, createHash } = require('node:crypto');
const compressed = require('node:zlib').gzipSync(Buffer.from('verified asset'));
const digest = b => createHash('sha256').update(b).digest('hex');
function segments(parts, fetch, env = {}, sizes = {}) {
  const context = { fetch, crypto: webcrypto, DecompressionStream, Blob, Response,
    AbortController, setTimeout, clearTimeout, ...env };
  const make = vm.runInNewContext(fs.readFileSync(path.join(__dirname, 'web_segments.js'), 'utf8') +
    '\nmakeSegmentLoader', context);
  return make({ 'index.wasm': { bytes: compressed.length, parts: parts.map(digest), ...sizes } });
}

const sizes = { partSize: 64, smallSize: 10 };
function sliceAt(url) {
  const i = Number(url.match(/-(\d+)\.bin$/)[1]) * sizes.smallSize;
  return compressed.subarray(i, i + sizes.smallSize);
}

test('a flowing segment renews the idle deadline and reports bytes before completion', async () => {
  const timers = new Set();
  let writer;
  const progress = {total: 1000};
  const load = segments([compressed], async () => new Response(new ReadableStream({
    start(controller) { writer = controller; },
  })), {
    setTimeout(fn, ms) { assert.equal(ms, 12000); timers.add(fn); return fn; },
    clearTimeout(fn) { timers.delete(fn); },
  }, sizes);
  const promise = load('index.wasm', progress, true, () => assert.fail('unexpected fallback'));
  await flush();
  let last = 0;
  for (let i = 0; i < compressed.length; i += 8) {
    const previous = [...timers][0];
    writer.enqueue(compressed.subarray(i, i + 8));
    await flush();
    assert.equal(timers.size, 1);
    assert.equal(timers.has(previous), false);
    assert.ok(progress.loaded > last && progress.loaded < progress.total);
    last = progress.loaded;
  }
  writer.close();
  assert.equal(await (await promise).text(), 'verified asset');
  assert.equal(timers.size, 0);
  assert.equal(progress.loaded, progress.total);
});

test('a stalled segment is aborted and rebuilt from verified smaller pieces', async () => {
  let idle;
  const calls = [];
  const load = segments([compressed], (url, opts) => {
    calls.push(url);
    if (url.startsWith('small/')) return Promise.resolve(new Response(sliceAt(url)));
    return new Promise((_, reject) => opts.signal.addEventListener('abort', () => reject(Error('idle'))));
  }, { setTimeout(fn) { idle = fn; }, clearTimeout() {} }, sizes);
  const result = load('index.wasm', {total: 100}, false, () => assert.fail('unexpected fallback'));
  idle();
  assert.equal(Buffer.from(await result).toString(), 'verified asset');
  assert.equal(calls.filter(x => x.startsWith('parts/')).length, 1);
  assert.equal(calls.length, 1 + Math.ceil(compressed.length / sizes.smallSize));
});

test('slow mode skips standard URLs, retries just the failed piece and checks the entire block', async () => {
  for (const corrupt of [false, true]) {
    const seen = [];
    const load = segments([compressed], async (url, opts) => {
      seen.push(url);
      if (url.endsWith('-1.bin') && opts.cache !== 'reload') return new Response('', {status:503});
      const data = Buffer.from(sliceAt(url));
      if (corrupt && url.endsWith('-2.bin')) data[0] ^= 1;
      return new Response(data);
    }, { location: {search:'?slow=1'}, URLSearchParams }, sizes);
    const result = await load('index.wasm', {total:100}, false, () => 'rejected');
    assert.equal(corrupt ? result : Buffer.from(result).toString(), corrupt ? 'rejected' : 'verified asset');
    assert.ok(seen.every(x => x.startsWith('small/')));
    assert.equal(seen.filter(x => x.endsWith('-0.bin')).length, 1);
    assert.equal(seen.filter(x => x.endsWith('-1.bin')).length, 2);
  }
});

test('small downloads overlap at most two blocks, then serialize new blocks on error', async () => {
  const parts = [];
  for (let i = 0; i < compressed.length; i += 8) parts.push(compressed.subarray(i, i + 8));
  for (const fail of [false, true]) {
    const active = new Set();
    let peak = 0, later = 0, retries = 0;
    const load = segments(parts, async (url, opts) => {
      const [, hash, n] = url.match(/^small\/([a-f0-9]+)-(\d+)\.bin$/);
      const i = parts.findIndex(b => digest(b) === hash);
      assert.ok(i >= 0);
      if (fail && !i && n === '0' && opts.cache !== 'reload') {
        retries++;
        return new Response('', {status:503});
      }
      active.add(i);
      peak = Math.max(peak, active.size);
      later = Math.max(later, [...active].filter(j => j > 1).length);
      await flush();
      active.delete(i);
      return new Response(parts[i].subarray(Number(n) * 4, Number(n) * 4 + 4));
    }, { location: {search:'?slow=1'}, URLSearchParams }, {partSize:8, smallSize:4});
    const result = await load('index.wasm', {total:100}, false, () => assert.fail('fallback'));
    assert.equal(Buffer.from(result).toString(), 'verified asset');
    assert.equal(peak, 2);
    assert.equal(later, fail ? 1 : 2);
    assert.equal(retries, Number(fail));
  }
});

test('the legacy whole-file path detects a truncated body before resolving WASM', async () => {
  const data = Buffer.from('whole-engine-test');
  let count = 0;
  const load = segments([compressed], async url => {
    assert.equal(url, 'index.wasm');
    return new Response(count++ ? data : data.subarray(0, 4));
  }, {DecompressionStream: undefined, ReadableStream}, sizes);
  const progress = {total:data.length};
  const get = () => load('index.wasm', progress, true, () => assert.fail('unexpected unmanaged fetch'));
  await assert.rejects(get(), /Truncated/);
  assert.ok(!progress.done);
  const response = await get();
  assert.equal(response.headers.get('content-type'), 'application/wasm');
  assert.equal(await response.text(), data.toString());
  assert.equal(progress.done, true);
});

test('a corrupt segment alone retries, ordered bytes reach the WASM stream', async () => {
  const chunks = [compressed.subarray(0, 8), compressed.subarray(8)];
  const calls = [];
  const load = segments(chunks, async (url, opts) => {
    const i = chunks.findIndex(b => url === 'parts/' + digest(b) + '.bin');
    calls.push([i, opts.cache]);
    return new Response(i === 0 && opts.cache === 'force-cache' ? 'bad' : chunks[i]);
  });
  const progress = { total: 14 };
  const r = await load('index.wasm', progress, true, () => assert.fail('unexpected fallback'));
  assert.equal(r.headers.get('content-type'), 'application/wasm');
  assert.equal(await r.text(), 'verified asset');
  assert.equal(progress.loaded, progress.total);
  assert.equal(progress.done, true);
  assert.deepEqual(calls, [[0, 'force-cache'], [1, 'force-cache'], [0, 'reload']]);
});

test('failed split downloads fall back once and leave subsequent Godot retries alone', async () => {
  let calls = 0;
  const load = segments([compressed], async () => { calls++; return new Response('', { status: 404 }); });
  for (let i = 0; i < 2; i++) assert.equal(await load('index.wasm', {}, true, () => 'original'), 'original');
  assert.equal(calls, 2);
});

test('full-file fallback cancels sibling segments without triggering fresh retries', async () => {
  const first = compressed.subarray(0, 8);
  const calls = [], aborted = [];
  const load = segments([first, compressed.subarray(8, 16), compressed.subarray(16)], (url, opts) => {
    calls.push(opts.cache);
    if (url === 'parts/' + digest(first) + '.bin') return Promise.resolve(new Response('', { status: 404 }));
    return new Promise((_, reject) => {
      opts.signal.addEventListener('abort', () => {
        aborted.push(url);
        reject(new Error('cancelled'));
      });
    });
  }, { setTimeout() {}, clearTimeout() {} });
  const value = await load('index.wasm', {}, true, () => {
    assert.equal(aborted.length, 2, 'release both connections before fetching the full file');
    return 'original';
  });
  await flush();
  assert.equal(value, 'original');
  assert.deepEqual(calls, ['force-cache', 'force-cache', 'force-cache', 'reload']);
});

test('unsupported browsers and unlisted URLs never download segments', async () => {
  const fail = () => assert.fail('unexpected fetch');
  const legacy = segments([compressed], fail, { DecompressionStream: undefined });
  assert.equal(await legacy('index.wasm', {}, true, () => 'original'), 'original');
  const load = segments([compressed], fail);
  assert.equal(await load('/recognize', {}, false, () => 'original'), 'original');
});

test('packs return the verified decompressed bytes as an ArrayBuffer', async () => {
  const load = segments([compressed], () => new Response(compressed));
  const data = await load('index.wasm', { total: 14 }, false, () => assert.fail('unexpected fallback'));
  assert.equal(Buffer.from(data).toString(), 'verified asset');
});
const gd = fs.readFileSync(path.join(root, 'game/scripts/main.gd'), 'utf8');
const html = fs.readFileSync(path.join(root, 'game/web_shell.html'), 'utf8').replace(/\r\n/g, '\n');
function inlineGdJs(name) {
  const start = gd.indexOf(`func ${name}(`);
  assert.ok(start >= 0, `missing ${name}`);
  const end = gd.indexOf('\nfunc ', start + 1);
  const fn = gd.slice(start, end < 0 ? undefined : end);
  const match = fn.match(/(?:JavaScriptBridge\.eval|_eval_upload_js)\("""([\s\S]*?)"""/);
  assert.ok(match, `missing inline JavaScript in ${name}`);
  return match[1];
}
const uploadJs = inlineGdJs('_web_pick_file');
const clearUploadJs = inlineGdJs('_web_clear_upload_session');
const pollUploadJs = inlineGdJs('_poll_upload_mailbox');
const importStart = html.indexOf("(function () {\n\tconst overlay = document.getElementById('pp-import-overlay');");
assert.ok(importStart >= 0, 'missing import shell IIFE');
const importJs = html.slice(importStart, html.indexOf('</script>', importStart));
const flush = () => new Promise(resolve => setImmediate(resolve));

test('early engine fetch is claimed once, verified and recovered even if the early response was bad', async () => {
  const earlyCode = html.match(/<script id="pp-early-download">([\s\S]*?)<\/script>/)[1]
    .replace('const earlyBlocks = [];', 'const earlyBlocks = ["' + digest(compressed) + '"];');
  for (const mode of ['normal', 'corrupt', 'failed', 'expired', 'slow', 'saveData', 'legacy']) {
    const calls = [], timers = new Set();
    const window = { crypto: webcrypto };
    const env = {
      window, URLSearchParams, location: { search: mode === 'slow' ? '?slow=1' : '' },
      navigator: { connection: { saveData: mode === 'saveData' } },
      Blob, AbortController, DecompressionStream: mode === 'legacy' ? undefined : DecompressionStream,
      setTimeout(fn, delay) { assert.equal(delay, 12000); timers.add(fn); return fn; },
      clearTimeout(fn) { timers.delete(fn); },
    };
    const fetch = async (url, options) => {
      calls.push(url);
      assert.equal(options.credentials, 'omit');
      if (url.startsWith('small/')) return new Response(sliceAt(url));
      if (mode === 'failed') throw Error('early network error');
      return new Response(mode === 'corrupt' ? Buffer.alloc(compressed.length) : compressed);
    };
    vm.runInNewContext(earlyCode, { ...env, fetch });
    if (['slow', 'saveData', 'legacy'].includes(mode)) {
      assert.equal(calls.length, 0);
      continue;
    }
    assert.deepEqual(calls, ['parts/' + digest(compressed) + '.bin']);
    if (mode === 'expired') {
      const item = window.__PP_earlyBlocks.get(calls[0]);
      item.timer();
      assert.ok(item.abort.signal.aborted);
      assert.equal(window.__PP_earlyBlocks.size, 0);
      continue;
    }
    const result = await segments([compressed], fetch, env, sizes)('index.wasm', {total:100}, false,
      () => assert.fail('unexpected full file fallback'));
    assert.equal(Buffer.from(result).toString(), 'verified asset');
    assert.equal(calls.filter(x => x.startsWith('parts/')).length, 1);
    assert.equal(calls.length, mode === 'normal' ? 1 : 1 + Math.ceil(compressed.length / sizes.smallSize));
    assert.equal(window.__PP_earlyBlocks.size, 0);
    assert.equal(timers.size, 0);
  }
});

function bootHarness(environment = {}, prepare) {
  const start = html.indexOf("(function () {\n\tconst statusOverlay = ");
  assert.ok(start > 0 && start < importStart);
  const elements = new Map();
  function getElementById(id) {
    if (!elements.has(id)) {
      const tag = html.match(new RegExp('<[^>]+\\bid="' + id + '"[^>]*>'))?.[0] || '';
      elements.set(id, {
        hidden: /\shidden(?:[\s=>]|$)/.test(tag), style: {}, dataset: {}, isConnected: true, focus() {}, classList: { add() {} }, appendChild() {}, remove() {}, removeAttribute() {},
        addEventListener(event, cb) { this[event] = cb; },
      });
    }
    return elements.get(id);
  }
  let reloads = 0;
  const context = {
    document: { getElementById, createTextNode: text => text, createElement: () => ({}) },
    console: { error() {} }, window: { location: { reload() { reloads += 1; } }, __pp_upload_session: { cleanup: environment.uploadCleanup } },
    ...environment,
  };
  const fixture = prepare?.(context);
  vm.runInNewContext(html.slice(start, importStart), context);
  return { ...fixture, getElementById, retry: getElementById('pp-boot-retry'), reloads: () => reloads };
}

test('a missing engine script leaves a visible retry and one click reloads', () => {
  const { retry, getElementById, reloads } = bootHarness();
  assert.equal(retry.hidden, false);
  assert.match(getElementById('pp-status').textContent, /引擎未能加载/);
  assert.equal(reloads(), 0);
  retry.click();
  assert.equal(reloads(), 1);
});

test('an unsupported browser shows a terminal explanation instead of a stalled download', () => {
  for (const feature of ['WebGL2', 'WebAssembly']) {
    class Engine {
      static getMissingFeatures() { return [feature]; }
      startGame() { assert.fail('unsupported environments must not start the engine'); }
    }
    const { getElementById: el, retry, reloads } = bootHarness({
      Engine, GODOT_CONFIG: {}, GODOT_THREADS_ENABLED: false,
      setTimeout() {}, clearTimeout() {}, navigator: {},
    });
    assert.equal(el('pp-bar').hidden, true, 'the download bar must disappear');
    assert.equal(el('pp-boot-hint').hidden, true, 'the loading/retry promise must disappear');
    assert.equal(el('pp-status').hidden, true);
    assert.equal(el('pp-fail').hidden, false);
    assert.doesNotMatch(el('pp-fail').textContent, /WebGL2|WebAssembly/, 'raw feature names belong in details');
    assert.equal(el('pp-boot-details').hidden, false);
    assert.match(el('pp-boot-error').textContent, new RegExp(feature));
    assert.equal(el('pp-boot-mode').hidden, true, 'slow downloads cannot fix unsupported features');
    assert.equal(retry.hidden, true);
    assert.equal(reloads(), 0);
  }
});

test('a failed resource download retains recovery controls but removes loading promises', async () => {
  let rejectBoot;
  class Engine {
    static getMissingFeatures() { return []; }
    startGame() { return new Promise((resolve, reject) => { rejectBoot = reject; }); }
  }
  const { getElementById: el, retry, reloads } = bootHarness({
    Engine, GODOT_CONFIG: {}, GODOT_THREADS_ENABLED: false,
    setTimeout() {}, clearTimeout() {},
  });
  rejectBoot('Failed to fetch');
  await flush();
  assert.equal(el('pp-bar').hidden, true);
  assert.equal(el('pp-boot-hint').hidden, true);
  assert.match(el('pp-fail').textContent, /网络|重试/);
  assert.doesNotMatch(el('pp-fail').textContent, /Failed to fetch/);
  assert.equal(el('pp-boot-error').textContent, 'Failed to fetch');
  assert.equal(el('pp-boot-mode').hidden, false);
  assert.equal(retry.hidden, false);
  assert.equal(reloads(), 0);
});

test('graphics loss waits for save confirmation, ignores late boot success and never auto-reloads', async () => {
  let finish, notify;
  class Engine {
    static getMissingFeatures() { return []; }
    startGame() { return new Promise(resolve => { finish = resolve; }); }
  }
  class MutationObserver {
    constructor(callback) { notify = callback; }
    observe() {}
  }
  for (const code of ['context', 'shader']) {
    const config = {};
    let cleanups = 0;
    const { retry, getElementById, reloads } = bootHarness({
      uploadCleanup: () => { cleanups++; },
      Engine, GODOT_CONFIG: config, GODOT_THREADS_ENABLED: false, MutationObserver,
      setTimeout() {}, clearTimeout() {},
    });
    const status = getElementById('pp-save-status');
    status.dataset.state = 'pending';
    config.onPrintError('unrelated warning');
    assert.equal(retry.hidden, true);
    if (code === 'context') {
      getElementById('canvas').webglcontextlost({preventDefault() {}, stopImmediatePropagation() {}});
    } else {
      config.onPrintError('Fragment shader active uniforms exceed GL_MAX_FRAGMENT_UNIFORM_VECTORS (261)');
    }
    assert.equal(cleanups, 1, 'the recovery overlay releases the camera and the picker');
    finish();
    await Promise.resolve();
    assert.equal(retry.hidden, false);
    assert.equal(retry.disabled, true);
    assert.match(getElementById('pp-boot-title').textContent, /画面已中断/);
    status.dataset.state = code === 'context' ? 'saved' : 'unconfirmed';
    notify();
    assert.equal(retry.disabled, false);
    assert.match(getElementById('pp-boot-hint').textContent, code === 'context' ? /已保存/ : /可能丢失/);
    assert.equal(reloads(), 0);
    retry.click();
    assert.equal(reloads(), 1);
  }
});

test('a stalled game download offers a manual retry and can still finish', async () => {
  let timer, progress, complete;
  class Engine {
    static getMissingFeatures() { return []; }
    startGame(options) {
      progress = options.onProgress;
      return new Promise(resolve => { complete = resolve; });
    }
  }
  const { retry, reloads } = bootHarness({
    Engine, GODOT_CONFIG: {}, GODOT_THREADS_ENABLED: false,
    setTimeout(fn, delay) { if (delay === 30000) timer = fn; return fn; },
    clearTimeout(id) { if (id === timer) timer = null; },
  });
  progress(2, 40);
  const atTwo = timer;
  progress(2, 40);
  assert.equal(timer, atTwo);
  timer();
  assert.equal(retry.hidden, false);
  assert.equal(reloads(), 0);
  progress(3, 40);
  assert.equal(retry.hidden, true);
  assert.notEqual(timer, atTwo);
  timer();
  complete();
  await flush();
  assert.equal(timer, null);
  assert.equal(retry.hidden, true);
  assert.equal(reloads(), 0);
});

function uploadHarness(options = {}) {
  const nodes = new Map(), requests = [], received = [], closed = [], images = [], urls = [], canvases = [];
  const window = {};
  let token = 0, scriptedClicks = 0;
  function element(tag, id = '') {
    const classes = new Set(), listeners = new Map();
    return { tag, id, style: {}, attributes: {}, files: [], parentNode: null,
      classList: { add(x) { classes.add(x); }, remove(x) { classes.delete(x); }, contains(x) { return classes.has(x); } },
      setAttribute(key, value) { this.attributes[key] = value; },
      getAttribute(key) { return this.attributes[key] ?? null; },
      appendChild(el) { el.parentNode = this; nodes.set(el.id, el); },
      contains(el) { for (let n = el; n; n = n.parentNode) if (n === this) return true; return false; },
      focus() { document.activeElement = this; },
      blur() { if (document.activeElement === this) document.activeElement = null; },
      click() { scriptedClicks += 1; },
      remove() { this.parentNode = null; if (nodes.get(this.id) === this) nodes.delete(this.id); },
      addEventListener(name, cb) { if (!listeners.has(name)) listeners.set(name, new Set()); listeners.get(name).add(cb); },
      removeEventListener(name, cb) { listeners.get(name)?.delete(cb); },
      dispatch(name, extra = {}) { for (const cb of [...(listeners.get(name) || [])]) cb({ target: this, preventDefault() {}, ...extra }); },
    };
  }
  const document = {
    ...element('document'), activeElement: null,
    getElementById(id) { return nodes.get(id) || null; },
    body: element('body'), head: element('head'),
    createElement(tag) {
      if (tag === 'input' || tag === 'link') return element(tag);
      const canvas = {
        getContext() { const canvas = this; return { drawImage(bitmap) { canvas.bitmap = bitmap; } }; },
        toDataURL(type, quality) { this.encoding = { type, quality }; return 'data:image/jpeg;base64,' + this.bitmap.label; },
      };
      canvases.push(canvas); return canvas;
    },
  };
  for (const id of ['pp-photo-overlay', 'pp-photo-input-slot', 'pp-photo-cancel', 'pp-photo-status', 'pp-photo-help', 'pp-photo-title', 'pp-cam-use', 'canvas']) {
    if (id === 'canvas' || html.includes(`id="${id}"`)) nodes.set(id, element(id === 'canvas' ? 'canvas' : 'div', id));
  }
  if (nodes.has('pp-photo-overlay')) {
    for (const id of ['pp-photo-input-slot', 'pp-photo-cancel', 'pp-photo-status']) nodes.get(id).parentNode = nodes.get('pp-photo-overlay');
  }
  class Image {
    constructor() { images.push(this); this.naturalWidth = 0; this.naturalHeight = 0; }
    set src(value) { this.url = value; this.queuedLoad = this.onload; this.queuedError = this.onerror; }
    removeAttribute(name) { if (name === 'src') { this.url = ''; this.sourceRemoved = true; } }
  }
  const environment = { window, document, Image,
    URL: class extends URL {
      static createObjectURL(file) { const value = 'blob:local-' + urls.length; urls.push({ value, file, revoked: 0 }); return value; }
      static revokeObjectURL(value) { const record = urls.find(url => url.value === value); assert.ok(record); record.revoked += 1; }
    },
  };
  if (!options.noBitmap) environment.createImageBitmap = (file, options) => new Promise((resolve, reject) => requests.push({ file, options, resolve, reject }));
  const context = vm.createContext(environment);
  const consumers = new Map();
  function clear() { token += 1; vm.runInContext(clearUploadJs, context); }
  function poll() {
    const raw = vm.runInContext(pollUploadJs, context);
    if (!raw) return;
    const event = JSON.parse(raw);
    if (event.token !== String(token)) return;
    const consumer = consumers.get(token);
    received.push({ label: consumer.label, value: event.payload });
    clear();
    if (consumer.afterReceive) consumer.afterReceive();
  }
  function begin(label, afterReceive) {
    clear();
    consumers.set(token, { label, afterReceive });
    const opened = vm.runInContext(uploadJs.replace('%d', String(token))
      .replace('%s', JSON.stringify('https://example.org/recognize')), context);
    const input = nodes.get('pp_file_input');
    return {
      input, opened, token: String(token),
      async select(name = label + '.jpg', type = 'image/jpeg') {
        input.files = [{ name, type }]; await input.onchange();
        if (options.autoPoll !== false) poll();
      },
      cancel() { if (input.oncancel) input.oncancel(); else clear(); if (options.autoPoll !== false) poll(); },
    };
  }
  function resolve(request, label = request.file.name, width = 100, height = 100) {
    request.resolve({ label, width, height, close() { closed.push(label); } });
  }
  function resolveImage(img, label = 'image-fallback', width = 100, height = 100) {
    img.label = label; img.naturalWidth = width; img.naturalHeight = height; img.queuedLoad();
  }
  function failImage(img) { img.queuedError(); }
  return { window, document, nodes, requests, received, closed, images, urls, canvases, begin, clear, poll, resolve, resolveImage, failImage, get scriptedClicks() { return scriptedClicks; } };
}

test('only file picker clicks preconnect, without posting an image', () => {
  const h = uploadHarness();
  const hints = [];
  h.document.head.appendChild = el => hints.push(el);
  const session = h.begin('cat');
  assert.equal(hints.length, 0);
  session.input.dispatch('click');
  session.input.dispatch('click');
  assert.equal(hints.length, 1);
  assert.equal(hints[0].rel, 'preconnect');
  assert.equal(hints[0].href, 'https://example.org');
  assert.equal(h.requests.length, 0);
  session.cancel();
});

function importHarness() {
  const nodes = new Map(), readers = [], window = { __PP_localPartners: 0 };
  function node(id) {
    if (nodes.has(id)) return nodes.get(id);
    const classes = new Set();
    const n = { id, listeners: {}, value: '', files: [],
      classList: { add(x) { classes.add(x); }, remove(x) { classes.delete(x); }, contains(x) { return classes.has(x); } },
      contains() { return false; }, setAttribute() {}, blur() {}, focus() {},
      addEventListener(name, cb) { n.listeners[name] = cb; },
    };
    nodes.set(id, n); return n;
  }
  class FileReader {
    constructor() { readers.push(this); this.readyState = 0; this.abortCount = 0; }
    readAsText(file) {
      if (file.throwOnRead) throw new Error('read failed');
      this.file = file; this.readyState = 1;
      // Keep queued handler references to test stale events even after abort.
      this.queuedLoad = this.onload; this.queuedError = this.onerror;
    }
    abort() { this.abortCount += 1; this.readyState = 2; if (this.onabort) this.onabort(); }
  }
  vm.runInNewContext(importJs, { window, document: { getElementById: node, activeElement: null, addEventListener() {} }, FileReader, console });
  window.__PP_setImportEntryEnabled(true);
  function begin() { assert.equal(window.__PP_beginImportSave(), 'ok'); }
  function select(name = 'save.json', size = 1024, extra = {}) {
    node('pp-import-input').files = [{ name, type: 'application/json', size, ...extra }];
    node('pp-import-input').listeners.change();
    return readers[readers.length - 1];
  }
  function complete(reader, text = '{"format":"pixel-partner-save"}') {
    reader.result = text; reader.readyState = 2; reader.queuedLoad();
  }
  function fail(reader) { reader.readyState = 2; reader.queuedError(); }
  function state() { return { event: window.__pp_import_event, payload: window.__pp_import_payload, open: window.__PP_importOverlayOpen() }; }
  return { window, readers, begin, select, complete, fail, state, node };
}

test('photo overlay blocks canvas pointer events until cleanup', async () => {
  const h = uploadHarness();
  const canvas = h.nodes.get('canvas');
  h.begin('A');
  assert.equal(canvas.classList.contains('pp-overlay-block'), true);
  h.clear();
  assert.equal(canvas.classList.contains('pp-overlay-block'), false);
  assert.equal(h.nodes.get('pp-photo-overlay').classList.contains('open'), false);
});

test('normal upload delivers its own photo once and releases its bitmap', async () => {
  const h = uploadHarness(), pending = h.begin('A').select();
  h.resolve(h.requests[0], 'photo-A'); await pending;
  assert.deepEqual(h.received, [{ label: 'A', value: 'photo-A' }]);
  assert.deepEqual(h.closed, ['photo-A']);
  assert.equal(h.window.__pp_upload_session, undefined);
  assert.equal(h.window.__pp_upload_mailbox, undefined);
});

test('A decode finishing before B cannot deliver to or clear B', async () => {
  const h = uploadHarness(), a = h.begin('A').select(), b = h.begin('B').select();
  const sessionB = h.window.__pp_upload_session;
  h.resolve(h.requests[0], 'photo-A'); await a;
  assert.deepEqual(h.received, []);
  assert.equal(h.window.__pp_upload_session, sessionB);
  h.resolve(h.requests[1], 'photo-B'); await b;
  assert.deepEqual(h.received, [{ label: 'B', value: 'photo-B' }]);
  assert.ok(h.closed.includes('photo-A'));
});

test('B decode finishing before A only delivers B', async () => {
  const h = uploadHarness(), a = h.begin('A').select(), b = h.begin('B').select();
  h.resolve(h.requests[1], 'photo-B'); await b;
  h.resolve(h.requests[0], 'photo-A'); await a;
  assert.deepEqual(h.received, [{ label: 'B', value: 'photo-B' }]);
});

test('leaving capture cancels a pending image result', async () => {
  const h = uploadHarness(), a = h.begin('A').select();
  h.clear(); h.resolve(h.requests[0], 'photo-A'); await a;
  assert.deepEqual(h.received, []);
  assert.ok(h.closed.includes('photo-A'));
});

test('stale decode errors cannot be reported to a new upload', async () => {
  const h = uploadHarness(), a = h.begin('A').select(), b = h.begin('B').select();
  const sessionB = h.window.__pp_upload_session;
  h.requests[0].reject(new Error('old primary failed')); await flush();
  const fallbackA = h.requests.find(r => r.file.name === 'A.jpg' && !r.options);
  if (fallbackA) fallbackA.reject(new Error('old fallback failed'));
  await a;
  assert.deepEqual(h.received, []);
  assert.equal(h.window.__pp_upload_session, sessionB);
  h.resolve(h.requests[1], 'photo-B'); await b;
  assert.deepEqual(h.received, [{ label: 'B', value: 'photo-B' }]);
});

test('current upload retains the createImageBitmap compatibility fallback', async () => {
  const h = uploadHarness(), a = h.begin('A').select();
  h.requests[0].reject(new Error('options unsupported')); await flush();
  assert.equal(h.requests.length, 2);
  h.resolve(h.requests[1], 'fallback-A'); await a;
  assert.deepEqual(h.received, [{ label: 'A', value: 'fallback-A' }]);
});

test('current decode error is delivered once and clears only its session', async () => {
  const h = uploadHarness(), a = h.begin('A').select();
  h.requests[0].reject(new Error('bad image')); await flush();
  h.requests[1].reject(new Error('bad fallback')); await flush();
  h.failImage(h.images[0]); await a;
  assert.deepEqual(h.received, [{ label: 'A', value: '__ERR_DECODE__' }]);
  assert.equal(h.window.__pp_upload_session, undefined);
  assert.equal(h.window.__pp_upload_mailbox, undefined);
});

test('unsupported HEIC and empty file selection do not leave a callback', async () => {
  const h = uploadHarness(), a = h.begin('A').select('A.heic', 'image/heic');
  h.requests[0].reject(new Error('HEIC bitmap unsupported')); await flush();
  h.requests[1].reject(new Error('HEIC fallback bitmap unsupported')); await flush();
  h.failImage(h.images[0]); await a;
  assert.deepEqual(h.received, [{ label: 'A', value: '__ERR_HEIC__' }]);
  assert.equal(h.urls[0].revoked, 1);
  assert.equal(h.images[0].sourceRemoved, true);
  const picker = h.begin('B'); picker.input.files = []; await picker.input.onchange(); h.poll();
  assert.equal(h.window.__pp_upload_session, undefined);
  assert.equal(h.window.__pp_upload_mailbox, undefined);
});

test('consuming a photo and opening a new picker cannot be cleaned by its predecessor', async () => {
  const h = uploadHarness(); let pickerB;
  const a = h.begin('A', () => { pickerB = h.begin('B'); }).select();
  h.resolve(h.requests[0], 'photo-A'); await a;
  assert.ok(h.window.__pp_upload_session);
  const b = pickerB.select(); h.resolve(h.requests[1], 'photo-B'); await b;
  assert.deepEqual(h.received, [{ label: 'A', value: 'photo-A' }, { label: 'B', value: 'photo-B' }]);
});



test('browser-supported HEIC is decoded and normalized instead of being rejected by suffix', async () => {
  const h = uploadHarness(), a = h.begin('A').select('iphone.HEIC', 'image/heic');
  h.resolve(h.requests[0], 'supported-HEIC', 6000, 4000); await a;
  assert.deepEqual(h.received, [{ label: 'A', value: 'supported-HEIC' }]);
  assert.equal(h.canvases[0].width, 1280); assert.equal(h.canvases[0].height, 853);
  assert.deepEqual(h.canvases[0].encoding, { type: 'image/jpeg', quality: 0.85 });
  assert.deepEqual(h.closed, ['supported-HEIC']);
});

test('HEIC falls back to Image decoding and releases its object URL after JPEG normalization', async () => {
  const h = uploadHarness(), a = h.begin('A').select('iphone.heic', 'image/heic');
  h.requests[0].reject(new Error('bitmap HEIC unsupported')); await flush();
  h.requests[1].reject(new Error('bitmap fallback unsupported')); await flush();
  h.resolveImage(h.images[0], 'image-HEIC', 4000, 6000); await a;
  assert.deepEqual(h.received, [{ label: 'A', value: 'image-HEIC' }]);
  assert.equal(h.canvases[0].width, 853); assert.equal(h.canvases[0].height, 1280);
  assert.deepEqual(h.canvases[0].encoding, { type: 'image/jpeg', quality: 0.85 });
  assert.equal(h.urls[0].revoked, 1); assert.equal(h.images[0].sourceRemoved, true);
});

test('browsers without createImageBitmap can still read a photo with Image', async () => {
  const h = uploadHarness({ noBitmap: true }), a = h.begin('A').select();
  assert.equal(h.requests.length, 0);
  h.resolveImage(h.images[0], 'old-browser-photo'); await a;
  assert.deepEqual(h.received, [{ label: 'A', value: 'old-browser-photo' }]);
  assert.equal(h.urls[0].revoked, 1);
});

test('cancelled Image fallback settles promptly and queued old load/error cannot touch a new session', async () => {
  const h = uploadHarness({ noBitmap: true }), a = h.begin('A').select();
  const oldImage = h.images[0];
  h.nodes.get('pp-photo-cancel').dispatch('click'); h.poll(); await a;
  assert.equal(h.urls[0].revoked, 1); assert.equal(oldImage.sourceRemoved, true);
  const b = h.begin('B').select();
  h.resolveImage(oldImage, 'stale-image'); h.failImage(oldImage);
  assert.equal(h.nodes.get('pp-photo-overlay').classList.contains('open'), true);
  assert.deepEqual(h.received, [{ label: 'A', value: '__CANCEL_PICKER__' }]);
  assert.equal(h.urls[1].revoked, 0);
  h.resolveImage(h.images[1], 'current-image'); await b;
  assert.deepEqual(h.received, [{ label: 'A', value: '__CANCEL_PICKER__' }, { label: 'B', value: 'current-image' }]);
  assert.equal(h.urls[0].revoked, 1); assert.equal(h.urls[1].revoked, 1);
});

test('Image load followed by screen exit before encode cannot leak or deliver its photo', async () => {
  const h = uploadHarness({ noBitmap: true }), a = h.begin('A').select();
  h.resolveImage(h.images[0], 'cancel-before-encode'); h.clear(); await a;
  assert.deepEqual(h.received, []);
  assert.equal(h.urls[0].revoked, 1); assert.equal(h.images[0].sourceRemoved, true);
  assert.equal(h.canvases.length, 0);
});

test('photo entry opens a visible native input without synthesizing a click or forcing camera capture', () => {
  const h = uploadHarness(), picker = h.begin('A');
  assert.equal(h.scriptedClicks, 0, 'opening the layer must not consume/forward a canvas activation');
  assert.equal(h.nodes.get('pp-photo-overlay')?.classList.contains('open'), true);
  assert.equal(picker.input.parentNode?.id, 'pp-photo-input-slot');
  assert.notEqual(picker.input.style.display, 'none');
  assert.equal(picker.input.getAttribute('capture'), null, 'gallery and camera stay available in the native chooser');
  assert.match(picker.input.accept, /image\/\*/); assert.match(picker.input.accept, /\.heic/);
  assert.match(html, /<label[^>]*id="pp-photo-label"[^>]*for="pp_file_input"/);
  assert.match(html, /#pp_file_input\s*\{[^}]*display:\s*block/);
});

test('local pattern photo reuses the picker without recognition or stale instructions', () => {
  const h = uploadHarness();
  const help = h.nodes.get('pp-photo-help'), use = h.nodes.get('pp-cam-use');
  help.textContent = 'Kimi'; use.textContent = '确认识别';
  const picker = h.begin('pattern');
  const previous = h.window.__pp_upload_session;
  previous.useLocally();
  assert.equal(previous.localOnly, true);
  assert.match(help.textContent, /不上传/);
  assert.equal(use.textContent, '使用照片');
  picker.input.dispatch('click');
  assert.equal(h.nodes.has(''), false, 'no recognition preconnect for a local photo');
  picker.cancel();
  assert.equal(help.textContent, 'Kimi');
  assert.equal(use.textContent, '确认识别');
  h.begin('ordinary');
  previous.useLocally();
  assert.equal(help.textContent, 'Kimi');
  assert.equal(h.window.__pp_upload_session.localOnly, undefined);
});

test('explicit cancel closes the photo layer, consumes its token and permits a fresh picker', () => {
  const h = uploadHarness(); h.begin('A');
  h.nodes.get('pp-photo-status').textContent = '正在读取照片…';
  h.nodes.get('pp-photo-cancel').dispatch('click'); h.poll();
  assert.equal(h.nodes.get('pp-photo-overlay').classList.contains('open'), false);
  assert.equal(h.window.__pp_upload_session, undefined);
  assert.equal(h.window.__pp_upload_mailbox, undefined);
  assert.deepEqual(h.received, [{ label: 'A', value: '__CANCEL_PICKER__' }]);
  const next = h.begin('B');
  assert.ok(next.input); assert.equal(h.nodes.get('pp-photo-overlay').classList.contains('open'), true);
  assert.equal(h.nodes.get('pp-photo-status').textContent, '', 'fresh picker clears stale progress and leaves instructions to the label and hint');
});

test('native file-dialog cancel and Escape release only their current photo session', () => {
  const h = uploadHarness(); h.begin('A').cancel();
  h.begin('B'); h.document.dispatch('keydown', { key: 'Escape' }); h.poll();
  assert.deepEqual(h.received, [{ label: 'A', value: '__CANCEL_PICKER__' }, { label: 'B', value: '__CANCEL_PICKER__' }]);
  assert.equal(h.nodes.get('pp-photo-overlay').classList.contains('open'), false);
  assert.equal(h.window.__pp_upload_session, undefined);
  assert.equal(h.window.__pp_upload_mailbox, undefined);
});

test('cancel during decode and reopen cannot deliver the cancelled result or close the new layer', async () => {
  const h = uploadHarness(), a = h.begin('A').select();
  h.nodes.get('pp-photo-cancel').dispatch('click'); h.poll();
  const b = h.begin('B');
  h.resolve(h.requests[0], 'old-A'); await a;
  assert.equal(h.nodes.get('pp-photo-overlay').classList.contains('open'), true);
  assert.deepEqual(h.received, [{ label: 'A', value: '__CANCEL_PICKER__' }]);
  assert.equal(h.nodes.get('pp_file_input'), b.input);
  assert.ok(h.closed.includes('old-A'));
});

test('leaving the game source screen closes the layer and removes all photo listeners', () => {
  const h = uploadHarness(); h.begin('A'); h.clear();
  h.nodes.get('pp-photo-cancel').dispatch('click'); h.poll();
  h.document.dispatch('keydown', { key: 'Escape' }); h.poll();
  assert.deepEqual(h.received, []);
  assert.equal(h.nodes.get('pp-photo-overlay').classList.contains('open'), false);
  assert.equal(h.nodes.has('pp_file_input'), false);
});

test('duplicate change events do not decode the same selection twice', async () => {
  const h = uploadHarness(), a = h.begin('A'), pending = a.select();
  assert.equal(a.input.disabled, true);
  await a.select(); assert.equal(h.requests.length, 1);
  h.resolve(h.requests[0], 'photo-A'); await pending;
  assert.deepEqual(h.received, [{ label: 'A', value: 'photo-A' }]);
});

test('missing photo shell returns an explicit open failure without leaving a session', () => {
  const h = uploadHarness(); h.nodes.delete('pp-photo-overlay'); const result = h.begin('A');
  assert.equal(result.opened, 'missing');
  assert.deepEqual(h.received, []);
  assert.equal(h.window.__pp_upload_session, undefined);
  assert.equal(h.window.__pp_upload_mailbox, undefined);
});


test('photo result is queued with its token and is consumed only once by polling', async () => {
  const h = uploadHarness({ autoPoll: false }), picker = h.begin('A'), a = picker.select();
  h.resolve(h.requests[0], 'mailbox-photo'); await a;
  assert.deepEqual(h.received, [], 'decoder must not call into a Godot callback');
  assert.deepEqual(JSON.parse(JSON.stringify(h.window.__pp_upload_mailbox)), { token: picker.token, payload: 'mailbox-photo' });
  assert.equal(h.window.__pp_upload_session, undefined);
  h.poll(); h.poll();
  assert.deepEqual(h.received, [{ label: 'A', value: 'mailbox-photo' }]);
  assert.equal(h.window.__pp_upload_mailbox, undefined);
});

test('reopening before an old result is polled discards that result', async () => {
  const h = uploadHarness({ autoPoll: false }), a = h.begin('A').select();
  h.resolve(h.requests[0], 'unconsumed-A'); await a;
  const b = h.begin('B'); h.poll();
  assert.deepEqual(h.received, []);
  assert.equal(h.nodes.get('pp_file_input'), b.input);
  assert.equal(h.nodes.get('pp-photo-overlay').classList.contains('open'), true);
});

test('existing partners require explicit approval of the current file only', () => {
  const h = importHarness();
  h.window.__PP_localPartners = 2;
  h.begin();
  const button = h.node('pp-import-replace');
  h.complete(h.select('one.json'), 'one');
  assert.deepEqual(h.state(), { event: '', payload: '', open: '1' });
  assert.match(h.node('pp-import-review').textContent, /2 只伙伴.*one\.json/);
  const stale = button.onclick;
  const second = h.select('two.json');
  assert.equal(button.hidden, true);
  h.complete(second, 'two');
  stale();
  assert.equal(h.state().event, '');
  const cancelled = button.onclick;
  h.window.__PP_cancelImportSave();
  cancelled();
  assert.deepEqual(h.state(), {event:'cancel',payload:'',open:'0'});
  h.begin();
  h.complete(h.select('three.json'), 'three');
  cancelled();
  assert.equal(h.state().event, '');
  button.onclick();
  assert.deepEqual(h.state(), { event: 'ok', payload: 'three', open: '0' });
  assert.equal(button.onclick, null);
});

test('normal import preserves a realistic exported JSON payload including photos', () => {
  const h = importHarness();
  const bundle = JSON.stringify({ format: 'pixel-partner-save', version: 1, save: { pets: [{ name: '猫·纯黑' }] }, uploads: { 'pet_1.jpg': Buffer.alloc(65536, 17).toString('base64') } });
  h.begin(); const reader = h.select('pixel-partner-save.json', Buffer.byteLength(bundle));
  h.complete(reader, bundle);
  assert.deepEqual(h.state(), { event: 'ok', payload: bundle, open: '0' });
});

test('cancel/reopen: old load before new load is ignored and old reader is aborted', () => {
  const h = importHarness(); h.begin(); const a = h.select('A.json');
  h.window.__PP_cancelImportSave(); h.begin(); const b = h.select('B.json');
  h.complete(a, 'OLD_A');
  assert.deepEqual(h.state(), { event: '', payload: '', open: '1' });
  assert.equal(a.abortCount, 1);
  h.complete(b, 'NEW_B');
  assert.deepEqual(h.state(), { event: 'ok', payload: 'NEW_B', open: '0' });
});

test('cancel/reopen: old load after new load cannot overwrite the current result', () => {
  const h = importHarness(); h.begin(); const a = h.select('A.json');
  h.window.__PP_cancelImportSave(); h.begin(); const b = h.select('B.json');
  h.complete(b, 'NEW_B'); h.complete(a, 'OLD_A');
  assert.deepEqual(h.state(), { event: 'ok', payload: 'NEW_B', open: '0' });
});

test('old read errors after cancel/reopen cannot cancel the new dialog', () => {
  const h = importHarness(); h.begin(); const a = h.select('A.json');
  h.window.__PP_cancelImportSave(); h.begin();
  h.fail(a);
  assert.deepEqual(h.state(), { event: '', payload: '', open: '1' });
});

test('reopening directly and selecting twice in one dialog both abort previous reads', () => {
  const h = importHarness(); h.begin(); const a = h.select('A.json');
  h.begin(); const b = h.select('B.json'), c = h.select('C.json');
  h.complete(a, 'OLD_A'); h.complete(b, 'OLD_B');
  assert.deepEqual(h.state(), { event: '', payload: '', open: '1' });
  assert.equal(a.abortCount, 1); assert.equal(b.abortCount, 1);
  h.complete(c, 'NEW_C');
  assert.deepEqual(h.state(), { event: 'ok', payload: 'NEW_C', open: '0' });
});

test('cancelled read without reopening cannot emit a success event', () => {
  const h = importHarness(); h.begin(); const a = h.select();
  h.window.__PP_cancelImportSave(); h.complete(a, 'OLD_A');
  assert.deepEqual(h.state(), { event: 'cancel', payload: '', open: '0' });
});

test('current read failure reports an error and unlocks import', () => {
  const h = importHarness(); h.begin(); const a = h.select(); h.fail(a);
  assert.equal(h.state().event, 'error'); assert.equal(h.state().open, '0');
  assert.ok(h.state().payload.length > 0);
  h.begin(); const b = h.select(); h.complete(b, 'RECOVERED');
  assert.equal(h.state().payload, 'RECOVERED');
});

test('synchronous file-read failure reports an error instead of stranding the dialog', () => {
  const h = importHarness(); h.begin(); h.select('save.json', 1024, { throwOnRead: true });
  assert.equal(h.state().event, 'error'); assert.equal(h.state().open, '0');
});

test('128 MiB import boundary is accepted, larger files are rejected before FileReader', () => {
  const maxBytes = 128 * 1024 * 1024;
  const h = importHarness(); h.begin(); h.select('large.json', maxBytes + 1);
  assert.equal(h.readers.length, 0);
  assert.equal(h.state().event, 'error');
  h.begin(); const a = h.select('boundary.json', maxBytes);
  assert.equal(h.readers.length, 1); h.complete(a, 'BOUNDARY');
  assert.equal(h.state().payload, 'BOUNDARY');
});

test('shell and GDScript agree on the byte limit before parsing or mutating a save', () => {
  const shellLimit = html.match(/const MAX_IMPORT_BUNDLE_BYTES\s*=\s*([^;]+);/);
  const gdLimit = gd.match(/const MAX_IMPORT_BUNDLE_BYTES\s*:=\s*([^\r\n]+)/);
  assert.ok(shellLimit && gdLimit, 'both ingress layers declare the bound');
  function number(expression) { assert.match(expression, /^[\d\s*]+$/); return vm.runInNewContext(expression); }
  assert.equal(number(shellLimit[1]), 128 * 1024 * 1024);
  assert.equal(number(gdLimit[1]), number(shellLimit[1]));
  const fn = gd.slice(gd.indexOf('func _on_import_web_file_text('), gd.indexOf('func _notify_save_result('));
  const sizeCheck = fn.indexOf('text.to_utf8_buffer().size() > MAX_IMPORT_BUNDLE_BYTES');
  assert.ok(sizeCheck >= 0 && sizeCheck < fn.indexOf('JSON.parse_string'), 'UTF-8 byte check precedes JSON parsing');
  assert.ok(fn.indexOf('JSON.parse_string') < fn.indexOf('State.import_bundle'));
});

function saveHarness(context = {}) {
  const code = html.match(/<script id="pp-durable-save">([\s\S]*?)<\/script>/)[1];
  const status = context.document?.getElementById('pp-save-status') ?? { dataset: {} };
  const document = context.document ?? { getElementById: () => status };
  const listeners = new Map();
  const reads = [];
  const timers = new Map();
  let nextTimer = 0;
  const window = Object.assign(context.window ?? {}, {
    addEventListener: (name, callback) => listeners.set(name, callback),
    removeEventListener: name => listeners.delete(name),
  });
  const indexedDB = { open: (name) => {
    assert.equal(name, '/userfs');
    const open = {};
    const requests = new Map();
    const tx = { objectStore: name => {
      assert.equal(name, 'FILE_DATA');
      return { get: path => { const req = {}; requests.set(path, req); return req; } };
    } };
    open.result = { close() {}, transaction: (_store, mode) => {
      assert.equal(mode, 'readonly');
      return tx;
    } };
    reads.push({ open, requests, finish(bytes, photos = {}) {
      open.onsuccess();
      for (const [path, request] of requests) {
        const data = path === '/userfs/save.json' ? bytes : photos[path];
        if (data !== undefined) request.result = { contents: Buffer.from(data) };
      }
      tx.oncomplete();
    } });
    return open;
  } };
  Object.assign(context, {
    window, indexedDB, document, crypto: webcrypto,
    setTimeout(callback, delay) { timers.set(++nextTimer, { callback, delay }); return nextTimer; },
    clearTimeout: id => timers.delete(id),
  });
  vm.runInNewContext(code, context);
  const tick = (delay = 100) => {
    const task = [...timers].find(([, value]) => value.delay === delay);
    assert.ok(task, 'missing timer for ' + delay + ' ms');
    const [id, { callback }] = task;
    timers.delete(id);
    return callback();
  };
  return { window, document, tick, reads, status, listeners, timers };
}

// Run both shipped scripts against the same document, event listeners and clock.
function saveRecoveryHarness() {
  class Engine {
    static getMissingFeatures() { return []; }
    startGame() { return new Promise(() => {}); }
  }
  class MutationObserver {
    constructor(callback) { this.callback = callback; }
    observe(element, { attributeFilter }) {
      element.dataset = new Proxy(element.dataset, {
        set: (data, key, value) => {
          data[key] = value;
          if (attributeFilter.includes('data-' + key)) queueMicrotask(this.callback);
          return true;
        },
      });
    }
  }
  const h = bootHarness({ Engine, GODOT_CONFIG: {}, GODOT_THREADS_ENABLED: false, MutationObserver }, saveHarness);
  h.loseGraphics = () => h.getElementById('canvas').webglcontextlost({preventDefault() {}, stopImmediatePropagation() {}});
  h.hint = h.getElementById('pp-boot-hint');
  return h;
}

test('graphics recovery keeps reload disabled through a queued and stalled save recheck', async () => {
  const { window, tick, loseGraphics, status, retry, hint, listeners, reloads, timers } = saveRecoveryHarness();
  window.ppConfirmSave('/userfs/save.json', digest('ok'));
  tick(); // Leave both IndexedDB requests unanswered.
  loseGraphics();
  assert.equal(retry.disabled, true);
  tick(20000); await flush();
  assert.equal(retry.disabled, true, 'reload must stay disabled during the 1500 ms recheck delay');
  assert.equal(status.dataset.state, 'recheck-queued');
  assert.match(hint.textContent, /即将重新核对/);
  assert.ok(listeners.has('beforeunload'));
  tick(1500); tick(); await flush();
  assert.equal(retry.disabled, true);
  assert.equal(status.dataset.state, 'pending');
  assert.match(hint.textContent, /正在重新核对/);
  tick(20000); await flush();
  assert.equal(status.dataset.state, 'unconfirmed');
  assert.ok(listeners.has('beforeunload'));
  assert.equal(timers.size, 0);
  assert.equal(retry.hidden, false);
  assert.equal(retry.disabled, false);
  assert.match(hint.textContent, /可能丢失/);
  assert.equal(reloads(), 0);
  retry.click();
  assert.equal(reloads(), 1);
});

test('graphics loss while hidden waits for a fresh progress and photo snapshot on return', async () => {
  const { window, document, tick, loseGraphics, retry, hint, reads, listeners, reloads } = saveRecoveryHarness();
  window.ppConfirmSave('/userfs/save.json', digest('ok'), { photo: digest('cat') });
  const old = tick();
  document.hidden = true;
  tick(20000); tick(1500);
  loseGraphics();
  assert.equal(retry.disabled, true);
  document.hidden = false;
  listeners.get('visibilitychange')();
  const fresh = tick();
  reads[0].finish('ok', { photo: 'cat' }); await old;
  reads[1].finish('ok', { photo: 'other' }); await fresh;
  assert.equal(retry.disabled, true);
  assert.ok(listeners.has('beforeunload'));
  const complete = tick(400); reads[2].finish('ok', { photo: 'cat' }); await complete;
  assert.equal(listeners.has('beforeunload'), false);
  assert.equal(retry.disabled, false);
  assert.match(hint.textContent, /已保存/);
  assert.equal(reloads(), 0);
});

test('an IndexedDB error during graphics recovery immediately allows a warned manual reload', async () => {
  const { window, tick, loseGraphics, retry, hint, reads, listeners, timers, reloads } = saveRecoveryHarness();
  window.ppConfirmSave('/userfs/save.json', digest('ok'));
  loseGraphics();
  const check = tick();
  reads[0].open.error = new DOMException('quota', 'QuotaExceededError');
  reads[0].open.onerror(); await check;
  assert.equal(timers.size, 0);
  assert.ok(listeners.has('beforeunload'));
  assert.match(hint.textContent, /可能丢失/);
  assert.equal(retry.disabled, false);
  assert.equal(reloads(), 0);
});

test('save confirmation needs every referenced photo in the same committed snapshot', async () => {
  const { window, tick, reads, status, listeners } = saveHarness();
  const path = '/userfs/save.json';
  const photos = { a: digest('aaa'), b: digest('bbb') };
  window.ppConfirmSave(path, digest('progress'), photos);
  let p = tick(); reads[0].finish('progress', { a: 'aaa' }); await p;
  assert.deepEqual([...reads[0].requests.keys()], [path, 'a', 'b']);
  assert.equal(status.dataset.state, 'pending');
  p = tick(400); reads[1].finish('progress', { a: 'aaa', b: 'bad' }); await p;
  assert.equal(status.dataset.state, 'pending');
  assert.ok(listeners.has('beforeunload'));
  tick(20000);
  assert.equal(status.dataset.state, 'recheck-queued');
  listeners.get('visibilitychange')();
  p = tick(); reads[2].finish('progress', { a: 'aaa' }); await p;
  assert.equal(status.dataset.state, 'pending');
  p = tick(400); reads[3].finish('progress', { a: 'aaa', b: 'bbb' }); await p;
  assert.equal(status.dataset.state, 'saved');
  for (const invalid of [null, { a: '' }]) {
    window.ppConfirmSave(path, digest('progress'), invalid);
    assert.equal(status.dataset.state, 'unconfirmed');
    assert.ok(listeners.has('beforeunload'));
  }
});

test('browser releases the reload guard only after the latest saved bytes are durable', async () => {
  const { window, tick, reads, status, listeners, timers } = saveHarness();
  window.ppConfirmSave('/userfs/save.json', digest('first'));
  const old = tick();
  window.ppConfirmSave('/userfs/save.json', digest('second'));
  reads[0].finish('first');
  await old;
  assert.ok(listeners.has('beforeunload'));
  const check = tick(); reads[1].finish('first'); await check;
  assert.equal(status.dataset.state, 'pending');
  const retry = tick(400); reads[2].finish('second'); await retry;
  assert.equal(status.dataset.state, 'saved');
  assert.equal(listeners.has('beforeunload'), false);
  assert.deepEqual([...timers.values()].map(t => t.delay), [1200]);
  window.ppConfirmSave('/userfs/save.json', digest('third'));
  const denied = tick(); reads[3].open.onerror(); await denied;
  assert.equal(status.dataset.state, 'unconfirmed');
  assert.ok(listeners.has('beforeunload'));
  assert.equal(timers.size, 0);
});

test('a stalled save read times out, ignores late success and allows a fresh confirmation', async () => {
  const { window, tick, reads, status, listeners, timers } = saveHarness();
  window.ppConfirmSave('/userfs/save.json', digest('first'));
  const stalled = tick();
  tick(20000);
  assert.equal(status.dataset.state, 'recheck-queued');
  assert.ok(listeners.has('beforeunload'));
  reads[0].finish('first');
  await stalled;
  assert.equal(status.dataset.state, 'recheck-queued');
  assert.ok(listeners.has('beforeunload'));
  assert.equal(timers.size, 1);
  const staleRetry = [...timers.values()][0].callback;
  window.ppConfirmSave('/userfs/save.json', digest('second'));
  staleRetry(); // Even a queued callback must not replace the new guard.
  assert.equal(timers.size, 2);
  const retry = tick(); reads[1].finish('second'); await retry;
  assert.equal(status.dataset.state, 'saved');
  assert.equal(listeners.has('beforeunload'), false);
});

test('foreground timeout rechecks a fresh snapshot, including the photo, once', async () => {
  const { window, tick, reads, status, listeners, timers } = saveHarness();
  const start = () => window.ppConfirmSave('/userfs/save.json', digest('ok'), { photo: digest('cat') });
  start();
  const old = tick();
  tick(20000);
  assert.equal(status.dataset.state, 'recheck-queued');
  tick(1500);
  const fresh = tick();
  reads[0].finish('ok', { photo: 'cat' }); await old;
  reads[1].finish('ok', { photo: 'other' }); await fresh;
  assert.ok(listeners.has('beforeunload'));
  assert.notEqual(status.dataset.state, 'saved');
  const final = tick(400); reads[2].finish('ok', { photo: 'cat' }); await final;
  assert.equal(status.dataset.state, 'saved');
  assert.equal(listeners.has('beforeunload'), false);
  start();
  tick(20000); tick(1500); tick(20000);
  assert.equal(timers.size, 0);
  assert.equal(status.dataset.state, 'unconfirmed');
  assert.ok(listeners.has('beforeunload'));
});

test('returning after a save timeout rechecks durable bytes only once and never supersedes a newer save', async () => {
  const { window, tick, reads, status, listeners, timers } = saveHarness();
  const resume = listeners.get('visibilitychange');
  window.ppConfirmSave('/userfs/save.json', digest('late'));
  const stalled = tick(); tick(20000);
  resume();
  assert.equal(status.dataset.state, 'pending');
  const retry = tick();
  reads[0].finish('late'); await stalled;
  assert.equal(status.dataset.state, 'pending');
  reads[1].finish('late'); await retry;
  assert.equal(status.dataset.state, 'saved');
  window.ppConfirmSave('/userfs/save.json', digest('older'));
  tick(20000); resume(); tick(20000); resume();
  assert.equal(status.dataset.state, 'unconfirmed');
  assert.ok(listeners.has('beforeunload'));
  assert.equal(timers.size, 0);
  window.ppConfirmSave('/userfs/save.json', digest('discard'));
  tick(20000);
  window.ppConfirmSave('/userfs/save.json', digest('newest'));
  resume();
  const last = tick(); reads[2].finish('newest'); await last;
  assert.equal(status.dataset.state, 'saved');
});

function cameraHarness(getCamera, ua = 'Android') {
  const h = uploadHarness();
  const { window, document, nodes } = h;
  const events = new Map();
  window.addEventListener = (k, f) => events.set(k, f);
  window.removeEventListener = (k, f) => { if (events.get(k) === f) events.delete(k); };
  window.isSecureContext = true;
  const node = id => nodes.get('pp-cam-' + id);
  nodes.set('pp-photo-card', document.createElement('input'));
  for (const id of ['open', 'view', 'controls', 'snap', 'retry', 'use', 'back', 'frame']) {
    assert.ok(html.includes('id="pp-cam-' + id + '"'));
    nodes.set('pp-cam-' + id, { hidden: true });
  }
  Object.assign(node('view'), { videoWidth: 1500, videoHeight: 2000, play: async () => {} });
  Object.assign(node('frame'), { label: 'camera', getContext: () => ({ drawImage(v) { assert.equal(v, node('view')); } }) });
  const code = html.match(/<script id="pp-android-camera">([\s\S]*?)<\/script>/)[1];
  vm.runInNewContext(code, { document, window, setTimeout, clearTimeout,
    navigator: { userAgent: ua, mediaDevices: { getUserMedia: getCamera } } });
  return { ...h, node, events };
}

function cameraStream() {
  const track = { stops: 0, stop() { this.stops++; } };
  return { track, getVideoTracks: () => [track], getTracks: () => [track] };
}

test('Android preview stops on shutter and only a confirmed frame enters the JPEG pipeline once', async () => {
  const streams = [];
  const h = cameraHarness(async config => {
    assert.equal(config.audio, false);
    assert.equal(config.video.facingMode.ideal, 'environment');
    const s = cameraStream(); streams.push(s); return s;
  });
  const { node } = h;
  h.begin('snap');
  assert.equal(streams.length, 0);
  await node('open').onclick();
  node('snap').onclick();
  assert.equal(streams[0].track.stops, 1);
  assert.equal(node('view').srcObject, null);
  assert.equal(node('frame').width, 960);
  assert.equal(node('frame').height, 1280);
  await node('retry').onclick();
  node('snap').onclick();
  h.poll();
  assert.equal(streams[1].track.stops, 1);
  assert.deepEqual(h.received, []);
  assert.equal(h.canvases.length, 0);
  const confirm = node('use').onclick;
  confirm(); confirm();
  await flush(); h.poll();
  assert.deepEqual(h.received, [{ label: 'snap', value: 'camera' }]);
  assert.equal(h.canvases.length, 1);
  assert.equal(h.canvases[0].encoding.type, 'image/jpeg');
  assert.equal(node('frame').width, 0);
  assert.equal(h.events.size, 0);
});

test('cancelled camera permission cannot replace the next picker or leave a stream running', async () => {
  let resolve;
  const h = cameraHarness(() => new Promise(r => { resolve = r; }));
  const stream = cameraStream();
  const first = h.begin('old');
  const late = h.node('open').onclick();
  first.cancel();
  h.begin('new');
  resolve(stream); await late;
  assert.equal(stream.track.stops, 1);
  assert.equal(h.node('view').srcObject, null);
  assert.equal(h.node('open').hidden, false);
  assert.equal(h.events.size, 1);
  h.clear();
  assert.equal(h.events.size, 0);
});

test('background, pagehide and denied camera stop preview and leave the original picker usable', async () => {
  let stream;
  const h = cameraHarness(async () => { if (!stream) throw Error('denied'); return stream; });
  const picker = h.begin('fallback');
  await h.node('open').onclick();
  assert.match(h.nodes.get('pp-photo-status').textContent, /权限/);
  for (const reason of ['visibility', 'pagehide', 'back']) {
    stream = cameraStream();
    await h.node('open').onclick();
    if (reason === 'visibility') {
      h.document.hidden = true;
      h.document.dispatch('visibilitychange');
      h.document.hidden = false;
    } else if (reason === 'back') h.node('back').onclick();
    else h.events.get('pagehide')();
    assert.equal(stream.track.stops, 1);
    assert.equal(h.node('controls').hidden, true);
    assert.equal(h.node('view').srcObject, null);
  }
  const chosen = picker.select('original.jpg');
  h.resolve(h.requests[0], 'file');
  await chosen;
  assert.deepEqual(h.received, [{ label: 'fallback', value: 'file' }]);
});

test('iPhone keeps the native photo picker without asking for a web camera', () => {
  const h = cameraHarness(() => assert.fail('unexpected camera request'), 'iPhone Safari');
  const picker = h.begin('ios');
  assert.equal(h.node('open').hidden, true);
  assert.equal(h.node('open').onclick, undefined);
  assert.equal(picker.input.getAttribute('capture'), null);
  h.clear();
});

test('recovery slot is scoped to the game, tolerates quota denial and clears only its own data', () => {
  const source = html.match(/<script id="pp-local-recovery">([\s\S]*?)<\/script>/)[1];
  const values = new Map();
  const localStorage = {
    setItem(key, value) { if (value === 'large') throw Error('quota'); values.set(key, value); },
    getItem(key) { return values.get(key) || null; },
    removeItem(key) { values.delete(key); },
  };
  function slot(pathname, storage = localStorage) {
    const window = {};
    vm.runInNewContext(source, { window, location: { pathname }, localStorage: storage });
    return window.ppLocalRecovery;
  }
  const a = slot('/pixel-partner-proto/');
  const b = slot('/other/');
  assert.equal(a.write('partner'), true);
  assert.equal(b.read(), '');
  b.write('unrelated');
  assert.equal(a.write('large'), false);
  assert.equal(slot('/pixel-partner-proto/index.html').read(), 'partner');
  assert.equal(a.write(''), true);
  assert.equal(a.read(), '');
  assert.equal(b.read(), 'unrelated');
  assert.equal(slot('/pixel-partner-proto/', null).write('partner'), false);
  assert.equal(slot('/pixel-partner-proto/', null).read(), '');
});
