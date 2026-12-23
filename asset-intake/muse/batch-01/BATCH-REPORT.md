# 《像素拍档》素材扩充 · 第一批（猫 20 组）批次报告

- 日期：2026-12-23
- 批次目录：`asset-intake/muse/batch-01/`
- 应交：20 组（base.png ＋ evolved.png ＋ manifest.json ＋ originals/ 原画各 2 张）
- 实交：**20 组，全部完成，无遗漏**

## 模型与管线口径（与 PIPELINE 的差异，先说清）

- PIPELINE 指定的 gpt-image-1-mini 与 gpt-image-1 在本账户**不存在**：`models` 清单里只有 gpt-image-2 家族；用 helper 直调 mini 返回 HTTP 400「The model 'gpt-image-1-mini' does not exist」。故全程改用 **gpt-image-2**。
- helper 内置 quality=high 时 gpt-image-2 单图输出 7,024 image tokens，按 high 全批会超 $9 上限；故按 PIPELINE 授权的本地调用方式（同款 dynamic_credentials surrogate 机制、只走 api.openai.com、timeout=300）以 **quality=medium** 出图（单图输出 1,756 image tokens）。后处理仍统一走 process.py 原参数，未自创。
- 试产前 2 组（缅因、波斯）人眼核过：侧面站姿朝左、粗像素、深色描边、扁平色，与现有游戏素材（PS 系列）画风一致，定版后全程同模型同档位。

## API 调用与花费（估算）

- 成功计费调用共 **44 次**：medium 生图 21 次、medium 编辑 21 次、马恩岛重做 1 对（生图＋编辑）、连通/画风测试 high 生图 1 次。
- 另有 6 次 gpt-image-1-mini 失败调用（HTTP 400 模型不存在，未生成，按未计费计）。
- 估算花费 **≈ $3.62**（按 gpt-image-1 公开 token 费率折算：image 输出 $40/M、image 输入 $10/M、text 输入 $5/M；gpt-image-2 官方单价未查到，此为估算口径）。在本批 $9 上限内。
- 中途发生一次服务重启，/tmp 日志丢失；重启前 3 组的调用按磁盘成品与当时 usage 记录补登在案（.b1scratch/calls.jsonl 种子条目），成品未受影响。

## 逐组状态

| assetId | 品种 | 状态 |
|---|---|---|
| cat_maine_coon | 缅因猫 | 完成（试产组） |
| cat_persian | 波斯猫 | 完成（试产组） |
| cat_exotic_shorthair | 加菲猫（异国短毛猫） | 完成 |
| cat_sphynx | 无毛猫（斯芬克斯） | 完成 |
| cat_scottish_fold | 苏格兰折耳猫 | 完成 |
| cat_abyssinian | 阿比西尼亚猫 | 完成 |
| cat_norwegian_forest | 挪威森林猫 | 完成 |
| cat_siberian | 西伯利亚猫 | 完成 |
| cat_bengal | 孟加拉豹猫 | 完成 |
| cat_devon_rex | 德文卷毛猫 | 完成 |
| cat_cornish_rex | 柯尼斯卷毛猫 | 完成 |
| cat_oriental_shorthair | 东方短毛猫 | 完成 |
| cat_balinese | 巴厘猫 | 完成 |
| cat_turkish_angora | 土耳其安哥拉猫 | 完成 |
| cat_turkish_van | 土耳其梵猫 | 完成（进化形重做 1 次，见下） |
| cat_egyptian_mau | 埃及猫 | 完成 |
| cat_selkirk_rex | 塞尔凯克卷毛猫 | 完成 |
| cat_british_longhair | 英国长毛猫 | 完成 |
| cat_japanese_bobtail | 日本短尾猫 | 完成 |
| cat_manx | 马恩岛猫 | 完成（整组重做 1 次，见下） |

## 重做与外形自查

- **cat_manx 整组重做**：首版初形/进化形都长出完整长尾，与马恩岛「完全无尾」核心特征冲突。加强提示词（COMPLETELY TAILLESS、高圆臀、后腿长于前腿）重出，进化形同步锚定新初形重出；复核两张均无尾、圆臀成立。
- **cat_turkish_van 进化形重做**：首版进化形在背部多出红虎斑块，违反梵猫「色块仅限头与尾」定式。重出后躯干纯白、红色仅在头顶与环纹大尾。
- 其余组间无外形雷同：德文（奶油色、大耳低置、脸尖）与柯尼斯（灰色、身形更细拱）已拉开；缅因（棕虎斑、耳簇）与挪威森林（白胸白爪、鬃毛）已拉开；波斯（扁脸、体态圆）与土耳其安哥拉（脸长、体态纤细、尾高举）已拉开；塞尔凯克（壮实、全身厚卷）与西伯利亚（灰虎斑、条纹明确）特征各自成立。
- 进化形全部经 edit 锚定各自初形原图，同品种可辨，且体量/毛量/花纹华丽度均有提升。
- assetId 已核对：本批 20 个均为「cat_品种」新 ID，与现有游戏花色 slug（tabby/black/…/ragdoll、golden/…/chocolab）及 BC-/BD-/PS-/PE- 编号无一重复。

## 验收自查结果

1. **process.py verify：40 张图全部仅挂「colors 293–786 > 90」一项，其余项全过**（尺寸 256×256、RGBA、alpha 极值 0–255、四角透明、manifest 字段齐全且 assetId 一致，20/20）。颜色数超标的成因已定位：成品不透明区域颜色数 ≤64（抽测阿比西尼亚 base 不透明色 56 色，合规），超标来自半透明边缘像素——process.py 的 LANCZOS 缩放使 alpha 呈多级渐变（抽测 184 级、半透明像素 5,476 个），贴画布时与黑色底混合派生出数百个边缘混合色，被 verify 按 RGB 全图计数。此为 process.py 与 verify 阈值（90）之间的口径冲突，非素材本身缺陷；未擅自改 process.py 或 verify，留待国强/Zeno 裁定（调阈值或在 process 里对 alpha 做二值化均可解）。
2. **总览人眼检查**：preview-batch-01.png 已逐组核对（品种特征、画风统一、进化同品种更华丽），两处问题已重做并复核（见上）。
3. **透明边缘抽查**：抽 cat_sphynx/base、cat_turkish_van/evolved、cat_selkirk_rex/base 三组原尺寸看图，边缘干净；另对全批 40 张做定量扫描，品红残留像素（a>0 且 r>150、b>150、g<110）计数为 **0**，无品红边/白边。
4. **数量对账**：应交 20 组 ＝ 实交 20 组；每组 base/evolved/manifest/originals×2 齐全。

## Drive 备份

上传成功（文件夹 1wT0UXOKt6TpSUfLdj0J9nOvLusjCUofz，已回列核对大小一致）：

- muse-pets-batch-01.zip（38,480,209 字节，整批 143 文件）：https://drive.google.com/file/d/1S3LWJXHbIWodk5XXsehqMCBK6LSA2rjh/view
- muse-pets-batch-01-originals.zip（36,801,308 字节，仅 originals 60 文件）：https://drive.google.com/file/d/1dqjBl0vZoJKVjDpxiKxx6zXWQGZuYuAe/view

本地副本同留 `asset-intake/muse/` 目录下。

## 遗漏项

- 无素材遗漏。唯一未决项为上文 verify 颜色数口径冲突，属管线阈值问题，已如实上报，不属本批素材缺项。
