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
	p.bond = 5
	check(Outing.eligible(save, p, now), "bond five unlock")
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
	check(Outing.advance(t, now + 89).is_empty() and Outing.remaining(t.outing, now - 4000) == 90, "time boundaries")
	var recalled := Outing.advance(t, now + 89, true)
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
	var trip: Dictionary = st.data.outing.duplicate(true)
	st.load_game()
	check(st.data.outing == JSON.parse_string(JSON.stringify(trip)), "same departure and roll across reload")
	main.show_screen("petcare")
	main._start_battle("park")
	check(main.current_screen == "home" and main.battle.is_empty(), "away pet unavailable")
	main.outing_button.pressed.emit()
	check(st.data.outing.phase == "recalled" and main.home_pet_tex.visible, "instant return")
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

func _run() -> void:
	st = root.get_node("State")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.outing_timer.stop()
	_art()
	_rules()
	_flow()
	await process_frame
	print("PET_OUTING_PASS" if failed == 0 else "PET_OUTING_FAIL %d" % failed)
	quit(1 if failed else 0)
