extends Node

## 《像素拍档》全局状态与存档（autoload State）
## 存档落 user://save.json（Web 端即 IndexedDB 持久化），重进自动读回。

const SAVE_PATH := "user://save.json"
const SAVE_TMP_PATH := "user://save.json.tmp"
const UPLOAD_DIR := "user://uploads"
const SAVE_VERSION := 1
const EXPORT_FORMAT := "pixel-partner-save"
const DEVICE_SALT_PATH := "user://device_salt.txt"
const SAVE_RESET_BAK_PATH := "user://save-before-reset.json"

var data: Dictionary = {}
var rng := RandomNumberGenerator.new()
var load_warning: String = ""
var save_error: String = ""
var _protect_unbacked_save := false

signal state_changed

func _ready() -> void:
	rng.randomize()
	load_game()

func default_data() -> Dictionary:
	return {
		"version": SAVE_VERSION,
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
	save_error = ""
	_protect_unbacked_save = false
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
	var type_error := _save_schema_error(parsed)
	if type_error != "":
		_fail_load_with_backup("存档字段无效（%s），已备份原文件并使用默认进度。" % type_error)
		return
	data = migrate_save(parsed)
	var warn := _sanitize_pets()
	_sanitize_active_pet()
	_sanitize_commission()
	if warn != "":
		load_warning = warn
		# 清洗后立刻落盘，避免下次启动反复报坏条目
		save_game()

func migrate_save(old_data: Dictionary) -> Dictionary:
	# 版本链：以默认结构为底深合并，再按旧 version 逐步抬到 SAVE_VERSION。
	# 当前仅 v0/缺省 → v1；日后加字段在此追加 case，不要只覆盖 version 数字。
	var incoming: Dictionary = old_data.duplicate(true)
	var from_ver := int(incoming.get("version", 0))
	var merged: Dictionary = _merge_save(default_data(), incoming)
	_normalize_legacy_bools(merged, default_data())
	for pet in merged["pets"]:
		if typeof(pet) == TYPE_DICTIONARY:
			_normalize_legacy_bools(pet, _default_pet_template())
	if from_ver < 1:
		# v0 → v1：补齐 PR #8 起的顶层字段约定；进度已由深合并保留
		pass
	merged["version"] = SAVE_VERSION
	return merged

func _fail_load_with_backup(msg: String) -> void:
	var backed_up := _backup_corrupt_save()
	data = default_data()
	if not backed_up:
		_protect_unbacked_save = true
		load_warning = "原存档未能完整备份，原文件已保留，自动保存已暂停。请腾出空间后重试读取，或导入备份、确认重置。"
		return
	load_warning = msg
	# 仅在原文件完整备份后，才允许默认进度覆盖它。
	save_game()

func _backup_corrupt_save() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var src := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if src == null:
		return false
	var length := src.get_length()
	var raw := src.get_buffer(length)
	src.close()
	if raw.size() != length:
		return false
	var ts := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var bak_path := "user://save-corrupt-%s.json" % ts
	var suffix := 0
	while FileAccess.file_exists(bak_path) or DirAccess.dir_exists_absolute(bak_path):
		suffix += 1
		bak_path = "user://save-corrupt-%s-%d.json" % [ts, suffix]
	if _write_bytes_checked(bak_path, raw) != OK:
		if FileAccess.file_exists(bak_path):
			DirAccess.remove_absolute(bak_path)
		return false
	return true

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

func _saved_number_valid(value: Variant, integer: bool) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	var number := float(value)
	if not is_finite(number):
		return false
	return not integer or (number == floor(number) and abs(number) <= 9007199254740991.0)

func _legacy_bool_valid(value: Variant) -> bool:
	if typeof(value) == TYPE_BOOL:
		return true
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return _saved_number_valid(value, false) and (value == 0 or value == 1)
	if typeof(value) == TYPE_STRING:
		return String(value).strip_edges().to_lower() in ["0", "1", "false", "true", "no", "yes", "n", "y", "off", "on"]
	return false

func _known_types_error(value: Variant, model: Variant, path: String) -> String:
	match typeof(model):
		TYPE_DICTIONARY:
			if typeof(value) != TYPE_DICTIONARY:
				return path
			for key in model:
				if value.has(key):
					var error := _known_types_error(value[key], model[key], path + "." + String(key))
					if error != "":
						return error
		TYPE_ARRAY:
			if typeof(value) != TYPE_ARRAY:
				return path
		TYPE_INT, TYPE_FLOAT:
			if not _saved_number_valid(value, typeof(model) == TYPE_INT):
				return path
		TYPE_BOOL:
			if not _legacy_bool_valid(value):
				return path
		TYPE_STRING:
			if typeof(value) != TYPE_STRING:
				return path
	return ""

func _normalize_legacy_bools(value: Dictionary, model: Dictionary) -> void:
	for key in model:
		if not value.has(key):
			continue
		if typeof(model[key]) == TYPE_BOOL:
			value[key] = _as_bool(value[key])
		elif typeof(model[key]) == TYPE_DICTIONARY and typeof(value[key]) == TYPE_DICTIONARY:
			_normalize_legacy_bools(value[key], model[key])

func _save_schema_error(candidate: Dictionary) -> String:
	var error := _known_types_error(candidate, default_data(), "save")
	if error != "":
		return error
	if candidate.has("version") and (int(candidate["version"]) < 0 or int(candidate["version"]) > SAVE_VERSION):
		return "save.version"
	var commission = candidate.get("commission", {})
	error = _known_types_error(commission, {"date": "", "idx": 0, "next_idx": 0, "done": false, "claimed": false}, "save.commission")
	if error != "":
		return error
	for key in candidate.get("dex", {}):
		if typeof(key) != TYPE_STRING or not _legacy_bool_valid(candidate["dex"][key]):
			return "save.dex"
	var pets_part: Array = candidate.get("pets", [])
	for i in pets_part.size():
		var pet = pets_part[i]
		var prefix := "save.pets[%d]" % i
		error = _known_types_error(pet, _default_pet_template(), prefix)
		if error != "":
			return error
		for skill in pet.get("skills", []):
			if typeof(skill) != TYPE_STRING:
				return prefix + ".skills"
		if pet.has("photo_kind") and pet["photo_kind"] not in ["sample", "upload", "wild"]:
			return prefix + ".photo_kind"
	return ""

func _as_bool(v: Variant) -> bool:
	match typeof(v):
		TYPE_BOOL:
			return v
		TYPE_INT, TYPE_FLOAT:
			return int(v) != 0
		TYPE_STRING:
			var s := String(v).strip_edges().to_lower()
			return s in ["1", "true", "yes", "y", "on"]
		_:
			return false

func _default_pet_template(pid: String = "") -> Dictionary:
	return {
		"id": pid if pid != "" else "pet_recovered",
		"species": "cat",
		"coat": "tabby",
		"name": "未命名",
		"level": 1,
		"xp": 0,
		"float": 1.0,
		"variant": false,
		"stage": 1,
		"bond": 0,
		"skills": [],
		"photo": "",
		"photo_kind": "sample",
		"photo_hash": "",
		"ai_species": "",
		"ai_coat": "",
		"manual_corrected": false,
		"unverified": false,
		"odd_skill_locked": false,
		"voucher": false,
		"guide_evo": false,
		"battles": 0,
		"tendency": {"wild": 0, "spirit": 0, "bond": 0},
		"met_date": "",
	}

func _coat_exists(species: String, slug: String) -> bool:
	for c in GameData.COATS.get(species, []):
		if String(c.get("slug", "")) == slug:
			return true
	return false

func _first_coat(species: String) -> String:
	var arr: Array = GameData.COATS.get(species, [])
	if arr.is_empty():
		return "tabby"
	return String(arr[0].get("slug", "tabby"))

func _sanitize_one_pet(raw: Variant, idx: int) -> Dictionary:
	# 返回空字典表示丢弃该条目
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var p: Dictionary = raw
	var out := _default_pet_template()
	var pid := String(p.get("id", "")).strip_edges()
	if pid == "":
		pid = "pet_recovered_%d" % idx
	out["id"] = pid
	var sp := String(p.get("species", ""))
	if not GameData.SPECIES.has(sp):
		# 物种无效：无法可靠恢复，丢弃
		return {}
	out["species"] = sp
	var coat := String(p.get("coat", ""))
	if not _coat_exists(sp, coat):
		coat = _first_coat(sp)
	out["coat"] = coat
	var nm := String(p.get("name", "")).strip_edges()
	out["name"] = nm if nm != "" else GameData.SPECIES[sp]["name"]
	out["level"] = clampi(int(p.get("level", 1)), 1, 30)
	out["xp"] = maxi(0, int(p.get("xp", 0)))
	out["variant"] = _as_bool(p.get("variant", false))
	# 变异收服 float 可达 1.30；非变异仍限制在 0.85–1.15，避免 sanitize 削弱变异资质
	var fmax := 1.30 if bool(out["variant"]) else 1.15
	out["float"] = clampf(float(p.get("float", 1.0)), 0.85, fmax)
	out["stage"] = 2 if int(p.get("stage", 1)) >= 2 else 1
	out["bond"] = maxi(0, int(p.get("bond", 0)))
	var skills: Array = []
	var raw_skills = p.get("skills", [])
	if typeof(raw_skills) == TYPE_ARRAY:
		for sid in raw_skills:
			var s := String(sid)
			if GameData.LEARNABLE.has(s) and not skills.has(s):
				skills.append(s)
	out["skills"] = skills
	out["photo"] = String(p.get("photo", ""))
	var legacy_kind := "upload" if out["photo"].begins_with(UPLOAD_DIR + "/") else "sample"
	var pk := String(p.get("photo_kind", legacy_kind))
	if pk != "upload" and pk != "sample" and pk != "wild":
		pk = "sample"
	out["photo_kind"] = pk
	out["photo_hash"] = String(p.get("photo_hash", ""))
	out["ai_species"] = String(p.get("ai_species", ""))
	out["ai_coat"] = String(p.get("ai_coat", ""))
	out["manual_corrected"] = _as_bool(p.get("manual_corrected", false))
	out["unverified"] = _as_bool(p.get("unverified", false))
	out["odd_skill_locked"] = _as_bool(p.get("odd_skill_locked", false))
	# 未验证宠：强制无变异（旧档兼容）
	if out["unverified"]:
		out["variant"] = false
		out["float"] = clampf(float(out["float"]), 0.85, 1.15)
		out["odd_skill_locked"] = false
	out["voucher"] = _as_bool(p.get("voucher", false))
	out["guide_evo"] = _as_bool(p.get("guide_evo", false))
	out["battles"] = maxi(0, int(p.get("battles", 0)))
	var tend = p.get("tendency", {})
	var t_out := {"wild": 0, "spirit": 0, "bond": 0}
	if typeof(tend) == TYPE_DICTIONARY:
		t_out["wild"] = maxi(0, int(tend.get("wild", 0)))
		t_out["spirit"] = maxi(0, int(tend.get("spirit", 0)))
		t_out["bond"] = maxi(0, int(tend.get("bond", 0)))
	out["tendency"] = t_out
	out["met_date"] = String(p.get("met_date", ""))
	return out

func _sanitize_pets() -> String:
	var raw_pets = data.get("pets", [])
	if typeof(raw_pets) != TYPE_ARRAY:
		data["pets"] = []
		return "存档中的伙伴列表无效，已清空并保留其余进度。"
	var cleaned: Array = []
	var dropped := 0
	var fixed := 0
	var seen_ids: Dictionary = {}
	# 先预留原始 ID，恢复编号不能抢占后续正常条目的身份。
	var reserved_ids: Dictionary = {}
	for raw in raw_pets:
		if typeof(raw) == TYPE_DICTIONARY and typeof(raw.get("id", "")) == TYPE_STRING:
			var reserved := String(raw.get("id", "")).strip_edges()
			if reserved != "":
				reserved_ids[reserved] = true
	for i in raw_pets.size():
		var before = raw_pets[i]
		var pet := _sanitize_one_pet(before, i)
		if pet.is_empty():
			dropped += 1
			continue
		var pid := String(pet["id"])
		var had_id := String(before.get("id", "")).strip_edges() != ""
		if seen_ids.has(pid) or (not had_id and reserved_ids.has(pid)):
			var suffix: int = i
			var base_id := pid
			pid = "%s_%d" % [base_id, suffix]
			while seen_ids.has(pid) or reserved_ids.has(pid):
				suffix += 1
				pid = "%s_%d" % [base_id, suffix]
			pet["id"] = pid
			fixed += 1
		seen_ids[pid] = true
		# 与清洗前比，字段被纠正则记一次
		if typeof(before) == TYPE_DICTIONARY:
			if String(before.get("species", "")) != String(pet["species"]) \
					or String(before.get("coat", "")) != String(pet["coat"]) \
					or int(before.get("level", 0)) != int(pet["level"]) \
					or int(before.get("stage", 0)) != int(pet["stage"]):
				fixed += 1
		cleaned.append(pet)
	data["pets"] = cleaned
	_rebuild_next_pet_seq()
	if dropped > 0 or fixed > 0:
		var parts: Array = []
		if dropped > 0:
			parts.append("丢弃 %d 条无效伙伴" % dropped)
		if fixed > 0:
			parts.append("已修正部分字段")
		return "存档伙伴数据已清洗（%s）。" % "，".join(parts)
	return ""

func _sanitize_active_pet() -> void:
	var ap := String(data.get("active_pet", ""))
	if ap != "" and not get_pet(ap).is_empty():
		return
	if data["pets"].size() > 0:
		data["active_pet"] = String(data["pets"][0]["id"])
	else:
		data["active_pet"] = ""



func _sanitize_commission() -> void:
	var c = data.get("commission", {})
	if typeof(c) != TYPE_DICTIONARY:
		data["commission"] = {}
		return
	if c.is_empty():
		return
	var idx := int(c.get("idx", 0))
	if idx < 0 or idx >= GameData.COMMISSIONS.size():
		c["idx"] = 0
	c["done"] = _as_bool(c.get("done", false))
	c["claimed"] = _as_bool(c.get("claimed", false))
	c["date"] = String(c.get("date", ""))
	data["commission"] = c

func _write_bytes_checked(path: String, raw: PackedByteArray) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(raw)
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	# 检查短写，不能把部分 JSON 或照片当成成功提交。
	if FileAccess.get_file_as_bytes(path) != raw:
		return ERR_FILE_CANT_WRITE
	return OK

func _replace_save_file() -> Error:
	# Godot rename 支持覆盖文件；失败时绝不能先删除旧存档再重试。
	return DirAccess.rename_absolute(SAVE_TMP_PATH, SAVE_PATH)

func _save_data(candidate: Dictionary, explicit_replace: bool = false) -> bool:
	save_error = ""
	if _protect_unbacked_save and not explicit_replace:
		save_error = "原损坏存档尚未完整备份，自动保存已暂停，原文件未改动。请重试读取，或导入备份、确认重置。"
		return false
	if _write_bytes_checked(SAVE_TMP_PATH, JSON.stringify(candidate).to_utf8_buffer()) != OK:
		if FileAccess.file_exists(SAVE_TMP_PATH):
			DirAccess.remove_absolute(SAVE_TMP_PATH)
		save_error = "无法写入完整临时存档，原存档未改动。请重试或导出备份。"
		return false
	if _replace_save_file() != OK:
		DirAccess.remove_absolute(SAVE_TMP_PATH)
		save_error = "存档替换失败，原存档未改动。请重试或导出备份。"
		return false
	return true

func save_game() -> bool:
	var saved := _save_data(data)
	emit_signal("state_changed")
	return saved

func device_salt() -> String:
	# 本机固定盐：重置存档不清除，用于同一照片稳定资质
	if FileAccess.file_exists(DEVICE_SALT_PATH):
		var f := FileAccess.open(DEVICE_SALT_PATH, FileAccess.READ)
		if f:
			var s := f.get_as_text().strip_edges()
			f.close()
			if s != "":
				return s
	var rng2 := RandomNumberGenerator.new()
	rng2.randomize()
	var s2 := "%d_%d" % [rng2.randi(), Time.get_unix_time_from_system()]
	var wf := FileAccess.open(DEVICE_SALT_PATH, FileAccess.WRITE)
	if wf:
		wf.store_string(s2)
		wf.close()
	return s2

func seed_from_photo_hash(photo_hash: String) -> int:
	var material := photo_hash + "|" + device_salt()
	var h := 0
	for i in material.length():
		h = ((h << 5) - h + material.unicode_at(i)) & 0x7fffffff
	if h == 0:
		h = 1
	return h

func find_pet_by_photo_hash(photo_hash: String) -> Dictionary:
	if photo_hash == "":
		return {}
	for p in data.get("pets", []):
		if typeof(p) == TYPE_DICTIONARY and String(p.get("photo_hash", "")) == photo_hash:
			return p
	return {}

func find_pet_by_photo_ref(photo_ref: String) -> Dictionary:
	if photo_ref == "":
		return {}
	for p in data.get("pets", []):
		if typeof(p) == TYPE_DICTIONARY and String(p.get("photo", "")) == photo_ref:
			return p
	return {}

func reset_game(clear_uploads: bool = false) -> void:
	# 清空前备份原存档（重置确认后可见）；不清除 device_salt
	if FileAccess.file_exists(SAVE_PATH):
		var src := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if src:
			var raw := src.get_buffer(src.get_length())
			src.close()
			var bak := FileAccess.open(SAVE_RESET_BAK_PATH, FileAccess.WRITE)
			if bak:
				bak.store_buffer(raw)
				bak.close()
	var candidate := default_data()
	if _save_data(candidate, true):
		data = candidate
		_protect_unbacked_save = false
		load_warning = ""
		if clear_uploads:
			_clear_uploads()
	emit_signal("state_changed")

func _clear_uploads() -> void:
	var da := DirAccess.open(UPLOAD_DIR)
	if da == null:
		return
	da.list_dir_begin()
	var n := da.get_next()
	while n != "":
		if n != "." and n != "..":
			da.remove(n)
		n = da.get_next()
	da.list_dir_end()

func list_upload_files() -> Array:
	var out: Array = []
	var da := DirAccess.open(UPLOAD_DIR)
	if da == null:
		return out
	da.list_dir_begin()
	var n := da.get_next()
	while n != "":
		if n != "." and n != ".." and not da.current_is_dir():
			out.append(n)
		n = da.get_next()
	da.list_dir_end()
	return out

func export_bundle() -> Dictionary:
	# JSON 进度 + 已上传照片（base64），供换设备/换域名前备份
	var uploads: Dictionary = {}
	for name in list_upload_files():
		var path := UPLOAD_DIR + "/" + String(name)
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			continue
		var raw := f.get_buffer(f.get_length())
		f.close()
		uploads[String(name)] = Marshalls.raw_to_base64(raw)
	return {
		"format": EXPORT_FORMAT,
		"version": SAVE_VERSION,
		"exported_at": Time.get_datetime_string_from_system(),
		"save": data.duplicate(true),
		"uploads": uploads,
	}

func _image_bytes_valid(raw: PackedByteArray) -> bool:
	var image := Image.new()
	if raw.size() >= 3 and raw[0] == 0xff and raw[1] == 0xd8 and raw[2] == 0xff:
		return image.load_jpg_from_buffer(raw) == OK and not image.is_empty()
	if raw.size() >= 8 and raw.slice(0, 8) == PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]):
		return image.load_png_from_buffer(raw) == OK and not image.is_empty()
	if raw.size() >= 12 and raw.slice(0, 4).get_string_from_ascii() == "RIFF" and raw.slice(8, 12).get_string_from_ascii() == "WEBP":
		return image.load_webp_from_buffer(raw) == OK and not image.is_empty()
	return false

func _upload_name_valid(name: String) -> bool:
	return name != "" and name == name.get_file() and not name.contains("..") and not name.contains("\\") and not name.contains(":")

func _base64_valid(encoded: String) -> bool:
	if encoded == "" or encoded.length() % 4 != 0:
		return false
	var padding := 0
	for i in encoded.length():
		var ch := encoded.unicode_at(i)
		if ch == 61:
			padding += 1
			if i < encoded.length() - 2 or padding > 2:
				return false
		elif padding > 0 or not ((ch >= 65 and ch <= 90) or (ch >= 97 and ch <= 122) or (ch >= 48 and ch <= 57) or ch == 43 or ch == 47):
			return false
	return true

func _import_reference_error(candidate: Dictionary, images: Dictionary) -> String:
	for pet in candidate["pets"]:
		var photo := String(pet["photo"])
		if pet["photo_kind"] == "upload":
			var name := photo.trim_prefix(UPLOAD_DIR + "/")
			if photo != UPLOAD_DIR + "/" + name or not _upload_name_valid(name) or not images.has(name):
				return "伙伴「%s」缺少有效的上传照片。" % pet["name"]
		elif photo != "":
			var name := photo.trim_prefix("res://samples/")
			if photo != "res://samples/" + name or not _upload_name_valid(name) or not ResourceLoader.exists(photo, "Texture2D"):
				return "伙伴「%s」的样本照片引用无效。" % pet["name"]
	return ""

func _new_import_photo_path(raw: PackedByteArray) -> String:
	# 文件名长度固定，反复导入不会不断加前缀；后缀与已验证的图像格式一致。
	var extension := "jpg" if raw[0] == 0xff else ("png" if raw[0] == 137 else "webp")
	var stem := "import_%d_%d" % [Time.get_ticks_usec(), rng.randi()]
	var path := UPLOAD_DIR + "/" + stem + "." + extension
	while FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		stem += "n"
		path = UPLOAD_DIR + "/" + stem + "." + extension
	return path

func _remove_import_files(paths: Array) -> void:
	for path in paths:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

func import_bundle(bundle: Dictionary) -> bool:
	save_error = ""
	if typeof(bundle.get("format")) != TYPE_STRING or bundle["format"] != EXPORT_FORMAT:
		save_error = "不是《像素拍档》存档包。"
		return false
	if bundle.has("version") and (not _saved_number_valid(bundle["version"], true) or int(bundle["version"]) < 0 or int(bundle["version"]) > SAVE_VERSION):
		save_error = "存档包版本无效或比当前游戏更新，已取消导入。"
		return false
	if bundle.has("exported_at") and typeof(bundle["exported_at"]) != TYPE_STRING:
		save_error = "存档包导出时间格式无效，已取消导入。"
		return false
	var save_part = bundle.get("save", null)
	if typeof(save_part) != TYPE_DICTIONARY:
		save_error = "存档包缺少进度数据。"
		return false
	var schema_error := _save_schema_error(save_part)
	if schema_error != "":
		save_error = "存档字段无效（%s），已取消导入，原进度未改动。" % schema_error
		return false
	var ups = bundle.get("uploads", {})
	if typeof(ups) != TYPE_DICTIONARY:
		save_error = "存档包照片列表无效，已取消导入。"
		return false
	var images: Dictionary = {}
	for key in ups:
		if typeof(key) != TYPE_STRING or not _upload_name_valid(key) or typeof(ups[key]) != TYPE_STRING:
			save_error = "存档包照片名称或编码无效，已取消导入。"
			return false
		if not _base64_valid(ups[key]):
			save_error = "存档包照片编码无效，已取消导入。"
			return false
		var raw := Marshalls.base64_to_raw(ups[key])
		if not _image_bytes_valid(raw):
			save_error = "存档包中的照片「%s」不是有效图片，已取消导入。" % key
			return false
		images[key] = raw
	# 清洗只借用内部方法；在任何 I/O 与通知前恢复当前状态。
	var old_data: Dictionary = data
	data = migrate_save(save_part)
	var warn := _sanitize_pets()
	_sanitize_active_pet()
	_sanitize_commission()
	_sanitize_inventory_types()
	var candidate: Dictionary = data
	data = old_data
	var reference_error := _import_reference_error(candidate, images)
	if reference_error != "":
		save_error = reference_error + "已取消导入，原进度未改动。"
		return false
	# 以不可变的新文件名暂存；JSON 提交前绝不覆盖或删除旧照片。
	if not images.is_empty() and DirAccess.make_dir_recursive_absolute(UPLOAD_DIR) != OK:
		save_error = "无法创建照片目录，已取消导入。"
		return false
	var written: Array = []
	var remapped: Dictionary = {}
	var previous_files := list_upload_files()
	for name in images:
		var path := _new_import_photo_path(images[name])
		written.append(path)
		if _write_bytes_checked(path, images[name]) != OK:
			_remove_import_files(written)
			save_error = "无法写入完整照片「%s」，已取消导入，原进度与原照片未改动。" % name
			return false
		remapped[UPLOAD_DIR + "/" + name] = path
	for pet in candidate["pets"]:
		if pet["photo_kind"] == "upload":
			pet["photo"] = remapped[pet["photo"]]
	if not _save_data(candidate, true):
		_remove_import_files(written)
		return false
	# 唯一提交点：旧 JSON 与旧照片在此前始终可用。
	data = candidate
	_protect_unbacked_save = false
	# 成功提交后再回收旧文件，避免反复导入/导出复制出指数增长的孤立照片。
	for previous in previous_files:
		DirAccess.remove_absolute(UPLOAD_DIR + "/" + String(previous))
	load_warning = warn
	save_error = ""
	emit_signal("state_changed")
	return true

func _sanitize_inventory_types() -> void:
	var inv = data.get("inventory", {})
	if typeof(inv) != TYPE_DICTIONARY:
		data["inventory"] = {"meat": 0, "grass": 0, "mix": 0, "book": 0, "evo_mat": 0}
		return
	for k in ["meat", "grass", "mix", "book", "evo_mat"]:
		var v = inv.get(k, 0)
		if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
			inv[k] = maxi(0, int(v))
		else:
			inv[k] = 0
	data["inventory"] = inv

func _inventory_types_valid(inv) -> bool:
	if typeof(inv) != TYPE_DICTIONARY:
		return false
	for k in ["meat", "grass", "mix", "book", "evo_mat"]:
		var v = inv.get(k, 0)
		if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
			return false
	return true

func _inventory_sane() -> bool:
	return _inventory_types_valid(data.get("inventory", {}))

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

func alloc_pet_id() -> String:
	_rebuild_next_pet_seq()
	var n := int(data.get("next_pet_seq", 1))
	var pid := "pet_%d" % n
	while not get_pet(pid).is_empty():
		n += 1
		pid = "pet_%d" % n
	data["next_pet_seq"] = n + 1
	return pid

func _rebuild_next_pet_seq() -> void:
	var max_n := 0
	for p in data.get("pets", []):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var pid := String(p.get("id", ""))
		if pid.begins_with("pet_"):
			var tail := pid.substr(4)
			if tail.is_valid_int():
				max_n = maxi(max_n, int(tail))
	var cur := int(data.get("next_pet_seq", 1))
	data["next_pet_seq"] = maxi(cur, max_n + 1)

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

func commission_idx_for_date(date_str: String) -> int:
	# 由日期字符串稳定映射，保证「明日约定」与次日 ensure 一致
	var h := 0
	for i in date_str.length():
		h = ((h << 5) - h + date_str.unicode_at(i)) & 0x7fffffff
	return int(h % GameData.COMMISSIONS.size())

func tomorrow_str() -> String:
	return _next_calendar_date(today_str())

func _next_calendar_date(date: String) -> String:
	# 对本地日期做日历运算，不把当前 UTC 时刻误当成本地游戏日。
	var day := Time.get_unix_time_from_datetime_string(date + "T12:00:00")
	var d := Time.get_date_dict_from_unix_time(day + 86400)
	return "%04d-%02d-%02d" % [d["year"], d["month"], d["day"]]

func ensure_commission() -> Dictionary:
	var c: Dictionary = data.get("commission", {})
	var today := today_str()
	var next_idx := commission_idx_for_date(_next_calendar_date(today))
	if c.get("date", "") != today:
		var idx: int = commission_idx_for_date(today)
		c = {"date": today, "idx": idx, "next_idx": next_idx, "done": false, "claimed": false}
		data["commission"] = c
		save_game()
	elif c.get("next_idx", -1) != next_idx:
		# 升级后纠正旧预告，但保留今天的任务、完成及领奖状态。
		c["next_idx"] = next_idx
		data["commission"] = c
		save_game()
	return c

func commission_matches(pet: Dictionary) -> bool:
	if bool(pet.get("unverified", false)):
		return false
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
