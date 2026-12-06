# 收服、存档与手机操作修复

基于 `27f0c0e47f1aab3efc406065ddf03b34e7461bf7`（PR #30）。本分支的 Web stamp 为 `2026-12-06-capture-save-mobile`。stamp 标识源码中的启动壳；是否已经部署，需另核对线上 `build-info.json` 和实际文件。

## 修复后的行为

| 问题 | 改动与结果 |
|---|---|
| 选择照片 A 后取消/重选 B，A 的异步解码仍能串入 B | 每次选择绑定独立会话与回调；旧结果、旧错误和旧清理只作用于自己的会话；离开收服页使旧任务失效；解码位图及时释放。 |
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

构建会从空目录加载**实际导出的 PCK**，测试一只样本伙伴和一只上传伙伴：导入、保存、重载、导出 JSON 再导入。检查伙伴身份、资源、照片字节、样本资源重映射和进度均保留，并检查导出启动壳。

包内 `build-info.json` 与旁边的 `build-receipt.json` 给出可复查的源码和文件指纹。GitHub Actions 的产物保留 7 天；生产部署以站点返回的清单为准。构建机制复用并调整了旧 PR #18 中独立的构建校验工具，没有整体合并其旧游戏逻辑。

## 仍需要真实浏览器验收的边界

原生无头测试和 JavaScript 时序测试不等同于 iPhone Safari 实测。需用新包硬刷新或清缓存后检查：

1. 竖屏确认页：更换物种/花色，横竖旋转，选择保留；确认按钮可触达，选择不重置。
2. 收服结果页：编辑名字后旋转；键盘弹起/收起、地址栏伸缩后能完成收服与放弃。
3. 原生文件选择器：快速取消、重开、换图，不能出现上一张照片或上一份存档的结果。
4. 导入带照片的旧存档，刷新并关闭重开浏览器，确认 IndexedDB 中的进度和照片实际持久化。
5. 短屏下滚动到每个培养技能与战斗操作，战后能返回。

本次不改变战斗数值、经济系统、识别服务或其访问线路。国内识别连通性、实际 WebGL 绘制、Safari 安全区/虚拟键盘、浏览器异步持久化完成状态不在自动化通过结论内。
