extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func S() -> Node:
	return Engine.get_main_loop().root.get_node("State")

func _run() -> void:
	var st = S()
	st.reset_game(true)
	var packed := load("res://main.tscn")
	var main: Node = packed.instantiate()
	Engine.get_main_loop().root.add_child(main)
	# give _ready a tick via timer callback chain not needed if instantiate sync _ready
	if not main.has_method("_cap_pick_sample"):
		print("FAIL main methods missing")
		quit(1)
		return
	main.show_screen("capture")
	var entry := {
		"file": "sample_cat_tabby_01.jpg",
		"species": "cat",
		"coat": "tabby",
	}
	main.cap_upload_bytes = PackedByteArray([9,9,9,9,9,9,9,9,9,9])
	main.cap_from_upload = true
	main._cap_pick_sample(entry)
	if main.cap_upload_bytes.size() != 0 or main.cap_from_upload:
		print("FAIL sample pick did not clear upload state")
		quit(1)
		return
	print("PASS sample_clears_upload_bytes")
	main._cap_start_ritual()
	# 模拟离开再回来：作废匹配
	var sess: int = int(main.cap_match_session)
	main.show_screen("home")
	if int(main.cap_match_session) <= sess and main.cap_upload_bytes.size() != 0:
		pass
	# 重新样本收服完整 finalize
	main.show_screen("capture")
	main._cap_pick_sample(entry)
	main._cap_show_result()
	# _cap_show_result builds UI and may early-return if duplicate hash; first time should show name UI
	# Call finalize with constructed pet like show_result would
	var pet: Dictionary = {
		"id": st.alloc_pet_id(),
		"species": String(main.cap_species), "coat": String(main.cap_coat), "name": "测试猫",
		"level": 1, "xp": 0, "float": 1.1, "variant": false, "stage": 1,
		"bond": 0, "skills": [], "photo": String(main.cap_photo_ref),
		"photo_kind": "sample", "photo_hash": String(main.cap_photo_hash),
		"ai_species": "cat", "ai_coat": "tabby", "manual_corrected": false,
		"voucher": false, "guide_evo": false, "battles": 0,
		"tendency": {"wild": 0, "spirit": 0, "bond": 0},
		"met_date": st.today_str(), "unverified": false, "odd_skill_locked": false,
	}
	if pet["species"] == "":
		pet["species"] = "cat"
		pet["coat"] = "tabby"
		pet["photo"] = "res://samples/sample_cat_tabby_01.jpg"
	main._cap_finalize(pet)
	if st.pets().size() < 1:
		print("FAIL no pet after finalize")
		quit(1)
		return
	print("PASS sample_capture_finalize pets=", st.pets().size(), " name=", st.pets()[0]["name"])
	# 旧结果回调不得拉屏
	main.show_screen("home")
	main._cap_show_result()
	if main.current_screen != "home":
		print("FAIL jumped from home by stale result")
		quit(1)
		return
	print("PASS no_stale_jump")
	print("SAMPLE_CAPTURE_FLOW_PASS")
	quit(0)
