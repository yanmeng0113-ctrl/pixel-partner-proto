extends SceneTree

# Run only with an isolated user directory: this suite resets the test save.
# The only simulated boundary is a successful external recognition response.
# Confirmation, matching, cancellation and keeping all use real UI signals.
const SAMPLE_FILE := "sample_cat_tabby_01.jpg"
const UPLOAD_FILE := "sample_dog_goldenretriever_01.jpg"
const GAME_DATA = preload("res://scripts/gamedata.gd")
const CONFIRM_TEXT := "确认无误 · 匹配已有形象"
const SAMPLE_NAME := "国强"
const UPLOAD_NAME := "梓玥"

var main: Node
var finished := false

func _initialize() -> void:
	call_deferred("_run")

func S() -> Node:
	return root.get_node("State")

func _check(ok: bool, message: String) -> bool:
	if not ok:
		print("FAIL ", message)
	return ok

func _settle() -> void:
	await process_frame
	await process_frame

func _nodes(parent: Node, class_type: String) -> Array:
	var found: Array = []
	if not is_instance_valid(parent) or parent.is_queued_for_deletion():
		return found
	if parent.is_class(class_type) and (not (parent is CanvasItem) or parent.is_visible_in_tree()):
		found.append(parent)
	for child in parent.get_children():
		found.append_array(_nodes(child, class_type))
	return found

func _button(parent: Node, text: String) -> Button:
	for node in _nodes(parent, "Button"):
		if node.text == text:
			return node
	return null

func _press(parent: Node, text: String) -> bool:
	var button := _button(parent, text)
	if not _check(button != null and not button.disabled, "visible enabled button missing: " + text):
		return false
	button.pressed.emit()
	await _settle()
	return true

func _index_for(list: ItemList, metadata: String) -> int:
	for i in list.item_count:
		if String(list.get_item_metadata(i)) == metadata:
			return i
	return -1

func _all_locked(list: ItemList) -> bool:
	if list == null or list.item_count == 0:
		return false
	for i in list.item_count:
		if list.is_item_selectable(i):
			return false
	return list.focus_mode == Control.FOCUS_NONE

func _open_sample() -> bool:
	if main.current_screen == "home":
		if not await _press(main, "收服新伙伴"):
			return false
	if not await _press(main, "打开样本库"):
		return false
	var sample_button: Button
	for card in main.cap_samples_grid.get_children():
		var photo := card.get_node("Content/Photo") as TextureRect
		if photo.texture != null and photo.texture.resource_path == "res://samples/" + SAMPLE_FILE:
			sample_button = card.get_node("SelectSample") as Button
			break
	if not _check(sample_button != null, "sample library must show tabby sample button"):
		return false
	sample_button.pressed.emit()
	await _settle()
	return _check(_button(main.cap_stage, CONFIRM_TEXT) != null, "sample selection must build the confirmation button")

func _check_sample_lock() -> bool:
	var species: ItemList = main.cap_sp_opt
	var coat: ItemList = main.cap_coat_opt
	if not _check(_all_locked(species) and _all_locked(coat), "sample species and coat items must be locked"):
		return false
	var cat := _index_for(species, "cat")
	var dog := _index_for(species, "dog")
	var tabby := _index_for(coat, "tabby")
	var black := _index_for(coat, "black")
	if not _check(cat >= 0 and dog >= 0 and tabby >= 0 and black >= 0, "sample lock fixtures must exist"):
		return false
	# Forged signals and programmatic selection must not bypass read-only state.
	species.item_selected.emit(dog)
	coat.item_selected.emit(black)
	species.select(dog)
	coat.select(black)
	main._cap_update_features()
	if not _check(main.cap_species == "cat" and main.cap_coat == "tabby", "sample lock must protect authoritative species and coat"):
		return false
	species.select(cat)
	coat.select(tabby)
	main._cap_rebuild_coats()
	if not _check(_all_locked(coat), "rebuilt sample coat items must stay locked"):
		return false
	print("PASS sample_confirmation_and_lock")
	return true

func _wait_for_match() -> bool:
	if not await _press(main.cap_stage, CONFIRM_TEXT):
		return false
	var started := Time.get_ticks_msec()
	while _button(main.cap_stage, "收下它") == null and Time.get_ticks_msec() - started < 5000:
		await create_timer(0.05).timeout
	return _check(_button(main.cap_stage, "收下它") != null and _nodes(main.cap_stage, "LineEdit").size() == 1, "real matching Tween must reach name and keep controls")

func _keep_named(pet_name: String) -> bool:
	var names := _nodes(main.cap_stage, "LineEdit")
	if not _check(names.size() == 1, "result must contain exactly one name input"):
		return false
	var name_font: Font = names[0].get_theme_font("font")
	for ch in pet_name:
		if not _check(name_font.has_char(ch.unicode_at(0)), "capture name font must render " + ch):
			return false
	names[0].text = pet_name
	if not await _press(main.cap_stage, "收下它"):
		return false
	return _check(main.current_screen == "home", "keep button must return home")

func _reload_and_check(expected_count: int, pet_id: String, pet_name: String, photo: String) -> bool:
	if not _check(S().save_game(), "save must succeed"):
		return false
	S().data = S().default_data()
	S().load_game()
	var pet: Dictionary = S().get_pet(pet_id)
	return _check(S().pets().size() == expected_count and pet.get("name") == pet_name and pet.get("photo") == photo, "reload must preserve pet count, name and photo")

func _simulate_upload_success() -> bool:
	if main.current_screen == "home":
		if not await _press(main, "收服新伙伴"):
			return false
	var bytes := FileAccess.get_file_as_bytes("res://samples/" + UPLOAD_FILE)
	var image := Image.new()
	if not _check(image.load_jpg_from_buffer(bytes) == OK, "upload fixture must decode"):
		return false
	# Browser file decoding and the remote service are outside this native suite.
	# Feed the production response handler with a valid, matching request context.
	main.cap_from_upload = true
	main.cap_unverified = false
	main.cap_upload_bytes = bytes
	main.cap_photo_ref = ""
	main.cap_photo_tex = ImageTexture.create_from_image(image)
	main.cap_recog_seq += 1
	main.cap_recog_active_seq = main.cap_recog_seq
	main.cap_recog_digest = "qa-recognition-response"
	var response := {"ok": true, "species": "dog", "coat": "golden", "confidence": 0.99, "features": ["金色长毛", "垂耳"]}
	main._on_recog_done(main.cap_recog_active_seq, main.cap_recog_digest, HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(response).to_utf8_buffer())
	await _settle()
	return _check(_button(main.cap_stage, CONFIRM_TEXT) != null, "successful upload response must build confirmation")

func _check_upload_lock_and_change_coat() -> bool:
	var species: ItemList = main.cap_sp_opt
	var coat: ItemList = main.cap_coat_opt
	var dog := _index_for(species, "dog")
	var cat := _index_for(species, "cat")
	var golden := _index_for(coat, "golden")
	var blacklab := _index_for(coat, "blacklab")
	if not _check(_all_locked(species) and dog >= 0 and cat >= 0 and golden >= 0 and blacklab >= 0, "upload species locked and coat fixtures available"):
		return false
	species.item_selected.emit(cat)
	species.select(cat)
	main._cap_update_features()
	if not _check(main.cap_species == "dog", "upload species signal and rendering must not change authority"):
		return false
	species.select(dog)
	main._cap_rebuild_coats()
	if not _check(coat.is_item_selectable(blacklab) and coat.focus_mode == Control.FOCUS_ALL, "rebuilt successful upload coat must remain editable"):
		return false
	coat.select(blacklab)
	coat.item_selected.emit(blacklab)
	await _settle()
	if not _check(main.cap_species == "dog" and main.cap_coat == "blacklab" and main.cap_manual_corrected, "real coat selection must update only upload coat"):
		return false
	coat.select(golden)
	main._cap_update_features()
	if not _check(main.cap_coat == "blacklab", "feature rendering must not copy an unsignalled UI choice into state"):
		return false
	coat.select(blacklab)
	print("PASS upload_species_lock_and_coat_edit")
	return true

func _check_collection_goals() -> bool:
	var st := S()
	var original: Dictionary = st.data.duplicate(true)
	# Simulate an older save with a real pet but only partial collection flags.
	st.data["dex"] = {"cat:tabby": false, "cat:black": false, "unknown:coat": true}
	var progress: Dictionary = main._collection_progress()
	if not _check(progress.lit.size() == 1 and progress.lit.has("cat:tabby"), "count roster and valid unlocked coats only"):
		return false
	var next: Dictionary = progress.next_sample
	if not _check(next.species != "cat", "offer a new species before another cat coat"):
		return false
	main.show_screen("dex")
	var tiles := _nodes(main.dex_body, "TextureButton")
	if not _check(tiles.size() == progress.total and not progress.available.has("cat:tabby"), "every coat opens a detail and owned coats are excluded from suggestions"):
		return false
	var before: Dictionary = st.data.duplicate(true)
	var matched := false
	for tile in tiles:
		if tile.get_meta("coat_key") != "cat:orange":
			continue
		tile.pressed.emit()
		await _settle()
		if not _check(main.dex_entry == "cat:orange" and st.data == before, "opening a detail never lights a coat") or not await _press(main.dex_body, "样本相遇"):
			return false
		matched = main.current_screen == "capture" and main.cap_coat == "orange" and main.cap_species == "cat" and not main.cap_from_upload and main.cap_http == null
		break
	if not _check(matched and st.data == before and _button(main.cap_stage, CONFIRM_TEXT) != null, "tap orange coat for confirmation without consuming a photo or calling recognition"):
		return false
	main.show_screen("dex")
	await _settle()
	var actions := _nodes(main.dex_body, "Button").filter(func(b): return b.text.begins_with("样本相遇"))
	if not _check(actions.size() == 1, "one collection action"):
		return false
	actions[0].pressed.emit()
	await _settle()
	if not _check(main.current_screen == "capture" and main.cap_photo_ref == "res://samples/" + String(next.file) and _button(main.cap_stage, CONFIRM_TEXT) != null, "suggested sample opens normal confirmation"):
		return false
	# Simulate an old partial library. All 31 samples now cover the entire dex.
	var all_samples: Array = main.sample_entries
	main.sample_entries = all_samples.slice(0, 19)
	for entry in main.sample_entries:
		st.data.dex["%s:%s" % [entry.species, entry.coat]] = true
	main.show_screen("dex")
	await _settle()
	if not await _press(main.dex_body, "去拍照收服") or not _check(main.current_screen == "capture", "sample library complete leads to capture"):
		return false
	main.sample_entries = all_samples
	for entry in main.sample_entries:
		st.data.dex["%s:%s" % [entry.species, entry.coat]] = true
	main.show_screen("dex")
	await _settle()
	if not await _press(main.dex_body, "去探索") or not _check(main.current_screen == "explore", "full collection opens exploration"):
		return false
	st.data = original
	main.show_screen("home")
	print("PASS collection_revisit_and_completion")
	return true

func _flows() -> bool:
	# Characters outside the bundled font still belong in the saved name.
	if not _check(main._sanitize_pet_name(" 龘猫 ", "猫") == "龘猫", "name sanitizing must preserve uncommon Unicode"):
		return false
	if not await _open_sample() or not _check_sample_lock():
		return false
	# 确认页藏起网页右下「导入存档」；直接点左上「← 返回小屋」后必须恢复。
	if not _check(main.import_entry_suppressed, "confirmation must suppress the HTML import entry"):
		return false
	if not await _press(main, "← 返回小屋"):
		return false
	if not _check(main.current_screen == "home" and not main.import_entry_suppressed, "returning home from confirmation must restore the HTML import entry"):
		return false
	print("PASS import_entry_restored_after_confirm_back_home")
	if not await _open_sample():
		return false
	# Leave while the real match Tween is still pending; its callback cannot reopen results.
	if not await _press(main.cap_stage, CONFIRM_TEXT) or not await _press(main, "← 返回小屋"):
		return false
	await create_timer(1.85).timeout
	if not _check(main.current_screen == "home" and _button(main, "收下它") == null and S().pets().is_empty(), "leaving mid-match must cancel the pending result and keep save unchanged"):
		return false
	if not _check(main._collection_progress().seen.is_empty(), "cancelling the match never lights the tile"):
		return false
	print("PASS matching_cancel_has_no_late_result")
	if not await _open_sample():
		return false
	if not await _press(main.cap_stage, "换一张"):
		return false
	if not _check(_button(main.cap_stage, "打开样本库") != null and S().pets().is_empty(), "change photo must return to source without adding a pet"):
		return false
	if not await _open_sample() or not await _wait_for_match():
		return false
	main.cap_result_name_edit.text = "取名后放弃"
	if not await _press(main.cap_stage, "放弃"):
		return false
	if not _check(_button(main.cap_stage, "打开样本库") != null and S().pets().is_empty(), "discard must return to source without adding a pet"):
		return false
	var progress: Dictionary = main._collection_progress()
	if not _check(progress.seen.has("cat:tabby") and progress.lit.is_empty() and S().data.encounters["cat:tabby"].source == "sample", "confirmed sample without keep is a sighting, never ownership"):
		return false
	print("PASS sample_change_photo_and_discard")
	if not await _open_sample() or not await _wait_for_match() or not await _keep_named(SAMPLE_NAME):
		return false
	var sample: Dictionary = S().active_pet().duplicate(true)
	if not _check(S().pets().size() == 1 and sample.get("species") == "cat" and sample.get("coat") == "tabby" and sample.get("photo_kind") == "sample", "sample keep must create one correct sample pet"):
		return false
	if not _reload_and_check(1, String(sample["id"]), SAMPLE_NAME, "res://samples/" + SAMPLE_FILE):
		return false
	print("PASS sample_confirm_match_rename_keep_reload")
	if not await _check_collection_goals():
		return false
	var expected_hash := "sample|" + SAMPLE_FILE
	# 同一样本再走完整收服：结果页应直接拦截，或收下也不增员
	if not await _open_sample():
		return false
	if not _check(main._photo_content_hash() == expected_hash, "sample photo hash must be sample|<file> even without raw JPG bytes"):
		return false
	if not await _press(main.cap_stage, CONFIRM_TEXT):
		return false
	await create_timer(1.85).timeout
	await _settle()
	if main.current_screen == "petcare":
		pass  # blocked inside _cap_show_result
	elif _button(main.cap_stage, "收下它") != null:
		var name_inputs := _nodes(main.cap_stage, "LineEdit")
		if name_inputs.size() == 1:
			name_inputs[0].text = "SHOULD-NOT-ADD"
		_button(main.cap_stage, "收下它").pressed.emit()
		await _settle()
	else:
		return _check(false, "repeat sample must redirect to petcare or show keep for finalize guard")
	if not _check(S().pets().size() == 1 and String(S().pets()[0].get("name", "")) == SAMPLE_NAME, "same sample full flow must stay at one pet"):
		return false
	print("PASS sample_repeat_capture_blocked")
	# 忙锁/去重：对同样本路径连续 finalize 两次
	var clone: Dictionary = S().pets()[0].duplicate(true)
	clone["id"] = S().alloc_pet_id()
	clone["name"] = "DOUBLE-CLICK"
	clone["photo_hash"] = expected_hash
	clone["photo"] = "res://samples/" + SAMPLE_FILE
	main.show_screen("capture")
	main.cap_from_upload = false
	main.cap_photo_ref = "res://samples/" + SAMPLE_FILE
	main.cap_finalize_busy = false
	var duplicate_session: int = main.cap_session
	main._cap_finalize(clone, duplicate_session)
	main._cap_finalize(clone, duplicate_session)
	if not _check(S().pets().size() == 1, "double finalize on same sample must not add a second pet"):
		return false
	print("PASS sample_double_finalize_blocked")
	if main.current_screen != "home" and main.current_screen != "capture":
		main.show_screen("home")
		await _settle()
	if not await _simulate_upload_success() or not await _check_upload_lock_and_change_coat():
		return false
	if not await _press(main.cap_stage, "换一张"):
		return false
	if not _check(_button(main.cap_stage, "打开样本库") != null and S().pets().size() == 1, "upload change photo must return to source without adding a pet"):
		return false
	if not await _open_sample():
		return false
	if not _check(main.cap_upload_bytes.is_empty() and not main.cap_from_upload and main.cap_photo_ref == "res://samples/" + SAMPLE_FILE, "choosing a sample after upload must clear upload bytes and use sample photo"):
		return false
	if not await _press(main.cap_stage, "换一张"):
		return false
	print("PASS sample_clears_upload_state")
	if not await _simulate_upload_success() or not await _check_upload_lock_and_change_coat() or not await _wait_for_match() or not await _keep_named(UPLOAD_NAME):
		return false
	var upload: Dictionary = S().pets()[1].duplicate(true)
	var photo := String(upload.get("photo", ""))
	if not _check(S().pets().size() == 2 and upload.get("species") == "dog" and upload.get("coat") == "blacklab" and upload.get("photo_kind") == "upload" and upload.get("manual_corrected") == true, "upload keep must create one pet with the corrected coat"):
		return false
	if not _check(photo.begins_with("user://uploads/") and FileAccess.file_exists(photo), "kept upload photo must exist in the save directory"):
		return false
	var before := FileAccess.get_file_as_bytes(photo)
	var restored := Image.new()
	if not _check(restored.load_jpg_from_buffer(before) == OK, "saved upload must be valid JPEG"):
		return false
	if not _reload_and_check(2, String(upload["id"]), UPLOAD_NAME, photo):
		return false
	if not _check(FileAccess.get_file_as_bytes(photo) == before and S().get_pet(String(sample["id"])).get("name") == SAMPLE_NAME, "reload must preserve upload bytes and the earlier sample"):
		return false
	if not _check(S().data.encounters.has("dog:blacklab") and S().data.encounters["dog:blacklab"].source == "upload" and not S().data.encounters.has("dog:golden"), "only confirmed corrected coat enters the journal"):
		return false
	print("PASS upload_response_confirm_correct_rename_keep_reload")
	return true

func _run() -> void:
	print("CAPTURE_FLOW_START engine=", Engine.get_version_info().string, " user=", OS.get_user_data_dir())
	create_timer(25.0).timeout.connect(func() -> void:
		if not finished:
			print("FAIL capture flow watchdog timed out")
			quit(1))
	S().reset_game(true)
	var packed := load("res://main.tscn") as PackedScene
	if not _check(packed != null, "main scene must load"):
		quit(1)
		return
	main = packed.instantiate()
	root.add_child(main)
	await _settle()
	var ok := await _flows()
	finished = true
	main.queue_free()
	await _settle()
	if ok:
		print("SAMPLE_CAPTURE_FLOW_PASS")
		quit(0)
	else:
		print("SAMPLE_CAPTURE_FLOW_FAIL")
		quit(1)
