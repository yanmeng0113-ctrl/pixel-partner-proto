extends SceneTree

# 无头验证存档深合并、坏档备份与原子写入。用法：
# /home/box/bin/godot --headless --path game --script ../qa/save_hardening_test.gd

var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func _cleanup_user_saves() -> void:
	var da := DirAccess.open("user://")
	if da == null:
		return
	da.list_dir_begin()
	var n := da.get_next()
	while n != "":
		if n == "save.json" or n == "save.json.tmp" or n.begins_with("save-corrupt-"):
			da.remove(n)
		n = da.get_next()
	da.list_dir_end()

func _run() -> void:
	var ok := true
	ok = _test_deep_merge() and ok
	ok = _test_corrupt_backup() and ok
	ok = _test_atomic_save() and ok
	_cleanup_user_saves()
	if not ok or failed > 0:
		print("SAVE_HARDENING_FAIL")
		quit(1)
	else:
		print("SAVE_HARDENING_PASS")
		quit(0)

func _state() -> Node:
	var scr = load("res://scripts/state.gd")
	var st: Node = scr.new()
	st.rng.randomize()
	return st

func _test_deep_merge() -> bool:
	var st = _state()
	var base: Dictionary = st.default_data()
	var incoming := {
		"version": 1,
		"pets": [{"id": "p1", "name": "小橘", "species": "cat", "coat": "orange", "level": 4}],
		"active_pet": "p1",
		"inventory": {"meat": 9},
		"captures": 2,
	}
	var merged: Dictionary = st._merge_save(base, incoming)
	var good := true
	if merged["pets"].size() != 1 or String(merged["pets"][0]["name"]) != "小橘":
		print("FAIL merge pets not preserved")
		good = false
	var sanitized: Dictionary = st._sanitize_one_pet({
		"id": "p_cap",
		"name": "a".repeat(80),
		"species": "cat",
		"coat": "orange",
		"skills": ["guwu", "tiebi", "mengyao", "zhiyu", "jifengshan"],
	}, 0)
	if String(sanitized.get("name", "")).length() != 64:
		print("FAIL sanitize pet name cap not enforced")
		good = false
	if sanitized.get("skills", []).size() != 3:
		print("FAIL sanitize pet skills cap not enforced")
		good = false
	if int(merged["inventory"]["meat"]) != 9:
		print("FAIL merge meat not overlaid")
		good = false
	# 缺省键应保留
	if not merged["inventory"].has("evo_mat") or int(merged["inventory"]["evo_mat"]) != 0:
		print("FAIL merge evo_mat default lost")
		good = false
	if not merged["inventory"].has("grass") or int(merged["inventory"]["grass"]) != 3:
		print("FAIL merge grass default lost")
		good = false
	if not merged["pity"].has("mat_miss"):
		print("FAIL merge pity default lost")
		good = false
	if merged["inventory"].has("version") or merged["pity"].has("version") or merged["dex"].has("version"):
		print("FAIL merge leaked version into nested dicts")
		good = false
	if int(merged["captures"]) != 2:
		print("FAIL merge captures")
		good = false
	if String(merged["active_pet"]) != "p1":
		print("FAIL merge active_pet")
		good = false
	# 错误类型不得冲掉嵌套表
	var bad_inv: Dictionary = st._merge_save(st.default_data(), {"inventory": "oops"})
	if typeof(bad_inv["inventory"]) != TYPE_DICTIONARY:
		print("FAIL merge rejects bad inventory type")
		good = false
	if good:
		print("PASS deep_merge")
	else:
		failed += 1
	st.free()
	return good

func _test_corrupt_backup() -> bool:
	var st = _state()
	var user := "user://"
	var da := DirAccess.open(user)
	if da == null:
		print("FAIL cannot open user://")
		failed += 1
		st.free()
		return false
	# 清理旧测试备份
	da.list_dir_begin()
	var n := da.get_next()
	while n != "":
		if n.begins_with("save-corrupt-") or n == "save.json" or n == "save.json.tmp":
			da.remove(n)
		n = da.get_next()
	da.list_dir_end()
	var f := FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string("{not-json")
	f.close()
	st.load_game()
	var good := true
	if st.load_warning == "":
		print("FAIL corrupt load did not set warning")
		good = false
	if st.data["pets"].size() != 0:
		print("FAIL corrupt load should use default pets")
		good = false
	var found_bak := false
	da.list_dir_begin()
	n = da.get_next()
	while n != "":
		if n.begins_with("save-corrupt-") and n.ends_with(".json"):
			found_bak = true
			var bak := FileAccess.open("user://" + n, FileAccess.READ)
			if bak == null or bak.get_as_text() != "{not-json":
				print("FAIL backup content mismatch")
				good = false
			if bak:
				bak.close()
		n = da.get_next()
	da.list_dir_end()
	if not found_bak:
		print("FAIL no corrupt backup written")
		good = false
	# 坏档处理后应写出干净默认档
	if not FileAccess.file_exists("user://save.json"):
		print("FAIL default save not written after backup")
		good = false
	else:
		var again := FileAccess.open("user://save.json", FileAccess.READ)
		var parsed = JSON.parse_string(again.get_as_text())
		again.close()
		if typeof(parsed) != TYPE_DICTIONARY or int(parsed.get("version", 0)) != 1:
			print("FAIL replacement save is not a clean default")
			good = false
	if good:
		print("PASS corrupt_backup")
		print("WARNING_TEXT=" + st.load_warning)
	else:
		failed += 1
	st.free()
	return good

func _test_atomic_save() -> bool:
	var st = _state()
	st.data = st.default_data()
	st.data["captures"] = 7
	st.data["pets"] = [{"id": "p2", "name": "测试", "species": "cat", "coat": "tabby", "level": 1, "xp": 0, "float": 1.0, "variant": false, "stage": 1, "bond": 0, "skills": [], "photo": "", "photo_kind": "sample", "voucher": false, "guide_evo": false, "battles": 0, "tendency": {"wild": 0, "spirit": 0, "bond": 0}, "met_date": ""}]
	st.save_game()
	var good := true
	if FileAccess.file_exists("user://save.json.tmp"):
		print("FAIL tmp file left after save")
		good = false
	if not FileAccess.file_exists("user://save.json"):
		print("FAIL save.json missing")
		good = false
	else:
		var f := FileAccess.open("user://save.json", FileAccess.READ)
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) != TYPE_DICTIONARY or int(parsed.get("captures", 0)) != 7:
			print("FAIL atomic save content")
			good = false
		if parsed["pets"].size() != 1 or String(parsed["pets"][0]["name"]) != "测试":
			print("FAIL atomic save pets")
			good = false
	# 再 load 确认进度还在
	var st2 = _state()
	st2.load_game()
	if int(st2.data["captures"]) != 7 or st2.data["pets"].size() != 1:
		print("FAIL reload lost progress")
		good = false
	if st2.load_warning != "":
		print("FAIL unexpected warning on good save")
		good = false
	if good:
		print("PASS atomic_save")
	else:
		failed += 1
	st.free()
	st2.free()
	return good
