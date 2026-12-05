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
	if from_ver < 1:
		# v0 → v1：补齐 PR #8 起的顶层字段约定；进度已由深合并保留
		pass
	merged["version"] = SAVE_VERSION
	return merged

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
	out["variant"] = bool(p.get("variant", false))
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
	var pk := String(p.get("photo_kind", "sample"))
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
	for i in raw_pets.size():
		var before = raw_pets[i]
		var pet := _sanitize_one_pet(before, i)
		if pet.is_empty():
			dropped += 1
			continue
		var pid := String(pet["id"])
		if seen_ids.has(pid):
			pid = "%s_%d" % [pid, i]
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

func save_game() -> bool:
	# 先写临时文件；覆盖前先备份旧档，确认新档就位后再清理备份。
	save_error = ""
	var f := FileAccess.open(SAVE_TMP_PATH, FileAccess.WRITE)
	if f == null:
		save_error = "无法写入临时存档，请重试或导出备份。"
		emit_signal("state_changed")
		return false
	f.store_string(JSON.stringify(data))
	f.flush()
	f.close()
	var da := DirAccess.open("user://")
	if da == null:
		save_error = "无法访问存档目录，请重试或导出备份。"
		emit_signal("state_changed")
		return false
	var bak_name := "save.json.bak"
	var had_old := FileAccess.file_exists(SAVE_PATH)
	if had_old:
		# 备份旧档（覆盖写）
		var src := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if src == null:
			save_error = "无法读取旧存档做备份，已中止替换以保护进度。"
			emit_signal("state_changed")
			return false
		var raw := src.get_buffer(src.get_length())
		src.close()
		var bak := FileAccess.open("user://" + bak_name, FileAccess.WRITE)
		if bak == null:
			save_error = "无法备份旧存档，已中止替换以保护进度。"
			emit_signal("state_changed")
			return false
		bak.store_buffer(raw)
		bak.flush()
		bak.close()
	var renamed := da.rename("save.json.tmp", "save.json")
	if renamed != OK:
		# 部分平台 rename 不能覆盖：仅在已有备份后才删除旧档再改名
		if had_old:
			da.remove("save.json")
		renamed = da.rename("save.json.tmp", "save.json")
	if renamed != OK:
		# 尝试从备份恢复旧档
		if had_old and FileAccess.file_exists("user://" + bak_name):
			var br := FileAccess.open("user://" + bak_name, FileAccess.READ)
			if br:
				var restored := br.get_buffer(br.get_length())
				br.close()
				var wf := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
				if wf:
					wf.store_buffer(restored)
					wf.close()
		save_error = "存档替换失败，已尝试恢复旧档。请重试或导出备份。"
		emit_signal("state_changed")
		return false
	# 新档就位后再删备份
	if FileAccess.file_exists("user://" + bak_name):
		da.remove(bak_name)
	emit_signal("state_changed")
	return true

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
	data = default_data()
	if clear_uploads:
		_clear_uploads()
	save_game()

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

func import_bundle(bundle: Dictionary) -> bool:
	if String(bundle.get("format", "")) != EXPORT_FORMAT:
		save_error = "不是《像素拍档》存档包。"
		return false
	var save_part = bundle.get("save", null)
	if typeof(save_part) != TYPE_DICTIONARY:
		save_error = "存档包缺少进度数据。"
		return false
	# 先在副本上校验，不改当前内存/磁盘
	var candidate := migrate_save((save_part as Dictionary).duplicate(true))
	var old_data: Dictionary = data.duplicate(true)
	data = candidate
	if not _inventory_types_valid(data.get("inventory", {})):
		data = old_data
		save_error = "存档包资源字段无效，已取消导入，原进度未改动。"
		return false
	var warn := _sanitize_pets()
	_sanitize_active_pet()
	_sanitize_commission()
	_sanitize_inventory_types()
	var staged: Dictionary = data.duplicate(true)
	# 恢复当前内存，等照片暂存与 JSON 都成功后再切换
	data = old_data
	var ups = bundle.get("uploads", {})
	var staging := UPLOAD_DIR + "/_import_staging"
	DirAccess.make_dir_recursive_absolute(staging)
	# 清空暂存目录
	var st_dir := DirAccess.open(staging)
	if st_dir:
		st_dir.list_dir_begin()
		var fn := st_dir.get_next()
		while fn != "":
			if fn != "." and fn != ".." and not st_dir.current_is_dir():
				st_dir.remove(fn)
			fn = st_dir.get_next()
		st_dir.list_dir_end()
	var written: Array = []
	if typeof(ups) == TYPE_DICTIONARY:
		for k in ups.keys():
			var b64 := String(ups[k])
			var raw := Marshalls.base64_to_raw(b64)
			var safe := String(k).get_file()
			if safe == "" or safe.contains(".."):
				continue
			if raw.is_empty():
				_import_cleanup_staging(staging)
				save_error = "存档包中的照片「%s」无法解码，已取消导入。" % safe
				return false
			var path := staging + "/" + safe
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f == null:
				_import_cleanup_staging(staging)
				save_error = "无法写入暂存照片「%s」，已取消导入，原进度与原照片未改动。" % safe
				return false
			f.store_buffer(raw)
			f.close()
			written.append(safe)
	# 提交：先把暂存照片拷到正式目录（覆盖同名），再切换内存并保存
	DirAccess.make_dir_recursive_absolute(UPLOAD_DIR)
	for safe in written:
		var from_path: String = staging + "/" + safe
		var to_path: String = UPLOAD_DIR + "/" + safe
		var raw2 := FileAccess.get_file_as_bytes(from_path)
		var out := FileAccess.open(to_path, FileAccess.WRITE)
		if out == null:
			_import_cleanup_staging(staging)
			data = old_data
			save_error = "无法写入照片「%s」，已取消导入并恢复原进度。" % safe
			return false
		out.store_buffer(raw2)
		out.close()
	data = staged
	if not save_game():
		# JSON 失败：恢复旧内存；照片可能已部分覆盖——尽力从旧档无法回滚二进制时至少恢复进度语义并提示
		data = old_data
		_import_cleanup_staging(staging)
		save_error = "进度文件无法写入，导入已取消。若照片已被部分覆盖，请用备份包重试；当前内存已恢复为导入前进度。"
		# 尝试把旧进度重新落盘
		save_game()
		return false
	_import_cleanup_staging(staging)
	if warn != "":
		load_warning = warn
	save_error = ""
	return true

func _import_cleanup_staging(staging: String) -> void:
	var d := DirAccess.open(staging)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if fn != "." and fn != ".." and not d.current_is_dir():
			d.remove(fn)
		fn = d.get_next()
	d.list_dir_end()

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
	var unix := Time.get_unix_time_from_system() + 86400
	var d := Time.get_date_dict_from_unix_time(int(unix))
	return "%04d-%02d-%02d" % [d["year"], d["month"], d["day"]]

func ensure_commission() -> Dictionary:
	var c: Dictionary = data.get("commission", {})
	if c.get("date", "") != today_str():
		var idx: int = commission_idx_for_date(today_str())
		var next_idx: int = commission_idx_for_date(tomorrow_str())
		c = {"date": today_str(), "idx": idx, "next_idx": next_idx, "done": false, "claimed": false}
		data["commission"] = c
		save_game()
	elif not c.has("next_idx"):
		c["next_idx"] = commission_idx_for_date(tomorrow_str())
		data["commission"] = c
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
