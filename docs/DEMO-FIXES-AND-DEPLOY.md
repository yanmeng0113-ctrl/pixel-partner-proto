# 构建、验收与发布

## 入口与版本

- 主入口：https://pixel-partner-proto.pages.dev/
- 备用入口：https://yanmeng0113-ctrl.github.io/pixel-partner-proto/
- 识别Worker：https://pixel-partner-recognize.yanmeng0113.workers.dev/

以下为本分支的发布流程。**仓库合并、GitHub Pages发布和Cloudflare主站更新是不同状态**，必须以实际部署回执与线上产物判断完成，不以PR或CI状态替代。

新Web包的 `build-info.json` 包含源码SHA、源码树、构建UTC时间、引擎版本、自定义模板SHA256、各文件大小与SHA256。旧包可能没有该文件；请查部署记录与原始文件指纹，不猜版本。

## 1. 构建指定提交

在干净分支完成修改与提交，执行README列出的回归，然后运行：

```bash
python3 -B qa/web_build.py build --output ../pixel-partner-web-build --log-dir ../pixel-partner-web-build-logs
python3 -B qa/web_build.py verify --directory ../pixel-partner-web-build/web --expected-source <完整提交SHA>
```

- 构建先拒绝 `game/` 中未提交的修改或新增文件，再从 `git archive HEAD` 解出独立工程，避免工作树测试与导出版本错位。
- 官方Godot固定4.4.1并校验下载SHA512；模板使用该提交内的 `game/export_templates/web_release_nothreads_megalean.zip`。
- 引擎导入/导出有超时和错误检查；导出HTML必须通过启动结构检查。
- 实际导出PCK在空目录中运行存档烟测，验证样本导入纹理引用与上传照片读写；原始JPG不能从源码目录混入测试。
- 产物目录必须是新目录或空目录，避免混入上次输出。
- 输出 `web/`、根目录为web/的 `build.zip`、`build-receipt.json`。receipt记录ZIP与manifest摘要。
- verify拒绝提交不符、缺失/额外/被修改文件、HTML中的PCK/WASM大小不符及超限产物。每个文件最多25MiB，PCK最多15MiB。

原Round3超过25MiB的WASM实验记录已经不代表当前模板；当前megalean WASM约23.21MiB，实际产物以manifest为准，不再依据旧体积结论选择托管平台。

## 2. CI 与 GitHub Pages 备用站

`ci.yml` 在PR中运行后端、上传桥接、门禁自测、原生Godot回归、HTML/致谢/API检查，并从受测提交实际导出Web。它保留名为 `web-build-<SHA>` 的artifact与日志。PR运行只生成审阅产物。

`deploy-pages.yml` 在main push或手动运行时执行同样门槛。通过后：

1. gate从该工作流的受测提交构建产物。
2. deploy下载**同一工作流**的 `web-build-<SHA>`。
3. 发布前再次核验 `source_sha == GITHUB_SHA`、完整文件摘要和HTML结构。
4. 只在main分支将web/上传至GitHub Pages。

不再从固定 `pages-web-build` Release下载旧ZIP，也不再依赖人工修改工作流内的固定摘要。旧Release可保留为历史证据；发布Release本身不会自动部署旧标签。

## 3. Cloudflare 主站使用同一产物

Cloudflare项目为 `pixel-partner-proto`，production branch为main。继续使用现有授权的Cloudflare发布工具，不将账号凭证写入前端、仓库或Web包。

1. 从获准发布的工作流取得 `web-build-<SHA>`，保留完整artifact和回执。
2. 对其中web/执行上述verify，expected-source必须是获准的完整SHA。
3. 用现有授权工具把**这个web/目录**上传到Cloudflare项目；部署元数据commit_hash填写同一SHA。
4. 记录Cloudflare deployment ID、完成状态及生产别名。
5. 分别读取两站的build-info.json，确认source_sha、source_tree、template_sha256与文件摘要一致；抽查核心PCK/WASM实际响应摘要。
6. 从实际主入口与备用入口完成启动、收服、刷新读档和竖屏回归。版本不同则不能宣布双站发布完成。

不要仅复制manifest给旧包“改版本”；manifest和游戏产物必须来自同一次构建。自动校验用于拦错包，不代替浏览器/真机验收。GitHub Pages成功也不代表Cloudflare已更新。

## 4. 识别Worker独立发布

源码：`backend/worker.js`、`backend/logic.js`；配置：`backend/wrangler.toml`。前端发布不会自动更新Worker。需要发布后端变更时，使用既有授权流程，并保留部署版本回执。

本地测试不调模型：

```bash
npm --prefix backend test
```

现有配置和边界必须保留：

- Workers AI绑定AI；SQLite Durable Object绑定RECOG_LIMITER / RecogLimiterDO。
- 单IP每分钟8次、每天40次；IPv6按/64聚合。
- 全站每天80次实际模型调用，预检拒绝不占模型预算。超限返回429/budget。
- Limiter不可用时失败关闭，不退回单实例内存计数。
- Origin白名单只是浏览器跨站约束，不是鉴权。生产允许两个既有试玩Origin；调试密钥只能在服务端。
- 返回结果必须满足明确boolean的has_face和0至1有限number的confidence；错误类型或缺失字段返回parse，不静默当作没有人脸。
- 明确可辨人脸、无动物/清单外动物继续拒绝。客户端临时失败重试由用户主动触发，不自动消耗预算。

上线核对健康GET、两个官方Origin的CORS与非法Origin拒绝，确认AI/DO绑定仍在。真实识别准确率和拍照方向需要独立的少量实际样本验收；本地mock通过不能替代这些结论。

## 5. 存档与手机验收

不同域名的浏览器本地档案不互通，迁移前导出备份。导入按独立照片文件和最终JSON提交完成事务；失败必须保留旧JSON、旧内存和旧照片。有效图片、字段类型和最终宠物ID唯一性都应验证。

布局与业务回归使用隔离的原生Godot4.4.1。测试验证关键按钮在视口/裁剪区内，并测试旋转重排；仍须在支持WebGL2的真实浏览器检查相机、竖拍方向、软键盘、安全区和存储持久化。详见 `MOBILE-PORTRAIT-PLAN.md`。
