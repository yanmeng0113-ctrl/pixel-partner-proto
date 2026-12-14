extends ColorRect
## Local scene only. No inventory or save write here. The host owns the
## single commit capability, revoked on close, screen change or save replacement.
const Trial = preload("res://scripts/skill_trial.gd")
const Tactics = preload("res://scripts/battle_tactics.gd")
const Feedback = preload("res://scripts/battle_feedback.gd")
const Life = preload("res://scripts/companion_life.gd")
const Appearance = preload("res://scripts/appearance.gd")
const Detail = preload("res://scripts/pixel_detail.gd")
const UI = preload("res://scripts/pixel_theme.gd")
const BLUE := Color("9bd4ff")
const GOLD := Color("ffda87")
const MINT := Color("94edc5")
const CORAL := Color("ffae9a")

var host
var partner: Dictionary
var sid: String
var drill: Trial
var busy := false
var learned := false
var hero: TextureRect
var foe: TextureRect
var feedback: Feedback
var frame := PanelContainer.new()
var panes := BoxContainer.new()
var heading := HBoxContainer.new()
var board := VBoxContainer.new()
var desk := VBoxContainer.new()
var arena := TextureRect.new()
var moves := GridContainer.new()
var buttons := {}
var life_bars := []
var titles := []
var intent: Label
var detail: Label
var summary: Label
var advice: Label
var back: Button
var again: Button
var accept: Button
var depart: Button

func _line(parent: Control, caption: String, points: int, tint: Color) -> Label:
	var l: Label = host.reading_label(caption, points, tint)
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(l)
	return l

func _key(parent: Control, text_: String) -> Button:
	var b: Button = host.reading_button(text_, 0)
	b.set_meta("dex_chip", true)
	host._size_reading_button(b)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(b)
	return b

func launch(game: Control, selected: String, active: Dictionary) -> void:
	host = game
	partner = active
	sid = selected
	color = Color("060f1af5")
	z_index = 52
	mouse_filter = MOUSE_FILTER_STOP
	host.add_child(self)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(frame)
	frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	UI.trim(frame, Color("102139"), Color("5081a8"), 14, 12)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	frame.add_child(content)
	content.add_child(heading)
	_line(heading, "%s  ·  试技" % GameData.LEARNABLE[sid].name, 22, GOLD)
	back = _key(heading, "返回")
	back.size_flags_horizontal = SIZE_SHRINK_END
	back.pressed.connect(host._leave_trial.bind(self, false))
	content.add_child(panes)
	panes.size_flags_vertical = SIZE_EXPAND_FILL
	panes.add_theme_constant_override("separation", 16)
	for p in [board, desk]:
		p.size_flags_horizontal = SIZE_EXPAND_FILL
		p.size_flags_vertical = SIZE_EXPAND_FILL
		p.add_theme_constant_override("separation", 10)
		panes.add_child(p)
	desk.alignment = BoxContainer.ALIGNMENT_CENTER
	drill = Trial.new(sid)
	var hud := HBoxContainer.new()
	hud.add_theme_constant_override("separation", 16)
	board.add_child(hud)
	for col in [MINT, CORAL]:
		var group := VBoxContainer.new()
		group.size_flags_horizontal = SIZE_EXPAND_FILL
		hud.add_child(group)
		var name_label := _line(group, "", 16, col)
		name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		name_label.clip_text = true
		titles.append(name_label)
		life_bars.append(host._progress_track(group, col))
	arena.texture = host.load_tex(host.BG_DIR + drill.config.area + ".webp")
	arena.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	arena.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	arena.size_flags_vertical = SIZE_EXPAND_FILL
	arena.clip_contents = true
	arena.resized.connect(_layout_actors)
	board.add_child(arena)
	hero = _fighter(true, partner)
	var species: String = drill.config.foe
	foe = _fighter(false, {"species": species, "coat": GameData.COATS[species][0].slug, "stage": 1})
	Detail.add_to(arena, Detail.Kind.ARENA)
	feedback = Feedback.new(arena, hero, foe, host.sound.cue)
	feedback.reduced = host.reduced_motion
	feedback.impact.connect(_impact)
	feedback.finished.connect(_refresh)
	intent = _line(board, "", 20, CORAL)
	advice = _line(desk, "", 17, GOLD)
	detail = _line(desk, "", 17, MINT)
	summary = _line(desk, "", 16, BLUE)
	desk.add_child(moves)
	moves.columns = 2 if sid == "zhiyu" else 3
	moves.add_theme_constant_override("h_separation", 8)
	moves.add_theme_constant_override("v_separation", 8)
	for move in ["hit", "guard", "burst", "heal"]:
		if move == "heal" and sid != "zhiyu":
			continue
		var b := _key(moves, Tactics.title([sid], move))
		b.pressed.connect(_act.bind(move))
		buttons[move] = b
	again = _key(desk, "再试一次")
	again.pressed.connect(_restart)
	accept = _key(desk, "")
	host._style_capture_action(accept)
	accept.pressed.connect(_commit)
	depart = _key(desk, "带它去探索")
	host._style_capture_action(depart)
	depart.pressed.connect(_explore)
	resized.connect(layout)
	layout()
	_refresh()
	back.grab_focus()

func _fighter(ally: bool, pet: Dictionary) -> TextureRect:
	var foot := Control.new()
	foot.mouse_filter = MOUSE_FILTER_IGNORE
	arena.add_child(foot)
	var sprite := TextureRect.new()
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite.flip_h = ally
	sprite.texture = host.pet_texture(pet)
	sprite.mouse_filter = MOUSE_FILTER_IGNORE
	foot.add_child(sprite)
	sprite.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Detail.add_to(sprite, Detail.Kind.SHADE)
	var pose := Life.new()
	pose.name = "Pose"
	pose.arena = true
	sprite.add_child(pose)
	Appearance.apply(sprite, pet)
	pose.set_reduced_motion(host.reduced_motion)
	pose.bind_art()
	return sprite

func layout() -> void:
	var scale_: float = host.reading_scale
	for b in buttons.values():
		b.custom_minimum_size.x = maxf(96, ceili(44.0 / scale_))
	var portrait := size.y > size.x
	panes.vertical = portrait
	board.size_flags_stretch_ratio = 1.2 if portrait else 1.0
	var short := size.y * scale_ < 400.0
	var margin := 8.0 if short else 14.0
	var side := maxf(margin, (size.x - (810.0 if portrait else 1440.0)) / 2.0)
	frame.offset_left = side
	frame.offset_right = -side
	frame.offset_top = margin
	frame.offset_bottom = -maxf(margin, ceili(14.0 / scale_))
	arena.custom_minimum_size.y = 85 if short else 138
	back.custom_minimum_size.x = maxf(96, ceili(58.0 / scale_))

func _layout_actors() -> void:
	if not is_instance_valid(hero) or not is_instance_valid(foe):
		return
	var side := minf(arena.size.y * 0.82, arena.size.x * 0.41)
	for actor in [hero, foe]:
		var anchor: Control = actor.get_parent()
		anchor.size = Vector2.ONE * side
		anchor.position = Vector2(arena.size.x * (0.28 if actor == hero else 0.72) - side * 0.5, arena.size.y * 0.88 - side)

func _impact(actor: TextureRect, hp: Vector3i) -> void:
	var index := 0 if actor == hero else 1
	life_bars[index].max_value = hp.y
	life_bars[index].value = hp.x
	var label: String = "我方" if index == 0 else GameData.SPECIES[drill.config.foe].name
	titles[index].text = "%s  %d / %d" % [label, hp.x, hp.y]
	actor.get_node("Pose").set_exhausted(hp.x == 0)

func _act(move: String) -> void:
	if not host._owns_trial(self) or busy or feedback.busy() or not drill.legal(move):
		return
	for b in buttons.values():
		b.disabled = true
	for beat in drill.play(move):
		var target := hero if beat.ally else foe
		beat.target = target
		beat.color = MINT if beat.kind == "heal" else (CORAL if beat.ally else GOLD)
		beat.hp = Vector3i(beat.hp, 100 if beat.ally else drill.config.target, 0)
		feedback.play(beat)

func _refresh() -> void:
	if is_queued_for_deletion():
		return
	_impact(hero, Vector3i(drill.me.hp, 100, 0))
	_impact(foe, Vector3i(drill.foe_hp, drill.config.target, 0))
	moves.visible = not drill.done
	again.visible = drill.done and not drill.won
	accept.visible = false
	depart.visible = false
	if drill.done:
		intent.text = "过关！" if drill.won else "对战结束  ·  没有扣书"
		intent.add_theme_color_override("font_color", MINT if drill.won else CORAL)
		if not drill.won:
			advice.text = drill.reason
			detail.text = drill.result
			summary.text = "可以重新开始，不扣技能书。"
			return
		advice.text = drill.learned_example
		detail.text = GameData.LEARNABLE[sid].desc
		var has_skill: bool = learned or partner.skills.has(sid)
		var room: bool = partner.skills.size() < 3
		var books: int = State.inv("book")
		summary.text = "已学会，探索时生效。" if has_skill else "技能书 %d  ·  技能位 %d/4" % [books, 1 + partner.skills.size()]
		accept.disabled = false
		if has_skill:
			depart.visible = true
		elif not room:
			summary.text = "技能位已满，本次不扣书。"
			depart.hide()
		elif books < 1:
			summary.text = "技能书不足，探索胜利有机会获得。"
			depart.text = "去探索"
			depart.visible = true
		else:
			accept.visible = true
			accept.text = "学会「%s」 · 技能书 ×1" % GameData.LEARNABLE[sid].name
		return
	var move_list: Array = drill.config.turns
	var threat := drill.threat()
	var harm: int = drill.preview("hit", [sid]).take
	var next := "下回合 " + String(Tactics.THREATS[move_list[drill.turn + 1]]) if drill.turn + 1 < move_list.size() else "最后一回合"
	intent.text = "%s %d  ·  %s" % [Tactics.THREATS[threat], harm, next]
	intent.add_theme_color_override("font_color", CORAL if threat == "heavy" else BLUE)
	var energy: int = drill.me.energy
	advice.text = "回合 %d/%d   力量 %s" % [drill.turn + 1, move_list.size(), "●".repeat(energy) + "○".repeat(2 - energy)]
	detail.text = drill.config.goal + "\n" + drill.comparison()
	summary.text = "对方先手。攻击+1格，守反重击满格。" if drill.turn == 0 else drill.result
	for move in buttons:
		var b: Button = buttons[move]
		b.disabled = not drill.legal(move)
		var p := drill.preview(move, [sid])
		var effect := "打 %d" % p.deal
		if move == "guard":
			effect = "反%d 受%d" % [p.deal, p.take]
		elif move == "heal":
			effect = "冷却中" if drill.me.heal_cd > 0 else ("需1格" if b.disabled else "+%d" % p.heal)
		elif move == "burst" and b.disabled:
			effect = "需2格"
		b.text = Tactics.title([sid], move) + "\n" + effect

func _restart() -> void:
	if not host._owns_trial(self) or busy or feedback.busy() or not drill.done or drill.won:
		return
	drill = Trial.new(sid)
	_refresh()

func _commit() -> void:
	if not host._owns_trial(self) or busy or feedback.busy() or not drill.won or not accept.visible:
		return
	if learned or partner.skills.has(sid) or partner.skills.size() >= 3 or State.inv("book") < 1:
		_refresh()
		return
	host._learn(sid, self)

func _explore() -> void:
	if host._owns_trial(self) and not busy and not feedback.busy() and drill.won and depart.visible:
		host._leave_trial(self, true)

func finish(success: bool) -> void:
	busy = false
	learned = success
	if success:
		partner = State.active_pet()
		host.sound.cue("win")
		_refresh()
	else:
		summary.text = "保存失败，未扣书。点下方重试。"
		accept.disabled = false

func dismiss() -> void:
	if feedback:
		feedback.clear()
	hide()
	queue_free()
