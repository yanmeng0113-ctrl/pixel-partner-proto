#!/usr/bin/env node
// Evaluate the shipped inline JavaScript, with deterministic async browser stubs.
// This does not contact a browser, upload photos, or mutate a real save.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

const root = process.env.PP_WEB_TEST_SOURCE_ROOT || path.resolve(__dirname, '..');
const gd = fs.readFileSync(path.join(root, 'game/scripts/main.gd'), 'utf8');
const html = fs.readFileSync(path.join(root, 'game/web_shell.html'), 'utf8');
function inlineGdJs(name) {
  const start = gd.indexOf(`func ${name}(`);
  assert.ok(start >= 0, `missing ${name}`);
  const end = gd.indexOf('\nfunc ', start + 1);
  const fn = gd.slice(start, end < 0 ? undefined : end);
  const match = fn.match(/JavaScriptBridge\.eval\("""([\s\S]*?)"""/);
  assert.ok(match, `missing inline JavaScript in ${name}`);
  return match[1];
}
const uploadJs = inlineGdJs('_web_pick_file');
const clearUploadJs = inlineGdJs('_web_clear_upload_cb');
const importStart = html.indexOf("(function () {\n\tconst overlay = document.getElementById('pp-import-overlay');");
assert.ok(importStart >= 0, 'missing import shell IIFE');
const importJs = html.slice(importStart, html.indexOf('</script>', importStart));
const flush = () => new Promise(resolve => setImmediate(resolve));

function uploadHarness() {
  const nodes = new Map(), requests = [], received = [], closed = [];
  const window = {};
  let token = 0;
  const document = {
    getElementById(id) { return nodes.get(id) || null; },
    body: { appendChild(el) { nodes.set(el.id, el); } },
    createElement(tag) {
      if (tag === 'input') return {
        style: {}, files: [], setAttribute() {}, click() {},
        remove() { if (nodes.get(this.id) === this) nodes.delete(this.id); },
      };
      return {
        getContext() { const canvas = this; return { drawImage(bitmap) { canvas.bitmap = bitmap; } }; },
        toDataURL() { return 'data:image/jpeg;base64,' + this.bitmap.label; },
      };
    },
  };
  const context = vm.createContext({ window, document,
    createImageBitmap(file, options) {
      return new Promise((resolve, reject) => requests.push({ file, options, resolve, reject }));
    },
  });
  function clear() { token += 1; vm.runInContext(clearUploadJs, context); }
  function begin(label, afterReceive) {
    clear();
    const ownToken = token;
    window.__pp_upload_cb = value => {
      if (ownToken !== token) return;
      received.push({ label, value });
      // _on_web_file starts by clearing the current upload bridge.
      clear();
      if (afterReceive) afterReceive();
    };
    vm.runInContext(uploadJs, context);
    const input = nodes.get('pp_file_input');
    return {
      input,
      select(name = label + '.jpg', type = 'image/jpeg') {
        input.files = [{ name, type }]; return input.onchange();
      },
      cancel() { if (input.oncancel) input.oncancel(); else clear(); },
    };
  }
  function resolve(request, label = request.file.name) {
    request.resolve({ label, width: 100, height: 100, close() { closed.push(label); } });
  }
  return { window, nodes, requests, received, closed, begin, clear, resolve };
}

function importHarness() {
  const nodes = new Map(), readers = [], window = {};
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
  return { window, readers, begin, select, complete, fail, state };
}

test('normal upload delivers its own photo once and releases its bitmap', async () => {
  const h = uploadHarness(), pending = h.begin('A').select();
  h.resolve(h.requests[0], 'photo-A'); await pending;
  assert.deepEqual(h.received, [{ label: 'A', value: 'photo-A' }]);
  assert.deepEqual(h.closed, ['photo-A']);
  assert.equal(h.window.__pp_upload_cb, undefined);
});

test('A decode finishing before B cannot deliver to or clear B', async () => {
  const h = uploadHarness(), a = h.begin('A').select(), b = h.begin('B').select();
  const callbackB = h.window.__pp_upload_cb;
  h.resolve(h.requests[0], 'photo-A'); await a;
  assert.deepEqual(h.received, []);
  assert.equal(h.window.__pp_upload_cb, callbackB);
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
  const callbackB = h.window.__pp_upload_cb;
  h.requests[0].reject(new Error('old primary failed')); await flush();
  const fallbackA = h.requests.find(r => r.file.name === 'A.jpg' && !r.options);
  if (fallbackA) fallbackA.reject(new Error('old fallback failed'));
  await a;
  assert.deepEqual(h.received, []);
  assert.equal(h.window.__pp_upload_cb, callbackB);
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
  h.requests[1].reject(new Error('bad fallback')); await a;
  assert.deepEqual(h.received, [{ label: 'A', value: '__ERR_DECODE__' }]);
  assert.equal(h.window.__pp_upload_cb, undefined);
});

test('HEIC rejection and empty file selection do not leave a callback', async () => {
  const h = uploadHarness(); await h.begin('A').select('A.heic', 'image/heic');
  assert.deepEqual(h.received, [{ label: 'A', value: '__ERR_HEIC__' }]);
  const picker = h.begin('B'); picker.input.files = []; await picker.input.onchange();
  assert.equal(h.window.__pp_upload_cb, undefined);
});

test('successful callback opening a new picker is not cleaned by its predecessor', async () => {
  const h = uploadHarness(); let pickerB;
  const a = h.begin('A', () => { pickerB = h.begin('B'); }).select();
  h.resolve(h.requests[0], 'photo-A'); await a;
  assert.equal(typeof h.window.__pp_upload_cb, 'function');
  const b = pickerB.select(); h.resolve(h.requests[1], 'photo-B'); await b;
  assert.deepEqual(h.received, [{ label: 'A', value: 'photo-A' }, { label: 'B', value: 'photo-B' }]);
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
