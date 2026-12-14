extends SceneTree

const Look = preload("res://scripts/appearance.gd")
const Journal = preload("res://scripts/field_journal.gd")
var state: Node
var main: Node
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", detail)

func pet(id: String, species: String, coat: String) -> Dictionary:
	var p: Dictionary = state._default_pet_template(id)
	p.merge({"species": species, "coat": coat, "name": id, "photo_kind": "sample",
		"photo": "res://samples/sample_cat_orange_01.jpg", "photo_hash": id}, true)
	return p

func settle() -> void:
	for i in 5:
		await process_frame

func define_party() -> void:
	var first := pet("pet_1", "cat", "orange")
	first.appearance = {"eye": "green", "socks": "white"}
	var helper := pet("pet_2", "dog", "golden")
	helper.bond = 60
	check(state.commit_capture(first) and state.commit_capture(helper) and state.set_active(first.id), "committed two-partner party")

func _run() -> void:
	state = root.get_node("State")
	state.data = state.default_data()
	main = load("res://qa/battle_feedback_main.gd").new()
	root.add_child(main)
	await settle()
	main.outing_timer.stop()
	define_party()
	main._refresh_home()
	_pose()
	await _strikes()
	_strike_art_cleanup()
	await _continue()
	print("BATTLE_FEEDBACK_PASS" if failures == 0 else "BATTLE_FEEDBACK_FAIL %d" % failures)
	quit(1 if failures else 0)

func _pose() -> void:
	var texture: TextureRect = main.home_pet_tex
	var life: Node = main.life
	var prior: Dictionary = state.data.duplicate(true)
	var rng_before: int = main.rng.state
	var original: Texture2D = texture.texture
	var families := {}
	for assets in ["res://assets/pets/", "res://assets/pe/"]:
		for key in Look.ANCHORS:
			var path: String = assets + key + ".png"
			if not ResourceLoader.exists(path):
				continue
			texture.texture = load(path)
			texture.material = null
			life.bind_art()
			var bounds := texture.get_rect()
			var earlier: Vector2 = life.pose.get_shader_parameter("gesture_shift")
			life.greet()
			life._process(0.34)
			var later: Vector2 = life.pose.get_shader_parameter("gesture_shift")
			check(life.gesture != Vector4.ZERO and earlier.distance_to(later) > 0.04 and later.length() <= 8.51, "local pose " + key)
			check(texture.get_rect() == bounds and texture.texture.resource_path == path, "stable body and original art " + key)
			families[life.family] = true
	check(families.size() == 6, "claws, dog ears, wings, fins, rabbit ears and throat")
	texture.texture = ImageTexture.create_from_image(Image.create_empty(32, 32, false, Image.FORMAT_RGBA8))
	texture.material = null
	life.bind_art()
	life.greet()
	life._process(0.35)
	check(life.pose == null and life.tail_zone == Vector3.ZERO and life.gesture == Vector4.ZERO, "unmapped art does not reuse previous body anchors")
	texture.texture = original
	main._refresh_home()
	var mat := life.pose as ShaderMaterial
	check(Color(mat.get_shader_parameter("iris")).a > 0.9 and mat.get_shader_parameter("socks"), "photo-derived personal look survives motion binding")
	life.set_reduced_motion(true)
	life.greet()
	life.set_action(1.0)
	check(not life.is_processing() and life.greeting == 0 and mat.get_shader_parameter("gesture_shift") == Vector2.ZERO, "reduced motion stops deformation and never blocks outings")
	life.set_reduced_motion(false)
	check(state.data == prior and main.rng.state == rng_before, "poses never edit save or RNG")
	print("CHECKED all 62 anchored poses, unanchored fallback and reduced motion")

func _advance(seconds: float) -> void:
	if main.feedback.busy():
		var beat: Tween = main.feedback._motion
		beat.custom_step(seconds)

func _drain() -> void:
	for i in 14:
		if not main.feedback.busy():
			break
		_advance(0.75)
	check(not main.feedback.busy(), "presentation queue drains")

func _stage() -> void:
	main._start_battle("park")
	main.bt_timer.stop()
	main.battle.foe.hp = 96
	main.battle.foe.max_hp = 96
	main.battle.foe.shield = 0
	main._battle_sync_ui()

func _effect(kind: String):
	for layer in get_nodes_in_group("combat_impact"):
		if not layer.is_queued_for_deletion() and layer.skill == kind:
			return layer
	return null

func _strikes() -> void:
	_stage()
	await settle()
	var sprite: TextureRect = main.bt_pet_tex
	var zero := sprite.position
	main.battle.foe.hp = 90
	main._queue_strike(main.bt_enemy_tex, "-6")
	main._battle_sync_ui()
	check(main.bt_enemy_hp.value == 96, "life stays on its pre-hit value before wind-up")
	_advance(0.08)
	check(main.bt_enemy_hp.value == 96 and sprite.position.x < zero.x, "anticipation precedes the hit")
	_advance(0.10)
	check(main.bt_enemy_hp.value == 90 and _effect("hit") != null, "number, health and light land together")
	var attack_pose: ShaderMaterial = sprite.get_node("Pose").pose
	_advance(0.08)
	check(attack_pose.get_shader_parameter("strike_frame") == 3, "paw remains extended 90ms after contact")
	_advance(0.02)
	check(attack_pose.get_shader_parameter("strike_frame") == 4, "first recovery cel at 110ms")
	_advance(0.04)
	check(attack_pose.get_shader_parameter("strike_frame") == 5, "last recovery cel at 150ms")
	_advance(0.02)
	check(not main.feedback.busy() and attack_pose.get_shader_parameter("strike_frame") == 0, "normal strike still fits 335ms")
	_drain()
	check(sprite.position == zero and main.bt_enemy_tex.position == zero, "pose returns to the fixed footprint")
	main.battle.foe.hp = 75
	main._queue_strike(main.bt_enemy_tex, "-15", false, "bite")
	_advance(0.18)
	check(main.bt_enemy_hp.value == 90, "strong attack has a longer wind-up")
	_advance(0.05)
	var hit = _effect("bite")
	check(hit != null and hit.strong and main.bt_enemy_hp.value == 75, "strong attack selects the heavy impact")
	_drain()
	main._battle_aid()
	check(main.feedback.support.visible, "manual attack shows the actual helper")
	var after: int = main.battle.foe.hp
	_advance(0.26)
	check(_effect("aid") != null and main.bt_enemy_hp.value == after and after < 75, "manual support damage appears as an impact")
	_drain()
	main.battle.me.hp = 1
	main.battle.aid_cd = 0
	main._battle_sync_ui()
	main._battle_aid()
	var healed: int = main.battle.me.hp
	_advance(0.22)
	var heal = _effect("heal")
	check(heal != null and heal.caption == "+%d" % (healed - 1) and main.bt_pet_hp.value == healed, "manual support heal shows the actual gain")
	_drain()

	# Trigger automatic party support through normal turn calculation.
	var found := false
	for seed_value in range(1, 30):
		_stage()
		main.rng.seed = seed_value
		main._battle_round()
		while main.feedback.busy():
			_advance(0.75)
		if _effect("aid") != null:
			found = true
			break
	check(found, "automatic aid creates a visual event from the combat log's strike")

	_stage()
	main._queue_strike(main.bt_enemy_tex, "-2")
	main._queue_heal(main.bt_pet_tex, 1)
	_advance(0.09)
	main._battle_apply_swap(state.get_pet("pet_2"))
	check(not main.feedback.busy() and main.bt_pet_tex.position == zero and not main.feedback.support.visible, "swap clears stale and queued beats")
	check(main.battle.me.pet.id == "pet_2" and main.bt_pet_hp.value == main.battle.me.hp and main.bt_pet_tex.flip_h, "new actor keeps its own health and faces inward")
	main.feedback.reduced = true
	var pose = main.bt_pet_tex.get_node("Pose")
	pose.set_reduced_motion(true)
	main.battle.foe.hp -= 3
	main._queue_strike(main.bt_enemy_tex, "-3", true, "bite")
	_advance(0.24)
	hit = _effect("bite")
	check(pose.pose.get_shader_parameter("strike_frame") == 0, "reduced mode skips all strike cels")
	check(hit != null and hit.reduced and hit.caption == "-3" and sprite.position == zero and main.bt_enemy_tex.position == zero, "reduced mode keeps captions without lunge or recoil")
	_drain()
	_stage()
	var opposing_pose: Node = main.bt_enemy_tex.get_node("Pose")
	main.battle.foe.hp = 0
	main._queue_strike(main.bt_enemy_tex, "-96", true)
	_advance(0.11)
	check(not opposing_pose.exhausted, "defeat pose waits for the final hit")
	_advance(0.16)
	check(opposing_pose.exhausted and not opposing_pose.is_processing(), "defeated fighter rests immediately at impact")
	_drain()
	_stage()
	check(not opposing_pose.exhausted and opposing_pose.is_processing(), "the next encounter resets the defeated expression")
	print("CHECKED normal and strong impacts, aid damage and healing, swap cleanup and reduced mode")

func _strike_art_cleanup() -> void:
	_stage()
	main.feedback.reduced = false
	var actor = main.bt_pet_tex.get_node("Pose")
	actor.set_reduced_motion(false)
	main.feedback.show_impact_fx = false
	main.battle.foe.hp -= 4
	main._queue_strike(main.bt_enemy_tex, "-4")
	_advance(0.10)
	check(actor.pose.get_shader_parameter("strike_frame") > 0, "strike pose plays without impact effects")
	_advance(0.09)
	check(_effect("hit") == null and main.bt_enemy_hp.value == main.battle.foe.hp,
		"hiding impact art preserves the timing of the health change")
	_drain()
	main.feedback.show_impact_fx = true
	var helper: Dictionary = state.get_pet("pet_2")
	main._queue_battle_impact(main.bt_enemy_tex, "-2", "aid", false, Color.WHITE, helper)
	var paths := PackedStringArray()
	for fighter in [main.bt_pet_tex, main.bt_enemy_tex, main.feedback.support]:
		var id: String = fighter.texture.resource_path.get_file().get_basename()
		var path := "res://assets/strike_uv/" + id + ".png"
		paths.append(path)
		check(ResourceLoader.has_cached(path), "battle participant has a bound strike map: " + id)
	main._battle_flee()
	check(main.current_screen == "explore", "flee returns to exploration")
	for path in paths:
		check(not ResourceLoader.has_cached(path), "leaving battle releases " + path)
	_stage()
	check(ResourceLoader.has_cached(paths[0]), "returning to battle reloads the strike map")
	main._battle_flee()

func _continue() -> void:
	_stage()
	var prior: Dictionary = state.data.duplicate(true)
	check(DirAccess.make_dir_absolute(state.SAVE_TMP_PATH) == OK, "block commit in isolated test")
	main._battle_win()
	check(main.bt_end_btn.text == "重试保存" and state.data == prior, "failed write keeps the previous save")
	var reward: Dictionary = main.battle.settlement.duplicate(true)
	check(DirAccess.remove_absolute(state.SAVE_TMP_PATH) == OK, "unblock commit")
	main.test_confirmation = "pending"
	main.bt_end_btn.pressed.emit()
	check(main.bt_end_btn.disabled and main.bt_end_btn.text != "前往郊野田野" and state.data == reward, "await durable confirmation after successful retry")
	main.bt_end_btn.pressed.emit()
	check(main.battle.chapter.id == "park" and state.data == reward, "pending cannot continue or award again")
	main.test_confirmation = "recheck-queued"
	main._check_battle_save()
	check(main.bt_end_btn.disabled, "keep disabled during automatic recheck")
	main.test_confirmation = "unconfirmed"
	main._check_battle_save()
	check(main.bt_end_btn.text == "重试保存" and not main.bt_end_btn.disabled, "offer browser retry when it cannot verify")
	main.test_confirmation = "saved"
	main.bt_end_btn.pressed.emit()
	check(main.bt_end_btn.text == "前往郊野田野" and state.data == reward, "browser retry rewrites the same result")
	main.bt_end_btn.pressed.emit()
	check(main.current_screen == "battle" and main.battle.chapter.id == "field", "first victory continues in the opened area")
	await settle()
	main.bt_timer.stop()
	main._battle_flee()

	_stage()
	main._battle_win()
	var visitor: String = main.battle.visitor
	reward = state.data.duplicate(true)
	check(main.bt_end_btn.text == "查看路遇图鉴" and reward.encounters.has(visitor), "saved visitor offers catalogue detail")
	main.bt_end_btn.pressed.emit()
	check(main.current_screen == "dex" and main.dex_entry == visitor and state.data == reward, "visiting catalogue does not collect or reward again")
	state.load_game()
	var same_inventory: bool = state.data.inventory.size() == reward.inventory.size()
	for item in reward.inventory:
		same_inventory = same_inventory and state.data.inventory.has(item) and int(state.data.inventory[item]) == int(reward.inventory[item])
	check(int(state.data.battles_won) == int(reward.battles_won)
		and same_inventory and state.data.encounters == reward.encounters, "one payment survives reload")

	for key in Journal.TRAILS.park:
		Journal.note(state.data, key, "park", state.today_str())
	_stage()
	main._battle_win()
	check(main.bt_end_btn.text == "返回探索" and not main.battle.has("visitor"), "fully discovered route returns to the map")
	main.bt_end_btn.pressed.emit()
	check(main.current_screen == "explore", "fallback stays connected")
	_stage()
	main._battle_lose()
	check(main.bt_end_btn.text == "返回探索", "loss offers normal return")
	main.bt_end_btn.pressed.emit()
	check(main.current_screen == "explore", "loss return stays connected")
	print("CHECKED save retry, browser recheck, new area, visitor detail, fallback, defeat and reload")
