# 《像素拍档》素材锁版整理包（locked-pack）

用途：全量重做开跑前的对齐材料。汇总已锁版 6 组的索引、待做 54 组的锚图对照、批量验收门与费用口径。
本包为纯文档整理，零生成调用、零费用，未改动任何成品图。
数据来源：`samples-q/SAMPLE-REPORT.md`、`samples-q2/FIX-REPORT.md`（含 Zeno 复验口径）、`asset-intake-work/batch-01.json`／`batch-02.json`／`batch-03.json`。

---

## 第一节 · 已锁版 6 组索引

色数两口径说明（先读）：下表「全图 RGB」＝文件内全部像素去重后的可见色数（归量后实数，出自两份报告的 verify 输出）；「Zeno 口径」＝Zeno 复验时按不透明区（alpha=255）统计的色数。两口径只差在全透明像素清零后的 (0,0,0) 是否计入，猫样板相差 0–1 色，两批数字均远低于 ≤90 门槛，不构成冲突。

| # | assetId | 物种／品种 | 所在目录 | 全图 RGB（初形／进化形） | Zeno 口径·不透明区（初形／进化形） | 透明残色 | 底部留白 | 状态 |
|---|---|---|---|---|---|---|---|---|
| 1 | cat_maine_coon | 猫／缅因猫 | `samples-q/cat_maine_coon/`（PR #95，head 754f825） | 59／57 | 59／56 | 0 | 20px | 锁版 |
| 2 | cat_persian | 猫／波斯猫 | `samples-q/cat_persian/`（PR #95，head 754f825） | 62／60 | 61／59 | 0 | 20px | 锁版 |
| 3 | dog_corgi | 狗／柯基 | `samples-q2/dog_corgi/`（PR #96，head eb34032） | 60／61 | 59／61 | 0 | 20px | 锁版 |
| 4 | rabbit_holland_lop | 兔／垂耳兔（荷兰垂耳兔） | `samples-q2/rabbit_holland_lop/`（PR #96，head eb34032） | 61／78 | 60／78 | 0 | 初形 20px；**进化形 26px（构图特例，见下注）** | 锁版 |
| 5 | turtle_red_eared_slider | 龟／红耳龟（巴西龟） | `samples-q2/turtle_red_eared_slider/`（PR #96，head eb34032） | 62／60 | 61／60 | 0 | 20px | 锁版 |
| 6 | goldfish_black_moor | 鱼／黑龙睛金鱼 | `samples-q2/goldfish_black_moor/`（PR #96，head eb34032） | 80／80 | 80／80 | 0 | 水生居中（不适用底部留白） | 锁版 |

注：
- 兔进化形 26px 特例：按 Zeno 修正要求抬高重心（全图上移 6px）后底部留白由 20px 变 26px，原游戏同物种参考实测区间为 19–26px，仍在区间内；Zeno 已按「构图特例」记录在案，其余各图仍按 20px 基线，不是改门槛。
- 黑龙睛为水生横向构图，主体垂直居中（alpha 质心约在画布中线），不套陆生底部留白口径。
- 6 组均为初形＋进化形各 1 张成品，256×256 RGBA 透明 PNG，manifest 与 1024 原画在各组目录内，未动。

---

## 第二节 · 54 组锚图对照表

待做 54 组＝三批条目表全量 60 组扣除已锁版 6 组（猫 18、狗 27、其他 9）。每组初形按本表锚定锁版参考出图；进化形统一按管线既定做法，以「本组初形＋PE-01（进化语言参考）」双锚定，本表不逐行重复。54 组均有同类锁版代表可锚，无一组需要退到家族语言兜底；BC-01／BD-01 为原游戏现行素材（`asset-intake-work/style-refs/`），与锁版样板并列作猫／狗两类的家族语言基准。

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
| 46 | rabbit_netherland_dwarf | 兔／荷兰侏儒兔 | 垂耳兔代表 rabbit_holland_lop（PR #96 锁版） |
| 47 | rabbit_lionhead | 兔／狮子兔 | 垂耳兔代表 rabbit_holland_lop（PR #96 锁版） |
| 48 | rabbit_rex | 兔／雷克斯兔 | 垂耳兔代表 rabbit_holland_lop（PR #96 锁版） |
| 49 | rabbit_dutch | 兔／荷兰兔（道奇兔） | 垂耳兔代表 rabbit_holland_lop（PR #96 锁版） |
| 50 | turtle_map | 龟／地图龟 | 红耳龟代表 turtle_red_eared_slider（PR #96 锁版） |
| 51 | turtle_hermanns_tortoise | 龟／赫曼陆龟 | 红耳龟代表 turtle_red_eared_slider（PR #96 锁版） |
| 52 | goldfish_ranchu | 鱼／兰寿金鱼 | 黑龙睛代表 goldfish_black_moor（PR #96 锁版） |
| 53 | goldfish_ryukin | 鱼／琉金金鱼 | 黑龙睛代表 goldfish_black_moor（PR #96 锁版） |
| 54 | koi_showa | 鱼／昭和锦鲤（昭和三色） | 黑龙睛代表 goldfish_black_moor（PR #96 锁版） |

锚定要点（全表通用）：
- 猫／狗两类以原游戏现行素材 BC-01／BD-01 定家族语言（大头圆身、正面坐姿、大眼高光、粉腮红、平色块），锁版样板／代表定具体执行标杆；进化形另加 PE-01 的进化语言（体量、鬃毛／尾巴、花纹密度明显提升）。
- 兔／龟／鱼三类无原游戏同物种素材，直接以 PR #96 锁版代表为唯一锚：兔＝垂耳兔的圆身坐姿与垂耳语言，龟＝红耳龟的壳纹与贴地构图，鱼＝黑龙睛的水生横向居中构图（不套陆生站姿、不套底部留白）。

---

## 第三节 · 批量验收方案与费用口径

### 每批交付物（batch-01 猫 18 组、batch-02 狗 27 组、batch-03 其他 9 组，分批提交）
1. 成品组目录：每组一个目录（唯一 assetId），内含 `base.png`、`evolved.png`、`manifest.json`（字段与锁版组同规格）、`originals/`（1024 原画）。
2. 整批缩略总览图：全批成品与对应锁版锚图同尺寸并排，一图看全。
3. 逐图四项色数表：每张成品的全图可见 RGB 色数、不透明区色数、半透明边缘像素数、透明残色像素数（process.py verify 输出原文随批附上）。
4. 对照图：每组初形／进化形与锚图并排；抽样图另出 48/96/256 三档、深底浅底双底对照。
5. 批次报告：逐组调用次数与重试记录、瑕疵如实登记、缺项清单（无缺项须明写「无」）。
6. 仓库与备份：更新原批次分支与对应 PR（batch-01→PR #93、batch-03→PR #94，batch-02 新建分支与 PR），整批 ZIP 刷新 Drive 备份夹。不直推 main、不合并、不部署、不改游戏代码——照旧。

### 验收门（逐图硬性，全过才算一组完成）
- 全图可见 RGB 色数 ≤90（调色板锁定为管线内建步骤，不达标不许交付）。
- 透明残色＝0。
- 留白：陆生底部留白 20px 基线（原游戏参考区间 19–26px）；偏离必须在批次报告里逐图写明理由并按构图特例登记，不许悄悄改基线；水生主体垂直居中。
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
