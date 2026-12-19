import { test } from "node:test";
import assert from "node:assert/strict";
import { runVisionModel, createProvider, runDoubao, runKimi, runLlama, detectImageMime, DOUBAO_ENDPOINT, KIMI_ENDPOINT, KIMI_DEFAULT_MODEL } from "./providers.js";
import { evaluateModelResult, normalizeFeatures } from "./logic.js";

// ---- helpers ----

// JPEG base64 前缀 /9j/ ，PNG 前缀 iVBOR
const JPEG_B64 = "/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==";
const PNG_B64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=";

const WEBP_B64 = Buffer.from("RIFF\x04\x00\x00\x00WEBP", "ascii").toString("base64");

function ftypBox(majorBrand, compatibleBrands = [], { minorVersion = 0, extendedSize = false } = {}) {
  const majorBrandOffset = extendedSize ? 16 : 8;
  const box = Buffer.alloc(majorBrandOffset + 8 + 4 * compatibleBrands.length);
  box.writeUInt32BE(extendedSize ? 1 : box.length);
  box.write("ftyp", 4);
  if (extendedSize) box.writeBigUInt64BE(BigInt(box.length), 8);
  box.write(majorBrand, majorBrandOffset);
  box.writeUInt32BE(minorVersion, majorBrandOffset + 4);
  box.write(compatibleBrands.join(""), majorBrandOffset + 8);
  return box;
}

function mockFetchCapturing(handler) {
  const calls = [];
  const fetchImpl = async (url, init) => {
    calls.push({ url, init });
    return handler(url, init);
  };
  fetchImpl.calls = calls;
  return fetchImpl;
}

function doubaoOkResponse(content) {
  return {
    ok: true,
    status: 200,
    json: async () => ({ choices: [{ message: { content } }] }),
  };
}

// 与 logic.js 相同的消费方式：字符串走正则抽 JSON 后 parse，再过 evaluateModelResult
function evaluateRaw(raw) {
  let obj = raw;
  if (typeof raw === "string") {
    const m = raw.match(/\{[\s\S]*\}/);
    obj = JSON.parse(m ? m[0] : raw);
  }
  return evaluateModelResult(obj);
}

const DOUBAO_ENV = { ARK_API_KEY: "test-ark-key", ARK_MODEL: "test-ark-model" };

// ---- mime detection ----

test("detectImageMime distinguishes JPEG, PNG and a WebP RIFF container", () => {
  assert.equal(detectImageMime(JPEG_B64), "jpeg");
  assert.equal(detectImageMime(PNG_B64), "png");
  assert.equal(detectImageMime(WEBP_B64), "webp");
  for (const header of ["RIFF\x08\x00\x00\x00WAVEWEBP", "NOPE\x04\x00\x00\x00WEBP", "RIFF\x04\x00\x00\x00WEB"]) {
    assert.equal(detectImageMime(Buffer.from(header, "ascii").toString("base64")), "jpeg");
  }
  assert.equal(detectImageMime("AAAAunknown"), "jpeg");
  assert.equal(detectImageMime("!invalid base64!"), "jpeg");
  assert.equal(detectImageMime(""), "jpeg");
});

test("detectImageMime reads ftyp brands and prefers HEIC over generic HEIF", () => {
  for (const brand of ["heic", "heix", "hevc", "hevx", "heim", "heis"]) {
    assert.equal(detectImageMime(ftypBox(brand, ["mif1"]).toString("base64")), "heic", brand);
    assert.equal(detectImageMime(ftypBox("mif1", ["miaf", "msf1", brand]).toString("base64")), "heic", brand);
  }
  assert.equal(detectImageMime(ftypBox("heic", ["mif1"], { extendedSize: true }).toString("base64")), "heic");
  assert.equal(detectImageMime(ftypBox("mif1").toString("base64")), "heif");
  assert.equal(detectImageMime(ftypBox("msf1", ["miaf"]).toString("base64")), "heif");
  assert.equal(detectImageMime(ftypBox("miaf", ["mif1"]).toString("base64")), "heif");
  assert.equal(detectImageMime(ftypBox("avif", ["mif1"]).toString("base64")), "jpeg");
  assert.equal(detectImageMime(ftypBox("mif1", ["avis"]).toString("base64")), "jpeg");

  const minorVersion = Buffer.from("heic").readUInt32BE();
  assert.equal(detectImageMime(ftypBox("isom", [], { minorVersion }).toString("base64")), "jpeg");
  const boxWithSuffix = Buffer.concat([ftypBox("isom"), Buffer.from("mif1heic")]);
  assert.equal(detectImageMime(boxWithSuffix.toString("base64")), "jpeg");
  const truncatedBox = ftypBox("mif1", ["heic"]).subarray(0, 19);
  assert.equal(detectImageMime(truncatedBox.toString("base64")), "jpeg");
});

test("detectImageMime accepts an ftyp box up to 4096 bytes", () => {
  for (const extendedSize of [false, true]) {
    const brandCount = (4096 - (extendedSize ? 24 : 16)) / 4;
    const brands = [...Array(brandCount - 1).fill("isom"), "heic"];
    const atLimit = ftypBox("mif1", brands, { extendedSize });
    const overLimit = ftypBox("mif1", [...brands, "isom"], { extendedSize });
    assert.equal(atLimit.length, 4096);
    assert.equal(overLimit.length, 4100);
    assert.equal(detectImageMime(atLimit.toString("base64")), "heic");
    assert.equal(detectImageMime(overLimit.toString("base64")), "jpeg");
  }
});

// ---- doubao: request construction ----

test("doubao provider builds correct request (URL, Bearer, model from env, image_url data URL, prompt passthrough)", async () => {
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse('{"species":"cat","coat":"orange","features":["橘色短毛"],"confidence":0.9,"has_face":false}'));
  const env = { ARK_API_KEY: " test-ark-key \n", ARK_MODEL: "\ttest-ark-model " };
  const out = await runDoubao({ prompt: "PROMPT-TEXT-123", imageB64: JPEG_B64, env, fetchImpl });
  assert.equal(typeof out, "string");
  assert.equal(fetchImpl.calls.length, 1);
  const { url, init } = fetchImpl.calls[0];
  assert.equal(url, "https://ark.cn-beijing.volces.com/api/v3/chat/completions");
  assert.equal(url, DOUBAO_ENDPOINT);
  assert.equal(init.method, "POST");
  assert.equal(init.headers.Authorization, "Bearer test-ark-key");
  const body = JSON.parse(init.body);
  assert.equal(body.model, "test-ark-model");
  assert.equal(body.max_tokens, 400);
  assert.equal(Array.isArray(body.messages), true);
  assert.equal(body.messages.length, 1);
  assert.equal(body.messages[0].role, "user");
  const content = body.messages[0].content;
  const textPart = content.find((c) => c.type === "text");
  const imgPart = content.find((c) => c.type === "image_url");
  assert.equal(textPart.text, "PROMPT-TEXT-123");
  assert.equal(imgPart.image_url.url, `data:image/jpeg;base64,${JPEG_B64}`);
});

test("doubao provider uses png mime for PNG base64", async () => {
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse('{"species":"cat","coat":"black","features":["纯黑毛"],"confidence":0.9}'));
  await runDoubao({ prompt: "p", imageB64: PNG_B64, env: DOUBAO_ENV, fetchImpl });
  const body = JSON.parse(fetchImpl.calls[0].init.body);
  const imgPart = body.messages[0].content.find((c) => c.type === "image_url");
  assert.equal(imgPart.image_url.url, `data:image/png;base64,${PNG_B64}`);
});

// ---- doubao: success + evaluate chain ----

test("doubao success content is returned verbatim and evaluates to ok:true for a valid cat", async () => {
  const payload = '{"species":"cat","coat":"orange","features":["橘色短毛","圆耳朵"],"confidence":0.92,"has_face":false}';
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse(payload));
  const raw = await runVisionModel({ provider: "doubao", prompt: "p", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl });
  assert.equal(raw, payload);
  const result = evaluateRaw(raw);
  assert.equal(result.ok, true);
  assert.equal(result.species, "cat");
  assert.equal(result.coat, "orange");
  assert.deepEqual(result.features, ["橘色短毛", "圆耳朵"]);
  assert.equal(result.confidence, 0.92);
});

test("doubao low confidence (<0.7) evaluates to uncertain", async () => {
  const payload = '{"species":"cat","coat":"orange","features":["橘色短毛"],"confidence":0.5,"has_face":false}';
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse(payload));
  const raw = await runDoubao({ prompt: "p", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl });
  assert.equal(evaluateRaw(raw).reason, "uncertain");
});

test("doubao illegal coat evaluates to uncertain", async () => {
  const payload = '{"species":"cat","coat":"purple-spotted","features":["紫色斑点毛"],"confidence":0.95,"has_face":false}';
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse(payload));
  const raw = await runDoubao({ prompt: "p", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl });
  assert.equal(evaluateRaw(raw).reason, "uncertain");
});

test("doubao has_face evaluates to face", async () => {
  const payload = '{"species":"none","coat":"","features":[],"confidence":0.95,"has_face":true}';
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse(payload));
  const raw = await runDoubao({ prompt: "p", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl });
  assert.equal(evaluateRaw(raw).reason, "face");
});

test("doubao species none evaluates to no_animal", async () => {
  const payload = '{"species":"none","coat":"","features":[],"confidence":0.95,"has_face":false}';
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse(payload));
  const raw = await runDoubao({ prompt: "p", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl });
  assert.equal(evaluateRaw(raw).reason, "no_animal");
});

test("doubao English features are filtered by normalizeFeatures", async () => {
  const payload = '{"species":"cat","coat":"black","features":["black fur","纯黑短毛","no tail"],"confidence":0.9,"has_face":false}';
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse(payload));
  const raw = await runDoubao({ prompt: "p", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl });
  const result = evaluateRaw(raw);
  assert.equal(result.ok, true);
  assert.deepEqual(result.features, ["纯黑短毛"]);
  // direct check as well
  assert.deepEqual(normalizeFeatures(["black fur", "纯黑短毛"]), ["纯黑短毛"]);
});

// ---- doubao: error cases throw (upper layer maps to ai_error) ----

test("doubao HTTP 500 throws", async () => {
  const fetchImpl = mockFetchCapturing(async () => ({ ok: false, status: 500, json: async () => ({}) }));
  await assert.rejects(
    () => runDoubao({ prompt: "p", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl }),
    /500/
  );
});

test("doubao missing ARK_API_KEY throws", async () => {
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse("{}"));
  await assert.rejects(
    () => runDoubao({ prompt: "p", imageB64: JPEG_B64, env: { ARK_MODEL: "test-ark-model" }, fetchImpl }),
    /ARK_API_KEY/
  );
  assert.equal(fetchImpl.calls.length, 0);
});

test("doubao missing ARK_MODEL throws", async () => {
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse("{}"));
  await assert.rejects(
    () => runDoubao({ prompt: "p", imageB64: JPEG_B64, env: { ARK_API_KEY: "test-ark-key" }, fetchImpl }),
    /ARK_MODEL/
  );
  assert.equal(fetchImpl.calls.length, 0);
});

test("doubao missing choices in response throws", async () => {
  const fetchImpl = mockFetchCapturing(async () => ({ ok: true, status: 200, json: async () => ({}) }));
  await assert.rejects(
    () => runDoubao({ prompt: "p", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl }),
    /choices/
  );
  const fetchImpl2 = mockFetchCapturing(async () => ({ ok: true, status: 200, json: async () => ({ choices: [] }) }));
  await assert.rejects(
    () => runDoubao({ prompt: "p", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl: fetchImpl2 }),
    /choices/
  );
});

test("doubao aborts a pending fetch at 90 seconds", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const controller = new AbortController();
  const timeout = t.mock.method(AbortSignal, "timeout", (ms) => {
    setTimeout(() => controller.abort(new DOMException("mock timeout", "TimeoutError")), ms);
    return controller.signal;
  });
  const fetchImpl = mockFetchCapturing((_url, { signal, body }) => {
    assert.equal(signal, controller.signal);
    const [, image] = JSON.parse(body).messages[0].content;
    assert.equal(image.image_url.url, "data:image/webp;base64," + WEBP_B64);
    return new Promise((_, reject) => {
      signal.addEventListener("abort", () => reject(signal.reason), { once: true });
    });
  });

  const result = runDoubao({ prompt: "p", imageB64: WEBP_B64, env: DOUBAO_ENV, fetchImpl });
  const rejected = assert.rejects(result, { name: "TimeoutError" });
  t.mock.timers.tick(89_999);
  assert.equal(controller.signal.aborted, false);
  t.mock.timers.tick(1);
  await rejected;
  assert.deepEqual(timeout.mock.calls.map(({ arguments: args }) => args), [[90_000]]);
});

// ---- llama provider passthrough ----

function mockLlamaTimers(t) {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  return {
    set: t.mock.method(globalThis, "setTimeout"),
    clear: t.mock.method(globalThis, "clearTimeout"),
  };
}

function assertLlamaTimersCleared(timers, count) {
  assert.equal(timers.set.mock.callCount(), count);
  for (const call of timers.set.mock.calls) assert.equal(call.arguments[1], 60_000);
  assert.deepEqual(
    timers.clear.mock.calls.map((call) => call.arguments[0]),
    timers.set.mock.calls.map((call) => call.result)
  );
}

test("llama provider passes through env.AI.run with original model and params", async (t) => {
  const timers = mockLlamaTimers(t);
  const calls = [];
  const env = {
    AI: {
      async run(model, params) {
        assert.equal(this, env.AI);
        calls.push({ model, params });
        return { response: '{"species":"dog","coat":"shiba","features":["柴犬毛色"],"confidence":0.88}' };
      },
    },
  };
  const raw = await runLlama({ prompt: "HELLO-PROMPT", imageB64: JPEG_B64, env });
  assert.equal(raw, '{"species":"dog","coat":"shiba","features":["柴犬毛色"],"confidence":0.88}');
  assert.equal(calls.length, 1);
  assert.equal(calls[0].model, "@cf/meta/llama-3.2-11b-vision-instruct");
  assert.deepEqual(calls[0].params, { prompt: "HELLO-PROMPT", image: JPEG_B64, max_tokens: 400 });
  // also via unified entry with no provider specified (defaults to llama)
  const raw2 = await runVisionModel({ prompt: "HELLO-PROMPT", imageB64: JPEG_B64, env });
  assert.equal(raw2, raw);
  assert.equal(calls.length, 2);
  // createProvider defaults to llama when RECOG_PROVIDER is unset/other
  assert.equal(createProvider(env).name, "llama");
  assert.equal(createProvider({ ...DOUBAO_ENV, RECOG_PROVIDER: "doubao" }).name, "doubao");
  assert.equal(createProvider({ RECOG_PROVIDER: "something-else" }).name, "llama");
  assertLlamaTimersCleared(timers, 2);
});

test("llama clears its timer on a synchronous throw or rejected binding promise", async (t) => {
  const timers = mockLlamaTimers(t);
  const error = new Error("AI binding unavailable");
  const runs = [
    () => { throw error; },
    () => Promise.reject(error),
  ];
  for (const run of runs) {
    await assert.rejects(runLlama({ prompt: "p", imageB64: JPEG_B64, env: { AI: { run } } }),
      (caught) => caught === error);
  }
  assertLlamaTimersCleared(timers, 2);
});

test("llama rejects a stalled binding at 60 seconds and clears its timer", async (t) => {
  const timers = mockLlamaTimers(t);
  let rejectUpstream;
  const upstream = new Promise((_, reject) => { rejectUpstream = reject; });
  const result = runLlama({ prompt: "p", imageB64: JPEG_B64, env: { AI: { run: () => upstream } } });

  assert.equal(timers.set.mock.calls[0]?.arguments[1], 60_000);
  const rejected = assert.rejects(result, { name: "TimeoutError", message: "llama provider: timeout after 60 seconds" });
  t.mock.timers.tick(59_999);
  assert.equal(timers.clear.mock.callCount(), 0);
  t.mock.timers.tick(1);
  await rejected;
  assertLlamaTimersCleared(timers, 1);
  rejectUpstream(new Error("late upstream rejection"));
});

// ---- kimi provider ----

function kimiOkResponse(content) {
  return {
    ok: true,
    status: 200,
    json: async () => ({ choices: [{ message: { content } }] }),
  };
}

test("Kimi k2.6 photo classification uses a bounded fast request", async () => {
  const fetchImpl = mockFetchCapturing(async () => kimiOkResponse("{}"));
  await runKimi({ prompt: "classify", imageB64: JPEG_B64, env: { KIMI_API_KEY: "test", KIMI_MODEL: "  kimi-k2.6\t" }, fetchImpl });
  const { init } = fetchImpl.calls[0];
  const body = JSON.parse(init.body);
  assert.equal(body.model, "kimi-k2.6");
  assert.deepEqual(body.thinking, { type: "disabled" });
  assert.equal(body.max_tokens, 512);
  assert.ok(init.signal instanceof AbortSignal);
});

const KIMI_ENV = { KIMI_API_KEY: "test-kimi-key", KIMI_MODEL: "test-kimi-model" };

test("kimi provider builds correct request (URL, Bearer, model from env, image_url data URL, prompt passthrough) and returns content verbatim", async () => {
  const payload = '{"species":"dog","coat":"bordercollie","features":["黑白拼色","尖耳朵"],"confidence":0.91,"has_face":false}';
  const fetchImpl = mockFetchCapturing(async () => kimiOkResponse(payload));
  const env = { KIMI_API_KEY: "\t test-kimi-key ", KIMI_MODEL: " test-kimi-model \n" };
  const out = await runKimi({ prompt: "PROMPT-TEXT-456", imageB64: JPEG_B64, env, fetchImpl });
  assert.equal(out, payload);
  assert.equal(fetchImpl.calls.length, 1);
  const { url, init } = fetchImpl.calls[0];
  assert.equal(url, "https://api.moonshot.cn/v1/chat/completions");
  assert.equal(url, KIMI_ENDPOINT);
  assert.equal(init.method, "POST");
  assert.equal(init.headers.Authorization, "Bearer test-kimi-key");
  const body = JSON.parse(init.body);
  assert.equal(body.model, "test-kimi-model");
  assert.equal(body.max_tokens, 4096);
  assert.equal(body.messages.length, 1);
  assert.equal(body.messages[0].role, "user");
  const textPart = body.messages[0].content.find((c) => c.type === "text");
  const imgPart = body.messages[0].content.find((c) => c.type === "image_url");
  assert.equal(textPart.text, "PROMPT-TEXT-456");
  assert.equal(imgPart.image_url.url, `data:image/jpeg;base64,${JPEG_B64}`);
  // returned content passes the unchanged evaluate chain
  const result = evaluateRaw(out);
  assert.equal(result.ok, true);
  assert.equal(result.species, "dog");
  assert.equal(result.coat, "bordercollie");
});

test("kimi routes through the provider selector and defaults when KIMI_MODEL is missing or blank", async () => {
  const payload = '{"species":"cat","coat":"black","features":["纯黑短毛"],"confidence":0.9}';
  for (const model of [undefined, "", " \t\n "]) {
    const env = { KIMI_API_KEY: "test-kimi-key", RECOG_PROVIDER: "kimi" };
    if (model !== undefined) env.KIMI_MODEL = model;
    const fetchImpl = mockFetchCapturing(async () => kimiOkResponse(payload));
    const raw = await runVisionModel({ prompt: "p", imageB64: JPEG_B64, env, fetchImpl });
    const body = JSON.parse(fetchImpl.calls[0].init.body);
    assert.equal(body.model, KIMI_DEFAULT_MODEL);
    assert.equal(KIMI_DEFAULT_MODEL, "kimi-k2.6");
    assert.equal(evaluateRaw(raw).ok, true);
  }
  assert.equal(createProvider({ ...KIMI_ENV, RECOG_PROVIDER: "kimi" }).name, "kimi");
});

test("kimi missing KIMI_API_KEY throws and does not fetch", async () => {
  const fetchImpl = mockFetchCapturing(async () => kimiOkResponse("{}"));
  await assert.rejects(
    () => runKimi({ prompt: "p", imageB64: JPEG_B64, env: { KIMI_MODEL: "test-kimi-model" }, fetchImpl }),
    /KIMI_API_KEY/
  );
  assert.equal(fetchImpl.calls.length, 0);
});

test("kimi HTTP 500 throws", async () => {
  const fetchImpl = mockFetchCapturing(async () => ({ ok: false, status: 500, json: async () => ({}) }));
  await assert.rejects(
    () => runKimi({ prompt: "p", imageB64: JPEG_B64, env: KIMI_ENV, fetchImpl }),
    /500/
  );
});

test("kimi upstream exception (fetch rejects) propagates as a throw", async () => {
  const fetchImpl = mockFetchCapturing(async () => { throw new Error("network down"); });
  await assert.rejects(
    () => runKimi({ prompt: "p", imageB64: JPEG_B64, env: KIMI_ENV, fetchImpl }),
    /network down/
  );
});

test("blank configured credentials and the Doubao model are rejected before fetch", async () => {
  const fetchImpl = mockFetchCapturing(() => { throw new Error("unexpected fetch"); });
  const cases = [
    [runDoubao, { ...DOUBAO_ENV, ARK_API_KEY: " \t" }, /ARK_API_KEY/],
    [runDoubao, { ...DOUBAO_ENV, ARK_MODEL: "\n" }, /ARK_MODEL/],
    [runKimi, { ...KIMI_ENV, KIMI_API_KEY: " \t\n" }, /KIMI_API_KEY/],
  ];
  for (const [run, env, error] of cases) {
    await assert.rejects(run({ prompt: "p", imageB64: JPEG_B64, env, fetchImpl }), error);
  }
  assert.equal(fetchImpl.calls.length, 0);
});

test("HTTP provider body timeout keeps the signal's timeout reason", async (t) => {
  const reason = new DOMException("fixture deadline", "TimeoutError");
  const controller = new AbortController();
  t.mock.method(AbortSignal, "timeout", () => controller.signal);
  const fetchImpl = async () => ({
    ok: true,
    async json() {
      controller.abort(reason);
      throw new DOMException("body aborted", "AbortError");
    },
  });
  await assert.rejects(
    runKimi({ prompt: "p", imageB64: JPEG_B64, env: KIMI_ENV, fetchImpl }),
    (error) => error === reason
  );
});

test("provider selection normalizes config whitespace without changing legacy defaults", () => {
  for (const [value, expected] of [
    [" kimi ", "kimi"], ["doubao\r\n", "doubao"], ["\t ", "llama"],
    ["unknown", "llama"], [undefined, "llama"], [null, "llama"],
  ]) {
    assert.equal(createProvider({ RECOG_PROVIDER: value }).name, expected);
  }
  assert.equal(createProvider(undefined).name, "llama");
});
