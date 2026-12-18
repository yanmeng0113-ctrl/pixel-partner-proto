// 视觉模型供应商接口：《像素拍档》识别后端
// 统一返回值 = 「模型原始输出」（字符串或已解析对象），与现行 logic.js 对 r.response 的消费方式兼容：
// logic.js 后续的抽 JSON + evaluateModelResult 校验链一字不改。
//
// 供应商选择：env.RECOG_PROVIDER === "doubao" 时用豆包（火山方舟），=== "kimi" 时用 Kimi（月之暗面 Moonshot），
// 未设置或其它值时默认用 llama。

export const LLAMA_MODEL = "@cf/meta/llama-3.2-11b-vision-instruct";
export const DOUBAO_ENDPOINT = "https://ark.cn-beijing.volces.com/api/v3/chat/completions";
export const KIMI_ENDPOINT = "https://api.moonshot.cn/v1/chat/completions";
export const KIMI_DEFAULT_MODEL = "kimi-k2.6";

const HEIC_BRANDS = new Set(["heic", "heix", "hevc", "hevx", "heim", "heis"]);
const HEIF_BRANDS = new Set(["mif1", "msf1"]);
const AVIF_BRANDS = new Set(["avif", "avis"]);

/** 按 base64 图片头判断 MIME，未知格式沿用 JPEG 默认值。 */
export function detectImageMime(imageB64) {
  const b64 = String(imageB64 || "");
  if (b64.startsWith("iVBOR")) return "png";
  if (b64.startsWith("/9j/")) return "jpeg";

  try {
    const header = atob(b64.slice(0, 32));
    if (header.startsWith("RIFF")) {
      return header.slice(8, 12) === "WEBP" ? "webp" : "jpeg";
    }
    if (header.length < 16 || header.slice(4, 8) !== "ftyp") return "jpeg";

    // 只读取 ftyp box。兼容品牌位于 major brand 和四字节 minor version 之后。
    const view = new DataView(Uint8Array.from(header, (char) => char.charCodeAt(0)).buffer);
    let boxSize = view.getUint32(0);
    let majorBrandOffset = 8;
    if (boxSize === 1) {
      if (header.length < 24) return "jpeg";
      boxSize = Number(view.getBigUint64(8));
      majorBrandOffset = 16;
    }
    if (boxSize < majorBrandOffset + 8 || boxSize % 4 !== 0 || boxSize > Math.floor(b64.length * 3 / 4)) {
      return "jpeg";
    }
    const box = boxSize <= header.length ? header : atob(b64.slice(0, Math.ceil(boxSize / 3) * 4));
    if (box.length < boxSize) return "jpeg";

    let hasHeif = false;
    let hasAvif = false;
    for (let offset = majorBrandOffset; offset < boxSize; offset += 4) {
      if (offset === majorBrandOffset + 4) continue;
      const brand = box.slice(offset, offset + 4);
      if (HEIC_BRANDS.has(brand)) return "heic";
      hasHeif ||= HEIF_BRANDS.has(brand);
      hasAvif ||= AVIF_BRANDS.has(brand);
    }
    return hasHeif && !hasAvif ? "heif" : "jpeg";
  } catch {
    return "jpeg";
  }
}

export async function runLlama({ prompt, imageB64, env }) {
  if (!env || !env.AI || typeof env.AI.run !== "function") {
    throw new Error("llama provider: env.AI.run is not available");
  }
  let timer;
  try {
    const timeout = new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error("llama provider: timeout after 60 seconds")), 60_000);
    });
    const r = await Promise.race([
      env.AI.run(LLAMA_MODEL, { prompt, image: imageB64, max_tokens: 400 }),
      timeout,
    ]);
    // 与现行 logic.js 一致：取 r.response（字符串或对象）
    return r ? r.response : r;
  } finally {
    clearTimeout(timer);
  }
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
  // KIMI_MODEL 缺失或全为空白时使用 kimi-k2.6。
  const model = String(env.KIMI_MODEL ?? "").trim() || KIMI_DEFAULT_MODEL;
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
    // 未知供应商名沿用 llama 默认选择。
    return runLlama({ prompt, imageB64, env });
  }
  const p = createProvider(env, fetchImpl);
  return p.run({ prompt, imageB64 });
}
