// This route stays unavailable until the server has the game's own WeChat credentials.
// Don't forward URLs, login codes, session data or exception details to the model or logs.
export function wechatConfigured(env) {
  return /^wx[a-f0-9]{16}$/.test(env?.WECHAT_APP_ID || "") &&
    typeof env.WECHAT_APP_SECRET === "string" && !!env.WECHAT_APP_SECRET.trim();
}

export async function verifyWechatLogin(code, env) {
  if (!wechatConfigured(env) || !code || code.length > 256 || /[\s,]/.test(code)) return false;
  try {
    const url = new URL("https://api.weixin.qq.com/sns/jscode2session");
    url.search = new URLSearchParams({
      appid: env.WECHAT_APP_ID, secret: env.WECHAT_APP_SECRET,
      js_code: code, grant_type: "authorization_code",
    });
    const res = await fetch(url, { redirect: "error", signal: AbortSignal.timeout(6000) });
    if (!res.ok) return false;
    const body = await res.json();
    return !!body && (body.errcode === undefined || body.errcode === 0) &&
      typeof body.openid === "string" && !!body.openid.trim() &&
      typeof body.session_key === "string" && !!body.session_key.trim();
  } catch {
    return false;
  }
}
