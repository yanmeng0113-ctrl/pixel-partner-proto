extends Control
## Local expression clock. No game random numbers, no background timers.
const Appearance = preload("res://scripts/appearance.gd")
var night := false
var asleep := false
var elapsed := 0.0
var next_frame := 0.0
var greeting := 0.0
var hopping := false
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
	set_process(is_visible_in_tree())

func bind_art() -> void:
	rest()
	if not sprite.texture:
		return
	var pack := sprite.texture.resource_path.get_file().get_basename()
	if not Appearance.ANCHORS.has(pack):
		pose = null
		return
	pose = sprite.material as ShaderMaterial
	if not pose:
		pose = ShaderMaterial.new()
		pose.shader = Appearance.LOOK_SHADER
		pose.set_shader_parameter("eyes", Appearance.ANCHORS[pack][0])
		pose.set_shader_parameter("ground", float(Appearance.ANCHORS[pack][1]))
		sprite.material = pose
	# Safe tip bounds in 256 px art coordinates (left, top, bottom).
	# Stay below seated ears and above the hip of standing silhouettes.
	tail_zone = Vector3.ZERO
	if pack.begins_with("BC-"):
		tail_zone = Vector3(175, 137, 210)
	elif pack == "PE-01" or (pack.begins_with("PE-") and int(pack.right(2)) in range(10, 22)):
		tail_zone = Vector3(162, 24, 139)
	elif pack in ["BD-01", "BD-02", "BD-03", "BD-09"]:
		tail_zone = Vector3(182, 122, 203)
	elif pack in ["PE-02", "PE-22", "PE-23"]:
		tail_zone = Vector3(177, 72, 159)
	_update_pose()

func set_night(value: bool) -> void:
	night = value
	elapsed = 0.0
	asleep = false
	_update_pose()

func resume() -> void:
	hopping = false

func rest() -> void:
	hopping = false
	asleep = false
	elapsed = 0.0
	greeting = 0.0
	queue_redraw()

func greet() -> void:
	asleep = false
	greeting = 1.35
	elapsed = 0
	hopping = true
	_update_pose()

func _process(delta: float) -> void:
	elapsed += delta
	greeting = maxf(0, greeting - delta)
	next_frame -= delta
	if next_frame <= 0:
		next_frame = 1.0 / 18.0
		_update_pose()

func _update_pose() -> void:
	if not pose:
		return
	asleep = night and elapsed > 8.0
	var blinking := fmod(elapsed + 1.22, 4.73) < 0.18 or fmod(elapsed, 11.6) > 11.45
	var lids := 2 if greeting > 0.42 else (1 if asleep or blinking else 0)
	pose.set_shader_parameter("lids", lids)
	if tail_zone != Vector3.ZERO:
		var swing := 0.0
		if greeting > 0:
			swing = sin(elapsed * 14.0) * 4.0
		elif not asleep:
			swing = sin(elapsed * 5.0) * (1.8 + 0.9 * sin(elapsed * 2.0))
		pose.set_shader_parameter("tail_tip", Vector4(tail_zone.x, tail_zone.y, tail_zone.z, swing))
	if not hopping:
		var y := roundf(3.0 + 1.8 * sin(elapsed * 2.8)) if asleep else roundf(-2.0 + 2.0 * cos(elapsed * 2.5))
		sprite.offset_top = y
		sprite.offset_bottom = y
	queue_redraw()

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
