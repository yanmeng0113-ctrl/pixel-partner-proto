# 像素拍档 · 微信小游戏测试工程

这里是独立的微信小游戏客户端，用小游戏 Canvas 和 JavaScript 实现，手机竖屏操作。构建时读取仓库内的 Godot 数据、原图和照片署名，不加载网页、WASM 或 Godot 运行时。网页版继续独立运行，两端没有互通存档。

## 构建和体验

在仓库根目录用 Node.js 20 或更新版本执行以下命令。无需安装 npm 依赖。

```sh
node wechat-game/build.cjs
node --test wechat-game/test/game.test.cjs wechat-game/test/gate.test.mjs
```

产物位于 `build/wechat-game/`，内含 `game.js`、`game.json`、`project.config.json`。不要直接导入源码子目录。保持构建产物干净，另复制一份到独立目录作为开发者工具工程，避免开发工具额外生成的文件混入发布包。

在微信开发者工具中选择「小游戏」，导入这份工程。当前 `touristappid` 只是游客占位。按[微信新手教程](https://developers.weixin.qq.com/minigame/dev/guide/develop/start.html)选择开发者工具提供的小游戏测试号，不用提供密钥。测试号无法验证商业化或上传发布。个人主体正式注册前，按[微信类目设置](https://developers.weixin.qq.com/minigame/introduction/guide/type.html)确认实际玩法符合开放类目，尤其注意角色类限制，不能依靠更改名称规避类目要求。

从「认识第一只伙伴」进入图鉴，点第一行的橘色，修改名字后收服。养成里可喂肉、使用首次收服赠送的 20 份材料进化、学技能。在城市公园战斗后再收服第二只伙伴。切换到相册确认照片和名字，彻底退出并重开两次。两份存档在同一微信本地空间，清理微信数据或切换账号可能丢失进度。

## 范围

- 9 个物种、31 种花色、62 张伙伴形象、31 张带署名样本，以及日夜小屋、伙伴相册、背包、养成、三处探索、援护替换、每日生境委托和分享入口。
- `build.cjs` 从 `game/scripts/gamedata.gd` 抽取数据表。经验、属性、技能与掉落逻辑按现有 GDScript 移植。新客户端随机数序列独立，不承诺与网页逐次抽取一致。每日委托按本地日历判定。
- [分包](https://developers.weixin.qq.com/minigame/dev/guide/base-ability/subPackage/useSubPackage.html)只装二段形象。未加载完成时先展示初形，不改写阶段属性。主包含初形、所有样本、署名和场景。打开设置可查作者及许可。详见[样本致谢](../docs/CREDITS.md)与[素材说明](../docs/THIRD-PARTY.md)。
- 存档先写非当前槽并读回校验，再镜像到另一槽。只有一份可读时按最新完整记录恢复。无法确认写入、两份损坏或发现更高版本时停止覆盖。分享使用固定图标，避免把相册画面作为分享图。没有跨端导入、云同步或上传玩家备份功能。

## 个人照片与服务端

默认构建是游客体验包，拍照和相册只做本地预览，图鉴可以离线收服。带有独立小游戏 AppID 的联调包在确认发送后才调用识别接口。预览图按长边不超过 768 像素压缩为 JPEG。两种构建分别输出，禁止向客户端写入密钥、调试令牌或服务端配置。

### 启用识别前的配置与验收

1. 注册对应的微信小游戏，在开发者后台配置 HTTPS 请求域名、隐私保护指引及照片用途。当前联调入口是 `https://pixel-partner-recognize.pages.dev/wechat/recognize`。先确认微信后台能够登记该域名。若不能登记，须改用已核准并接入同一后端的域名，保持合法域名校验开启。
2. 服务端代码在 `backend/logic.js` 和 `backend/wechat.js`。由受权的服务管理员安全配置对应的 `WECHAT_APP_ID` 和 `WECHAT_APP_SECRET`，不要提交配置值。未配置时新路由返回 404。禁止记录照片、登录码、会话密钥和包含凭据的校验 URL。先在隔离环境验收，再部署相同代码到识别服务。现有网页接口不接收微信临时登录码作为授权。
3. 仅在服务端就绪后，将公开的小游戏 AppID 放入构建环境变量 `PP_WECHAT_APP_ID`，运行 `node wechat-game/build.cjs --with-wechat-login`。导入 `build/wechat-game-linked/`。默认游客构建不读取此变量。构建成功不代表微信后台已审核或识别服务已启用。
4. 新路由先检查真实来源 IP、限流、请求体大小和图片结构，再向微信[校验临时登录凭证](https://developers.weixin.qq.com/minigame/dev/api-backend/login/api_code2session.html)。通过后才进入与网页共用的每日 80 次预算和模型调用，沿用 0.7 门槛及既有物种、花色、特征和失败原因。拒绝授权、取消和失败时不生成虚构伙伴。
5. 用已授权的微信工具和 iOS、安卓真机复核相册与相机、隐私拒绝、旋转照片、真实识别、弱网、分享及杀进程重开。核实类目、备案和审核状态后再发布。

## 可复测证据

`node --test` 用隔离数据覆盖存档失败、双伙伴、进化、技能、战斗、委托、识别契约和模拟登录。若本机已有 Python Playwright 和 Chromium，可运行以下可选测试。它只通过本机回环地址读取包内文件，微信接口用测试替身模拟，退出重开的是独立 Chromium 进程。

```sh
python -B -X utf8 wechat-game/test/preview.py build/wechat-game build/wechat-canvas-results
```

三种屏宽各执行一次完整流程。检查每次触摸、战斗双方绘制、姓名、等级、收服数和重启前后存档一致性。该测试不能替代微信模拟器或微信真机。
