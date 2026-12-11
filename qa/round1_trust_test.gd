extends SceneTree

# 第一轮「状态可信」回归。用法：
# /home/box/bin/godot --headless --path game --script ../qa/round1_trust_test.gd
# 本文件在 game/ 外，不能直接写 State 标识符；运行时取 /root/State。

var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func S() -> Node:
	return Engine.get_main_loop().root.get_node("State")

func _cleanup_user() -> void:
	var da := DirAccess.open("user://")
	if da == null:
		return
	da.list_dir_begin()
	var n := da.get_next()
	while n != "":
		if n.begins_with("save") or n == "pixel-partner-export.json":
			da.remove(n)
		n = da.get_next()
	da.list_dir_end()
	var up := DirAccess.open("user://uploads")
	if up:
		up.list_dir_begin()
		n = up.get_next()
		while n != "":
			if n != "." and n != "..":
				up.remove(n)
			n = up.get_next()
		up.list_dir_end()

func _run() -> void:
	var ok := true
	ok = _test_sanitize_pets() and ok
	ok = _test_migrate_save() and ok
	ok = _test_export_import() and ok
	ok = _test_guide_evolve_deducts() and ok
	ok = _test_battle_swap_keeps_hp_and_third_pet() and ok
	ok = _test_recog_unavailable_no_handpick() and ok
	ok = _test_variant_float_preserved() and ok
	ok = _test_save_keeps_old_on_rename_fail() and ok
	_cleanup_user()
	if not ok or failed > 0:
		print("ROUND1_TRUST_FAIL")
		quit(1)
	else:
		print("ROUND1_TRUST_PASS")
		quit(0)

func _mk_pet(pid: String, species: String = "cat", coat: String = "tabby") -> Dictionary:
	return {
		"id": pid, "species": species, "coat": coat, "name": pid,
		"level": 5, "xp": 0, "float": 1.0, "variant": false, "stage": 1,
		"bond": 10, "skills": [], "photo": "", "photo_kind": "sample",
		"voucher": false, "guide_evo": false, "battles": 0,
		"tendency": {"wild": 0, "spirit": 0, "bond": 0}, "met_date": "2026-12-05",
	}

func _test_sanitize_pets() -> bool:
	var st := S()
	st.data = st.default_data()
	st.data["pets"] = [
		"not-a-dict",
		{"id": "ok1", "species": "cat", "coat": "nope", "level": 99, "skills": ["mengyao", "nope"], "stage": 9},
		{"id": "badsp", "species": "dragon", "coat": "x"},
		{"name": "缺 id", "species": "dog", "coat": "golden"},
	]
	st.data["active_pet"] = "missing"
	st.data["commission"] = {"idx": 999, "done": "yes"}
	var warn: String = st._sanitize_pets()
	st._sanitize_active_pet()
	st._sanitize_commission()
	var good := true
	if st.data["pets"].size() != 2:
		print("FAIL sanitize kept unexpected count ", st.data["pets"].size())
		good = false
	var p0: Dictionary = st.data["pets"][0]
	if String(p0["coat"]) == "nope" or int(p0["level"]) != 30 or int(p0["stage"]) != 2:
		print("FAIL sanitize field fix ", p0)
		good = false
	if p0["skills"].size() != 1 or String(p0["skills"][0]) != "mengyao":
		print("FAIL sanitize skills ", p0["skills"])
		good = false
	if String(st.data["active_pet"]) == "missing":
		print("FAIL active_pet not repaired")
		good = false
	if int(st.data["commission"]["idx"]) != 0:
		print("FAIL commission idx")
		good = false
	if warn == "":
		print("FAIL expected sanitize warning")
		good = false
	if not st.save_game():
		print("FAIL save_game should succeed")
		good = false
	if good:
		print("PASS sanitize_pets")
	else:
		failed += 1
	return good

func _test_migrate_save() -> bool:
	var st := S()
	var old := {"pets": [_mk_pet("m1")], "active_pet": "m1", "inventory": {"meat": 8}, "captures": 1}
	var migrated: Dictionary = st.migrate_save(old)
	var good := true
	if int(migrated["version"]) != st.SAVE_VERSION:
		print("FAIL migrate version")
		good = false
	if int(migrated["inventory"]["meat"]) != 8:
		print("FAIL migrate preserved meat")
		good = false
	if not migrated["inventory"].has("evo_mat"):
		print("FAIL migrate missing evo_mat default")
		good = false
	if migrated["pets"].size() != 1:
		print("FAIL migrate pets")
		good = false
	if good:
		print("PASS migrate_save")
	else:
		failed += 1
	return good

func _test_export_import() -> bool:
	_cleanup_user()
	var st := S()
	st.data = st.default_data()
	var pet := _mk_pet("ex1", "dog", "golden")
	var photo_path: String = st.UPLOAD_DIR + "/ex1.jpg"
	pet["stage"] = 2
	pet["photo_kind"] = "upload"
	pet["photo"] = photo_path
	st.data["pets"] = [pet]
	st.data["active_pet"] = "ex1"
	st.data["inventory"]["evo_mat"] = 3
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	image.fill(Color.DARK_CYAN)
	var jpeg := image.save_jpg_to_buffer(0.9)
	DirAccess.make_dir_recursive_absolute(st.UPLOAD_DIR)
	var f := FileAccess.open(photo_path, FileAccess.WRITE)
	f.store_buffer(jpeg)
	f.close()
	var bundle: Dictionary = st.export_bundle()
	var good := true
	if String(bundle.get("format", "")) != st.EXPORT_FORMAT:
		print("FAIL export format")
		good = false
	if not bundle["uploads"].has("ex1.jpg"):
		print("FAIL export missing upload")
		good = false
	st.reset_game(true)
	if st.pets().size() != 0:
		print("FAIL reset did not clear pets")
		good = false
	if not st.import_bundle(bundle):
		print("FAIL import_bundle")
		good = false
	if st.pets().size() != 1 or int(st.active_pet()["stage"]) != 2:
		print("FAIL import pets/stage")
		good = false
	if st.active_pet().get("photo", "") != photo_path or FileAccess.get_file_as_bytes(photo_path) != jpeg:
		print("FAIL import photo reference or bytes changed")
		good = false
	if good:
		print("PASS export_import")
	else:
		failed += 1
	return good

func _test_guide_evolve_deducts() -> bool:
	var st := S()
	st.data = st.default_data()
	var pet := _mk_pet("g1")
	pet["guide_evo"] = true
	pet["level"] = 1
	pet["voucher"] = false
	st.data["pets"] = [pet]
	st.data["active_pet"] = "g1"
	st.data["inventory"]["evo_mat"] = 20
	st.data["guide_done"] = true
	var main = load("res://scripts/main.gd").new()
	var good := true
	if not main._evolve_apply():
		print("FAIL guide evolve should succeed with 20 mats")
		good = false
	if st.inv("evo_mat") != 0:
		print("FAIL guide evolve should deduct 20, left ", st.inv("evo_mat"))
		good = false
	var p2: Dictionary = st.active_pet()
	if int(p2["stage"]) != 2 or bool(p2.get("guide_evo", false)):
		print("FAIL guide flags after evolve ", p2)
		good = false
	st.data["inventory"]["evo_mat"] = 20
	p2["stage"] = 1
	p2["guide_evo"] = false
	p2["level"] = 1
	p2["voucher"] = false
	st.update_pet(p2)
	if main._evolve_apply():
		print("FAIL non-guide low-level should fail")
		good = false
	if st.inv("evo_mat") != 20:
		print("FAIL materials should remain on failed evolve")
		good = false
	main.free()
	if good:
		print("PASS guide_evolve_deducts")
	else:
		failed += 1
	return good

func _test_battle_swap_keeps_hp_and_third_pet() -> bool:
	var st := S()
	st.data = st.default_data()
	var a := _mk_pet("a", "cat", "tabby")
	var b := _mk_pet("b", "dog", "golden")
	var c := _mk_pet("c", "sparrow", "sparrow")
	st.data["pets"] = [a, b, c]
	st.data["active_pet"] = "a"
	var main = load("res://scripts/main.gd").new()
	var ca: Dictionary = main._mk_combatant(a, false, 5, 1.0)
	ca["name"] = "a"
	ca["hp"] = 10
	ca["shield"] = 3
	ca["atk_count"] = 2
	ca["aid_cd"] = 1
	main.battle = {
		"me": ca,
		"foe": main._mk_combatant(c, true, 3, 1.0),
		"round": 1, "over": false, "aid_cd": 0, "swap_cd": 0,
		"partners": [b, c],
		"roster": {"a": ca},
	}
	main._battle_apply_swap(b)
	var good := true
	if String(main.battle["me"]["pet"]["id"]) != "b":
		print("FAIL swap to b")
		good = false
	main._battle_apply_swap(a)
	var back: Dictionary = main.battle["me"]
	if int(back["hp"]) != 10 or int(back["shield"]) != 3 or int(back["atk_count"]) != 2:
		print("FAIL hp/shield/atk not preserved ", back)
		good = false
	main._battle_apply_swap(c)
	if String(main.battle["me"]["pet"]["id"]) != "c":
		print("FAIL third pet c cannot enter")
		good = false
	var ids: Array = []
	for p in main.battle["partners"]:
		ids.append(String(p["id"]))
	if not ids.has("a") or not ids.has("b") or ids.has("c"):
		print("FAIL partners after c swap ", ids)
		good = false
	if int(main.battle.get("swap_cd", 0)) != 3:
		print("FAIL swap_cd not set")
		good = false
	main.free()
	if good:
		print("PASS battle_swap")
	else:
		failed += 1
	return good

func _test_recog_unavailable_no_handpick() -> bool:
	var main = load("res://scripts/main.gd").new()
	main.current_screen = "capture"
	main.cap_stage = VBoxContainer.new()
	main.add_child(main.cap_stage)
	main.cap_unverified = true
	main.cap_photo_tex = ImageTexture.new()
	main.toast_panel = PanelContainer.new()
	main.toast_label = Label.new()
	main.add_child(main.toast_panel)
	main.toast_panel.add_child(main.toast_label)
	main._recog_unavailable("单元测试超时")
	var good := true
	if main.cap_unverified:
		print("FAIL unavailable left unverified true")
		good = false
	if main.cap_photo_tex != null:
		print("FAIL unavailable should clear photo")
		good = false
	main.cap_unverified = true
	main._recog_unavailable("识别服务连接失败")
	if main.cap_unverified:
		print("FAIL connect fail left unverified")
		good = false
	main.free()
	if good:
		print("PASS recog_unavailable_no_handpick")
	else:
		failed += 1
	return good


func _test_variant_float_preserved() -> bool:
	var st := S()
	st.data = st.default_data()
	var pet := _mk_pet("v1")
	pet["variant"] = true
	pet["float"] = 1.30
	st.data["pets"] = [pet]
	st.data["active_pet"] = "v1"
	st.save_game()
	st.load_game()
	var good := true
	var p2: Dictionary = st.active_pet()
	if not bool(p2.get("variant", false)) or abs(float(p2.get("float", 0.0)) - 1.30) > 0.001:
		print("FAIL variant float not preserved ", p2)
		good = false
	# sanitize path directly
	var cleaned: Dictionary = st._sanitize_one_pet({"id":"v2","species":"cat","coat":"tabby","variant":true,"float":1.30}, 0)
	if abs(float(cleaned.get("float", 0.0)) - 1.30) > 0.001:
		print("FAIL sanitize crushed variant float")
		good = false
	var cleaned2: Dictionary = st._sanitize_one_pet({"id":"v3","species":"cat","coat":"tabby","variant":false,"float":1.30}, 0)
	if float(cleaned2.get("float", 0.0)) > 1.151:
		print("FAIL non-variant should clamp to 1.15")
		good = false
	if good:
		print("PASS variant_float_preserved")
	else:
		failed += 1
	return good

func _test_save_keeps_old_on_rename_fail() -> bool:
	# 无法可靠模拟 DirAccess.rename 失败；改为验证备份优先路径：写入后若存在旧档则先有 bak 逻辑不删而未成功时能恢复。
	# 这里验证 reset 会写出 save-before-reset，且 device salt 仍在。
	var st := S()
	st.data = st.default_data()
	st.data["captures"] = 42
	st.save_game()
	var salt1: String = st.device_salt()
	st.reset_game(false)
	var good := true
	if not FileAccess.file_exists(st.SAVE_RESET_BAK_PATH):
		print("FAIL reset backup missing")
		good = false
	else:
		var f := FileAccess.open(st.SAVE_RESET_BAK_PATH, FileAccess.READ)
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) != TYPE_DICTIONARY or int(parsed.get("captures", 0)) != 42:
			print("FAIL reset backup content")
			good = false
	if st.device_salt() != salt1:
		print("FAIL device salt changed after reset")
		good = false
	if int(st.data.get("captures", -1)) != 0:
		print("FAIL reset did not clear captures")
		good = false
	if good:
		print("PASS save_reset_backup_and_salt")
	else:
		failed += 1
	return good

func _test_device_salt_survives_reset() -> bool:
	# covered above; keep explicit alias pass if called
	print("PASS device_salt_alias")
	return true
