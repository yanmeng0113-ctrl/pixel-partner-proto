extends Control
## Local expression clock. No game random numbers, no background timers.
const Appearance = preload("res://scripts/appearance.gd")
var night := false
var asleep := false
var elapsed := 0.0
var next_frame := 0.0
var greeting := 0.0
var arena := false
var exhausted := false
var reduced := false
var phase := 0.0
var gesture := Vector4.ZERO
var family := ""
# Each rig is tied to a single source asset. Keep the directory in Web exports.
const STRIKE_DIR := "res://assets/strike_uv/"
var strike_ready := false
var action := 0.0
var tail_zone := Vector3.ZERO
var pose: ShaderMaterial
var sprite: TextureRect

func _ready() -> void:
	sprite = get_parent() as TextureRect
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visibility_changed.connect(_visibility)
	_visibility()

func _visibility() -> void:
	set_process(is_visible_in_tree() and not reduced and not exhausted)

func bind_art() -> void:
	release_strike_art()
	set_exhausted(false)
	pose = null
	gesture = Vector4.ZERO
	tail_zone = Vector3.ZERO
	family = ""
	rest()
	if not sprite.texture:
		return
	var pack := sprite.texture.resource_path.get_file().get_basename()
	if not Appearance.ANCHORS.has(pack):
		return
	pose = sprite.material as ShaderMaterial
	if not pose:
		pose = ShaderMaterial.new()
		pose.shader = Appearance.LOOK_SHADER
		pose.set_shader_parameter("eyes", Appearance.ANCHORS[pack][0])
		pose.set_shader_parameter("ground", float(Appearance.ANCHORS[pack][1]))
		sprite.material = pose
	if arena:
		var path := STRIKE_DIR + pack + ".png"
		if ResourceLoader.exists(path, "Texture2D"):
			var lut := load(path) as Texture2D
			if lut and lut.get_width() == 1280 and lut.get_height() == 256:
				pose.set_shader_parameter("strike_uv", lut)
				strike_ready = true
	set_strike(0)
	_find_gesture(pack)
	pose.set_shader_parameter("gesture_zone", gesture)
	# Safe tip bounds in 256 px art coordinates (left, top, bottom).
	# Stay below seated ears and above the hip of standing silhouettes.
	if pack.begins_with("BC-"):
		tail_zone = Vector3(175, 137, 210)
	elif pack == "PE-01" or (pack.begins_with("PE-") and int(pack.right(2)) in range(10, 22)):
		tail_zone = Vector3(162, 24, 139)
	elif pack in ["BD-01", "BD-02", "BD-03", "BD-09"]:
		tail_zone = Vector3(182, 122, 203)
	elif pack in ["PE-02", "PE-22", "PE-23"]:
		tail_zone = Vector3(177, 72, 159)
	_update_pose()

# The radius fades to zero before the planted paws. Eye and coat coordinates
# follow the same UV sample. The initial and mature silhouettes use separate regions.
func _find_gesture(pack: String) -> void:
	if pack.begins_with("BC-"):
		family = "paw"
		gesture = Vector4(61, 170, 31, 37)
	elif pack == "PE-01" or (pack.begins_with("PE-") and int(pack.right(2)) in range(10, 22)):
		family = "paw"
		gesture = Vector4(67, 137, 49, 54)
	elif pack.begins_with("BD-") or pack in ["PE-02", "PE-22", "PE-23", "PE-24", "PE-25", "PE-26", "PE-27", "PE-28", "PE-29", "PE-30", "PE-31"]:
		family = "ear"
		var eyes: Vector4 = Appearance.ANCHORS[pack][0]
		gesture = Vector4(eyes.z + 25.0, eyes.w - 17.0, 48, 54)
	else:
		match pack:
			"PS-01", "PS-02", "PE-03", "PE-08":
				family = "wing"
				gesture = Vector4(174, 166, 55, 51)
			"PS-06", "PE-07":
				family = "fin"
				gesture = Vector4(198, 140, 54, 76)
			"PS-07", "PE-04":
				family = "fin"
				gesture = Vector4(203, 126, 58, 65)
			"PS-05", "PE-06":
				family = "ears"
				gesture = Vector4(107, 64, 83, 68)
			"PS-03", "PE-09":
				family = "throat"
				gesture = Vector4(96, 149, 53, 43)
			"PS-04", "PE-05":
				family = "throat"
				gesture = Vector4(47, 112, 46, 50)

func set_reduced_motion(value: bool) -> void:
	reduced = value
	if value:
		rest()
	_visibility()
	_update_pose()

func set_night(value: bool) -> void:
	night = value
	elapsed = 0.0
	asleep = false
	_update_pose()

func rest() -> void:
	set_strike(0)
	asleep = false
	elapsed = 0.0
	greeting = 0.0
	action = 0.0
	_update_pose()

func greet() -> void:
	if reduced:
		return
	asleep = false
	greeting = 1.35
	elapsed = 0.0
	_update_pose()

func set_exhausted(value: bool) -> void:
	if exhausted == value:
		return
	exhausted = value
	if exhausted:
		set_strike(0)
	# Use a still, tired expression for a defeated companion. Recovery is
	# tied to the next combatant's health, not a delayed animation callback.
	sprite.modulate = Color("d2d8e6cc") if value else Color.WHITE
	_visibility()
	_update_pose()

func release_strike_art() -> void:
	set_strike(0)
	if pose and strike_ready:
		pose.set_shader_parameter("strike_uv", null)
	strike_ready = false

func set_strike(frame: int) -> void:
	if pose:
		var visible_frame := clampi(frame, 0, 5) if strike_ready and not reduced and not exhausted else 0
		pose.set_shader_parameter("strike_frame", visible_frame)

func set_action(value: float) -> void:
	action = value
	_update_pose()

func _process(delta: float) -> void:
	elapsed += delta
	greeting = maxf(0, greeting - delta)
	next_frame -= delta
	if next_frame <= 0.0:
		next_frame += 1.0 / 18.0
		next_frame = maxf(next_frame, 0.0)
		_update_pose()

func _update_pose() -> void:
	if not pose:
		return
	var clock := elapsed + phase
	asleep = not reduced and night and elapsed > 8.0
	var blinking := fmod(clock + 1.22, 4.73) < 0.18 or fmod(clock, 11.6) > 11.45
	var lids := 1 if exhausted else (0 if reduced else (2 if greeting > 0.42 else (1 if asleep or blinking else 0)))
	pose.set_shader_parameter("lids", lids)
	if tail_zone != Vector3.ZERO:
		var swing := 0.0
		if not reduced and not exhausted and greeting > 0:
			swing = sin(elapsed * 14.0) * 4.0
		elif not asleep and not reduced and not exhausted:
			swing = sin(clock * 5.0) * (1.8 + 0.9 * sin(clock * 2.0))
		pose.set_shader_parameter("tail_tip", Vector4(tail_zone.x, tail_zone.y, tail_zone.z, swing))
	var shift := Vector2.ZERO if reduced else (Vector2(1.2, 2.5) if exhausted else _gesture_shift(clock))
	pose.set_shader_parameter("gesture_shift", shift)
	if not arena:
		queue_redraw()

func _gesture_shift(clock: float) -> Vector2:
	# The normal motions sit below the greeting and the strike anticipation.
	var ripple := sin(clock * 3.0)
	var hello := sin(clampf(greeting / 1.35, 0.0, 1.0) * PI)
	var calm := 0.40 if asleep else 1.0
	var idle := Vector2.ZERO
	match family:
		"paw": idle = Vector2(ripple, 1.7 * ripple - 6.5 * hello)
		"ear": idle = Vector2(1.65 * ripple + 3.6 * hello, -1.15 * ripple - 4.4 * hello)
		"wing": idle = Vector2(2.4 * ripple + 3.7 * hello, 1.9 * ripple - 5.7 * hello)
		"fin":
			var turn := sin(clock * 7.0)
			idle = Vector2(3.2 * turn + hello, 4.6 * turn + hello * sin(clock * 12.0) * 2.1)
		"ears": idle = Vector2(2.5 * ripple + 5.6 * hello, 0.85 * ripple - 2.2 * hello)
		"throat": idle = Vector2(ripple - 4.3 * hello, 1.9 * ripple + 1.6 * hello)
	return (idle * calm + Vector2(-5.4, 3.8) * action).limit_length(8.5)

func _draw() -> void:
	if not asleep:
		return
	# Draw the floating z's on a pixel grid, independent of font availability.
	for i in 2:
		var t := fposmod(elapsed * 0.37 + i * 0.5, 1.0)
		var p := (size * Vector2(0.79 + t * 0.08, 0.26 - t * 0.30)).round()
		var unit := roundf(2.0 + t * 2.0)
		var line := PackedVector2Array([p, p + Vector2(4, 0) * unit, p + Vector2(0, 4) * unit, p + Vector2(4, 4) * unit])
		draw_polyline(line, Color(0.09, 0.15, 0.29, sin(t * PI)), unit + 4)
		draw_polyline(line, Color(1, 0.96, 0.72, sin(t * PI)), unit)
