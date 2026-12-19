import { createProvider } from "./providers.js";
import { wechatConfigured, verifyWechatLogin } from "./wechat.js";

// 逻辑模块（非常量入口）。workerd 入口是 worker.js，只导出 RecogLimiterDO 与 default。
// 《像素拍档》识别后端：接收照片 base64 → 预检 → Workers AI 视觉模型识别物种/花色/关键特征 → 校验归一化后返回
// 合同：POST /recognize {"image":"<base64,无data:前缀>"}
//   成功 → {"ok":true,"species","coat","features":[],"confidence"}
//   失败 → {"ok":false,"reason"}  reason: no_animal | uncertain | face | rate_limited | budget | forbidden | bad_json | bad_image | ai_error | parse | not_found
//
// Origin 白名单不是鉴权，只拦浏览器跨站（CORS）。curl 等非浏览器客户端可以伪造 Origin 头，仍可能通过。
// 不要把密钥写进游戏客户端或导出包。可选 Worker 密钥 RECOG_DEV_KEY 仅供无 Origin 的调试调用（curl / wrangler）。
//
// 限流用 SQLite Durable Object（Workers 免费版可用），不写 Workers KV，以免撞上免费版每天约 1000 次 KV 写入上限。
//   单 IP：每分钟 8 次、每天 40 次（IPv6 按 /64 聚合）。所有通过来源检查的 POST /recognize 都计数，含被拒请求。
//   全站共同日预算：每天 80 次实际调用 Workers AI（预检拒绝不计入预算），防止刷爆模型配额。
// 日切按 UTC 00:00（北京时间 08:00）。Durable Object 不可用时拒绝请求，不再退化为单实例内存计数。
// Workers Rate Limiting binding 周期只有 10/60 秒、且按机房近似计数，无法单独落实全站日预算，故本方案以 Durable Object 为准。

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
export const GLOBAL_AI_PER_DAY = 80;
/** 剩余次数 ≤ 该值时打预算告警日志（不调高额度；无付费告警通道时以 Workers 日志为准）。 */
export const BUDGET_WARN_REMAINING = 10;
export const MAX_BODY_BYTES = 3_000_000; // ~3MB raw request before full JSON parse
export const MIN_IMAGE_SIDE = 32;
export const SOLID_BYTES_PER_PIXEL = 0.02;

export const ALLOWED_ORIGIN_EXACT = [
  "https://yanmeng0113-ctrl.github.io",
  "https://pixel-partner-proto.pages.dev",
  "https://pr31-mobile-preview.pixel-partner-proto.pages.dev",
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
    // 无法解析为 JPEG/PNG（含魔数对但读不出尺寸）时直接拒绝，避免空耗全局识别额度
    return { ok: false, reason: "bad_image", dim: null };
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

/** 在扣预算前确认 JPEG/PNG 结构可完结（不仅文件头有尺寸）。 */
export function imageStructurallyDecodable(bytes) {
  if (!(bytes instanceof Uint8Array) || bytes.length < 32) return false;
  // JPEG: SOI + 能解析尺寸 + EOI
  if (bytes[0] === 0xff && bytes[1] === 0xd8) {
    if (!parseJpegDimensions(bytes)) return false;
    // 找 EOI；允许末尾填充
    for (let i = bytes.length - 2; i >= 2; i--) {
      if (bytes[i] === 0xff && bytes[i + 1] === 0xd9) return true;
    }
    return false;
  }
  // PNG: 签名 + IHDR + IEND
  if (
    bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 &&
    bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a
  ) {
    if (!parsePngDimensions(bytes)) return false;
    // IEND chunk type at len-8..len-4 typically; scan last 24 bytes for IEND
    const n = bytes.length;
    for (let i = 8; i + 8 <= n; i++) {
      if (bytes[i] === 0x49 && bytes[i + 1] === 0x45 && bytes[i + 2] === 0x4e && bytes[i + 3] === 0x44) {
        return true;
      }
    }
    return false;
  }
  return false;
}

/** 不信任 Content-Length：流式读取并强制硬上限。超限返回 null。 */
export async function readBodyLimited(request, maxBytes = MAX_BODY_BYTES) {
  const cl = request.headers.get("Content-Length");
  if (cl != null && cl !== "") {
    const n = Number(cl);
    if (!Number.isFinite(n) || n < 0 || n > maxBytes) return null;
  }
  if (!request.body || typeof request.body.getReader !== "function") {
    const ab = await request.arrayBuffer();
    if (ab.byteLength > maxBytes) return null;
    return new Uint8Array(ab);
  }
  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > maxBytes) {
      try { await reader.cancel(); } catch (_) {}
      return null;
    }
    chunks.push(value);
  }
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    out.set(c, off);
    off += c.byteLength;
  }
  return out;
}

export function evaluateModelResult(obj) {
  if (!obj || typeof obj !== "object") return { ok: false, reason: "parse" };
  if (obj.has_face === true) return { ok: false, reason: "face" };
  const sp = String(obj.species || "");
  if (sp === "none" || sp === "") return { ok: false, reason: "no_animal" };
  if (sp === "other" || !SPECIES.includes(sp)) return { ok: false, reason: "uncertain" };
  const conf = typeof obj.confidence === "number" && Number.isFinite(obj.confidence) ? obj.confidence : null;
  if (conf === null || conf < CONFIDENCE_MIN || conf > 1) return { ok: false, reason: "uncertain" };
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

// 只认 Cloudflare 注入的 CF-Connecting-IP。不回退 X-Forwarded-For（可伪造）。
// 缺少或为空时返回 null，由调用方失败安全拒绝。正常经 Cloudflare 的请求都会带该头。
export function clientIp(request) {
  const raw = request.headers.get("CF-Connecting-IP");
  if (typeof raw !== "string") return null;
  const ip = raw.trim();
  return ip ? ip : null;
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

export function utcMinuteKey(now = Date.now()) {
  return Math.floor(now / 60000);
}

export function utcDayKey(now = Date.now()) {
  return Math.floor(now / 86400000);
}

export function ipv6Prefix64(ip) {
  let s = String(ip || "").trim();
  s = s.replace(/^\[/, "").replace(/\]$/, "").split("%")[0];
  if (!s) return "0000:0000:0000:0000";
  const lastColon = s.lastIndexOf(":");
  if (s.includes(".") && lastColon !== -1) {
    // IPv4-mapped / dotted suffix: keep the IPv6 prefix logic on the hex part only
    s = s.slice(0, lastColon);
  }
  let hextets;
  if (s.includes("::")) {
    const [left, right] = s.split("::");
    const l = left ? left.split(":").filter(Boolean) : [];
    const r = right ? right.split(":").filter(Boolean) : [];
    const fill = Math.max(0, 8 - l.length - r.length);
    hextets = [...l, ...Array(fill).fill("0"), ...r];
  } else {
    hextets = s.split(":").filter(Boolean);
  }
  while (hextets.length < 8) hextets.push("0");
  return hextets.slice(0, 4).map((h) => h.toLowerCase().padStart(4, "0")).join(":");
}

export function rateLimitSubject(ip) {
  const raw = String(ip || "unknown").trim() || "unknown";
  if (raw.includes(":")) return "v6:" + ipv6Prefix64(raw);
  return "v4:" + raw;
}

class MemoryStorage {
  constructor() {
    this.map = new Map();
  }
  async get(key) {
    return this.map.has(key) ? this.map.get(key) : undefined;
  }
  async put(key, value) {
    this.map.set(key, value);
  }
}

export function createMemoryLimiter() {
  return new RecogLimiter(new MemoryStorage());
}

export class RecogLimiter {
  constructor(storage) {
    this.storage = storage;
  }

  async _load() {
    const data = await this.storage.get("counts");
    if (data && typeof data === "object") return data;
    return { minutes: {}, days: {}, global: {} };
  }

  async _save(data) {
    await this.storage.put("counts", data);
  }

  _prune(data, minute, day) {
    for (const k of Object.keys(data.minutes || {})) {
      if (!k.endsWith(":" + minute)) delete data.minutes[k];
    }
    for (const k of Object.keys(data.days || {})) {
      if (!k.endsWith(":" + day)) delete data.days[k];
    }
    for (const k of Object.keys(data.global || {})) {
      if (k !== String(day)) delete data.global[k];
    }
  }

  async checkAndCountIp(ip, now = Date.now()) {
    const subject = rateLimitSubject(ip);
    const minute = utcMinuteKey(now);
    const day = utcDayKey(now);
    const data = await this._load();
    this._prune(data, minute, day);
    const mk = `${subject}:${minute}`;
    const dk = `${subject}:${day}`;
    const perMin = data.minutes[mk] || 0;
    const perDay = data.days[dk] || 0;
    if (perMin >= RATE_PER_MINUTE || perDay >= RATE_PER_DAY) {
      await this._save(data);
      return { ok: false, reason: "rate_limited", perMin, perDay };
    }
    data.minutes[mk] = perMin + 1;
    data.days[dk] = perDay + 1;
    await this._save(data);
    return { ok: true, reason: null, perMin: perMin + 1, perDay: perDay + 1 };
  }

  async consumeGlobalAi(now = Date.now()) {
    const day = utcDayKey(now);
    const data = await this._load();
    for (const k of Object.keys(data.global || {})) {
      if (k !== String(day)) delete data.global[k];
    }
    const used = data.global[String(day)] || 0;
    if (used >= GLOBAL_AI_PER_DAY) {
      await this._save(data);
      console.warn(
        JSON.stringify({
          type: "recog_budget_exhausted",
          day: String(day),
          used,
          limit: GLOBAL_AI_PER_DAY,
          remaining: 0,
          msg: "public recog AI daily budget exhausted",
        })
      );
      return { ok: false, reason: "budget", used };
    }
    const next = used + 1;
    data.global[String(day)] = next;
    await this._save(data);
    const remaining = GLOBAL_AI_PER_DAY - next;
    if (remaining <= BUDGET_WARN_REMAINING) {
      console.warn(
        JSON.stringify({
          type: "recog_budget_warn",
          day: String(day),
          used: next,
          limit: GLOBAL_AI_PER_DAY,
          remaining,
          msg: "public recog AI daily budget nearing exhaustion; not raising the 80/day cap",
        })
      );
    }
    return { ok: true, reason: null, used: next };
  }
}

// SQLite Durable Object（wrangler: class_name = RecogLimiterDO, new_sqlite_classes）。
// 不 import "cloudflare:workers"，以便 Node 单测直接引用本文件。
export class RecogLimiterDO {
  constructor(state, _env) {
    this.limiter = new RecogLimiter(state.storage);
  }
  async checkAndCountIp(ip, now) {
    return this.limiter.checkAndCountIp(ip, now);
  }
  async consumeGlobalAi(now) {
    return this.limiter.consumeGlobalAi(now);
  }
  async fetch(request) {
    let body = {};
    try { body = await request.json(); } catch { body = {}; }
    const action = new URL(request.url).pathname.replace(/^\//, "");
    if (action === "checkAndCountIp") {
      return Response.json(await this.checkAndCountIp(body.ip, body.now));
    }
    if (action === "consumeGlobalAi") {
      return Response.json(await this.consumeGlobalAi(body.now));
    }
    return Response.json({ ok: false, reason: "not_found" }, { status: 404 });
  }
}

// workerd 的 Durable Object 桩默认只有 fetch()。
// 直接调 stub.checkAndCountIp 需要 class extends DurableObject（cloudflare:workers），
// 但本文件要给 Node 单测直接 import，不能加这个 import。
// 因此生产路径走 stub.fetch；测试里的 __limiter 或已带方法的桩仍直接使用。
function wrapLimiterStub(stub) {
  if (!stub) return null;
  if (typeof stub.checkAndCountIp === "function" && typeof stub.consumeGlobalAi === "function") {
    return stub;
  }
  if (typeof stub.fetch !== "function") return null;
  const call = async (action, payload) => {
    const res = await stub.fetch(new Request("https://recog-limiter/" + action, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload || {}),
    }));
    if (!res.ok) throw new Error("limiter " + action + " failed");
    return res.json();
  };
  return {
    checkAndCountIp(ip, now) { return call("checkAndCountIp", { ip, now }); },
    consumeGlobalAi(now) { return call("consumeGlobalAi", { now }); },
  };
}

export function getLimiter(env) {
  if (env && env.__limiter) return env.__limiter;
  const ns = env && env.RECOG_LIMITER;
  if (ns && typeof ns.idFromName === "function" && typeof ns.get === "function") {
    return wrapLimiterStub(ns.get(ns.idFromName("global")));
  }
  return null;
}

function clockNow(env) {
  if (env && typeof env.__now === "number" && Number.isFinite(env.__now)) return env.__now;
  return Date.now();
}

export async function rateLimitOk(request, env) {
  const ip = clientIp(request);
  if (!ip) return false;
  const limiter = getLimiter(env);
  if (!limiter || typeof limiter.checkAndCountIp !== "function") return false;
  try {
    const r = await limiter.checkAndCountIp(ip, clockNow(env));
    return !!(r && r.ok);
  } catch {
    return false;
  }
}

async function consumeAiBudget(env) {
  const limiter = getLimiter(env);
  if (!limiter || typeof limiter.consumeGlobalAi !== "function") {
    return { ok: false, reason: "budget" };
  }
  try {
    return await limiter.consumeGlobalAi(clockNow(env));
  } catch {
    return { ok: false, reason: "budget" };
  }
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
    try {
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
      const wechat = url.pathname === "/wechat/recognize" && wechatConfigured(env);
      if (request.method !== "POST" || (url.pathname !== "/recognize" && !wechat)) {
        return json({ ok: false, reason: "not_found" }, 404, cors);
      }
      // A web Origin or debug token never substitutes for a WeChat login.
      const code = wechat ? request.headers.get("X-WeChat-Code") : null;
      if (wechat ? !code : !authorizeRequest(request, env).ok) {
        return json({ ok: false, reason: "forbidden" }, 403, cors);
      }
      if (!clientIp(request)) {
        return json({ ok: false, reason: "no_client_ip" }, 400, cors);
      }
      if (!(await rateLimitOk(request, env))) {
        return json({ ok: false, reason: "rate_limited" }, 429, cors);
      }
      const raw = await readBodyLimited(request, MAX_BODY_BYTES);
      if (!raw) {
        return json({ ok: false, reason: "bad_json" }, 400, cors);
      }
      let body;
      try {
        body = JSON.parse(new TextDecoder().decode(raw));
      } catch {
        return json({ ok: false, reason: "bad_json" }, 400, cors);
      }
      if (body === null || typeof body !== "object" || Array.isArray(body)) {
        return json({ ok: false, reason: "bad_json" }, 400, cors);
      }
      const b64 = String(body.image || "").replace(/^data:image\/[a-zA-Z]+;base64,/, "");
      if (!b64 || b64.length > 2000000) return json({ ok: false, reason: "bad_image" }, 400, cors);
      const bytes = b64ToBytes(b64);
      if (!bytes) return json({ ok: false, reason: "bad_image" }, 400, cors);
      const pre = precheckImage(bytes);
      if (!pre.ok) {
        // bad_image 与请求体无法解码同一口径（HTTP 400）；no_animal 等预检仍为 200
        const status = pre.reason === "bad_image" ? 400 : 200;
        return json({ ok: false, reason: pre.reason }, status, cors);
      }
      // 扣全站预算前再确认图像结构可完结（伪造文件头/截断体不得耗额度）
      if (!imageStructurallyDecodable(bytes)) {
        return json({ ok: false, reason: "bad_image" }, 400, cors);
      }
      // Both routes use the same IP counter, bounded image checks and global budget.
      if (wechat && !(await verifyWechatLogin(code, env))) {
        return json({ ok: false, reason: "forbidden" }, 403, cors);
      }
      const budget = await consumeAiBudget(env);
      if (!budget.ok) {
        return json({ ok: false, reason: "budget" }, 429, cors);
      }
      const provider = createProvider(env);
      let out;
      try {
        out = await provider.run({ prompt: PROMPT, imageB64: b64 });
      } catch (error) {
        if (error?.name === "TimeoutError") {
          console.warn("recog_provider_timeout", { provider: provider.name });
        }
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
    } catch (e) {
      // 任何未捕获异常也带 CORS，避免浏览器侧被当成跨域失败
      return json({ ok: false, reason: "bad_json" }, 400, cors);
    }
  },
};
