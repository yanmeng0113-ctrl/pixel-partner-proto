# 《像素拍档》Pixel Partner — 可玩原型

实拍收服像素宠物：遇见 → 拍照收服 → 按花色匹配已有像素形象 → 喂养培养升级 → 学技能 → 打怪探索 → 二段进化。

- **在线试玩（主入口）**：https://pixel-partner-proto.pages.dev/
- **备用入口**：https://yanmeng0113-ctrl.github.io/pixel-partner-proto/
- **识别接口**：https://pixel-partner-recognize.yanmeng0113.workers.dev/
- **版本核对**：新构建的 `build-info.json` 记录源码提交、源码树、引擎/模板版本及文件摘要。旧包可能没有该文件；不能用仓库 HEAD 或 CI 绿灯推定现网版本。
- **引擎**：Godot 4.4.1，Web 导出关闭线程，使用仓库内 megalean 模板。
- **许可**：见 `LICENSE`（MIT）、`docs/THIRD-PARTY.md`（Godot MIT、字体 OFL 1.1、Built with Llama）。
- **设计基线**：GDD v3.2 冻结稿；本轮不改变养成数值、生成方式或玩法范围。

## 仓库内容

| 路径 | 内容 |
|---|---|
| `game/` | Godot 工程、Web 壳、像素/照片资源、简体子集字体及许可 |
| `backend/` | 识别 Worker、Durable Object 限流和单测 |
| `qa/` | 原生流程/存档/竖屏回归、上传竞态测试、构建与产物验证 |
| `docs/` | 素材清单、致谢、竖屏边界、部署说明 |
| `.github/workflows/` | PR 检查、指定提交的 Web 构建、发布前复验 |

## 本地验证

以下命令均在仓库根目录执行，不请求生产 AI：

```bash
npm --prefix backend test
node --test qa/upload_bridge.test.js
node qa/check-credits.js
node qa/check-shell-source.js
node qa/check-no-deprecated-apis.js
python3 -B -m unittest discover -s qa -p 'test_*.py'
python3 -B qa/run_godot_tests.py --log-dir ../pixel-partner-qa-logs
```

Godot runner 在 Linux x86_64 下载官方4.4.1并核验固定SHA512；可用 `--godot /absolute/path/to/Godot_v4.4.1` 复用该版本。测试使用临时工程及隔离存档，运行时错误、超时、非零退出或缺少完成标记都会失败。坏档负例的预期数据错误按测试逐条精确限定，不允许 SCRIPT ERROR。

原生回归验证业务和控件几何；不能替代 WebGL 浏览器、手机相机、EXIF 方向、输入法键盘或安全区的实际验收。详见 `docs/MOBILE-PORTRAIT-PLAN.md`。

## 构建和发布

先完成并提交分支修改，再构建：

```bash
python3 -B qa/web_build.py build --output ../pixel-partner-web-build --log-dir ../pixel-partner-web-build-logs
python3 -B qa/web_build.py verify --directory ../pixel-partner-web-build/web --expected-source <完整源码提交SHA>
```

输出目录必须为空，`game/` 有未提交修改或新增文件时会拒绝构建，避免测了新代码却导出旧提交。构建从 `git archive HEAD` 取源码。输出包含 `web/`、`build.zip`、`build-receipt.json`；校验会拒绝源码提交不符、文件被改/增删、HTML声明大小不符或超限的产物。

CI 会保存 `web-build-<提交SHA>` artifact；GitHub Pages 发布任务只使用同一工作流刚构建并验证的产物，不再下载固定旧 Release 包。仅 main 的 push 或 main 上的手动运行会发布备用站；PR 只检查和生成审阅产物。

构建后还会从空目录加载实际导出 PCK，验证样本资源映射、上传照片及存档导入/重载/再导出，避免源工程能读原始图片、发布包却不能读的差异漏检。

Cloudflare 主站继续通过现有授权发布流程，必须使用同一个已验证的 `web/`。两站上线后分别核对 `build-info.json`，再做浏览器与真机回归。具体步骤及 Worker 独立发布见 `docs/DEMO-FIXES-AND-DEPLOY.md`。

## 已知边界

- 上传照片经识别物种/花色后，**匹配已有像素形象**；不是即时生成独一无二的原画。压缩后的相遇照片保存在当前浏览器的本地游戏档案。
- 识别失败不开放手选；临时服务错误可由用户主动重试当前图。人脸、无动物等明确拒绝仍要求换图。
- Worker 自身不落盘保存照片，但图像会交给 Cloudflare Workers AI（Built with Llama）。客户端不放共享密钥。
- Origin 白名单只拦浏览器跨站，不是鉴权。全站共同日预算保持80次实际模型调用，不因重试提高；不会自动重试消耗预算。
- 不同 Origin 的浏览器档案不互通，换域名前使用游戏内导出/导入迁移。
- 同一张照片只能收服一次；裁剪/另存另算，本批不改变该规则。
- 一期仅二段进化，溪流湿地及后续玩法不在本轮。
- 样本来自 Wikimedia Commons；游戏内署名和 `docs/CREDITS.md` 必须保留。

## 体积与素材

当前自定义模板的 WASM 约23.21MiB；新构建实际大小以 `build-info.json` 为准。构建门槛为单文件不超过25MiB、PCK不超过15MiB。完整 Noto Sans CJK 制作字体可从 Release `source-assets-fonts` 获取，但不打进 Web 包；仓库已含运行所需的子集字体和资源。

视觉沿用现有素材包和清单，本轮没有更换角色原画、音效或美术风格。
