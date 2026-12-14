extends SceneTree
## Production controls and feedback queue; window pixels stand in for CSS pixels.
## Run via qa/run_godot_tests.py with a temporary user:// root.
const Trial = preload("res://scripts/skill_trial.gd")
const ROUTES := {
	"mengyao": ["guard", "burst", "hit"], "tiebi": ["guard", "hit", "guard", "burst"],
	"jifengshan": ["guard", "guard", "burst"], "zhiyu": ["hit", "heal", "guard", "burst"],
	"guwu": ["hit", "burst"],
}
var state: Node
var game: Node
var failures := 0
var checks := 0
var samples := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 35:
			print("FAIL " + what)

func settle() -> void:
	for i in 6:
		await process_frame

func fresh(known: Array = [], books := 1) -> void:
	game.show_screen("home")
	state.data = state.default_data()
	var pet: Dictionary = state._default_pet_template("pet_1")
	pet.merge({"name": "小橘", "species": "cat", "coat": "orange", "skills": known.duplicate(),
		"appearance": {"eye": "green"}, "level": 3, "bond": 7, "xp": 5}, true)
	var other: Dictionary = state._default_pet_template("pet_2")
	other.merge({"name": "二号", "species": "dog", "coat": "bordercollie", "stage": 2}, true)
	state.data.pets = [pet, other]
	state.data.active_pet = pet.id
	state.data.inventory.book = books
	state.data.guide_done = true
	state.data.captures = 2
	state.ensure_commission()
	check(state.save_game(), "persist baseline")
	game.show_screen("petcare")
	await settle()

func open(sid: String) -> Node:
	var text := ("已学" if state.active_pet().skills.has(sid) else "学") + "「" + String(GameData.LEARNABLE[sid].name) + "」"
	var found := false
	for b in game.care_body.find_children("*", "Button", true, false):
		if b.text == text and b.is_visible_in_tree():
			b.pressed.emit()
			found = true
			break
	check(found and is_instance_valid(game.skill_ring), "production training entry " + sid)
	await settle()
	return game.skill_ring

func walk(r: Node, actions: Array) -> void:
	for command in actions:
		if r.drill.done:
			return
		check(not r.buttons[command].disabled, "prerequisite " + str(command))
		var current: int = r.drill.turn
		r.buttons[command].pressed.emit()
		r.buttons[command].pressed.emit()
		check(r.feedback.busy() and r.drill.turn == current + 1, "input locked during impact")
		r.accept.pressed.emit()
		check(not r.learned, "cannot learn during impact")
		for i in 200:
			if not r.feedback.busy():
				break
			await process_frame
		check(not r.feedback.busy(), "presentation ends")
		await settle()
		frame(r)

func frame(r: Node) -> void:
	var bounds := root.get_visible_rect().grow(1.0)
	if samples < 6:
		print("LAYOUT ", root.size, " ", r.size, " frame ", r.frame.get_global_rect(), " board ", r.board.size, " desk ", r.desk.size, " hero ", r.hero.size)
	var scale_: float = root.get_stretch_transform().get_scale().x
	check(r.size == game.size and r.size == root.get_visible_rect().size, "must use actual scene")
	check(bounds.encloses(r.frame.get_global_rect()), "panel fits " + str(root.size) + " " + str(r.frame.get_global_rect()) + " " + str(bounds))
	check(r.hero.texture != null and r.foe.texture != null, "both original textures")
	for c in r.find_children("*", "Control", true, false):
		if not c.is_visible_in_tree() or not (c is Button or c is Label):
			continue
		check(bounds.encloses(c.get_global_rect()), str(root.size) + " " + c.text + " in bounds " + str(c.get_global_rect()))
		check(float(c.get_theme_font_size("font_size")) * scale_ >= 13.9, "readable " + c.text)
		if c is Button:
			check(c.size.y * scale_ >= 43.9 and c.size.x * scale_ >= 43.9, "touch area " + c.text)
			check(c.size.x + 0.5 >= c.get_minimum_size().x, "button width " + c.text)
			check(c.size.y + 0.5 >= c.get_minimum_size().y, "button height " + c.text)
	check(not r.desk.get_global_rect().intersects(r.board.get_global_rect()), "no action board collision")
	samples += 1

func routes(sid: String, prefix: Array = []) -> Dictionary:
	var q := Trial.new(sid)
	for command in prefix:
		q.play(command)
	if q.done:
		return {"wins": 1 if q.won else 0, "loss": 0 if q.won else 1}
	var out := {"wins": 0, "loss": 0}
	for cmd in ["hit", "guard", "heal", "burst"]:
		if q.legal(cmd):
			var r := routes(sid, prefix + [cmd])
			out.wins += r.wins
			out.loss += r.loss
	return out

func single_buttons(sid: String) -> void:
	for cmd in ["hit", "guard", "heal", "burst"]:
		var q := Trial.new(sid)
		for i in 5:
			q.play(cmd)
		check(not q.won, sid + ": cannot mash " + cmd)

func _run() -> void:
	state = root.get_node("State")
	state.data = state.default_data()
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await settle()
	game.outing_timer.stop()
	Engine.time_scale = 14.0
	check(GameData.LEARNABLE.size() == Trial.DRILLS.size(), "all skills have a drill")
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	var sizes := [Vector2i(320,568), Vector2i(568,320), Vector2i(390,844), Vector2i(844,390), Vector2i(375,667), Vector2i(1280,720)]
	for sid in ROUTES:
		var overview := routes(sid)
		print("ROUTES ", sid, " ", overview)
		check(overview.wins > 1 and overview.loss > 0, "choice matters: " + sid)
		single_buttons(sid)
		await fresh()
		var before: Dictionary = state.data.duplicate(true)
		var bytes := FileAccess.get_file_as_bytes(state.SAVE_PATH)
		var rng_state: int = game.rng.state
		var r: Node = await open(sid)
		for screen in sizes:
			root.size = screen
			await settle()
			frame(r)
		r.buttons.burst.pressed.emit()
		r.accept.pressed.emit()
		game._learn(sid, r)
		check(r.drill.turn == 0 and state.data == before and not r.learned, "no direct learn or empty burst")
		await walk(r, ["hit", "hit", "hit", "hit"])
		check(r.drill.done and not r.drill.won and not r.advice.text.is_empty() and not r.accept.visible, "useful failure " + sid)
		r.again.pressed.emit()
		await settle()
		root.size = Vector2i(568,320) if sid == "zhiyu" else Vector2i(320,568)
		await settle()
		await walk(r, ROUTES[sid])
		check(r.drill.won and r.accept.visible and not r.drill.learned_example.is_empty(), "successful practice " + sid)
		for screen in sizes:
			root.size = screen
			await settle()
			frame(r)
		game._learn("bad", r)
		check(state.data == before and bytes == FileAccess.get_file_as_bytes(state.SAVE_PATH) and game.rng.state == rng_state, "no writes/RNG before confirm")
		r.accept.pressed.emit()
		r.accept.pressed.emit()
		var expected := before.duplicate(true)
		expected.inventory.book -= 1
		expected.pets[0].skills.append(sid)
		check(state.data == expected and r.learned and r.depart.visible and not r.accept.visible, "single use, no other mutation " + sid)
		r.depart.pressed.emit()
		check(game.current_screen == "explore" and not game.import_entry_suppressed, "explore after learning")
		state.load_game()
		check(state.inv("book") == 0 and state.active_pet().skills == [sid], "persist on reload " + sid)
		game._start_battle("park")
		game.bt_timer.stop()
		check(game.battle.me.pet.skills == [sid], "new real fighter retains skill " + sid)
		game.show_screen("home")
		await settle()
	await boundaries()
	print("SAMPLES ", samples, "   CHECKS ", checks, "   FAILURES ", failures)
	print("SKILL_TRIAL_PASS" if failures == 0 else "SKILL_TRIAL_FAIL")
	quit(1 if failures else 0)

func boundaries() -> void:
	game.reduced_motion = true
	for mode in ["close", "swap", "import", "busy", "known", "full", "empty", "away", "saved"]:
		var prior: Array = []
		if mode == "known":
			prior = ["mengyao"]
		if mode == "full":
			prior = ["zhiyu", "guwu", "tiebi"]
		await fresh(prior, 0 if mode == "empty" else 2)
		var r := await open("mengyao")
		check(r.feedback.reduced, "reduced motion propagated")
		if mode == "busy":
			r.buttons.guard.pressed.emit()
			check(r.feedback.busy(), "testing active animation")
			r.back.pressed.emit()
			check(game.skill_ring == null and not game.import_entry_suppressed, "can leave mid-impact")
			continue
		await walk(r, ROUTES.mengyao)
		match mode:
			"close":
				r.back.pressed.emit()
				game._open_trial("tiebi", "pet_1")
			"swap":
				state.set_active("pet_2")
				state.set_active("pet_1")
			"import":
				state.data = state.data.duplicate(true)
				state.state_changed.emit()
			"away":
				state.data.outing = {"phase": "away", "id": "pet_1", "start": int(Time.get_unix_time_from_system()), "length": 90, "result": "walk"}
			"saved":
				r.accept.pressed.emit()
				check(r.learned and state.inv("book") == 1 and state.active_pet().skills == ["mengyao"], "two books, spent one")
			_:
				check(not r.accept.visible, mode + " never offers to spend")
		var previous: Dictionary = state.data.duplicate(true)
		r.accept.pressed.emit()
		game._learn("mengyao", r)
		check(state.data == previous, "stale/duplicate " + mode)
		game.show_screen("home")
		await settle()
