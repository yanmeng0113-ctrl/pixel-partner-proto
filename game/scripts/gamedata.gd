class_name GameData
extends RefCounted

## 《像素拍档》静态数据与数值公式（依据 GDD v3.2 冻结稿第七/五/十/十一/十二章）

# 梯度表：基础值 / 梯度倍率 / 二段进化倍率 / 二段门槛等级（GDD 第七章 §1）
const TIER := {
	"D": {"base": 40.0, "mult": 1.00, "evo_mult": 2.60, "evo_lv": 8},
	"C": {"base": 46.0, "mult": 1.05, "evo_mult": 2.52, "evo_lv": 12},
	"B": {"base": 52.0, "mult": 1.10, "evo_mult": 2.42, "evo_lv": 16},
	"A": {"base": 58.0, "mult": 1.16, "evo_mult": 2.32, "evo_lv": 22},
}

# 物种模板：梯度 / 食性（肉·草·杂）/ 生态位（陆·水·空）/ 天赋技 / 四维权重（力·灵·体·精）
const SPECIES := {
	"cat":     {"name": "猫",   "tier": "C", "diet": "肉", "eco": "陆", "talent": "lianji",  "w": [0.30, 0.30, 0.18, 0.22], "odd_skill": "月影爪"},
	"dog":     {"name": "狗",   "tier": "C", "diet": "杂", "eco": "陆", "talent": "shouhu",  "w": [0.28, 0.22, 0.28, 0.22], "odd_skill": "星尘守护"},
	"sparrow": {"name": "麻雀", "tier": "D", "diet": "杂", "eco": "空", "talent": "jifeng",  "w": [0.20, 0.38, 0.16, 0.26], "odd_skill": "流光羽"},
	"pigeon":  {"name": "鸽子", "tier": "D", "diet": "杂", "eco": "空", "talent": "guichao", "w": [0.22, 0.32, 0.20, 0.26], "odd_skill": "虹光信标"},
	"frog":    {"name": "青蛙", "tier": "D", "diet": "肉", "eco": "水", "talent": "tantiao", "w": [0.24, 0.30, 0.22, 0.24], "odd_skill": "翡翠鸣"},
	"turtle":  {"name": "乌龟", "tier": "C", "diet": "杂", "eco": "水", "talent": "tieqiao", "w": [0.24, 0.12, 0.42, 0.22], "odd_skill": "玄甲波"},
	"rabbit":  {"name": "兔子", "tier": "B", "diet": "草", "eco": "陆", "talent": "jipao",   "w": [0.22, 0.36, 0.20, 0.22], "odd_skill": "雪影突"},
	"goldfish":{"name": "金鱼", "tier": "C", "diet": "杂", "eco": "水", "talent": "paodun",  "w": [0.16, 0.24, 0.20, 0.40], "odd_skill": "琉璃泡"},
	"koi":     {"name": "鲤鱼", "tier": "C", "diet": "杂", "eco": "水", "talent": "yuelang", "w": [0.24, 0.26, 0.22, 0.28], "odd_skill": "龙须浪"},
}

# 花色 → 素材包（一段）。猫狗走 Gate 0 对照包，其余走 PS 包
const COATS := {
	"cat": [
		{"slug": "tabby", "name": "狸花虎斑", "pack": "BC-01", "pattern": true, "features": ["额头斑纹", "背部虎斑条纹", "尾尖深色环纹"]},
		{"slug": "black", "name": "纯黑", "pack": "BC-02", "pattern": false, "features": ["通体纯黑毛", "琥珀色眼睛"]},
		{"slug": "white", "name": "纯白", "pack": "BC-03", "pattern": false, "features": ["通体纯白毛", "粉色鼻头"]},
		{"slug": "orange", "name": "橘色", "pack": "BC-04", "pattern": true, "features": ["橘色虎斑纹", "白色下巴", "体型圆润"]},
		{"slug": "orangewhite", "name": "橘白双色", "pack": "BC-05", "pattern": true, "features": ["橘白拼色", "白胸白爪"]},
		{"slug": "cow", "name": "黑白双色（奶牛）", "pack": "BC-06", "pattern": true, "features": ["黑白大斑块", "黑鼻梁斑"]},
		{"slug": "blue", "name": "蓝灰（英短）", "pack": "BC-07", "pattern": false, "features": ["蓝灰短毛", "圆脸", "铜色眼睛"]},
		{"slug": "bluewhite", "name": "蓝白双色（英短）", "pack": "BC-08", "pattern": true, "features": ["蓝白拼色", "白鼻梁"]},
		{"slug": "silvertabby", "name": "银虎斑（美短）", "pack": "BC-09", "pattern": true, "features": ["银灰虎斑", "蝴蝶肩纹"]},
		{"slug": "calico", "name": "三花", "pack": "BC-10", "pattern": true, "features": ["白底橘黑三色斑块", "花斑分布不对称"]},
		{"slug": "tortoiseshell", "name": "玳瑁", "pack": "BC-11", "pattern": true, "features": ["黑橘斑驳无白", "玳瑁纹理"]},
		{"slug": "siamese", "name": "重点色（暹罗）", "pack": "BC-12", "pattern": true, "features": ["奶油色身体", "深褐脸/耳/腿/尾", "蓝色眼睛"]},
		{"slug": "ragdoll", "name": "重点色带白（布偶）", "pack": "BC-13", "pattern": true, "features": ["重点色＋白胸白爪", "白鼻梁", "蓝色眼睛"]},
	],
	"dog": [
		{"slug": "golden", "name": "金色（金毛）", "pack": "BD-01", "pattern": false, "features": ["金色长毛", "垂耳", "羽状尾毛"]},
		{"slug": "yellowlab", "name": "黄色（拉布拉多）", "pack": "BD-02", "pattern": false, "features": ["黄色短毛", "水獭尾", "宽头"]},
		{"slug": "blacklab", "name": "纯黑（拉布拉多）", "pack": "BD-03", "pattern": false, "features": ["纯黑短毛", "水獭尾"]},
		{"slug": "bichon", "name": "纯白（比熊）", "pack": "BD-04", "pattern": false, "features": ["白色蓬毛", "卷尾搭背"]},
		{"slug": "bordercollie", "name": "黑白双色（边牧）", "pack": "BD-05", "pattern": true, "features": ["黑白拼色", "白脸中线", "尖耳"]},
		{"slug": "husky", "name": "灰白双色（哈士奇）", "pack": "BD-06", "pattern": true, "features": ["灰白拼色", "立耳", "面部花纹"]},
		{"slug": "bernese", "name": "三色（伯恩山）", "pack": "BD-07", "pattern": true, "features": ["黑白红棕三色", "白胸十字"]},
		{"slug": "shiba", "name": "红棕（柴犬）", "pack": "BD-08", "pattern": false, "features": ["红棕毛", "立耳卷尾", "白颊"]},
		{"slug": "dalmatian", "name": "斑点（大麦町）", "pack": "BD-09", "pattern": true, "features": ["白底黑色圆斑", "斑点遍布全身"]},
		{"slug": "frenchie", "name": "奶油色（法斗）", "pack": "BD-10", "pattern": false, "features": ["蝙蝠耳", "扁脸", "短尾"]},
		{"slug": "chocolab", "name": "巧克力色（拉布拉多）", "pack": "BD-11", "pattern": false, "features": ["巧克力色短毛", "水獭尾"]},
	],
	"sparrow": [{"slug": "sparrow", "name": "棕褐麻点羽", "pack": "PS-01", "pattern": true, "features": ["棕褐羽毛", "黑色颊斑", "短锥喙"]}],
	"pigeon":  [{"slug": "pigeon", "name": "灰蓝羽", "pack": "PS-02", "pattern": false, "features": ["灰蓝羽毛", "颈部虹彩", "红脚"]}],
	"frog":    [{"slug": "frog", "name": "草绿", "pack": "PS-03", "pattern": false, "features": ["草绿背部", "金色眼睛", "深色鼓膜斑"]}],
	"turtle":  [{"slug": "turtle", "name": "褐纹背甲（草龟）", "pack": "PS-04", "pattern": true, "features": ["褐色背甲纹路", "头部侧线纹"]}],
	"rabbit":  [{"slug": "rabbit", "name": "纯白红眼", "pack": "PS-05", "pattern": false, "features": ["纯白毛", "红色眼睛", "长耳"]}],
	"goldfish":[{"slug": "goldfish", "name": "红白花", "pack": "PS-06", "pattern": true, "features": ["红白拼色", "双尾扇鳍"]}],
	"koi":     [{"slug": "koi", "name": "红白锦鲤", "pack": "PS-07", "pattern": true, "features": ["红白斑纹", "口边短须", "长身流线"]}],
}

# 二段进化形素材包（按物种与花色查找，全 31 组独立资源）
const COAT_STAGE2 := {
	"cat:orange": "PE-01",
	"dog:golden": "PE-02",
	"sparrow:sparrow": "PE-03",
	"koi:koi": "PE-04",
	"turtle:turtle": "PE-05",
	"rabbit:rabbit": "PE-06",
	"goldfish:goldfish": "PE-07",
	"pigeon:pigeon": "PE-08",
	"frog:frog": "PE-09",
	"cat:tabby": "PE-10",
	"cat:black": "PE-11",
	"cat:white": "PE-12",
	"cat:orangewhite": "PE-13",
	"cat:cow": "PE-14",
	"cat:blue": "PE-15",
	"cat:bluewhite": "PE-16",
	"cat:silvertabby": "PE-17",
	"cat:calico": "PE-18",
	"cat:tortoiseshell": "PE-19",
	"cat:siamese": "PE-20",
	"cat:ragdoll": "PE-21",
	"dog:yellowlab": "PE-22",
	"dog:blacklab": "PE-23",
	"dog:bichon": "PE-24",
	"dog:bordercollie": "PE-25",
	"dog:husky": "PE-26",
	"dog:bernese": "PE-27",
	"dog:shiba": "PE-28",
	"dog:dalmatian": "PE-29",
	"dog:frenchie": "PE-30",
	"dog:chocolab": "PE-31",
}

# 天赋技（物种绑定，自动生效；二段进阶强化）
const TALENTS := {
	"lianji":  {"name": "连击", "desc": "攻击时 25% 概率追加一击（60% 伤害）；二段进阶 35%。"},
	"shouhu":  {"name": "守护援护", "desc": "援护技治疗量 +50%。"},
	"jifeng":  {"name": "疾风", "desc": "闪避 +15%，并优先出手。"},
	"guichao": {"name": "归巢", "desc": "闪避 +10%，灵巧提升。"},
	"tantiao": {"name": "弹跳暴击", "desc": "暴击率 20%（暴击 ×1.5）。"},
	"tieqiao": {"name": "铁壳", "desc": "受到的伤害 -25%；二段进阶 -32%。"},
	"jipao":   {"name": "疾跑", "desc": "闪避 +20%。"},
	"paodun":  {"name": "泡泡盾", "desc": "每场战斗开始获得相当于 HP 20% 的护盾。"},
	"yuelang": {"name": "跃浪", "desc": "攻击伤害 +10%；二段进阶 +16%。"},
}

# 技能书可学通用技（每宠 4 技能位，含天赋，奇遇技不占位）
const LEARNABLE := {
	"mengyao": {"name": "猛咬", "desc": "满两格可猛咬。自动对战每出手 3 次，力量 ×1.4。", "kind": "active"},
	"jifengshan": {"name": "疾风闪", "desc": "闪避 +15%。满两格用突击可先手。", "kind": "passive"},
	"zhiyu":   {"name": "治愈术", "desc": "用一格回复 25% 生命。自动对战低于 40% 时发动，冷却 4 回合。", "kind": "active"},
	"guwu":    {"name": "鼓舞", "desc": "攻击伤害 +15%。空当时攻击直接满两格。", "kind": "passive"},
	"tiebi":   {"name": "铁壁", "desc": "受到的伤害 -15%。守反时可多挡伤害。", "kind": "passive"},
}

# 探索章节（一期前三章；溪流湿地二期）
const CHAPTERS := [
	{"id": "park", "name": "城市公园", "bg": "BG-01", "base_lv": 1, "wild": ["sparrow", "pigeon", "frog"], "desc": "草坪、池塘与步道——大多数伙伴从这里相遇。"},
	{"id": "field", "name": "郊野田野", "bg": "BG-02", "base_lv": 4, "wild": ["rabbit", "pigeon", "sparrow"], "desc": "田野与篱笆，风里有草籽的味道。"},
	{"id": "forest", "name": "山林", "bg": "BG-03", "base_lv": 7, "wild": ["frog", "rabbit", "turtle"], "desc": "林间空地与溪石，深处更安静，也更强。"},
]

# 生境委托池（GDD 第十一章：判定只比对物种标签/生态位）
const COMMISSIONS := [
	{"kind": "eco", "eco": "水", "partner": "水生伙伴", "text": "带一只水生的回来（收服一只水生宠物）"},
	{"kind": "eco", "eco": "空", "partner": "会飞的伙伴", "text": "去公园找一只会飞的（收服一只空生宠物）"},
	{"kind": "eco", "eco": "陆", "partner": "陆地伙伴", "text": "想见一只陆地小伙伴（收服一只陆生宠物）"},
	{"kind": "pattern", "partner": "带花纹的伙伴", "text": "想见一只带花纹的（收服一只花纹花色的宠物）"},
	{"kind": "species", "species": "cat", "partner": "猫", "text": "想见一只猫（收服一只猫）"},
	{"kind": "species", "species": "dog", "partner": "狗", "text": "想见一只狗（收服一只狗）"},
]

const BOND_STAGES := ["初识", "熟悉", "信任", "默契", "心意相通"]
const BOND_THRESHOLDS := [0, 20, 50, 100, 180]

const FOODS := {
	"meat": {"name": "肉系食材", "icon": "IC-01", "diet": "肉"},
	"grass": {"name": "草系食材", "icon": "IC-02", "diet": "草"},
	"mix": {"name": "杂系食材", "icon": "IC-03", "diet": "杂"},
}

# 按当前形态返回天赋技说明，避免仪式「已进阶」与养成页仍写进阶前数值不一致
static func talent_desc(tid: String, stage: int) -> String:
	var advanced := stage >= 2
	match tid:
		"lianji":
			return "（已进阶）攻击时 35% 概率追加一击（60% 伤害）。" if advanced else "攻击时 25% 概率追加一击（60% 伤害）；二段进阶 35%。"
		"tieqiao":
			return "（已进阶）受到的伤害 -32%。" if advanced else "受到的伤害 -25%；二段进阶 -32%。"
		"yuelang":
			return "（已进阶）攻击伤害 +16%。" if advanced else "攻击伤害 +10%；二段进阶 +16%。"
		_:
			var tal: Dictionary = TALENTS.get(tid, {})
			return String(tal.get("desc", ""))

static func species_info(sid: String) -> Dictionary:
	return SPECIES.get(sid, {})

static func coat_info(sid: String, slug: String) -> Dictionary:
	for c in COATS.get(sid, []):
		if c["slug"] == slug:
			return c
	var arr: Array = COATS.get(sid, [])
	return arr[0] if arr.size() > 0 else {}

static func stage2_pack(sid: String, slug: String) -> String:
	return COAT_STAGE2.get(sid + ":" + slug, "")

static func xp_need(level: int) -> int:
	return 20 + 6 * (level - 1)

static func level_coeff(level: int) -> float:
	return 1.0 + 0.02 * float(level - 1)

static func power_index(pet: Dictionary) -> float:
	var sp: Dictionary = SPECIES[pet["species"]]
	var t: Dictionary = TIER[sp["tier"]]
	var p: float = t["base"] * t["mult"] * float(pet["float"]) * level_coeff(int(pet["level"]))
	if int(pet["stage"]) >= 2:
		p *= t["evo_mult"]
	return p

static func stats_of(pet: Dictionary) -> Dictionary:
	var sp: Dictionary = SPECIES[pet["species"]]
	var w: Array = sp["w"]
	var p: float = power_index(pet)
	var con: float = p * float(w[2])
	return {
		"str": p * float(w[0]), "agi": p * float(w[1]), "con": con, "spr": p * float(w[3]),
		"hp": int(round(con * 12.0)), "power": p,
	}

static func stars_of(floatval: float, variant: bool) -> int:
	if variant:
		return 0  # 变异不占星级，另加专属标识（GDD 第七章）
	if floatval < 0.90: return 1
	if floatval < 0.95: return 2
	if floatval < 1.05: return 3
	if floatval < 1.10: return 4
	return 5

static func bond_stage_of(bond: int) -> int:
	var s := 0
	for i in BOND_THRESHOLDS.size():
		if bond >= BOND_THRESHOLDS[i]:
			s = i
	return s

static func roll_float(rng: RandomNumberGenerator) -> float:
	# 截断正态：中枢 1.00、多数 0.95–1.05、截断 0.85–1.15（GDD 第七章）
	var v := rng.randf_range(-1.0, 1.0) + rng.randf_range(-1.0, 1.0) + rng.randf_range(-1.0, 1.0)
	v = 1.0 + v / 3.0 * 0.13
	return clampf(v, 0.85, 1.15)
