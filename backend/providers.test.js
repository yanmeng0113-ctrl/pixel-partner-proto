import { test } from "node:test";
import assert from "node:assert/strict";
import { runVisionModel, createProvider, runDoubao, runKimi, runLlama, detectImageMime, DOUBAO_ENDPOINT, KIMI_ENDPOINT, KIMI_DEFAULT_MODEL } from "./providers.js";
import { evaluateModelResult, normalizeFeatures } from "./logic.js";

// ---- helpers ----

// JPEG base64 前缀 /9j/ ，PNG 前缀 iVBOR
const JPEG_B64 = "/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==";
const PNG_B64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=";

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

test("detectImageMime distinguishes jpeg/png prefixes and defaults to jpeg", () => {
  assert.equal(detectImageMime(JPEG_B64), "jpeg");
  assert.equal(detectImageMime(PNG_B64), "png");
  assert.equal(detectImageMime("AAAAunknown"), "jpeg");
  assert.equal(detectImageMime(""), "jpeg");
});

// ---- doubao: request construction ----

test("doubao provider builds correct request (URL, Bearer, model from env, image_url data URL, prompt passthrough)", async () => {
  const fetchImpl = mockFetchCapturing(async () => doubaoOkResponse('{"species":"cat","coat":"orange","features":["橘色短毛"],"confidence":0.9,"has_face":false}'));
  const out = await runDoubao({ prompt: "PROMPT-TEXT-123", imageB64: JPEG_B64, env: DOUBAO_ENV, fetchImpl });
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

// ---- llama provider passthrough ----

test("llama provider passes through env.AI.run with original model and params", async () => {
  const calls = [];
  const env = {
    AI: {
      run: async (model, params) => {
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
  await runKimi({ prompt: "classify", imageB64: JPEG_B64, env: { KIMI_API_KEY: "test", KIMI_MODEL: "kimi-k2.6" }, fetchImpl });
  const { init } = fetchImpl.calls[0];
  const body = JSON.parse(init.body);
  assert.deepEqual(body.thinking, { type: "disabled" });
  assert.equal(body.max_tokens, 512);
  assert.ok(init.signal instanceof AbortSignal);
});

const KIMI_ENV = { KIMI_API_KEY: "test-kimi-key", KIMI_MODEL: "test-kimi-model" };

test("kimi provider builds correct request (URL, Bearer, model from env, image_url data URL, prompt passthrough) and returns content verbatim", async () => {
  const payload = '{"species":"dog","coat":"bordercollie","features":["黑白拼色","尖耳朵"],"confidence":0.91,"has_face":false}';
  const fetchImpl = mockFetchCapturing(async () => kimiOkResponse(payload));
  const out = await runKimi({ prompt: "PROMPT-TEXT-456", imageB64: JPEG_B64, env: KIMI_ENV, fetchImpl });
  assert.equal(out, payload);
  assert.equal(fetchImpl.calls.length, 1);
  const { url, init } = fetchImpl.calls[0];
  assert.equal(url, "https://api.moonshot.cn/v1/chat/completions");
  assert.equal(url, KIMI_ENDPOINT);
  assert.equal(init.method, "POST");
  assert.equal(init.headers.Authorization, "Bearer test-kimi-key");
  const body = JSON.parse(init.body);
  assert.equal(body.model, "test-kimi-model");
  assert.equal(body.max_tokens, 4096); // kimi k2.6 reasoning budget, verified live 2026-12-09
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

test("kimi provider falls back to KIMI_DEFAULT_MODEL placeholder when KIMI_MODEL is unset, and routes via runVisionModel/createProvider", async () => {
  const fetchImpl = mockFetchCapturing(async () => kimiOkResponse('{"species":"cat","coat":"black","features":["纯黑短毛"],"confidence":0.9}'));
  const raw = await runVisionModel({ provider: "kimi", prompt: "p", imageB64: JPEG_B64, env: { KIMI_API_KEY: "test-kimi-key" }, fetchImpl });
  const body = JSON.parse(fetchImpl.calls[0].init.body);
  assert.equal(body.model, KIMI_DEFAULT_MODEL);
  assert.equal(KIMI_DEFAULT_MODEL, "kimi-k2.6"); // verified live 2026-12-09; the v1 vision preview returns 404 on this account
  assert.equal(evaluateRaw(raw).ok, true);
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
