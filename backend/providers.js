// 视觉模型供应商接口：《像素拍档》识别后端
// 统一返回值 = 「模型原始输出」（字符串或已解析对象），与现行 logic.js 对 r.response 的消费方式兼容：
// logic.js 后续的抽 JSON + evaluateModelResult 校验链一字不改。
//
// 供应商选择：env.RECOG_PROVIDER === "doubao" 时用豆包（火山方舟），=== "kimi" 时用 Kimi（月之暗面 Moonshot），
// 未设置或其它值一律 llama（默认行为与现行完全一致）。

export const LLAMA_MODEL = "@cf/meta/llama-3.2-11b-vision-instruct";
export const DOUBAO_ENDPOINT = "https://ark.cn-beijing.volces.com/api/v3/chat/completions";
export const KIMI_ENDPOINT = "https://api.moonshot.cn/v1/chat/completions";
// 占位缺省值：仅当 env.KIMI_MODEL 未设置时使用，上线前须实测挑定可用的视觉模型名后以 env 覆盖，不要改这里充数。
export const KIMI_DEFAULT_MODEL = "kimi-k2.6";

/**
 * 按 base64 前缀粗判图片 mime。
 * JPEG 魔数 FF D8 → base64 前缀 "/9j/"；PNG 魔数 89 50 4E 47 → base64 前缀 "iVBOR"。
 * 判断不了默认 jpeg —— 待实测：豆包接口对 mime 与实际格式不一致时的容忍度未实测。
 */
export function detectImageMime(imageB64) {
  const b64 = String(imageB64 || "");
  if (b64.startsWith("iVBOR")) return "png";
  if (b64.startsWith("/9j/")) return "jpeg";
  // 待实测：无法判断时默认 jpeg
  return "jpeg";
}

export async function runLlama({ prompt, imageB64, env }) {
  if (!env || !env.AI || typeof env.AI.run !== "function") {
    throw new Error("llama provider: env.AI.run is not available");
  }
  const r = await env.AI.run(LLAMA_MODEL, { prompt, image: imageB64, max_tokens: 400 });
  // 与现行 logic.js 一致：取 r.response（字符串或对象）
  return r ? r.response : r;
}

export async function runDoubao({ prompt, imageB64, env, fetchImpl }) {
  const apiKey = env && env.ARK_API_KEY;
  const model = env && env.ARK_MODEL;
  if (!apiKey) throw new Error("doubao provider: missing ARK_API_KEY");
  if (!model) throw new Error("doubao provider: missing ARK_MODEL");
  const doFetch = fetchImpl || (env && env.__fetch) || globalThis.fetch;
  if (typeof doFetch !== "function") throw new Error("doubao provider: fetch is not available");

  const mime = detectImageMime(imageB64);
  const dataUrl = `data:image/${mime};base64,${imageB64}`;
  const body = {
    model,
    messages: [
      {
        role: "user",
        content: [
          { type: "text", text: prompt },
          { type: "image_url", image_url: { url: dataUrl } },
        ],
      },
    ],
    max_tokens: 400,
  };

  const res = await doFetch(DOUBAO_ENDPOINT, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${apiKey}`,
    },
    body: JSON.stringify(body),
  });

  const status = res && typeof res.status === "number" ? res.status : 0;
  const ok = res && (typeof res.ok === "boolean" ? res.ok : status >= 200 && status < 300);
  if (!ok) {
    throw new Error(`doubao provider: HTTP ${status || "unknown"}`);
  }

  let data;
  try {
    data = await res.json();
  } catch {
    throw new Error("doubao provider: response is not valid JSON");
  }
  const content = data && data.choices && data.choices[0] && data.choices[0].message
    ? data.choices[0].message.content
    : undefined;
  if (typeof content !== "string" || content === "") {
    throw new Error("doubao provider: missing choices[0].message.content");
  }
  return content;
}

export async function runKimi({ prompt, imageB64, env, fetchImpl }) {
  const apiKey = env && env.KIMI_API_KEY;
  if (!apiKey) throw new Error("kimi provider: missing KIMI_API_KEY");
  // 模型只从 env.KIMI_MODEL 读；未设置时用 KIMI_DEFAULT_MODEL 占位（上线前须实测挑定，见常量注释）。
  const model = (env && env.KIMI_MODEL) || KIMI_DEFAULT_MODEL;
  const doFetch = fetchImpl || (env && env.__fetch) || globalThis.fetch;
  if (typeof doFetch !== "function") throw new Error("kimi provider: fetch is not available");

  const mime = detectImageMime(imageB64);
  const dataUrl = `data:image/${mime};base64,${imageB64}`;
  const body = {
    model,
    messages: [
      {
        role: "user",
        content: [
          { type: "text", text: prompt },
          { type: "image_url", image_url: { url: dataUrl } },
        ],
      },
    ],
    // This task needs a short classification. Preserve the existing budget for other configured models.
    ...(model === "kimi-k2.6" ? { thinking: { type: "disabled" }, max_tokens: 512 } : { max_tokens: 4096 }),
  };

  const res = await doFetch(KIMI_ENDPOINT, {
    method: "POST",
    signal: AbortSignal.timeout(90_000),
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${apiKey}`,
    },
    body: JSON.stringify(body),
  });

  const status = res && typeof res.status === "number" ? res.status : 0;
  const ok = res && (typeof res.ok === "boolean" ? res.ok : status >= 200 && status < 300);
  if (!ok) {
    throw new Error(`kimi provider: HTTP ${status || "unknown"}`);
  }

  let data;
  try {
    data = await res.json();
  } catch {
    throw new Error("kimi provider: response is not valid JSON");
  }
  const content = data && data.choices && data.choices[0] && data.choices[0].message
    ? data.choices[0].message.content
    : undefined;
  if (typeof content !== "string" || content === "") {
    throw new Error("kimi provider: missing choices[0].message.content");
  }
  return content;
}

/**
 * 按 env 选择供应商，返回 { name, run({prompt, imageB64}) }。
 * fetchImpl 仅供单测注入 mock，不发真实请求时使用。
 */
export function createProvider(env, fetchImpl) {
  const wanted = env && env.RECOG_PROVIDER;
  const name = wanted === "doubao" || wanted === "kimi" ? wanted : "llama";
  if (name === "doubao") {
    return {
      name,
      run: ({ prompt, imageB64 }) => runDoubao({ prompt, imageB64, env, fetchImpl }),
    };
  }
  if (name === "kimi") {
    return {
      name,
      run: ({ prompt, imageB64 }) => runKimi({ prompt, imageB64, env, fetchImpl }),
    };
  }
  return {
    name: "llama",
    run: ({ prompt, imageB64 }) => runLlama({ prompt, imageB64, env }),
  };
}

/**
 * 统一入口。
 * @param {object} args
 * @param {string|{run:Function}} [args.provider] 供应商名（"doubao"|"kimi"|"llama"）；未传时读 env.RECOG_PROVIDER；也可直接传 createProvider 返回的对象。
 * @param {string} args.prompt
 * @param {string} args.imageB64 base64 无前缀
 * @param {object} args.env
 * @param {Function} [args.fetchImpl] 仅豆包/Kimi 使用，单测注入 mock fetch
 * @returns {Promise<string|object>} 模型原始输出
 */
export async function runVisionModel({ provider, prompt, imageB64, env, fetchImpl } = {}) {
  if (provider && typeof provider === "object" && typeof provider.run === "function") {
    return provider.run({ prompt, imageB64 });
  }
  if (typeof provider === "string") {
    if (provider === "doubao") return runDoubao({ prompt, imageB64, env, fetchImpl });
    if (provider === "kimi") return runKimi({ prompt, imageB64, env, fetchImpl });
    // 未知值一律 llama，保证默认行为与现行完全一致
    return runLlama({ prompt, imageB64, env });
  }
  const p = createProvider(env, fetchImpl);
  return p.run({ prompt, imageB64 });
}
