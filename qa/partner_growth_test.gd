extends SceneTree

const Growth = preload("res://scripts/partner_growth.gd")
var failed := false
var st: Node

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		print("FAIL ", message)

func pet(n: int, sample := false) -> Dictionary:
	var p: Dictionary = st._default_pet_template("pet_%d" % n)
	p.species = "cat"
	p.coat = "orange"
	p.name = "小橘%d" % n
	p.photo_kind = "sample" if sample else "upload"
	p.photo = "res://samples/sample_cat_orange_01.jpg" if sample else "user://uploads/demo%d.jpg" % n
	p.photo_hash = "qa%d" % n
	return p

func _run() -> void:
	st = root.get_node("State")
	st.data = st.default_data()
	var p := Growth.progress(st.data)
	check(p.earned == 3 and not p.full and Growth.area_open(p, "park"), "starter capacity and park")
	check(not Growth.area_open(p, "field") and not Growth.area_open(p, "unknown"), "locked before victory")
	for n in range(1,4):
		check(st.commit_capture(pet(n)), "starter upload")
	var before: Dictionary = st.data.duplicate(true)
	check(not st.commit_capture(pet(4)) and before == st.data, "full roster rejects writes and rewards")
	check(st.commit_capture(pet(4,true)), "samples still join a full roster")
	st.load_game()
	p = Growth.progress(st.data)
	check(p.full and p.used == 3 and not p.legacy and st.pets().size() == 4, "capacity survives boot")
	st.data.battles_won = 1
	p = Growth.progress(st.data)
	check(p.earned == 5 and Growth.area_open(p,"field") and not Growth.area_open(p,"forest"), "first win")
	st.data.battles_won = 3
	check(Growth.progress(st.data).earned == 5, "wins alone cannot replace evolution")
	st.data.pets[3].stage = 2
	p = Growth.progress(st.data)
	check(p.earned == 7 and Growth.area_open(p,"forest"), "sample evolution counts")
	st.data.battles_won = 8
	st.data.pets[0].bond = 19
	check(Growth.progress(st.data).earned == 7 and not Growth.supplement_ready(st.data.pets[0]), "before bond milestone")
	st.data.pets[0].bond = 20
	check(Growth.progress(st.data).earned == 9 and Growth.supplement_ready(st.data.pets[0]), "first friend")
	st.data.battles_won = 20
	check(Growth.progress(st.data).earned == 9, "one friend cannot fill final requirement")
	st.data.pets[3].bond = 20
	check(Growth.progress(st.data).earned == 12 and not Growth.supplement_ready(st.data.pets[3]), "second friend")
	check(st.save_game(), "store progression")
	st.load_game()
	check(Growth.progress(st.data).earned == 12, "all upgrades persist")
	var legacy: Dictionary = st.default_data()
	legacy.erase("legacy_areas")
	for n in range(1,15):
		legacy.pets.append(pet(n))
	st.data = st.migrate_save(legacy)
	check(st.save_game(), "retain over-limit rosters")
	st.load_game()
	p = Growth.progress(st.data)
	check(p.legacy and Growth.area_open(p,"forest") and p.used == 14 and p.full and st.pets().size() == 14, "legacy progress retained")
	check(not st.commit_capture(pet(15)), "no further personal slots over limit")
	st.data = st.default_data()
	check(st.commit_capture(pet(1,true)), "starter sample with evolution materials")
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.show_screen("explore")
	check(main.area_buttons.field.disabled and main.area_buttons.forest.disabled, "map controls show lock")
	main._start_battle("forest")
	check(main.current_screen == "explore" and main.battle.is_empty(), "battle entry enforces lock")
	st.data.battles_won = 1
	main.show_screen("explore")
	check(not main.area_buttons.field.disabled and main.area_buttons.forest.disabled, "areas refreshed after win")
	st.data.battles_won = 3
	main.show_screen("petcare")
	main._evolve()
	await process_frame
	check(st.active_pet().stage == 2 and main.toast_label.text.contains("7 个专属位") and main.toast_label.text.contains("山林开放"), "evolution announcement retains unlock")
	main.show_screen("explore")
	check(not main.area_buttons.forest.disabled, "evolution opens forest")
	main.show_screen("capture")
	main._show_growth()
	await process_frame
	check(main.cap_stage.find_children("*","Button",true,false).size() > 0, "goals can be closed")
	var bytes := FileAccess.get_file_as_bytes("res://samples/sample_cat_orange_01.jpg")
	check(not bytes.is_empty(), "reference image")
	DirAccess.make_dir_recursive_absolute(st.UPLOAD_DIR)
	var own := pet(2)
	own.bond = 20
	own.level = 5
	check(st._write_photo_file(own.photo,bytes) and st.commit_capture(own), "seed supplementary photo")
	var old: Dictionary = st.active_pet().duplicate(true)
	var requests: int = main.cap_recog_seq
	main.supplement_id = own.id
	main._on_web_file([Marshalls.raw_to_base64(bytes)])
	await process_frame
	check(main.current_screen == "petcare" and main.cap_recog_seq == requests and is_instance_valid(main.pattern_editor), "local-only supplementary photo opens editor")
	if is_instance_valid(main.pattern_editor):
		main.pattern_editor.working.appearance = {"eye":"blue"}
		main.pattern_editor._apply()
		check(main.pattern_editor.is_queued_for_deletion(), "apply and close supplementary editor")
		await process_frame
		st.load_game()
		var updated: Dictionary = st.active_pet().duplicate(true)
		check(updated.appearance.get("eye") == "blue", "new appearance persisted")
		updated.erase("appearance")
		old.erase("appearance")
		check(old == updated and st.pets().size() == 2 and FileAccess.get_file_as_bytes(own.photo) == bytes, "original photo, skills, stats, count unchanged")
	# A player can finish an enemy with aid while a normal attack is animating.
	st.data.battles_won = 0
	main.show_screen("explore")
	main._start_battle("park")
	main.bt_timer.stop()
	main.battle.foe.hp = 1
	main.battle.foe.shield = 0
	main._queue_strike(main.bt_enemy_tex, "1")
	await process_frame
	await process_frame
	check(main.feedback.busy() and main.feedback._motion.get_total_elapsed_time() > 0, "strike in progress")
	main._battle_aid()
	check(not main.bt_end_btn.visible and main.battle.over and st.data.battles_won == 1, "aid win saves immediately and waits for the impacts")
	for i in 4:
		if main.feedback.busy():
			var beat: Tween = main.feedback._motion
			beat.custom_step(0.7)
	check(main.bt_end_btn.visible and main.bt_end_btn.text == "前往郊野田野", "first win offers field only after the final blow")
	check(main.battle.result_text.contains("5 个专属位"), "first win reward shown")
	main.bt_end_btn.pressed.emit()
	check(main.current_screen == "battle" and main.battle.chapter.id == "field", "first win starts field")
	main._battle_flee()
	# Dark coats need portrait contrast in care, never a square on the meadow.
	var black := pet(3, true)
	black.coat = "black"
	st.data.pets.append(black)
	main._start_battle("park")
	main.bt_timer.stop()
	main._battle_apply_swap(black)
	check(main.bt_pet_tex.get_node_or_null("ContrastPlate") == null, "swap keeps the field visible behind black fur")
	main._battle_flee()
	st.data.active_pet = black.id
	main._start_battle("park")
	main.bt_timer.stop()
	check(main.battle.me.pet.id == black.id and main.bt_pet_tex.get_node_or_null("ContrastPlate") == null, "dark lead has no card background")
	main._battle_flee()
	print("PARTNER_GROWTH_FAIL" if failed else "PARTNER_GROWTH_PASS")
	quit(1 if failed else 0)
