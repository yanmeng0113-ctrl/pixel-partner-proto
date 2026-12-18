extends SceneTree
const Journal = preload("res://scripts/field_journal.gd")
const Day := "2026-12-14"
var main: Node
var state: Node
var assertions := 0
var failures := 0
var start_time := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, label: String) -> void:
	assertions += 1
	if not condition:
		failures += 1
		print("FAIL ",label)

func ticks(n := 7) -> void:
	for i in n:
		await process_frame

func screen(css: Vector2i) -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = css
	await ticks()

func control_visible(control: Control, label: String) -> void:
	var box: Rect2 = root.get_stretch_transform() * control.get_global_rect()
	print(label, " x/y/w/h: ", box)
	check(control.is_visible_in_tree(), label + " not visible")
	check(box.size.y >= 43.9, label + " touch under 44")
	check(box.position.x >= -0.4 and box.end.x <= root.size.x + 0.4 and control.size.x >= control.get_combined_minimum_size().x - 1.0,label + " overflows horizontally")
	if label.contains("invite") or root.size.x == 390:
		check(box.position.y > 0 and box.end.y <= root.size.y - 60, label + " below safe viewport")

func test_pools() -> void:
	var n := 0
	for chapter in GameData.CHAPTERS:
		var trail: Array = Journal.TRAILS[chapter.id]
		# All possible sets of seen coats, including out-of-order save imports.
		for mask in (1 << trail.size()):
			var save: Dictionary = state.default_data()
			var expected: Array = []
			for i in trail.size():
				if mask & (1 << i):
					save.dex[trail[i]] = true
				else:
					expected.append(trail[i])
			var before := save.duplicate(true)
			var options := Journal.options(chapter.id,save.dex)
			check(save == before, "selection mutates save")
			check(options.size() == mini(2,expected.size()), "choice count")
			if not expected.is_empty():
				check(options[0] == expected[0], "default order")
				if expected.any(func(k): return k.get_slice(":",0) != expected[0].get_slice(":",0)):
					check(options[0].get_slice(":",0) != options[1].get_slice(":",0), "distinct talent")
			for key in options:
				var candidate := save.duplicate(true)
				check(Journal.visit(candidate, chapter.id, Day, key) == key, "wrong pick")
				check(candidate.encounters.size() == 1 and candidate.encounters[key].source == chapter.id and candidate.pets.is_empty() and candidate.dex == save.dex and candidate.inventory == before.inventory,"visitor ownership or drop")
			var fallback: String = expected[0] if not expected.is_empty() else ""
			check(Journal.visit(save,chapter.id,Day,"invalid:coat") == fallback,"forged")
			n+=1
	print("CHECKED all ",n," route masks")
	var old: Dictionary = state.default_data()
	check(Journal.visit(old, "park", Day, "koi:koi") == "goldfish:goldfish","foreign area")
	check(Journal.visit(old, "park", Day, "goldfish:goldfish") == "cat:orange","stale target")
	check(Journal.visit(old, "park", Day, "cat:blue") != "cat:blue","not offered")
	check(Journal.visit(old,"bad",Day,"cat:orange") == "", "bad area")

func _run() -> void:
	start_time = Time.get_ticks_msec()
	state = root.get_node("State")
	if FileAccess.file_exists(state.SAVE_PATH) or OS.get_user_data_dir().get_file() != "pixel-partner-qa-world_test":
		print("FAIL QA sandbox required")
		quit(1)
		return
	var scene := load("res://main.tscn") as PackedScene
	main = scene.instantiate()
	root.add_child(main)
	await ticks()
	check(main.first_visit and main.home_invite.is_visible_in_tree(), "empty home invitation")
	check(not main.home_pet_tex.is_visible_in_tree() and not main.resource_bar.visible and not main.home_brief.visible and not main.home_shortcuts.is_visible_in_tree(), "empty home not showing a fake pet or quests")
	check(not FileAccess.file_exists(state.SAVE_PATH),"empty landing did not create progress")
	for size in [Vector2i(320,568),Vector2i(375,667),Vector2i(390,844),Vector2i(430,932),Vector2i(568,320),Vector2i(844,390)]:
		await screen(size)
		control_visible(main.first_sample, str(size) + " invite sample")
		control_visible(main.first_photo, str(size) + " invite photo")
	main.first_photo.pressed.emit()
	await ticks()
	check(main.current_screen == "capture" and main.cap_http == null and not main.cap_upload_bytes.size(), "upload opt-in only")
	main.cap_home_back.pressed.emit()
	await ticks()
	check(main.first_visit and state.pets().is_empty(),"cancel returns")
	main.first_sample.pressed.emit()
	await ticks()
	check(main.cap_samples_grid.get_child_count()==31 and main.cap_http == null, "sample gallery")
	main.cap_samples_grid.get_child(0).get_node("SelectSample").pressed.emit()
	await ticks()
	check(main.cap_photo_ref.begins_with("res://samples") and main.cap_confirm_ok.is_visible_in_tree(),"sample local")
	main.cap_confirm_ok.pressed.emit()
	for i in 50:
		if main.cap_keep_btn:
			break
		await create_timer(0.08).timeout
	check(main.cap_keep_btn != null,"real tween")
	if main.cap_keep_btn == null:
		quit(1)
		return
	check(DirAccess.make_dir_absolute(state.SAVE_TMP_PATH) == OK,"test write failure")
	main.cap_keep_btn.pressed.emit()
	check(main.current_screen == "capture" and state.pets().is_empty() and main.first_visit,"failed save bypassed invitation")
	check(DirAccess.remove_absolute(state.SAVE_TMP_PATH) == OK,"restore write")
	main.cap_keep_btn.pressed.emit()
	await ticks()
	check(main.current_screen == "explore" and state.pets().size()==1 and state.inv("book")==1 and state.inv("evo_mat")==20 and not main.first_visit,"committed first routed")
	check(main.area_buttons.field.disabled and not main.trail_rows.field.row.visible,"locked path")
	var before: Dictionary=state.data.duplicate(true)
	for size in [Vector2i(320,568),Vector2i(375,667),Vector2i(390,844),Vector2i(430,932),Vector2i(568,320),Vector2i(844,390)]:
		await screen(size)
		for b in main.trail_rows.park.buttons:
			control_visible(b,str(size)+" route "+b.text)
		control_visible(main.area_buttons.park,str(size)+" launch")
	var choices: PackedStringArray=main.trail_rows.park["keys"]
	main.trail_rows.park.buttons[1].pressed.emit()
	await ticks()
	check(state.data == before and main.trail_choices.park == choices[1], "preview read-only")
	main.area_buttons.park.pressed.emit()
	main.bt_timer.stop()
	check(main.battle.trail == choices[1] and Journal.key_for(main.battle.foe.pet) == choices[1], "selected coat is the actual foe")
	main._battle_flee()
	check(state.data.encounters.has(choices[1]) and state.data.battles_won == 0, "flee records the sighting without granting a win")
	var lost_key: String = main.trail_rows.park["keys"][0]
	main.area_buttons.park.pressed.emit()
	main.bt_timer.stop()
	check(Journal.key_for(main.battle.foe.pet) == lost_key, "next selection is valid after fleeing")
	main._battle_lose()
	check(state.data.encounters.has(lost_key) and state.data.battles_won == 0, "loss records the sighting without granting a win")
	main.show_screen("explore")
	main.trail_rows.park.buttons[1].pressed.emit()
	var won_key: String = main.trail_choices.park
	main.area_buttons.park.pressed.emit()
	main.bt_timer.stop()
	check(Journal.key_for(main.battle.foe.pet) == won_key, "chosen species and coat reach the winning match")
	before=state.data.duplicate(true)
	check(DirAccess.make_dir_absolute(state.SAVE_TMP_PATH)==OK,"settlement fail start")
	main._battle_win()
	check(main.battle.has("settlement") and state.data==before,"reward failure")
	var pending: Dictionary=main.battle.settlement.duplicate(true)
	check(DirAccess.remove_absolute(state.SAVE_TMP_PATH)==OK,"settlement fail end")
	main.bt_end_btn.pressed.emit()
	main._commit_battle_result()
	check(state.data==pending and state.data.battles_won==1 and state.pets().size()==1 and state.data.captures==1 and main.battle.get("visitor","")==won_key,"exact retry")
	check(state.data.encounters == before.encounters, "tracked victory grants one sighting and no separate visitor")
	check(main.battle.has("next_area") and main.bt_end_btn.text == "查看路遇图鉴","visitor priority")
	main.bt_end_btn.pressed.emit()
	await ticks()
	check(main.current_screen=="dex" and main.dex_entry==won_key and state.data==pending,"dex read only")
	main.queue_free()
	await ticks()
	state.load_game()
	main=scene.instantiate()
	root.add_child(main)
	await ticks()
	check(not main.first_visit and main.home_shortcuts.is_visible_in_tree() and main.resource_bar.visible and main.current_screen=="home","old home")
	check(state.data.battles_won==1 and state.data.encounters.has(won_key) and state.pets().size()==1,"preserve visitor and ownership")
	main.show_screen("explore")
	check(not main.area_buttons.field.disabled and won_key not in main.trail_rows.park["keys"],"route refreshed")
	main.queue_free()
	await ticks()
	check(state.commit_transaction(state.default_data()), "empty old save")
	main = scene.instantiate()
	root.add_child(main)
	await ticks()
	check(not main.first_visit and not main.home_invite, "even old empty save bypass")
	main.queue_free()
	await ticks()
	test_pools()
	print("WORLD ",assertions," checks, ",failures," failures / ",Time.get_ticks_msec()-start_time," ms")
	if failures == 0:
		print("WORLD_PASS")
	quit(0 if failures==0 else 1)
