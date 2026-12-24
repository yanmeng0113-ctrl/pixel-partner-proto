# 代表图局部修正报告（samples-q2 · 按 Zeno 复验意见）

日期：2026-12-24
范围：samples-q2 四组 8 张。全程本地像素后处理，**零 API 调用、零费用**。未碰仓库，未动 samples-q 与 batch-01/02/03；各组 manifest.json、originals/ 未动。动手前已把 4 组原成品整份复制到 `samples-q2/prefix-backup/` 留底。

## 修正 1：垂耳兔进化形（rabbit_holland_lop/evolved，初形未做造型编辑）

三项局部编辑（均在 256 成品上逐像素操作）：
1. **身位上移**：全图上移 6px，bbox 由 (12,12,244,236) 变为 (12,6,244,230)，底部留白 20→26px（26px 的依据见文末「留白口径」订正：Zeno 复验时作为本图构图特例记录在案），整体重心抬高。
2. **前足错步**：右前足区域（x 144–171、y 196–236）整体上移 6px。逐列实测足底线：x=144–168 各列底边由 235/233 抬到 229/227/225，左前足（x≤140）保持 235 不动——两只前足已错开一阶，不再并排同线。
3. **耳/胸剪影**：逐行从胸毛中心向两侧扫描，在胸毛亮色区与耳侧/体侧的过渡带把原有柔和阴影线压深（×0.76，仅作用于亮度 115–248 的过渡像素，不动亮部毛色与已有深色轮廓）。胸毛 bib 轮廓与两侧垂耳之间界线明确化。

自查结论（看图核对，证据见 fix-comparison.png 兔进化块与处理前后并排图）：三点均改善——身位抬高、前足错步可辨、胸毛与垂耳剪影分开；仍是同一只兔子（脸、花纹、耳形未动），画风无损。

## 修正 2：黑龙睛（goldfish_black_moor base+evolved）

保留通体黑与双凸眼，只做三处局部提亮（先在调试图上标定环位、确认压准眼环才正式施加）：
- **眼缘**：近眼与远眼的虹膜环带亮度 ×1.32（上限 150），眼球外缘环带向钢灰 (128,134,145) 混合（base 0.30 / evolved 0.38）。base 近眼中心 (79,133)、evolved 近眼中心 (72,132)，均按高光质心＋瞳孔位置实测标定。
- **背鳍边缘**：背鳍上缘轮廓像素向 (150,158,170) 混合 0.5、次行 0.25，形成一道细亮边。
- **双尾间隙**：沿尾鳍中部分裂线逐列追踪最暗行，把其上下膜面像素 ×1.3 提亮（上限 122），两叶尾之间出现一条浅色分隔缝。

48px 自查（LANCZOS 实际缩放，深底/浅底各一，见 fix-comparison.png 鱼两块 48px 行）：深底下处理后双眼成两个可辨亮环、背鳍亮边与尾缝隐约可分，不再黑成一团；浅底下两版均为剪影（黑鱼本色使然），处理后眼部细节略多于处理前。提亮克制：全图亮度中位数仍在 43–44，黑鱼没有洗成灰鱼。

注：区域化提亮会把同一源色按区域拆成多个新色，提亮后不透明区色数一度涨到 170/188——已由修正 3 的归量收回（见下），提亮效果经三方对照（原图/提亮后/归量后）确认无可见损失。

## 修正 3：色数归量（8 张全做）

做法：调色板取自该图不透明区——6 张图不透明色数 ≤80（59–78），直接用其精确色集作调色板，不透明区像素逐色原样保留、零改动；黑龙睛两张提亮后不透明色数超 80（170/188），改用从其不透明像素中位切分出的 80 色调色板。全图所有 alpha>0 像素（含半透明边缘）RGB 就近映射到调色板，alpha 通道原样保留，alpha=0 像素 RGB 清零。

四项色数（全图 RGB / 不透明区 / 半透明边缘像素数 / 透明残色，处理前→处理后）：

| 图 | 处理前 | 处理后 |
|---|---|---|
| dog_corgi/base | 349 / 59 / 3464 / 0 | **60 / 59 / 3464 / 0** |
| dog_corgi/evolved | 442 / 61 / 3756 / 0 | **61 / 61 / 3756 / 0** |
| rabbit_holland_lop/base | 343 / 60 / 3671 / 0 | **61 / 60 / 3671 / 0** |
| rabbit_holland_lop/evolved | 343 / 61 / 3242 / 0（局部修正后 331 / 78 / 2846 / 36） | **78 / 78 / 2846 / 0** |
| turtle_red_eared_slider/base | 325 / 61 / 3286 / 0 | **62 / 61 / 3286 / 0** |
| turtle_red_eared_slider/evolved | 388 / 60 / 3736 / 0 | **60 / 60 / 3736 / 0** |
| goldfish_black_moor/base | 282 / 60 / 3327 / 0（提亮后 411 / 170 / 3327 / 0） | **80 / 80 / 3327 / 0** |
| goldfish_black_moor/evolved | 306 / 62 / 4138 / 0（提亮后 458 / 188 / 4138 / 0） | **80 / 80 / 4138 / 0** |

8 张全图可见 RGB 均 ≤80，达成 ≤90 目标；透明残色全部归零；半透明边缘像素数不变（alpha 未动）。

**锁定项执行情况**：柯基、红耳龟只参加本项归量且用的是精确色集调色板，不透明区画面逐像素未变，仅半透明边缘 RGB 被吸附到既有色，造型画风零改动（finals 总览逐张看过，腮红、花纹、壳纹均在）。垂耳兔初形同理。

**红线**：无任何一张触发回退。8 张归量后逐张看图（256 原尺寸＋48/96 缩放、深浅双底，见 fix-comparison.png），腮红、渐变、毛色/壳纹层次均未被压平，无变脏变平。黑龙睛两张虽走了 80 色中位切分调色板，三方对照下与提亮后版本肉眼无差，古铜光泽保留。

## verify 复核（process.py verify，输出原文）

注：verify 会把批次目录下所有子目录当成组扫描，运行前将 prefix-backup 临时移出批次目录、验毕原样移回，避免备份目录被误报。

```
    colors[dog_corgi/base.png]: full_rgb=60 opaque=59 semi_edge_px=3464 semi_colors=26 transparent_residual_px=0
PASS dog_corgi/base.png
    colors[dog_corgi/evolved.png]: full_rgb=61 opaque=61 semi_edge_px=3756 semi_colors=39 transparent_residual_px=0
PASS dog_corgi/evolved.png
    colors[goldfish_black_moor/base.png]: full_rgb=80 opaque=80 semi_edge_px=3327 semi_colors=47 transparent_residual_px=0
PASS goldfish_black_moor/base.png
    colors[goldfish_black_moor/evolved.png]: full_rgb=80 opaque=80 semi_edge_px=4138 semi_colors=71 transparent_residual_px=0
PASS goldfish_black_moor/evolved.png
    colors[rabbit_holland_lop/base.png]: full_rgb=61 opaque=60 semi_edge_px=3671 semi_colors=18 transparent_residual_px=0
PASS rabbit_holland_lop/base.png
    colors[rabbit_holland_lop/evolved.png]: full_rgb=78 opaque=78 semi_edge_px=2846 semi_colors=33 transparent_residual_px=0
PASS rabbit_holland_lop/evolved.png
    colors[turtle_red_eared_slider/base.png]: full_rgb=62 opaque=61 semi_edge_px=3286 semi_colors=26 transparent_residual_px=0
PASS turtle_red_eared_slider/base.png
    colors[turtle_red_eared_slider/evolved.png]: full_rgb=60 opaque=60 semi_edge_px=3736 semi_colors=48 transparent_residual_px=0
PASS turtle_red_eared_slider/evolved.png
verify done: 4 items, 0 failures
```

## 交付物
- 修正后成品已原位更新：4 组 base.png / evolved.png（manifest、originals 未动）。
- `fix-comparison.png`：8 张 ×（处理前/处理后 × 48/96/256 × 深底/浅底）并排对照，带标注。
- `prefix-backup/`：处理前 4 组完整留底。
- 本报告。中间工作文件（调试标定图、三方对照、逐图指标 JSON）在 `asset-intake-work/fix-scratch/`。

---

## 追加（2026-12-24）：垂耳兔进化形前足接缝微修（Zeno 二次复验意见）

范围：仅 `rabbit_holland_lop/evolved.png` 一张，其余 7 张、originals、manifest 均未动。本地像素手工修，**零 API 调用、零费用**。修前已把当前版复制为同目录 `evolved-prefix2.png` 留底。

问题：上一轮前足错步用了矩形平移（x 144–171 区域上移 6px），在平移块左右两条边的前足区域留下接缝——x≈144 处底边轮廓有 6px 直角台阶（左足底边 229 → 平移块底边 223），x≈172 处平移块底边（218）与身体底边（224）之间同样是 6px 直角落差，且 x 172–174 一列深色像素垂到 224–225，在足尖右下角形成一条尖刺状深色线。

修法（只动两处接缝的轮廓像素，用色全部取自本图既有 78 色调色板）：
1. **左接缝（x 141–146）**：高侧削低、低侧补高，把台阶摊成圆弧。削：删 x141、x142 的 y229 淡尾像素，删 x143 的 y228–229。补：x144 底边下延 3px（y224 实色＋y225/226 渐隐）、x145 下延 2px、x146 下延 1px，并把 x144/145 原底边的半透明深色像素提为实色作弧顶。修后底边逐列（x140→147）：227、228、228、227、226、225、224、223，单调圆弧过渡。
2. **右接缝（x 172–174）**：整列削除尖刺——x172 的 y221–225 垂柱全部清除，底边改为 y220 实色轮廓＋y221 渐隐；x173 删 y223–224、x174 删 y224。修后底边逐列（x170→176）：219、219、221、222、223、224、224，由足尖平滑落入身体底边，尖刺深线消失。

保留项：进化形已抬高的重心与前足错步姿态原样保留（未整体回移、未动其他部位）；bbox 不变 (12, 6, 244, 230)。

复测（修后，rabbit_holland_lop/evolved.png）：全图可见 RGB **78**（≤90 ✓）、不透明区色数 **78**（与修前同为 78，未增 ✓）、半透明边缘像素 2837（修前 2846，弧顶 4 个像素由半透明转实色、增删渐隐像素净 −9）、透明残色 **0** ✓、底部留白 **26px** ✓（不变）。

自查：修前/修后脚部裁切 4 倍放大对照（`samples-q2/rabbit-seam-comparison.png`）＋256 原尺寸＋96px 缩放逐张看过，两处接缝均不可见，无新台阶、无尖刺，仍是同一只兔子。

verify 复核（process.py verify，单组运行，输出原文）：

```
    colors[rabbit_holland_lop/base.png]: full_rgb=61 opaque=60 semi_edge_px=3671 semi_colors=18 transparent_residual_px=0
PASS rabbit_holland_lop/base.png
    colors[rabbit_holland_lop/evolved.png]: full_rgb=78 opaque=78 semi_edge_px=2837 semi_colors=33 transparent_residual_px=0
PASS rabbit_holland_lop/evolved.png
verify done: 1 items, 0 failures
```

## 留白口径与色数口径 · 最终状态记录

**留白**：垂耳兔进化形底部留白为 **26px**。理由：按 Zeno 修正要求抬高重心（全图上移 6px）后，底部留白由 20px 变为 26px；**26px 的依据仅为 Zeno 复验时作为本图构图特例记录在案**。本报告初版曾写「原游戏同物种参考实测区间 19–26px」为其背书，该说法系拿猫狗参考（BC-01/02、PE-01、BD-01）的实测值泛化，经 Zeno 指出后作废：原作兔参考 PS-05／PE-06 实测留白为 19／12px，并不支持 26px。原作各物种参考的实测留白按物种分列于 locked-pack/INDEX.md 订正节。其余图的留白仍按 20px 基线执行（process.py 现行口径不变），26px 不是改门槛、只限本图。

**色数**：最终口径以 Zeno 复验认定为准——全图可见 RGB ≤90、经调色板归量达成，旧的「只看不透明区」口径作废。samples-q2 共 8 张已按此口径全部通过（归量后全图 RGB 60–80，见上表），本次接缝微修后兔进化形复测仍为 78，未破口径。

---

## 色数口径订正（2026-12-24 · 统一 alpha>0 口径，Zeno 对齐意见）

现行口径定义（全线统一）：**色数＝alpha>0 的全部像素 RGB 去重计数**；全透明像素（alpha=0）一律不计，透明残色＝alpha=0 且 RGB≠(0,0,0) 的像素数。本报告上文各表与 verify 输出中的「全图 RGB／full_rgb」为旧口径（含全透明像素清零后的 (0,0,0) 计数），数字保留对照、不删。本节以现行口径重测本批 8 张（接缝微修后的最终成品）：

| 图 | 旧口径·全图 RGB（含全透明黑） | 现行口径·alpha>0 全可见 RGB | 透明残色 |
|---|---|---|---|
| dog_corgi/base | 60 | 59 | 0 |
| dog_corgi/evolved | 61 | 61 | 0 |
| rabbit_holland_lop/base | 61 | 60 | 0 |
| rabbit_holland_lop/evolved | 78 | 78 | 0 |
| turtle_red_eared_slider/base | 62 | 61 | 0 |
| turtle_red_eared_slider/evolved | 60 | 60 | 0 |
| goldfish_black_moor/base | 80 | 80 | 0 |
| goldfish_black_moor/evolved | 80 | 80 | 0 |

两口径相差 0–1 色（旧口径多计全透明 (0,0,0) 的图差 1 色）；8 张现行口径仍全部 ≤90，残色全 0，本批全部结论不变。因调色板锁定把全部 alpha>0 像素映射回不透明色板，本批 8 张现行口径色数与不透明区色数逐图相同。
