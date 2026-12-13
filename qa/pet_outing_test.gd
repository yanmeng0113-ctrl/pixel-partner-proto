extends SceneTree
const Outing = preload("res://scripts/pet_outing.gd")
const Appearance = preload("res://scripts/appearance.gd")
var main: Node
var st: Node
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, msg: String) -> void:
	if not ok:
		failed += 1
		print("FAIL ", msg)

func _pet(n: int) -> Dictionary:
	var p: Dictionary = st._default_pet_template("pet_%d" % n)
	p.merge({"species":"cat", "coat":"orange", "name":"猫 · 橘色", "photo_kind":"sample",
		"photo":"res://samples/sample_cat_orange_01.jpg", "photo_hash":"test%d" % n}, true)
	return p

func _art() -> void:
	var pet = main.home_pet_tex
	var life = main.life
	var waving := 0
	for pack in Appearance.ANCHORS:
		pet.texture = load((main.PE_DIR if pack.begins_with("PE") else main.PET_DIR) + pack + ".png")
		pet.material = null
		life.bind_art()
		life.greet()
		life.elapsed = PI / 28
		life._update_pose()
		var zone = life.pose.get_shader_parameter("tail_tip")
		if life.tail_zone != Vector3.ZERO:
			waving += 1
			check(zone.x >= 162 and absf(zone.w) <= 4.0 and zone.z > zone.y, "tip travel bounded " + pack)
			if pack.begins_with("BC") or pack.begins_with("BD"):
				check(zone.y >= 120, "seated ear outside moving region " + pack)
			life.set_night(true)
			life._process(10.0)
			check(life.pose.get_shader_parameter("tail_tip").w == 0.0, "tail at rest while asleep")
			life.set_night(false)
	check(waving == 33 and Appearance.ANCHORS.size() == 62, "approved poses preserved")
	print("CHECKED 62 forms, 33 moving tips, sleeping and greeting")

func _rules() -> void:
	var p := _pet(1)
	var save: Dictionary = st.default_data()
	save.pets = [p]
	save.active_pet = p.id
	var now := 1800000000
	check(not Outing.eligible(save, p, now), "first-time player protected")
	p.bond = 4
	check(not Outing.eligible(save, p, now), "before friendship threshold")
	check("4/5" in Outing.summary(save, p, now), "care shows bond progress")
	p.bond = 5
	check(Outing.eligible(save, p, now), "bond five unlock")
	check("已解锁" in Outing.summary(save, p, now), "bond unlock shown immediately")
	p.bond = 0
	p.battles = 1
	var tally := {}
	for roll in 100:
		var result := Outing.result_for(p, roll)
		tally[result] = int(tally.get(result, 0)) + 1
	check(tally == {"meat":50, "evo_mat":5, "scratch":8, "walk":37}, "reward and risk distribution")
	for sid in GameData.SPECIES:
		var item := Outing.result_for({"species":sid}, 0)
		check(GameData.FOODS[item].diet == GameData.SPECIES[sid].diet, "species-specific food " + sid)
	var t := Outing.begin(save, p, now, 90, 53)
	check(not save.has("outing") and Outing.valid(t), "independent candidate")
	check(Outing.summary(t, p, now) == Outing.summary(Outing.begin(save, p, now, 90, 57), p, now), "no preview of pending results")
	check("回小屋" in Outing.summary(t, p, now + 90), "due outing does not promise a new departure")
	var guide := Outing.rules()
	for percent in tally.values():
		check(("%d%%" % percent) in guide, "displayed odds follow actual rolls")
	check(Outing.advance(t, now + 89).is_empty() and Outing.remaining(t.outing, now - 4000) == 90, "time boundaries")
	var recalled := Outing.advance(t, now + 89, true)
	check("3时59分" in Outing.summary(recalled, p, now + 89), "recall keeps cooldown from departure")
	check("1分" in Outing.summary(recalled, p, now + Outing.COOLDOWN - 1), "no early unlock")
	check("已解锁" in Outing.summary(recalled, p, now + Outing.COOLDOWN), "battle unlock at cooldown end")
	check(recalled.inventory == save.inventory and recalled.outing.phase == "recalled" and Outing.advance(recalled, now + 999).is_empty(), "recall pays nothing")
	var home := Outing.advance(t, now + 90, true)
	check(home.outing.phase == "home" and home.inventory.evo_mat == 1 and Outing.advance(home, now + 91).is_empty(), "exact deadline pays only once")
	check(not Outing.eligible(home,p,now+14399) and Outing.eligible(home,p,now+14400), "household cooldown")
	var hurt := Outing.begin(save,p,now,150,62)
	var resting := Outing.advance(hurt, now + 150)
	check(resting.outing.phase == "rest" and resting.inventory == save.inventory, "minor injury only")
	check(Outing.advance(resting, now + 209).is_empty() and Outing.advance(resting, now + 210).outing.phase == "home", "rest ends automatically")
	check(Outing.advance(hurt, now + 9000).outing.phase == "home", "offline time counts and no retroactive injury")
	check(Outing.advance(resting, now + 151, true).pets == save.pets, "instant care costs nothing")
	for patch in [{"result":"book"}, {"phase":"rest"}, {"start":-1}, {"length":120.5}, {"length":600}, {"id":"missing"}, {"extra":true}]:
		var bad := t.duplicate(true)
		bad.outing.merge(patch, true)
		check(not st._save_schema_valid(bad), "invalid trip rejected " + str(patch))
	print("CHECKED thresholds, all 100 rolls, food, boundaries, cooldown, recovery and schema")

func _flow() -> void:
	st.data = st.default_data()
	var pet := _pet(1)
	pet.battles = 1
	check(st.commit_capture(pet), "seed pet")
	main.show_screen("home")
	main._outing_tick()
	check(main.outing_alarm > Time.get_ticks_msec() and not st.data.has("outing"), "no startup write")
	main.outing_alarm = 0
	main.show_screen("capture")
	main._outing_tick()
	check(not st.data.has("outing"), "no departure during capture")
	main.show_screen("home")
	main._import_ui_busy = true
	main._outing_tick()
	main._import_ui_busy = false
	check(not st.data.has("outing"), "import protected")
	var rng_state = main.rng.state
	main._outing_tick()
	check(main.rng.state == rng_state and st.data.outing.phase == "away" and not main.home_pet_tex.visible, "independent clock and RNG, empty cottage")
	var room := get_nodes_in_group("outdoor_layers").filter(func(n): return n.landscape == "room")
	check(room.size() == 1 and room[0].shadow_subject == main.home_pet_tex and main.home_pet_tex.visibility_changed.is_connected(room[0].queue_redraw), "floor shadow follows pet visibility even when weather is still")
	var trip: Dictionary = st.data.outing.duplicate(true)
	st.load_game()
	check(st.data.outing == JSON.parse_string(JSON.stringify(trip)), "same departure and roll across reload")
	main.show_screen("petcare")
	main._start_battle("park")
	check(main.current_screen == "home" and main.battle.is_empty(), "away pet unavailable")
	main.outing_button.pressed.emit()
	check(st.data.outing.phase == "recalled" and main.home_pet_tex.visible, "instant return")
	main.show_screen("petcare")
	var prior: Dictionary = st.data.duplicate(true)
	check(not main.outing_help.visible and "间隔" in main.outing_info.text, "care starts collapsed")
	main.outing_info.pressed.emit()
	check(main.outing_help.visible and main.outing_help.text == Outing.rules(), "care shows rules on request")
	main.outing_info.pressed.emit()
	check(not main.outing_help.visible and st.data == prior, "help does not change the save")
	main.show_screen("home")
	var now := int(Time.get_unix_time_from_system())
	st.data.erase("outing")
	st.data.pets.append(_pet(2))
	st.data.pets.append(_pet(3))
	check(st.commit_transaction(Outing.begin(st.data, st.active_pet(), now, 120, 3)), "second trip fixture")
	check(st.set_active("pet_2"), "switch to another pet")
	main.show_screen("explore")
	main._start_battle("park")
	main.bt_timer.stop()
	check(main.battle.partners.size() == 1 and main.battle.partners[0].id == "pet_3", "away pet not in party")
	main._battle_apply_swap(st.get_pet("pet_3"))
	check(main.battle.partners.size() == 1 and main.battle.partners[0].id == "pet_2", "no re-entry via swap")
	main._battle_flee()
	st.set_active("pet_1")
	main.show_screen("home")
	st.data.outing["start"] = now - 121
	var before: Dictionary = st.data.duplicate(true)
	check(DirAccess.make_dir_absolute(st.SAVE_TMP_PATH) == OK, "isolated write failure")
	main._outing_tick()
	check(st.data == before and main.outing_button.text == "重试保存", "failed settlement leaves trip unchanged")
	check(DirAccess.remove_absolute(st.SAVE_TMP_PATH) == OK, "unblock")
	main.outing_button.pressed.emit()
	main.outing_button.pressed.emit()
	main._outing_tick()
	check(st.data.outing.phase == "home" and st.data.inventory.meat == before.inventory.meat + 1, "retry pays once")
	check(st.data.pets == before.pets and st.data.dex == before.dex and st.data.battles == before.battles, "no other effects")
	st.data.erase("outing")
	check(st.commit_transaction(Outing.begin(st.data, st.active_pet(), now-91, 90, 55)), "injury fixture")
	main._outing_tick()
	check(st.data.outing.phase == "rest" and main.home_pet_tex.visible, "injury displays pet")
	var pack: Dictionary = JSON.parse_string(JSON.stringify(st.export_bundle()))
	check(st.import_bundle(pack) and st.data.outing.phase == "rest", "restore active recovery")
	main.outing_button.pressed.emit()
	st.load_game()
	check(st.data.outing.phase == "home" and st.data.inventory.meat == before.inventory.meat + 1, "free care persists")
	print("CHECKED home, capture lock, offline reload, recall, battle switch, retry, free care and import")

func _handoff() -> void:
	var now := int(Time.get_unix_time_from_system())
	st.data.erase("outing")
	var trip: Dictionary = Outing.begin(st.data, st.active_pet(), now, 120, 53)
	var before: Dictionary = trip.inventory.duplicate(true)
	check(st.commit_transaction(trip) and st.set_active("pet_2"), "switch away from traveler")
	main.show_screen("explore")
	check(st.data.outing.phase == "away" and main._partner_pets("pet_2").size() == 1, "no early payout or assistance")
	# Let the trip expire while the player chooses a region. Enter combat
	# before the next timer tick, without returning to the cottage.
	st.data.outing.start = now - 121
	main._start_battle("park")
	main.bt_timer.stop()
	check(main.battle.partners.size() == 2 and main.battle.me.pet.id == "pet_2", "returned pet available at battle entry")
	check(st.data.outing.phase == "home" and st.inv("evo_mat") == before.evo_mat + 1, "pay on time with another leader")
	main._battle_flee()
	main.show_screen("home")
	for i in 3:
		st.load_game()
		main._outing_tick()
		check(st.inv("evo_mat") == before.evo_mat + 1 and st.active_pet().id == "pet_2", "no duplicate on reopen %d" % i)
	st.data.erase("outing")
	trip = Outing.begin(st.data, st.get_pet("pet_1"), now, 120, 55)
	check(st.commit_transaction(trip), "injury fixture with second leader")
	main.show_screen("explore")
	st.data.outing.start = now - 121
	main._outing_tick()
	check(st.data.outing.phase == "rest" and main.current_screen == "explore" and st.active_pet().id == "pet_2", "injured traveler still rests off team")
	main._start_battle("park")
	main.bt_timer.stop()
	check(main.battle.partners.size() == 1, "resting partner excluded")
	st.data.outing.start = now - 181
	main._outing_tick()
	check(st.data.outing.phase == "rest" and main.battle.partners.size() == 1, "no roster change mid-battle")
	main._battle_flee()
	main._outing_tick()
	check(st.data.outing.phase == "home" and main._partner_pets("pet_2").size() == 2, "recovery before next battle")
	print("CHECKED outing across leader change, battle entry, rest, three reopens and retreat")

func _phone_care() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	st.data.erase("outing")
	var now := int(Time.get_unix_time_from_system())
	var trip: Dictionary = Outing.begin(st.data, st.get_pet("pet_1"), now - 121, 120, 55)
	check(st.commit_transaction(trip), "phone injury")
	main.show_screen("home")
	main._outing_tick()
	for viewport in [Vector2i(384, 687), Vector2i(320, 568)]:
		root.size = viewport
		main._on_viewport_size_changed()
		check(st.set_active("pet_2"), "select second leader")
		main._refresh_home()
		for i in 6:
			await process_frame
		main.home_scroll.scroll_vertical = 10000
		await process_frame
		main.home_pet_row.get_child(0).pressed.emit()
		for i in 4:
			await process_frame
		check(st.active_pet().id == "pet_1" and main.home_scroll.scroll_vertical == 0, "selecting hurt pet reveals care")
		main.home_scroll.scroll_vertical = 10000
		await process_frame
		main.show_screen("explore")
		for i in 4:
			await process_frame
		var button: Rect2 = main.outing_button.get_global_rect()
		check(main.current_screen == "home" and main.outing_button.is_visible_in_tree(), "blocked combat shows care")
		check(main.home_scroll.get_global_rect().encloses(button) and not button.intersects(main.toast_panel.get_global_rect()), "care visible below toast " + str(viewport))
	var inventory: Dictionary = st.data.inventory.duplicate(true)
	main.outing_button.pressed.emit()
	check(st.data.outing.phase == "home" and st.data.inventory == inventory, "free care after switching back")
	print("CHECKED care and guard feedback at 384x687 and 320x568")

func _import_boundary() -> void:
	var now := int(Time.get_unix_time_from_system())
	var source := _pet(1)
	source.battles = 1
	st.data = st.default_data()
	check(st.commit_capture(source), "previous save has an eligible pet")
	main.show_screen("home")
	main._outing_tick()
	main.outing_alarm = 0 # Elapsed while the player chose another save file.
	var bundle: Dictionary = st.export_bundle()
	bundle.save.pets[0].photo_hash = "different-photo"
	bundle.save.pets.append(_pet(2))
	main._on_import_web_file_text(JSON.stringify(bundle))
	main._outing_tick()
	check(st.active_pet().photo_hash == "different-photo" and not st.data.has("outing") and main.outing_alarm > Time.get_ticks_msec(), "same ID in a new save gets its own departure delay")

	st.data.erase("outing")
	var trip: Dictionary = Outing.begin(st.data, st.active_pet(), now, 120, 53)
	var before: int = st.inv("evo_mat")
	check(st.commit_transaction(trip) and st.set_active("pet_2"), "switched away before import")
	main.show_screen("explore")
	st.data.outing.start = now - 121
	main._on_import_web_file_text(JSON.stringify({"format": "wrong", "save": {}}))
	main._outing_tick()
	check(st.data.outing.phase == "home" and st.inv("evo_mat") == before + 1, "rejected import does not stall an unrelated return")
	main._start_battle("park")
	main.bt_timer.stop()
	check(main.battle.partners.size() == 1 and main.battle.partners[0].id == "pet_1", "traveler rejoins after a rejected import")
	main._battle_flee()
	st.load_game()
	check(st.data.outing.phase == "home" and st.inv("evo_mat") == before + 1, "return survives reopen with one payout")

	# A real write failure, unlike a bad file, must still block auto-settlement.
	st.data.erase("outing")
	trip = Outing.begin(st.data, st.get_pet("pet_1"), now - 121, 120, 53)
	check(st.commit_transaction(trip), "overdue trip before failed write")
	var saved: Dictionary = st.data.duplicate(true)
	var disk := FileAccess.get_file_as_bytes(st.SAVE_PATH)
	check(DirAccess.make_dir_absolute(st.SAVE_TMP_PATH) == OK, "block import commit")
	main._on_import_web_file_text(JSON.stringify(st.export_bundle()))
	var reason: String = st.save_error
	check(DirAccess.remove_absolute(st.SAVE_TMP_PATH) == OK, "remove write block")
	main._outing_tick()
	check(not reason.is_empty() and st.data == saved, "failed import commit keeps the trip pending")
	main._on_import_web_file_text(JSON.stringify({"format": "wrong", "save": {}}))
	main._outing_tick()
	check(st.save_error == reason and st.data == saved and FileAccess.get_file_as_bytes(st.SAVE_PATH) == disk, "bad file cannot clear a real save failure")
	check(st.save_game(), "manual retry clears original error")
	main._outing_tick()
	main._outing_tick()
	st.load_game()
	check(st.data.outing.phase == "home" and st.inv("evo_mat") == before + 2, "retry pays the second trip exactly once")
	print("CHECKED pending departure and ongoing trip across import")

func _run() -> void:
	st = root.get_node("State")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.outing_timer.stop()
	_art()
	_rules()
	_flow()
	_handoff()
	await _phone_care()
	_import_boundary()
	await process_frame
	print("PET_OUTING_PASS" if failed == 0 else "PET_OUTING_FAIL %d" % failed)
	quit(1 if failed else 0)
