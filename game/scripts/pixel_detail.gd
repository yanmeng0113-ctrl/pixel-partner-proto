extends Control
## Static pixel details use the host's geometry and never intercept a tap.
## Drawn on resize only. No textures, new animation tick or combat RNG.
enum Kind { ROOM, ARENA, PORTRAIT, SHADE, RULE }
var kind: Kind
var ink: Color

static func add_to(host: Control, mode: Kind, tint := Color("ffe2a4")) -> void:
	var layer = new()
	layer.kind = mode
	layer.ink = tint
	layer.mouse_filter = MOUSE_FILTER_IGNORE
	layer.show_behind_parent = mode == Kind.SHADE or mode == Kind.PORTRAIT
	host.add_child(layer)
	layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	layer.resized.connect(layer.queue_redraw)

func _star(pos: Vector2, unit: float) -> void:
	var step := Vector2.ONE * unit
	draw_rect(Rect2(pos - step * Vector2(0.5, 2.5), step * Vector2(1, 5)), ink)
	draw_rect(Rect2(pos - step * Vector2(2.5, 0.5), step * Vector2(5, 1)), ink)
	draw_rect(Rect2(pos - step * 0.5, step), Color("fffbde"))

func _draw() -> void:
	if size.x < 12 or size.y < 10:
		return
	var mid := size * 0.5
	match kind:
		Kind.PORTRAIT:
			var radius := minf(size.x, size.y) * 0.49
			draw_circle(mid, radius, Color("253a56"))
			draw_arc(mid, radius - 2, 0, TAU, 32, Color("557996"), 2.0)
			draw_arc(mid, radius - 7, PI * 1.1, PI * 1.62, 12, Color("ffe1a5"), 3.0)
			_star(mid + Vector2(-0.78, -0.58) * radius, 3.0)
			_star(mid + Vector2(0.82, 0.54) * radius, 2.0)
		Kind.SHADE:
			var foot := Vector2(mid.x, size.y * 0.888)
			for i in 3:
				var span := size.x * (0.69 - 0.14 * i)
				draw_rect(Rect2(foot - Vector2(span * 0.5, 2 + i * 2), Vector2(span, 4 + i * 4)), Color("281d3431"))
		Kind.ARENA, Kind.ROOM:
			# Inlaid corners keep the location art, pet and sky fully visible.
			for i in [1, -1]:
				for j in [1, -1]:
					var corner := Vector2(6 if i == 1 else size.x - 6, 6 if j == 1 else size.y - 6)
					for width in [6, 3]:
						var col := Color("172636b8") if width == 6 else ink
						draw_line(corner, corner + Vector2(24 * i, 0), col, width)
						draw_line(corner, corner + Vector2(0, 24 * j), col, width)
					draw_rect(Rect2(corner + Vector2(6 * i - 2, 6 * j - 2), Vector2(4, 4)), ink)
		Kind.RULE:
			draw_line(Vector2(0, mid.y), Vector2(mid.x - 14, mid.y), ink, 2.0)
			draw_line(Vector2(mid.x + 14, mid.y), Vector2(size.x, mid.y), ink, 2.0)
			_star(mid, 2.0)
