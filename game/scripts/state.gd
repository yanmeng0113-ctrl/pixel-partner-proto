extends Node

const Outing = preload("res://scripts/pet_outing.gd")
const Journal = preload("res://scripts/field_journal.gd")
const Growth = preload("res://scripts/partner_growth.gd")
const Appearance = preload("res://scripts/appearance.gd")

## 《像素拍档》全局状态与存档（autoload State）
## 存档落 user://save.json（Web 端即 IndexedDB 持久化），重进自动读回。

const SAVE_PATH := "user://save.json"
const SAVE_TMP_PATH := "user://save.json.tmp"
const SAVE_BAK_PATH := "user://save.json.bak"
const UPLOAD_DIR := "user://uploads"
const SAVE_VERSION := 1
const EXPORT_FORMAT := "pixel-partner-save"
const DEVICE_SALT_PATH := "user://device_salt.txt"
const SAVE_RESET_BAK_PATH := "user://save-before-reset.json"

var data: Dictionary = {}
var rng := RandomNumberGenerator.new()
var load_warning: String = ""
var save_error: String = ""
var import_write_attempted := false
var _recovery_backup_pending: bool = false
var _corrupt_save_pending: bool = false
var _rescue_pending := false
var web_backup_limited := false
const MAX_RESCUE_CHARS := 3500000
const MAX_RESCUE_PHOTOS := 2400000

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
		"legacy_areas": false,
		"guide_done": false,
		"commission": {},
		"dex": {},
		"next_pet_seq": 1,
	}

# IndexedDB can be discarded in its entirety, including the ordinary .bak.
# Keep only the currently referenced photos in an independent, local-only slot.
func _read_rescue() -> String:
	if not OS.has_feature("web"):
		return ""
	var text = JavaScriptBridge.eval("window.ppLocalRecovery?.read() || ''", true)
	return text if typeof(text) == TYPE_STRING else ""

func _write_rescue(text: String) -> bool:
	return JavaScriptBridge.eval("window.ppLocalRecovery?.write(%s) === true" % JSON.stringify(text), true) == true

func _mirror_save() -> void:
	if not OS.has_feature("web") or pets().is_empty():
		return
	var previous := save_error
	var packet := _rescue_packet()
	save_error = previous
	web_backup_limited = packet.is_empty() or not _write_rescue(packet)

func _rescue_packet() -> String:
	var bundle := export_bundle(MAX_RESCUE_PHOTOS)
	if bundle.is_empty() or bundle.save.pets.is_empty():
		return ""
	var raw := JSON.stringify(bundle)
	if raw.length() > MAX_RESCUE_CHARS:
		return ""
	return raw.sha256_text() + "\n" + raw

func _restore_rescue(text: String) -> void:
	if text.is_empty():
		return
	load_warning = "本机备份无法读取，请导入已导出的存档。"
	if text.length() < 66 or text.length() > MAX_RESCUE_CHARS + 65 or text[64] != "\n":
		return
	var raw := text.substr(65)
	if raw.sha256_text() != text.left(64):
		return
	var bundle = JSON.parse_string(raw)
	if typeof(bundle) != TYPE_DICTIONARY or not _import_schema_valid(bundle) or bundle.save.get("pets", []).is_empty():
		return
	if import_bundle(bundle, true):
		load_warning = "已从本机备份恢复伙伴与进度。" + load_warning
	else:
		_rescue_pending = true
		load_warning = "本机备份仍保留。请重新打开游戏重试，或导入存档。"

func _clear_rescue() -> void:
	if OS.has_feature("web"):
		web_backup_limited = not _write_rescue("")

func load_game() -> void:
	_rescue_pending = false
	load_warning = ""
	save_error = ""
	_recovery_backup_pending = false
	_corrupt_save_pending = false
	# 平台不支持覆盖 rename 时，旧档会暂时保留为 .bak。替换/恢复中断仍能在下次启动读回。
	var source_path := SAVE_PATH
	var recovering_backup := not FileAccess.file_exists(SAVE_PATH) and FileAccess.file_exists(SAVE_BAK_PATH)
	if recovering_backup:
		source_path = SAVE_BAK_PATH
		# A prior process may have archived the corrupt primary but not this backup.
		# Rebuild the preservation gate before migration can discard recovery material.
		_recovery_backup_pending = true
	if not FileAccess.file_exists(source_path):
		data = default_data()
		_restore_rescue(_read_rescue())
		return
	var read := _read_save_file(source_path)
	if read.has("error"):
		if recovering_backup:
			_use_defaults_preserving_recovery("备份存档" + read["error"])
		else:
			_fail_load_with_backup("存档" + read["error"])
		return
	_load_parsed_save(read["data"], recovering_backup)
	if not recovering_backup and load_warning.is_empty():
		_mirror_save()

func _read_save_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "暂时无法读取。"}
	var json := JSON.new()
	var result := json.parse(file.get_as_text())
	file.close()
	if result != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {"error": "无法解析。"}
	if not _json_tree_valid(json.data) or not _save_schema_valid(json.data):
		return {"error": "字段类型无效。"}
	return {"data": json.data}

func _load_parsed_save(parsed: Dictionary, recovering_backup: bool) -> void:
	data = migrate_save(parsed)
	var warn := _sanitize_pets()
	_sanitize_active_pet()
	_sanitize_commission()
	if recovering_backup:
		if save_game():
			load_warning = "上次保存中断，已从备份恢复原进度。" + warn
		elif _corrupt_save_pending or _recovery_backup_pending:
			load_warning = "已从备份读取原进度。原始文件仍保留，暂停自动保存。请重试或导出备份。" + warn
		else:
			load_warning = "已从备份读取原进度，但仍无法写入存档，请先导出备份。" + warn
	elif warn != "":
		load_warning = warn
		# 清洗后立刻落盘，避免下次启动反复报坏条目
		save_game()

func _use_defaults_preserving_recovery(reason: String) -> void:
	data = default_data()
	_recovery_backup_pending = true
	if _archive_recovery_backup():
		load_warning = reason + "原始备份已单独保留，当前使用默认进度；可导入已导出的存档包。"
	else:
		load_warning = reason + "原始备份仍保留，暂停自动保存；可重试保存或导出当前进度。"

func _archive_recovery_backup() -> bool:
	if not _recovery_backup_pending:
		return true
	if not FileAccess.file_exists(SAVE_BAK_PATH):
		_recovery_backup_pending = false
		return true
	# Keep the fixed recovery source until a new primary is committed. Moving it
	# away here would lose automatic recovery if writing the new primary then fails.
	var src := FileAccess.open(SAVE_BAK_PATH, FileAccess.READ)
	if src == null:
		return false
	var size := src.get_length()
	var raw := src.get_buffer(size)
	var read_error := src.get_error()
	src.close()
	if read_error != OK or raw.size() != size:
		return false
	# Publish only a verified complete copy, never a partial recovery archive.
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var prefix := "save-recovery-" + stamp
	var name := prefix + ".json"
	var suffix := 1
	while (FileAccess.file_exists("user://" + name) or DirAccess.dir_exists_absolute("user://" + name)
			or FileAccess.file_exists("user://" + name + ".tmp") or DirAccess.dir_exists_absolute("user://" + name + ".tmp")):
		name = prefix + "-" + str(suffix) + ".json"
		suffix += 1
	var staging_name := name + ".tmp"
	var staging_path := "user://" + staging_name
	if not _write_bytes_checked(staging_path, raw):
		DirAccess.remove_absolute(staging_path)
		return false
	var staged := FileAccess.open(staging_path, FileAccess.READ)
	if staged == null:
		DirAccess.remove_absolute(staging_path)
		return false
	var copy_complete := staged.get_length() == raw.size() and staged.get_buffer(raw.size()) == raw
	var copy_error := staged.get_error()
	staged.close()
	if not copy_complete or copy_error != OK:
		DirAccess.remove_absolute(staging_path)
		return false
	if _rename_save_file(staging_name, name) != OK:
		DirAccess.remove_absolute(staging_path)
		return false
	_recovery_backup_pending = false
	return true

func migrate_save(old_data: Dictionary) -> Dictionary:
	# 版本链：以默认结构为底深合并，再按旧 version 逐步抬到 SAVE_VERSION。
	# 当前仅 v0/缺省 → v1；日后加字段在此追加 case，不要只覆盖 version 数字。
	var incoming: Dictionary = old_data.duplicate(true)
	var from_ver := int(incoming.get("version", 0))
	var merged: Dictionary = _merge_save(default_data(), incoming)
	# Existing players already had access to all three areas. Preserve that
	# access through subsequent saves and exports, including a later import.
	if not incoming.has("legacy_areas") and not merged["pets"].is_empty():
		merged["legacy_areas"] = true
	if from_ver < 1:
		# v0 → v1：补齐 PR #8 起的顶层字段约定；进度已由深合并保留
		pass
	merged["version"] = SAVE_VERSION
	return merged

func _fail_load_with_backup(reason: String) -> void:
	_corrupt_save_pending = true
	# A remaining rolling backup may be the only recoverable progress. Preserve it
	# independently too, before a new primary can replace save.json.bak.
	_recovery_backup_pending = FileAccess.file_exists(SAVE_BAK_PATH)
	if _recovery_backup_pending:
		var backup := _read_save_file(SAVE_BAK_PATH)
		if backup.has("data"):
			_load_parsed_save(backup["data"], true)
			load_warning = reason + load_warning
			return
	data = default_data()
	var saved := save_game()
	if _corrupt_save_pending:
		load_warning = reason + "原始存档仍保留，暂停自动保存；可重试保存或导入已有存档包。"
	elif _recovery_backup_pending:
		load_warning = reason + "原始存档已单独保留，但恢复备份尚未单独保留，暂停自动保存；请重试。"
	elif not saved:
		load_warning = reason + "原始存档已单独保留，但当前进度尚未写入，请重试保存或导出备份。"
	else:
		load_warning = reason + "原始存档已单独保留，当前使用默认进度；可导入已有存档包。"

func _backup_corrupt_save() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	# Moving the original preserves every byte even when it cannot be read, and
	# avoids treating a short/failed copy as a completed independent backup.
	var ts := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var prefix := "save-corrupt-" + ts
	var name := prefix + ".json"
	var suffix := 1
	while FileAccess.file_exists("user://" + name) or DirAccess.dir_exists_absolute("user://" + name):
		name = prefix + "-" + str(suffix) + ".json"
		suffix += 1
	if _rename_save_file("save.json", name) != OK:
		return false
	_corrupt_save_pending = false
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
		"appearance": {},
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
	var raw_nm := String(p.get("name", "")).strip_edges()
	var nm := ""
	for i in raw_nm.length():
		var ch_code := raw_nm.unicode_at(i)
		if ch_code < 32 or ch_code == 127:
			continue
		nm += String.chr(ch_code)
		if nm.length() >= 64:
			break
	nm = nm.strip_edges()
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
				if skills.size() >= 3:
					break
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
	out["appearance"] = Appearance.clean(p.get("appearance"), sp)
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
	if not Outing.valid(data):
		data.erase("outing")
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
	# JSON numbers load as floats. A dictionary comparison with tomorrow's
	# integer index would otherwise trigger an unnecessary save on every boot.
	if c.has("next_idx"):
		c["next_idx"] = int(c["next_idx"])
	c["done"] = _as_bool(c.get("done", false))
	c["claimed"] = _as_bool(c.get("claimed", false))
	c["date"] = String(c.get("date", ""))
	data["commission"] = c

func save_game() -> bool:
	# 先写临时文件；覆盖前先备份旧档，确认新档就位后再清理备份。
	save_error = ""
	if _rescue_pending:
		save_error = "本机备份尚未恢复，请重新打开游戏重试。"
		return false
	var had_pending_archive := _corrupt_save_pending or _recovery_backup_pending
	# Keep this gate in every save path, not just load_game: home/commission
	# refreshes can autosave immediately after a failed recovery attempt.
	if _corrupt_save_pending and not _backup_corrupt_save():
		save_error = "无法单独保留原始存档，本次未写入新进度。请重试保存，原文件未改动。"
		emit_signal("state_changed")
		return false
	if not _archive_recovery_backup():
		save_error = "无法单独保留原始备份，本次未写入新进度。请重试保存，原文件未改动。"
		emit_signal("state_changed")
		return false
	if had_pending_archive:
		load_warning = "原始异常存档已单独保留，可导入已有的存档包。"
	var save_text := JSON.stringify(data)
	if not _write_bytes_checked(SAVE_TMP_PATH, save_text.to_utf8_buffer()):
		save_error = "临时存档未完整写入，原进度未替换。请重试或导出备份。"
		emit_signal("state_changed")
		return false
	var da := DirAccess.open("user://")
	if da == null:
		save_error = "无法访问存档目录，请重试或导出备份。"
		emit_signal("state_changed")
		return false
	var had_old := FileAccess.file_exists(SAVE_PATH)
	if had_old:
		# 备份旧档（覆盖写）
		var src := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if src == null:
			save_error = "无法读取旧存档做备份，已中止替换以保护进度。"
			emit_signal("state_changed")
			return false
		var old_size := src.get_length()
		var raw := src.get_buffer(old_size)
		var read_error := src.get_error()
		src.close()
		if read_error != OK or raw.size() != old_size:
			save_error = "旧存档未完整读取，已中止替换以保护进度。"
			emit_signal("state_changed")
			return false
		if not _write_bytes_checked(SAVE_BAK_PATH, raw):
			save_error = "旧存档备份未完整写入，已中止替换以保护进度。"
			emit_signal("state_changed")
			return false
	var renamed := _rename_save_file("save.json.tmp", "save.json")
	if renamed != OK and had_old:
		# 不能覆盖时移动旧档，不删除旧档再尝试写回。每一步失败仍保留完整旧文件。
		# 刚写好的备份可以移除：此时旧文件仍在 SAVE_PATH，只有 rename 成功才改变其位置。
		if da.remove("save.json.bak") != OK or _rename_save_file("save.json", "save.json.bak") != OK:
			save_error = "无法安全替换存档，旧进度仍保留。请重试或导出备份。"
			emit_signal("state_changed")
			return false
		renamed = _rename_save_file("save.json.tmp", "save.json")
		if renamed != OK:
			# 恢复也是 rename，不用可能再次短写的覆盖写。即使恢复失败，load_game 仍会读取 .bak。
			var restored := _rename_save_file("save.json.bak", "save.json")
			save_error = "存档替换失败，旧进度已恢复，请重试。" if restored == OK else "存档替换失败，旧进度保留在备份中；请导出备份或重新打开游戏。"
			emit_signal("state_changed")
			return false
	if renamed != OK:
		save_error = "存档替换失败，原进度未改动。请重试或导出备份。"
		emit_signal("state_changed")
		return false
	# 新档就位后再删备份
	if FileAccess.file_exists(SAVE_BAK_PATH):
		da.remove("save.json.bak")
	if OS.has_feature("web"):
		_mirror_save()
		var path := ProjectSettings.globalize_path(SAVE_PATH)
		JavaScriptBridge.eval("window.ppConfirmSave(%s, %s, %s)" % [
			JSON.stringify(path), JSON.stringify(save_text.sha256_text()), JSON.stringify(_web_photo_hashes())
		], true)
	emit_signal("state_changed")
	return true

func _web_photo_hashes() -> Variant:
	var hashes := {}
	for pet in pets():
		if pet.get("photo_kind") != "upload":
			continue
		var path := String(pet.get("photo", ""))
		var name := path.get_file()
		if name.is_empty() or name.contains("..") or path != UPLOAD_DIR + "/" + name or not FileAccess.file_exists(path):
			return null # Refuse to confirm an incomplete save.
		var absolute := ProjectSettings.globalize_path(path)
		if not hashes.has(absolute):
			hashes[absolute] = FileAccess.get_sha256(path)
	return hashes

func _write_bytes_checked(path: String, raw: PackedByteArray) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(raw)
	f.flush()
	var write_error := f.get_error()
	var complete := f.get_length() == raw.size()
	f.close()
	return write_error == OK and complete

func _rename_save_file(from_name: String, to_name: String) -> int:
	var da := DirAccess.open("user://")
	return da.rename(from_name, to_name) if da != null else ERR_CANT_OPEN

func commit_transaction(candidate: Dictionary) -> bool:
	# 所有业务字段先在副本修改，只保存一次；失败不暴露候选状态，也不再次保存而吞掉错误。
	# Web 上这是引擎文件系统中的提交，不把同步返回值冒充浏览器 IndexedDB 持久化确认。
	var previous: Dictionary = data
	var signals_were_blocked := is_blocking_signals()
	set_block_signals(true)
	data = candidate.duplicate(true)
	var saved := save_game()
	if not saved:
		var reason := save_error
		data = previous
		save_error = reason if reason != "" else "保存失败，原进度未改动，请重试。"
	set_block_signals(signals_were_blocked)
	if not signals_were_blocked:
		emit_signal("state_changed")
	return saved

func commit_pet_update(pet: Dictionary, inventory_delta: Dictionary = {}, fed: bool = false) -> bool:
	var candidate := data.duplicate(true)
	var found := false
	for i in candidate["pets"].size():
		if String(candidate["pets"][i]["id"]) == String(pet.get("id", "")):
			candidate["pets"][i] = pet.duplicate(true)
			found = true
			break
	if not found:
		save_error = "伙伴记录已变化，请返回小屋后重试。"
		return false
	for key in inventory_delta:
		var amount := int(candidate["inventory"].get(key, 0)) + int(inventory_delta[key])
		if amount < 0:
			save_error = "资源不足，本次操作未扣除任何物品。"
			return false
		candidate["inventory"][key] = amount
	if fed:
		candidate["commission"] = _commission_snapshot(candidate["commission"])
		candidate["commission"]["fed"] = true
	return commit_transaction(candidate)

# Save immediately, including a first opponent that the player later flees.
func record_encounter(key: String, source: String) -> bool:
	if Journal.snapshot(data).seen.has(key):
		return false
	var candidate := data.duplicate(true)
	return Journal.note(candidate, key, source, today_str()) and commit_transaction(candidate)

func commit_capture(pet: Dictionary) -> bool:
	# Admission only. A full or over-capacity roster can still load and grow.
	if pet.get("photo_kind") == "upload" and Growth.progress(data).full:
		save_error = "专属伙伴位已满。已有伙伴都已保留。"
		return false
	var candidate := data.duplicate(true)
	var captured := pet.duplicate(true)
	var is_first: bool = candidate["pets"].is_empty()
	if not get_pet(String(captured.get("id", ""))).is_empty():
		save_error = "伙伴编号已存在，请重新选择照片。"
		return false
	if is_first and not bool(candidate.get("guide_done", false)):
		candidate["inventory"]["evo_mat"] = int(candidate["inventory"].get("evo_mat", 0)) + 20
		captured["guide_evo"] = true
		candidate["guide_done"] = true
	Journal.note(candidate, Journal.key_for(captured), captured.get("photo_kind", "sample"), today_str())
	candidate["pets"].append(captured)
	var captured_id := String(captured["id"])
	if captured_id.begins_with("pet_") and captured_id.substr(4).is_valid_int():
		candidate["next_pet_seq"] = maxi(int(candidate.get("next_pet_seq", 1)), int(captured_id.substr(4)) + 1)
	candidate["active_pet"] = captured["id"]
	candidate["captures"] = int(candidate["captures"]) + 1
	candidate["dex"][String(captured["species"]) + ":" + String(captured["coat"])] = true
	var commission := _commission_snapshot(candidate.get("commission", {}))
	if _matches_commission(captured, commission):
		commission["done"] = true
	candidate["commission"] = commission
	return commit_transaction(candidate)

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

func reset_game(clear_uploads: bool = false) -> bool:
	# Preserve the previous save before committing defaults. Photos are removed last.
	var source := SAVE_PATH if FileAccess.file_exists(SAVE_PATH) else SAVE_BAK_PATH
	if FileAccess.file_exists(source):
		var file := FileAccess.open(source, FileAccess.READ)
		if file == null:
			save_error = "无法读取原存档，已取消重置。"
			return false
		var length := file.get_length()
		var raw := file.get_buffer(length)
		var complete := file.get_error() == OK and raw.size() == length
		file.close()
		var temp := SAVE_RESET_BAK_PATH + ".tmp"
		if not complete or not _write_bytes_checked(temp, raw) or _rename_save_file(temp.get_file(), SAVE_RESET_BAK_PATH.get_file()) != OK:
			DirAccess.remove_absolute(temp)
			save_error = "无法备份原存档，已取消重置。"
			return false
	var pending := _rescue_pending
	_rescue_pending = false
	if not commit_transaction(default_data()):
		_rescue_pending = pending
		return false
	_clear_rescue()
	if clear_uploads and DirAccess.dir_exists_absolute(UPLOAD_DIR):
		var dir := DirAccess.open(UPLOAD_DIR)
		if dir == null:
			save_error = "进度已重置，照片目录未能清理。"
		else:
			for filename in dir.get_files():
				if dir.remove(filename) != OK:
					save_error = "进度已重置，部分照片未能删除。"
	return true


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

func export_bundle(photo_budget: int = -1) -> Dictionary:
	# JSON 进度 + 已上传照片（base64），供换设备/换域名前备份
	var uploads: Dictionary = {}
	# 旧存档、失败的导入和未清图的重置都可能留下照片。只备份当前伙伴。
	for pet in pets():
		if pet.get("photo_kind") != "upload":
			continue
		var path := String(pet.get("photo", ""))
		var name := path.get_file()
		if name.is_empty() or name.contains("..") or path != UPLOAD_DIR + "/" + name or not FileAccess.file_exists(path):
			save_error = "伙伴照片缺失，无法导出完整存档。"
			return {}
		if uploads.has(name):
			continue
		if photo_budget >= 0:
			var photo := FileAccess.open(path, FileAccess.READ)
			if photo == null or photo.get_length() > photo_budget:
				return {}
			photo_budget -= photo.get_length()
			photo.close()
		var raw := FileAccess.get_file_as_bytes(path)
		if not _valid_import_photo(raw):
			save_error = "伙伴照片无法读取，已取消导出。"
			return {}
		uploads[name] = Marshalls.raw_to_base64(raw)
	return {
		"format": EXPORT_FORMAT,
		"version": SAVE_VERSION,
		"exported_at": Time.get_datetime_string_from_system(),
		"save": data.duplicate(true),
		"uploads": uploads,
	}

func _json_tree_valid(value: Variant, depth: int = 0) -> bool:
	# Reject object Variants, non-finite numbers and cyclic/excessively nested input before
	# duplicate(), migration or a cast can raise a script error with candidate data installed.
	if depth > 64:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return true
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			for item in value:
				if not _json_tree_valid(item, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			for key in value:
				if typeof(key) != TYPE_STRING or not _json_tree_valid(value[key], depth + 1):
					return false
			return true
		_:
			return false

func _safe_save_number(value: Variant) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	# JSON/Web round trips use doubles. Keep all numbers later cast to int within the
	# exactly representable range instead of accepting overflow-sized counters.
	return is_finite(float(value)) and absf(float(value)) <= 9007199254740991.0

func _fields_match_schema(values: Dictionary, schema: Dictionary, legacy_bool_fields: Array = []) -> bool:
	for key in schema:
		if not values.has(key):
			continue  # Missing legacy fields are supplied by migration.
		var expected := typeof(schema[key])
		if expected == TYPE_INT or expected == TYPE_FLOAT:
			if not _safe_save_number(values[key]):
				return false
		elif expected == TYPE_BOOL and legacy_bool_fields.has(key):
			# These fields already migrate through _as_bool. Preserve its legacy scalar
			# forms while rejecting containers and unsafe numbers before any cast.
			var actual := typeof(values[key])
			if actual != TYPE_BOOL and actual != TYPE_STRING and not _safe_save_number(values[key]):
				return false
		elif typeof(values[key]) != expected:
			return false
	return true

func _save_schema_valid(save: Dictionary) -> bool:
	var defaults := default_data()
	if not _fields_match_schema(save, defaults):
		return false
	if not _fields_match_schema(save.get("inventory", {}), defaults["inventory"]) or not _fields_match_schema(save.get("pity", {}), defaults["pity"]):
		return false
	if not _fields_match_schema(save.get("commission", {}), {"date": "", "idx": 0, "next_idx": 0, "done": false, "claimed": false, "fed": false, "won": false}, ["done", "claimed"]):
		return false
	if not Journal.valid_records(save.get("encounters", {})) or not Outing.valid(save):
		return false
	for flag in save.get("dex", {}).values():
		if typeof(flag) != TYPE_BOOL:
			return false
	var pet_schema := _default_pet_template()
	for pet in save.get("pets", []):
		if typeof(pet) != TYPE_DICTIONARY or not _fields_match_schema(pet, pet_schema, ["manual_corrected", "unverified", "odd_skill_locked", "voucher", "guide_evo"]):
			return false
		if not _fields_match_schema(pet.get("tendency", {}), pet_schema["tendency"]):
			return false
		for skill in pet.get("skills", []):
			if typeof(skill) != TYPE_STRING:
				return false
	return true

func _import_schema_valid(bundle: Dictionary) -> bool:
	if not _json_tree_valid(bundle):
		return false
	if not _fields_match_schema(bundle, {"format": "", "version": 1, "exported_at": "", "save": {}, "uploads": {}}):
		return false
	if typeof(bundle.get("save")) != TYPE_DICTIONARY or not _save_schema_valid(bundle["save"]):
		return false
	# JSON versions can be floats. Missing versions mean legacy v0, but do not
	# let migration silently relabel newer or malformed saves as this version.
	for version in [bundle.get("version", 0), bundle["save"].get("version", 0)]:
		if version < 0 or version > SAVE_VERSION or version != int(version):
			return false
	for name in bundle.get("uploads", {}):
		if name == "" or name.get_file() != name or name.contains("..") or typeof(bundle["uploads"][name]) != TYPE_STRING:
			return false
	return true

func _valid_import_photo(raw: PackedByteArray) -> bool:
	var image := Image.new()
	if raw.size() >= 3 and raw[0] == 0xff and raw[1] == 0xd8 and raw[2] == 0xff:
		return image.load_jpg_from_buffer(raw) == OK and not image.is_empty()
	if raw.size() >= 8 and raw.slice(0, 8) == PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]):
		return image.load_png_from_buffer(raw) == OK and not image.is_empty()
	if raw.size() >= 12 and raw.slice(0, 4).get_string_from_ascii() == "RIFF" and raw.slice(8, 12).get_string_from_ascii() == "WEBP":
		return image.load_webp_from_buffer(raw) == OK and not image.is_empty()
	return false

func _import_photo_reference_valid(pet: Dictionary, uploads: Dictionary) -> bool:
	var path := String(pet.get("photo", ""))
	var name := path.get_file()
	if pet.get("photo_kind") == "upload":
		return path == UPLOAD_DIR + "/" + name and uploads.has(name)
	return path.is_empty() or (path == "res://samples/" + name and ResourceLoader.exists(path, "Texture2D"))

func import_bundle(bundle: Dictionary, restoring: bool = false) -> bool:
	import_write_attempted = false
	# Validate every known field and the complete JSON tree before touching data or photos.
	# Unknown JSON-compatible fields remain allowed for forward-compatible metadata.
	if not _import_schema_valid(bundle):
		save_error = "存档包包含不支持的数据或错误字段类型，已取消导入，原进度与照片未改动。"
		return false
	if String(bundle.get("format", "")) != EXPORT_FORMAT:
		save_error = "不是《像素拍档》存档包。"
		return false
	var save_part: Dictionary = bundle["save"]
	# Partial legacy saves are valid. Metadata alone would migrate to a fresh
	# game and replace the player's entire save, so require actual progress data.
	var has_progress := false
	for key in default_data():
		if key != "version" and save_part.has(key):
			has_progress = true
			break
	if not has_progress:
		save_error = "存档包缺少进度数据。"
		return false
	# 先在副本上校验，不改当前内存/磁盘
	var candidate := migrate_save(save_part.duplicate(true))
	var old_data: Dictionary = data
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
	var ups: Dictionary = bundle.get("uploads", {})
	for pet in staged["pets"]:
		if not _import_photo_reference_valid(pet, ups):
			save_error = "伙伴「%s」的照片引用无效，已取消导入，原进度与照片未改动。" % pet["name"]
			return false
	# 新照片只写到尚未使用的路径。同名但内容不同则改新档引用，绝不覆盖旧照片。
	# JSON 是唯一提交点；提交前中断最多留下未引用的新文件，不会改变旧档引用的照片。
	var created_photos: Array = []
	var photo_paths: Dictionary = {}
	for k in ups.keys():
		var safe := String(k).get_file()
		if safe == "" or safe != String(k) or safe.contains("..") or typeof(ups[k]) != TYPE_STRING:
			discard_uncommitted_photos(created_photos)
			save_error = "存档包包含无效照片条目，已取消导入。"
			return false
		var raw := Marshalls.base64_to_raw(String(ups[k]))
		if not _valid_import_photo(raw):
			discard_uncommitted_photos(created_photos)
			save_error = "存档包中的照片「%s」不是有效图片，已取消导入，原进度与照片未改动。" % safe
			return false
		import_write_attempted = true
		var path := store_photo_without_overwrite(safe, raw, created_photos)
		if path == "":
			discard_uncommitted_photos(created_photos)
			return false
		photo_paths[UPLOAD_DIR + "/" + safe] = path
	for pet in staged["pets"]:
		var old_path := String(pet.get("photo", ""))
		if photo_paths.has(old_path):
			pet["photo"] = photo_paths[old_path]
	var pending := _rescue_pending
	_rescue_pending = false
	import_write_attempted = true
	if not commit_transaction(staged):
		_rescue_pending = pending
		discard_uncommitted_photos(created_photos)
		return false
	# Explicitly replacing progress must not leave an unrelated recovery candidate.
	if pets().is_empty():
		_clear_rescue()
	elif web_backup_limited and not restoring and OS.has_feature("web"):
		_write_rescue("")
	load_warning = warn
	return true

func store_photo_without_overwrite(filename: String, raw: PackedByteArray, created_photos: Array) -> String:
	if filename == "" or filename.get_file() != filename or filename.contains("..") or raw.is_empty():
		save_error = "照片内容或文件名无效，原进度未改动。"
		return ""
	if DirAccess.make_dir_recursive_absolute(UPLOAD_DIR) != OK:
		save_error = "无法创建照片目录，原进度与原照片未改动。"
		return ""
	var path := UPLOAD_DIR + "/" + filename
	var suffix := 0
	var digest := ""
	while FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		if FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(path) == raw:
			return path
		if digest == "":
			var hash_ctx := HashingContext.new()
			hash_ctx.start(HashingContext.HASH_SHA256)
			hash_ctx.update(raw)
			digest = hash_ctx.finish().hex_encode().substr(0, 16)
		var extension := filename.get_extension()
		var ending := ("." + extension) if extension != "" else ""
		var numbered := ("-" + str(suffix)) if suffix > 0 else ""
		path = UPLOAD_DIR + "/" + filename.get_basename() + "-" + digest + numbered + ending
		suffix += 1
	# 路径已经确认不存在，因此仅删除本轮新建文件即可回滚，不涉及旧照片。
	created_photos.append(path)
	if not _write_photo_file(path, raw):
		save_error = "照片「%s」未完整写入，原进度与原照片未改动，请重试。" % filename
		return ""
	return path

func _write_photo_file(path: String, raw: PackedByteArray) -> bool:
	return _write_bytes_checked(path, raw)

func discard_uncommitted_photos(created_photos: Array) -> void:
	for path in created_photos:
		DirAccess.remove_absolute(String(path))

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

func get_pet(pid: String, source: Dictionary = {}) -> Dictionary:
	for p in source.get("pets", data["pets"]):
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

func set_active(pid: String) -> bool:
	if get_pet(pid).is_empty():
		save_error = "找不到这只伙伴。"
		return false
	if data.get("active_pet") == pid:
		return true
	var candidate := data.duplicate(true)
	candidate["active_pet"] = pid
	return commit_transaction(candidate)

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

func _next_date(date: String) -> String:
	# Advance a local calendar date, independent of time zone and DST.
	return Time.get_date_string_from_unix_time(Time.get_unix_time_from_datetime_string(date) + 86400)

func tomorrow_str() -> String:
	return _next_date(today_str())


func ensure_commission() -> Dictionary:
	var previous: Dictionary = data.get("commission", {})
	var c := _commission_snapshot(previous)
	if c != previous:
		data["commission"] = c
		save_game()
	return c

func _commission_snapshot(previous: Dictionary) -> Dictionary:
	var date := today_str()
	var c := previous.duplicate(true)
	if c.get("date", "") != date:
		c = {"date": date, "idx": commission_idx_for_date(date), "done": false, "claimed": false}
	c["next_idx"] = commission_idx_for_date(_next_date(date))
	return c

func claim_commission(date: String) -> bool:
	var c := _commission_snapshot(data.get("commission", {}))
	if c["date"] != date or not c.get("done", false) or c.get("claimed", false):
		save_error = "当前没有可领取的委托奖励。"
		return false
	var candidate := data.duplicate(true)
	c["claimed"] = true
	candidate["commission"] = c
	candidate["inventory"]["evo_mat"] += 2
	var pet := get_pet(String(active_pet().get("id", "")), candidate)
	if not pet.is_empty():
		pet["bond"] += 10
		pet["tendency"]["spirit"] += 1
	return commit_transaction(candidate)


func commission_matches(pet: Dictionary) -> bool:
	return _matches_commission(pet, ensure_commission())

func _matches_commission(pet: Dictionary, c: Dictionary) -> bool:
	if bool(pet.get("unverified", false)):
		return false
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
