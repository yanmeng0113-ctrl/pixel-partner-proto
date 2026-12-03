// workerd 入口不能导出普通常量和函数，只导出 Durable Object 类与 default。
// 识别与限流逻辑见 ./logic.js。
// 生产环境的 RecogLimiterDO 必须继承 cloudflare:workers 的 DurableObject，
// 桩对象才能进行 RPC / fetch。logic.js 里的同名类仅供 Node 单测直接引用。
import { DurableObject } from "cloudflare:workers";
import { RecogLimiter } from "./logic.js";
export { default } from "./logic.js";

export class RecogLimiterDO extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.limiter = new RecogLimiter(ctx.storage);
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
