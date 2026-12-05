extends SceneTree

# Run in an isolated test project/user directory. No request leaves this process:
# only the HTTP dispatch is replaced; upload decoding, callbacks and UI are real.
const MOCK_MAIN_SOURCE := """extends "res://scripts/main.gd"
var sent_payloads: Array[String] = []
var dispatch_error: Error = OK
func _send_recognition_request(payload: String) -> Error:
	sent_payloads.append(payload)
	return dispatch_error
"""

const CONFIRM := "确认无误 · 匹配已有形象"
const GOOD := {"ok": true, "species": "cat", "coat": "black", "features": ["纯黑毛"], "confidence": 0.95}
var main: Node
var photo_a: PackedByteArray
var photo_b: PackedByteArray

func _initialize() -> void:
	call_deferred("_run")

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

func _button(text: String) -> Button:
	for node in _nodes(main.cap_stage, "Button"):
		if node.text == text:
			return node
	return null

func _press(text: String) -> bool:
	var button := _button(text)
	if not _check(button != null and not button.disabled, "missing action: " + text):
		return false
	button.pressed.emit()
	await _settle()
	return true

func _upload(bytes: PackedByteArray) -> void:
	if main.current_screen != "capture":
		main.show_screen("capture")
	main._on_web_file([Marshalls.raw_to_base64(bytes)])
	await _settle()

func _reply(result: int, code: int, body: Variant) -> void:
	var bytes: PackedByteArray = body.to_utf8_buffer() if body is String else JSON.stringify(body).to_utf8_buffer()
	main.cap_http.request_completed.emit(result, code, PackedStringArray(), bytes)
	await _settle()

func _recovery_ready(expected: PackedByteArray) -> bool:
	return _check(main.cap_upload_bytes == expected and main.cap_photo_tex != null and main.cap_from_upload, "transient failure must retain only the current photo") \
		and _check(main.cap_retry_ready and main.cap_unverified and main.cap_ai_species == "" and main.cap_species == "", "transient failure must invalidate recognition authority") \
		and _check(_button("重试这张") != null and _button("换一张") != null and _button("返回") != null, "transient failure must expose three explicit actions") \
		and _check(_button(CONFIRM) == null and _nodes(main.cap_stage, "ItemList").is_empty(), "failure must not expose confirmation or manual species/coat selection")

func _cleared() -> bool:
	return _check(main.cap_upload_bytes.is_empty() and main.cap_photo_tex == null and not main.cap_from_upload and not main.cap_retry_ready, "cancel/rejection must clear the temporary photo") \
		and _check(main.cap_ai_species == "" and main.cap_recog_active_seq == -1, "cancel/rejection must invalidate recognition authority and callbacks") \
		and _check(_button("重试这张") == null and _button(CONFIRM) == null, "cancel/rejection must not leave retry or confirmation controls")

func _timeout_retry_success() -> bool:
	await _upload(photo_a)
	var first_seq: int = main.cap_recog_active_seq
	var digest: String = main.cap_recog_digest
	var count: int = main.sent_payloads.size()
	await _reply(HTTPRequest.RESULT_TIMEOUT, 0, {})
	if not _recovery_ready(photo_a):
		return false
	await _settle()
	if not _check(main.sent_payloads.size() == count, "failure must never retry automatically"):
		return false
	# A duplicate callback for the already failed request cannot grant authority.
	main._on_recog_done(first_seq, digest, HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(GOOD).to_utf8_buffer())
	if not _recovery_ready(photo_a):
		return false
	# Even an attempted confirmation stays on recovery, without manual selection.
	main._cap_show_confirm()
	await _settle()
	if not _recovery_ready(photo_a):
		return false
	var retry := _button("重试这张")
	retry.pressed.emit()
	retry.pressed.emit() # Same-frame double tap on a queued-for-deletion control.
	await _settle()
	if not _check(main.sent_payloads.size() == count + 1 and main.cap_recog_active_seq > first_seq, "manual retry must dispatch once with a fresh sequence"):
		return false
	if not _check(main.sent_payloads[-1] == main.sent_payloads[-2], "retry must submit the same normalized photo"):
		return false
	var current_http: HTTPRequest = main.cap_http
	main._on_recog_done(first_seq, digest, HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(GOOD).to_utf8_buffer())
	if not _check(main.cap_http == current_http and main.cap_unverified and _button(CONFIRM) == null, "old success must not replace the current retry"):
		return false
	await _reply(HTTPRequest.RESULT_SUCCESS, 200, GOOD)
	if not _check(_button(CONFIRM) != null and not main.cap_unverified and main.cap_ai_species == "cat" and not main.cap_retry_ready, "only a valid current success may open confirmation"):
		return false
	print("PASS retry_timeout_manual_success")
	return true

func _temporary_failures() -> bool:
	var cases := [
		{"code": 200, "body": {"ok": false, "reason": "ai_error"}},
		{"code": 200, "body": {"ok": false, "reason": "parse"}},
		{"code": 502, "body": "<html>upstream unavailable</html>"},
		{"code": 200, "body": {"ok": true, "species": "cat", "coat": "black", "features": [], "confidence": 99}},
		{"code": 200, "body": {"ok": true, "species": "unknown", "coat": "unknown", "features": [], "confidence": 0.9}},
		{"code": 200, "body": {"ok": true, "species": "cat", "coat": "black", "features": [{"text": "黑毛"}], "confidence": 0.9}},
		{"code": 200, "body": {"ok": true, "species": "cat", "coat": "black", "features": [["黑毛"]], "confidence": 0.9}},
		{"code": 200, "body": {"ok": false, "reason": {"type": "face"}}},
		{"code": 200, "body": {"ok": false, "reason": ["face"]}},
	]
	for item in cases:
		await _upload(photo_a)
		var count: int = main.sent_payloads.size()
		await _reply(HTTPRequest.RESULT_SUCCESS, item.code, item.body)
		if not _recovery_ready(photo_a) or not _check(main.sent_payloads.size() == count, "temporary error must await the user's retry"):
			return false
	main.dispatch_error = ERR_CANT_CONNECT
	await _upload(photo_a)
	if not _recovery_ready(photo_a):
		return false
	var count: int = main.sent_payloads.size()
	var retry := _button("重试这张")
	retry.pressed.emit()
	retry.pressed.emit()
	await _settle()
	main.dispatch_error = OK
	if not _recovery_ready(photo_a) or not _check(main.sent_payloads.size() == count + 1, "an old retry button must not dispatch twice when connection fails synchronously"):
		return false
	print("PASS retry_network_model_parse_failures")
	return true

func _explicit_rejections() -> bool:
	for reason in ["face", "no_animal", "uncertain", "budget", "rate_limited", "forbidden", "bad_image"]:
		await _upload(photo_a)
		var seq: int = main.cap_recog_active_seq
		var digest: String = main.cap_recog_digest
		var count: int = main.sent_payloads.size()
		var code := 429 if reason == "budget" or reason == "rate_limited" else 200
		await _reply(HTTPRequest.RESULT_SUCCESS, code, {"ok": false, "reason": reason})
		if not _cleared():
			return false
		main._cap_retry_recognition()
		main._on_recog_done(seq, digest, HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(GOOD).to_utf8_buffer())
		if not _cleared() or not _check(main.sent_payloads.size() == count, "explicit rejection must not allow retrying the cleared photo"):
			return false
	print("PASS retry_explicit_rejections_clear_photo")
	return true

func _change_and_leave() -> bool:
	await _upload(photo_a)
	await _reply(HTTPRequest.RESULT_TIMEOUT, 0, {})
	if not await _press("换一张") or not _cleared():
		return false
	if not _check(main.current_screen == "capture" and _button("打开样本库") != null, "change photo must return to source choice"):
		return false
	await _upload(photo_a)
	var seq: int = main.cap_recog_active_seq
	var digest: String = main.cap_recog_digest
	await _reply(HTTPRequest.RESULT_TIMEOUT, 0, {})
	if not await _press("返回") or not _cleared():
		return false
	if not _check(main.current_screen == "home", "return must leave capture"):
		return false
	main._on_recog_done(seq, digest, HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(GOOD).to_utf8_buffer())
	if not _cleared():
		return false
	print("PASS retry_change_and_return_clear_photo")
	return true

func _replace_pending_upload() -> bool:
	await _upload(photo_a)
	var old_seq: int = main.cap_recog_active_seq
	var old_digest: String = main.cap_recog_digest
	await _upload(photo_b)
	var current_http: HTTPRequest = main.cap_http
	var current_seq: int = main.cap_recog_active_seq
	main._on_recog_done(old_seq, old_digest, HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), PackedByteArray())
	main._on_recog_done(old_seq, old_digest, HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(GOOD).to_utf8_buffer())
	if not _check(main.cap_http == current_http and main.cap_recog_active_seq == current_seq and main.cap_upload_bytes == photo_b and main.cap_unverified, "late response from replaced upload must not alter the new photo or request"):
		return false
	await _reply(HTTPRequest.RESULT_SUCCESS, 200, {"ok": true, "species": "dog", "coat": "golden", "features": ["金色长毛"], "confidence": 0.99})
	if not _check(main.cap_ai_species == "dog" and _button(CONFIRM) != null, "newest photo's response must remain usable"):
		return false
	await _upload(photo_a)
	old_seq = main.cap_recog_active_seq
	old_digest = main.cap_recog_digest
	main.show_screen("home")
	main._on_recog_done(old_seq, old_digest, HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(GOOD).to_utf8_buffer())
	if not _cleared():
		return false
	print("PASS retry_upload_replacement_and_leave")
	return true

func _run() -> void:
	var state := root.get_node("State")
	state.data = state.default_data()
	# Defer compiling the subclass until the State autoload is available.
	var script := GDScript.new()
	script.source_code = MOCK_MAIN_SOURCE
	if not _check(script.reload() == OK, "mock network subclass must compile"):
		quit(1)
		return
	main = script.new()
	root.add_child(main)
	await _settle()
	photo_a = FileAccess.get_file_as_bytes("res://samples/sample_cat_tabby_01.jpg")
	photo_b = FileAccess.get_file_as_bytes("res://samples/sample_dog_goldenretriever_01.jpg")
	var passed := _check(not photo_a.is_empty() and not photo_b.is_empty() and photo_a != photo_b, "distinct upload fixtures must exist")
	if passed:
		passed = await _timeout_retry_success()
	if passed:
		passed = await _temporary_failures()
	if passed:
		passed = await _explicit_rejections()
	if passed:
		passed = await _change_and_leave()
	if passed:
		passed = await _replace_pending_upload()
	passed = _check(state.pets().is_empty(), "retries and failures must not capture or persist a pet") and passed
	main.queue_free()
	await _settle()
	if passed:
		print("RECOGNITION_RETRY_PASS")
	quit(0 if passed else 1)
