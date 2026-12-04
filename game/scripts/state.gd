extends Node

## 《像素拍档》全局状态与存档（autoload State）
## 存档落 user://save.json（Web 端即 IndexedDB 持久化），重进自动读回。

const SAVE_PATH := "user://save.json"
const SAVE_TMP_PATH := "user://save.json.tmp"
const UPLOAD_DIR := "user://uploads"
const SAVE_VERSION := 1

var data: Dictionary = {}
var rng := RandomNumberGenerator.new()
var load_warning: String = ""

signal state_changed

func _ready() -> void:
	rng.randomize()
	load_game()

func default_data() -> Dictionary:
	return {
		"version": 1,
		"pets": [],
		"active_pet": "",
		"inventory": {"meat": 3, "grass": 3, "mix": 3, "book": 1, "evo_mat": 0},
		"pity": {"book_miss": 0, "mat_miss": 0},
		"captures": 0,
		"battles": 0,
		"battles_won": 0,
		"guide_done": false,
		"commission": {},
		"dex": {},
		"next_pet_seq": 1,
	}

func load_game() -> void:
	load_warning = ""
	if not FileAccess.file_exists(SAVE_PATH):
		data = default_data()
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		_fail_load_with_backup("存档无法打开，已尝试备份原文件并使用默认进度。")
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail_load_with_backup("存档已损坏，已备份原文件并使用默认进度。")
		return
	data = _merge_save(default_data(), parsed)
	data["version"] = SAVE_VERSION

func _fail_load_with_backup(msg: String) -> void:
	_backup_corrupt_save()
	data = default_data()
	load_warning = msg
	# 备份后再写入一份干净默认档，避免下次启动反复读坏档
	save_game()

func _backup_corrupt_save() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var src := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if src == null:
		return
	var raw := src.get_buffer(src.get_length())
	src.close()
	var ts := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var bak_path := "user://save-corrupt-%s.json" % ts
	var dst := FileAccess.open(bak_path, FileAccess.WRITE)
	if dst == null:
		return
	dst.store_buffer(raw)
	dst.close()

func _merge_save(base: Dictionary, incoming: Dictionary) -> Dictionary:
	# 以当前版本默认结构为底，按键深合并；字典递归，数组与标量以存档为准，保留玩家进度。
	var out: Dictionary = base.duplicate(true)
	for k in incoming.keys():
		var iv: Variant = incoming[k]
		if not out.has(k):
			out[k] = iv
			continue
		var ov: Variant = out[k]
		if typeof(ov) == TYPE_DICTIONARY:
			if typeof(iv) == TYPE_DICTIONARY:
				out[k] = _merge_save(ov, iv)
			# 类型不对则保留默认，避免把 inventory 等嵌套表冲掉
		elif typeof(ov) == TYPE_ARRAY:
			if typeof(iv) == TYPE_ARRAY:
				out[k] = iv
		else:
			out[k] = iv
	return out

func save_game() -> void:
	# 先写临时文件再替换，尽量原子写入
	var f := FileAccess.open(SAVE_TMP_PATH, FileAccess.WRITE)
	if f == null:
		emit_signal("state_changed")
		return
	f.store_string(JSON.stringify(data))
	f.flush()
	f.close()
	var da := DirAccess.open("user://")
	if da:
		var renamed := da.rename("save.json.tmp", "save.json")
		if renamed != OK:
			# 部分平台 rename 不能覆盖，先删再改名
			if FileAccess.file_exists(SAVE_PATH):
				da.remove("save.json")
			da.rename("save.json.tmp", "save.json")
	emit_signal("state_changed")

func reset_game() -> void:
	data = default_data()
	save_game()

# ---------- 宠物 ----------
func pets() -> Array:
	return data["pets"]

func get_pet(pid: String) -> Dictionary:
	for p in data["pets"]:
		if p["id"] == pid:
			return p
	return {}

func active_pet() -> Dictionary:
	var ap: String = data.get("active_pet", "")
	if ap != "":
		var p := get_pet(ap)
		if not p.is_empty():
			return p
	if data["pets"].size() > 0:
		return data["pets"][0]
	return {}

func add_pet(pet: Dictionary) -> void:
	data["pets"].append(pet)
	if String(data.get("active_pet", "")) == "":
		data["active_pet"] = pet["id"]
	data["captures"] = int(data["captures"]) + 1
	var key: String = pet["species"] + ":" + pet["coat"]
	data["dex"][key] = true
	save_game()

func update_pet(pet: Dictionary) -> void:
	for i in data["pets"].size():
		if data["pets"][i]["id"] == pet["id"]:
			data["pets"][i] = pet
			break
	save_game()

func set_active(pid: String) -> void:
	data["active_pet"] = pid
	save_game()

# ---------- 背包 ----------
func inv(key: String) -> int:
	return int(data["inventory"].get(key, 0))

func inv_add(key: String, n: int) -> void:
	data["inventory"][key] = maxi(0, int(data["inventory"].get(key, 0)) + n)
	save_game()

# ---------- 经验/升级 ----------
func gain_xp(pet: Dictionary, amount: int) -> Array:
	var msgs: Array = []
	var xp: int = int(pet["xp"]) + amount
	var lv: int = int(pet["level"])
	while lv < 30 and xp >= GameData.xp_need(lv):
		xp -= GameData.xp_need(lv)
		lv += 1
		msgs.append("升到 Lv%d！" % lv)
	pet["xp"] = xp
	pet["level"] = lv
	return msgs

# ---------- 委托 ----------
func today_str() -> String:
	var d := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [d["year"], d["month"], d["day"]]

func ensure_commission() -> Dictionary:
	var c: Dictionary = data.get("commission", {})
	if c.get("date", "") != today_str():
		var idx: int = rng.randi_range(0, GameData.COMMISSIONS.size() - 1)
		c = {"date": today_str(), "idx": idx, "done": false, "claimed": false}
		data["commission"] = c
		save_game()
	return c

func commission_matches(pet: Dictionary) -> bool:
	var c := ensure_commission()
	if c.get("done", false):
		return false
	var def: Dictionary = GameData.COMMISSIONS[int(c["idx"])]
	var sp: Dictionary = GameData.SPECIES[pet["species"]]
	match String(def.get("kind", "")):
		"eco":
			return String(sp["eco"]) == String(def["eco"])
		"pattern":
			var coat := GameData.coat_info(pet["species"], pet["coat"])
			return bool(coat.get("pattern", false))
		"species":
			return String(pet["species"]) == String(def["species"])
	return false
