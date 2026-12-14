extends RefCounted
## Short, reproducible sparring challenges. Only the selected skill is loaned.
## No production RNG, wounds, turns, loot, collection, trips or growth are spent.
const Tactics = preload("res://scripts/battle_tactics.gd")
const DRILLS := {
	"mengyao": {"hp": 42, "target": 66, "foe": "dog", "area": "BG-01", "turns": ["heavy", "open", "jab"],
		"goal": "满两格用猛咬，空当时最强。", "retry": "守反重击可满两格，空当时用猛咬。"},
	"tiebi": {"hp": 35, "target": 78, "foe": "frog", "area": "BG-02", "turns": ["heavy", "jab", "heavy", "open"],
		"goal": "重击时守反，轻击时可出手。", "retry": "两次重击都要守反，留力打空当。"},
	"jifengshan": {"hp": 28, "target": 56, "foe": "sparrow", "area": "BG-03", "turns": ["jab", "heavy", "open"],
		"goal": "满两格突击可先手。", "retry": "最后一下要先手，等空当再突击。"},
	"zhiyu": {"hp": 31, "target": 54, "foe": "rabbit", "area": "BG-01", "turns": ["jab", "open", "heavy", "open"],
		"goal": "生命很低，留一格给治愈术。", "retry": "先存一格，空当时回复，再守反重击。"},
	"guwu": {"hp": 45, "target": 52, "foe": "turtle", "area": "BG-02", "turns": ["open", "jab", "heavy"],
		"goal": "空当时攻击，直接满两格。", "retry": "先用攻击打空当，满两格后试试突击。"},
}
const SCALE := 20.0
var sid: String
var config: Dictionary
var me: Dictionary
var foe_hp: int
var turn := 0
var won := false
var done := false
var used := false
var reason := ""
var learned_example := ""
var result := ""

func _init(selected: String) -> void:
	sid = selected
	config = DRILLS[sid]
	me = {"hp": config.hp, "max_hp": 100, "energy": 0, "heal_cd": 0, "pet": {"skills": [sid]}}
	foe_hp = config.target

func threat() -> String:
	return config.turns[turn] if not done else ""

func legal(move: String) -> bool:
	return not done and Tactics.legal(me, move)

# Fixed pre-skill strike of 20 on each side; all initiative and multipliers
# come from the production planner. No random dodge/crit, basic opponent goes first.
func preview(move: String, skills: Array) -> Dictionary:
	var plan := Tactics.plan(skills, move, threat(), me.energy)
	var attack := SCALE * (1.15 if skills.has("guwu") else 1.0)
	var harm := SCALE * (0.85 if skills.has("tiebi") else 1.0)
	var deal := roundi(attack * plan.power)
	var heal := mini(100 - int(me.hp), roundi(100 * plan.heal))
	var take := 0 if plan.first and deal >= foe_hp else roundi(harm * plan.incoming)
	return {"deal": deal, "take": take, "heal": heal, "first": plan.first, "energy": plan.energy}

func comparison() -> String:
	var move: String = {"mengyao": "burst", "tiebi": "guard", "guwu": "hit",
		"jifengshan": "burst", "zhiyu": "heal"}[sid]
	var old := preview(move, [])
	var now := preview(move, [sid])
	match sid:
		"mengyao": return "突击 %d → 猛咬 %d 伤害" % [old.deal, now.deal]
		"tiebi": return "守反受伤 %d → %d" % [old.take, now.take]
		"jifengshan": return "突击  ·  后手 → 先手"
		"guwu": return "攻击 %d → %d 伤害" % [old.deal, now.deal]
	return "用一格力 → 先回复 %d" % now.heal

func play(move: String) -> Array:
	if not legal(move):
		return []
	var p := preview(move, [sid])
	var current := threat()
	var beats := []
	var name := Tactics.title([sid], move)
	var diff := comparison()
	var before_hp: int = me.hp
	var before_foe := foe_hp
	if move == "heal":
		me.hp += p.heal
		me.heal_cd = 4
		beats.append({"ally": true, "caption": "+%d" % p.heal, "kind": "heal", "hp": me.hp})
	if p.first and p.deal > 0:
		_strike(p.deal, move, beats)
	if foe_hp > 0:
		me.hp = maxi(0, me.hp - int(p.take))
		beats.append({"ally": true, "caption": "-%d" % (mini(before_hp + int(p.heal), p.take)),
			"kind": "guard" if move == "guard" else "hit", "hp": me.hp, "strong": current == "heavy"})
	if not p.first and me.hp > 0:
		_strike(p.deal, move, beats)
	if me.hp > 0:
		me.energy = p.energy
	if move != "heal":
		me.heal_cd = maxi(0, me.heal_cd - 1)
	var shown := sid == "guwu" or (sid == "tiebi" and move == "guard") or (sid == "zhiyu" and move == "heal") or (sid in ["jifengshan", "mengyao"] and move == "burst")
	if shown and me.hp > 0:
		used = true
		result = diff
		learned_example = diff
	else:
		result = "%s  ·  打出 %d，受伤 %d" % [name, before_foe - foe_hp, mini(before_hp, p.take)]
	turn += 1
	won = foe_hp == 0 and used
	done = me.hp == 0 or foe_hp == 0 or turn == config.turns.size()
	if done and not won:
		if me.hp == 0 and move != "guard" and current == "heavy":
			reason = "没挡住重击，试试守反。"
		elif me.hp == 0:
			reason = "生命不足。" + config.retry
		elif foe_hp > 0:
			reason = "还差 %d 点。" % foe_hp + config.retry
		else:
			reason = "还没用到技能。" + config.retry
	return beats

func _strike(amount: int, move: String, beats: Array) -> void:
	var loss := mini(foe_hp, amount)
	foe_hp -= loss
	beats.append({"ally": false, "caption": "-%d" % loss,
		"kind": "bite" if move == "burst" and sid == "mengyao" else "hit",
		"strong": move == "burst", "hp": foe_hp})
