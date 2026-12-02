# 演示包安全与界面修复：导出与发布步骤

本分支只改源码，**不会**自动更新线上 GitHub Pages 或识别 Worker。合并前请按下面步骤发布；未完成发布时，线上试玩仍是修复前的构建。

## 1. 识别 Worker（需已有 Cloudflare 账号与该 Worker 的发布权限）

源码：`backend/worker.js`。不要把密钥写入仓库或游戏导出。

```bash
cd backend
# 可选：仅供 curl / wrangler 调试的无 Origin 调用；不要写进 Godot 导出
# npx wrangler secret put RECOG_DEV_KEY
npx wrangler deploy worker.js --name pixel-partner-recognize
# 需保留 Workers AI 绑定 name=AI，以及限流 KV 绑定 name=RATE_KV
# （namespace: pixel-partner-recognize-rate / f1b6aed9e6b844a58ba613867e9c6b36）
```

发布后请确认：

- `GET https://pixel-partner-recognize.yanmeng0113.workers.dev/` 仍返回 `pixel-partner-recognize ok`
- 来自 `https://yanmeng0113-ctrl.github.io` 的 `POST /recognize` 可以通过 CORS
- 其他 Origin 的预检 / POST 为 403
- 纯色、过小图在进模型前返回 `{"ok":false,"reason":"no_animal"}`
- `confidence < 0.7`、清单外动物返回 `uncertain`；可辨人脸返回 `face`

本地校验（不调用模型）：

```bash
cd backend && npm test
```

限流：同一 IP 每分钟 8 次、每天 40 次，超限 429 / `rate_limited`。

## 2. Godot HTML5 导出与 Pages

本仓库的 Pages 流水线从 Google Drive 拉取 `build.zip` 并校验 sha256，**只改源码不会更新试玩页**。

1. 用 Godot **4.4.1** 打开 `game/`（Web 预设已关闭 thread support）。
2. 按现有 Web 预设导出到 `../build/web/index.html`（导出目录可按本机习惯调整，不要把密钥或 `.env` 打进包）。
3. 将导出的 `web/` 打成 `build.zip`（压缩包根目录为 `web/`）。
4. 把 `build.zip` 上传到本仓库 GitHub Release 标签 `pages-web-build`（可用 `gh release upload pages-web-build build.zip --clobber`，若标签不存在则先 `gh release create`）。
5. 把 `.github/workflows/deploy-pages.yml` 里的 sha256 改成新包的值，推到 `main`（或手动 `workflow_dispatch`）以部署 Pages。

未完成第 2 步时，https://yanmeng0113-ctrl.github.io/pixel-partner-proto/ 仍是旧构建。
