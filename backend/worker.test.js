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
  RATE_PER_MINUTE,
  RATE_PER_DAY,
  GLOBAL_AI_PER_DAY,
  BUDGET_WARN_REMAINING,
  MAX_BODY_BYTES,
  createMemoryLimiter,
  rateLimitSubject,
  ipv6Prefix64,
  getLimiter,
  clientIp,
  imageStructurallyDecodable,
  readBodyLimited
} from "./logic.js";
import worker, { RecogLimiterDO } from "./logic.js";

const PREVIEW_ORIGIN = "https://pr31-mobile-preview.pixel-partner-proto.pages.dev";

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

test("CORS allowlist accepts official origins, the mobile preview alias and localhost", () => {
  assert.equal(isAllowedOrigin("https://yanmeng0113-ctrl.github.io"), true);
  assert.equal(isAllowedOrigin("https://pixel-partner-proto.pages.dev"), true);
  assert.equal(isAllowedOrigin(PREVIEW_ORIGIN), true);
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
  const png = makePng(320, 240, 20000);
  const prePng = precheckImage(png);
  assert.equal(prePng.ok, true);
  assert.deepEqual(prePng.dim, { width: 320, height: 240, kind: "png" });
});

test("precheck rejects unparseable or unknown image formats as bad_image", () => {
  const random = new Uint8Array(64);
  random.fill(0x41);
  const preRand = precheckImage(random);
  assert.equal(preRand.ok, false);
  assert.equal(preRand.reason, "bad_image");

  // WebP 文件头：RIFF....WEBP
  const webp = new Uint8Array(64);
  webp.set(Buffer.from("RIFF"), 0);
  webp.set(Buffer.from("WEBP"), 8);
  assert.equal(precheckImage(webp).reason, "bad_image");

  // GIF 文件头
  const gif = new Uint8Array(64);
  gif.set(Buffer.from("GIF89a"), 0);
  assert.equal(precheckImage(gif).reason, "bad_image");

  // JPEG 魔数在但读不出尺寸
  const brokenJpeg = new Uint8Array(64);
  brokenJpeg[0] = 0xff;
  brokenJpeg[1] = 0xd8;
  brokenJpeg[2] = 0x00;
  brokenJpeg[3] = 0x10;
  assert.equal(precheckImage(brokenJpeg).reason, "bad_image");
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
  for (const [confidence, ok] of [[0.7, true], [1, true], [1.01, false], [95, false]]) {
    const decision = evaluateModelResult({ species: "cat", coat: "orange", confidence });
    assert.equal(decision.ok, ok);
    if (!ok) assert.equal(decision.reason, "uncertain");
  }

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
    __limiter: createMemoryLimiter(),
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
    __limiter: createMemoryLimiter(),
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
      "CF-Connecting-IP": "198.51.100.21",
    },
    body: JSON.stringify({ image: b64 }),
  }), env);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: false, reason: "no_animal" });
  assert.equal(called, false);
});

function allowedPost(body, extraHeaders = {}) {
  return new Request("https://pixel-partner-recognize.example/recognize", {
    method: "POST",
    headers: {
      Origin: "https://yanmeng0113-ctrl.github.io",
      "Content-Type": "application/json",
      ...extraHeaders,
    },
    body: JSON.stringify(body),
  });
}

function detailedJpegB64() {
  return Buffer.from(makeJpeg(320, 240, 20000)).toString("base64");
}

test("OPTIONS allows only the official origins and the exact mobile preview alias", async () => {
  const cases = [
    ["https://yanmeng0113-ctrl.github.io", 204],
    ["https://pixel-partner-proto.pages.dev", 204],
    [PREVIEW_ORIGIN, 204],
    ["https://other-preview.pixel-partner-proto.pages.dev", 403],
    ["https://a1b2c3d4.pixel-partner-proto.pages.dev", 403],
    ["https://another-project.pages.dev", 403],
    ["https://child.pr31-mobile-preview.pixel-partner-proto.pages.dev", 403],
    [PREVIEW_ORIGIN + ".evil.example", 403],
    [PREVIEW_ORIGIN.replace("https:", "http:"), 403],
    [PREVIEW_ORIGIN + ":8443", 403],
  ];
  for (const [origin, status] of cases) {
    const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
      method: "OPTIONS",
      headers: {
        Origin: origin,
        "Access-Control-Request-Method": "POST",
        "Access-Control-Request-Headers": "content-type",
      },
    }), {});
    assert.equal(res.status, status, origin);
    assert.equal(res.headers.get("Access-Control-Allow-Origin"), status === 204 ? origin : null, origin);
    assert.equal(res.headers.get("Vary"), "Origin");
    if (status === 204) {
      assert.equal(res.headers.get("Access-Control-Allow-Methods"), "POST, OPTIONS");
      assert.equal(res.headers.get("Access-Control-Allow-Headers"), "Content-Type, Authorization");
    }
  }
});

test("POST from the exact mobile preview alias reaches recognition and counts both quotas", async () => {
  const limiter = createMemoryLimiter();
  let called = 0;
  const env = {
    __limiter: limiter,
    __now: Date.UTC(2026, 11, 6, 12, 0, 0),
    AI: { run: async () => {
      called += 1;
      return { response: { species: "cat", coat: "orange", features: ["橘色短毛"], confidence: 0.9 } };
    } },
  };
  const res = await worker.fetch(allowedPost({ image: detailedJpegB64() }, {
    Origin: PREVIEW_ORIGIN,
    "CF-Connecting-IP": "198.51.100.90",
  }), env);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get("Access-Control-Allow-Origin"), PREVIEW_ORIGIN);
  assert.deepEqual(await res.json(), {
    ok: true, species: "cat", coat: "orange", features: ["橘色短毛"], confidence: 0.9,
  });
  assert.equal(called, 1);
  assert.equal((await limiter.checkAndCountIp("198.51.100.90", env.__now)).perMin, 2);
  assert.equal((await limiter.consumeGlobalAi(env.__now)).used, 2);
});

test("POST rejects other preview origins even with the dev key and keeps originless auth", async () => {
  let called = 0;
  const env = {
    RECOG_DEV_KEY: "test-dev-key",
    __limiter: createMemoryLimiter(),
    AI: { run: async () => { called += 1; return { response: {} }; } },
  };
  for (const origin of [
    "https://other-preview.pixel-partner-proto.pages.dev",
    "https://a1b2c3d4.pixel-partner-proto.pages.dev",
    "https://another-project.pages.dev",
    PREVIEW_ORIGIN + ".evil.example",
  ]) {
    const res = await worker.fetch(allowedPost({ image: detailedJpegB64() }, {
      Origin: origin,
      Authorization: "Bearer test-dev-key",
      "CF-Connecting-IP": "198.51.100.91",
    }), env);
    assert.equal(res.status, 403, origin);
    assert.deepEqual(await res.json(), { ok: false, reason: "forbidden" });
    assert.equal(res.headers.get("Access-Control-Allow-Origin"), null);
  }
  for (const authorization of ["", "Bearer wrong", "Bearer test-dev-key"]) {
    const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
      method: "POST",
      headers: { Authorization: authorization, "Content-Type": "application/json", "CF-Connecting-IP": "198.51.100.91" },
      body: JSON.stringify({ image: "" }),
    }), env);
    const authorized = authorization === "Bearer test-dev-key";
    assert.equal(res.status, authorized ? 400 : 403);
    assert.deepEqual(await res.json(), { ok: false, reason: authorized ? "bad_image" : "forbidden" });
    assert.equal(res.headers.get("Access-Control-Allow-Origin"), null);
  }
  assert.equal(called, 0);
});

test("mobile preview POST retains the 8/minute, 40/day and 80/global-day limits", async () => {
  assert.equal(RATE_PER_MINUTE, 8);
  assert.equal(RATE_PER_DAY, 40);
  assert.equal(GLOBAL_AI_PER_DAY, 80);
  const t0 = Date.UTC(2026, 11, 6, 0, 0, 0);
  for (const scope of ["minute", "day", "global"]) {
    const limiter = createMemoryLimiter();
    const ip = "198.51.100.92";
    let now = t0;
    if (scope === "global") {
      for (let i = 0; i < GLOBAL_AI_PER_DAY; i++) await limiter.consumeGlobalAi(t0);
    } else {
      const count = scope === "minute" ? RATE_PER_MINUTE : RATE_PER_DAY;
      for (let i = 0; i < count; i++) await limiter.checkAndCountIp(ip, t0 + (scope === "day" ? i * 60000 : 0));
      if (scope === "day") now += RATE_PER_DAY * 60000;
    }
    let called = 0;
    const res = await worker.fetch(allowedPost({ image: detailedJpegB64() }, {
      Origin: PREVIEW_ORIGIN, "CF-Connecting-IP": ip,
    }), {
      __limiter: limiter, __now: now,
      AI: { run: async () => { called += 1; return { response: {} }; } },
    });
    assert.equal(res.status, 429, scope);
    assert.equal((await res.json()).reason, scope === "global" ? "budget" : "rate_limited", scope);
    assert.equal(res.headers.get("Access-Control-Allow-Origin"), PREVIEW_ORIGIN);
    assert.equal(called, 0);
  }
});

test("RecogLimiter enforces per-IP per-minute cap", async () => {
  const lim = createMemoryLimiter();
  const t0 = Date.UTC(2026, 11, 2, 0, 0, 0);
  for (let i = 0; i < RATE_PER_MINUTE; i++) {
    const r = await lim.checkAndCountIp("1.2.3.4", t0);
    assert.equal(r.ok, true, `call ${i + 1}`);
  }
  const over = await lim.checkAndCountIp("1.2.3.4", t0);
  assert.equal(over.ok, false);
  assert.equal(over.reason, "rate_limited");
  assert.equal((await lim.checkAndCountIp("1.2.3.4", t0 + 60000)).ok, true);
  assert.equal((await lim.checkAndCountIp("5.6.7.8", t0)).ok, true);
});

test("RecogLimiter enforces per-IP daily cap and resets at the next UTC day", async () => {
  const lim = createMemoryLimiter();
  const t0 = Date.UTC(2026, 11, 2, 0, 0, 0);
  for (let i = 0; i < RATE_PER_DAY; i++) {
    const r = await lim.checkAndCountIp("1.2.3.4", t0 + i * 60000);
    assert.equal(r.ok, true, `call ${i + 1}`);
  }
  const over = await lim.checkAndCountIp("1.2.3.4", t0 + RATE_PER_DAY * 60000);
  assert.equal(over.ok, false);
  assert.equal(over.reason, "rate_limited");
  assert.equal((await lim.checkAndCountIp("1.2.3.4", t0 + 86400000)).ok, true);
});

test("RecogLimiter enforces the global daily AI budget and resets next UTC day", async () => {
  const lim = createMemoryLimiter();
  const t0 = Date.UTC(2026, 11, 2, 0, 0, 0);
  for (let i = 0; i < GLOBAL_AI_PER_DAY; i++) {
    assert.equal((await lim.consumeGlobalAi(t0)).ok, true, `budget ${i + 1}`);
  }
  const over = await lim.consumeGlobalAi(t0);
  assert.equal(over.ok, false);
  assert.equal(over.reason, "budget");
  assert.equal((await lim.consumeGlobalAi(t0 + 86400000)).ok, true);
});

test("IPv6 addresses in the same /64 share a rate-limit subject", () => {
  assert.equal(ipv6Prefix64("2a09:bac5:d4c1:16d8:0000:0000:01ad:0045"), "2a09:bac5:d4c1:16d8");
  assert.equal(rateLimitSubject("2a09:bac5:d4c1:16d8::1ad:45"), rateLimitSubject("2a09:bac5:d4c1:16d8:0:0:1ad:99"));
  assert.notEqual(rateLimitSubject("2a09:bac5:d4c1:16d8::1"), rateLimitSubject("2a09:bac5:d4c1:16d9::1"));
  assert.equal(rateLimitSubject("203.0.113.9"), "v4:203.0.113.9");
});

test("POST /recognize is 429 after the per-IP minute cap and does not call the model", async () => {
  const limiter = createMemoryLimiter();
  let called = 0;
  const env = {
    __limiter: limiter,
    AI: { run: async () => { called += 1; return { response: "{\"species\":\"turtle\",\"coat\":\"turtle\",\"features\":[\"褐色背甲\"],\"confidence\":1}" }; } },
  };
  const t0 = Date.UTC(2026, 11, 2, 12, 0, 0);
  env.__now = t0;
  for (let i = 0; i < RATE_PER_MINUTE; i++) {
    assert.equal((await limiter.checkAndCountIp("198.51.100.10", t0)).ok, true);
  }
  const res = await worker.fetch(allowedPost({ image: detailedJpegB64() }, { "CF-Connecting-IP": "198.51.100.10" }), env);
  assert.equal(res.status, 429);
  assert.equal((await res.json()).reason, "rate_limited");
  assert.equal(called, 0);
});

test("precheck rejection counts toward the IP cap but not the global AI budget", async () => {
  const limiter = createMemoryLimiter();
  const env = {
    __limiter: limiter,
    AI: { run: async () => { throw new Error("model should not run"); } },
  };
  const t0 = Date.UTC(2026, 11, 2, 12, 0, 0);
  env.__now = t0;
  const bytes = makeJpeg(640, 480, 2086);
  const res = await worker.fetch(allowedPost({ image: Buffer.from(bytes).toString("base64") }, { "CF-Connecting-IP": "198.51.100.20" }), env);
  assert.equal(res.status, 200);
  assert.equal((await res.json()).reason, "no_animal");
  const afterIp = await limiter.checkAndCountIp("198.51.100.20", t0);
  assert.equal(afterIp.ok, true);
  assert.equal(afterIp.perMin, 2);
  const budget = await limiter.consumeGlobalAi(t0);
  assert.equal(budget.ok, true);
  assert.equal(budget.used, 1);
});

test("global AI budget is enforced on POST /recognize and skips the model", async () => {
  const limiter = createMemoryLimiter();
  const t0 = Date.UTC(2026, 11, 2, 12, 0, 0);
  for (let i = 0; i < GLOBAL_AI_PER_DAY; i++) {
    assert.equal((await limiter.consumeGlobalAi(t0)).ok, true);
  }
  let called = 0;
  const env = {
    __limiter: limiter,
    AI: { run: async () => { called += 1; return { response: "{}" }; } },
  };
  env.__now = t0;
  const res = await worker.fetch(allowedPost({ image: detailedJpegB64() }, { "CF-Connecting-IP": "198.51.100.30" }), env);
  assert.equal(res.status, 429);
  assert.equal((await res.json()).reason, "budget");
  assert.equal(called, 0);
});

test("missing limiter fails closed without calling the model", async () => {
  let called = false;
  const env = {
    AI: { run: async () => { called = true; return { response: "{}" }; } },
  };
  const res = await worker.fetch(allowedPost({ image: detailedJpegB64() }, { "CF-Connecting-IP": "198.51.100.40" }), env);
  assert.equal(res.status, 429);
  assert.equal((await res.json()).reason, "rate_limited");
  assert.equal(called, false);
});

test("clientIp only uses CF-Connecting-IP and ignores X-Forwarded-For", () => {
  const cf = new Request("https://example/recognize", {
    headers: { "CF-Connecting-IP": "203.0.113.50", "X-Forwarded-For": "1.2.3.4, 5.6.7.8" },
  });
  assert.equal(clientIp(cf), "203.0.113.50");
  const xffOnly = new Request("https://example/recognize", {
    headers: { "X-Forwarded-For": "1.2.3.4" },
  });
  assert.equal(clientIp(xffOnly), null);
  const emptyCf = new Request("https://example/recognize", {
    headers: { "CF-Connecting-IP": "   ", "X-Forwarded-For": "1.2.3.4" },
  });
  assert.equal(clientIp(emptyCf), null);
  const missing = new Request("https://example/recognize");
  assert.equal(clientIp(missing), null);
});

test("POST /recognize without CF-Connecting-IP is rejected even if XFF is present", async () => {
  const limiter = createMemoryLimiter();
  let called = 0;
  const env = {
    __limiter: limiter,
    AI: { run: async () => { called += 1; return { response: "{}" }; } },
  };
  const t0 = Date.UTC(2026, 11, 4, 12, 0, 0);
  env.__now = t0;
  const res = await worker.fetch(allowedPost({ image: detailedJpegB64() }, { "X-Forwarded-For": "1.2.3.4" }), env);
  assert.equal(res.status, 400);
  assert.equal((await res.json()).reason, "no_client_ip");
  assert.equal(called, 0);
  const after = await limiter.checkAndCountIp("1.2.3.4", t0);
  assert.equal(after.perMin, 1);
  assert.equal(after.ok, true);
});

test("POST /recognize rejects unknown image formats before the model and budget", async () => {
  const limiter = createMemoryLimiter();
  let called = 0;
  const env = {
    __limiter: limiter,
    AI: { run: async () => { called += 1; return { response: "{}" }; } },
  };
  const t0 = Date.UTC(2026, 11, 4, 13, 0, 0);
  env.__now = t0;
  const garbage = Buffer.alloc(64, 0x41).toString("base64");
  const res = await worker.fetch(allowedPost({ image: garbage }, { "CF-Connecting-IP": "198.51.100.60" }), env);
  assert.equal(res.status, 400);
  assert.equal((await res.json()).reason, "bad_image");
  assert.equal(called, 0);
  const budget = await limiter.consumeGlobalAi(t0);
  assert.equal(budget.ok, true);
  assert.equal(budget.used, 1);
  const afterIp = await limiter.checkAndCountIp("198.51.100.60", t0);
  assert.equal(afterIp.perMin, 2);
});

test("RecogLimiterDO delegates to the same limiter logic", async () => {
  const store = new Map();
  const state = {
    storage: {
      async get(key) { return store.get(key); },
      async put(key, value) { store.set(key, value); },
    },
  };
  const dos = new RecogLimiterDO(state, {});
  const t0 = Date.UTC(2026, 11, 2, 0, 0, 0);
  for (let i = 0; i < RATE_PER_MINUTE; i++) {
    assert.equal((await dos.checkAndCountIp("10.0.0.1", t0)).ok, true);
  }
  assert.equal((await dos.checkAndCountIp("10.0.0.1", t0)).ok, false);
  assert.equal((await dos.consumeGlobalAi(t0)).ok, true);
});

test("getLimiter wraps a fetch-only Durable Object stub and counts", async () => {
  const store = new Map();
  const dos = new RecogLimiterDO({
    storage: {
      async get(key) { return store.get(key); },
      async put(key, value) { store.set(key, value); },
    },
  }, {});
  let called = false;
  const env = {
    RECOG_LIMITER: {
      idFromName: () => "global",
      get: () => ({
        // no RPC methods; only fetch, as in production stubs
        fetch: (input, init) => dos.fetch(input instanceof Request ? input : new Request(input, init)),
      }),
    },
    AI: { run: async () => { called = true; return { response: "{}" }; } },
  };
  const limiter = getLimiter(env);
  const t0 = Date.UTC(2026, 11, 3, 0, 0, 0);
  assert.equal((await limiter.checkAndCountIp("203.0.113.9", t0)).ok, true);
  const res = await worker.fetch(allowedPost({
    image: Buffer.from(makeJpeg(16, 16, 800)).toString("base64"),
  }, { "CF-Connecting-IP": "203.0.113.10" }), env);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: false, reason: "no_animal" });
  assert.equal(called, false);
});


test("POST /recognize with JSON null body returns 400 bad_json with CORS", async () => {
  let called = false;
  const env = {
    __limiter: createMemoryLimiter(),
    AI: { run: async () => { called = true; return { response: "{}" }; } },
  };
  const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
    method: "POST",
    headers: {
      Origin: "https://yanmeng0113-ctrl.github.io",
      "Content-Type": "application/json",
      "CF-Connecting-IP": "198.51.100.80",
    },
    body: "null",
  }), env);
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(), { ok: false, reason: "bad_json" });
  assert.equal(res.headers.get("Access-Control-Allow-Origin"), "https://yanmeng0113-ctrl.github.io");
  assert.equal(called, false);
});

test("POST /recognize with JSON array body returns 400 bad_json", async () => {
  const env = {
    __limiter: createMemoryLimiter(),
    AI: { run: async () => ({ response: "{}" }) },
  };
  const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
    method: "POST",
    headers: {
      Origin: "https://yanmeng0113-ctrl.github.io",
      "Content-Type": "application/json",
      "CF-Connecting-IP": "198.51.100.81",
    },
    body: "[1,2,3]",
  }), env);
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(), { ok: false, reason: "bad_json" });
});

test("POST /recognize with malformed JSON returns 400 bad_json with CORS", async () => {
  const env = {
    __limiter: createMemoryLimiter(),
    AI: { run: async () => ({ response: "{}" }) },
  };
  const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
    method: "POST",
    headers: {
      Origin: "https://yanmeng0113-ctrl.github.io",
      "Content-Type": "application/json",
      "CF-Connecting-IP": "198.51.100.82",
    },
    body: "{not-json",
  }), env);
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(), { ok: false, reason: "bad_json" });
  assert.equal(res.headers.get("Access-Control-Allow-Origin"), "https://yanmeng0113-ctrl.github.io");
});

test("POST /recognize rejects oversized Content-Length before parsing", async () => {
  let called = false;
  const env = {
    __limiter: createMemoryLimiter(),
    AI: { run: async () => { called = true; return { response: "{}" }; } },
  };
  const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
    method: "POST",
    headers: {
      Origin: "https://yanmeng0113-ctrl.github.io",
      "Content-Type": "application/json",
      "CF-Connecting-IP": "198.51.100.83",
      "Content-Length": String(MAX_BODY_BYTES + 1),
    },
    // Body may be ignored once Content-Length check fails; keep tiny
    body: "{}",
  }), env);
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(), { ok: false, reason: "bad_json" });
  assert.equal(called, false);
});

test("imageStructurallyDecodable rejects truncated JPEG without EOI", () => {
  const full = makeJpeg(320, 240, 20000);
  assert.equal(imageStructurallyDecodable(full), true);
  const truncated = full.slice(0, full.length - 2); // drop EOI
  assert.equal(imageStructurallyDecodable(truncated), false);
});

test("POST /recognize with truncated JPEG does not call model or spend budget", async () => {
  let called = false;
  const lim = createMemoryLimiter();
  const env = {
    __limiter: lim,
    AI: { run: async () => { called = true; return { response: "{}" }; } },
  };
  const full = makeJpeg(320, 240, 20000);
  const truncated = full.slice(0, full.length - 2);
  const b64 = Buffer.from(truncated).toString("base64");
  const before = await lim.consumeGlobalAi(Date.UTC(2026, 11, 5, 0, 0, 0));
  // reset by using fresh limiter instead
  const lim2 = createMemoryLimiter();
  env.__limiter = lim2;
  const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
    method: "POST",
    headers: {
      Origin: "https://yanmeng0113-ctrl.github.io",
      "Content-Type": "application/json",
      "CF-Connecting-IP": "198.51.100.90",
    },
    body: JSON.stringify({ image: b64 }),
  }), env);
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(), { ok: false, reason: "bad_image" });
  assert.equal(called, false);
  // budget unused: first consume should still succeed for full GLOBAL
  for (let i = 0; i < GLOBAL_AI_PER_DAY; i++) {
    assert.equal((await lim2.consumeGlobalAi(Date.UTC(2026, 11, 5, 1, 0, 0))).ok, true, `budget ${i}`);
  }
});

test("POST /recognize without Content-Length still enforces body size via stream", async () => {
  let called = false;
  const env = {
    __limiter: createMemoryLimiter(),
    AI: { run: async () => { called = true; return { response: "{}" }; } },
  };
  // Build an oversized body without Content-Length by using a stream
  const big = "x".repeat(MAX_BODY_BYTES + 1000);
  const stream = new ReadableStream({
    start(controller) {
      controller.enqueue(new TextEncoder().encode(big));
      controller.close();
    },
  });
  const res = await worker.fetch(new Request("https://pixel-partner-recognize.example/recognize", {
    method: "POST",
    headers: {
      Origin: "https://yanmeng0113-ctrl.github.io",
      "Content-Type": "application/json",
      "CF-Connecting-IP": "198.51.100.91",
      // intentionally omit Content-Length
    },
    body: stream,
    duplex: "half",
  }), env);
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(), { ok: false, reason: "bad_json" });
  assert.equal(called, false);
});


test("BUDGET_WARN_REMAINING stays below the public daily AI cap", () => {
  assert.equal(typeof BUDGET_WARN_REMAINING, "number");
  assert.ok(BUDGET_WARN_REMAINING > 0);
  assert.ok(BUDGET_WARN_REMAINING < GLOBAL_AI_PER_DAY);
  assert.equal(GLOBAL_AI_PER_DAY, 80);
});

test("provider timeout logs only the provider name and preserves the public error contract", async (t) => {
  const warn = t.mock.method(console, "warn", () => {});
  const env = {
    __limiter: createMemoryLimiter(),
    RECOG_PROVIDER: "kimi",
    KIMI_API_KEY: "fixture-credential",
    __fetch: async () => { throw new DOMException("contains fixture-credential", "TimeoutError"); },
  };
  const request = () => allowedPost({ image: detailedJpegB64() }, { "CF-Connecting-IP": "198.51.100.77" });
  const response = await worker.fetch(request(), env);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ok: false, reason: "ai_error" });
  assert.deepEqual(warn.mock.calls.map((call) => call.arguments), [
    ["recog_provider_timeout", { provider: "kimi" }],
  ]);

  env.__fetch = async () => { throw new Error("non-timeout fixture-credential"); };
  const other = await worker.fetch(request(), env);
  assert.equal(other.status, 200);
  assert.deepEqual(await other.json(), { ok: false, reason: "ai_error" });
  assert.equal(warn.mock.callCount(), 1);
});
