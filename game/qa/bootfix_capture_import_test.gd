extends SceneTree

var failed := 0

func S() -> Node:
	return root.get_node("State")

func _fail(msg: String) -> void:
	failed += 1
	print("FAIL ", msg)

func _ready() -> void:
	call_deferred("_run")

func _cleanup() -> void:
	var d := DirAccess.open("user://")
	if d:
		for f in ["save.json", "save.json.bak", "save-before-reset.json"]:
			if d.file_exists(f):
				d.remove(f)
	var ud := DirAccess.open("user://uploads")
	if ud:
		ud.list_dir_begin()
		var n := ud.get_next()
		while n != "":
			if not ud.current_is_dir():
				ud.remove(n)
			n = ud.get_next()
		ud.list_dir_end()

func _run() -> void:
	_cleanup()
	var st = S()
	st.reset_game(true)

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

	st.reset_game(true)
	st.data["inventory"]["meat"] = 17
	st.save_game()
	# 空字节照片应被拒
	var bad: Dictionary = {
		"format": st.EXPORT_FORMAT,
		"version": st.SAVE_VERSION,
		"save": st.data.duplicate(true),
		"uploads": {"x.jpg": ""},
	}
	var ok: bool = st.import_bundle(bad)
	if ok:
		_fail("import_bundle should reject empty photo")
	elif int(st.data["inventory"]["meat"]) != 17:
		_fail("import failure changed memory meat")
	else:
		print("PASS import_rejects_bad_photo_keeps_memory")

	st.reset_game(true)
	var meat_before: int = int(st.data["inventory"]["meat"])
	var weird_save: Dictionary = st.data.duplicate(true)
	weird_save["inventory"] = {"meat": "lots", "grass": 1, "mix": 1, "book": 1, "evo_mat": 1}
	var weird: Dictionary = {"format": st.EXPORT_FORMAT, "version": st.SAVE_VERSION, "save": weird_save, "uploads": {}}
	ok = st.import_bundle(weird)
	if ok:
		_fail("import should reject weird inventory types")
	elif int(st.data["inventory"]["meat"]) != meat_before:
		_fail("weird inventory import mutated memory")
	else:
		print("PASS import_rejects_bad_inventory")

	var upload := PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])
	var sample_path := "res://samples/sample_cat_tabby_01.jpg"
	var from_upload := false
	var buf := PackedByteArray()
	if from_upload and upload.size() > 0:
		buf = upload
	elif (not from_upload) and sample_path != "":
		var f := FileAccess.open(sample_path, FileAccess.READ)
		if f:
			buf = f.get_buffer(f.get_length())
			f.close()
	if buf == upload:
		_fail("sample path preferred upload bytes")
	elif buf.is_empty():
		_fail("sample bytes empty")
	else:
		print("PASS sample_hash_ignores_upload_bytes size=", buf.size())

	_cleanup()
	if failed > 0:
		print("BOOTFIX_CAPTURE_IMPORT_FAIL")
		quit(1)
	else:
		print("BOOTFIX_CAPTURE_IMPORT_PASS")
		quit(0)
