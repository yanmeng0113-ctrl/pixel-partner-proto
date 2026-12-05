// Execute the exact inline upload JavaScript; no browser, network or AI calls.
// DOM/bitmap APIs and the small GDScript callback-token wrapper are mocked.
const { test: nodeTest } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const test = (name, run) => nodeTest(name, { timeout: 2000 }, run);
const tick = () => new Promise(resolve => setImmediate(resolve));

const source = fs.readFileSync(process.env.PP_UPLOAD_MAIN_SOURCE || path.join(__dirname, "../game/scripts/main.gd"), "utf8");
function inlineScript(functionName) {
  const start = source.indexOf(`func ${functionName}(`);
  assert.notEqual(start, -1, `${functionName} must exist`);
  const end = source.indexOf("\nfunc ", start + 1);
  const section = source.slice(start, end < 0 ? undefined : end);
  const match = section.match(/JavaScriptBridge\.eval\("""([\s\S]*?)"""\)/);
  assert.ok(match, `${functionName} must contain its production bridge`);
  return match[1];
}
const pickScript = inlineScript("_web_pick_file");
const clearScript = inlineScript("_web_clear_upload_cb");

function harness() {
  const window = {};
  const inputs = [];
  const pending = [];
  const calls = [];
  const canvases = [];
  let token = 0;
  let inCapture = true;
  const document = {
    getElementById: id => inputs.find(input => input.id === id && input.attached) || null,
    body: { appendChild(input) { input.attached = true; } },
    createElement(tag) {
      if (tag === "input") {
        const input = { style: {}, attached: false, setAttribute() {}, click() {}, remove() { this.attached = false; } };
        inputs.push(input);
        return input;
      }
      assert.equal(tag, "canvas");
      const canvas = {
        getContext: () => ({ drawImage(bitmap) { canvas.bitmap = bitmap; } }),
        toDataURL(format, quality) {
          assert.equal(format, "image/jpeg");
          assert.equal(quality, 0.85);
          return `data:image/jpeg;base64,${canvas.bitmap.name}`;
        },
      };
      canvases.push(canvas);
      return canvas;
    },
  };
  const context = vm.createContext({
    window, document,
    createImageBitmap: (file, options) => new Promise((resolve, reject) => pending.push({ file, options, resolve, reject })),
  });
  function clear() { vm.runInContext(clearScript, context); }
  function pick(name, afterDelivery) {
    clear();
    const capturedToken = ++token;
    window.__pp_upload_cb = value => {
      if (capturedToken !== token || !inCapture) return;
      calls.push({ callback: name, value });
      // _on_web_file aborts the completed selection before starting recognition.
      clear();
      token += 1;
      if (afterDelivery) afterDelivery();
    };
    vm.runInContext(pickScript, context);
    return inputs.at(-1);
  }
  function select(input, name, type = "image/jpeg") {
    input.files = [{ name, type }];
    return input.onchange();
  }
  function resolve(index, name, width = 1600, height = 1200) {
    const bitmap = { name, width, height, closed: false, close() { this.closed = true; } };
    pending[index].resolve(bitmap);
    return bitmap;
  }
  return { window, inputs, pending, calls, canvases, pick, select, resolve,
    leave() { inCapture = false; token += 1; clear(); },
    attached: () => inputs.filter(input => input.attached),
  };
}

test("upload A finishing before B cannot borrow B's callback or remove B's input", async () => {
  const h = harness();
  const a = h.select(h.pick("A"), "A.jpg");
  const inputB = h.pick("B");
  const b = h.select(inputB, "B.jpg");
  const bitmapA = h.resolve(0, "A");
  await a;
  assert.deepEqual(h.calls, []);
  assert.deepEqual(h.attached(), [inputB]);
  assert.equal(typeof h.window.__pp_upload_cb, "function");
  assert.equal(bitmapA.closed, true);
  h.resolve(1, "B");
  await b;
  assert.deepEqual(h.calls, [{ callback: "B", value: "B" }]);
  assert.equal(h.attached().length, 0);
  assert.equal(h.window.__pp_upload_cb, undefined);
});

test("upload B finishing first stays authoritative after late A succeeds", async () => {
  const h = harness();
  const a = h.select(h.pick("A"), "A.jpg");
  const b = h.select(h.pick("B"), "B.jpg");
  h.resolve(1, "B");
  await b;
  h.resolve(0, "A");
  await a;
  assert.deepEqual(h.calls, [{ callback: "B", value: "B" }]);
});

test("late A decode failure cannot report an error through B or delete B's callback", async () => {
  const h = harness();
  const a = h.select(h.pick("A"), "A.jpg");
  const inputB = h.pick("B");
  const b = h.select(inputB, "B.jpg");
  h.pending[0].reject(new Error("A decode failed"));
  await tick();
  // A legacy bridge tries its second decoder even after cancellation.
  if (h.pending.length > 2) h.pending[2].reject(new Error("A fallback failed"));
  await a;
  assert.deepEqual(h.calls, []);
  assert.deepEqual(h.attached(), [inputB]);
  h.resolve(1, "B");
  await b;
  assert.deepEqual(h.calls, [{ callback: "B", value: "B" }]);
});

test("leaving capture cancels a pending decode and releases its bitmap and input", async () => {
  const h = harness();
  const a = h.select(h.pick("A"), "A.jpg");
  h.leave();
  const bitmap = h.resolve(0, "A");
  await a;
  assert.deepEqual(h.calls, []);
  assert.equal(h.attached().length, 0);
  assert.equal(bitmap.closed, true);
});

test("completion cleanup cannot delete a new picker started by its callback", async () => {
  const h = harness();
  let inputB;
  let b;
  const a = h.select(h.pick("A", () => { inputB = h.pick("B"); b = h.select(inputB, "B.jpg"); }), "A.jpg");
  h.resolve(0, "A");
  await a;
  assert.deepEqual(h.attached(), [inputB]);
  assert.equal(typeof h.window.__pp_upload_cb, "function");
  h.resolve(1, "B");
  await b;
  assert.deepEqual(h.calls, [{ callback: "A", value: "A" }, { callback: "B", value: "B" }]);
});

test("normal upload normalizes to bounded JPEG and closes the bitmap", async () => {
  const h = harness();
  const a = h.select(h.pick("A"), "A.jpg");
  assert.equal(h.pending[0].options.imageOrientation, "from-image");
  const bitmap = h.resolve(0, "A", 1200, 2400);
  await a;
  assert.deepEqual(h.calls, [{ callback: "A", value: "A" }]);
  assert.equal(h.canvases[0].width, 640);
  assert.equal(h.canvases[0].height, 1280);
  assert.equal(bitmap.closed, true);
});

test("orientation fallback still normalizes; total decode failure has no raw-file fallback", async () => {
  const h = harness();
  const a = h.select(h.pick("A"), "A.jpg");
  h.pending[0].reject(new Error("option unsupported"));
  await tick();
  assert.equal(h.pending[1].options, undefined);
  h.resolve(1, "A");
  await a;
  assert.deepEqual(h.calls, [{ callback: "A", value: "A" }]);
  const b = h.select(h.pick("B"), "B.jpg");
  h.pending[2].reject(new Error("first decode failed"));
  await tick();
  h.pending[3].reject(new Error("fallback decode failed"));
  await b;
  assert.deepEqual(h.calls.at(-1), { callback: "B", value: "__ERR_DECODE__" });
  assert.equal(h.attached().length, 0);
});

test("HEIC and picker cancellation clean up their own callbacks without decoding", async () => {
  const h = harness();
  await h.select(h.pick("A"), "portrait.HEIC", "image/heic");
  assert.deepEqual(h.calls, [{ callback: "A", value: "__ERR_HEIC__" }]);
  assert.equal(h.pending.length, 0);
  const input = h.pick("B");
  assert.equal(typeof input.oncancel, "function");
  input.oncancel();
  assert.equal(h.window.__pp_upload_cb, undefined);
  assert.equal(h.attached().length, 0);
});
