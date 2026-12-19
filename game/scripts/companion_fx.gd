extends Control
## 装饰层只负责绘制，不读写存档、战斗随机数或游戏计时器。
## 所有坐标相对宿主控件，在滚动和横竖屏切换时一起移动。

var landscape := ""
var shadow_subject: Control
var weather := 1
var skill := ""
var elapsed := 0.0
var frame_time := 0.0
var duration := 0.0
var symbol: Texture2D
var caption := ""
var tint := Color.WHITE
var count := 0
var reduced := false
var combat := false
var strong := false
var direction := 1.0

static func _attach(host: Control):
	var layer = new()
	host.add_child(layer)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.visibility_changed.connect(layer._sync_visibility)
	layer._sync_visibility()
	return layer

static func scenery(host: Control, kind: String, quiet := false):
	var layer = _attach(host)
	layer.landscape = kind
	layer.add_to_group("outdoor_layers")
	layer.set_reduced_motion(quiet)
	return layer

func set_reduced_motion(value: bool) -> void:
	reduced = value
	if value:
		elapsed = 0.0
	_sync_visibility()
	queue_redraw()

func set_weather(value: int) -> void:
	weather = value
	_sync_visibility()
	queue_redraw()

static func action(host: Control, kind: String) -> void:
	if not is_instance_valid(host) or not host.is_visible_in_tree():
		return
	var layer = _attach(host)
	layer.skill = kind
	layer.z_index = 1
	layer.duration = 0.48 if kind != "win" else 1.4

static func combat_hit(host: Control, kind: String, text: String, color: Color, facing: float, heavy: bool, quiet: bool) -> void:
	if not host.is_visible_in_tree():
		return
	for child in host.get_children():
		if child.is_in_group("combat_impact"):
			child.caption = ""
			child.queue_redraw()
	var layer = _attach(host)
	layer.add_to_group("combat_impact")
	layer.combat = true
	layer.skill = kind
	layer.caption = text
	layer.tint = color
	layer.direction = facing
	layer.strong = heavy
	layer.reduced = quiet
	layer.duration = 0.72 if kind != "win" else 0.92
	layer.z_index = 3

static func burst(host: Control, icon: Texture2D, color: Color, amount := 12, text := "", quiet := false) -> void:
	if not is_instance_valid(host) or not host.is_visible_in_tree():
		return
	var layer = _attach(host)
	layer.symbol = icon
	layer.tint = color
	layer.caption = text
	layer.count = 1 if quiet else amount
	layer.reduced = quiet
	layer.z_index = 2
	layer.duration = 0.83 if not text.is_empty() else 1.14

static func snack(host: Control, food: Texture2D, love: Texture2D) -> void:
	if not is_instance_valid(host) or not host.is_visible_in_tree():
		return
	var layer = _attach(host)
	layer.symbol = food
	layer.duration = 0.52
	layer.landscape = "snack"
	var tw := host.create_tween()
	tw.tween_interval(0.5)
	tw.tween_callback(burst.bind(host, love, Color("ffc0cb"), 5))

func _sync_visibility() -> void:
	var active := is_visible_in_tree()
	set_process(active and (not is_in_group("outdoor_layers") or (weather != 1 and not reduced)))
	if not active and duration > 0.0:
		queue_free()

func _process(delta: float) -> void:
	elapsed += delta
	if duration > 0.0 and elapsed >= duration:
		queue_free()
		return
	frame_time += delta
	if frame_time >= (0.033 if duration > 0.0 else 0.083):
		frame_time = 0.0
		queue_redraw()

func _draw() -> void:
	if size.x <= 1.0 or size.y <= 1.0:
		return
	var t := clampf(elapsed / maxf(duration, 0.01), 0, 1)
	if combat:
		_draw_impact(t)
	elif not skill.is_empty():
		_draw_skill(t)
	elif landscape == "snack":
		var side := minf(size.x, size.y) * (0.34 - t * 0.16)
		var p := size * Vector2(0.08 + 0.29 * t, 0.88 - 0.4 * t - 0.28 * sin(PI * t))
		draw_texture_rect(symbol, Rect2(p - Vector2.ONE * side * 0.5, Vector2.ONE * side), false)
	elif not landscape.is_empty():
		_draw_ambient()
	else:
		_draw_burst(t)

func _draw_ambient() -> void:
	var warm := landscape == "room"
	if warm and is_instance_valid(shadow_subject) and shadow_subject.visible:
		# 地毯上的像素投影，不随伙伴的跳跃上下漂移。
		for line in range(-3, 4):
			var width := size.y * (0.49 - 0.028 * line * line)
			draw_rect(Rect2((size.x - width) * 0.5, size.y * 0.843 + line * 3, width, 3), Color(0.31, 0.13, 0.05, 0.30))
	if reduced or weather < 2:
		return
	# Map cottage glass in cover coordinates. Use only the inside of each arch.
	var area := size
	if warm:
		area = Vector2(16, 9) * maxf(size.x / 16.0, size.y / 9.0)
	var origin := (size - area) * 0.5
	var density := 76 if weather == 4 else (38 if weather == 5 else 19)
	for i in range(density):
		var phase := float(i) * 2.47
		var speed := 0.08 + float(i % 5) * 0.017
		var u := fposmod(i * 0.617 + 0.04 * sin(phase + elapsed * 1.4), 1.0)
		var v := fposmod(i * 0.376 + elapsed * speed, 1.0)
		if weather == 3:
			v = 0.12 + 0.78 * fposmod(i * 0.38, 1.0) + 0.075 * sin(phase + elapsed)
		elif weather == 4:
			v = fposmod(i * 0.376 + elapsed * (0.86 + speed * 3.5), 1.0)
			u = fposmod(i * 0.617 - v * 0.14, 1.0)
		if warm:
			u = 0.24 + u * 0.52
			v = 0.18 + v * 0.274
			var dx := absf(u - 0.5)
			if (dx > 0.12 and dx < 0.16) or (dx > 0.12 and v < 0.25) or absf(v - 0.30) < 0.012:
				continue
		var p := (origin + area * Vector2(u, v)).round()
		var a := clampf(0.62 + 0.29 * sin(phase + elapsed * 2.1), 0.15, 1.0)
		match weather:
			2:
				var c := Color("ffb781") if i % 2 else Color("b3e875")
				if landscape == "BG-01":
					c = Color("ffabc9")
				draw_rect(Rect2(p, Vector2(9, 4)), c)
				draw_rect(Rect2(p + Vector2(4, -3 if sin(phase + elapsed * 3.4) > 0 else 3), Vector2(7, 3)), c.lightened(0.24))
			3:
				draw_circle(p, 9, Color(0.82, 1, 0.31, a * 0.19))
				draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), Color(1, 1, 0.54, a))
				draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), Color.WHITE)
			4:
				draw_line(p, p + Vector2(-3, 10), Color(0.72, 0.88, 1, a * 0.84), 2)
			5:
				draw_rect(Rect2(p, Vector2.ONE * (4 + i % 3)), Color(1, 1, 1, a))

func _draw_skill(t: float) -> void:
	var r := minf(size.x, size.y) * 0.41
	var p := size * 0.50
	var fade := 1.0 - t * t
	var sky := Color(0.47, 0.94, 1.0, fade)
	var honey := Color(1.0, 0.81, 0.29, fade)
	match skill:
		"heal", "boost":
			for i in 5:
				var q := p + r * Vector2((i - 2.0) * 0.45, 0.95 - t * 1.78 - 0.23 * (i % 3))
				var c := Color(0.45, 1.0, 0.69, fade) if skill == "heal" else honey
				draw_rect(Rect2(q - Vector2(9, 3), Vector2(18, 6)), c)
				draw_rect(Rect2(q - Vector2(3, 9), Vector2(6, 18)), c)
		"guard":
			draw_arc(p, r * (0.84 + t * 0.4), 0, TAU, 8, sky, 6)
			draw_arc(p, r * (0.94 + t * 0.4), 0, TAU, 8, Color(1, 1, 1, fade), 2)
		"dodge":
			for i in 3:
				draw_arc(p, r * (0.68 + t * 0.34 + i * 0.14), t * 4.0 + i * 1.8, t * 4.0 + i * 1.8 + 1.48, 12, sky, 4)
		"bite":
			for side in [-1, 1]:
				for i in range(-2, 3):
					var q := p + Vector2(i * r * 0.31, side * r * (0.78 - 0.51 * sin(t * PI)))
					var tooth := PackedVector2Array([q - Vector2(9, 0), q + Vector2(9, 0), q + Vector2(0, -side * 17)])
					draw_colored_polygon(tooth, Color(1, 0.96, 0.82, fade))
		"win":
			for i in 22:
				var dir := Vector2.from_angle(i * 2.4)
				var q := p + r * Vector2(dir.x * (0.32 + 1.85 * t), -3.7 * t + dir.y * t * 1.3 + 4.1 * t * t)
				draw_rect(Rect2(q.round(), Vector2(6, 10) if i % 2 else Vector2(10, 6)), honey if i % 3 else sky)
		_:
			for i in range(-1, 2):
				var q := p + Vector2(i * 14, 0)
				draw_line(q + r * Vector2(-0.3, 0.5) * t, q + r * Vector2(0.42, -0.56), honey if skill == "crit" else Color(1, 0.86, 0.77, fade), 5)

func _draw_burst(t: float) -> void:
	var radius := minf(size.x, size.y) * 0.48
	var fade := 1.0 - smoothstep(0.55, 1.0, t)
	for i in count:
		var angle := TAU * i / count + 0.23
		var dir := Vector2.from_angle(angle)
		var center := size * 0.5 + dir * radius * (0.28 + 0.83 * (1.0 - pow(1.0 - t, 3.0)))
		if reduced:
			center = size * Vector2(0.78, 0.26)
		else:
			center.y += 22.0 * t * t - 15.0 * t
		var side := clampf(radius * 0.23, 14, 33) * (1.0 if i % 2 == 0 else 0.68)
		if symbol:
			draw_texture_rect(symbol, Rect2(center - Vector2.ONE * side / 2, Vector2.ONE * side), false, Color(1, 1, 1, fade))
		else:
			draw_rect(Rect2(center.round(), Vector2(7, 7)), Color(tint, fade))
	if not caption.is_empty():
		var font := get_theme_default_font()
		var start := Vector2(0, size.y * 0.5 - t * 42)
		var px := clampi(int(size.y * 0.24), 26, 46)
		draw_string_outline(font, start, caption, HORIZONTAL_ALIGNMENT_CENTER, size.x, px, 9, Color(0.04, 0.08, 0.14, fade))
		draw_string(font, start, caption, HORIZONTAL_ALIGNMENT_CENTER, size.x, px, Color(tint, fade))

func _draw_impact(t: float) -> void:
	var span := minf(size.x, size.y)
	var centre := size * Vector2(0.5, 0.52)
	var fade := 1.0 - smoothstep(0.43, 1.0, t)
	var ink := Color(0.10, 0.12, 0.20, fade)
	var light := Color(tint, fade)
	if reduced:
		# Keep shape, colour and the number, with no moving sparks or bright wash.
		if skill in ["heal", "win", "guard"]:
			draw_arc(centre, span * 0.31, 0, TAU, 16, light, 3)
	elif t < 0.72:
		match skill:
			"heal", "guard", "dodge", "win":
				_draw_skill(t)
			_:
				_draw_contact(centre, span, t, ink, light)
	if caption.is_empty():
		return
	var top := clampf(size.y * 0.22, 20.0, 35.0)
	var lift := 0.0 if reduced else 16.0 * (1.0 - pow(1.0 - t, 3.0))
	var point := Vector2(-size.x * 0.18, top - lift)
	var width := size.x * 1.36
	var px := clampi(ceili(size.y * 0.24), 27, 43)
	var font := get_theme_default_font()
	draw_string_outline(font, point, caption, HORIZONTAL_ALIGNMENT_CENTER, width, px, 8, ink)
	draw_string(font, point, caption, HORIZONTAL_ALIGNMENT_CENTER, width, px, light)

func _draw_contact(centre: Vector2, span: float, t: float, ink: Color, light: Color) -> void:
	var reach := span * (0.36 if strong else 0.26)
	var stroke := 7.0 if strong else 4.0
	for slash in (2 if strong else 1):
		var p := centre + Vector2(direction * (t * reach * 0.45 + slash * reach * 0.54), -slash * 7.0)
		var points := PackedVector2Array([
			p + Vector2(-direction * reach, reach * 0.60),
			p + Vector2(-direction * reach * 0.08, reach * 0.12),
			p + Vector2(direction * reach, -reach * 0.82),
		])
		draw_polyline(points, ink, stroke + 3.0)
		draw_polyline(points, light, stroke)
	var rays := 7 if strong else 4
	for i in rays:
		var axis := Vector2.from_angle(float(i) * TAU / rays + 0.54)
		var distance := reach * (0.53 + 2.15 * t)
		var dot_size := 5 if strong else 3
		var point := (centre + axis * distance).round()
		draw_rect(Rect2(point, Vector2(dot_size * 2, dot_size)), light)
