# 《像素拍档》素材扩充 · 第三批（batch-03）交付报告

## 实际完成

- 应交 12 组，实交 12 组，遗漏 0。每组含 base.png、evolved.png、manifest.json、originals/raw_base.png、originals/raw_evolved.png，另附整批总览 preview-batch-03.png。
- 逐组状态（全部一次通过、无重做）：

| assetId | 品种 | 状态 |
|---|---|---|
| rabbit_holland_lop | 垂耳兔（荷兰垂耳兔） | 完成 |
| rabbit_netherland_dwarf | 荷兰侏儒兔 | 完成 |
| rabbit_lionhead | 狮子兔 | 完成 |
| rabbit_rex | 雷克斯兔 | 完成 |
| rabbit_dutch | 荷兰兔（道奇兔） | 完成 |
| turtle_red_eared_slider | 红耳龟（巴西龟） | 完成 |
| turtle_map | 地图龟 | 完成 |
| turtle_hermanns_tortoise | 赫曼陆龟 | 完成 |
| goldfish_black_moor | 黑龙睛金鱼 | 完成 |
| goldfish_ranchu | 兰寿金鱼 | 完成 |
| goldfish_ryukin | 琉金金鱼 | 完成 |
| koi_showa | 昭和锦鲤（昭和三色） | 完成 |

## 所用模型与费用（估算）

- 计划先用 gpt-image-1-mini 试产：实测该账号下 gpt-image-1-mini 与 gpt-image-1 均返回 400「model does not exist」（models 列表亦无此两款，只有 gpt-image-2 系列）。故全程改用 **gpt-image-2**（quality=high、1024×1024），试产前 2 组（垂耳兔、荷兰侏儒兔）画风合格后继续全批。manifest 的 source 字段按 PIPELINE 模板原文填写（gpt-image-1 family），实际模型以本报告为准。
- API 调用：批量出图成功 24 次（12 初形 image＋12 进化形 edit，进化形全部以初形原图为锚走 edit）；另有连通性测试图 1 次、不存在模型的失败探测 2 次（400，未产生图）。总 tokens（第二程日志可查部分）168,286。
- 估算花费：按 gpt-image-2 高质量 1024 档约 $0.15–0.21/张估算，25 次成功调用约 **$4–5，未超过本批 $6 上限**（估算值，非账单实测）。

## 验收自查

1. **process.py verify：24 张图全部仅挂「colors 202–568 > 90」一项，其余全过**（尺寸 256×256、RGBA、alpha 极值 0–255、四角透明、manifest 字段齐全且 assetId 一致，12/12）。颜色数超标成因与 batch-01 报告定位一致：量化阶段实测恰为 64 色（合规），超标来自半透明边缘像素——process.py 的 LANCZOS 缩放使 alpha 多级渐变，贴画布时与黑色底混合派生数百个边缘混合色，被 verify 按 RGB 全图计数。此为 process.py 与 verify 阈值（90）之间的口径冲突，非素材本身缺陷；未擅自改 process.py 或 verify，留待国强/Zeno 裁定。
2. **总览人眼检查**（preview-batch-03.png 逐组核对）：品种特征拉开——黑龙睛（全黑＋龙睛凸眼＋长双尾）、兰寿（红白＋头瘤＋无背鳍＋短尾）、琉金（高驼峰＋长飘尾＋有背鳍）三者分得清；红耳龟（亮绿壳＋耳后红斑）、地图龟（橄榄壳＋地图纹＋锯齿脊棱，进化形脊棱更突出）、赫曼陆龟（高穹黄黑壳）壳型分得清；五兔耳形/体型/花纹各异。画风统一（侧面、粗像素、深色描边、扁平色）。进化形均为同品种且体量更足、花纹更繁。
3. **透明边缘抽查**：抽 goldfish_ranchu/base、turtle_map/evolved、rabbit_lionhead/base 三组原尺寸看图，边缘干净；另对全批 24 张做定量扫描，品红残留像素（a>0 且 r>150、b>150、g<110）计数为 **0**，无品红边/白边。
4. **数量对账**：应交 12 组＝实交 12 组。
5. **ID 核对**：本批 12 个 assetId 均为「物种_品种」新 ID，与现有游戏花色 slug 及 BC-/BD-/PS-/PE- 编号无重复。
6. **外形重复标记**：无。红耳龟与地图龟同为绿系水龟，但壳色深浅、纹路与脊棱差异明确，不构成雷同。

## Drive 备份

上传成功（文件夹 1wT0UXOKt6TpSUfLdj0J9nOvLusjCUofz，已回列核对大小一致）：

- muse-pets-batch-03.zip（21,645,606 字节，整批 87 文件）：https://drive.google.com/file/d/1fLeyZRbJVnzKFK23FMRyIhQEtOKn4CjR/view
- muse-pets-batch-03-originals.zip（20,693,706 字节，仅 originals 36 文件）：https://drive.google.com/file/d/1C_ummXoBU0I26oVRcPvywxQSQ3pkYkza/view

本地副本同留 `asset-intake/muse/` 目录下。

## 遗漏项

- 无素材遗漏。唯一未决项为上文 verify 颜色数口径冲突，属管线阈值问题，已如实上报，不属本批素材缺项。
