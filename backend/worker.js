// 《像素拍档》识别后端：接收照片 base64 → Workers AI 视觉模型识别物种/花色/关键特征 → 校验归一化后返回
// 合同：POST /recognize {"image":"<base64,无data:前缀>"} → {"ok":true,"species","coat","features":[],"confidence"} 或 {"ok":false,"reason"}
const SPECIES = ["cat", "dog", "sparrow", "pigeon", "frog", "turtle", "rabbit", "goldfish", "koi"];
const COATS = {
  cat: ["tabby", "black", "white", "orange", "orangewhite", "cow", "blue", "bluewhite", "silvertabby", "calico", "tortoiseshell", "siamese", "ragdoll"],
  dog: ["golden", "yellowlab", "blacklab", "bichon", "bordercollie", "husky", "bernese", "shiba", "dalmatian", "frenchie", "chocolab"],
};
const PROMPT = [
  "You are the recognition engine for a pet photo game. Identify the animal in the photo.",
  "Rules:",
  "- species must be exactly one of: cat, dog, sparrow, pigeon, frog, turtle, rabbit, goldfish, koi. If there is no animal in the photo, answer species \"none\".",
  "- If the animal is a real animal not in the list but clearly closest to one listed species by body type (for example a hamster is closest to rabbit, a parrot is closest to pigeon), choose that species.",
  "- If species is dog, coat must be exactly one of: golden, yellowlab, blacklab, bichon, bordercollie, husky, bernese, shiba, dalmatian, frenchie, chocolab.",
  "- If species is cat, coat must be exactly one of: tabby, black, white, orange, orangewhite, cow, blue, bluewhite, silvertabby, calico, tortoiseshell, siamese, ragdoll.",
  "- For other species, coat is the species word itself.",
  "- features: 2 to 4 short phrases IN CHINESE describing only the animal's own visible traits (fur or feather color and pattern, ears, tail, eyes, beak). Never mention background, people, or objects.",
  "- confidence: your confidence from 0 to 1 that species and coat are correct.",
  "Reply with ONLY a JSON object: {\"species\":\"...\",\"coat\":\"...\",\"features\":[\"...\"],\"confidence\":0.0}",
].join("\n");

function json(obj, status, cors) {
  return new Response(JSON.stringify(obj), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

export default {
  async fetch(request, env) {
    const cors = {
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type",
    };
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    const url = new URL(request.url);
    if (request.method === "GET" && url.pathname === "/") {
      return new Response("pixel-partner-recognize ok", { headers: cors });
    }
    if (request.method !== "POST" || url.pathname !== "/recognize") {
      return json({ ok: false, reason: "not_found" }, 404, cors);
    }
    let body;
    try { body = await request.json(); } catch { return json({ ok: false, reason: "bad_json" }, 400, cors); }
    const b64 = String(body.image || "").replace(/^data:image\/[a-zA-Z]+;base64,/, "");
    if (!b64 || b64.length > 2000000) return json({ ok: false, reason: "bad_image" }, 400, cors);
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
    if (!obj || typeof obj !== "object") return json({ ok: false, reason: "parse" }, 200, cors);
    const sp = String(obj.species || "");
    if (!SPECIES.includes(sp)) return json({ ok: false, reason: "no_animal" }, 200, cors);
    let coat = String(obj.coat || "");
    if (COATS[sp]) {
      if (!COATS[sp].includes(coat)) return json({ ok: false, reason: "uncertain" }, 200, cors);
    } else {
      coat = sp;
    }
    const feats = Array.isArray(obj.features)
      ? obj.features.filter((x) => typeof x === "string").slice(0, 4).map((s) => s.slice(0, 16))
      : [];
    const conf = typeof obj.confidence === "number" ? obj.confidence : null;
    return json({ ok: true, species: sp, coat, features: feats, confidence: conf }, 200, cors);
  },
};
