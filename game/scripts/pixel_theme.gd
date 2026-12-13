extends RefCounted

# 四种交互状态共用像素边线与底部厚度，按下时文字下沉，布局尺寸不变。
static func rank_color(tier: String) -> Color:
	# Grade letters stay visible for players who cannot distinguish the hues.
	return {"D": Color("d1e1f5"), "C": Color("87e6ca"), "B": Color("9ed6ff"),
		"A": Color("d9bcff"), "S": Color("ffdb83")}.get(tier, Color.WHITE)

static func frame(fill: Color, rim: Color, depth := 4) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = rim
	box.set_corner_radius_all(9)
	box.corner_detail = 1
	box.anti_aliasing = false
	box.set_border_width_all(2)
	box.border_width_bottom = depth
	box.shadow_color = Color("0914228a")
	box.shadow_offset = Vector2(0, 3)
	box.shadow_size = 2
	return box

static func button(b: Button, fill := Color("244363"), edge := Color("6c9bb9")) -> void:
	var normal := frame(fill, edge, 5)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 3
	normal.content_margin_bottom = 6
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = fill.lightened(0.085)
	hover.border_color = edge.lightened(0.21)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = fill.darkened(0.22)
	pressed.border_color = edge.lightened(0.25)
	pressed.shadow_size = 0
	pressed.border_width_bottom = 2
	pressed.content_margin_top = 6
	pressed.content_margin_bottom = 3
	var muted := normal.duplicate() as StyleBoxFlat
	muted.bg_color = Color("233044")
	muted.border_color = Color("4f6279")
	muted.shadow_size = 0
	var focus := frame(Color.TRANSPARENT, Color("ffda87"), 2)
	focus.shadow_size = 0
	focus.draw_center = false
	focus.expand_margin_left = 2
	focus.expand_margin_right = 2
	focus.expand_margin_top = 2
	focus.expand_margin_bottom = 2
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", muted)
	b.add_theme_stylebox_override("focus", focus)
	b.add_theme_color_override("font_color", Color("f5faff"))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color("afc0d1"))

static func icon(button_node: Button, texture: Texture2D, width := 32) -> void:
	button_node.icon = texture
	button_node.expand_icon = true
	button_node.add_theme_constant_override("icon_max_width", width)
	button_node.add_theme_constant_override("h_separation", 8)
	button_node.add_theme_color_override("icon_hover_color", Color.WHITE)
	button_node.add_theme_color_override("icon_pressed_color", Color.WHITE)

static func gauge(bar: ProgressBar) -> void:
	var track := frame(Color("0d192a"), Color("4b6177"), 2)
	track.shadow_size = 0
	track.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", track)

static func trim(panel: PanelContainer, fill: Color, edge: Color, x: float, y: float) -> void:
	var box := frame(fill, edge, 3)
	box.content_margin_left = x
	box.content_margin_right = x
	box.content_margin_top = y
	box.content_margin_bottom = y
	panel.add_theme_stylebox_override("panel", box)
