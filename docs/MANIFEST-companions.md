# 《像素拍档》伙伴与场景素材清单

2026-12-12 · 游戏运行资源位于 game/assets，对应关系由 game/scripts/gamedata.gd 维护。历史原画清单见 [初版](MANIFEST-evo-bg-icons.md) 和 [第二批](MANIFEST-evo2.md)。

## 伙伴原形与成熟形

| 花色 | 原形 | 成熟形 |
|---|---|---|
| 狸花虎斑 · tabby | BC-01 | PE-10 |
| 纯黑 · black | BC-02 | PE-11 |
| 纯白 · white | BC-03 | PE-12 |
| 橘色 · orange | BC-04 | PE-01 |
| 橘白双色 · orangewhite | BC-05 | PE-13 |
| 黑白双色（奶牛） · cow | BC-06 | PE-14 |
| 蓝灰（英短） · blue | BC-07 | PE-15 |
| 蓝白双色（英短） · bluewhite | BC-08 | PE-16 |
| 银虎斑（美短） · silvertabby | BC-09 | PE-17 |
| 三花 · calico | BC-10 | PE-18 |
| 玳瑁 · tortoiseshell | BC-11 | PE-19 |
| 重点色（暹罗） · siamese | BC-12 | PE-20 |
| 重点色带白（布偶） · ragdoll | BC-13 | PE-21 |
| 金色（金毛） · golden | BD-01 | PE-02 |
| 黄色（拉布拉多） · yellowlab | BD-02 | PE-22 |
| 纯黑（拉布拉多） · blacklab | BD-03 | PE-23 |
| 纯白（比熊） · bichon | BD-04 | PE-24 |
| 黑白双色（边牧） · bordercollie | BD-05 | PE-25 |
| 灰白双色（哈士奇） · husky | BD-06 | PE-26 |
| 三色（伯恩山） · bernese | BD-07 | PE-27 |
| 红棕（柴犬） · shiba | BD-08 | PE-28 |
| 斑点（大麦町） · dalmatian | BD-09 | PE-29 |
| 奶油色（法斗） · frenchie | BD-10 | PE-30 |
| 巧克力色（拉布拉多） · chocolab | BD-11 | PE-31 |
| 棕褐麻点羽 · sparrow | PS-01 | PE-03 |
| 灰蓝羽 · pigeon | PS-02 | PE-08 |
| 草绿 · frog | PS-03 | PE-09 |
| 褐纹背甲（草龟） · turtle | PS-04 | PE-05 |
| 纯白红眼 · rabbit | PS-05 | PE-06 |
| 红白花 · goldfish | PS-06 | PE-07 |
| 红白锦鲤 · koi | PS-07 | PE-04 |

各阶段使用独立造型。PE-10 至 PE-31 由 OpenAI 图像生成工具按花色分组绘制，按透明边界拆分，未复用同一底图换色。全部 62 个运行时精灵保持宽高比，居中放入 256 × 256 透明画布。已有形象及样本文件名保持兼容。

## 场景、图标与声音

2026-12-13 使用 OpenAI 图像生成工具重绘 7 个场景和 16 枚图标。日间小屋也是夜景的构图参考。

- BG-01 至 BG-03 对应城市公园、郊野田野和山林。BG-04 用于室内背景，BG-05 为新绘的山景窗和日照地毯。BG-06 是同一房间的月光版。以上 6 个场景均为 16∶9 WebP。
- BG-07 是小屋操作区背后的山谷夜景，9∶16。partner.png 是透明底橘猫相机图标。小屋初次打开时按设备本地时间选择场景，06:00 至 18:00 为日光，其余为月光，可在本次游戏中手动切换。
- IC-01 至 IC-07 依次为肉、草、杂食、技能书、进化材料、爱心和星星。
- NAV-01 至 NAV-08 依次为收服、探索、养成、图鉴、委托、设置、致谢和天气。实际图标文件名为小写。
- 右上角天气按钮依次切换自动、晴天、落叶、萤火虫、小雨和飘雪。自动模式按场景、日夜或日期选择装饰效果，不读取位置或真实天气。
- 小屋中伙伴会眨眼。猫和部分犬类会摇尾。月光下静置 8 秒进入睡眠，触碰可唤醒。仅作表现，不修改亲密度、战斗随机数或养成数值。
- `game/assets/audio/` 中有 3 首原创循环曲（porch、moon、trail）、3 段合成环境声（garden、rain、crickets）与 9 个交互音效。均为本地合成的单声道 Ogg Vorbis 文件。首次输入后启用，离开前台时暂停。在设置中可分别关闭各类声音。
- 浏览器在本站的 `pixel-partner.soundscape.v1` 中仅记录三个声音开关与天气序号。桌面版使用 `user://soundscape.cfg`。均与游戏存档及照片分开。
- 31 张演示照片另见[来源清单](SAMPLE-SOURCES.md)及[作者与许可](CREDITS.md)。照片遵循各自的开放许可。

## 验证

运行 node qa/check-credits.js 检查照片、署名和重复文件。qa/mobile_layout_test.gd 逐项核对 31 组运行时映射、资源可用性和画布尺寸，额外检查两种花色的进化前后对照及移动布局。
