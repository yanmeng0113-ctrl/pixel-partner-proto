# Q 版画风修正样板报告（samples-q）

日期：2026-12-23
范围：只做样板 2 组（cat_maine_coon 缅因猫、cat_persian 波斯猫），供 Zeno 验收；未扩量，未动 batch-01/02/03，未碰仓库。

## 方法
- 画风锚：先读 PIPELINE.md「画风锚」一节并打开 style-refs 的 BC-01、BC-02、PE-01 对照。
- 出图全部走 edit 锚定，不用纯文生图：初形以 BC-01 为参考图锚定画风与坐姿，进化形以「本组初形原画＋PE-01」双参考锚定进化语言（站姿 3/4、鬃毛与尾巴放大）。
- 背景纯品红 #FF00FF，后处理统一走 process.py（抠图、128 网格、≤64 色量化、边距规则），manifest version="q-sample-1"。

## 逐图记录
| 图 | 模型与档位 | 尝试次数 | 结果 |
|---|---|---|---|
| cat_maine_coon/base | gpt-image-2，edit 锚 BC-01，1024×1024，helper high 档 | 1 | 通过 |
| cat_maine_coon/evolved | gpt-image-2，edit 锚 初形原画＋PE-01 | 1 | 通过 |
| cat_persian/base | gpt-image-2，edit 锚 BC-01 | 1 | 通过 |
| cat_persian/evolved | gpt-image-2，edit 锚 初形原画＋PE-01 | 1 | 通过 |

调用合计 4 次，0 重试。总 tokens：输入 4,983／输出 28,096。估算花费约 $0.8（按此前批次 gpt-image-2 high 约 $0.15–0.21/张的口径估算），未超 $5 上限。

## 自查结论（逐项对硬性标准）
- 结构：process.py verify 全 PASS（256×256、RGBA、四角透明、贴边检查、颜色数检查、manifest 字段与 ID 一致），4/4。
- 画风：四张均为 Q 版大头圆身、圆眼带高光、粉腮红、粉内耳，毛发为简单色块加少量条纹，无写实毛流；与 BC-01 并排（samples-q-comparison.png）属同一画风家族。初形为正面坐姿抬爪，与 BC-01/BC-02 同构图；进化形为站姿 3/4，与 PE-01 同语言。
- 头身比：两张初形头约占总高一半；两张进化形因站姿加巨尾，头占比降到约四成，与 PE-01 本身的比例一致。
- 品种特征：缅因——棕虎斑、大尖耳带耳尖簇毛、胸前鬃毛、蓬松大尾，进化形鬃毛与环纹巨尾明显放大；波斯——纯白长毛毛球身、扁平圆脸短鼻、铜色圆眼，进化形毛量大增、尾巴成高举羽 plume。
- 进化差异：两组进化形与初形同脸同品种，华丽度一眼可辨（鬃毛量、尾巴体量、花纹密度均明显提升），不是放大或微调。
- 小瑕疵（如实记）：缅因初形的耳尖簇毛偏含蓄，靠大尖耳与颊侧长毛表达；波斯进化形在缩略图上眼睛显得略小（原尺寸铜色圆眼与高光清楚）。均未影响品种识别与画风一致性，留 Zeno 裁量是否要在批量阶段再强化。

## 交付物
- cat_maine_coon/、cat_persian/：base.png、evolved.png、manifest.json、originals/（1024 原画各 2 张）。
- samples-q-comparison.png：BC-01 与四张新图同尺寸并排对照。
- 本报告 SAMPLE-REPORT.md。

## 遗漏项
无。后续批量重做待 Zeno 验收样板通过后另行下令，本轮未启动。
