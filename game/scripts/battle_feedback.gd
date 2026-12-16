extends RefCounted
## Serializes presentation only. The battlefield and save have already resolved each beat.

signal impact(target: TextureRect, hp: Vector3i)
signal finished

const Life = preload("res://scripts/companion_life.gd")
const Fx = preload("res://scripts/companion_fx.gd")
const Appearance = preload("res://scripts/appearance.gd")

var reduced := false
# QA can inspect the poses at normal speed without the layers drawn on impact.
var show_impact_fx := not OS.get_cmdline_user_args().has("--qa-hide-impact-fx")
var support: TextureRect
var stage: Control
var player: TextureRect
var enemy: TextureRect
var cue: Callable
var _support_id := ""
var _queue: Array[Dictionary] = []
var _motion: Tween

func _init(arena: Control, friendly: TextureRect, opposing: TextureRect, sound_cue: Callable) -> void:
	stage = arena
	player = friendly
	enemy = opposing
	cue = sound_cue
	support = TextureRect.new()
	support.mouse_filter = Control.MOUSE_FILTER_IGNORE
	support.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	support.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	support.flip_h = true
	support.hide()
	stage.add_child(support)
	var support_pose := Life.new()
	support_pose.name = "Pose"
	support_pose.arena = true
	support.add_child(support_pose)

func busy() -> bool:
	return _motion != null

func play(beat: Dictionary) -> void:
	if not stage.is_visible_in_tree():
		return
	_queue.append(beat)
	if not busy():
		_next()

func clear() -> void:
	_queue.clear()
	if _motion != null:
		_motion.kill()
		_motion = null
	_restore()
	for layer in stage.get_tree().get_nodes_in_group("combat_impact"):
		layer.hide()
		layer.queue_free()

func release_strike_art() -> void:
	for fighter in [player, enemy, support]:
		if is_instance_valid(fighter) and fighter.has_node("Pose"):
			fighter.get_node("Pose").release_strike_art()
	_support_id = ""

func _restore() -> void:
	for fighter in [player, enemy]:
		if not is_instance_valid(fighter):
			continue
		fighter.position = Vector2.ZERO
		fighter.self_modulate = Color.WHITE
		fighter.get_node("Pose").set_action(0.0)
		fighter.get_node("Pose").set_strike(0)
	if is_instance_valid(support):
		support.get_node("Pose").set_strike(0)
		support.hide()

func _next() -> void:
	_motion = null
	if _queue.is_empty():
		finished.emit()
		return
	var beat: Dictionary = _queue.pop_front()
	var target: TextureRect = beat.target
	var attacker := player if target == enemy else enemy
	var direction := 1.0 if target == enemy else -1.0
	var kind: String = beat.kind
	var big: bool = beat.get("strong", false)
	var friendly: Dictionary = beat.get("support", {})
	var strike := not kind in ["heal", "win"]
	var travel := attacker.size.x * (0.34 if big else 0.24)
	var rest := Vector2.ZERO
	var forward := Vector2(direction * travel, -2.0)
	var left := Vector2(-direction * travel * 0.23, 2.0)
	var recoil := Vector2(direction * target.size.x * (0.15 if big else 0.08), 0)
	if kind == "guard":
		recoil *= 0.4
	elif kind == "dodge":
		recoil.y = -target.size.y * 0.09
	var actor := attacker if friendly.is_empty() else support
	var lead := 0.12 if big else 0.075
	var reach := 0.095 if strike else 0.055
	_motion = stage.create_tween()
	if reduced:
		if not friendly.is_empty():
			_show_support(friendly, beat.art)
		_motion.tween_interval(lead + reach)
	elif not friendly.is_empty():
		_show_support(friendly, beat.art)
		var enter := support.position + Vector2(support.size.x * 0.42, -3)
		_motion.tween_property(support, "position", enter, lead + reach).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if strike:
			_motion.parallel().tween_method(_strike_cel.bind(actor, lead), 0.0, lead + reach, lead + reach)
	elif strike:
		_motion.tween_callback(_pose.bind(attacker, -0.55))
		_motion.tween_callback(_set_cel.bind(attacker, 1))
		_motion.tween_property(attacker, "position", left, lead).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_motion.tween_callback(_pose.bind(attacker, 1.0 if big else 0.72))
		_motion.tween_callback(_set_cel.bind(attacker, 2))
		_motion.tween_property(attacker, "position", forward, reach).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	else:
		_motion.tween_interval(lead + reach)
	if not reduced and strike:
		_motion.tween_callback(_set_cel.bind(actor, 3))
	_motion.tween_callback(_land.bind(beat, direction))
	if not reduced and strike:
		_motion.tween_callback(_pose.bind(target, -0.8 if big else -0.45))
		_motion.tween_property(target, "position", recoil, 0.055)
		if kind not in ["guard", "dodge"]:
			_motion.parallel().tween_property(target, "self_modulate", Color("e9b9a4"), 0.055)
		_motion.tween_property(target, "position", rest, 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_motion.parallel().tween_property(target, "self_modulate", Color.WHITE, 0.11)
		_motion.parallel().tween_method(_recover_cel.bind(actor), 0.0, 1.0, 0.11)
		if friendly.is_empty():
			_motion.parallel().tween_property(attacker, "position", rest, 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	else:
		_motion.tween_interval(0.14)
	_motion.tween_callback(_restore)
	_motion.tween_callback(_next)

func _set_cel(actor: TextureRect, frame: int) -> void:
	if not is_instance_valid(actor) or not actor.has_node("Pose"):
		return
	actor.get_node("Pose").set_strike(0 if reduced else frame)

func _strike_cel(seconds: float, actor: TextureRect, lead: float) -> void:
	_set_cel(actor, 1 if seconds < lead else 2)

func _recover_cel(progress: float, actor: TextureRect) -> void:
	# 55 ms of recoil + the first 45 ms of the existing 110 ms return.
	# Hold the actual paw/wing/fin at contact for 100 ms without extending
	# the turn, delaying HP feedback, or changing reduced-motion playback.
	if progress * 110.0 < 45.0:
		return
	_set_cel(actor, 4 if progress * 110.0 < 78.0 else 5)

func _pose(fighter: TextureRect, amount: float) -> void:
	if not is_instance_valid(fighter) or not fighter.has_node("Pose"):
		return
	fighter.get_node("Pose").set_action(amount)

func _show_support(pet: Dictionary, art: Texture2D) -> void:
	if _support_id != String(pet.id) or support.texture != art:
		_support_id = pet.id
		support.texture = art
		Appearance.apply(support, pet)
		support.get_node("Pose").bind_art()
	support.get_node("Pose").set_reduced_motion(reduced)
	var anchor := player.get_parent() as Control
	var side := anchor.size.x * 0.73
	var centre := player.get_global_rect().get_center() - stage.get_global_position()
	support.size = Vector2(side, side)
	support.position = Vector2(maxf(3.0, centre.x - side * 1.52), centre.y + anchor.size.y * 0.44 - side)
	support.show()

func _land(beat: Dictionary, direction: float) -> void:
	var target: TextureRect = beat.target
	if not is_instance_valid(target):
		return
	if beat.has("hp"):
		impact.emit(target, beat.hp)
	var kind: String = beat.kind
	if show_impact_fx and is_instance_valid(target.get_parent()):
		Fx.combat_hit(target.get_parent(), kind, beat.caption, beat.color, direction, beat.get("strong", false), reduced)
	match kind:
		"win": cue.call("win")
		"heal": cue.call("heal")
		"dodge": cue.call("dodge")
		"guard": cue.call("shield")
		"bite": cue.call("bite")
		_: cue.call("hit")
