# 演示包修复：现状与再次发布步骤

线上试玩与识别接口已随合并 PR 发布。本文记录**当前发布方式**。不要再按「合并前」或从 Google Drive 拉包的旧说明操作。

## 现状（截至 Round2 发布提交 `ac2c55bdb5a4398d6654b9624f73a5ea7fbb380c`）

- 试玩页（主入口）：https://yanmeng0113-ctrl.github.io/pixel-partner-proto/
- 识别 Worker：https://pixel-partner-recognize.yanmeng0113.workers.dev
- 游戏内容合并提交：`0c95983d4354b620b8ba3f63a419ea53a7be01b7`（PR #10）；Pages 包 sha256 更新提交：`ac2c55b`
- 线上文件（Zeno / 现网核对）：`index.html` sha256 `74ffa6e6…`（4257 B）；`index.pck` `35c3a670…`（9198512 B ≈ 8.77 MiB）；`index.wasm` `e4a43dba…`（43699190 B ≈ 41.67 MiB）
- Pages 流水线从 Release 标签 `pages-web-build` 拉 `build.zip`（根目录须为 `web/`），按 `deploy-pages.yml` 内 sha256 校验。部署前 job `gate` 必须通过 `cd backend && npm test` 与 `node qa/check-credits.js`。
- Worker etag（Round2）：`dde6d7070d0988cb717a9f5c43b295e8678872306124235d90167b9e3002b750`（约 2026-12-05 08:58:46 Asia/Shanghai）
- 完整 Noto CJK TTC：Release `source-assets-fonts`；试玩只用仓库内子集字体。
- 之后改 `game/` 须重新 Godot 4.4.1 导出、更新 Release/sha256、再部署 Pages；改 `backend/` 须另行部署 Worker。

## 公开识别额度监控（免费口径）

- 全站共同日预算固定 **80** 次实际 Workers AI 调用（不调高）。预检拒绝不计入。
- 剩余 ≤ `BUDGET_WARN_REMAINING`（默认 10）时 Worker `console.warn` JSON：`type=recog_budget_warn`；用尽为 `recog_budget_exhausted`。在 Cloudflare 仪表盘查看 Workers 日志即可；不引入付费告警产品，也不把共享密钥放进客户端。

## wasm 压缩尝试（Round3）

目标：`index.wasm` 原始体积 < 25 MiB，以便免费 Cloudflare Pages 单文件限制。

已试（Godot 4.4.1 源码 + emscripten 3.1.64，均 `threads=no`）：

| 手段 | 约略结果 |
|---|---|
| 官方模板 | ≈ 41.67 MiB |
| `optimize=size disable_3d=yes production=yes` | ≈ 34 MiB |
| + 关 glTF/basis/多玩家/XR 等模块 + fallback 文本服务器 | ≈ 29.7–31 MiB |
| 对上述产物 `wasm-opt -Oz`（开 EH 等特性） | 最优 ≈ **27.57 MiB** |
| `lto=full` + `disable_advanced_gui` | 链接阶段 SIGKILL（内存不足），未产出 |

结论：仍 **高于 25 MiB**。按计划 **不** 原样部署 Cloudflare Pages，**不** 改用付费对象存储；主入口保持 github.io。自定义模板 zip 在 `game/export_templates/web_release_nothreads_ultralean.zip`（约 30 MiB wasm，较官方更小）。CJK 改用 fallback 文本服务器 + 子集字体，需人工回归字形。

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
