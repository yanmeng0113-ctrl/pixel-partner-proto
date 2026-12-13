extends RefCounted
## One short trip per household. Only a committed "away" record may pay out.
## No separate inventory ledger, no photo data and no combat RNG.

const BOND_MIN := 5
const FOOD_PERCENT := 50
const MATERIAL_PERCENT := 5
const SCRATCH_PERCENT := 8
const WAIT_MIN := 75
const WAIT_MAX := 150
const TRIP_MIN := 90
const TRIP_MAX := 150
const REST_SECONDS := 60
const COOLDOWN := 4 * 3600
const RESULTS := ["meat", "grass", "mix", "evo_mat", "scratch", "walk"]
const PHASES := ["away", "rest", "home", "recalled"]

static func _integer(n: Variant, low: int, high: int) -> bool:
	return (n is int or n is float) and is_finite(n) and n >= low and n <= high and n == int(n)

static func valid(save: Dictionary) -> bool:
	if not save.has("outing"):
		return true
	var t: Variant = save.outing
	if not t is Dictionary or t.size() != 5 or not t.get("id") is String or t.id.is_empty():
		return false
	if not _integer(t.get("start"), 1, 253402300799) or not _integer(t.get("length"), TRIP_MIN, TRIP_MAX):
		return false
	if not t.get("result") in RESULTS or not t.get("phase") in PHASES:
		return false
	if t.phase == "rest" and t.result != "scratch":
		return false
	for pet in save.get("pets", []):
		if pet is Dictionary and pet.get("id") == t.id:
			return true
	return false

static func busy(save: Dictionary, pid: String) -> bool:
	var trip: Dictionary = save.get("outing", {})
	return trip.get("id", "") == pid and trip.get("phase", "") in ["away", "rest"]

static func unlocked(pet: Dictionary) -> bool:
	return int(pet.get("battles", 0)) >= 1 or int(pet.get("bond", 0)) >= BOND_MIN

static func eligible(save: Dictionary, pet: Dictionary, now: int) -> bool:
	if not unlocked(pet):
		return false
	var trip: Dictionary = save.get("outing", {})
	if trip.is_empty():
		return true
	return trip.phase in ["home", "recalled"] and now >= int(trip.start) + COOLDOWN

static func result_for(pet: Dictionary, roll: int) -> String:
	if roll < FOOD_PERCENT:
		var diet: String = GameData.SPECIES[pet.species].diet
		for key in GameData.FOODS:
			if GameData.FOODS[key].diet == diet:
				return key
		return "mix"
	if roll < FOOD_PERCENT + MATERIAL_PERCENT:
		return "evo_mat"
	if roll < FOOD_PERCENT + MATERIAL_PERCENT + SCRATCH_PERCENT:
		return "scratch"
	return "walk"

static func begin(save: Dictionary, pet: Dictionary, now: int, duration: int, roll: int) -> Dictionary:
	if not eligible(save, pet, now) or not _integer(duration, TRIP_MIN, TRIP_MAX) or roll < 0 or roll >= 100:
		return {}
	var candidate := save.duplicate(true)
	candidate["outing"] = {"id": pet.id, "start": now, "length": duration,
		"phase": "away", "result": result_for(pet, roll)}
	return candidate if valid(candidate) else {}

static func due(t: Dictionary) -> int:
	return int(t.start) + int(t.length) + (REST_SECONDS if t.phase == "rest" else 0)

static func remaining(t: Dictionary, now: int) -> int:
	# A backwards clock change must not turn a two-minute trip into a long lock.
	return maxi(0, due(t) - maxi(now, int(t.start)))

static func advance(save: Dictionary, now: int, intervene: bool = false) -> Dictionary:
	var trip: Dictionary = save.get("outing", {})
	if trip.is_empty() or not trip.phase in ["away", "rest"]:
		return {}
	var early := now < due(trip)
	if early and not intervene:
		return {}
	var candidate := save.duplicate(true)
	var t: Dictionary = candidate.outing
	if t.phase == "rest":
		t["phase"] = "home"
	elif early:
		t["phase"] = "recalled"
	elif t.result == "scratch" and now < due(t) + REST_SECONDS:
		t["phase"] = "rest"
	else:
		t["phase"] = "home"
		if t.result == "evo_mat" or GameData.FOODS.has(t.result):
			candidate.inventory[t.result] = int(candidate.inventory[t.result]) + 1
	return candidate

static func destination(pet: Dictionary) -> String:
	match GameData.SPECIES[pet.species].eco:
		"水": return "池塘玩水"
		"空": return "公园看花"
	return "草地上玩"

static func report(trip: Dictionary) -> String:
	if trip.phase == "recalled":
		return "提前回家了，本次没有带回道具。"
	if trip.phase == "rest":
		return "回来时受了轻伤，照料后立即恢复。"
	match trip.result:
		"scratch": return "外出时受了轻伤，已经恢复。"
		"walk": return "玩得很开心，平安回家了。"
		"evo_mat": return "带回进化材料 ×1"
	return "带回%s ×1" % GameData.FOODS[trip.result].name

# Only describe public progress. Never expose an unfinished trip's stored roll.
static func summary(save: Dictionary, pet: Dictionary, now: int) -> String:
	var trip: Dictionary = save.get("outing", {})
	if trip.get("phase") in ["away", "rest"]:
		if now >= due(trip):
			return "回小屋查看"
		return "已有伙伴外出" if trip.phase == "away" else "伙伴在养伤"
	var left := int(trip.get("start", 0)) + COOLDOWN - now
	if not trip.is_empty() and left > 0:
		var minutes := ceili(left / 60.0)
		return "间隔还剩 %d时%02d分" % [floori(minutes / 60.0), minutes % 60] if minutes >= 60 else "间隔还剩 %d分" % minutes
	if not unlocked(pet):
		return "亲密度 %d/%d" % [int(pet.get("bond", 0)), BOND_MIN]
	return "已解锁，回小屋等一等"

static func rules() -> String:
	return ("亲密度达到%d或完成1场探索战斗，\n"
		+ "回小屋后就有机会外出。\n"
		+ "从出门起，全家要等%d小时。\n"
		+ "提前回家不会带回道具。\n"
		+ "食材 %d%%  ·  进化材料 %d%%\n"
		+ "空手回家 %d%%  ·  轻伤 %d%%\n"
		+ "轻伤可免费照料，%d分后自动恢复。") % [
		BOND_MIN, int(COOLDOWN / 3600.0), FOOD_PERCENT, MATERIAL_PERCENT,
		100 - FOOD_PERCENT - MATERIAL_PERCENT - SCRATCH_PERCENT, SCRATCH_PERCENT, int(REST_SECONDS / 60.0)]
