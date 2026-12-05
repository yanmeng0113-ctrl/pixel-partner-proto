extends SceneTree

# Isolated user directory required. Only OS I/O boundaries are fault-injected;
# candidate validation, remapping and commit/rollback use production State code.
class FaultState:
	extends "res://scripts/state.gd"
	var photo_writes := 0
	var fail_photo_at := 0
	var fail_json := false
	var fail_rename := false
	var fail_backup := 0
	func _write_bytes_checked(path: String, raw: PackedByteArray) -> Error:
		var fail := false
		if path.begins_with("user://save-corrupt-") and fail_backup > 0:
			if fail_backup == 2:
				var partial := FileAccess.open(path, FileAccess.WRITE)
				partial.store_buffer(raw.slice(0, maxi(1, raw.size() / 2)))
				partial.close()
			return ERR_FILE_CANT_WRITE
		if path.begins_with(UPLOAD_DIR + "/"):
			photo_writes += 1
			fail = photo_writes == fail_photo_at
		elif path == SAVE_TMP_PATH:
			fail = fail_json
		if fail:
			# Simulate a short write: bytes really reach the filesystem before failure.
			var file := FileAccess.open(path, FileAccess.WRITE)
			if file:
				file.store_buffer(raw.slice(0, maxi(1, raw.size() / 2)))
				file.close()
			return ERR_FILE_CANT_WRITE
		return super._write_bytes_checked(path, raw)
	func _replace_save_file() -> Error:
		if fail_rename:
			return ERR_FILE_CANT_WRITE
		return super._replace_save_file()

var failed := 0
var st: FaultState

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> bool:
	if not ok:
		failed += 1
		print("FAIL ", label)
	return ok

func _jpeg(color: Color) -> PackedByteArray:
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	image.fill(color)
	return image.save_jpg_to_buffer(0.9)

func _uploads() -> Dictionary:
	var snapshot := {}
	for name in st.list_upload_files():
		snapshot[name] = FileAccess.get_file_as_bytes(st.UPLOAD_DIR + "/" + name)
	return snapshot

func _same_json_values(a: Dictionary, b: Dictionary) -> bool:
	# JSON parses numeric literals as floats; compare every persisted value while
	# treating equivalent int/float representations as the same JSON number.
	return JSON.parse_string(JSON.stringify(a)) == JSON.parse_string(JSON.stringify(b))

func _fixture() -> Dictionary:
	st.fail_photo_at = 0
	st.fail_json = false
	st.fail_rename = false
	st.fail_backup = 0
	st._clear_uploads()
	DirAccess.make_dir_recursive_absolute(st.UPLOAD_DIR)
	st.data = st.default_data()
	st.data["captures"] = 17
	var incoming := st.default_data()
	incoming["captures"] = 99
	var photos := {}
	for i in 3:
		var pet := st._default_pet_template("pet_%d" % (i + 1))
		pet["name"] = "Original-%d" % i
		pet["photo_kind"] = "upload"
		pet["photo"] = st.UPLOAD_DIR + "/pet_%d.jpg" % (i + 1)
		st.data["pets"].append(pet)
		_check(st._write_bytes_checked(pet["photo"], _jpeg([Color.RED, Color.GREEN, Color.YELLOW][i])) == OK, "write original photo")
		var replacement := pet.duplicate(true)
		replacement["name"] = "Imported-%d" % i
		incoming["pets"].append(replacement)
		photos["pet_%d.jpg" % (i + 1)] = Marshalls.raw_to_base64(_jpeg([Color.BLUE, Color.WHITE, Color.MAGENTA][i]))
	st.data["active_pet"] = "pet_1"
	incoming["active_pet"] = "pet_1"
	st.data["next_pet_seq"] = 4
	incoming["next_pet_seq"] = 4
	_check(st.save_game(), "write original JSON")
	st.photo_writes = 0
	return {"format": st.EXPORT_FORMAT, "version": st.SAVE_VERSION, "save": incoming, "uploads": photos}

func _test_failure(kind: String, photo_at: int = 0) -> void:
	var bundle := _fixture()
	var before := st.data.duplicate(true)
	var json_before := FileAccess.get_file_as_bytes(st.SAVE_PATH)
	var photos_before := _uploads()
	st.fail_photo_at = photo_at
	st.fail_json = kind == "json_short_write"
	st.fail_rename = kind == "json_rename"
	if kind == "json_path_unwritable":
		DirAccess.make_dir_absolute(st.SAVE_TMP_PATH)
	var accepted := st.import_bundle(bundle)
	var good := _check(not accepted, kind + " must reject")
	good = _check(st.data == before, kind + " must preserve memory") and good
	good = _check(FileAccess.get_file_as_bytes(st.SAVE_PATH) == json_before, kind + " must preserve JSON bytes") and good
	good = _check(_uploads() == photos_before, kind + " must preserve every old photo and remove partial new photos") and good
	if kind == "json_path_unwritable":
		DirAccess.remove_absolute(st.SAVE_TMP_PATH)
	st.fail_photo_at = 0
	st.fail_json = false
	st.fail_rename = false
	st.load_game()
	good = _check(_same_json_values(st.data, before), kind + " must survive reload") and good
	if good:
		print("PASS import_rollback_", kind, "_", photo_at)

func _test_success_and_repeat() -> void:
	var bundle := _fixture()
	var good := _check(st.import_bundle(bundle), "valid import must succeed")
	good = _check(st.pets().size() == 3 and st.data["captures"] == 99, "valid imported progress") and good
	for pet in st.pets():
		var photo := String(pet["photo"])
		var original_name := String(pet["id"]) + ".jpg"
		var expected := Marshalls.base64_to_raw(bundle["uploads"][original_name])
		good = _check(photo != st.UPLOAD_DIR + "/" + original_name, "import uses a new photo name") and good
		good = _check(FileAccess.get_file_as_bytes(photo) == expected, "imported photo bytes match bundle") and good
	var first := st.data.duplicate(true)
	st.data = st.default_data()
	st.load_game()
	good = _check(_same_json_values(st.data, first), "committed import survives reload") and good
	var exported := st.export_bundle()
	good = _check(st.import_bundle(exported), "re-exported bundle imports again") and good
	good = _check(st.list_upload_files().size() == 3, "repeated imports do not accumulate old photo copies") and good
	good = _check(st.get_pet("pet_2")["name"] == "Imported-1", "repeat preserves pet identity and name") and good
	if good:
		print("PASS import_commit_reload_export_roundtrip")

func _test_backup_failure(mode: int) -> void:
	var bundle := _fixture()
	var broken := st.data.duplicate(true)
	broken["pity"]["mat_miss"] = []
	var raw := JSON.stringify(broken).to_utf8_buffer()
	var file := FileAccess.open(st.SAVE_PATH, FileAccess.WRITE)
	file.store_buffer(raw)
	file.close()
	var photos_before := _uploads()
	st.fail_backup = mode
	st.load_game()
	var good := _check(st.load_warning.contains("未能完整备份") and not st.load_warning.contains("已备份"), "failed backup warning is honest")
	st.ensure_commission()
	good = _check(not st.save_game(), "ordinary save remains blocked after failed backup") and good
	good = _check(FileAccess.get_file_as_bytes(st.SAVE_PATH) == raw and _uploads() == photos_before, "failed backup and later autosave preserve original JSON/photos") and good
	good = _check(st.export_bundle()["format"] == st.EXPORT_FORMAT, "export remains available during protection") and good
	st.fail_json = true
	good = _check(not st.import_bundle(bundle), "failed explicit import keeps recovery protection") and good
	st.fail_json = false
	good = _check(not st.save_game() and FileAccess.get_file_as_bytes(st.SAVE_PATH) == raw, "failed explicit import cannot unlock ordinary save") and good
	st.fail_backup = 0
	if mode == 1:
		good = _check(st.import_bundle(bundle) and st.save_game(), "successful explicit import unlocks save") and good
	else:
		st.reset_game(true)
		good = _check(st.pets().is_empty() and st.save_game(), "confirmed successful reset unlocks save") and good
	if good:
		print("PASS corrupt_backup_failure_protects_original_", mode)

func _run() -> void:
	print("IMPORT_TRANSACTION_START engine=", Engine.get_version_info().string, " user=", OS.get_user_data_dir())
	st = FaultState.new()
	for index in [1, 2, 3]:
		_test_failure("photo_short_write", index)
	_test_failure("json_short_write")
	_test_failure("json_rename")
	_test_failure("json_path_unwritable")
	_test_success_and_repeat()
	_test_backup_failure(1)
	_test_backup_failure(2)
	st.free()
	if failed == 0:
		print("IMPORT_TRANSACTION_PASS")
		quit(0)
	else:
		print("IMPORT_TRANSACTION_FAIL count=", failed)
		quit(1)
