extends SceneTree

# qa/run_godot_tests.py starts each phase in a separate process with the same
# isolated user directory. Only the native recovery-file contract is covered.
class FaultState:
	extends "res://scripts/state.gd"
	var fail_recovery_archive := false
	var recovery_archive_attempts := 0
	var recovery_write_fault := ""
	var recovery_staging_paths: Array[String] = []
	var recovery_archive_paths: Array[String] = []

	func _write_bytes_checked(path: String, raw: PackedByteArray) -> bool:
		if path.begins_with("user://save-recovery-") and path.ends_with(".json.tmp"):
			recovery_staging_paths.append(path)
			if recovery_write_fault in ["short_write", "short_but_success"]:
				super._write_bytes_checked(path, raw.slice(0, 3))
				return recovery_write_fault == "short_but_success"
			if recovery_write_fault == "wrong_bytes_but_success":
				var wrong := raw.duplicate()
				wrong[0] = (wrong[0] + 1) % 256
				super._write_bytes_checked(path, wrong)
				return true
		return super._write_bytes_checked(path, raw)

	func _rename_save_file(from_name: String, to_name: String) -> int:
		if to_name.begins_with("save-recovery-"):
			recovery_archive_attempts += 1
			recovery_archive_paths.append(to_name)
			if fail_recovery_archive:
				return ERR_CANT_CREATE
		return super._rename_save_file(from_name, to_name)

var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failed += 1
		print("FAIL ", message)

func primary_bytes() -> PackedByteArray:
	# Invalid root avoids an intentional JSON parser ERROR obscuring real runtime errors.
	return "[\"original primary requiring preservation\"]".to_utf8_buffer()

func backup_bytes(st: Node, fixture: String) -> PackedByteArray:
	var save: Dictionary = st.default_data()
	var survivor: Dictionary = st._default_pet_template("pet_7")
	survivor["name"] = "Recovery survivor"
	survivor["species"] = "cat"
	survivor["coat"] = "tabby"
	survivor["photo_hash"] = "recovery-survivor-photo"
	save["pets"] = [survivor]
	save["active_pet"] = "pet_7"
	save["inventory"]["meat"] = 17
	save["captures"] = 23
	save["next_pet_seq"] = 9
	save["guide_done"] = true
	if fixture == "needs_sanitizing":
		var recoverable: Dictionary = st._default_pet_template("pet_8")
		recoverable["species"] = "future-species-requires-recovery"
		recoverable["name"] = "Original recovery evidence"
		save["pets"].append(recoverable)
	# Preserve formatting too: semantic JSON equality is insufficient for a raw archive.
	return JSON.stringify(save, "\t").to_utf8_buffer()

func archive_contains(prefix: String, raw: PackedByteArray) -> bool:
	var directory := DirAccess.open("user://")
	if directory == null:
		return false
	for filename in directory.get_files():
		if filename.begins_with(prefix) and filename.ends_with(".json"):
			if FileAccess.get_file_as_bytes("user://" + filename) == raw:
				return true
	return false

func check_originals(st: Node, backup: PackedByteArray, require_archive: bool) -> void:
	check(archive_contains("save-corrupt-", primary_bytes()), "original corrupt primary remains byte-for-byte archived")
	if require_archive:
		check(archive_contains("save-recovery-", backup), "original rolling backup remains byte-for-byte independently archived")
	else:
		check(FileAccess.file_exists(st.SAVE_BAK_PATH) and FileAccess.get_file_as_bytes(st.SAVE_BAK_PATH) == backup, "blocked preservation retains the original rolling backup")

func check_recovered(st: Node) -> void:
	check(st.inv("meat") == 17 and int(st.data.get("captures", -1)) == 23, "recovery retains original resources and capture count")
	check(st.pets().size() == 1 and st.active_pet().get("id") == "pet_7" and st.active_pet().get("name") == "Recovery survivor", "recovery retains the usable original partner")

func prepare(st: Node, backup: PackedByteArray) -> void:
	check(st._write_bytes_checked(st.SAVE_BAK_PATH, backup), "prepare exact original recovery backup")
	check(st._write_bytes_checked(st.SAVE_PATH, primary_bytes()), "prepare corrupt primary")
	st.fail_recovery_archive = true
	st.load_game()
	check(not FileAccess.file_exists(st.SAVE_PATH), "primary archive succeeds before recovery archive failure")
	check(st.recovery_archive_attempts > 0 and st.save_error != "", "prepare reaches the intended recovery-archive failure")
	check_originals(st, backup, false)
	check_recovered(st)

func blocked_restart_and_write_failure(st: Node, backup: PackedByteArray) -> void:
	st.fail_recovery_archive = true
	st.load_game()
	check(st.recovery_archive_attempts > 0, "restart retries preservation before committing a recovered save")
	check(st.save_error != "" and not FileAccess.file_exists(st.SAVE_PATH), "persistent archive failure blocks a new primary after restart")
	check_originals(st, backup, false)
	check_recovered(st)
	check(not st.save_game(), "direct retry still fails while original cannot be preserved")
	check_originals(st, backup, false)
	if failed > 0:
		return
	# A separate real filesystem failure after preservation succeeds must not remove
	# the only automatic recovery source before the recovered primary is committed.
	check(DirAccess.make_dir_absolute(st.SAVE_TMP_PATH) == OK, "block new-primary write with a real temporary-path obstruction")
	st.fail_recovery_archive = false
	check(not st.save_game() and st.save_error != "", "retry reports post-archive temporary write failure")
	check(not FileAccess.file_exists(st.SAVE_PATH), "post-archive write failure does not claim a committed primary")
	check_originals(st, backup, true)
	check(FileAccess.get_file_as_bytes(st.SAVE_BAK_PATH) == backup, "post-archive write failure leaves the fixed backup recoverable")
	check_recovered(st)

func restart_while_write_blocked(st: Node, backup: PackedByteArray) -> void:
	check(DirAccess.dir_exists_absolute(st.SAVE_TMP_PATH), "new process sees the original write obstruction")
	st.load_game()
	check_recovered(st)
	check(st.save_error != "" and not FileAccess.file_exists(st.SAVE_PATH), "restart does not claim a save while the write remains blocked")
	check(FileAccess.get_file_as_bytes(st.SAVE_BAK_PATH) == backup, "another failed restart retains the exact rolling backup")
	check_originals(st, backup, true)

func recover_immediately(st: Node, backup: PackedByteArray) -> void:
	check(st._write_bytes_checked(st.SAVE_BAK_PATH, backup), "prepare rolling backup")
	check(st._write_bytes_checked(st.SAVE_PATH, primary_bytes()), "prepare corrupt primary")
	st.load_game()
	check_recovered(st)
	check(st.save_error == "" and FileAccess.file_exists(st.SAVE_PATH), "valid backup replaces corrupt primary on the first boot")
	check(not FileAccess.file_exists(st.SAVE_BAK_PATH), "fixed backup is released only after the new primary commits")
	check_originals(st, backup, true)

func retry_restart(st: Node, backup: PackedByteArray) -> void:
	check(DirAccess.remove_absolute(st.SAVE_TMP_PATH) == OK, "clear temporary-write obstruction")
	st.load_game()
	check_recovered(st)
	check(st.save_error == "" and FileAccess.file_exists(st.SAVE_PATH), "next process restores and commits after failures clear")
	check_originals(st, backup, true)
	check(st.save_game(), "normal saves remain usable after recovery")
	check_originals(st, backup, true)

func steady_reload(st: Node, backup: PackedByteArray) -> void:
	st.load_game()
	check_recovered(st)
	check(st.save_error == "" and st.save_game(), "later process loads the recovered primary and saves normally")
	check_originals(st, backup, true)

func copy_guards() -> void:
	for fault in ["short_write", "short_but_success", "wrong_bytes_but_success"]:
		var st := FaultState.new()
		if FileAccess.file_exists(st.SAVE_PATH):
			check(DirAccess.remove_absolute(st.SAVE_PATH) == OK, "clear only the preceding copy fixture primary")
		var source: Dictionary = JSON.parse_string(backup_bytes(st, "valid").get_string_from_utf8())
		source["copy_fixture"] = fault
		var raw := JSON.stringify(source, "\t").to_utf8_buffer()
		check(st._write_bytes_checked(st.SAVE_BAK_PATH, raw), "prepare exact backup for " + fault)
		st.recovery_write_fault = fault
		st.load_game()
		check(not st.recovery_staging_paths.is_empty(), fault + ": reaches the archive staging write")
		check(st._recovery_backup_pending and st.save_error != "" and not FileAccess.file_exists(st.SAVE_PATH), fault + ": failed copy keeps the preservation gate closed")
		check(FileAccess.get_file_as_bytes(st.SAVE_BAK_PATH) == raw, fault + ": source remains byte-for-byte unchanged")
		check(not st.save_game() and st._recovery_backup_pending, fault + ": repeat save cannot bypass copy validation")
		check(st.recovery_archive_attempts == 0 and not archive_contains("save-recovery-", raw), fault + ": bad copy is never published as a complete archive")
		for path in st.recovery_staging_paths:
			check(not FileAccess.file_exists(path), fault + ": partial staging file is cleaned")
		st.recovery_write_fault = ""
		check(st.save_game() and not st._recovery_backup_pending and st.save_error == "", fault + ": retry succeeds after copy fault clears")
		check(archive_contains("save-recovery-", raw), fault + ": retry preserves exact original archive bytes")
		check_recovered(st)
		st.free()
		print("PASS recovery_archive_copy_guard ", fault)

func archive_name_collisions(st: Node, backup: PackedByteArray) -> void:
	var files: Dictionary = {}
	var directories: Array[String] = []
	var expected_names: Array[String] = []
	# Bound a clock tick with a small window, then assert the actual chosen name
	# is inside it. This cannot silently pass without encountering the fixtures.
	var now := Time.get_unix_time_from_datetime_dict(Time.get_datetime_dict_from_system())
	for offset in range(-1, 6):
		var stamp := Time.get_datetime_string_from_unix_time(now + offset).replace(":", "").replace("-", "").replace("T", "-")
		var prefix := "save-recovery-" + stamp
		for suffix in [".json", "-2.json.tmp"]:
			var path: String = "user://" + prefix + suffix
			var sentinel: PackedByteArray = ("existing bytes must survive: " + path).to_utf8_buffer()
			check(st._write_bytes_checked(path, sentinel), "install occupied archive/staging file")
			files[path] = sentinel
		for suffix in ["-1.json", "-3.json.tmp"]:
			var path: String = "user://" + prefix + suffix
			check(DirAccess.make_dir_absolute(path) == OK, "install occupied archive/staging directory")
			directories.append(path)
		expected_names.append(prefix + "-4.json")
	check(st._write_bytes_checked(st.SAVE_BAK_PATH, backup), "prepare exact backup for collision recovery")
	st.fail_recovery_archive = true
	st.load_game()
	check(st._recovery_backup_pending and st.save_error != "" and not FileAccess.file_exists(st.SAVE_PATH), "collision fixture reaches blocked archive publication")
	check(FileAccess.get_file_as_bytes(st.SAVE_BAK_PATH) == backup, "blocked collision recovery keeps original backup")
	st.fail_recovery_archive = false
	check(st.save_game() and not st._recovery_backup_pending, "collision recovery can retry successfully")
	check(not st.recovery_archive_paths.is_empty(), "collision fixture observes chosen final archive names")
	for name in st.recovery_archive_paths:
		check(name in expected_names, "chosen name skips final and .tmp files/directories within the clock window: " + name)
	for path in files:
		check(FileAccess.get_file_as_bytes(path) == files[path], "occupied file is never overwritten or deleted: " + path)
	for path in directories:
		check(DirAccess.dir_exists_absolute(path), "occupied directory remains untouched: " + path)
	check(archive_contains("save-recovery-", backup), "collision recovery archives the exact original backup")
	check_recovered(st)
	print("PASS recovery_archive_final_and_staging_name_collisions")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] not in ["valid", "needs_sanitizing", "corrupt_primary_write_ok", "copy_guards", "archive_name_collisions"]:
		print("SAVE_RECOVERY_RESTART_FAIL invalid arguments")
		quit(1)
		return
	var fixture: String = args[0]
	var phase: String = args[1]
	var st := FaultState.new()
	var backup := backup_bytes(st, fixture)
	print("SAVE_RECOVERY_RESTART_START fixture=", fixture, " phase=", phase, " pid=", OS.get_process_id(), " user=", OS.get_user_data_dir())
	match phase:
		"prepare": prepare(st, backup)
		"blocked_restart_and_write_failure": blocked_restart_and_write_failure(st, backup)
		"restart_while_write_blocked": restart_while_write_blocked(st, backup)
		"recover_immediately": recover_immediately(st, backup)
		"retry_restart": retry_restart(st, backup)
		"steady_reload": steady_reload(st, backup)
		"copy_guards": copy_guards()
		"archive_name_collisions": archive_name_collisions(st, backup)
		_: check(false, "unknown restart-test phase")
	st.free()
	if failed > 0:
		print("SAVE_RECOVERY_RESTART_FAIL ", fixture, " ", phase)
		quit(1)
	else:
		print("SAVE_RECOVERY_RESTART_PASS ", fixture, " ", phase)
		quit(0)
