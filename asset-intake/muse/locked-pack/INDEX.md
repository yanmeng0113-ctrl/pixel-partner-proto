# 《像素拍档》素材锁版整理包（locked-pack）

用途：全量重做开跑前的对齐材料。汇总已锁版 6 组的索引、待做 54 组的锚图对照、批量验收门与费用口径。
本包为纯文档整理，零生成调用、零费用，未改动任何成品图。
数据来源：`samples-q/SAMPLE-REPORT.md`、`samples-q2/FIX-REPORT.md`（含 Zeno 复验口径）、`asset-intake-work/batch-01.json`／`batch-02.json`／`batch-03.json`。

---

## 第一节 · 已锁版 6 组索引

色数口径说明（先读，2026-12-24 订正）：**现行口径（全线统一）＝alpha>0 的全部像素 RGB 去重计数**，全透明像素（alpha=0）一律不计。下表主列即此口径（2026-12-24 逐图重测）；「旧口径」列为此前两份报告的「全图 RGB」，含全透明像素清零后的 (0,0,0) 计数，比现行口径多 0–1 色，保留对照、不删；「不透明区」列为 alpha=255 像素色数，仅作存档参考。订正细节见文末订正节。

| # | assetId | 物种／品种 | 所在目录 | 现行口径·全可见 RGB（alpha>0，初形／进化形） | 旧口径·全图 RGB（含全透明黑，初形／进化形） | 不透明区（alpha=255，初形／进化形） | 透明残色 | 底部留白 | 状态 |
|---|---|---|---|---|---|---|---|---|---|
| 1 | cat_maine_coon | 猫／缅因猫 | `samples-q/cat_maine_coon/`（PR #95，head 754f825） | 59／56 | 59／57 | 59／56 | 0 | 10px（双阈值实测，见订正节） | 锁版 |
| 2 | cat_persian | 猫／波斯猫 | `samples-q/cat_persian/`（PR #95，head 754f825） | 61／59 | 62／60 | 61／59 | 0 | 10px（双阈值实测，见订正节） | 锁版 |
| 3 | dog_corgi | 狗／柯基 | `samples-q2/dog_corgi/`（PR #96，head eb34032） | 59／61 | 60／61 | 59／61 | 0 | 20px | 锁版 |
| 4 | rabbit_holland_lop | 兔／垂耳兔（荷兰垂耳兔） | `samples-q2/rabbit_holland_lop/`（PR #96，head eb34032） | 60／78 | 61／78 | 60／78 | 0 | 初形 20px；**进化形 26px（构图特例，见下注）** | 锁版 |
| 5 | turtle_red_eared_slider | 龟／红耳龟（巴西龟） | `samples-q2/turtle_red_eared_slider/`（PR #96，head eb34032） | 61／60 | 62／60 | 61／60 | 0 | 20px | 锁版 |
| 6 | goldfish_black_moor | 鱼／黑龙睛金鱼 | `samples-q2/goldfish_black_moor/`（PR #96，head eb34032） | 80／80 | 80／80 | 80／80 | 0 | 水生居中（不适用底部留白） | 锁版 |

注：
- 兔进化形 26px 特例：按 Zeno 修正要求抬高重心（全图上移 6px）后底部留白由 20px 变 26px；**26px 的依据仅为 Zeno 复验时作为本图构图特例记录在案**，不拿原作参考区间背书（原作兔参考 PS-05／PE-06 实测留白为 19／12px，见订正节）。其余各图仍按 20px 基线，不是改门槛。
- 黑龙睛为水生横向构图，主体垂直居中（alpha 质心约在画布中线），不套陆生底部留白口径。
- 6 组均为初形＋进化形各 1 张成品，256×256 RGBA 透明 PNG，manifest 与 1024 原画在各组目录内，未动。

---

## 第二节 · 54 组锚图对照表

待做 54 组＝三批条目表全量 60 组扣除已锁版 6 组（猫 18、狗 27、其他 9）。每组初形按本表锚定锁版参考出图；进化形统一按管线既定做法，以「本组初形＋PE-01（进化语言参考）」双锚定，本表不逐行重复。54 组均有同类锁版代表可锚，无一组需要退到家族语言兜底；BC-01／BD-01 为原游戏现行素材（`asset-intake-work/style-refs/`），与锁版样板并列作猫／狗两类的家族语言基准。兔／龟／鱼三类另有原游戏同物种参考（PS-05／PE-06、PS-04／PE-05、PS-06／PE-07），与锁版代表并用（订正 3，取回与实测状态见订正节）。

| # | assetId | 物种／品种 | 锚定锁版参考 |
|---|---|---|---|
| 1 | cat_exotic_shorthair | 猫／加菲猫（异国短毛猫） | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 2 | cat_sphynx | 猫／无毛猫（斯芬克斯） | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 3 | cat_scottish_fold | 猫／苏格兰折耳猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 4 | cat_abyssinian | 猫／阿比西尼亚猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 5 | cat_norwegian_forest | 猫／挪威森林猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 6 | cat_siberian | 猫／西伯利亚猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 7 | cat_bengal | 猫／孟加拉豹猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 8 | cat_devon_rex | 猫／德文卷毛猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 9 | cat_cornish_rex | 猫／柯尼斯卷毛猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 10 | cat_oriental_shorthair | 猫／东方短毛猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 11 | cat_balinese | 猫／巴厘猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 12 | cat_turkish_angora | 猫／土耳其安哥拉猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 13 | cat_turkish_van | 猫／土耳其梵猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 14 | cat_egyptian_mau | 猫／埃及猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 15 | cat_selkirk_rex | 猫／塞尔凯克卷毛猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 16 | cat_british_longhair | 猫／英国长毛猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 17 | cat_japanese_bobtail | 猫／日本短尾猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 18 | cat_manx | 猫／马恩岛猫 | BC-01＋猫样板 cat_maine_coon、cat_persian（PR #95 锁版） |
| 19 | dog_poodle | 狗／贵宾犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 20 | dog_pomeranian | 狗／博美犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 21 | dog_samoyed | 狗／萨摩耶 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 22 | dog_chihuahua | 狗／吉娃娃 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 23 | dog_dachshund | 狗／腊肠犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 24 | dog_german_shepherd | 狗／德国牧羊犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 25 | dog_schnauzer | 狗／雪纳瑞 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 26 | dog_beagle | 狗／比格犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 27 | dog_basset_hound | 狗／巴吉度犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 28 | dog_akita | 狗／秋田犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 29 | dog_chinese_crested | 狗／中国冠毛犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 30 | dog_maltese | 狗／马尔济斯犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 31 | dog_yorkshire_terrier | 狗／约克夏梗 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 32 | dog_shih_tzu | 狗／西施犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 33 | dog_pug | 狗／巴哥犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 34 | dog_boston_terrier | 狗／波士顿梗 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 35 | dog_boxer | 狗／拳师犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 36 | dog_doberman | 狗／杜宾犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 37 | dog_rottweiler | 狗／罗威纳犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 38 | dog_great_dane | 狗／大丹犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 39 | dog_whippet | 狗／惠比特犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 40 | dog_papillon | 狗／蝴蝶犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 41 | dog_cavalier_king_charles | 狗／骑士查理王小猎犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 42 | dog_west_highland_terrier | 狗／威斯高地白梗（西高地） | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 43 | dog_scottish_terrier | 狗／苏格兰梗 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 44 | dog_newfoundland | 狗／纽芬兰犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 45 | dog_chow_chow | 狗／松狮犬 | BD-01＋柯基代表 dog_corgi（PR #96 锁版） |
| 46 | rabbit_netherland_dwarf | 兔／荷兰侏儒兔 | 原作兔参考 PS-05／PE-06＋垂耳兔代表 rabbit_holland_lop（PR #96 锁版） |
| 47 | rabbit_lionhead | 兔／狮子兔 | 原作兔参考 PS-05／PE-06＋垂耳兔代表 rabbit_holland_lop（PR #96 锁版） |
| 48 | rabbit_rex | 兔／雷克斯兔 | 原作兔参考 PS-05／PE-06＋垂耳兔代表 rabbit_holland_lop（PR #96 锁版） |
| 49 | rabbit_dutch | 兔／荷兰兔（道奇兔） | 原作兔参考 PS-05／PE-06＋垂耳兔代表 rabbit_holland_lop（PR #96 锁版） |
| 50 | turtle_map | 龟／地图龟 | 原作龟参考 PS-04／PE-05＋红耳龟代表 turtle_red_eared_slider（PR #96 锁版） |
| 51 | turtle_hermanns_tortoise | 龟／赫曼陆龟 | 原作龟参考 PS-04／PE-05＋红耳龟代表 turtle_red_eared_slider（PR #96 锁版） |
| 52 | goldfish_ranchu | 鱼／兰寿金鱼 | 原作鱼参考 PS-06／PE-07＋黑龙睛代表 goldfish_black_moor（PR #96 锁版） |
| 53 | goldfish_ryukin | 鱼／琉金金鱼 | 原作鱼参考 PS-06／PE-07＋黑龙睛代表 goldfish_black_moor（PR #96 锁版） |
| 54 | koi_showa | 鱼／昭和锦鲤（昭和三色） | 原作鱼参考 PS-06／PE-07＋黑龙睛代表 goldfish_black_moor（PR #96 锁版） |

锚定要点（全表通用）：
- 猫／狗两类以原游戏现行素材 BC-01／BD-01 定家族语言（大头圆身、正面坐姿、大眼高光、粉腮红、平色块），锁版样板／代表定具体执行标杆；进化形另加 PE-01 的进化语言（体量、鬃毛／尾巴、花纹密度明显提升）。
- 兔／龟／鱼三类以原游戏同物种参考定物种语言、PR #96 锁版代表定 Q 版执行标杆，两者并用：兔＝PS-05／PE-06 的垂耳兔语言＋垂耳兔代表的圆身坐姿，龟＝PS-04／PE-05 的壳纹语言＋红耳龟代表的贴地构图，鱼＝PS-06／PE-07 的水生语言＋黑龙睛代表的横向居中构图（不套陆生站姿、不套底部留白）。

---

## 第三节 · 批量验收方案与费用口径

### 每批交付物（batch-01 猫 18 组、batch-02 狗 27 组、batch-03 其他 9 组，分批提交）
1. 成品组目录：每组一个目录（唯一 assetId），内含 `base.png`、`evolved.png`、`manifest.json`（字段与锁版组同规格）、`originals/`（1024 原画）。
2. 整批缩略总览图：全批成品与对应锁版锚图同尺寸并排，一图看全。
3. 逐图四项色数表：每张成品的 alpha>0 全可见 RGB 色数（现行口径，定义见第一节口径说明）、不透明区色数、半透明边缘像素数、透明残色像素数（process.py verify 输出原文随批附上；verify 的 full_rgb 为旧口径含全透明黑，引用时换算为 alpha>0 口径）。
4. 对照图：每组初形／进化形与锚图并排；抽样图另出 48/96/256 三档、深底浅底双底对照。
5. 批次报告：逐组调用次数与重试记录、瑕疵如实登记、缺项清单（无缺项须明写「无」）。
6. 仓库与备份：更新原批次分支与对应 PR（batch-01→PR #93、batch-03→PR #94，batch-02 新建分支与 PR），整批 ZIP 刷新 Drive 备份夹。不直推 main、不合并、不部署、不改游戏代码——照旧。

### 验收门（逐图硬性，全过才算一组完成）
- 全图可见 RGB 色数（alpha>0 口径）≤90（调色板锁定为管线内建步骤，不达标不许交付）。
- 透明残色＝0。
- 留白：陆生底部留白 20px 基线（我方管线基线；原作各参考实测留白按物种不同，见订正节）；偏离必须在批次报告里逐图写明理由并按构图特例登记，不许悄悄改基线；水生主体垂直居中。
- 48px 与 96px 缩略下品种可辨（耳形、体型、花纹、脸型对得上条目表 features）。
- 进化差异可辨：进化形与初形同脸同品种，体量／鬃毛／尾巴／花纹密度至少两项明显提升，不许放大或微调充数。
- 画风与锁版锚同家族：大头圆身、圆眼高光、粉腮红、平色块，无写实毛流、无侧面写实比例混入。
- 结构：256×256、8-bit RGBA 透明 PNG、轮廓完整、无背景／文字／水印／白边，manifest 字段齐全且 ID 与目录一致。

### 成本台账格式（逐批登记，累计对封顶）
每批报告附一行台账，格式固定：

| 批次 | 完成组数 | 生成调用数（含重试） | 本批估算额 | 累计估算额（重做阶段） | 距 $35 封顶余量 |
|---|---|---|---|---|---|
| 代表图（已完） | 4 组 | 8 | 约 $1.5 | 约 $1.5 | 约 $33.5 |
| batch-01／02／03 | 逐批填 | 逐批填 | 逐批填 | 逐批累计 | 逐批核算 |

规则：调用数按 API 实际计费调用逐次计数，重试也计入；估算额按公开 token 单价折算并注明「估算」；累计一旦逼近 $35 立即停下报告，不许超了再报。

### 赠金口径（估算口径，非官方账单）
本线费用走 OpenAI 赠金：$100 赠金于 2026-12-08 到账，2027-01-08 到期。按公开 token 单价估算（gpt-image-2 无官方价目，以下均为估算、非官方账单数字）：已用约 $22.5，其中第一轮三批约 $21、代表图约 $1.5；全量 54 组预计再用约 $20–25，全部跑完累计估算约 $42–47，远低于 $100 赠金面额，赠金足以覆盖，不存在现金扣款路径。老板批准的重做阶段封顶为 $35（已用约 $1.5），与赠金面额是两个口径：封顶管花销纪律，赠金管实际资金来源。
---

## 订正节（2026-12-24 · 按 Zeno 对齐意见三处订正）

本节为本包初版的三处订正记录：色数口径统一、兔 26px 理由措辞、锚表补原作同类参考。全部为本地测量与文档订正，零生成调用、零费用，未改任何成品图像素。

### 订正 1 · 色数口径统一为 alpha>0 全可见 RGB

- 现行口径定义（全线统一）：色数＝alpha>0 的全部像素 RGB 去重计数；全透明像素（alpha=0）不计；透明残色＝alpha=0 且 RGB≠(0,0,0) 的像素数。
- 旧口径＝此前报告的「全图 RGB」，把全透明像素清零后的 (0,0,0) 也计入，比现行口径多 0–1 色。旧数字已在第一节与两份报告中保留并标注「旧口径（含全透明黑）」，不删。
- 已锁 6 组 12 张按现行口径逐图重测（实测）：

| 图 | 现行口径·alpha>0 全可见 RGB | 旧口径·全图 RGB（含全透明黑） | 透明残色 |
|---|---|---|---|
| cat_maine_coon/base | 59 | 59 | 0 |
| cat_maine_coon/evolved | 56 | 57 | 0 |
| cat_persian/base | 61 | 62 | 0 |
| cat_persian/evolved | 59 | 60 | 0 |
| dog_corgi/base | 59 | 60 | 0 |
| dog_corgi/evolved | 61 | 61 | 0 |
| rabbit_holland_lop/base | 60 | 61 | 0 |
| rabbit_holland_lop/evolved | 78 | 78 | 0 |
| turtle_red_eared_slider/base | 61 | 62 | 0 |
| turtle_red_eared_slider/evolved | 60 | 60 | 0 |
| goldfish_black_moor/base | 80 | 80 | 0 |
| goldfish_black_moor/evolved | 80 | 80 | 0 |

- 猫样板底部留白双阈值实测（订正初版 20px 记录）：Zeno 实测猫样板底部留白 10px，我方初版记 20px。本次以 alpha>0 与 alpha>8 两阈值逐图重测，4 张两阈值同为 **10px**（alpha=255 阈值下为 12／12／10／12px，底边两行是半透明像素、阈值收紧才把可见底边抬高）。如实说明：10 与 20 之差不是阈值差异造成的——两档常用阈值实测一致；初版的 20px 是代表图（samples-q2）阶段的基线，被误记到猫样板（samples-q）头上，猫样板成品的实际留白就是 10px。Zeno 的 10px 正确，初版 20px 记录作废，第一节已改。

### 订正 2 · 兔 26px 理由措辞

- 初版（及 FIX-REPORT、PIPELINE）写「原游戏同物种参考实测区间 19–26px」为兔进化形 26px 留白背书，系拿猫狗参考（BC-01/02 为 19、PE-01 为 21、BD-01 为 26）的实测值泛化到兔，不成立，已全部改掉。
- 现行表述：26px 的依据仅为「Zeno 复验时作为本图构图特例记录在案」。原作兔参考 PS-05／PE-06 实测留白为 19／12px（见订正 3），并不支持 26px；26px 只限本图，其余图仍按 20px 基线。

### 原作参考实测留白（按物种分列，alpha>0 口径；原作素材 alpha 最大 254、无 alpha=255 像素，故以 alpha>0 为准，alpha>8 附记）

| 物种 | 参考 | 底部留白 alpha>0 | 底部留白 alpha>8 | 备注 |
|---|---|---|---|---|
| 猫 | BC-01 | 19 | 21 | style-refs 既有 |
| 猫 | BC-02 | 19 | 20 | style-refs 既有 |
| 猫（进化） | PE-01 | 21 | 22 | style-refs 既有 |
| 狗 | BD-01 | 26 | 27 | style-refs 既有 |
| 兔 | PS-05 | 19 | 19 | 2026-12-24 取回实测 |
| 兔 | PE-06 | 12 | 13 | 2026-12-24 取回实测 |
| 龟 | PS-04 | 52 | 53 | 2026-12-24 取回实测 |
| 龟 | PE-05 | 47 | 48 | 2026-12-24 取回实测 |
| 鱼 | PS-06 | 水生：bbox y 42–213、中心 127.5（垂直居中） | 43（底边距参考） | 2026-12-24 取回实测 |
| 鱼 | PE-07 | 水生：bbox y 40–214、中心 127.0（垂直居中） | 42（底边距参考） | 2026-12-24 取回实测 |

原作参考文件 MD5（基线 2ec05b5，本地取回件与 Zeno 独立核对一致）：
- 龟 PS-04（game/assets/pets/PS-04.png）：121ecb51a9c5dd387e9244c60673c8b6
- 龟 PE-05（game/assets/pe/PE-05.png）：6160d71b9604533eb5447eea8f30632b
- 兔 PS-05（game/assets/pets/PS-05.png）：475fdb3606c774f263016f3da3683b8c
- 兔 PE-06（game/assets/pe/PE-06.png）：ea55a7719e1f9e859c1b6d9096aa7fdf
- 鱼 PS-06（game/assets/pets/PS-06.png）：e24ad234f501ffad5e1679206f34d13d
- 鱼 PE-07（game/assets/pe/PE-07.png）：f77c9b3ddf055a23f7767ed9cf1603ef

### 订正 3 · 锚表补原作同类参考（锚表已更新；取回与实测已完成）

- 第二节锚表已更新：兔 4 组锚加 PS-05／PE-06、龟 2 组加 PS-04／PE-05、鱼 3 组加 PS-06／PE-07，均与锁版代表图并用。
- 取回状态：**已完成（2026-12-24）**。SSH 仍被掐，改走 HTTPS raw 取回 6 张（兔 PS-05 在 game/assets/pets/、PE-06 在 game/assets/pe/，龟 PS-04 在 pets/、PE-05 在 pe/，鱼 PS-06 在 pets/、PE-07 在 pe/），均为 256×256 RGBA、md5 已记，落在 `asset-intake-work/style-refs/`；上表 6 行留白已补测补填（国强复测与取回方报告一致）。6 张已实际用于 redo-03 返工锚图。本订正包随本次推送入 PR #96 分支。
- 注：本地 production/ 目录另有同名 800×800 文件，与仓库素材不是同一文件（本地 BC-01 与仓库版 md5 已证不同），本次未用本地版任何数据，6 张一律以仓库 main 版为准。
