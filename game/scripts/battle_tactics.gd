extends RefCounted

## Pure turn math. No RNG, save mutation or scene dependencies. Energy belongs
## to one fighter for one encounter; cached intent never inspects the choice.
const THREATS := {"jab": "轻击", "heavy": "重击", "open": "空当"}
const DAMAGE := {"jab": 0.95, "heavy": 1.35, "open": 0.70}
const PATTERNS := {
	"park": ["heavy", "open", "jab"],
	"field": ["jab", "heavy", "open", "jab"],
	"forest": ["heavy", "jab", "open", "heavy", "open"],
}

static func intent(area: String, completed: int) -> String:
	var cycle: Array = PATTERNS.get(area, PATTERNS.park)
	return cycle[maxi(0, completed) % cycle.size()]

static func title(skills: Array, move: String) -> String:
	match move:
		"hit": return "攻击"
		"guard": return "守反"
		"burst": return "猛咬" if skills.has("mengyao") else "突击"
		"heal": return "治愈术"
	return ""

static func legal(me: Dictionary, move: String) -> bool:
	if int(me.hp) <= 0:
		return false
	match move:
		"hit", "guard": return true
		"burst": return int(me.get("energy", 0)) >= 2
		"heal":
			return me.pet.skills.has("zhiyu") and int(me.get("energy", 0)) >= 1 and int(me.heal_cd) <= 0 and me.hp < me.max_hp
	return false

static func plan(skills: Array, move: String, threat: String, energy: int) -> Dictionary:
	# 'incoming' is the full outgoing factor of the opponent including guard.
	var result := {"power": 1.0, "incoming": float(DAMAGE.get(threat, 1.0)),
		"energy": clampi(energy, 0, 2), "first": false, "heal": 0.0}
	match move:
		"hit":
			result.energy = 2 if threat == "open" and skills.has("guwu") else mini(2, energy + 1)
		"guard":
			var timed := threat == "heavy"
			var armor := skills.has("tiebi")
			result.incoming *= (0.15 if armor else 0.25) if timed else (0.40 if armor else 0.80)
			result.power = 0.70 if timed else 0.40
			result.energy = 2 if timed else mini(2, energy + 1)
		"burst":
			result.power = (1.6 if skills.has("mengyao") else 1.35) + (0.40 if threat == "open" else 0.0)
			result.energy = 0
			result.first = skills.has("jifengshan")
		"heal":
			result.heal = 0.25
			result.power = 0.0
			result.energy = maxi(0, energy - 1)
			result.first = true
	return result
