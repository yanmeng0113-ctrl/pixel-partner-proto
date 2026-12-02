import { test } from "node:test";
import assert from "node:assert/strict";
import {
  isAllowedOrigin,
  corsHeaders,
  normalizeFeatures,
  precheckImage,
  parseImageDimensions,
  evaluateModelResult,
  authorizeRequest,
  CONFIDENCE_MIN,
  SOLID_BYTES_PER_PIXEL,
} from "./worker.js";
import worker from "./worker.js";

function makeJpeg(width, height, totalBytes) {
  const sof = Uint8Array.from([
    0xff, 0xd8,
    0xff, 0xc0, 0x00, 0x0b, 0x08,
    (height >> 8) & 0xff, height & 0xff,
    (width >> 8) & 0xff, width & 0xff,
    0x01, 0x11, 0x00,
  ]);
  const end = Uint8Array.from([0xff, 0xd9]);
  const n = Math.max(totalBytes, sof.length + end.length);
  const out = new Uint8Array(n);
  out.set(sof, 0);
  out.set(end, n - 2);
  return out;
}

function makePng(width, height, totalBytes) {
  const sig = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  const ihdr = [
    0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
    (width >>> 24) & 0xff, (width >>> 16) & 0xff, (width >>> 8) & 0xff, width & 0xff,
    (height >>> 24) & 0xff, (height >>> 16) & 0xff, (height >>> 8) & 0xff, height & 0xff,
    0x08, 0x02, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
  ];
  const n = Math.max(totalBytes, sig.length + ihdr.length);
  const out = new Uint8Array(n);
  out.set(sig, 0);
  out.set(ihdr, sig.length);
  return out;
}

test("CORS allowlist accepts official Pages origin and localhost", () => {
  assert.equal(isAllowedOrigin("https://yanmeng0113-ctrl.github.io"), true);
  assert.equal(isAllowedOrigin("http://localhost"), true);
  assert.equal(isAllowedOrigin("http://localhost:8060"), true);
  assert.equal(isAllowedOrigin("http://127.0.0.1:8080"), true);
  assert.equal(isAllowedOrigin("https://127.0.0.1"), true);
});

test("CORS allowlist rejects other origins and wildcard behavior", () => {
  assert.equal(isAllowedOrigin("https://evil.example"), false);
  assert.equal(isAllowedOrigin("https://yanmeng0113-ctrl.github.io.evil.example"), false);
  assert.equal(isAllowedOrigin("*"), false);
  assert.equal(isAllowedOrigin(""), false);
  assert.equal(isAllowedOrigin(null), false);
  const headers = corsHeaders("https://evil.example");
  assert.equal(headers["Access-Control-Allow-Origin"], undefined);
  const ok = corsHeaders("https://yanmeng0113-ctrl.github.io");
  assert.equal(ok["Access-Control-Allow-Origin"], "https://yanmeng0113-ctrl.github.io");
});

test("authorizeRequest requires allowed origin or worker-side dev key", () => {
  const env = { RECOG_DEV_KEY: "test-dev-key" };
  const allowed = new Request("https://example/recognize", {
    method: "POST",
    headers: { Origin: "https://yanmeng0113-ctrl.github.io" },
  });
  assert.equal(authorizeRequest(allowed, env).ok, true);
  const bad = new Request("https://example/recognize", {
    method: "POST",
    headers: { Origin: "https://evil.example" },
  });
  assert.equal(authorizeRequest(bad, env).ok, false);
  const noOrigin = new Request("https://example/recognize", { method: "POST" });
  assert.equal(authorizeRequest(noOrigin, env).ok, false);
  const withKey = new Request("https://example/recognize", {
    method: "POST",
    headers: { Authorization: "Bearer test-dev-key" },
  });
  assert.equal(authorizeRequest(withKey, env).ok, true);
  const withWrong = new Request("https://example/recognize", {
    method: "POST",
    headers: { Authorization: "Bearer nope" },
  });
  assert.equal(authorizeRequest(withWrong, env).ok, false);
});

test("precheck rejects tiny and near-solid images before the model", () => {
  const solid = makeJpeg(640, 480, 2086);
  const dim = parseImageDimensions(solid);
  assert.deepEqual(dim, { width: 640, height: 480, kind: "jpeg" });
  assert.equal(solid.length / (640 * 480) < SOLID_BYTES_PER_PIXEL, true);
  const pre = precheckImage(solid);
  assert.equal(pre.ok, false);
  assert.equal(pre.reason, "no_animal");

  const tiny = makeJpeg(16, 16, 800);
  assert.equal(precheckImage(tiny).reason, "no_animal");

  const pngSolid = makePng(200, 200, 586);
  assert.equal(precheckImage(pngSolid).ok, false);
  assert.equal(precheckImage(pngSolid).reason, "no_animal");
});

test("precheck lets a reasonably detailed image through", () => {
  const photo = makeJpeg(320, 240, 20000);
  const pre = precheckImage(photo);
  assert.equal(pre.ok, true);
  assert.deepEqual(pre.dim, { width: 320, height: 240, kind: "jpeg" });
});

test("features keep only Chinese and drop English, with a looser cut", () => {
  const feats = normalizeFeatures([
    "orange and white",
    "橘色虎斑纹，下巴有白毛",
    "琥珀色眼睛非常漂亮而且还有一点点反光细节超过三十二个字会被截断看看看",
    "no tail",
    12,
  ]);
  assert.equal(feats.length >= 1, true);
  assert.equal(feats.every((s) => /[\u4e00-\u9fff]/.test(s)), true);
  assert.equal(feats.some((s) => s.includes("orange") || s === "no tail"), false);
  assert.equal(feats.every((s) => s.length <= 32), true);
});

test("evaluateModelResult enforces confidence, face, and no silent mapping", () => {
  assert.equal(evaluateModelResult({
    species: "turtle", coat: "turtle", features: ["褐色背甲"], confidence: 1, has_face: false,
  }).ok, true);

  assert.equal(evaluateModelResult({
    species: "turtle", coat: "turtle", features: ["褐色背甲"], confidence: 0.69,
  }).reason, "uncertain");
  assert.equal(CONFIDENCE_MIN, 0.7);

  assert.equal(evaluateModelResult({
    species: "turtle", coat: "turtle", features: ["黑壳"], confidence: 1,
  }).ok, true);

  assert.equal(evaluateModelResult({
    species: "none", coat: "", features: [], confidence: 1,
  }).reason, "no_animal");

  assert.equal(evaluateModelResult({
    species: "other", coat: "", features: ["仓鼠"], confidence: 0.9,
  }).reason, "uncertain");

  assert.equal(evaluateModelResult({
    species: "hamster", coat: "brown", features: ["圆耳"], confidence: 0.95,
  }).reason, "uncertain");

  assert.equal(evaluateModelResult({
    species: "cat", coat: "black", features: ["纯黑毛"], confidence: 1, has_face: true,
  }).reason, "face");
});

test("GET / still answers the health check", async () => {
  const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/"), {});
  assert.equal(res.status, 200);
  assert.equal(await res.text(), "pixel-partner-recognize ok");
});

test("POST /recognize from a foreign origin is forbidden and does not call the model", async () => {
  let called = false;
  const env = {
    AI: { run: async () => { called = true; return { response: "{}" }; } },
  };
  const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
    method: "POST",
    headers: { Origin: "https://evil.example", "Content-Type": "application/json" },
    body: JSON.stringify({ image: "aaaa" }),
  }), env);
  assert.equal(res.status, 403);
  assert.equal((await res.json()).reason, "forbidden");
  assert.equal(called, false);
});

test("precheck rejects a solid-blue-sized JPEG without calling the model", async () => {
  let called = false;
  const env = {
    AI: { run: async () => { called = true; return { response: "{\"species\":\"turtle\",\"confidence\":1}" }; } },
  };
  const bytes = makeJpeg(640, 480, 2086);
  let b64 = "";
  for (let i = 0; i < bytes.length; i++) b64 += String.fromCharCode(bytes[i]);
  b64 = Buffer.from(bytes).toString("base64");
  const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
    method: "POST",
    headers: {
      Origin: "https://yanmeng0113-ctrl.github.io",
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ image: b64 }),
  }), env);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: false, reason: "no_animal" });
  assert.equal(called, false);
});
