# Batch-03 返工报告（Q 版锁定画风重做）

日期：2026-12-24　版本标记：q-redo-1（各组 manifest）

## 范围
- 本批 12 组全部换为锁定画风版本：
  - 新生成 9 组（18 次调用，估算约 $5）：rabbit_netherland_dwarf、rabbit_lionhead、rabbit_rex、rabbit_dutch、turtle_map、turtle_hermanns_tortoise、goldfish_ranchu、goldfish_ryukin、koi_showa。
  - 锁定代表 3 组（取自 PR #96 已验收版本，不重画）：rabbit_holland_lop、turtle_red_eared_slider、goldfish_black_moor。
- 锚图：各物种锁定代表 + 原作同物种参考（PS-04/05/06、PE-05/06/07），双锚 edit 出图，本地洋红抠图 + 色板锁后处理。

## 验收数（alpha>0 全可见 RGB 口径，逐图实测）
- 色数：9 组新图 57–62 色，全部 ≤90；透明残色 0。
- 留白：兔、龟底边距 20px；鱼类垂直居中（兰寿 59/60、琉金 53/53、昭和 61/61，上下基本对称）。
- 对照图：redo-overview.png（全批总览）、redo-comparison-48-96-256.png（48/96/256 深浅双底），preview-batch-03.png 已同步换为新总览。
- 国强已逐张看总览与小尺寸对照：画风与锁定代表一致，品种特征可辨，48px 深浅底均可辨。

## 费用
- 本批新生成 18 次成功调用，估算约 $5（单价按 token 用量估算）；失败尝试均在连接层、未计费。

## 待 Zeno 独立复验
本报告为制作方自检，验收以 Zeno 复验为准。不合并不部署。

## 复验修正（2026-12-24，Zeno 逐图验收后）
- 打回 2 张进化形已按处方重绘（各 1 次调用）：rabbit_rex 进化形改三分之四侧身站立、肩背抬高、后腿露出，IoU 由 90.1% 降至 44.3%、主体面积 +10%，58 色／残色 0／底边距 20px；rabbit_dutch 进化形改侧身横向舒展、前爪错步露后腿、白鼻线与黑白色块保留，IoU 由 85.5% 降至 52.9%、主体面积 +7%，60 色／残色 0／底边距 20px。
- 其余 22 张与 3 组锁版未动；旧进化形留 evolved-prefix-zeno94.png 与 originals/raw_evolved_v1.png 存档。
