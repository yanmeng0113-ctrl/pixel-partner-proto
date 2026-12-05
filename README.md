# 《像素拍档》Pixel Partner — 可玩原型

实拍收服像素宠物：遇见 → 拍照收服 → 按花色匹配已有像素形象 → 喂养培养升级 → 学技能 → 打怪探索 → 二段进化。

- **在线试玩**：https://yanmeng0113-ctrl.github.io/pixel-partner-proto/（Actions 从 GitHub Release `pages-web-build` 部署 Web 构建）
- **当前线上包对应的仓库提交**：`0c95983d4354b620b8ba3f63a419ea53a7be01b7`（Round2 PR #10 合并；pck≈8.8MiB，wasm≈41.7MiB 仍超 CF Pages 单文件约 25MiB 上限，需后续自定义模板/wasm-opt）
- **引擎**：Godot 4.4.1（Web 导出，thread support off）
- **设计基线**：GDD v3.2 冻结稿（框架案/完整包存于制作目录，未随仓发布）

## 仓库内容

| 路径 | 内容 |
|---|---|
| `game/` | Godot 工程源码：`project.godot`、`main.tscn`、`scripts/`（gamedata 数值表 / state 存档 / main 全流程 UI 与战斗）、`samples/index.json` 样本索引、`samples/credits.json` 样本致谢 |
| `backend/` | 识别 Worker 源码、Durable Object 限流与本地单测。发布步骤见 `docs/DEMO-FIXES-AND-DEPLOY.md` |
| `docs/` | 素材包三份 MANIFEST（物种一段 / 二段进化 / 背景图标）＋样本照片来源清单（Wikimedia Commons 开放许可，逐张登记） |
| `qa/` | 无头实玩驱动 `drive.js` ＋全程步骤 `stepsFINAL2.json`（收服→喂养→学技能→进化→委托→战斗→重进存档） |
| `.github/workflows/` | 部署流水线：拉取 Web 构建包 → 校验 sha256 → 发布 GitHub Pages |

## 素材纪律

游戏内视觉全部走素材包：专属生成原画 → 品红色键去背 → sprite＋rects＋源文件留档。猫/狗花色用 Gate 0 对照包（BC/BD 系列），其余物种 PS 系列、二段进化 PE 系列、背景 BG 系列、图标 IC 系列，清单见 `docs/`。

## 已知边界（原型口径）

- 上传照片在本原型中为识别物种/花色后按花色**匹配已有像素形象**，原图进入玩家当前浏览器的本地档案；不是按这张照片即时生成独一无二的像素宠。离线重绘管线为后续事项。
- 识别走公开演示接口：Worker **自身不落盘保存照片**，但会把图像发给 Cloudflare Workers AI；模型服务商的保留与处理策略以官方条款为准。客户端不放置「生产密钥」冒充完整鉴权。
- 一期只做二段进化；溪流湿地章节为二期。
- 本构建为 Web 验证版；正式容器（微信小程序）为后续阶段。
- 识别接口的 Origin 白名单只拦浏览器跨站，不是鉴权；`curl` 伪造 Origin 仍可能通过。详情见 `docs/DEMO-FIXES-AND-DEPLOY.md`。
- 样本照片来自 Wikimedia Commons（CC BY / BY-SA / GFDL / 公有领域），游戏内「样本致谢」与 `docs/SAMPLE-SOURCES.md` 列出作者与许可。重新导出并部署后，公开试玩页才能看到署名。

## 第二轮备注（体积 / 手机）

- 试玩页目标：`index.pck` ≤ 15 MiB；字体为简体子集（GB2312+ASCII+局内符号，取自 Noto Sans CJK SC，见 `game/NotoSansSC-Subset.otf` 与 `game/NotoSansSC-OFL.txt`）。完整 TTC 源字体过大，以独立 Release 附件提供，不进入 `pages-web-build`。
- `game/assets/` 与 `game/samples/` 图片已纳入仓库（背景 WebP、样本长边≤800）。
- 手机请横屏游玩；竖屏会显示遮罩。完整竖屏布局仅规划，本轮不实施。
- 同一张照片（按内容摘要+本机盐）只能收服一次；裁剪/另存可绕过，本批不处理。
