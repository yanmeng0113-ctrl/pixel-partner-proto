extends RefCounted
## The coat slug, never a pet ID, is the unit of collection. The existing
## dex remains the capture ledger. Encounters only store the first sighting.

# Chapter visitors complement the five combat species. No extra combat RNG.
const TRAILS := {
	"park": ["goldfish:goldfish", "cat:orange", "dog:bichon", "cat:black", "dog:frenchie",
		"cat:cow", "dog:golden", "cat:blue", "cat:white"],
	"field": ["dog:shiba", "cat:tabby", "dog:yellowlab", "cat:orangewhite", "dog:bordercollie",
		"cat:calico", "dog:dalmatian", "cat:bluewhite", "dog:blacklab"],
	"forest": ["koi:koi", "cat:silvertabby", "dog:husky", "cat:tortoiseshell",
		"dog:bernese", "cat:siamese", "dog:chocolab", "cat:ragdoll"],
}

static func key_for(pet: Dictionary) -> String:
	return "%s:%s" % [pet.get("species", ""), pet.get("coat", "")]

static func known(key: String) -> bool:
	if key.count(":") != 1:
		return false
	for coat in GameData.COATS.get(key.get_slice(":", 0), []):
		if coat.slug == key.get_slice(":", 1):
			return true
	return false

static func valid_records(records: Variant) -> bool:
	if not records is Dictionary:
		return false
	for key in records:
		if not key is String or not known(key):
			return false
		var entry: Variant = records[key]
		if not entry is Dictionary or entry.size() != 2 or not entry.get("source") is String or not entry.get("date") is String:
			return false
		if not entry.source in ["sample", "upload"] and not TRAILS.has(entry.source):
			return false
		if not _valid_date(entry.date):
			return false
	return true

static func _valid_date(date: String) -> bool:
	if not date.match("????-??-??") or not date.replace("-", "").is_valid_int() or date.count("-") != 2:
		return false
	var year := date.left(4).to_int()
	var month := date.substr(5, 2).to_int()
	var day := date.right(2).to_int()
	var leap := year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)
	var days := [31, 29 if leap else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	return year > 0 and month >= 1 and month <= 12 and day >= 1 and day <= days[month - 1]

static func snapshot(save: Dictionary) -> Dictionary:
	var records: Dictionary = save.get("encounters", {})
	var flags: Dictionary = save.get("dex", {})
	var forms := {}
	var evolved := {}
	for pet in save.get("pets", []):
		var key := key_for(pet)
		if not known(key):
			continue
		if int(pet.get("stage", 1)) >= 2:
			evolved[key] = true
		elif forms.has(key):
			continue
		forms[key] = pet
	var lit := {}
	var seen := {}
	var species_seen := {}
	var total := 0
	for species in GameData.COATS:
		for coat in GameData.COATS[species]:
			var key := "%s:%s" % [species, coat.slug]
			total += 1
			if flags.get(key, false) or forms.has(key):
				lit[key] = true
			if lit.has(key) or records.has(key):
				seen[key] = true
				species_seen[species] = true
	return {"lit": lit, "seen": seen, "species_seen": species_seen, "forms": forms,
		"evolved": evolved, "total": total}

# Only mutate a transaction candidate. Legacy ownership is already a
# sighting and must not be assigned a fictitious new place or date.
static func note(save: Dictionary, key: String, source: String, date: String) -> bool:
	if not valid_records({key: {"source": source, "date": date}}) or snapshot(save).seen.has(key):
		return false
	if not save.has("encounters"):
		save["encounters"] = {}
	save.encounters[key] = {"source": source, "date": date}
	return true

# Keep the original lead. If possible the second path previews a
# different innate talent rather than another coat of the same species.
static func options(area: String, seen: Dictionary) -> PackedStringArray:
	var result := PackedStringArray()
	for key in TRAILS.get(area, []):
		if seen.has(key):
			continue
		if result.is_empty():
			result.append(key)
		elif key.get_slice(":", 0) != result[0].get_slice(":", 0):
			return PackedStringArray([result[0], key])
		elif result.size() == 1:
			result.append(key)
	return result

static func visit(save: Dictionary, area: String, date: String, preferred := "") -> String:
	var seen: Dictionary = snapshot(save).seen
	if not preferred.is_empty() and preferred in options(area, seen) and note(save, preferred, area, date):
		return preferred
	for key in TRAILS.get(area, []):
		if not seen.has(key) and note(save, key, area, date):
			return key
	return ""

static func source_name(source: String) -> String:
	for area in GameData.CHAPTERS:
		if area.id == source:
			return area.name
	return "照片" if source == "upload" else "样本"

static func locations(key: String) -> String:
	var areas := PackedStringArray()
	for area in GameData.CHAPTERS:
		if key in TRAILS[area.id]:
			return area.name + " · 可指定挑战或获胜后路遇"
		if key.get_slice(":", 0) in area.wild:
			areas.append(area.name)
	return "、".join(areas) + " · 野外对手"

static func title(key: String) -> String:
	var species := key.get_slice(":", 0)
	var coat := GameData.coat_info(species, key.get_slice(":", 1))
	return "%s · %s" % [GameData.SPECIES[species].name, coat.name]
