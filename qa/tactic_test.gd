extends SceneTree
# Uses an isolated sample save; no photos, browser storage, writes to the original game or timers.
const T = preload("res://scripts/battle_tactics.gd")
var main: Node
var state: Node
var count := 0
var failures := 0
func _initialize() -> void:
	if OS.get_user_data_dir().get_file() != "pixel-partner-qa-tactic_test":
		print("FAIL QA sandbox required")
		quit(1)
		return
	call_deferred("_run")

func check(ok: bool, note: String) -> void:
	count += 1
	if not ok:
		failures += 1
		printerr("FAIL ",note)

func _wait() -> void:
	for i in 7:
		await process_frame

func _drain() -> void:
	for i in 20:
		if not main.feedback.busy():
			return
		var tween: Tween = main.feedback._motion
		tween.custom_step(0.95)
	check(false,"feedback stuck")

func compare(a: float, b: float, note: String) -> void:
	check(is_equal_approx(a,b), note)

func _unit() -> void:
	for chapter in ["park","field","forest"]:
		var seen := {}
		for i in range(8):
			seen[T.intent(chapter,i)] = true
		check(seen.size()==3, chapter+" has different intentions")
	compare(T.plan([],"guard","heavy",0).incoming,1.35*0.25,"defend heavy")
	compare(T.plan(["tiebi"],"guard","heavy",0).incoming,1.35*0.15,"learned guard")
	compare(T.plan([],"burst","open",2).power,1.75,"untrained open")
	compare(T.plan(["mengyao"],"burst","open",2).power,2.0,"learned burst")
	compare(T.plan(["zhiyu"],"heal","jab",1).power,0.0,"healing costs attack")
	check(T.plan(["guwu"],"hit","open",0).energy == 2,"inspire")
	check(T.plan(["jifengshan"],"burst","open",2).first,"swift initiative")

func _screen() -> void:
	for dims in [Vector2i(390,844),Vector2i(320,568),Vector2i(375,667),Vector2i(568,320),Vector2i(844,390),Vector2i(1280,720)]:
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.size = dims
		await _wait()
		var screen := Rect2(Vector2.ZERO,Vector2(dims))
		var transform := root.get_stretch_transform()
		var title := str(dims)
		for button in main.bt_move_buttons.values()+[main.bt_pause_btn,main.bt_swap_btn,main.bt_aid_btn,main.bt_flee_btn]:
			var rect: Rect2 = transform * button.get_global_rect()
			check(button.is_visible_in_tree() and screen.grow(1.0).encloses(rect) and rect.size.y>43.5, title+" visible "+button.text+" "+str(rect))
			check(button.size.x + 1.0 >= button.get_minimum_size().x,title+" fits "+button.text)
		var hint: Rect2 = transform * main.bt_intent.get_global_rect()
		check(screen.grow(1.0).encloses(hint), "foe hint visible "+title)
		for pet in [main.bt_pet_tex,main.bt_enemy_tex]:
			var p: Rect2 = transform * pet.get_global_rect()
			var window: Rect2 = transform * main.bt_content_scroll.get_global_rect()
			check(window.grow(1.0).encloses(p),title+" visible pet "+str(p)+" scroll "+str(window))
		print("SCREEN ", title, " hint=",hint, " left pet=",transform*main.bt_pet_tex.get_global_rect())

func _run() -> void:
	_unit()
	state = root.get_node("State")
	state.data = state.default_data()
	main = load("res://qa/battle_feedback_main.gd").new()
	root.add_child(main)
	main.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _wait()
	main.outing_timer.stop()
	var p: Dictionary = state._default_pet_template("pet_1")
	p.merge({"species":"cat","coat":"orange","name":"小橘","photo_kind":"sample","photo":"res://samples/sample_cat_orange_01.jpg","photo_hash":"test-1","skills":["mengyao","zhiyu"]},true)
	check(state.commit_capture(p),"sample pet")
	main.show_screen("explore")
	main.rng.seed = 10705
	main.area_buttons.park.pressed.emit()
	await _wait()
	check(main.current_screen=="battle" and main.bt_timer.is_stopped() and main.bt_auto_paused,"manual exploration entrance")
	check(main.bt_intent.text.contains("重击"), "first intent")
	check(main.bt_move_buttons.burst.disabled and main.bt_move_buttons.heal.disabled, "empty energy")
	check(main.bt_move_buttons.burst.text.contains("猛咬"),"trained choice")
	var prior: Dictionary = state.data.duplicate(true)
	await _screen()
	main._battle_command("burst")
	main._battle_command("heal")
	main._battle_command("junk")
	check(main.battle.round==0, "illegal commands have no side effects")
	var ally: Dictionary = main.battle.me
	var foe: Dictionary = main.battle.foe
	var chance: int = main.rng.state
	var before: Dictionary = main.battle.duplicate(true)
	main.bt_move_buttons.hit.pressed.emit()
	_drain()
	var hit_hp: int = ally.hp
	var hit_enemy: int = int(foe.hp) + int(foe.shield)
	check(ally.energy==1, "hit charges one")
	main.battle = before.duplicate(true)
	main.rng.state = chance
	ally = main.battle.me
	foe = main.battle.foe
	main._battle_sync_ui()
	main.bt_move_buttons.guard.pressed.emit()
	main.bt_move_buttons.hit.pressed.emit()
	check(main.battle.round==1 and ally.energy==2,"cannot submit twice")
	_drain()
	var guard_enemy := int(foe.hp) + int(foe.shield)
	print("SAME SEED R1 ally HP / enemy HP+shield attack=", hit_hp, "/", hit_enemy, " guard=", ally.hp, "/", guard_enemy)
	check(ally.hp > hit_hp and guard_enemy > hit_enemy, "trade outgoing damage for life, including absorbed damage")
	check(main.bt_intent.text.contains("空当") and not main.bt_move_buttons.burst.disabled,"exposed target")
	var charged: Dictionary = main.battle.duplicate(true)
	var after_guard: int = main.rng.state
	main._battle_command("burst")
	_drain()
	check(ally.energy==0 and main.battle.round==2,"consume two")
	var bite_hp: int = foe.hp
	main.battle = charged.duplicate(true)
	main.rng.state=after_guard
	main.battle.me.pet.skills=[]
	main._battle_command("burst")
	_drain()
	print("SAME SEED R2 trained remaining foe hp=",bite_hp," untrained=",main.battle.foe.hp)
	check(main.battle.foe.hp>bite_hp and main.bt_move_buttons.burst.text.contains("突击"),"skill changes manual result")
	main.battle = charged.duplicate(true)
	main.rng.state=after_guard
	main.battle.me.hp=roundi(main.battle.me.max_hp * .65)
	main._battle_command("heal")
	_drain()
	check(main.battle.me.energy==1 and main.battle.me.heal_cd==4 and main.battle.foe.hp==charged.foe.hp,"heal uses turn and energy")
	main._battle_command("heal")
	check(main.battle.round==2,"healing cooldown")
	main.bt_pause_btn.pressed.emit()
	check(not main.bt_auto_paused and not main.bt_timer.is_stopped(),"auto resumes")
	main.bt_timer.timeout.emit()
	main._battle_command("hit")
	check(main.battle.round==3 and not main.bt_auto_paused, "auto first blocks same-beat manual")
	_drain()
	check(main.battle.round==3,"auto resolves")
	main.bt_timer.stop()
	check(state.data==prior, "no save writes for move state")
	main._battle_flee()
	main.area_buttons.park.pressed.emit()
	check(not main.bt_auto_paused and not main.bt_timer.is_stopped(), "same-session auto preference even after leaving battle")
	main.feedback.reduced = true
	main._battle_command("hit")
	main.bt_timer.timeout.emit()
	check(main.battle.round==1 and main.bt_auto_paused and main.bt_timer.is_stopped(),"manual first blocks same-beat timeout")
	_drain()
	main.bt_timer.timeout.emit()
	check(main.battle.round==1 and main.battle.me.energy==1, "stale timer after reduced animation")
	var first_pet: Dictionary = main.battle.me.pet
	var second_pet: Dictionary = first_pet.duplicate(true)
	second_pet["id"]="pet_2"
	second_pet["skills"]=[]
	main._battle_apply_swap(second_pet)
	check(main.battle.me.energy==0 and not main.bt_move_buttons.heal.visible,"new fighter own energy and skills")
	main._battle_apply_swap(first_pet)
	check(main.battle.me.energy==1 and main.bt_move_buttons.heal.visible,"restored fighter own energy and skills")
	# Exhausted partner in roster cannot swap in or provide partner aid
	main.battle["swap_cd"] = 0
	main.battle["roster"]["pet_2"]["hp"] = 0
	main._battle_sync_ui()
	check(main._alive_battle_partners().is_empty() and main.bt_swap_btn.disabled, "exhausted partner excluded from swap")
	main._battle_apply_swap(second_pet)
	check(String(main.battle.me.pet.id) == String(first_pet["id"]), "cannot swap to 0-hp partner")
	# Auto zhiyu sets 4-turn cooldown consistent with manual heal
	main.battle.me.hp = maxi(1, int(floor(float(main.battle.me.max_hp) * 0.3)))
	main.battle.me.heal_cd = 0
	main.battle.foe.hp = 999
	main.bt_auto_paused = false
	main._battle_round("")
	_drain()
	check(int(main.battle.me.heal_cd) == 4, "auto zhiyu sets 4-turn cooldown")
	main.bt_auto_paused = true
	main._battle_flee()
	main.bt_timer.timeout.emit()
	main._battle_command("guard")
	check(main.battle.is_empty() and main.current_screen=="explore","discard all queued inputs after exit")
	main.area_buttons.park.pressed.emit()
	check(main.bt_auto_paused and main.bt_timer.is_stopped(), "session returns to manual after move")
	main.feedback.reduced = false
	check(main.battle.me.energy==0 and main.battle.me.heal_cd==0,"next battle clean")
	main.battle.foe.hp=1
	main.battle.foe.shield=0
	main.battle.me.st.agi=999
	main.battle.foe.pet.species="frog"
	main._battle_command("hit")
	_drain()
	check(main.battle.over and main.battle.victory and main._battle_result_ready(),"victory UI")
	check(not main.bt_moves.visible and not main.bt_intent.visible,"no stale choice")
	var saved: Dictionary=state.data.duplicate(true)
	main._battle_command("hit")
	main._battle_win()
	check(state.data==saved,"one settlement")
	print("TACTICS checks=",count," failed=",failures)
	if failures == 0:
		print("TACTIC_PASS")
	quit(int(failures>0))
