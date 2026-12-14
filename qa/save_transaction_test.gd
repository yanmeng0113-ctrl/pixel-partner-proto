extends SceneTree

# Run with qa/run_godot_tests.py (isolated user directory, official Godot 4.4.1).
# Native file/logic gate only; this does not attest to browser IndexedDB flush completion.
class FaultState:
	extends "res://scripts/state.gd"
	var fail_save := false
	var rescue := ""

	func _read_rescue() -> String:
		return rescue

	func _clear_rescue() -> void:
		rescue = ""

	var photo_calls := 0
	var fail_photo_call := -1
	var rename_calls := 0
	var fail_renames: Array = []
	var short_write_path := ""
	var fail_corrupt_archive := false
	var fail_recovery_archive := false

	func save_game() -> bool:
		if fail_save:
			save_error = "injected JSON commit failure"
			return false
		return super.save_game()

	func _write_photo_file(path: String, raw: PackedByteArray) -> bool:
		photo_calls += 1
		if photo_calls == fail_photo_call:
			return false
		return super._write_photo_file(path, raw)

	func _rename_save_file(from_name: String, to_name: String) -> int:
		rename_calls += 1
		if (fail_corrupt_archive and to_name.begins_with("save-corrupt-")) or (fail_recovery_archive and to_name.begins_with("save-recovery-")):
			return ERR_CANT_CREATE
		if fail_renames.has(rename_calls):
			return ERR_CANT_CREATE
		return super._rename_save_file(from_name, to_name)

	func _write_bytes_checked(path: String, raw: PackedByteArray) -> bool:
		if path == short_write_path:
			super._write_bytes_checked(path, raw.slice(0, mini(3, raw.size())))
			return false
		return super._write_bytes_checked(path, raw)

var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func S() -> Node:
	return root.get_node("State")

func check(condition: bool, message: String) -> void:
	if not condition:
		failed += 1
		print("FAIL ", message)

func pet(pid: String = "pet_1") -> Dictionary:
	var p: Dictionary = S()._default_pet_template(pid)
	p["name"] = "Original"
	p["species"] = "cat"
	p["coat"] = "orange"
	p["guide_evo"] = true
	p["photo_hash"] = "old-photo"
	p["photo"] = "user://uploads/" + pid + ".jpg"
	p["photo_kind"] = "upload"
	return p

func baseline(st: Node, with_pet: bool = true) -> Dictionary:
	st.reset_game(true)
	st.data = st.default_data()
	st.data["inventory"]["evo_mat"] = 20 if with_pet else 0
	if with_pet:
		st.data["pets"] = [pet()]
		st.data["active_pet"] = "pet_1"
		st.data["captures"] = 1
		st.data["guide_done"] = true
		st._rebuild_next_pet_seq()
	check(st.save_game(), "baseline must persist")
	return st.data.duplicate(true)

func saved_bytes(st: Node) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(st.SAVE_PATH)

func same_data(actual: Dictionary, expected: Dictionary) -> bool:
	# JSON numbers load as floats; schema sanitization intentionally restores some to ints.
	return JSON.parse_string(JSON.stringify(actual)) == JSON.parse_string(JSON.stringify(expected))

func block_save(st: Node) -> void:
	if FileAccess.file_exists(st.SAVE_TMP_PATH):
		DirAccess.remove_absolute(st.SAVE_TMP_PATH)
	check(DirAccess.make_dir_absolute(st.SAVE_TMP_PATH) == OK, "create write-failure fixture")

func unblock_save(st: Node) -> void:
	check(DirAccess.remove_absolute(st.SAVE_TMP_PATH) == OK, "remove write-failure fixture")

func _test_appearance_round_trip() -> void:
	var st := FaultState.new()
	var original := baseline(st)
	var edited: Dictionary = st.active_pet().duplicate(true)
	edited["appearance"] = {"eye": "blue", "tone": "deep", "socks": "white", "pattern":"1a".repeat(96), "face":"c7".repeat(54)}
	st.fail_save = true
	check(not st.commit_pet_update(edited) and same_data(st.data, original), "failed style save does not change active pet")
	st.fail_save = false
	check(st.commit_pet_update(edited), "appearance retry succeeds")
	original["pets"][0]["appearance"] = edited["appearance"]
	st.load_game()
	check(same_data(st.data, original), "appearance alone changes on reload, preserving photo, stats and inventory")
	var legacy := edited.duplicate(true)
	legacy.erase("appearance")
	check(st._sanitize_one_pet(legacy, 0).appearance == {}, "pre-customisation saves have original art")
	st.free()
	print("PASS appearance_round_trip")

func _test_care_transactions() -> void:
	var st := S()
	var main: Node = load("res://qa/save_transaction_main.gd").new()
	root.add_child(main)
	main._ensure_screen("petcare")
	main.outing_timer.stop()
	for operation in ["feed", "learn", "evolve"]:
		var before := baseline(st)
		var disk_before := saved_bytes(st)
		block_save(st)
		match operation:
			"feed": main._feed("meat")
			"learn":
				main.show_screen("petcare")
				main._open_trial("mengyao", "pet_1")
				for move in ["guard", "burst", "hit"]:
					main.skill_ring.drill.play(move)
				main.skill_ring._refresh()
				main.skill_ring.accept.pressed.emit()
				check(not main.skill_ring.learned and main.skill_ring.accept.visible and not main.skill_ring.accept.disabled, "failed learn keeps won trial and retry")
			"evolve": check(not main._evolve_apply(), "failed evolution must return false")
		check(st.data == before, operation + " failure must keep all memory fields")
		check(saved_bytes(st) == disk_before, operation + " failure must keep old save bytes")
		check(st.save_error != "", operation + " failure must retain its explanation")
		unblock_save(st)
		match operation:
			"feed":
				main._feed("meat")
				check(st.inv("meat") == 2 and int(st.active_pet()["xp"]) == 6 and int(st.active_pet()["bond"]) == 4, "feed retry deducts and rewards once")
			"learn":
				main.skill_ring.accept.pressed.emit()
				main.skill_ring.accept.pressed.emit()
				check(st.inv("book") == 0 and st.active_pet()["skills"] == ["mengyao"], "learn retry deducts and teaches once")
			"evolve":
				check(main._evolve_apply(), "evolution retry succeeds")
				check(st.inv("evo_mat") == 0 and int(st.active_pet()["stage"]) == 2 and not st.active_pet()["guide_evo"], "evolution commits cost and stage together")
		if operation == "feed":
			check(st.data["commission"].get("fed", false), "daily feeding marked with food deduction")
		var after: Dictionary = st.data.duplicate(true)
		st.load_game()
		check(same_data(st.data, after), operation + " committed state survives reload")
	main.free()
	print("PASS care_transactions_fail_and_retry")

func _test_capture_transaction() -> void:
	var st := S()
	var before := baseline(st, false)
	var disk_before := saved_bytes(st)
	var main: Node = load("res://qa/save_transaction_main.gd").new()
	main.current_screen = "capture"
	main.cap_from_upload = true
	main.cap_keep_btn = Button.new()
	main.add_child(main.cap_keep_btn)
	var img := Image.create_empty(4, 4, false, Image.FORMAT_RGB8)
	img.fill(Color(0.6, 0.3, 0.2))
	main.cap_upload_bytes = img.save_jpg_to_buffer(0.85)
	var p := pet()
	p["photo_hash"] = "new-capture"
	p["photo"] = ""
	block_save(st)
	main._cap_finalize(p, main.cap_session)
	check(st.data == before and saved_bytes(st) == disk_before, "capture failure keeps pets, inventory, dex and guide flags")
	check(st.list_upload_files().is_empty(), "capture failure removes only the new photo")
	check(not main.cap_finalize_busy and not main.cap_keep_btn.disabled and not main.cap_upload_bytes.is_empty(), "capture failure leaves the result ready to retry")
	check(main.current_screen == "capture", "capture failure must not show success home")
	unblock_save(st)
	main._cap_finalize(p, main.cap_session)
	check(st.pets().size() == 1 and st.inv("evo_mat") == 20 and st.data["guide_done"] and st.active_pet()["guide_evo"], "capture retry gives one pet and one guide grant")
	check(st.data["dex"].has("cat:orange") and int(st.data["captures"]) == 1, "capture commits dex and count")
	check(FileAccess.file_exists(String(st.active_pet()["photo"])), "capture commits a readable photo reference")
	var after: Dictionary = st.data.duplicate(true)
	st.load_game()
	check(same_data(st.data, after), "capture rewards and photo reference survive reload")
	main.free()
	print("PASS capture_transaction_fail_retry_and_rewards")

func synthetic_jpeg(color: Color) -> PackedByteArray:
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	image.fill(color)
	return image.save_jpg_to_buffer(0.9)

func _test_import_transaction() -> void:
	var st := FaultState.new()
	var before := baseline(st)
	var old_photo := synthetic_jpeg(Color.DARK_ORANGE)
	var new_photo := synthetic_jpeg(Color.AQUAMARINE)
	DirAccess.make_dir_recursive_absolute(st.UPLOAD_DIR)
	check(st._write_bytes_checked(st.UPLOAD_DIR + "/pet_1.jpg", old_photo), "write old photo fixture")
	var disk_before := saved_bytes(st)
	var incoming := before.duplicate(true)
	incoming["captures"] = 99
	incoming["pets"][0]["name"] = "Incoming"
	var bundle := {"format": st.EXPORT_FORMAT, "save": incoming, "uploads": {"pet_1.jpg": Marshalls.raw_to_base64(new_photo)}}
	st.fail_save = true
	check(not st.import_bundle(bundle), "injected import JSON commit must fail")
	check(st.data == before and saved_bytes(st) == disk_before, "failed import restores exact old progress")
	check(FileAccess.get_file_as_bytes(st.UPLOAD_DIR + "/pet_1.jpg") == old_photo, "failed import must never overwrite old same-name photo")
	check(st.list_upload_files() == ["pet_1.jpg"], "failed import cleans its new alternate photo")
	check(st.save_error == "injected JSON commit failure", "import retains original save failure")
	st.fail_save = false
	st.photo_calls = 0
	st.fail_photo_call = 2
	var partial := bundle.duplicate(true)
	partial["uploads"]["pet_2.jpg"] = Marshalls.raw_to_base64(synthetic_jpeg(Color.DARK_MAGENTA))
	check(not st.import_bundle(partial), "second photo failure aborts import")
	check(st.data == before and saved_bytes(st) == disk_before, "partial photo failure keeps progress")
	check(st.list_upload_files() == ["pet_1.jpg"] and FileAccess.get_file_as_bytes(st.UPLOAD_DIR + "/pet_1.jpg") == old_photo, "partial photo failure cleans new photos and keeps originals")
	st.fail_photo_call = -1
	check(st.import_bundle(bundle), "same-name different-content photo import succeeds")
	var imported_path := String(st.active_pet()["photo"])
	check(imported_path != st.UPLOAD_DIR + "/pet_1.jpg" and FileAccess.get_file_as_bytes(imported_path) == new_photo, "imported pet points to its new photo")
	check(FileAccess.get_file_as_bytes(st.UPLOAD_DIR + "/pet_1.jpg") == old_photo, "successful import also leaves old referenced bytes intact")
	var exported := st.export_bundle()
	check(exported.get("uploads", {}).size() == 1 and not exported["uploads"].has("pet_1.jpg"), "only export the current pet photo, never the previous save's photo")
	st.reset_game(true)
	check(st.import_bundle(exported), "renamed-photo export stays import compatible")
	check(FileAccess.get_file_as_bytes(String(st.active_pet()["photo"])) == new_photo, "export/import round trip preserves the correct animal photo")
	st.free()
	print("PASS import_photo_json_transaction_and_legacy_roundtrip")

func _test_active_and_missing_export() -> void:
	var st := FaultState.new()
	baseline(st)
	var second := pet()
	second["id"] = "pet_2"
	st.data["pets"].append(second)
	check(st.save_game(), "save two pets")
	var disk_before := saved_bytes(st)
	st.fail_save = true
	st.set_active("pet_2")
	check(st.data["active_pet"] == "pet_1" and saved_bytes(st) == disk_before, "failed switch keeps active pet in memory and on disk")
	st.fail_save = false
	st.set_active("missing")
	check(st.data["active_pet"] == "pet_1", "unknown pet cannot become active")
	st.set_active("pet_2")
	check(st.data["active_pet"] == "pet_2", "switch retry works")
	st.data["pets"][1]["photo"] = st.UPLOAD_DIR + "/missing-qa.jpg"
	check(st.export_bundle().is_empty() and st.save_error != "", "reject export missing a pet photo")
	st.free()
	print("PASS active_switch_and_incomplete_export")

func _test_invalid_import_photos() -> void:
	var st := FaultState.new()
	var old_photo := synthetic_jpeg(Color.DARK_BLUE)
	var new_photo := synthetic_jpeg(Color.DARK_GREEN)
	for kind in ["invalid JPEG", "missing upload reference", "missing sample reference"]:
		var before := baseline(st)
		var disk_before := saved_bytes(st)
		var old_path := st.UPLOAD_DIR + "/pet_1.jpg"
		check(DirAccess.make_dir_recursive_absolute(st.UPLOAD_DIR) == OK, "prepare old photo directory")
		check(st._write_bytes_checked(old_path, old_photo), "write valid pre-import photo")
		var incoming := before.duplicate(true)
		incoming["pets"][0]["name"] = "Should not replace the old pet"
		var uploads := {"pet_1.jpg": Marshalls.raw_to_base64(new_photo)}
		match kind:
			"invalid JPEG":
				uploads["pet_1.jpg"] = Marshalls.raw_to_base64("not an image".to_utf8_buffer())
			"missing upload reference":
				incoming["pets"][0]["photo"] = st.UPLOAD_DIR + "/missing.jpg"
			"missing sample reference":
				incoming["pets"][0]["photo_kind"] = "sample"
				incoming["pets"][0]["photo"] = "res://samples/absent-qa-photo.jpg"
		var bundle := {"format": st.EXPORT_FORMAT, "save": incoming, "uploads": uploads}
		check(not st.import_bundle(bundle), "reject " + kind)
		check(st.data == before and saved_bytes(st) == disk_before, kind + " leaves the old save unchanged")
		check(st.list_upload_files() == ["pet_1.jpg"] and FileAccess.get_file_as_bytes(old_path) == old_photo, kind + " leaves the old photo unchanged")
		check(st.save_error != "", kind + " reports why import failed")
	st.free()
	print("PASS invalid_import_photos_rejected_without_mutation")

func _test_file_commit_failures() -> void:
	var st := FaultState.new()
	var before := baseline(st)
	var disk_before := saved_bytes(st)
	var candidate := before.duplicate(true)
	candidate["inventory"]["evo_mat"] = 0
	candidate["pets"][0]["stage"] = 2
	for failing_path in [st.SAVE_TMP_PATH, st.SAVE_BAK_PATH]:
		st.short_write_path = failing_path
		check(not st.commit_transaction(candidate), "checked write failure must abort commit: " + failing_path)
		check(st.data == before and saved_bytes(st) == disk_before, "checked write failure preserves old progress")
	st.short_write_path = ""
	# First replacement fails, moving old save succeeds, new replacement fails, recovery rename fails.
	# The original file must remain in .bak and load_game must recover it on the next start.
	st.rename_calls = 0
	st.fail_renames = [1, 3, 4]
	check(not st.commit_transaction(candidate), "rename/recovery failure must report failure")
	check(st.data == before and not FileAccess.file_exists(st.SAVE_PATH), "failed rename keeps memory and leaves the recovery fixture")
	check(FileAccess.get_file_as_bytes(st.SAVE_BAK_PATH) == disk_before, "failed recovery never destroys the last good save")
	var restored: Node = load("res://scripts/state.gd").new()
	restored.load_game()
	check(same_data(restored.data, before) and same_data(JSON.parse_string(saved_bytes(restored).get_string_from_utf8()), before), "next startup recovers the original backup")
	check(restored.load_warning != "", "interrupted save recovery is explained")
	restored.free()
	st.free()
	print("PASS checked_writes_and_interrupted_rename_recovery")

func _test_import_schema_rejection() -> void:
	var st := FaultState.new()
	var before := baseline(st)
	var normal := {"format": st.EXPORT_FORMAT, "version": 1, "exported_at": "2026-12-06T12:00:00", "save": before.duplicate(true), "uploads": {"pet_1.jpg": Marshalls.raw_to_base64(synthetic_jpeg(Color.CORNFLOWER_BLUE))}}
	var cases: Array = []
	for empty_save in [{}, {"version": 1}, {"future_field": "metadata only"}]:
		var bad := {"format": st.EXPORT_FORMAT, "save": empty_save, "uploads": {}}
		cases.append({"label": "no progress " + str(empty_save), "bundle": bad})
	for version in [st.SAVE_VERSION + 1, -1, 0.5]:
		var envelope := normal.duplicate(true)
		envelope["version"] = version
		cases.append({"label": "unsupported bundle version " + str(version), "bundle": envelope})
		var inner := normal.duplicate(true)
		inner["save"]["version"] = version
		cases.append({"label": "unsupported save version " + str(version), "bundle": inner})
	for field in ["level", "xp", "float", "stage", "bond", "battles", "name", "species", "photo", "variant", "guide_evo"]:
		var bad := normal.duplicate(true)
		bad["save"]["pets"][0][field] = {"bad": "type"}
		cases.append({"label": "pet." + field, "bundle": bad})
	for field in ["version", "captures", "battles", "battles_won", "next_pet_seq", "active_pet", "guide_done", "pets", "inventory", "pity", "commission", "dex"]:
		var bad := normal.duplicate(true)
		bad["save"][field] = ["wrong field type"]
		cases.append({"label": "save." + field, "bundle": bad})
	for field in ["format", "version", "exported_at", "save", "uploads"]:
		var bad := normal.duplicate(true)
		bad[field] = ["wrong envelope type"]
		cases.append({"label": "bundle." + field, "bundle": bad})
	var nested := normal.duplicate(true)
	nested["save"]["pets"][0]["tendency"]["wild"] = []
	cases.append({"label": "pet.tendency.wild", "bundle": nested})
	nested = normal.duplicate(true)
	nested["save"]["pets"][0]["skills"] = [{"bad": "type"}]
	cases.append({"label": "pet.skills entry", "bundle": nested})
	nested = normal.duplicate(true)
	nested["save"]["inventory"]["meat"] = {}
	cases.append({"label": "inventory.meat", "bundle": nested})
	nested = normal.duplicate(true)
	nested["save"]["pity"]["book_miss"] = []
	cases.append({"label": "pity.book_miss", "bundle": nested})
	nested = normal.duplicate(true)
	nested["save"]["commission"] = {"idx": {"bad": 1}}
	cases.append({"label": "commission.idx", "bundle": nested})
	nested = normal.duplicate(true)
	nested["save"]["dex"]["cat:orange"] = []
	cases.append({"label": "dex flag", "bundle": nested})
	nested = normal.duplicate(true)
	nested["uploads"]["bad.jpg"] = {"bad": "type"}
	cases.append({"label": "upload body", "bundle": nested})
	nested = normal.duplicate(true)
	nested["save"]["future_field"] = Vector2(1, 2)
	cases.append({"label": "non-JSON Variant", "bundle": nested})
	nested = normal.duplicate(true)
	nested["save"]["pets"][0]["float"] = NAN
	cases.append({"label": "non-finite number", "bundle": nested})
	for fixture in cases:
		st.data = before.duplicate(true)
		check(st.save_game(), "schema baseline persists")
		var disk_before := saved_bytes(st)
		var photos_before: Array = st.list_upload_files()
		st.photo_calls = 0
		check(not st.import_bundle(fixture["bundle"]), "reject wrong type before import: " + fixture["label"])
		check(st.data == before and saved_bytes(st) == disk_before, "wrong type preserves memory and disk: " + fixture["label"])
		check(st.photo_calls == 0 and st.list_upload_files() == photos_before, "wrong type must not start photo writes: " + fixture["label"])
		check(st.save_error != "", "wrong type needs a useful error: " + fixture["label"])
	# Real JSON parsing yields float numbers. Unknown JSON-compatible fields remain usable.
	var compatible := normal.duplicate(true)
	compatible["save"]["future_field"] = {"enabled": true, "values": [1, "later", null]}
	var decoded = JSON.parse_string(JSON.stringify(compatible))
	check(st.import_bundle(decoded), "valid JSON numeric types and future fields remain accepted")
	check(same_data(st.data.get("future_field", {}), compatible["save"]["future_field"]), "unknown JSON-compatible fields survive import")
	var legacy := {"format": st.EXPORT_FORMAT, "version": 0, "save": {"inventory": {"meat": 17}}}
	check(st.import_bundle(legacy) and st.inv("meat") == 17, "partial legacy progress still migrates")
	var fresh := {"format": st.EXPORT_FORMAT, "version": st.SAVE_VERSION, "save": st.default_data()}
	check(st.import_bundle(fresh) and st.pets().is_empty(), "real empty-player exports are valid")
	st.free()
	print("PASS import_schema_rejects_unsafe_types_before_any_mutation cases=", cases.size())

func _test_legacy_boolean_compatibility() -> void:
	var st := FaultState.new()
	var legacy := baseline(st)
	legacy["pets"][0]["photo_kind"] = "sample"
	legacy["pets"][0]["photo"] = ""
	legacy["captures"] = 17
	legacy["pets"][0]["manual_corrected"] = "yes"
	legacy["pets"][0]["unverified"] = "false"
	legacy["pets"][0]["odd_skill_locked"] = 0
	legacy["pets"][0]["voucher"] = 1
	legacy["pets"][0]["guide_evo"] = "yes"
	legacy["commission"] = {"date": "2026-12-06", "idx": 0, "done": "yes", "claimed": "false"}
	check(st._write_bytes_checked(st.SAVE_PATH, JSON.stringify(legacy).to_utf8_buffer()), "prepare legacy scalar boolean save")
	st.load_game()
	check(st.data["pets"].size() == 1 and int(st.data["captures"]) == 17, "loading legacy booleans preserves original progress")
	var p: Dictionary = st.active_pet()
	check(p.get("manual_corrected") == true and p.get("unverified") == false and p.get("odd_skill_locked") == false and p.get("voucher") == true and p.get("guide_evo") == true, "legacy pet booleans normalize through existing migration")
	check(st.data["commission"].get("done") == true and st.data["commission"].get("claimed") == false, "legacy commission booleans normalize on load")
	var bundle := {"format": st.EXPORT_FORMAT, "save": legacy, "uploads": {}}
	check(st.import_bundle(bundle), "import accepts supported legacy scalar booleans")
	check(st.data["pets"].size() == 1 and int(st.data["captures"]) == 17 and st.active_pet().get("manual_corrected") == true and st.data["commission"].get("done") == true, "legacy boolean import retains pet and progress")
	st.free()
	print("PASS legacy_boolean_load_and_import_compatibility")

func recovery_archive_contains(raw: String) -> bool:
	var da := DirAccess.open("user://")
	if da == null:
		return false
	for filename in da.get_files():
		if filename.begins_with("save-recovery-") and FileAccess.get_file_as_string("user://" + filename) == raw:
			return true
	return false

func corrupt_archive_contains(raw: String) -> bool:
	var da := DirAccess.open("user://")
	if da == null:
		return false
	for filename in da.get_files():
		if filename.begins_with("save-corrupt-") and FileAccess.get_file_as_string("user://" + filename) == raw:
			return true
	return false

func _test_corrupt_main_archive_collisions() -> void:
	var st := FaultState.new()
	baseline(st, false)
	# Block the old seconds-only archive name with a directory, and occupy its first
	# suffix with an existing archive. A few adjacent seconds avoid a clock-tick race.
	var existing_archives: Array = []
	var blocked_names: Array = []
	# Archive names use local wall time, while Unix timestamps are UTC.
	var now := Time.get_unix_time_from_datetime_dict(Time.get_datetime_dict_from_system())
	var archived_before := "previous recovery must remain byte-for-byte intact"
	for offset in range(-1, 5):
		var stamp := Time.get_datetime_string_from_unix_time(now + offset).replace(":", "").replace("-", "").replace("T", "-")
		var prefix := "user://save-corrupt-" + stamp
		var blocked := prefix + ".json"
		var existing := prefix + "-1.json"
		check(DirAccess.make_dir_absolute(blocked) == OK, "prepare archive-path directory collision")
		check(st._write_bytes_checked(existing, archived_before.to_utf8_buffer()), "prepare existing same-second archive")
		blocked_names.append(blocked)
		existing_archives.append(existing)
	var original := "[\"unique corrupt primary archive collision fixture\"]"
	check(st._write_bytes_checked(st.SAVE_PATH, original.to_utf8_buffer()), "prepare corrupt primary file")
	st.load_game()
	check(corrupt_archive_contains(original), "corrupt primary must be preserved despite occupied archive names")
	check(st.save_game() and corrupt_archive_contains(original), "subsequent autosave must keep the original archive")
	var another_original := "[\"second corrupt primary within the same archive timestamp\"]"
	check(st._write_bytes_checked(st.SAVE_PATH, another_original.to_utf8_buffer()), "prepare another corrupt primary")
	st.load_game()
	check(corrupt_archive_contains(original) and corrupt_archive_contains(another_original), "repeated recovery must retain each distinct original")
	for path in existing_archives:
		check(FileAccess.get_file_as_string(path) == archived_before, "same-second archive must never be overwritten")
	for path in blocked_names:
		check(DirAccess.dir_exists_absolute(path), "archive-name directory must remain untouched")
	st.free()
	print("PASS corrupt_main_archive_name_collisions")

func _test_corrupt_main_archive_failure_and_retry() -> void:
	var st := FaultState.new()
	baseline(st, false)
	var original := "[\"unique corrupt primary awaiting preservation\"]"
	var previous_backup := saved_bytes(st)
	check(st._write_bytes_checked(st.SAVE_BAK_PATH, previous_backup), "prepare pre-existing recovery backup")
	check(st._write_bytes_checked(st.SAVE_PATH, original.to_utf8_buffer()), "prepare corrupt primary before failed archive")
	st.fail_corrupt_archive = true
	st.load_game()
	check(FileAccess.get_file_as_string(st.SAVE_PATH) == original, "failed archive must keep the only original primary bytes")
	check(FileAccess.get_file_as_bytes(st.SAVE_BAK_PATH) == previous_backup, "failed primary archive must not touch the recovery backup")
	check(st.load_warning.contains("暂停自动保存") and not st.load_warning.contains("已单独保留") and st.save_error != "", "failed archive must not claim preservation succeeded")
	st.ensure_commission()
	check(not st.save_game(), "later direct saves must remain blocked until preservation succeeds")
	var before: Dictionary = st.data.duplicate(true)
	var candidate := before.duplicate(true)
	candidate["inventory"]["meat"] = 1
	check(not st.commit_transaction(candidate) and st.data == before, "business transactions must respect the same archive gate and roll back")
	check(FileAccess.get_file_as_string(st.SAVE_PATH) == original and FileAccess.get_file_as_bytes(st.SAVE_BAK_PATH) == previous_backup, "home autosave and failed transactions must preserve both original files")
	var blocked_restart := FaultState.new()
	blocked_restart.fail_corrupt_archive = true
	blocked_restart.load_game()
	check(not blocked_restart.save_game() and FileAccess.get_file_as_string(st.SAVE_PATH) == original, "restarting while preservation is blocked must not overwrite the original")
	blocked_restart.free()
	# Archiving the primary must not make an existing rolling recovery file disposable.
	st.fail_corrupt_archive = false
	st.fail_recovery_archive = true
	check(not st.save_game(), "default save must wait for the existing recovery backup to be preserved too")
	check(corrupt_archive_contains(original) and not FileAccess.file_exists(st.SAVE_PATH), "successful primary preservation leaves its bytes in an independent archive")
	check(FileAccess.get_file_as_bytes(st.SAVE_BAK_PATH) == previous_backup, "a second archive failure must leave the recovery backup intact")
	st.fail_recovery_archive = false
	check(st.save_game(), "save can be retried after archive failures clear")
	check(corrupt_archive_contains(original) and recovery_archive_contains(previous_backup.get_string_from_utf8()), "successful retry must retain both independent recovery archives")
	check(same_data(JSON.parse_string(saved_bytes(st).get_string_from_utf8()), st.data), "retry persists current progress only after preservation")
	check(st.save_error == "" and not st.load_warning.contains("暂停自动保存"), "successful retry clears the blocking explanation")
	var reloaded: Node = load("res://scripts/state.gd").new()
	reloaded.load_game()
	check(reloaded.save_game() and corrupt_archive_contains(original) and recovery_archive_contains(previous_backup.get_string_from_utf8()), "later startups and rolling saves keep both original archives")
	reloaded.free()
	st.free()
	print("PASS corrupt_main_archive_gate_autosave_restart_and_retry")

func _test_unusable_recovery_backup_protection() -> void:
	var st := FaultState.new()
	baseline(st, false)
	DirAccess.remove_absolute(st.SAVE_PATH)
	# Valid JSON with an invalid root avoids treating an expected parse error as a runtime failure.
	var original := "[\"unique original recovery bytes\"]"
	check(st._write_bytes_checked(st.SAVE_BAK_PATH, original.to_utf8_buffer()), "prepare unusable recovery backup")
	st.load_game()
	st.ensure_commission()
	check(st.save_game(), "normal autosave resumes after original backup is archived")
	check(recovery_archive_contains(original), "home autosave must preserve the exact original recovery material")
	var reloaded: Node = load("res://scripts/state.gd").new()
	reloaded.load_game()
	check(reloaded.save_game() and recovery_archive_contains(original), "later startups and saves must not overwrite archived recovery material")
	reloaded.free()
	# If preservation itself fails, keep the sole original and permit a later successful retry.
	baseline(st, false)
	DirAccess.remove_absolute(st.SAVE_PATH)
	var retry_original := "[\"recovery rename blocked then retried\"]"
	check(st._write_bytes_checked(st.SAVE_BAK_PATH, retry_original.to_utf8_buffer()), "prepare preservation-failure fixture")
	st.rename_calls = 0
	st.fail_renames = [1, 2, 3]
	st.load_game()
	st.ensure_commission()
	check(FileAccess.get_file_as_string(st.SAVE_BAK_PATH) == retry_original and not FileAccess.file_exists(st.SAVE_PATH), "failed preservation must not commit a default save or destroy the sole backup")
	check(st.load_warning != "" and st.save_error != "", "preservation failure explains why autosave is deferred")
	st.fail_renames = []
	check(st.save_game() and recovery_archive_contains(retry_original), "preservation can be retried without restarting or deadlocking startup")
	st.free()
	print("PASS unusable_recovery_backup_survives_autosave_and_retry")

func _test_reset_and_daily_rewards() -> void:
	var st := S()
	var original := baseline(st)
	var before := saved_bytes(st)
	DirAccess.make_dir_recursive_absolute(st.UPLOAD_DIR)
	var photo: String = st.UPLOAD_DIR + "/reset-test.jpg"
	check(st._write_bytes_checked(photo, "photo".to_utf8_buffer()), "create reset fixture")
	block_save(st)
	check(not st.reset_game(true), "reset reports failed save")
	check(same_data(st.data, original) and saved_bytes(st) == before and FileAccess.file_exists(photo), "failed reset preserves old progress and photo")
	unblock_save(st)
	check(st.reset_game(true) and not FileAccess.file_exists(photo), "confirmed reset removes photos after commit")
	check(FileAccess.get_file_as_bytes(st.SAVE_RESET_BAK_PATH) == before, "reset archives exact original progress")
	baseline(st)
	var commission: Dictionary = st.ensure_commission()
	commission["done"] = true
	check(st.save_game(), "save eligible commission")
	var date := String(commission["date"])
	before = saved_bytes(st)
	block_save(st)
	check(not st.claim_commission(date) and not st.data["commission"]["claimed"] and saved_bytes(st) == before, "failed claim leaves all rewards available")
	unblock_save(st)
	var bond := int(st.active_pet()["bond"])
	var mat := int(st.inv("evo_mat"))
	check(st.claim_commission(date) and not st.claim_commission(date), "claim exactly once")
	check(st.active_pet()["bond"] == bond + 10 and st.inv("evo_mat") == mat + 2, "complete reward committed once")
	check(st._next_date("2028-02-28") == "2028-02-29" and st._next_date("2026-12-31") == "2027-01-01", "next calendar day across month and year")
	var day: Dictionary = st._commission_snapshot({"date": "2000-01-01", "fed": true, "won": true})
	check(not day.get("fed", false) and not day.get("won", false), "new local date clears daily goals")
	print("PASS reset_rollback_daily_rewards")

func _test_independent_recovery() -> void:
	var st := FaultState.new()
	baseline(st)
	var photo := synthetic_jpeg(Color.ORANGE)
	DirAccess.make_dir_recursive_absolute(st.UPLOAD_DIR)
	check(st._write_photo_file("user://uploads/pet_1.jpg", photo), "write the test photo")
	st.data.pets[0].stage = 2
	st.data.pets[0].skills = ["mengyao"]
	st.data.pets[0].guide_evo = false
	st.data.inventory.evo_mat = 0
	check(st.save_game(), "commit an evolved partner")
	var expected_photo := "user://uploads/pet_1.jpg"
	var hashes: Dictionary = st._web_photo_hashes()
	check(hashes.size() == 1 and hashes.get(ProjectSettings.globalize_path(expected_photo)) == FileAccess.get_sha256(expected_photo), "confirm the referenced photo's exact bytes")
	var expected: Dictionary = st.data.duplicate(true)
	var packet := st._rescue_packet()
	check(not packet.is_empty() and st.export_bundle(1).is_empty(), "limit automatic copies without limiting normal export")
	st.rescue = packet
	st.data.inventory.meat = 7
	check(st.save_game(), "newer primary")
	st.load_game()
	check(st.inv("meat") == 7, "a readable primary beats independent recovery")
	DirAccess.remove_absolute(st.SAVE_PATH)
	DirAccess.remove_absolute("user://uploads/pet_1.jpg")
	check(st._web_photo_hashes() == null, "a missing photo cannot be reported saved")
	st.rescue = packet + "x"
	st.load_game()
	check(st.pets().is_empty() and not FileAccess.file_exists(st.SAVE_PATH), "bad digest never writes a save")
	st.rescue = packet
	st.fail_save = true
	st.load_game()
	st.fail_save = false
	check(st.rescue == packet and st.pets().is_empty() and not st.save_game(), "a failed recovery cannot be replaced by an empty home autosave")
	check(not FileAccess.file_exists("user://uploads/pet_1.jpg"), "failed rescue removes staged photos")
	st.load_game()
	check(same_data(st.data, expected) and FileAccess.get_file_as_bytes("user://uploads/pet_1.jpg") == photo, "recover exact partner, skills, inventory and photo")
	check(st.load_warning.contains("恢复"), "report recovery")
	st.rescue = ""
	st.load_game()
	check(same_data(st.data, expected), "the repaired main file survives a second start")
	st.rescue = packet
	st.fail_save = true
	check(not st.reset_game(true) and st.rescue == packet, "failed reset keeps recovery")
	st.fail_save = false
	check(st.reset_game(true) and st.rescue.is_empty(), "intentional reset clears recovery")
	st.free()
	print("PASS independent_local_recovery")

func _test_same_day_reload() -> void:
	var st := FaultState.new()
	baseline(st)
	var first := st.ensure_commission().duplicate(true)
	st.load_game()
	st.rename_calls = 0
	var current := st.ensure_commission()
	check(st.rename_calls == 0, "same-day JSON reload must not rewrite the primary save")
	check(int(current["next_idx"]) == int(first["next_idx"]), "reload keeps tomorrow's commission")
	st.data["commission"]["date"] = "2000-01-01"
	st.ensure_commission()
	check(st.rename_calls > 0 and st.data["commission"]["date"] == st.today_str(), "a new day still persists")
	st.free()

func _run() -> void:
	_test_same_day_reload()
	print("SAVE_TRANSACTION_START engine=", Engine.get_version_info().string, " user=", OS.get_user_data_dir())
	_test_independent_recovery()
	_test_care_transactions()
	_test_appearance_round_trip()
	_test_reset_and_daily_rewards()
	_test_capture_transaction()
	_test_import_transaction()
	_test_invalid_import_photos()
	_test_active_and_missing_export()
	_test_file_commit_failures()
	_test_import_schema_rejection()
	_test_legacy_boolean_compatibility()
	_test_unusable_recovery_backup_protection()
	_test_corrupt_main_archive_collisions()
	_test_corrupt_main_archive_failure_and_retry()
	S().reset_game(true)
	if failed > 0:
		print("SAVE_TRANSACTION_FAIL")
		quit(1)
	else:
		print("SAVE_TRANSACTION_PASS")
		quit(0)
