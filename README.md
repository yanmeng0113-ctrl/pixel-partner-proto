# 《像素拍档》Pixel Partner — 可玩原型

实拍收服像素宠物：遇见 → 拍照收服 → 按花色匹配已有像素形象 → 喂养培养升级 → 学技能 → 打怪探索 → 二段进化。

- **在线试玩（主入口）**：https://yanmeng0113-ctrl.github.io/pixel-partner-proto/  （bootfix：完整 Godot 启动壳）（Actions 从 GitHub Release `pages-web-build` 部署 Web 构建）
- **当前线上包对应的仓库提交**：`6c17ab10c62791a0bf06686e3a83f2531cf2fac2`（Round3 PR #11；pck≈8.77MiB；wasm≈29.73MiB，仍超 CF Pages 约 25MiB 上限，未部署 pages.dev）
- **引擎**：Godot 4.4.1（Web 导出，thread support off）
- **许可**：见根目录 `LICENSE`（MIT）与 `docs/THIRD-PARTY.md`（Godot MIT、Noto CJK OFL 1.1、Built with Llama）
- **设计基线**：GDD v3.2 冻结稿（框架案/完整包存于制作目录，未随仓发布）

## 仓库内容

| 路径 | 内容 |
|---|---|
| `game/` | Godot 工程：脚本、Web 壳、`assets/`、`samples/`、简体子集字体 `NotoSansSC-Subset.otf` + OFL |
| `backend/` | 识别 Worker、Durable Object 限流、单测。发布见 `docs/DEMO-FIXES-AND-DEPLOY.md` |
| `docs/` | MANIFEST、样本致谢、`THIRD-PARTY.md`、竖屏方案、部署说明 |
| `qa/` | `check-credits.js`、无头 `drive.js`、Godot 回归脚本 |
| `.github/workflows/` | `ci.yml`（PR/`main`：`npm test` + `check-credits`）；`deploy-pages.yml`（同样门槛通过后才部署 Pages） |

## 干净克隆如何取资源并导出

1. `git clone https://github.com/yanmeng0113-ctrl/pixel-partner-proto.git && cd pixel-partner-proto`
2. 安装 **Godot 4.4.1**（与现网一致）。仓库已含 `game/assets/`、`game/samples/` 图片与 `game/NotoSansSC-Subset.otf`。
3. （可选）完整 Noto Sans CJK TTC 制作源：从 Release 标签 **`source-assets-fonts`** 下载，放到 `game/` 仅供本地裁剪；**不要**打进 `pages-web-build`（导出预设已排除 `*NotoSansCJK*`）。
4. 用 Godot 打开 `game/`，按 Web 预设导出到例如 `../build/web/index.html`（先清空过期的 `build/web`）。thread support 保持关闭；自定义 HTML 壳为 `web_shell.html`。
5. 将导出目录打成根目录为 `web/` 的 `build.zip`，上传到 Release `pages-web-build`，更新 `.github/workflows/deploy-pages.yml` 中的 sha256，再部署。细节：`docs/DEMO-FIXES-AND-DEPLOY.md`。

本地门槛（与 CI / 发布 gate 相同）：

```bash
cd backend && npm test
node qa/check-credits.js
node qa/check-shell-source.js
# 导出后：
node qa/check-export-html.js build/web/index.html
```

## 素材纪律

游戏内视觉全部走素材包：专属生成原画 → 品红色键去背 → sprite＋rects＋源文件留档。猫/狗花色用 Gate 0 对照包（BC/BD 系列），其余物种 PS 系列、二段进化 PE 系列、背景 BG 系列、图标 IC 系列，清单见 `docs/`。

## 已知边界（原型口径）

- 上传照片在本原型中为识别物种/花色后按花色**匹配已有像素形象**，原图进入玩家当前浏览器的本地档案；不是按这张照片即时生成独一无二的像素宠。
- 识别走公开演示接口：Worker **自身不落盘保存照片**，但会把图像发给 Cloudflare Workers AI（**Built with Llama**）；客户端不放置共享密钥。全站共同日预算 **80** 次实际调模型（不调高）；接近用尽时 Worker 打 `recog_budget_warn` / `recog_budget_exhausted` 日志（免费 Workers 日志口径，无单独付费告警通道）。
- Origin 白名单只拦浏览器跨站，不是鉴权。不同试玩 Origin（例如未来的 `*.pages.dev` 与 `github.io`）存档不互通，需用游戏内导出/导入迁移。
- 一期只做二段进化；溪流湿地章节为二期。本构建为 Web 验证版。
- 样本照片来自 Wikimedia Commons，见「样本致谢」与 `docs/CREDITS.md`。

## 体积 / 手机

- 目标：`index.pck` ≤ 15 MiB。Round2 现网约 **8.77 MiB**。
- `index.wasm` 官方模板约 **41.67 MiB**，超过 Cloudflare Pages 免费单文件约 25 MiB 上限；Round3 尝试自定义 `optimize=size` + `disable_3d` 模板 / `wasm-opt`。若仍超限，**不以原样部署 CF Pages**，继续以 github.io 为主入口。
- 手机请横屏；竖屏遮罩。完整竖屏布局见 `docs/MOBILE-PORTRAIT-PLAN.md`（未实施）。
- 同一张照片（内容摘要+本机盐）只能收服一次；裁剪/另存可绕过，本批不处理。
