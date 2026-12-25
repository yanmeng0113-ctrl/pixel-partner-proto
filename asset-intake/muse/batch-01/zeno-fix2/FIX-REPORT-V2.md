# 《像素拍档》存疑 3 组 6 张 — 补正报告（送 Zeno 复验备包）

日期：2026-12-25　执行：国强（子代理）　现金花费：¥0
状态：**只备送验，未动 PR 分支、未合并**。修后文件与本报告同在 `fixes/` 目录。

## 来源与基底

- 原图取自 GitHub `yanmeng0113-ctrl/pixel-partner-proto` PR 分支头：#93 分支 `assets/muse-pets-batch-01`（头 a01006d）、#97 分支 `assets/muse-pets-batch-02`（头 34d74cc）。
- 提取通道说明：本机 git 克隆被系统执行风险检查拦下，改走 GitHub 连接器只读接口逐文件取回，12 个文件（6 张现行版＋6 张 prefix-zeno）全部按 git blob SHA-1 与仓库目录清单逐一对齐，无一不符。
- **补正基底用 prefix-zeno 版（提亮前原画）**，理由：经逐像素比对，现行版与 prefix-zeno 版的 Alpha 完全一致、差异纯为亮度提升（增量处处 ≥0）——Zeno 二轮复验要求重做的正是这一轮提亮本身，故从原画重做勾亮，不在旧色带上叠改。

## 通用方法（6 张一致）

只做亮度／轮廓可辨层面的后处理：形状掩膜（按解剖部位勾形）→ 高斯羽化（σ5–7，掩膜内无任何硬边）→ 只对暗毛像素施加带色温方向的亮度增益（亮像素、眼睛、粉色部位由亮度衰减函数自动豁免；最深描边像素只给 45% 增益，保住腿间／形体分界线）→ 输出吸附到「原调色板＋14 级同色系提亮梯」上，锁死色数。Alpha 通道与透明区 RGB 逐字节不动，构图、画风、尺寸（256×256）不变。

## 逐张改法与自验

### 1. cat_oriental_shorthair（PR #93）— base＋evolved
- 改法：腿部区改用**纵向渐变掩膜**（y≈118/122 起向下渐强、至 y≈175/178 全强），尾部区（base 右侧／evolved x≥152）同步勾亮，抬起的前爪另加小掩膜；色温改走猫毛自身的绿灰色系轻冷化（第一稿色温过蓝、腿部成「蓝裤子」已废弃重做）；增益上限 +32。
- 自验：48px 深底 #182232 上腿＋尾区中位对比（合成后中位亮度／底亮度）base **1.34→2.11**、evolved **1.36→2.00**（现行版同口径仅 1.62／1.69，Zeno 原信口径 1.31／1.40）；深浅底 48px 与 256 对照图逐张看过——腿、尾在深底清晰可辨，腿间分界保留，浅底仍是一只黑猫、无色块感；提亮量逐行均值最大行间跳变 3.4／4.2（旧版 21.1／19.1），无色带。色数 61／61 ≤90。

### 2. dog_newfoundland（PR #97）— base＋evolved
- 改法：废弃旧版 y=95／164 两条水平带，改为沿形状的椭圆勾亮——口鼻、下巴、胸口、前爪面五处（进化形坐标按其体型另定），另加 0.35 权重的轮廓内缘光（Alpha 内缩 4px 的形状带），整体 σ5 羽化；增益上限 +21，暖灰方向。
- 自验：深浅底对照图逐张看过——旧版在胸腹与腿部两条笔直亮带边已完全消失，口鼻、胸口、爪面呈自然的形体明暗；48px 深底下四爪与胸口可辨。最大行间跳变 2.8／2.9（旧版 17.2／20.1），色带零残留。色数 65／68 ≤90。

### 3. dog_scottish_terrier（PR #97）— base＋evolved
- 改法：废弃旧版 y=88／205 硬切，改为椭圆勾亮——左右眉弓＋**眉须中段单独一处加强**、口鼻须 beard 区、胸毛、四爪面，另加 0.30 轮廓内缘光，σ5 羽化；增益上限 +21。
- 自验：深浅底对照图逐张看过——旧版脚部整条横切亮带已消失，爪面逐只勾亮；眉须中段在 48px 深底下可辨，不再整段沉底。最大行间跳变 3.8／2.1（旧版 16.6／16.6），色带零残留。色数 69／68 ≤90。

## 全量自验汇总（6 张逐张实测）

| 项 | 结果 |
|---|---|
| 尺寸 | 全部 256×256 |
| 可见色数（alpha>0） | 61–69，全部 ≤90 |
| Alpha 通道 | 与分支头现行版、prefix-zeno 版均逐字节一致 |
| 透明区 RGB | 与原画逐字节一致（未动） |
| 底边距 | alpha 包围盒 y 8–235，与原图一致（构图未动） |
| 色带 | 提亮量行间最大跳变由旧版 16.6–21.1 降至 2.1–4.2；深浅底对照图肉眼复核无笔直亮边 |
| 自验图 | `verify_<组>_<形>_48.png`（48px 深／浅底，现行版与修后并排）、`verify_<组>_<形>_256.png`，共 12 张，同目录 |

## 修后文件（与仓库路径的对应关系，供 Zeno 复验定位）

| 修后文件 | 仓库路径（分支） | SHA-256 前 16 位 |
|---|---|---|
| cat_oriental_shorthair_base.png | asset-intake/muse/batch-01/cat_oriental_shorthair/base.png（#93） | ef22eac865756d26 |
| cat_oriental_shorthair_evolved.png | asset-intake/muse/batch-01/cat_oriental_shorthair/evolved.png（#93） | b60ff020997978b6 |
| dog_newfoundland_base.png | asset-intake/muse/batch-02/dog_newfoundland/base.png（#97） | bdc997680c587c37 |
| dog_newfoundland_evolved.png | asset-intake/muse/batch-02/dog_newfoundland/evolved.png（#97） | e9c56b1c88476130 |
| dog_scottish_terrier_base.png | asset-intake/muse/batch-02/dog_scottish_terrier/base.png（#97） | 231c0fc0dacd70b1 |
| dog_scottish_terrier_evolved.png | asset-intake/muse/batch-02/dog_scottish_terrier/evolved.png（#97） | cad0ca38cb5f9817 |

## 待办（不在本包范围）

送 Zeno 复验；通过后由主线决定替换分支文件并并入素材包 v1.1。本包未对 PR #93／#97 做任何推送、评论或合并动作。
