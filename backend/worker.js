// 《像素拍档》识别后端：接收照片 base64 → 预检 → Workers AI 视觉模型识别物种/花色/关键特征 → 校验归一化后返回
// 合同：POST /recognize {"image":"<base64,无data:前缀>"}
//   成功 → {"ok":true,"species","coat","features":[],"confidence"}
//   失败 → {"ok":false,"reason"}  reason: no_animal | uncertain | face | rate_limited | forbidden | bad_json | bad_image | ai_error | parse | not_found
//
// 安全口径（演示包）：不向游戏客户端下发密钥。浏览器请求必须来自允许的 Origin；
// 按 IP 限流。可选 Worker 密钥 RECOG_DEV_KEY 仅供无 Origin 的调试调用（curl / wrangler），不得写入游戏导出。

export const SPECIES = ["cat", "dog", "sparrow", "pigeon", "frog", "turtle", "rabbit", "goldfish", "koi"];
export const COATS = {
  cat: ["tabby", "black", "white", "orange", "orangewhite", "cow", "blue", "bluewhite", "silvertabby", "calico", "tortoiseshell", "siamese", "ragdoll"],
  dog: ["golden", "yellowlab", "blacklab", "bichon", "bordercollie", "husky", "bernese", "shiba", "dalmatian", "frenchie", "chocolab"],
};

export const CONFIDENCE_MIN = 0.7;
export const FEATURE_MAX_LEN = 32;
export const FEATURE_MAX_COUNT = 4;
export const RATE_PER_MINUTE = 8;
export const RATE_PER_DAY = 40;
export const MIN_IMAGE_SIDE = 32;
export const SOLID_BYTES_PER_PIXEL = 0.02;

export const ALLOWED_ORIGIN_EXACT = [
  "https://yanmeng0113-ctrl.github.io",
];

export const PROMPT = [
  "You are the recognition engine for a pet photo game. Identify the animal in the photo.",
  "Rules:",
  "- species must be exactly one of: cat, dog, sparrow, pigeon, frog, turtle, rabbit, goldfish, koi.",
  "- If there is no animal in the photo, answer species \"none\".",
  "- If the photo contains a distinguishable human face, set has_face to true and species to \"none\". Do not identify a pet from a portrait of a person.",
  "- If there is an animal but it is NOT in the species list, answer species \"other\". Do NOT map or approximate it to a listed species.",
  "- If species is dog, coat must be exactly one of: golden, yellowlab, blacklab, bichon, bordercollie, husky, bernese, shiba, dalmatian, frenchie, chocolab.",
  "- If species is cat, coat must be exactly one of: tabby, black, white, orange, orangewhite, cow, blue, bluewhite, silvertabby, calico, tortoiseshell, siamese, ragdoll.",
  "- For other listed species, coat is the species word itself.",
  "- features: 2 to 4 short phrases. EVERY phrase MUST be written in Chinese characters (汉字). Never use English words. Describe only the animal's own visible traits (fur or feather color and pattern, ears, tail, eyes, beak). Never mention background, people, or objects. Do not invent missing body parts; only describe what is clearly visible.",
  "- confidence: a number from 0 to 1 for how sure you are that species and coat are correct. If you are guessing, use a value below 0.7.",
  "Reply with ONLY a JSON object: {\"species\":\"...\",\"coat\":\"...\",\"features\":[\"...\"],\"confidence\":0.0,\"has_face\":false}",
].join("\n");

export function isAllowedOrigin(origin) {
  if (!origin) return false;
  if (ALLOWED_ORIGIN_EXACT.includes(origin)) return true;
  try {
    const u = new URL(origin);
    const local = u.hostname === "localhost" || u.hostname === "127.0.0.1";
    return local && (u.protocol === "http:" || u.protocol === "https:");
  } catch {
    return false;
  }
}

export function corsHeaders(origin) {
  const headers = {
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, Authorization",
    Vary: "Origin",
  };
  if (origin && isAllowedOrigin(origin)) {
    headers["Access-Control-Allow-Origin"] = origin;
  }
  return headers;
}

export function hasCjk(text) {
  return /[\u4e00-\u9fff]/.test(String(text || ""));
}

export function normalizeFeatures(features) {
  if (!Array.isArray(features)) return [];
  const out = [];
  for (const raw of features) {
    if (typeof raw !== "string") continue;
    const s = raw.trim();
    if (!s || !hasCjk(s)) continue;
    out.push(cutFeature(s, FEATURE_MAX_LEN));
    if (out.length >= FEATURE_MAX_COUNT) break;
  }
  return out;
}

export function cutFeature(s, maxLen) {
  if (s.length <= maxLen) return s;
  const slice = s.slice(0, maxLen);
  const punc = Math.max(slice.lastIndexOf("，"), slice.lastIndexOf("、"), slice.lastIndexOf("。"), slice.lastIndexOf(" "), slice.lastIndexOf("，"));
  if (punc >= Math.floor(maxLen * 0.5)) return slice.slice(0, punc);
  return slice;
}

export function parseImageDimensions(bytes) {
  if (!(bytes instanceof Uint8Array) || bytes.length < 16) return null;
  if (bytes[0] === 0xff && bytes[1] === 0xd8) return parseJpegDimensions(bytes);
  if (
    bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 &&
    bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a
  ) return parsePngDimensions(bytes);
  return null;
}

function parsePngDimensions(bytes) {
  if (bytes.length < 24) return null;
  const w = readU32(bytes, 16);
  const h = readU32(bytes, 20);
  if (w < 1 || h < 1 || w > 20000 || h > 20000) return null;
  return { width: w, height: h, kind: "png" };
}

function parseJpegDimensions(bytes) {
  let i = 2;
  while (i + 9 < bytes.length) {
    if (bytes[i] !== 0xff) {
      i += 1;
      continue;
    }
    while (i < bytes.length && bytes[i] === 0xff) i += 1;
    if (i >= bytes.length) break;
    const marker = bytes[i];
    i += 1;
    if (marker === 0xd9 || marker === 0xda) break;
    if (marker >= 0xd0 && marker <= 0xd7) continue;
    if (i + 2 > bytes.length) break;
    const len = (bytes[i] << 8) | bytes[i + 1];
    if (len < 2) break;
    const sof = (marker >= 0xc0 && marker <= 0xc3) || (marker >= 0xc5 && marker <= 0xc7) ||
      (marker >= 0xc9 && marker <= 0xcb) || (marker >= 0xcd && marker <= 0xcf);
    if (sof && i + 7 <= bytes.length) {
      const h = (bytes[i + 3] << 8) | bytes[i + 4];
      const w = (bytes[i + 5] << 8) | bytes[i + 6];
      if (w < 1 || h < 1) return null;
      return { width: w, height: h, kind: "jpeg" };
    }
    i += len;
  }
  return null;
}

function readU32(bytes, offset) {
  return ((bytes[offset] << 24) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3]) >>> 0;
}

export function precheckImage(bytes) {
  if (!(bytes instanceof Uint8Array) || bytes.length < 32) {
    return { ok: false, reason: "bad_image" };
  }
  const dim = parseImageDimensions(bytes);
  if (!dim) {
    return { ok: true, reason: null, dim: null };
  }
  if (dim.width < MIN_IMAGE_SIDE || dim.height < MIN_IMAGE_SIDE) {
    return { ok: false, reason: "no_animal" };
  }
  const bpp = bytes.length / (dim.width * dim.height);
  if (bpp < SOLID_BYTES_PER_PIXEL) {
    return { ok: false, reason: "no_animal" };
  }
  return { ok: true, reason: null, dim };
}

export function evaluateModelResult(obj) {
  if (!obj || typeof obj !== "object") return { ok: false, reason: "parse" };
  if (obj.has_face === true) return { ok: false, reason: "face" };
  const sp = String(obj.species || "");
  if (sp === "none" || sp === "") return { ok: false, reason: "no_animal" };
  if (sp === "other" || !SPECIES.includes(sp)) return { ok: false, reason: "uncertain" };
  const conf = typeof obj.confidence === "number" && Number.isFinite(obj.confidence) ? obj.confidence : null;
  if (conf === null || conf < CONFIDENCE_MIN) return { ok: false, reason: "uncertain" };
  let coat = String(obj.coat || "");
  if (COATS[sp]) {
    if (!COATS[sp].includes(coat)) return { ok: false, reason: "uncertain" };
  } else {
    coat = sp;
  }
  return {
    ok: true,
    species: sp,
    coat,
    features: normalizeFeatures(obj.features),
    confidence: conf,
  };
}

function json(obj, status, cors) {
  return new Response(JSON.stringify(obj), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

function clientIp(request) {
  return request.headers.get("CF-Connecting-IP") ||
    (request.headers.get("X-Forwarded-For") || "").split(",")[0].trim() ||
    "unknown";
}

function bearerToken(request) {
  const h = request.headers.get("Authorization") || "";
  const m = h.match(/^Bearer\s+(.+)$/i);
  return m ? m[1].trim() : "";
}

export function authorizeRequest(request, env) {
  const origin = request.headers.get("Origin");
  if (origin) {
    return isAllowedOrigin(origin) ? { ok: true, via: "origin" } : { ok: false, reason: "forbidden" };
  }
  const key = env && env.RECOG_DEV_KEY;
  if (key && bearerToken(request) === String(key)) {
    return { ok: true, via: "dev_key" };
  }
  return { ok: false, reason: "forbidden" };
}

const memRate = new Map();

function memCount(key, windowMs) {
  const now = Date.now();
  const rec = memRate.get(key);
  if (!rec || now - rec.start >= windowMs) {
    memRate.set(key, { start: now, count: 1 });
    return 1;
  }
  rec.count += 1;
  return rec.count;
}

async function incrementWindow(cache, url, windowSeconds) {
  const mem = memCount(url, windowSeconds * 1000);
  let cached = 0;
  if (cache && typeof cache.match === "function") {
    try {
      const req = new Request(url, { method: "GET" });
      const hit = await cache.match(req);
      let count = 1;
      if (hit) {
        const n = parseInt(await hit.text(), 10);
        count = (Number.isFinite(n) ? n : 0) + 1;
      }
      await cache.put(req, new Response(String(count), {
        headers: { "Cache-Control": `max-age=${windowSeconds}`, "Content-Type": "text/plain" },
      }));
      cached = count;
    } catch {
      cached = 0;
    }
  }
  return Math.max(mem, cached);
}

export async function rateLimitOk(request, env) {
  const ip = encodeURIComponent(clientIp(request));
  const minute = Math.floor(Date.now() / 60000);
  const day = Math.floor(Date.now() / 86400000);
  const kv = env && env.RATE_KV;
  // workers.dev 上 Cache API 不会跨请求持久化；用 KV 做共享计数，内存只作同隔离的补齐。
  const perMin = await incrementStore(kv, `m:${ip}:${minute}`, 120);
  const perDay = await incrementStore(kv, `d:${ip}:${day}`, 172800);
  if (perMin > RATE_PER_MINUTE || perDay > RATE_PER_DAY) return false;
  return true;
}

async function incrementStore(kv, key, ttlSeconds) {
  const mem = memCount(key, ttlSeconds * 1000);
  let remote = 0;
  if (kv && typeof kv.get === "function") {
    try {
      const cur = parseInt((await kv.get(key)) || "0", 10);
      remote = (Number.isFinite(cur) ? cur : 0) + 1;
      await kv.put(key, String(remote), { expirationTtl: Math.max(60, ttlSeconds) });
    } catch {
      remote = 0;
    }
  }
  return Math.max(mem, remote);
}

function b64ToBytes(b64) {
  try {
    const bin = atob(b64);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

export default {
  async fetch(request, env) {
    const origin = request.headers.get("Origin");
    const cors = corsHeaders(origin);
    if (request.method === "OPTIONS") {
      if (origin && !isAllowedOrigin(origin)) {
        return new Response(null, { status: 403, headers: cors });
      }
      return new Response(null, { status: 204, headers: { ...cors, "Access-Control-Max-Age": "86400" } });
    }
    const url = new URL(request.url);
    if (request.method === "GET" && url.pathname === "/") {
      return new Response("pixel-partner-recognize ok", { headers: cors });
    }
    if (request.method !== "POST" || url.pathname !== "/recognize") {
      return json({ ok: false, reason: "not_found" }, 404, cors);
    }
    const auth = authorizeRequest(request, env);
    if (!auth.ok) return json({ ok: false, reason: "forbidden" }, 403, cors);
    if (!(await rateLimitOk(request, env))) {
      return json({ ok: false, reason: "rate_limited" }, 429, cors);
    }
    let body;
    try { body = await request.json(); } catch { return json({ ok: false, reason: "bad_json" }, 400, cors); }
    const b64 = String(body.image || "").replace(/^data:image\/[a-zA-Z]+;base64,/, "");
    if (!b64 || b64.length > 2000000) return json({ ok: false, reason: "bad_image" }, 400, cors);
    const bytes = b64ToBytes(b64);
    if (!bytes) return json({ ok: false, reason: "bad_image" }, 400, cors);
    const pre = precheckImage(bytes);
    if (!pre.ok) return json({ ok: false, reason: pre.reason }, 200, cors);
    let out;
    try {
      const r = await env.AI.run("@cf/meta/llama-3.2-11b-vision-instruct", { prompt: PROMPT, image: b64, max_tokens: 400 });
      out = r.response;
    } catch (e) {
      return json({ ok: false, reason: "ai_error" }, 200, cors);
    }
    let obj = out;
    if (typeof out === "string") {
      const m = out.match(/\{[\s\S]*\}/);
      try { obj = JSON.parse(m ? m[0] : out); } catch { return json({ ok: false, reason: "parse" }, 200, cors); }
    }
    const result = evaluateModelResult(obj);
    if (!result.ok) return json({ ok: false, reason: result.reason }, 200, cors);
    return json({
      ok: true,
      species: result.species,
      coat: result.coat,
      features: result.features,
      confidence: result.confidence,
    }, 200, cors);
  },
};
