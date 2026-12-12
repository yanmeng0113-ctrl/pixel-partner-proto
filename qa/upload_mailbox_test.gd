extends SceneTree

# Execute the production Godot opening/timer/consumer code. Only the external eval
# boundary and the recognition HTTP/UI are injected. This is not a Web/WASM test.
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failed += 1
		print("FAIL ", message)

func probe() -> Node:
	var p: Node = load("res://qa/upload_mailbox_main.gd").new()
	p.current_screen = "capture"
	root.add_child(p)
	return p

func open_picker(p: Node) -> int:
	p.eval_replies.assign([null, "ok"])
	p._web_pick_file()
	check(p._upload_poll_timer != null and not p._upload_poll_timer.is_stopped(), "successful opening starts the upload timer")
	check(p.eval_calls.back().contains("var token = %d;" % p.cap_upload_token), "actual GDScript injects the current token into the open request")
	return p.cap_upload_token

func deliver(p: Node, token: int, payload: Variant) -> void:
	p.eval_replies.append(JSON.stringify({"token": str(token), "payload": payload}))
	# Exercise the actual timeout connection and production mailbox consumer.
	p._upload_poll_timer.timeout.emit()

func _run() -> void:
	print("UPLOAD_MAILBOX_START")
	var p := probe()
	check(p._upload_poll_timer == null and p.eval_calls.is_empty(), "an inactive probe creates no upload poll or eval")
	p._poll_upload_mailbox()
	check(p.eval_calls.is_empty(), "inactive upload polling is a no-op")
	p.free()
	print("PASS upload_inactive_until_started")

	for opening_result in ["missing", "failed", null]:
		p = probe()
		p.eval_replies.assign([null, opening_result, null])
		p._web_pick_file()
		check(p._upload_poll_timer == null, "missing shell/eval failure does not leave a timer")
		check(p.messages.size() == 1 and p.messages[0].contains("未能打开"), "opening failure has visible feedback")
		check(p.eval_calls.size() == 3, "failed opening clears both stale and partial state")
		p.free()
	print("PASS upload_open_failures_are_visible_and_idle")

	p = probe()
	var img := Image.create_empty(4, 3, false, Image.FORMAT_RGB8)
	img.fill(Color(0.3, 0.5, 0.8))
	var jpeg := img.save_jpg_to_buffer(0.85)
	var encoded := Marshalls.raw_to_base64(jpeg)
	var token := open_picker(p)
	var timer: Timer = p._upload_poll_timer
	p.eval_replies.append("")
	timer.timeout.emit()
	check(p._upload_poll_timer == timer and p.recognized.is_empty(), "empty mailbox keeps the active selection available")
	deliver(p, token, encoded)
	check(p.recognized == [Vector2i(4, 3)] and p.cap_upload_bytes == jpeg and p.cap_from_upload, "production consumer decodes the current JPEG and starts recognition once")
	check(p._upload_poll_timer == null and timer.is_stopped() and p.cap_upload_token != token, "successful consumption stops the timer and invalidates its token")
	var calls: int = p.eval_calls.size()
	p._poll_upload_mailbox()
	check(p.eval_calls.size() == calls and p.recognized.size() == 1, "repeated polling cannot consume a completed upload again")
	print("PASS upload_success_consumes_once_and_stops")

	for result in ["__CANCEL_PICKER__", "__ERR_DECODE__", "__ERR_HEIC__"]:
		token = open_picker(p)
		timer = p._upload_poll_timer
		var message_count: int = p.messages.size()
		deliver(p, token, result)
		check(p._upload_poll_timer == null and timer.is_stopped() and p.cap_upload_token != token, "cancel/error releases the timer and token: " + result)
		check(p.recognized.size() == 1, "cancel/error must not start recognition: " + result)
		if result != "__CANCEL_PICKER__":
			check(p.messages.size() == message_count + 1, "decode failures give visible feedback")
	print("PASS upload_cancel_and_errors_stop_polling")

	var old_token := open_picker(p)
	var old_timer: Timer = p._upload_poll_timer
	token = open_picker(p)
	timer = p._upload_poll_timer
	check(old_timer.is_stopped() and old_token != token, "reopening stops the old timer and allocates a fresh token")
	deliver(p, old_token, encoded)
	check(p._upload_poll_timer == timer and p.recognized.size() == 1, "stale mailbox result cannot stop or mutate the current upload")
	deliver(p, token, encoded)
	check(p.recognized.size() == 2 and p._upload_poll_timer == null, "the current result remains usable after a stale result")
	print("PASS upload_stale_token_does_not_clear_new_session")

	token = open_picker(p)
	timer = p._upload_poll_timer
	deliver(p, token, {"wrong": "payload type"})
	check(p._upload_poll_timer == null and timer.is_stopped() and p.messages.back().contains("结果无效"), "invalid current payload fails visibly and releases polling")
	check(p.recognized.size() == 2, "invalid payload cannot start recognition")
	print("PASS upload_invalid_payload_is_recoverable")

	token = open_picker(p)
	timer = p._upload_poll_timer
	p.eval_replies.append(null)
	timer.timeout.emit()
	check(p._upload_poll_timer == null and timer.is_stopped() and p.messages.back().contains("未能接收"), "poll eval failure is visible and stops polling")
	check(p.recognized.size() == 2 and p.cap_upload_token != token, "poll eval failure invalidates its token without recognition")
	print("PASS upload_poll_eval_failure_is_recoverable")

	var st := root.get_node("State")
	var saved: Dictionary = st.data.duplicate(true)
	var known: Dictionary = st._default_pet_template("pet_1")
	p.cap_from_upload = true
	p.cap_upload_bytes = jpeg
	known["photo_hash"] = p._photo_content_hash()
	st.data["pets"] = [known]
	st.data["active_pet"] = known["id"]
	token = open_picker(p)
	deliver(p, token, encoded)
	check(p.current_screen == "petcare" and p.recognized.size() == 2 and st.pets().size() == 1, "duplicate JPEG returns to existing pet without another recognition")
	st.data = saved
	p.current_screen = "capture"
	print("PASS duplicate_photo_skips_recognition")

	token = open_picker(p)
	timer = p._upload_poll_timer
	p.show_screen("home")
	check(p.current_screen == "home" and p._upload_poll_timer == null and timer.is_stopped(), "production screen exit stops upload polling")
	check(p.cap_upload_token != token and p.cap_upload_bytes.is_empty() and not p.cap_from_upload, "screen exit invalidates the token and temporary photo")
	calls = p.eval_calls.size()
	p._poll_upload_mailbox()
	check(p.eval_calls.size() == calls, "late timeout after exit is inert")
	p.free()
	print("PASS upload_screen_exit_cleans_session")

	if failed > 0:
		print("UPLOAD_MAILBOX_FAIL")
		quit(1)
		return
	print("UPLOAD_MAILBOX_PASS")
	quit(0)
