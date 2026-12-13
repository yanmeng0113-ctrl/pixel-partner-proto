extends RefCounted

## Wild matchmaking changes only the opponent drawn at the trailhead.
## The combat, progression and reward formulas are shared with ordinary battles.
const MIN_RATING := -42
const MAX_RATING := 48

static func rating(save: Dictionary) -> int:
	var value: Variant = save.get("wild_rating", 0)
	return clampi(int(value), MIN_RATING, MAX_RATING) if value is int or value is float else 0

static func settle(candidate: Dictionary, won: bool) -> void:
	# At 60% wins the expected change is zero (0.6 × 2 - 0.4 × 3).
	# Never count withdrawals, old victories, or a failed write.
	candidate["wild_rating"] = clampi(rating(candidate) + (2 if won else -3), MIN_RATING, MAX_RATING)

static func _strength(pet: Dictionary) -> float:
	# Estimate time to defeat × damage per turn. Keep a real advantage for
	# learned skills and manual play rather than cancelling every bonus.
	var stats := GameData.stats_of(pet)
	var talent: String = GameData.SPECIES[pet.species].talent
	var weight: float = {"tieqiao":1.23, "lianji":1.09, "paodun":1.09, "jipao":1.12,
		"jifeng":1.11, "guichao":1.06, "tantiao":1.05, "yuelang":1.06}.get(talent, 1.0)
	return sqrt(float(stats.hp) * float(stats.str)) * weight

static func match_foe(foe: Dictionary, lead: Dictionary, others: Array, save: Dictionary, area: String, roll: float) -> void:
	var lead_power := _strength(lead)
	var reserve := 0.0
	for partner in others:
		reserve = maxf(reserve, _strength(partner))
	var group := maxf(lead_power, reserve * 0.70)
	if reserve > 0:
		group *= 1.0 + minf(0.10, reserve / lead_power * 0.08)
	var terrain: float = {"park":0.965, "field":1.0, "forest":1.045}[area]
	var variation := lerpf(0.82, 1.18, roll)
	var multiplier := group / _strength(foe.pet) * terrain * variation * exp(0.027 * rating(save))
	# Preserve species build and the displayed level used for XP. Never
	# mutate either pet, never adjust HP mid-battle or roll a win/loss.
	for attr in ["str", "con", "agi", "spr", "power"]:
		foe.st[attr] *= multiplier
	# Wild encounters favour short, hard-hitting exchanges over attrition.
	# Heavy shells on both sides would otherwise trap healing builds in long loops.
	var pace := 0.76
	if lead.species == "turtle" or lead.species == "goldfish":
		pace *= 0.79
	if foe.pet.species == "turtle":
		pace *= 0.74
	foe.st.str /= pace
	foe.st.con *= pace
	foe.max_hp = maxi(1, roundi(foe.max_hp * multiplier * pace))
	foe.hp = foe.max_hp
	foe.st.hp = foe.max_hp
	foe["temper"] = "精英" if roll >= 0.75 else ("初阶" if roll < 0.25 else "强劲")
