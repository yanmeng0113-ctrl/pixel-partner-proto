extends SceneTree

# Run through qa/run_godot_tests.py with an isolated user directory.
# Native session/transaction gate only: no Web/WASM, real picker, real service,
# IndexedDB-flush or mobile-browser claims follow from this suite.
const SAMPLE_CAT := {"file": "sample_cat_tabby_01.jpg", "species": "cat", "coat": "tabby"}
const SAMPLE_DOG := {"file": "sample_dog_goldenretriever_01.jpg", "species": "dog", "coat": "golden"}
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func S() -> Node:
	return root.get_node("State")

func check(condition: bool, message: String) -> void:
	if not condition:
		failed += 1
		print("FAIL ", message)

func baseline() -> void:
	S().reset_game(true)
	S().data = S().default_data()
	S().data["inventory"]["meat"] = 17
	check(S().save_game(), "baseline persists")

func disk_bytes() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(S().SAVE_PATH)

func same_data(a: Dictionary, b: Dictionary) -> bool:
	return JSON.parse_string(JSON.stringify(a)) == JSON.parse_string(JSON.stringify(b))

func incoming_text() -> String:
	var data: Dictionary = S().default_data()
	var pet: Dictionary = S()._default_pet_template("pet_40")
	pet["name"] = "Imported"
	pet["species"] = "cat"
	pet["coat"] = "black"
	pet["photo_hash"] = "imported-photo"
	data["pets"] = [pet]
	data["active_pet"] = "pet_40"
	data["captures"] = 40
	data["next_pet_seq"] = 41
	data["guide_done"] = true
	data["inventory"]["meat"] = 29
	return JSON.stringify({"format": S().EXPORT_FORMAT, "save": data, "uploads": {}})

func probe(screen_name: String = "capture") -> Node:
	var p: Node = load("res://qa/import_session_boundary_main.gd").new()
	root.add_child(p)
	p.show_screen(screen_name)
	return p

func jpeg_bytes(red: float = 0.6) -> PackedByteArray:
	var img := Image.create_empty(4, 3, false, Image.FORMAT_RGB8)
	img.fill(Color(red, 0.3, 0.2))
	return img.save_jpg_to_buffer(0.85)

func upload_fixture(p: Node) -> void:
	# State after image decoding, before a remote response; no HTTP is sent.
	p.cap_session += 1
	p.cap_upload_bytes = jpeg_bytes()
	p.cap_photo_tex = p.fixture_texture
	p.cap_from_upload = true
	p.cap_photo_ref = ""
	p.cap_species = "cat"
	p.cap_coat = "tabby"
	p.cap_ai_species = "cat"
	p.cap_ai_coat = "tabby"
	p.cap_recog_label = "Before import"
	p.cap_recog_confidence = 0.95

func open_picker(p: Node) -> int:
	p.eval_replies.assign([null, "ok"])
	p._web_pick_file()
	check(p._upload_poll_timer != null, "production picker creates a poll timer")
	return p.cap_upload_token

func signal_callback(button: Button) -> Callable:
	check(button != null, "expected production button exists")
	if button == null:
		return Callable()
	var connections := button.pressed.get_connections()
	check(connections.size() == 1, "expected one production pressed callback")
	return connections[0]["callable"] if connections.size() == 1 else Callable()

func find_button(parent: Node, text: String) -> Button:
	if parent.is_queued_for_deletion():
		return null
	if parent is Button and parent.text == text:
		return parent
	for child in parent.get_children():
		var found := find_button(child, text)
		if found != null:
			return found
	return null

func invoke(callback: Callable) -> void:
	check(callback.is_valid(), "saved production callback remains callable")
	if callback.is_valid():
		callback.call()

func assert_imported(p: Node, message: String) -> void:
	check(p.current_screen == "home", message + ": import returns to home")
	check(S().pets().size() == 1 and S().active_pet().get("name") == "Imported" and S().inv("meat") == 29, message + ": new save is committed")
	check(not p._import_ui_busy and not p.settings_layer.visible, message + ": import UI releases its lock")

func assert_unchanged(data: Dictionary, disk: PackedByteArray, message: String) -> void:
	check(S().data == data and disk_bytes() == disk, message)

func _test_pending_upload() -> void:
	baseline()
	var p := probe()
	var old_token := open_picker(p)
	var timer: Timer = p._upload_poll_timer
	p._on_import_web_file_text(incoming_text())
	assert_imported(p, "pending upload")
	check(p._upload_poll_timer == null and timer.is_stopped() and p.cap_upload_token != old_token, "successful import invalidates pending upload token and stops its timer")
	var calls: int = p.eval_calls.size()
	p._poll_upload_mailbox()
	check(p.eval_calls.size() == calls, "late poll after import must not read an old upload")
	p.show_screen("capture")
	var new_token := open_picker(p)
	var new_timer: Timer = p._upload_poll_timer
	var data: Dictionary = S().data.duplicate(true)
	var disk := disk_bytes()
	# A stale cancellation must not close the new picker either.
	p.eval_replies.append(JSON.stringify({"token": str(old_token), "payload": "__CANCEL_PICKER__"}))
	p._poll_upload_mailbox()
	check(p._upload_poll_timer == new_timer and not new_timer.is_stopped() and p.cap_upload_token == new_token, "pre-import upload event cannot close a newly opened picker")
	assert_unchanged(data, disk, "stale upload event cannot modify imported progress")
	p.free()
	print("PASS import_invalidates_pending_upload_and_keeps_new_picker")

func pending_request(p: Node, digest: String) -> HTTPRequest:
	p.cap_recog_seq += 1
	p.cap_recog_active_seq = p.cap_recog_seq
	p.cap_recog_digest = digest
	var request := HTTPRequest.new()
	p.add_child(request)
	p.cap_http = request
	return request

func recognition_response() -> PackedByteArray:
	return JSON.stringify({"ok": true, "species": "cat", "coat": "black", "features": [], "confidence": 0.99}).to_utf8_buffer()

func _test_orange_tabby() -> void:
	baseline()
	var p := probe()
	upload_fixture(p)
	pending_request(p, "orange-tabby")
	var raw := {"ok":true, "species":"cat", "coat":"tabby", "confidence":0.95, "features":["橘色虎斑条纹","粉色耳朵内侧","绿色眼睛","条纹尾巴"]}
	p._on_recog_done(p.cap_recog_active_seq, "orange-tabby", HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(raw).to_utf8_buffer())
	check(p.cap_coat == "orange" and p.cap_ai_coat == "tabby" and not p.cap_manual_corrected, "orange tabby suggests orange while preserving the raw AI coat")
	check(p.cap_summary_label.text == "猫 · 橘色" and p.cap_confidence_label.text.contains("按橘色特征"), "explain the coat match without claiming 95 percent certainty")
	check(p.cap_recog_features == raw.features, "keep photo details for the appearance engine")
	p._on_coat_selected(3, p.cap_session)
	check(not p.cap_manual_corrected and p.cap_recog_features.size() == 4, "reselecting the suggestion keeps the real features")
	p._on_coat_selected(0, p.cap_session)
	check(p.cap_coat == "tabby" and p.cap_manual_corrected and p.cap_recog_features.is_empty(), "original tabby remains selectable")
	check(p.cap_confidence_label.text.contains("手动") and not p.cap_confidence_label.text.contains("%"), "a manual change never keeps AI confidence")
	p.free()
	var appearance = load("res://scripts/appearance.gd")
	for detail in ["橘色虎斑纹", "橙色虎斑条纹", "橘色的虎斑花纹", "橘黄色虎斑条纹"]:
		check(appearance.match_coat("cat", "tabby", [detail]) == "orange", "explicit orange tabby fur and stripe variants")
	for phrases in [[], ["橘色虎斑条纹项圈"], ["背景有橘色虎斑条纹"], ["不是橘色虎斑条纹"], ["橘色虎斑条纹", "橘白双色"], ["额头斑纹"], ["橘色眼睛"], ["橘色项圈"], ["不是橘色虎斑纹"], ["可能是橘色虎斑纹"], ["橘色虎斑纹", "白底橘斑"], ["橘色虎斑纹", "灰色虎斑"]]:
		check(appearance.match_coat("cat", "tabby", phrases) == "tabby", "ambiguous colour does not replace the original coat")
	check(appearance.match_coat("cat", "orangewhite", raw.features) == "orangewhite", "preserve explicit bicolour")
	check(appearance.match_coat("dog", "tabby", raw.features) == "tabby", "only apply this match to cats")
	print("PASS orange_tabby_and_manual_override")

func _test_pending_recognition() -> void:
	baseline()
	var p := probe()
	upload_fixture(p)
	var old_request := pending_request(p, "old-digest")
	var old_seq: int = p.cap_recog_active_seq
	var old_session: int = p.cap_session
	p._on_import_web_file_text(incoming_text())
	assert_imported(p, "pending recognition")
	check(p.cap_session != old_session and p.cap_recog_active_seq != old_seq, "successful import advances capture and invalidates recognition identity")
	check(p.cap_http == null and old_request.is_queued_for_deletion(), "successful import releases the old recognition request")
	check(p.cap_upload_bytes.is_empty() and p.cap_photo_tex == null and not p.cap_from_upload and p.cap_species == "" and p.cap_ai_species == "" and p.cap_recog_label == "", "successful import clears old temporary photo and recognition fields")
	var data: Dictionary = S().data.duplicate(true)
	var disk := disk_bytes()
	p._on_recog_done(old_seq, "old-digest", HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), recognition_response())
	check(p.current_screen == "home" and p.cap_species == "", "late pre-import success cannot rebuild confirmation on home")
	assert_unchanged(data, disk, "late recognition cannot change imported save")
	p.show_screen("capture")
	upload_fixture(p)
	var current_request := pending_request(p, "current-digest")
	var current_seq: int = p.cap_recog_active_seq
	var child_count: int = p.cap_stage.get_child_count()
	p._on_recog_done(old_seq, "old-digest", HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), recognition_response())
	p._on_recog_done(old_seq, "old-digest", HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	check(p.cap_http == current_request and not current_request.is_queued_for_deletion() and p.cap_recog_active_seq == current_seq, "old success/error callbacks cannot release a new recognition request")
	check(p.cap_species == "cat" and p.cap_coat == "tabby" and p.cap_stage.get_child_count() == child_count, "old callbacks cannot rewrite the new capture UI")
	p._on_recog_done(current_seq, "current-digest", HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), recognition_response())
	check(p.cap_coat == "black" and p.cap_confirm_ok != null, "current recognition response still reaches production confirmation")
	assert_unchanged(data, disk, "recognition alone does not commit a pet")
	p.free()
	print("PASS import_invalidates_recognition_without_breaking_current_response")

func _test_pending_match() -> void:
	baseline()
	var p := probe()
	p._cap_pick_sample(SAMPLE_CAT)
	p._cap_start_ritual()
	var old_match: int = p.cap_match_session
	var tween: Tween = p.cap_match_tween
	p._on_import_web_file_text(incoming_text())
	assert_imported(p, "pending matching animation")
	check(p.cap_match_session != old_match and p.cap_match_tween == null and not tween.is_running(), "successful import invalidates and stops the old matching Tween")
	p.show_screen("capture")
	var data: Dictionary = S().data.duplicate(true)
	var disk := disk_bytes()
	# Let the actual production Tween's previous deadline pass after re-entry.
	await create_timer(1.85).timeout
	check(p.current_screen == "capture" and p.cap_keep_btn == null and find_button(p.cap_stage, "打开样本库") != null, "old matching completion cannot open a result in a fresh capture")
	assert_unchanged(data, disk, "old matching completion cannot allocate a pet in the imported save")
	p.free()
	print("PASS import_cancels_matching_across_capture_reentry")

func _test_stale_confirm_buttons() -> void:
	baseline()
	var p := probe()
	p._cap_pick_sample(SAMPLE_CAT)
	var old_confirm := signal_callback(p.cap_confirm_ok)
	var old_change := signal_callback(p.cap_confirm_back)
	p._on_import_web_file_text(incoming_text())
	p.show_screen("capture")
	p._cap_pick_sample(SAMPLE_DOG)
	var new_confirm: Button = p.cap_confirm_ok
	var session: int = p.cap_session
	var data: Dictionary = S().data.duplicate(true)
	var disk := disk_bytes()
	invoke(old_confirm)
	invoke(old_change)
	check(p.cap_session == session and p.cap_confirm_ok == new_confirm and p.cap_match_tween == null and p.cap_species == "dog", "pre-import confirm/change-photo callbacks cannot restart or clear the new capture")
	assert_unchanged(data, disk, "stale confirmation callbacks keep imported state")
	p.free()
	print("PASS pre_import_confirmation_callbacks_are_inert")

func stale_pet() -> Dictionary:
	var pet: Dictionary = S()._default_pet_template("pet_999")
	pet["name"] = "Obsolete"
	pet["species"] = "cat"
	pet["coat"] = "tabby"
	pet["photo_hash"] = "old-capture-not-in-import"
	pet["photo_kind"] = "upload"
	return pet

func _test_stale_result_and_finalize() -> void:
	baseline()
	var p := probe()
	upload_fixture(p)
	p._cap_show_result()
	var old_keep := signal_callback(p.cap_keep_btn)
	var old_drop := signal_callback(find_button(p.cap_stage, "放弃"))
	var old_session: int = p.cap_session
	var old_photo_hash: String = p.cap_photo_hash
	p._on_import_web_file_text(incoming_text())
	assert_imported(p, "pending result")
	var data: Dictionary = S().data.duplicate(true)
	var disk := disk_bytes()
	p._cap_finalize(stale_pet(), old_session)
	invoke(old_keep)
	check(p.current_screen == "home" and not p.cap_finalize_busy, "old keep/finalize after import stays on home without busy lock")
	assert_unchanged(data, disk, "old keep/finalize cannot write to the imported save")
	check(S().list_upload_files().is_empty(), "rejected stale finalize must not write an orphan photo")
	p.show_screen("capture")
	p._cap_pick_sample(SAMPLE_DOG)
	p._cap_show_result()
	var new_keep: Button = p.cap_keep_btn
	var new_session: int = p.cap_session
	data = S().data.duplicate(true)
	disk = disk_bytes()
	invoke(old_drop)
	invoke(old_keep)
	p._cap_finalize(stale_pet(), old_session)
	check(p.cap_session == new_session and p.current_screen == "capture" and p.cap_keep_btn == new_keep and not new_keep.disabled, "stale result/drop/finalize cannot change a new capture result")
	assert_unchanged(data, disk, "stale result callbacks cannot mutate new-save data or bytes")
	new_keep.pressed.emit()
	check(S().pets().size() == 2 and S().find_pet_by_photo_hash(old_photo_hash).is_empty(), "new capture commits exactly once without the obsolete animal")
	check(not S().find_pet_by_photo_hash("sample|" + SAMPLE_DOG["file"]).is_empty(), "new capture keeps its own photo identity")
	var committed: Dictionary = S().data.duplicate(true)
	S().load_game()
	check(same_data(S().data, committed), "new capture after import survives reload")
	p.free()
	print("PASS stale_result_callbacks_and_finalize_cannot_cross_import")

func block_save() -> void:
	if FileAccess.file_exists(S().SAVE_TMP_PATH):
		DirAccess.remove_absolute(S().SAVE_TMP_PATH)
	check(DirAccess.make_dir_absolute(S().SAVE_TMP_PATH) == OK, "install real save-write failure fixture")

func unblock_save() -> void:
	check(DirAccess.remove_absolute(S().SAVE_TMP_PATH) == OK, "remove real save-write failure fixture")

func _test_failed_and_cancelled_imports() -> void:
	for operation in ["cancel", "empty", "invalid_root", "bad_bundle", "write_failure"]:
		baseline()
		var p := probe()
		upload_fixture(p)
		p._cap_show_result()
		var keep: Button = p.cap_keep_btn
		var session: int = p.cap_session
		var photo: PackedByteArray = p.cap_upload_bytes
		var data: Dictionary = S().data.duplicate(true)
		var disk := disk_bytes()
		p._import_ui_busy = true
		p.settings_layer.visible = true
		match operation:
			"cancel": p._on_import_web_cancel()
			"empty": p._on_import_web_file_text("")
			"invalid_root": p._on_import_web_file_text("[]")
			"bad_bundle": p._on_import_web_file_text(JSON.stringify({"format": "wrong", "save": {}, "uploads": {}}))
			"write_failure":
				block_save()
				p._on_import_web_file_text(incoming_text())
				unblock_save()
		check(p.current_screen == "capture" and p.cap_session == session and p.cap_keep_btn == keep and not keep.disabled and p.cap_upload_bytes == photo, operation + ": unsuccessful import preserves the existing capture result")
		check(not p._import_ui_busy and p.settings_layer.visible, operation + ": releases import lock and keeps settings usable")
		assert_unchanged(data, disk, operation + ": original memory and save bytes remain unchanged")
		keep.pressed.emit()
		check(S().pets().size() == 1 and p.current_screen == "home", operation + ": original result is still committable")
		check(FileAccess.file_exists(String(S().active_pet().get("photo", ""))), operation + ": retry retains and saves its original photo")
		p.free()
	print("PASS failed_and_cancelled_imports_preserve_capture_retry")

func _test_import_retry_and_non_capture_cleanup() -> void:
	baseline()
	var p := probe()
	upload_fixture(p)
	var session: int = p.cap_session
	var text := incoming_text()
	block_save()
	p._on_import_web_file_text(text)
	check(p.cap_session == session and p.current_screen == "capture", "failed import does not abort the prior capture")
	unblock_save()
	p._on_import_web_file_text(text)
	assert_imported(p, "retry after failed import")
	check(p.cap_session != session and p.cap_upload_bytes.is_empty(), "successful import retry now invalidates old capture")
	# Toolbar import is also available away from capture. Save replacement must
	# clean residual callbacks when already on home.
	upload_fixture(p)
	var request := pending_request(p, "residual-home-request")
	session = p.cap_session
	p._on_import_web_file_text(text)
	assert_imported(p, "import from home")
	check(p.cap_session != session and p.cap_http == null and request.is_queued_for_deletion() and p.cap_upload_bytes.is_empty(), "import from a non-capture screen also invalidates residual capture work")
	p.free()
	print("PASS import_retry_and_non_capture_cleanup")

func _test_reset_prompt_boundary() -> void:
	baseline()
	var p := probe("home")
	p._show_settings()
	p._confirm_reset(true)
	var escape := InputEventAction.new()
	escape.action = "ui_cancel"
	escape.pressed = true
	p._unhandled_input(escape)
	check(find_button(p, "确认重置") == null and p.settings_layer.visible, "Escape cancels the destructive prompt before closing settings")
	p._confirm_reset(true)
	var reset := find_button(p, "确认重置")
	var old_confirm := signal_callback(reset)
	check(reset.is_visible_in_tree() and not p.import_entry_suppressed, "web toolbar is available over reset confirmation")
	# Import through the independent web toolbar while the Godot prompt is open.
	var bundle: Dictionary = JSON.parse_string(incoming_text())
	bundle.save.pets.clear()
	for i in 4:
		var pet: Dictionary = S()._default_pet_template("pet_%d" % (40 + i))
		var filename: String = pet.id + ".jpg"
		pet.photo_kind = "upload"
		pet.photo = S().UPLOAD_DIR + "/" + filename
		bundle.uploads[filename] = Marshalls.raw_to_base64(jpeg_bytes(0.2 * i))
		bundle.save.pets.append(pet)
	p._on_import_web_file_text(JSON.stringify(bundle))
	check(S().pets().size() == 4 and S().list_upload_files().size() == 4, "fixture imported four partners and photos")
	check(find_button(p, "确认重置") == null, "import dismisses the previous reset prompt")
	var data: Dictionary = S().data.duplicate(true)
	var disk := disk_bytes()
	invoke(old_confirm)
	assert_unchanged(data, disk, "old reset confirmation cannot delete imported progress")
	for pet in data.pets:
		var photo := Marshalls.base64_to_raw(bundle.uploads[pet.photo.get_file()])
		check(FileAccess.file_exists(pet.photo) and FileAccess.get_file_as_bytes(pet.photo) == photo, "imported photo preserved " + pet.id)
	p._show_settings()
	p._confirm_reset(false)
	var fresh := find_button(p, "确认重置")
	invoke(old_confirm)
	check(find_button(p, "确认重置") == fresh, "old callback cannot dismiss a fresh prompt")
	fresh.pressed.emit()
	check(S().pets().is_empty() and S().list_upload_files().size() == 4, "new reset keeps uploaded photos when requested")
	p.free()
	print("CHECKED reset prompt cannot target a different save")

func _run() -> void:
	print("IMPORT_SESSION_BOUNDARY_START engine=", Engine.get_version_info().string, " user=", OS.get_user_data_dir())
	_test_pending_upload()
	_test_pending_recognition()
	_test_orange_tabby()
	await _test_pending_match()
	_test_stale_confirm_buttons()
	_test_stale_result_and_finalize()
	_test_failed_and_cancelled_imports()
	_test_import_retry_and_non_capture_cleanup()
	_test_reset_prompt_boundary()
	S().reset_game(true)
	if failed > 0:
		print("IMPORT_SESSION_BOUNDARY_FAIL")
		quit(1)
	else:
		print("IMPORT_SESSION_BOUNDARY_PASS")
		quit(0)
