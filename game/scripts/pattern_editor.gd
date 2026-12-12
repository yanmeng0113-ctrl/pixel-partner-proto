extends ColorRect

## One session-local editor. Never write the live pet while sampling or previewing.
const Pattern = preload("res://scripts/photo_pattern.gd")
const Look = preload("res://scripts/appearance.gd")
const EMPTY := Vector2(-1,-1)

var source: Image
var photo: TextureRect
var cutout: TextureRect
var art: TextureRect
var hint: Label
var faces: Button
var choose: Button
var crop := false
var focused := Rect2()
var display: BoxContainer
var first := EMPTY
var second := EMPTY
var aligning := false
var working: Dictionary
var on_apply: Callable

func _picture(tex: Texture2D) -> TextureRect:
	var image := TextureRect.new()
	image.texture = tex
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	image.size_flags_vertical = Control.SIZE_EXPAND_FILL
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return image

func setup(host, pet: Dictionary, tex: Texture2D, base: Texture2D, accept: Callable) -> void:
	working = pet.duplicate(true)
	on_apply = accept
	color = Color("101a2b")
	z_index = 38
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 24
	column.offset_right = -24
	column.offset_top = 22
	column.offset_bottom = -24
	column.add_theme_constant_override("separation", 14)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title: Label = host.reading_label("照片花纹",25,host.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(title)
	choose = host.reading_button("框选主体",0)
	header.add_child(choose)
	choose.pressed.connect(_choose_region)
	hint = host.reading_label("",17,host.MINT)
	column.add_child(hint)
	display = BoxContainer.new()
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	display.add_theme_constant_override("separation",12)
	column.add_child(display)
	photo = _picture(tex)
	photo.size_flags_stretch_ratio = 1.65
	photo.mouse_filter = Control.MOUSE_FILTER_STOP
	photo.mouse_default_cursor_shape = Control.CURSOR_CROSS
	photo.gui_input.connect(_photo_input)
	photo.draw.connect(_markers)
	display.add_child(photo)
	var pair := HBoxContainer.new()
	pair.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pair.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pair.add_theme_constant_override("separation",12)
	display.add_child(pair)
	cutout = _picture(null)
	cutout.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	art = _picture(base)
	for item in [cutout,art]:
		var slot := VBoxContainer.new()
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.add_child(item)
		var caption: Label = host.reading_label("像素照" if item == cutout else "伙伴预览",16,host.SKY)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot.add_child(caption)
		pair.add_child(slot)
	resized.connect(_layout)
	_layout()
	var actions := GridContainer.new()
	actions.columns = 2
	actions.add_theme_constant_override("h_separation",12)
	actions.add_theme_constant_override("v_separation",10)
	column.add_child(actions)
	var clear: Button = host.reading_button("去掉花纹",0)
	if working.species in ["cat","dog","rabbit"]:
		faces = host.reading_button("定位双眼",0)
		actions.add_child(faces)
		faces.pressed.connect(_align)
	else:
		var center: Button = host.reading_button("重新取色",0)
		actions.add_child(center)
		center.pressed.connect(_sample.bind(EMPTY,true))
	actions.add_child(clear)
	clear.pressed.connect(_clear_marks)
	var cancel: Button = host.reading_button("取消",0)
	actions.add_child(cancel)
	cancel.pressed.connect(dismiss)
	var use: Button = host.reading_button("应用花纹" if host.current_screen == "capture" else "保存造型",0)
	host._style_capture_action(use)
	actions.add_child(use)
	use.pressed.connect(_apply)
	for button in actions.get_children():
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	source = tex.get_image()
	if source == null or source.is_empty() or (source.is_compressed() and source.decompress() != OK):
		choose.disabled = true
		hint.text = "照片无法读取，请返回。"
		for button in actions.get_children():
			button.disabled = button != cancel
		return
	_sample(EMPTY,false)

func _layout() -> void:
	display.vertical = size.y > size.x
	photo.queue_redraw()

func _photo_rect() -> Rect2:
	var dims := Vector2(source.get_size())
	var fitted := dims*minf(photo.size.x/dims.x,photo.size.y/dims.y)
	return Rect2((photo.size-fitted)*0.5,fitted)

func _markers() -> void:
	if source == null or source.is_empty():
		return
	var rect := _photo_rect()
	if focused.has_area():
		var frame := Rect2(rect.position+focused.position*rect.size,focused.size*rect.size)
		photo.draw_rect(frame,Color("112235"),false,6.0)
		photo.draw_rect(frame,Color("79ffe0"),false,3.0)
	for point in [first,second]:
		if point == EMPTY:
			continue
		var at: Vector2 = rect.position + point*rect.size
		photo.draw_arc(at,12.0,0,TAU,24,Color("112235"),7.0)
		photo.draw_arc(at,12.0,0,TAU,24,Color("79ffe0"),3.0)

func _photo_input(event: InputEvent) -> void:
	# The project emulates the primary mouse button for touch. Handle only that stream.
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if source == null or source.is_empty():
		return
	var rect := _photo_rect()
	if rect.has_area() and rect.has_point(event.position):
		_select((event.position - rect.position) / rect.size)
		accept_event()

func _select(point: Vector2) -> void:
	if crop:
		if first == EMPTY:
			first = point
			hint.text = "再点另一角，选中伙伴。"
		else:
			var selection := Rect2(first,point-first).abs()
			var area := Rect2i(Rect2(selection.position*Vector2(source.get_size()),selection.size*Vector2(source.get_size())))
			first = EMPTY
			if mini(area.size.x,area.size.y) < 24:
				hint.text = "范围过小，请重新点两个对角。"
			else:
				_stop_align()
				focused = selection
				_sample(EMPTY,true,source.get_region(area))
		photo.queue_redraw()
		return
	if not aligning:
		focused = Rect2()
		_sample(point,true)
		return
	if first == EMPTY:
		first = point
		hint.text = "再点另一只眼睛。"
		photo.queue_redraw()
		return
	var code := Pattern.face_pattern(source,first,point)
	if code == "":
		hint.text = "请重新点两只眼睛。"
		first = EMPTY
	else:
		second = point
		working.appearance["face"] = code
		_stop_align()
		hint.text = "已按双眼位置匹配脸部花纹。"
		Look.apply(art,working)
	photo.queue_redraw()

func _align() -> void:
	crop = false
	choose.text = "框选主体"
	first = EMPTY
	second = EMPTY
	photo.queue_redraw()
	if aligning:
		_stop_align()
		hint.text = "轻点照片中的伙伴，调整取色位置。"
	else:
		aligning = true
		faces.text = "取消定位"
		hint.text = "正脸照片请依次点两只眼睛。"

func _choose_region() -> void:
	var was_cropping := crop
	_stop_align()
	focused = Rect2()
	first = EMPTY
	second = EMPTY
	photo.queue_redraw()
	if was_cropping:
		hint.text = "轻点照片中的伙伴，调整取色位置。"
	else:
		crop = true
		choose.text = "取消框选"
		hint.text = "依次点伙伴的左上角、右下角。"

func _stop_align() -> void:
	crop = false
	choose.text = "框选主体"
	aligning = false
	if faces:
		faces.text = "定位双眼"

func _sample(point: Vector2, explicit: bool, region: Image = null) -> void:
	var result := Pattern.analyze(region if region else source,working.coat,point)
	if result.is_empty():
		hint.text = "未分清主体，轻点伙伴重试。"
		cutout.texture = null
		cutout.get_parent().hide()
	else:
		cutout.get_parent().show()
		cutout.texture = ImageTexture.create_from_image(result.image)
		if explicit or (result.reliable and not working.appearance.has("pattern")):
			working.appearance["pattern"] = result.pattern
		hint.text = "轻点照片中的伙伴，调整取色位置。"
		if not explicit and not result.reliable:
			hint.text = "主体不清，轻点伙伴重新取色。"
	if explicit:
		first = point
		second = EMPTY
		photo.queue_redraw()
	Look.apply(art,working)

func _clear_marks() -> void:
	_stop_align()
	focused = Rect2()
	first = EMPTY
	second = EMPTY
	photo.queue_redraw()
	working.appearance.erase("pattern")
	working.appearance.erase("face")
	Look.apply(art,working)
	hint.text = "已去掉照片花纹。轻点伙伴可重新取色。"

func _apply() -> void:
	if crop:
		hint.text = "请完成框选，或取消框选。"
		return
	if aligning:
		hint.text = "请完成双眼定位，或取消定位。"
		return
	if on_apply.is_valid() and on_apply.call(working.appearance):
		dismiss()
	else:
		hint.text = "保存失败，造型未改动。请重试。"

func dismiss() -> void:
	hide()
	queue_free()
