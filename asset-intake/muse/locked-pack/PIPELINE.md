# 《像素拍档》素材扩充 · 共享生产管线（batch-01/02/03 通用）

## 目标与红线
- 每批按各自 batch-XX.json 制作：每组 base.png（初形）＋ evolved.png（进化形），独立绘制，禁止换色凑数；进化前后须认得出同一品种。
- 只用 OpenAI API 出图（连接器 custom.openai 的 helper），原创生成；不得用任何现成图库图冒充。不得改游戏代码、不得动仓库 main、不得合并任何东西。仓库分支/PR 由国强在文件验收后统一走网页上传，你只交付本地目录＋Drive 备份＋批次报告。
- 费用：先用 gpt-image-1-mini 试产 2 组看画风，合格就全程用它；不合格才升 gpt-image-1。单批花费上限 $9，超了停下报告。每张图最多重试 2 次。

## 画风锚（2026-12-23 Zeno 复检后重写，最高优先）
现行游戏画风以**仓库 main 的 game/assets 为准**，参考图存 `asset-intake-work/style-refs/`（BC-01/BC-02/BD-01/PE-01，出图前必须先打开看）。特征：Q 版像素宠——大头（约占身高一半）、圆身、正面或正侧坐姿/站姿、大而亮的眼睛、粉腮红、柔和粉彩色、轮廓圆润、毛发只用简单色块不做写实毛流。进化形（参 PE-01）仍是同一套 Q 风：体型稍大、毛量与花纹更丰、尾巴更醒目，一眼能看出比初形更华丽，但绝不写实化。**严禁用本地 production/ 里的旧侧面写实素材当参考（那是 v1 旧版，已被仓库现行版取代）。** 版面：主体四周必须留白、不贴边（process.py 已内建下边距 10px 与上限尺寸，verify 含贴边检查）。

## 色数口径（2026-12-23 Zeno 复检后立此说明，不得含糊）
旧标准是全图去重色数 ≤90。新管线的成品过不了这一条：缩放用的 LANCZOS 会在轮廓边缘生成半透明像素，其混合色把全图色数抬到 500 上下（样板实测 517–615），而真正作画的不透明区只有 56–61 色。现行口径（2026-12-24 Zeno 复验后定版，其后按 Zeno 对齐意见统一计数定义）：**验收门为全图可见 RGB 去重 ≤90，计数定义统一为 alpha>0 的全部像素 RGB 去重**（全透明像素不计；旧 verify 的 full_rgb 含全透明 (0,0,0)、多 0–1 色，引用时以 alpha>0 口径为准），靠 process.py 内建的「调色板锁定」达成——成品全部像素的 RGB 映射回本图不透明调色板（≤80 色，超限才中位切分），alpha 不动、透明残色清零。代表图 8 张按 alpha>0 口径实测 59–80、8/8 通过，Zeno 已认此法。不透明区色数仍逐图打印存档，但不再单独作门。留白口径：process.py 按底部 20px 基线、四边不贴边执行（20px 是我方管线基线，不是原作区间推论；原作各物种参考的实测留白按物种分列于 locked-pack/INDEX.md 订正节）；个图因构图修正偏离时必须在报告里写明理由并按构图特例登记（如兔进化形抬重心后 26px，其依据仅为 Zeno 复验时作为构图特例记录在案），不许悄悄改门槛。

## 出图命令
helper：`python3 ~/workspace/custom-connectors/custom.openai/bin/openai_api.py`
- 初形：`image <model> 1024x1024 <raw_base.png> "<BASE_PROMPT>"`
- 进化形：`edit <model> 1024x1024 <raw_base.png> <raw_evolved.png> "<EVO_PROMPT>"`（以初形原图为锚，保证同品种一致性）
- helper 内置 quality=high、无透明背景参数，所以一律要求纯品红背景出图，后处理抠图（本项目已验证的成熟路线）。
- helper 的 JSON 调用超时 60 秒，高质量出图偶尔会超时；超时先看输出文件是否已生成，没有再重试；同图连续超时 2 次就自己按 helper 同款 dynamic_credentials 机制写一个 timeout=300 的本地调用脚本（只许走 api.openai.com、只用 surrogate 凭据，绝不接触真实 key）。

## 提示词模板（{...} 从 batch json 填）
BASE_PROMPT = "Retro pixel art game sprite, full body side profile view facing left, standing pose, of a {breed_en} ({species_word}). Chunky visible pixels, dark outline, flat colors with simple cel shading, limited palette, cute but breed-accurate. Distinguishing features: {features}. Single animal only, entire body visible with margin around it, on a solid pure magenta background color #FF00FF. No text, no watermark, no shadow, no ground, no other objects."
- 鱼类把 "standing pose" 换成 "swimming pose, horizontal body"；龟类保持四足站立侧面。
EVO_PROMPT = "Evolve this exact pixel art animal into its grander evolved form: same breed, same side profile facing left, same art style, but noticeably more majestic — larger and fuller body volume, richer and more pronounced breed markings and coat/fins/shell pattern, more impressive tail, ears or fins. Keep it clearly the same breed. Solid pure magenta background #FF00FF, single animal only, no text, no watermark, no shadow."

## 后处理（统一用 process.py，不许各批自创参数）
`python3 process.py process <raw.png> <out.png>`：品红抠图（角落取色判定：品红走品红键、近白走白键、都不是则报错）→ 按 alpha 裁边 → 长边缩到 128 网格（LANCZOS）→ 颜色量化 ≤64 色 → NEAREST ×2 放大 → 贴到 256×256 透明画布、水平居中、足底贴画布底边。输出必须 256×256、8 位 RGBA。
`python3 process.py sheet <batch_dir> <preview.png>`：生成整批缩略图总览（深灰底、每格标注 assetId、上行 base 下行 evolved）。
`python3 process.py verify <batch_dir>`：逐张查尺寸/模式/alpha 极值/四角透明/颜色数，输出 PASS/FAIL 清单。

## 目录与清单（每组一个目录，落在 asset-intake/muse/batch-XX/<assetId>/）
- base.png、evolved.png、manifest.json；原图（1024 原画）放该组目录 originals/ 下（raw_base.png、raw_evolved.png），算「保留原画」。
- manifest.json 字段：assetId、species、breed（英文品种名）、breedCn（中文名）、coat（英文花色短述）、bodyType、version="1.0"、source="AI-generated original via OpenAI API (gpt-image-1 family), post-processed locally"、license="Original generated artwork created for this project; commercial use by the project owner. No third-party material used."
- assetId 不得与现有游戏 ID 重复：现有 ID 为花色 slug（tabby/black/white/orange/orangewhite/cow/blue/bluewhite/silvertabby/calico/tortoiseshell/siamese/ragdoll、golden/yellowlab/blacklab/bichon/bordercollie/husky/bernese/shiba/dalmatian/frenchie/chocolab）与 BC-/BD-/PS-/PE- 编号；本轮全用「物种_品种」新 ID，天然不冲突，但仍要在报告里声明已核对。
- 外形自查：同批内若两组长得几乎一样（品种特征没拉开），在报告中标记并重做其中一组，不许蒙混。

## 验收自查（交付前必做，写进 BATCH-REPORT.md）
1. verify 全 PASS；2. 人眼看 preview 总览：逐组核对品种特征（耳形/体型/毛长/花纹）对不对、画风是否统一、进化形是否同品种且更华丽；3. 抽 3 组打开原尺寸看透明边缘有无品红边/白边；4. 数量对账：应交组数＝实交组数，缺项逐个写明原因。

## Drive 备份
把整批目录打成 zip（muse-pets-batch-XX.zip）＋原画单独再打一个 zip（muse-pets-batch-XX-originals.zip），用 Google Drive 连接器（先读 /opt/hatch/connectors/google_drive/CONNECTOR.md）上传到文件夹 https://drive.google.com/drive/folders/1wT0UXOKt6TpSUfLdj0J9nOvLusjCUofz （folder id 1wT0UXOKt6TpSUfLdj0J9nOvLusjCUofz）。上传失败就如实写进报告、zip 留本地待国强处理，不许反复重试超过 2 次。

## 批次报告 BATCH-REPORT.md（放批次目录根）
实际组数、逐组状态（完成/重做过/失败原因）、所用模型、API 调用次数与估算花费（按 helper 打印的 usage 或张数×单价估算，注明估算）、外形重复标记、Drive 链接或失败说明、遗漏项。
