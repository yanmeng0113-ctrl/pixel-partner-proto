extends Control
## 装饰层只负责绘制，不读写存档、战斗随机数或游戏计时器。
## 所有坐标相对宿主控件，在滚动和横竖屏切换时一起移动。

var landscape := ""
var elapsed := 0.0
var frame_time := 0.0
var duration := 0.0
var symbol: Texture2D
var caption := ""
var tint := Color.WHITE
var count := 0

static func _attach(host: Control):
	var layer = new()
	host.add_child(layer)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.visibility_changed.connect(layer._sync_visibility)
	layer._sync_visibility()
	return layer

static func scenery(host: Control, kind: String) -> void:
	var layer = _attach(host)
	layer.landscape = kind

static func burst(host: Control, icon: Texture2D, color: Color, amount := 12, text := "") -> void:
	if not is_instance_valid(host) or not host.is_visible_in_tree():
		return
	var layer = _attach(host)
	layer.symbol = icon
	layer.tint = color
	layer.caption = text
	layer.count = amount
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
	set_process(active)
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
	if landscape == "snack":
		var side := minf(size.x, size.y) * (0.34 - t * 0.16)
		var p := size * Vector2(0.08 + 0.29 * t, 0.88 - 0.4 * t - 0.28 * sin(PI * t))
		draw_texture_rect(symbol, Rect2(p - Vector2.ONE * side * 0.5, Vector2.ONE * side), false)
	elif not landscape.is_empty():
		_draw_ambient()
	else:
		_draw_burst(t)

func _draw_ambient() -> void:
	var warm := landscape == "room"
	if warm:
		# 地毯上的像素投影，不随伙伴的跳跃上下漂移。
		for line in range(-3, 4):
			var width := size.y * (0.49 - 0.028 * line * line)
			draw_rect(Rect2((size.x - width) * 0.5, size.y * 0.843 + line * 3, width, 3), Color(0.31, 0.13, 0.05, 0.30))
	for i in range(12 if warm else 8):
		var u := fposmod(i * 0.317 + elapsed * (0.012 if warm else 0.046), 1.0)
		var v := fposmod(i * 0.563 + elapsed * (-0.052 if warm else 0.081), 1.0)
		var pos := (Vector2(u, v) * size + Vector2(sin(i + elapsed) * 8.0, 0.0)).round()
		var color := Color("fff5bd") if warm or landscape == "BG-02" else Color("ddffaf")
		color.a = (0.43 + 0.26 * sin(elapsed * 2.3 + i)) * sin(PI * v)
		draw_rect(Rect2(pos, Vector2(4, 4) if warm else Vector2(7, 4)), color)
		if not warm:
			draw_rect(Rect2(pos + Vector2(3, -3), Vector2(6, 3)), color)

func _draw_burst(t: float) -> void:
	var radius := minf(size.x, size.y) * 0.48
	var fade := 1.0 - smoothstep(0.55, 1.0, t)
	for i in count:
		var angle := TAU * i / count + 0.23
		var dir := Vector2.from_angle(angle)
		var center := size * 0.5 + dir * radius * (0.28 + 0.83 * (1.0 - pow(1.0 - t, 3.0)))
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
