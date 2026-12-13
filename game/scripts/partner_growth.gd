extends RefCounted

## Progress is derived from committed play. No claim buttons, expiring rewards
## or extra counters. Sample partners earn progress without taking photo slots.
const STEPS := [
	{"slots": 3,  "wins": 0,  "evolved": 0, "friends": 0},
	{"slots": 5,  "wins": 1,  "evolved": 0, "friends": 0},
	{"slots": 7,  "wins": 3,  "evolved": 1, "friends": 0},
	{"slots": 9,  "wins": 8,  "evolved": 1, "friends": 1},
	{"slots": 12, "wins": 20, "evolved": 1, "friends": 2},
]
const AREA_STEP := {"park": 0, "field": 1, "forest": 2}
const FRIEND_BOND := 20

static func progress(save: Dictionary) -> Dictionary:
	var wins := maxi(0, int(save.get("battles_won", 0)))
	var used := 0
	var evolved := 0
	var friends := 0
	for pet in save.get("pets", []):
		if pet.get("photo_kind") == "upload":
			used += 1
		if int(pet.get("stage", 1)) >= 2:
			evolved += 1
		if int(pet.get("bond", 0)) >= FRIEND_BOND:
			friends += 1
	var rank := 0
	for i in range(1, STEPS.size()):
		var goal: Dictionary = STEPS[i]
		if wins < goal.wins or evolved < goal.evolved or friends < goal.friends:
			break
		rank = i
	var earned := int(STEPS[rank].slots)
	return {"rank": rank, "earned": earned, "used": used, "full": used >= earned,
		"wins": wins, "evolved": evolved, "friends": friends,
		"legacy": bool(save.get("legacy_areas", false))}

static func area_open(p: Dictionary, area: String) -> bool:
	return AREA_STEP.has(area) and (p.legacy or p.rank >= AREA_STEP[area])

static func requirements(p: Dictionary, step: int) -> String:
	var goal: Dictionary = STEPS[step]
	var lines := PackedStringArray()
	if p.wins < goal.wins:
		lines.append("探索胜利 %d/%d" % [p.wins, goal.wins])
	if p.evolved < goal.evolved:
		lines.append("进化 1 只伙伴")
	var text := "  ·  ".join(lines)
	if p.friends < goal.friends:
		if not text.is_empty():
			text += "\n"
		text += "亲密度达 %d 的伙伴 %d/%d" % [FRIEND_BOND, p.friends, goal.friends]
	return text

static func next_goal(p: Dictionary) -> String:
	if p.rank == STEPS.size() - 1:
		return "全部成长目标已达成"
	var step := int(p.rank) + 1
	return "解锁 %d 位  ·  %s" % [STEPS[step].slots, requirements(p, step)]

static func supplement_ready(pet: Dictionary) -> bool:
	return pet.get("photo_kind") == "upload" and int(pet.get("bond", 0)) >= FRIEND_BOND
