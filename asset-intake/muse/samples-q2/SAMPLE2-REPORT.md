# 各类代表图样板报告（samples-q2）

日期：2026-12-23
范围：狗、兔、龟、鱼各 1 组代表图（初形＋进化形），供 Zeno 验收；通过后才全量重做。猫科已锁定，不在本轮。未动 batch-01/02/03 与 samples-q，未碰仓库。

## 方法
- 画风锚：先读 PIPELINE.md 全文（画风锚、色数口径、留白口径），并打开 style-refs 的 BD-01、BC-01、BC-02、PE-01 对照。
- 出图全部走 edit 锚定（gpt-image-2，1024×1024，helper high 档）：初形锚同物种/家族参考（柯基锚 BD-01；兔、龟、鱼无原游戏同物种参考，锚 BC-01 的家族语言），进化形锚「本组初形原画＋PE-01」双参考。
- 背景纯品红 #FF00FF；后处理统一走 process.py（底部留白 20px、水生类 aquatic 垂直居中、透明残色清零），manifest version="q-sample-1"。

## 逐图记录
| 图 | 锚定参考 | 尝试次数 | 结果 |
|---|---|---|---|
| dog_corgi/base | BD-01 | 1 | 通过 |
| dog_corgi/evolved | 初形原画＋PE-01 | 1 | 通过 |
| rabbit_holland_lop/base | BC-01 | 1 | 通过 |
| rabbit_holland_lop/evolved | 初形原画＋PE-01 | 1 | 通过 |
| turtle_red_eared_slider/base | BC-01 | 1 | 通过 |
| turtle_red_eared_slider/evolved | 初形原画＋PE-01 | 1 | 通过 |
| goldfish_black_moor/base | BC-01 | 1 | 通过（aquatic 居中处理） |
| goldfish_black_moor/evolved | 初形原画＋PE-01 | 1 | 通过（aquatic 居中处理） |

调用合计 8 次，0 重试。总 tokens：输入 7,323／输出 56,192。估算花费约 $1.5（按 samples-q 同口径 gpt-image-2 high 约 $0.15–0.21/张估算），未超 $4 上限。

## verify 四项色数（原文逐图存档）
验收门为现行口径：不透明区（opaque）色数 ≤90；全图色数、半透明边缘、透明残色四项分列如下，不冒充旧 90 色全图标准。

```
colors[dog_corgi/base.png]: full_rgb=349 opaque=59 semi_edge_px=3464 semi_colors=298 transparent_residual_px=0
colors[dog_corgi/evolved.png]: full_rgb=442 opaque=61 semi_edge_px=3756 semi_colors=389 transparent_residual_px=0
colors[rabbit_holland_lop/base.png]: full_rgb=343 opaque=60 semi_edge_px=3671 semi_colors=291 transparent_residual_px=0
colors[rabbit_holland_lop/evolved.png]: full_rgb=343 opaque=61 semi_edge_px=3242 semi_colors=291 transparent_residual_px=0
colors[turtle_red_eared_slider/base.png]: full_rgb=325 opaque=61 semi_edge_px=3286 semi_colors=278 transparent_residual_px=0
colors[turtle_red_eared_slider/evolved.png]: full_rgb=388 opaque=60 semi_edge_px=3736 semi_colors=344 transparent_residual_px=0
colors[goldfish_black_moor/base.png]: full_rgb=282 opaque=60 semi_edge_px=3327 semi_colors=262 transparent_residual_px=0
colors[goldfish_black_moor/evolved.png]: full_rgb=306 opaque=62 semi_edge_px=4138 semi_colors=302 transparent_residual_px=0
verify done: 4 items, 0 failures（8/8 PASS）
```
新图 transparent_residual_px 全部为 0（后处理已清零）。鱼居中实测：base alpha bbox 纵向 53–203（中心≈128）、evolved 40–215（中心≈127.5），画面正中、不沉底。

## 自查结论
- 画风：8 张均为 Q 版大头圆身、圆眼高光、粉腮红、简单色块，无写实毛流；与 BD-01/BC-01 并排（samples-q2-comparison.png）属同一画风家族。透明边缘无品红边/白边，四边不贴边。
- 品种特征：柯基——橙白、短腿长身、大立耳，坐姿 3/4；垂耳兔——圆身坐姿、长耳垂在脸侧、短尾；红耳龟——圆 dome 绿壳带金线纹、大头伸出、四肢可见，正面偏俯视 3/4，非侧面爬行；黑龙睛——通体黑、蛋形身、望远镜凸眼、飘逸双尾，侧面游姿居中。
- 进化差异：四组进化形与初形同脸同品种，华丽度一眼可辨——柯基胸鬃与巨尾、兔耳加长加厚加胸毛领、龟壳更高 dome 且纹密度与金线明显提升、鱼尾鳍成丝绸长 veil 且背鳍高耸带古铜光泽，不是放大微调。
- 小瑕疵（如实记）：①红耳龟头两侧都有红斑，远侧一块偏大、位置略靠脸颊，与粉腮红相邻，初形/进化形一致，品种识别不受影响，留 Zeno 裁量批量阶段是否收紧到单侧耳后；②黑龙睛头部略朝观者转（轻微 3/4），双凸眼都可见，非纯侧面剪影，但身体水平、游姿与居中均符合要求；③柯基初形尾巴小、进化形尾巴大而蓬松，是有意的进化跳变，不是画错。

## 交付物
- dog_corgi/、rabbit_holland_lop/、turtle_red_eared_slider/、goldfish_black_moor/：base.png、evolved.png、manifest.json、originals/（1024 原画各 2 张）。
- samples-q2-comparison.png：每组「参考图｜初形｜进化形」同尺寸并排对照（狗对 BD-01；兔/龟/鱼对 BC-01），深灰底带标注。
- 本报告 SAMPLE2-REPORT.md。

## 遗漏项
无。全量重做待 Zeno 验收本轮代表图通过后另行下令，本轮未启动。
