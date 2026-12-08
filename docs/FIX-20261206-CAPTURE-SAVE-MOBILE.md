# 收服、存档与手机操作修复

最初基于 `27f0c0e47f1aab3efc406065ddf03b34e7461bf7`（PR #30），本轮整合主线 `a8ff0f1387248b3d8a90b131df35aabc4812aee3`（PR #32）。首轮 Web stamp 为 `2026-12-06-capture-save-mobile`，截图反馈后的预览为 `2026-12-07-iphone-readable-picker`，上传信箱版为 `2026-12-07-photo-mailbox`，当前存档保护增量为 `2026-12-07-save-session-guards`。stamp 标识源码中的启动壳；是否已经部署，需另核对线上 `build-info.json` 和实际文件。

## 12 月 7 日存档保护增量

- 成功导入新存档后，通过正常页面退出流程作废旧收服会话并返回主页；从其他页面导入也清除残留上传、识别和匹配状态。失败或取消导入不会清掉旧结果及可重试照片。
- 确认、换图、花色选择、收下和放弃回调绑定原会话；最终收下入口必须校验调用方持有的会话编号。旧按钮即使在重新进入收服后被排队执行，也不能操作新档。
- 损坏主档先重命名至独立且不覆盖已有文件的 `save-corrupt-*.json`。保全失败时，在统一保存入口持续阻止写入；同时保留已有滚动 `.bak`，待两份材料都独立保全后才允许保存新进度。提示不再误报备份成功，故障解除后可以重试。
- 新增 `import_session_boundary_test`，使用真实生产按钮回调、匹配 Tween 和存档处理验证跨导入、再次进入收服及失败恢复；存档事务套件新增归档冲突、失败、自动保存、重启和重试回归。两类用例均先在原实现上复现失败，再以官方 Godot 4.4.1 验证修复。
- 本增量保留 PR #32 的选图与窄屏能力，不改识别服务、模板或字体资产。原生回归不代表手机文件选择、真实识别或浏览器 IndexedDB 持久化已通过；正式部署及预览更新仍需单独核实。

## 修复后的行为

| 问题 | 改动与结果 |
|---|---|
| 选择照片 A 后取消/重选 B，A 的异步解码仍能串入 B | 每次选择绑定独立会话与信箱 token；旧结果、旧错误和旧清理只作用于自己的会话；离开收服页使旧任务失效；解码位图及时释放。 |
| 取消导入并重开，旧 FileReader 能覆盖新导入或错误解锁新窗口 | 同时校验弹层 generation、读取 serial 和 reader 身份；取消/重选中止旧 reader；同步、异步失败都会恢复可重试状态。 |
| 导入过大文件没有一致的前置上限 | HTML 在读取前、Godot 在 JSON 解析前都检查 128 MiB 上限；已有导出格式不变。该上限不是手机内存承诺，接近上限的包仍需真实设备压力验证。 |
| 保存失败仍扣资源、进化、收服，或导入同名照片破坏旧档 | 培养与收服先构造候选状态，一次提交成功才显示成功；失败恢复旧内存并保留可重试结果。导入照片使用新路径或复用相同字节，失败只删除本次新文件。 |
| 异常存档字段触发脚本错误后，导入仍可能误报成功 | 在迁移和写照片前校验完整 JSON 树与已知字段类型；不支持的容器、非有限数字等直接拒绝。保留缺省字段与既有安全布尔格式的兼容处理。 |
| 唯一的损坏 `.bak` 被后续自动保存覆盖 | 将恢复材料移至独立 `save-recovery-*.json`；归档失败则保留原文件并暂缓保存，允许之后重试。 |
| 手机旋转、短屏时确认/收服/培养/战斗按钮离开画布 | 原地调整确认与结果布局，保留修正项、名字、宠物 ID 和会话；结果操作固定底部，培养按钮自动换行，图鉴按宽度分列，战斗内容滚动而操作保留在底部。 |
| 源码测试通过后仍可能部署固定旧 Release 包 | 每次从当前提交构建 Web，记录源码与文件指纹；发布只消费本次运行的已校验产物。 |

存档文件写入还增加了 flush/错误/长度检查；替换失败通过重命名恢复 `.bak`，避免先删旧档再尝试重写。

## 回归入口

在仓库根目录执行：

```bash
npm --prefix backend test
node --test qa/web_session_test.cjs
python3 -B -m unittest discover -s qa -p 'test_*.py'
python3 -B qa/run_godot_tests.py --log-dir /tmp/pixel-partner-qa
node qa/check-credits.js
node qa/check-shell-source.js
node qa/check-import-shell.js
node qa/check-import-overlay-gdscript.js
node qa/check-no-deprecated-apis.js
```

`qa/run_godot_tests.py` 固定官方 Godot `4.4.1.stable.official.49a5bc7b6`，下载包校验固定 SHA512。每套测试使用独立项目与用户目录。脚本异常、超时、非零退出或缺失完成标记都会失败，不能仅凭打印 PASS 判定通过。

新增回归覆盖：

- JavaScript：正常上传/导入，A/B 完成顺序交换，旧错误，取消/重开/重选，离开收服页，回调重入，解码 fallback，同步读取异常，导入大小边界。以 fake reader/decoder 控制异步时序，执行的是从生产源码提取的代码。
- 存档：培养、学习、进化、收服提交失败和重试；同名不同照片；第二张照片写入失败；JSON 提交失败；短写；替换与恢复重命名失败及下次启动恢复；异常字段在写入前拒绝；旧布尔格式兼容；唯一坏备份保护与保存重试。
- 手机布局：使用正式场景、字体和纹理，检查 `1280×720`、`720×1280`、`720×960`、`540×960`、`1280×600`、`960×540` 的控件位置与可滚动触达；只通过生产 resize 事件重排，不由测试强制调用布局函数。
- 构建门槛：拒绝错误提交、错误源码树、文件变更/增删、大小声明不一致、符号链接、超限文件，以及未提交的游戏源码。

## 实际导出包验证

先提交游戏代码，再使用一个新的空输出目录：

```bash
python3 -B qa/web_build.py build --output /tmp/pixel-partner-build --log-dir /tmp/pixel-partner-build-logs
python3 -B qa/web_build.py verify --directory /tmp/pixel-partner-build/web --expected-source "$(git rev-parse HEAD)" --expected-tree "$(git rev-parse HEAD^{tree})"
```

构建首先对照归档源码中的 JavaScriptBridge 调用，检查**实际导出的 WASM imports 和配套 JavaScript 实现**；缺失或未知接口直接阻止生成发布清单与包。随后从空目录加载**实际导出的 PCK**，测试一只样本伙伴和一只上传伙伴：导入、保存、重载、导出 JSON 再导入。检查伙伴身份、资源、照片字节、样本资源重映射和进度均保留，并检查导出启动壳。

包内 `build-info.json` 与旁边的 `build-receipt.json` 给出可复查的源码和文件指纹。GitHub Actions 的产物保留 7 天；生产部署以站点返回的清单为准。构建机制复用并调整了旧 PR #18 中独立的构建校验工具，没有整体合并其旧游戏逻辑。

## 仍需要真实浏览器验收的边界

原生无头测试和 JavaScript 时序测试不等同于 iPhone Safari 实测。需用新包硬刷新或清缓存后检查：

1. 竖屏确认页：样本的物种/花色固定；上传识别后的花色可修正。横竖旋转后选择保留，确认按钮可触达。
2. 收服结果页：编辑名字后旋转；键盘弹起/收起、地址栏伸缩后能完成收服与放弃。
3. 原生文件选择器：快速取消、重开、换图，不能出现上一张照片或上一份存档的结果。
4. 导入带照片的旧存档，刷新并关闭重开浏览器，确认 IndexedDB 中的进度和照片实际持久化。
5. 短屏下滚动到每个培养技能与战斗操作，战后能返回。

首轮不改变战斗数值、经济系统、识别服务或其访问线路。国内识别连通性、实际 WebGL 绘制、Safari 安全区/虚拟键盘、浏览器异步持久化完成状态不在自动化通过结论内。

## 2026-12-07：根据 iPhone 截图修复可读性与照片入口

真实截图证明首轮几何测试不足：按钮在画布里并不代表文字可读或触达区域足够。720 逻辑宽画布缩至手机显示后，旧版 15 逻辑像素正文在 390×844 场景只剩约 8.13 个模拟 CSS 像素，52 逻辑像素按钮只剩约 28.17；两个不可编辑的 ItemList 仍占据正文空间并展示非当前选项。

本轮改动：

- 确认页按 canvas 的实际 CSS 宽度补偿字体和触达高度；正文目标至少 16 CSS px、辅助信息 14 CSS px、操作按钮 48 CSS px。高 DPR 的 backing-store 像素不作为 CSS 尺寸。
- 样本只显示当前物种与花色摘要，锁定列表隐藏；上传照片只在主动点击“修正花色”后展开既有花色列表。保留原有物种锁定规则与会话。
- 照片完整等比显示；正文独立滚动，主要操作留在底部，并为网页导入按钮预留手机显示空间。旋转继续调整现存节点。
- 上传改为 HTML 照片层内的可见原生 file input，由用户直接点击打开系统选择器，不再依赖 Godot 回调触发隐藏 input.click()；移除强制相机的 capture 属性。
- HEIC/HEIF 先尝试浏览器解码，bitmap 不可用时回退到 Image/object URL；成功后一律缩至最长边 1280、转为 JPEG 后送入原有识别链路。解码不支持才提示改用 JPG/PNG。取消、失败、重开和迟到回调继续隔离并释放资源。
- 识别 Worker 只增加精确 Origin `https://pr31-mobile-preview.pixel-partner-proto.pages.dev`。其他预览分支、随机 hash 子域与外部域名仍拒绝；预算和限流没有改动。
- 新增中文提示核对现有字体字形，避免子集字体缺字。

验证：

- 新增缩放检查包含 390×844、375×667、430×932、320×568、390×600，均通过生产 resize 事件横竖切换。390×844 的正文约 16.25、主按钮高度约 48.21 个模拟 CSS 像素；旧版本在同一检查下失败。
- JavaScript 31 项确定性回归，覆盖原生入口契约、取消/重开、缺失选择层、HEIC 成功/失败和对象 URL 清理。它们执行生产源码，使用受控 DOM/解码桩，不代表 Safari 已实测。
- 后端 36 项回归，包含实际 Request/Response 路径的 OPTIONS/POST 和 8 次/分钟、40 次/IP/日、80 次全站 AI/日边界。
- Worker 通过内容专用接口更新后回读确认源码一致，兼容配置、AI binding、DO namespace `2cff363e0ada46f0be072fb283cc4862` 保留。线上正式两个 Origin 和指定预览 Origin 的 OPTIONS 均为 204，其他分支与随机子域仍为 403。
- 使用仓库三花猫样本发起一次真实预览 Origin 的 POST，返回 HTTP 200、`ok:true`、`species:cat`、`coat:calico`、confidence 0.9。这证明该次远程识别请求通过，不等于国内网络或真机照片选择已经通过。

真机验收仍需检查：在照片层直接点原生选择框，选取 JPEG/HEIC 后返回游戏；系统取消后立即重开；确认文字不挤压、照片完整、按钮可点。当前自动化环境不能代替截图设备的内置浏览器或 iPhone Safari。

## 2026-12-07：点击上传无反应、来源干扰与主线整合

### 已定位问题与适用版本

`57391ff` 预览源码在显示 HTML 选图层前先执行 `JavaScriptBridge.create_callback()` 和 `get_interface("window")`。实际采用的 `web_release_nothreads_megalean.zip` 及已导出的 WASM/JavaScript 不包含对应的 `godot_js_wrapper_create_cb`、`godot_js_wrapper_object_set_cb_ret`、`godot_js_wrapper_interface_get`；`godot_js_eval` 则存在。入口与导出运行时的接口不匹配，不能到达后续显示选择层的代码。

此前的 JavaScript 测试手动提供回调对象，只运行后段内嵌 JavaScript，遗漏了 Godot 创建桥接对象的前段；官方原生 Godot 测试也不能证明自定义 Web 模板包含同样接口。这是前一轮验证的缺口。

同时，正式站已经独立部署 PR #32（`a8ff0f1`、stamp `2026-12-07-confirm-upload`）。下载两个正式站的实际 PCK 后，已确认其中存在 `_poll_photo_mailbox`、`_browser_css_size`、`_start_css_size_poll`，并且编译脚本没有 `create_callback`/`get_interface` 标识符。实际 HTML 的照片实现与该主线一致。因此，**旧预览接口问题不能直接作为当前正式站点击故障的已证实根因**；仍需对准用户所用网址和实际加载包。

### 本轮改动

- 上传统一使用已存在的 `eval`，打开可见原生 file input；检查明确的 `ok` 返回值后才启动上传专用轮询。
- JavaScript 与 Godot 通过带 token 的一次性信箱交换选图结果。完成、取消、错误和离开页面都会停止并释放 Timer；迟到结果不能进入新会话。保留 HEIC 解码尝试、Image 回退与对象 URL 释放。
- 确认页删除署名段和“照片来源”按钮。19 张样本的作者、许可与来源完整保留在已有“样本致谢”，无需玩家在确认动作中阅读外链。
- 接回 PR #32 对真实 canvas CSS 尺寸的检测。尺寸缓存只抑制重复轮询，不吞掉真实 viewport 事件；横竖判断使用宽高比，不把小于 700 像素的横屏误作竖屏。确认控件继续原位重排，保留当前选择。
- 上传 GDScript 门禁要求零 `create_callback`、零 `get_interface`。新增实际导出运行时接口门禁：旧预览源码配现有 megalean 模板必须失败，新纯 eval 路径必须通过；删除 WASM import 或 JavaScript binding 也必须失败。
- CI 与正式 GitHub Pages 发布统一从受测提交导出，不再获取固定旧 Release ZIP；后续能通过 `build-info.json` 核对源码树与每个文件。

新增 Godot 上传测试运行生产 `_web_pick_file → Timer timeout → _poll_upload_mailbox → _on_web_file`，只注入 eval、HTTP 和提示 UI 外部边界。它验证入口返回、成功、取消、错误、旧 token 与清理；不能代替 iPhone 文件选择器的真实点击。当前可控浏览器缺少 WebGL 2，游戏未能启动，不能将本轮自动化结果写成真机通过。

本轮合并后的本地组合验证：9 套官方 Godot 原生回归、33 项 JavaScript 会话回归、19 项 Python 构建/运行时回归、36 项后端回归通过；源码门禁、19 张样本致谢一致性与新增中文文案字形检查通过，已知坏启动壳仍按预期拒绝。发布时还需使用本次 CI 产物，并逐文件核对线上文件与清单。
