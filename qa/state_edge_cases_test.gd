extends SceneTree

# The same production calendar logic is used; only today's date is controlled.
class CalendarState:
	extends "res://scripts/state.gd"
	var local_day := "2026-12-05"
	func today_str() -> String:
		return local_day

var failed := 0
var st: Node

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> bool:
	if not ok:
		failed += 1
		print("FAIL ", label)
	return ok

func _bundle(candidate: Dictionary, uploads: Variant = {}) -> Dictionary:
	return {"format": st.EXPORT_FORMAT, "save": candidate, "uploads": uploads}

func _reject(bundle: Dictionary, label: String) -> bool:
	var before: Dictionary = st.data.duplicate(true)
	var raw := FileAccess.get_file_as_bytes(st.SAVE_PATH)
	var accepted: bool = st.import_bundle(bundle)
	var good := _check(not accepted, label + " rejected")
	good = _check(st.data == before and FileAccess.get_file_as_bytes(st.SAVE_PATH) == raw, label + " preserves progress") and good
	return good

func _pet(pid: String, pet_name: String) -> Dictionary:
	return {"id": pid, "name": pet_name, "species": "cat", "coat": "tabby"}

func _test_schema() -> void:
	var cases := [
		{"version": []}, {"captures": []}, {"battles_won": "one"},
		{"guide_done": {}}, {"active_pet": []}, {"inventory": {"meat": {}}},
		{"pity": {"mat_miss": [], "book_miss": []}}, {"pets": {}},
		{"pets": ["not-a-pet"]}, {"pets": [{"species": "cat", "level": []}]},
		{"pets": [{"species": "cat", "float": INF}]},
		{"pets": [{"species": "cat", "tendency": {"wild": []}}]},
		{"pets": [{"species": "cat", "skills": [{}]}]},
		{"commission": {"idx": []}}, {"commission": {"done": {}}},
		{"commission": {"next_idx": "wrong"}}, {"dex": {"cat:tabby": []}}
	]
	var good := true
	for i in cases.size():
		good = _reject(_bundle(cases[i]), "known schema %d" % i) and good
	good = _reject(_bundle({"version": st.SAVE_VERSION + 1}), "future save version") and good
	good = _reject(_bundle({}, []), "uploads must be dictionary") and good
	if good:
		print("PASS import_known_schema_rejected")
	var legacy := {"pets": [{"id": "pet_7", "species": "cat", "coat": "tabby", "name": "Legacy", "variant": "yes", "float": 1.3}], "active_pet": "pet_7", "inventory": {"meat": 8}, "captures": 1}
	good = _check(st.import_bundle(_bundle(legacy)), "legitimate legacy save imports")
	good = _check(st.get_pet("pet_7")["name"] == "Legacy" and st.inv("meat") == 8 and st.get_pet("pet_7")["variant"] and abs(st.get_pet("pet_7")["float"] - 1.3) < 0.001, "legacy progress and variant preserved") and good
	good = _check(st.alloc_pet_id() == "pet_8", "legacy next ID rebuilt") and good
	if good:
		print("PASS valid_legacy_schema_migration")

func _test_images_and_references() -> void:
	var save: Dictionary = st.default_data()
	var pet := _pet("photo_pet", "Photo")
	pet["photo_kind"] = "upload"
	pet["photo"] = "user://uploads/a.jpg"
	save["pets"] = [pet]
	var good := _reject(_bundle(save, {"a.jpg": Marshalls.raw_to_base64("not-an-image".to_utf8_buffer())}), "non-image base64")
	good = _reject(_bundle(save, {"a.jpg": "%%%="}), "invalid base64") and good
	good = _reject(_bundle(save), "missing upload reference") and good
	var image := Image.create_empty(4, 4, false, Image.FORMAT_RGB8)
	image.fill(Color.BLUE)
	var valid := Marshalls.raw_to_base64(image.save_jpg_to_buffer(0.9))
	good = _reject(_bundle(save, {"../a.jpg": valid}), "unsafe upload path") and good
	pet["photo"] = "user://uploads/../a.jpg"
	good = _reject(_bundle(save, {"a.jpg": valid}), "unsafe pet photo reference") and good
	if good:
		print("PASS import_image_and_reference_guards")
	pet["photo"] = "user://uploads/a.jpg"
	# A real decoder rejection, beyond the cheap signature gate. Native JPEG
	# decode errors are expected only for this one labelled test case.
	var broken := PackedByteArray([255, 216, 255, 224, 0, 16, 74, 70, 73, 70])
	if _reject(_bundle(save, {"a.jpg": Marshalls.raw_to_base64(broken)}), "damaged JPEG"):
		print("PASS import_rejects_damaged_jpeg")
	var sample := _pet("sample_pet", "Sample")
	sample["photo_kind"] = "sample"
	sample["photo"] = "res://samples/sample_cat_tabby_01.jpg"
	var sample_save := {"pets": [sample], "active_pet": "sample_pet"}
	good = _check(ResourceLoader.exists(sample["photo"], "Texture2D"), "real sample texture fixture exists")
	good = _check(st.import_bundle(_bundle(sample_save)), "valid imported texture reference accepted") and good
	good = _check(st.active_pet()["photo"] == sample["photo"], "sample reference preserved on import") and good
	sample["photo"] = "res://samples/does_not_exist.jpg"
	good = _reject(_bundle(sample_save), "missing sample texture rejected") and good
	if good:
		print("PASS imported_sample_resource_reference")

func _test_ids() -> void:
	var arrangements := [["pet_1", "pet_1_2", "pet_1"], ["pet_1", "pet_1", "pet_1_1"], ["", "pet_recovered_0", "pet_recovered_0_0"]]
	var good := true
	for ids in arrangements:
		var incoming: Dictionary = st.default_data()
		for i in ids.size():
			incoming["pets"].append(_pet(ids[i], "Pet-%d" % i))
		incoming["active_pet"] = ids[1]
		good = _check(st.import_bundle(_bundle(incoming)), "duplicate IDs import with repair") and good
		var seen := {}
		for pet in st.pets():
			good = _check(not seen.has(pet["id"]), "all repaired IDs unique") and good
			seen[pet["id"]] = true
		# Later original IDs must retain their identity, even if a generated name would collide.
		if ids[2] != ids[0]:
			good = _check(st.pets()[2]["id"] == ids[2], "reserve later original ID") and good
		var second: Dictionary = st.pets()[1].duplicate(true)
		var third: Dictionary = st.pets()[2].duplicate(true)
		st.set_active(third["id"])
		good = _check(st.active_pet()["name"] == "Pet-2", "third ID selects third pet") and good
		third["name"] = "ThirdEdited"
		st.update_pet(third)
		good = _check(st.pets()[1] == second, "editing third does not modify second") and good
		st.load_game()
		good = _check(st.get_pet(third["id"])["name"] == "ThirdEdited", "unique identity survives reload") and good
	if good:
		print("PASS duplicate_id_repair_preserves_identity")

func _test_calendar() -> void:
	var clock := CalendarState.new()
	var pairs := {"2026-12-05": "2026-12-06", "2026-12-31": "2027-01-01", "2024-02-28": "2024-02-29", "2024-02-29": "2024-03-01", "2026-02-28": "2026-03-01", "2026-04-30": "2026-05-01"}
	var good := true
	for day in pairs:
		clock.local_day = day
		good = _check(clock.tomorrow_str() == pairs[day], "local calendar tomorrow " + day) and good
	clock.local_day = "2026-12-05"
	clock.data = clock.default_data()
	clock.data["commission"] = {"date": clock.local_day, "idx": 2, "next_idx": 999, "done": true, "claimed": true}
	var today := clock.ensure_commission().duplicate(true)
	var expected := clock.commission_idx_for_date("2026-12-06")
	good = _check(today["next_idx"] == expected and today["idx"] == 2 and today["done"] and today["claimed"], "repair cached forecast without resetting today's claim") and good
	clock.load_game()
	good = _check(clock.data["commission"]["next_idx"] == expected and clock.data["commission"]["claimed"], "corrected forecast persists") and good
	clock.local_day = "2026-12-06"
	var tomorrow := clock.ensure_commission()
	good = _check(tomorrow["idx"] == today["next_idx"] and not tomorrow["done"] and not tomorrow["claimed"], "forecast matches actual next day") and good
	clock.free()
	if good:
		print("PASS local_calendar_and_cached_forecast")

func _test_bad_schema_on_load() -> void:
	var raw := JSON.stringify({"captures": 17, "pity": {"mat_miss": []}})
	var file := FileAccess.open(st.SAVE_PATH, FileAccess.WRITE)
	file.store_string(raw)
	file.close()
	st.load_game()
	var found := false
	var dir := DirAccess.open("user://")
	for name in dir.get_files():
		if name.begins_with("save-corrupt-") and FileAccess.get_file_as_string("user://" + name) == raw:
			found = true
	if _check(found and st.load_warning != "" and typeof(st.data["pity"]["mat_miss"]) == TYPE_INT, "typed corrupt save backed up before recovery"):
		print("PASS bad_schema_load_backup")

func _run() -> void:
	print("STATE_EDGE_CASES_START engine=", Engine.get_version_info().string, " user=", OS.get_user_data_dir())
	st = load("res://scripts/state.gd").new()
	st.data = st.default_data()
	st.save_game()
	_test_schema()
	_test_images_and_references()
	_test_ids()
	_test_calendar()
	_test_bad_schema_on_load()
	st.free()
	if failed == 0:
		print("STATE_EDGE_CASES_PASS")
		quit(0)
	else:
		print("STATE_EDGE_CASES_FAIL count=", failed)
		quit(1)
