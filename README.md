# 《像素拍档》Pixel Partner — 可玩原型

实拍收服像素宠物：遇见 → 拍照收服 → 按花色匹配已有像素形象 → 喂养培养升级 → 学技能 → 打怪探索 → 二段进化。

- **在线试玩（主入口）**：https://yanmeng0113-ctrl.github.io/pixel-partner-proto/
- **旧入口（已冻结，不再更新）**：https://pixel-partner-proto.pages.dev/ —— 2026-12-09 起 Web 导出改用官方标准模板，其 `index.wasm`（约 41.7 MiB）超过 Cloudflare Pages 25 MiB 单文件上限，该站停留在最后一版 megalean 构建。
- **发布溯源**：新流水线从通过测试的提交重新导出；包内 `build-info.json` 记录源码提交、源码树、引擎、模板和各文件 SHA256。以各站实际返回的文件为准，仓库更新不代表两个站都已发布。
- **引擎**：Godot 4.4.1（Web 导出，thread support off）
- **许可**：见根目录 `LICENSE`（MIT）与 `docs/THIRD-PARTY.md`（Godot MIT、Noto CJK OFL 1.1、识别服务说明）
- **设计基线**：GDD v3.2 冻结稿（框架案/完整包存于制作目录，未随仓发布）

## 小屋里的自主外出

伙伴参加过 1 场结算战斗或亲密度达到 5 后，在本次游戏中回到小屋会开始等待。等待 75 至 150 秒后，伙伴会在小屋空闲时自己出门。选图、战斗、导入和打开设置期间都不会发起外出。全家共用 4 小时间隔，从出门时开始计算。

- 外出持续 90 至 150 秒，离线也计时。提前回家没有道具收益。也可以切换其他伙伴继续游玩。
- 50% 带回适合自己的食材 1 份，5% 带回进化材料 1 份，37% 平安回来，8% 受轻伤。轻伤最多养伤 60 秒，也能点「立即照料」免费恢复。不会损失经验、亲密度、照片或道具。
- 抽取结果和时间随外出一起保存。回来后在小屋结算一次，可在相应伙伴的养成页查看最近一次全家外出的结果。外出和养伤中的伙伴暂不出战或支援。

## 伙伴图鉴

从小屋点「图鉴」，用「物种」选伙伴，或按未遇见、待收服、已收服筛选。9 个物种共 31 条，包含猫 13 种花色、狗 11 种花色，以及麻雀、鸽子、青蛙、乌龟、兔子、金鱼和鲤鱼各 1 条。每条有初始与成熟两种形态。变异和个人花纹保留在伙伴档案，同一花色只计一次。

- 野外对手出场即点亮遇见，撤退、战败也保留。每次胜利能遇见当地尚未点亮的一种路遇花色，城市公园 9 种、郊野田野 9 种、山林 8 种，集齐后停止。路遇不消耗伙伴位。
- 照片和样本在确认后看到相遇结果才记入。点「收下它」保存成功后点亮收服，进化后解锁成熟形态。浏览图鉴和选图预览不会增加进度。
- 新记录保留初遇来源和日期。旧存档按已有伙伴和收服标记还原进度，历史战斗缺少对手记录的部分从下次遇见开始算。

## 仓库内容

美术资源与演示照片见[伙伴与场景清单](docs/MANIFEST-companions.md)和[作者与许可](docs/CREDITS.md)。31 种花色各有原形、成熟形与对应样本。

| 路径 | 内容 |
|---|---|
| `game/` | Godot 工程：脚本、Web 壳、`assets/`、`samples/`、简体子集字体 `NotoSansSC-Subset.woff2` + OFL |
| `backend/` | 识别 Worker、Durable Object 限流、单测。发布见 `docs/DEMO-FIXES-AND-DEPLOY.md` |
| `docs/` | MANIFEST、样本致谢、`THIRD-PARTY.md`、竖屏方案、部署说明 |
| `qa/` | `check-credits.js`、无头 `drive.js`、Godot 回归脚本 |
| `.github/workflows/` | `ci.yml`（后端、浏览器会话逻辑、Godot 回归及实际 Web 导出）；`deploy-pages.yml`（同样门槛通过后部署本次构建至 GitHub Pages） |

## 干净克隆如何取资源并导出

1. `git clone https://github.com/yanmeng0113-ctrl/pixel-partner-proto.git && cd pixel-partner-proto`
2. 安装 **Godot 4.4.1**（与现网一致）。仓库已含 `game/assets/`、`game/samples/` 图片与 `game/NotoSansSC-Subset.woff2`。
3. （可选）完整 Noto Sans CJK TTC 制作源：从 Release 标签 **`source-assets-fonts`** 下载，放到 `game/` 仅供本地裁剪；**不要**打进 `pages-web-build`（导出预设已排除 `*NotoSansCJK*`）。
4. 提交 `game/` 的改动后，运行 `python3 -B qa/web_build.py build --output /tmp/pixel-partner-build --log-dir /tmp/pixel-partner-build-logs`。输出目录必须为空。Linux x86_64 会下载并校验固定 SHA512 的官方 Godot 4.4.1 运行时与官方导出模板包（只取其中的 Web 无线程模板，不入库）；其他环境用 `--godot /absolute/path/to/godot` 指定同一版本。
5. 构建输出含 `web/`、`build.zip` 和 `build-receipt.json`。GitHub Pages 的 `main` 流水线会自行构建并部署（现行唯一发布目标）；Cloudflare Pages 已停更（见顶部旧入口说明），不要再往该站发布。细节：`docs/DEMO-FIXES-AND-DEPLOY.md`。

本地门槛（与 CI / 发布 gate 相同）：

```bash
npm --prefix backend test
python3 -B -m unittest discover -s qa -p 'test_*.py'
python3 -B qa/run_godot_tests.py --log-dir /tmp/pixel-partner-qa
node --test qa/web_session_test.cjs
node qa/check-credits.js
node qa/check-shell-source.js
node qa/check-import-shell.js
node qa/check-import-overlay-gdscript.js
node qa/check-no-deprecated-apis.js
# 导出后：
python3 -B qa/web_build.py verify --directory /tmp/pixel-partner-build/web --expected-source "$(git rev-parse HEAD)" --expected-tree "$(git rev-parse HEAD^{tree})"
```

## 素材纪律

游戏内视觉全部走素材包：专属生成原画 → 品红色键去背 → sprite＋rects＋源文件留档。猫/狗花色用 Gate 0 对照包（BC/BD 系列），其余物种 PS 系列、二段进化 PE 系列、背景 BG 系列、图标 IC 系列，清单见 `docs/`。

## 已知边界（原型口径）

- 上传照片在本原型中为识别物种/花色后按花色**匹配已有像素形象**，原图进入玩家当前浏览器的本地档案；不是按这张照片即时生成独一无二的像素宠。
- 识别走公开演示接口：Worker **自身不落盘保存照片**，公开站点通过 Cloudflare Workers 把压缩照片转交 **Kimi（月之暗面）** 识别；客户端不放置共享密钥。全站共同日预算 **80** 次实际调模型（不调高）；接近用尽时 Worker 打 `recog_budget_warn` / `recog_budget_exhausted` 日志（免费 Workers 日志口径，无单独付费告警通道）。
- Origin 白名单只拦浏览器跨站，不是鉴权。不同试玩 Origin（例如未来的 `*.pages.dev` 与 `github.io`）存档不互通，需用游戏内导出/导入迁移。
- 一期只做二段进化；溪流湿地章节为二期。本构建为 Web 验证版。
- 样本照片来自 Wikimedia Commons，见「样本致谢」与 `docs/CREDITS.md`。

## 体积 / 手机

- 构建门槛：`index.pck` ≤ 15 MiB；其他单文件 ≤ 100 MiB（GitHub Pages 单文件上限）。实际大小与哈希记录在每次构建清单中。
- Web 导出使用 Godot 4.4.1 官方标准模板（高级文本服务器）：构建脚本从官方 Release 下载导出模板包、按固定 SHA512 校验后只取 Web 无线程模板，不入库；megalean/ultralean 两个旧模板 zip 仅保留作桥接 ABI 回归测试夹具，不再用于导出。保留启动壳和废弃 API 检查。
- 手机布局新增确认页、收服结果、培养按钮、图鉴及战斗操作的几何回归；通过原生无头测试不等同于通过 iPhone Safari/WebGL 真机验收。修复范围与验证说明见 `docs/FIX-20261206-CAPTURE-SAVE-MOBILE.md`。
- 同一张照片（内容摘要+本机盐）只能收服一次；裁剪/另存可绕过，本批不处理。
