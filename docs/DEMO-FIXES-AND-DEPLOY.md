# 演示包修复：现状与再次发布步骤

## 构建与入口（2026-12-06 修复分支）

- 试玩页（GitHub Pages，主入口）：https://yanmeng0113-ctrl.github.io/pixel-partner-proto/
- Cloudflare Pages（旧入口，已冻结）：https://pixel-partner-proto.pages.dev/ —— 2026-12-09 起改用官方模板后 wasm 超其 25 MiB 单文件上限，停留在最后一版 megalean 构建，不再更新
- 手机与网页识别入口为 https://pixel-partner-recognize.pages.dev/recognize
- 竖屏：已移除 `#pp-rotate` 拦截；主页/收服入口可竖屏点击（见 `docs/MOBILE-PORTRAIT-PLAN.md`）
- 导出模板：Godot 4.4.1 官方标准 Web 模板（高级文本服务器），构建时由 `qa/web_build.py` 从官方 Release 下载导出模板包并按固定 SHA512 校验、只取 Web 无线程模板，不入库；2026-12-09 起替换 megalean 精简模板，megalean/ultralean zip 仅保留作桥接 ABI 回归测试夹具

---
## 弱网加载与发布验证

GitHub Pages 地址和浏览器存档来源保持不变。发布时将引擎与游戏包分别压缩并按 1 MiB 分段，用 SHA-256 命名。启动器只对这两项使用分段下载，每项最多并发三段。浏览器可复用已缓存的内容。若某段失败或校验不符，单独重新下载一次。再次失败或不支持流式解压时，使用 Godot 原始整包。完整文件必须随分段一起发布。修改 Godot 模板时先检查预加载函数并运行构建校验。

用户点击选图时浏览器可预先连接识别服务。分段重试不涉及照片，识别请求不会自动重发。验证时应分别记录网络出口、冷启动、选图识别结果和重新打开后的照片，不以 HTTP 成功代替实际游玩。

## 历史压缩记录（Round3，非当前导出配置）

目标：`index.wasm` 原始体积 < 25 MiB，以便免费 Cloudflare Pages 单文件限制。

已试（Godot 4.4.1 源码 + emscripten 3.1.64，均 `threads=no`）：

| 手段 | 约略结果 |
|---|---|
| 官方模板 | ≈ 41.67 MiB |
| `optimize=size disable_3d=yes production=yes` | ≈ 34 MiB |
| + 关 glTF/basis/多玩家/XR 等模块 + fallback 文本服务器 | ≈ 29.7–31 MiB |
| 对上述产物 `wasm-opt -Oz`（开 EH 等特性） | 最优 ≈ **27.57 MiB** |
| `lto=full` + `disable_advanced_gui` | 链接阶段 SIGKILL（内存不足），未产出 |

当时结果仍 **高于 25 MiB**，因此那一版没有原样部署 Cloudflare Pages。当前 Web 预设已切换到 `web_release_nothreads_megalean.zip`，以实际构建清单和 25 MiB 文件门槛为准。CJK 使用 fallback 文本服务器 + 子集字体，仍需真机复测字形。

> 2026-12-09 更新：megalean 的 fallback 文本服务器会在启动时刷约 5,094 条字体 console error（画面无影响，但淹没真实报错）。创作者裁决改用官方标准模板（高级文本服务器）清零，接受 wasm ≈ 41.7 MiB 与首屏下载上涨；发布目标改为 GitHub Pages（单文件上限 100 MiB），Cloudflare Pages 冻结停更。本节以下为历史记录。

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

识别入口使用独立的 Pages 项目 `pixel-partner-recognize`，发布目录仅为 `backend/recognition-entry/`。生产环境和预览环境的服务绑定 `RECOGNIZER` 均指向现有 Worker `pixel-partner-recognize`。请求通过 Cloudflare 内部服务绑定原样送达一次，来源校验、IP 限流与每日额度都由该 Worker 执行。游戏主站仍从 GitHub Pages 发布。

发布后请确认：

- `GET https://pixel-partner-recognize.pages.dev/` 返回 `pixel-partner-recognize ok`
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
- 全站共同日预算：每天 80 次实际调用视觉模型（公开站点为 Kimi）。预检拒绝不计入该预算。超限返回 429 / `budget`。
- Durable Object 不可用或未绑定时**拒绝请求**，不再退化为单实例内存计数。

Workers 自带的 Rate Limiting binding 周期只有 10 或 60 秒，且按机房近似计数，无法单独落实严格的全站日预算，因此本方案以 Durable Object 为准。

本地校验（不调用模型、不需要 Cloudflare 登录）：

```bash
cd backend && npm test
```

## 2. Godot HTML5 导出与 Pages

这轮修复移除了固定下载 `pages-web-build/build.zip` 的旧流程。新的发布链路为：

1. 对当前提交运行后端、上传/导入异步会话、Godot 存档与布局回归，以及启动壳检查。测试脚本错误即使进程返回 0 或输出 PASS，也会导致门槛失败。
2. `qa/web_build.py` 通过 `git archive HEAD game` 导出已提交的工程，在隔离目录导入资源并使用固定版本 Godot **4.4.1** 和构建时下载校验的官方标准模板构建。`game/` 有未提交改动时拒绝构建，防止测试了工作树却发布旧 HEAD。
3. 从空目录加载实际导出的 `index.pck`，验证样本纹理可通过资源重映射读取，上传照片导入、保存、重载及 JSON 导出再导入能保留内容。该原生测试不验证浏览器 WebGL 或 IndexedDB 落盘完成。
4. 生成 `build-info.json`，记录源码提交与源码树、引擎版本、模板哈希和每个文件的大小/SHA256；同时检查 HTML 声明的 PCK/WASM 大小、单文件体积和文件清单。篡改字节、旧提交、缺文件、多文件、符号链接都会被拦截。
5. PR CI 上传 `web-build-<commit>` 供审核。只有 `main` 的部署工作流会把**本次运行**的同一份构建下载、再次校验，并通过独立 job 发布至 GitHub Pages。最终发布步骤会重新读取远端 `main`，拒绝已落后于当前分支的旧运行；只重跑 deploy job 也会检查。发布旧 Release 不再触发部署。

以上保护从新版工作流生效起适用。GitHub 重跑历史运行会使用历史 YAML，不要重跑本修复之前仍下载固定 Release 的旧部署工作流。

本地构建（输出目录必须为空）：

```bash
python3 -B qa/web_build.py build --output /tmp/pixel-partner-build --log-dir /tmp/pixel-partner-build-logs
python3 -B qa/web_build.py verify --directory /tmp/pixel-partner-build/web --expected-source "$(git rev-parse HEAD)" --expected-tree "$(git rev-parse HEAD^{tree})"
```

已有正确版本的引擎时，构建命令可追加 `--godot /absolute/path/to/godot`。Linux 自动下载会校验仓库固定的官方 SHA512。

Cloudflare Pages 需要部署上述同一份 `web/`。本仓库的 GitHub Pages workflow 不会自动更新 Cloudflare。不要把“GitHub Pages 部署成功”当作“两站同时更新”。

发布后分别请求两个站点的 `build-info.json`，比较 `source_sha`、`source_tree` 及文件哈希，并核对实际 HTML 的 `deploy-stamp`。本修复分支最新 stamp 是 `2026-12-07-iphone-readable-picker`（首轮为 `2026-12-06-capture-save-mobile`）；在实际发布与线上核对完成前，不应宣称站点已换包。浏览器复测先硬刷新，避免旧启动壳与新 PCK 混用；不要清除存档所在的站点数据。
