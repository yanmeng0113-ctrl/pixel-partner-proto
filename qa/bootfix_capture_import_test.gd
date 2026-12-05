extends SceneTree

var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func S() -> Node:
	return Engine.get_main_loop().root.get_node("State")

func _fail(msg: String) -> void:
	failed += 1
	print("FAIL ", msg)

func _run() -> void:
	print("BOOTFIX_START")
	var st = S()
	st.reset_game(false)
	var p1 := {
		"id": "pet_1", "species": "cat", "coat": "tabby", "name": "旧猫",
		"level": 2, "xp": 0, "float": 1.1, "variant": false, "stage": 1,
		"bond": 0, "skills": [], "photo": "", "photo_kind": "sample",
		"photo_hash": "h_cat", "ai_species": "cat", "ai_coat": "tabby",
		"manual_corrected": false, "voucher": false, "guide_evo": false,
		"battles": 0, "tendency": {"wild": 0, "spirit": 0, "bond": 0},
		"met_date": st.today_str(), "unverified": false, "odd_skill_locked": false,
	}
	st.data["pets"] = [p1]
	st.data["next_pet_seq"] = 1
	st._sanitize_pets()
	var nid: String = st.alloc_pet_id()
	if nid == "pet_1":
		_fail("alloc_pet_id reused pet_1")
	else:
		print("PASS alloc_pet_id_unique ", nid)

	st.reset_game(false)
	st.data["inventory"]["meat"] = 17
	st.save_game()
	var bad: Dictionary = {
		"format": st.EXPORT_FORMAT,
		"version": st.SAVE_VERSION,
		"save": st.data.duplicate(true),
		"uploads": {"x.jpg": ""},
	}
	var ok: bool = st.import_bundle(bad)
	if ok or int(st.data["inventory"]["meat"]) != 17:
		_fail("import empty photo handling meat=%s ok=%s err=%s" % [str(st.data["inventory"]["meat"]), str(ok), st.save_error])
	else:
		print("PASS import_rejects_bad_photo_keeps_memory")

	var meat_before: int = int(st.data["inventory"]["meat"])
	var weird_save: Dictionary = st.data.duplicate(true)
	weird_save["inventory"] = {"meat": "lots", "grass": 1, "mix": 1, "book": 1, "evo_mat": 1}
	var weird: Dictionary = {"format": st.EXPORT_FORMAT, "version": st.SAVE_VERSION, "save": weird_save, "uploads": {}}
	ok = st.import_bundle(weird)
	if ok or int(st.data["inventory"]["meat"]) != meat_before:
		_fail("import weird inventory")
	else:
		print("PASS import_rejects_bad_inventory")

	# 成功导入：与浏览器导出的纯黑猫档同结构；失败路径已确认不改原档
	st.reset_game(false)
	st.data["inventory"]["meat"] = 9
	st.data["inventory"]["evo_mat"] = 1
	st.save_game()
	var meat_guard: int = int(st.data["inventory"]["meat"])
	var good_pet := {
		"id": "pet_1", "species": "cat", "coat": "black", "name": "猫·纯黑",
		"level": 1, "xp": 0, "float": 0.992086309591929, "variant": false, "stage": 1,
		"bond": 0, "skills": [], "photo": "res://samples/sample_cat_black_01.jpg",
		"photo_kind": "sample", "photo_hash": "sample|sample_cat_black_01.jpg",
		"ai_species": "cat", "ai_coat": "black", "manual_corrected": false, "voucher": false,
		"guide_evo": true, "battles": 0, "tendency": {"wild": 0, "spirit": 0, "bond": 0},
		"met_date": st.today_str(), "unverified": false, "odd_skill_locked": false,
	}
	var good_save: Dictionary = st.default_data()
	good_save["pets"] = [good_pet]
	good_save["active_pet"] = "pet_1"
	good_save["next_pet_seq"] = 2
	good_save["captures"] = 1
	good_save["guide_done"] = true
	good_save["inventory"] = {"meat": 3, "grass": 3, "mix": 3, "book": 1, "evo_mat": 20}
	good_save["dex"] = {"cat:black": true}
	var good_bundle := {
		"format": st.EXPORT_FORMAT,
		"version": st.SAVE_VERSION,
		"save": good_save,
		"uploads": {},
	}
	ok = st.import_bundle(good_bundle)
	if not ok:
		_fail("import good black-cat bundle err=%s" % st.save_error)
	elif st.pets().size() != 1:
		_fail("import good pets size")
	elif String(st.active_pet().get("name", "")) != "猫·纯黑":
		_fail("import good name")
	elif String(st.active_pet().get("photo_hash", "")) != "sample|sample_cat_black_01.jpg":
		_fail("import good photo_hash")
	elif int(st.inv("evo_mat")) != 20:
		_fail("import good evo_mat")
	elif int(st.inv("meat")) == meat_guard:
		_fail("import good should replace meat guard")
	else:
		print("PASS import_good_black_cat_bundle")

	# 再验：坏包仍不能覆盖刚导入的进度
	var evo_after: int = int(st.inv("evo_mat"))
	var pets_after: int = st.pets().size()
	ok = st.import_bundle({"format": "nope", "version": 1, "save": {}, "uploads": {}})
	if ok or int(st.inv("evo_mat")) != evo_after or st.pets().size() != pets_after:
		_fail("bad format import mutated state")
	else:
		print("PASS import_bad_format_keeps_progress")

	var f := FileAccess.open("res://samples/sample_cat_tabby_01.jpg", FileAccess.READ)
	if f == null:
		_fail("sample missing")
	else:
		var buf: PackedByteArray = f.get_buffer(f.get_length())
		f.close()
		if buf.is_empty():
			_fail("sample empty")
		else:
			print("PASS sample_readable size=", buf.size())

	if failed > 0:
		print("BOOTFIX_CAPTURE_IMPORT_FAIL")
		quit(1)
	else:
		print("BOOTFIX_CAPTURE_IMPORT_PASS")
		quit(0)
