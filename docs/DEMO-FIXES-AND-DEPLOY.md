# 演示包修复：现状与再次发布步骤

线上试玩与识别接口已经随已合并的 PR #1 及其后续提交发布。本文记录**当前发布方式**，以及后续改动要怎样才能上到现网。不要再按「合并前」或从 Google Drive 拉包的旧说明操作。

## 现状（截至 main `56f616319241db5b4aefc2c414ed2de12e998208`）

- 试玩页：https://yanmeng0113-ctrl.github.io/pixel-partner-proto/
- 识别 Worker：https://pixel-partner-recognize.yanmeng0113.workers.dev
- Pages 流水线从本仓库 GitHub Release 标签 `pages-web-build` 拉取 `build.zip`，按 `.github/workflows/deploy-pages.yml` 里的 sha256 校验后发布。**不是**从 Google Drive 拉包。
- 当前线上 Web 构建对应上述 main 提交时的已发布包（游戏导出完成于 PR #1 合并后；`3f0741b`、`56f6163` 只改了识别 Worker，没有更新游戏包）。
- 本分支若改了 `game/`（识别失败路径、存档缩图比例、样本致谢），**需重新用 Godot 4.4.1 导出 Web、更新 Release 与 sha256、再部署 Pages 后，现网试玩才会生效**。
- 本分支若改了 `backend/`（Durable Object 限流、注释口径），**需另行部署识别 Worker 后才会在现网生效**。本轮不部署 Worker，也不合并、不推 `main`。

## 1. 识别 Worker

源码：`backend/worker.js`，配置：`backend/wrangler.toml`。不要把密钥写入仓库或游戏导出。

```bash
cd backend
# 可选：仅供 curl / wrangler 调试的无 Origin 调用；不要写进 Godot 导出
# npx wrangler secret put RECOG_DEV_KEY
npx wrangler deploy
# 需保留 Workers AI 绑定 name=AI，以及 SQLite Durable Object 绑定
# name=RECOG_LIMITER / class_name=RecogLimiterDO（见 wrangler.toml 的 new_sqlite_classes 迁移）
# 不再使用 RATE_KV：免费版 KV 每天约 1000 次写入，先前「每请求写 2 次、被拒也写、失败后退化成内存计数」的方案在免费版会失效。
```

发布后请确认：

- `GET https://pixel-partner-recognize.yanmeng0113.workers.dev/` 仍返回 `pixel-partner-recognize ok`
- 来自 `https://yanmeng0113-ctrl.github.io` 的 `POST /recognize` 可以通过 CORS
- 其他 Origin 的浏览器预检 / POST 为 403
- 纯色、过小图在进模型前返回 `{"ok":false,"reason":"no_animal"}`
- `confidence < 0.7`、清单外动物返回 `uncertain`；可辨人脸返回 `face`

### Origin 白名单不是鉴权

允许的 Origin 只用于拦住**浏览器跨站**请求（CORS）。这不是身份认证：`curl` 等非浏览器客户端可以伪造 `Origin` 头，仍可能通过。可选的 `RECOG_DEV_KEY` 只给无 Origin 的调试调用，不要写进游戏导出，也不要把白名单说成「安全鉴权」。

### 限流（按 Workers 免费版设计）

Cloudflare 账号按 standard / 未读到付费计划处理，不用需付费的 WAF Rate Limiting。

计数存在一个 SQLite Durable Object 里（免费版可用；免费额度包括每天 10 万次 DO 请求、10 万行写入等，日切 UTC 00:00 / 北京时间 08:00）。不写 Workers KV，因此不受免费版约 1000 次/天的 KV 写入上限影响。

- 单 IP：每分钟 8 次、每天 40 次。IPv6 按 `/64` 聚合。所有通过来源检查的 `POST /recognize` 都计数（含预检拒绝）。
- 全站共同日预算：每天 80 次实际调用 Workers AI。预检拒绝不计入该预算。超限返回 429 / `budget`。
- Durable Object 不可用或未绑定时**拒绝请求**，不再退化为单实例内存计数。

Workers 自带的 Rate Limiting binding 周期只有 10 或 60 秒，且按机房近似计数，无法单独落实严格的全站日预算，因此本方案以 Durable Object 为准。

本地校验（不调用模型、不需要 Cloudflare 登录）：

```bash
cd backend && npm test
```

## 2. Godot HTML5 导出与 Pages

只改源码不会更新试玩页。当前流水线从 GitHub Release 拉包：

1. 用 Godot **4.4.1** 打开 `game/`（Web 预设已关闭 thread support）。
2. 按现有 Web 预设导出到 `../build/web/index.html`（导出目录可按本机习惯调整，不要把密钥或 `.env` 打进包）。样本致谢在 `game/scripts/main.gd` 与 `game/samples/credits.json`，导出后会出现在试玩页的「样本致谢」。
3. 将导出的 `web/` 打成 `build.zip`（压缩包根目录为 `web/`）。
4. 把 `build.zip` 上传到本仓库 GitHub Release 标签 `pages-web-build`（可用 `gh release upload pages-web-build build.zip --clobber`，若标签不存在则先 `gh release create`）。
5. 把 `.github/workflows/deploy-pages.yml` 里的 sha256 改成新包的值，推到 `main`（或手动 `workflow_dispatch`）以部署 Pages。

未完成上述步骤时，https://yanmeng0113-ctrl.github.io/pixel-partner-proto/ 仍是旧构建。
