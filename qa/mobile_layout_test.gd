extends SceneTree

# Native geometry gate, not a browser/phone/soft-keyboard acceptance test.
# Every action below is checked against the viewport and clipping ancestors
# before emitting its signal. Offscreen pressed.emit() is never a layout pass.
const SAMPLE_FILE := "sample_cat_tabby_01.jpg"
const CONFIRM_TEXT := "确认无误 · 匹配已有形象"
var main: Control
var case_name := ""

func _initialize() -> void:
	call_deferred("_run")

func _settle() -> void:
	for i in 10:
		await process_frame

func _check(ok: bool, detail: String) -> bool:
	if not ok:
		print("FAIL mobile_layout ", case_name, " ", detail)
	return ok

func _nodes(parent: Node, kind: String) -> Array:
	var found: Array = []
	if not is_instance_valid(parent) or parent.is_queued_for_deletion():
		return found
	if parent.is_class(kind) and (not (parent is CanvasItem) or parent.is_visible_in_tree()):
		found.append(parent)
	for child in parent.get_children():
		found.append_array(_nodes(child, kind))
	return found

func _button(text: String) -> Button:
	for button in _nodes(main, "Button"):
		if button.text == text:
			return button
	return null

func _visible_rect(control: Control) -> Rect2:
	var visible := control.get_global_rect().intersection(root.get_visible_rect())
	var ancestor := control.get_parent()
	while ancestor != null:
		if ancestor is Control and ancestor.clip_contents:
			visible = visible.intersection(ancestor.get_global_rect())
		ancestor = ancestor.get_parent()
	return visible

func _record(control: Control, label: String) -> void:
	var rect := control.get_global_rect()
	var visible := _visible_rect(control)
	var scale_xy := Vector2(root.size) / root.get_visible_rect().size
	print("MOBILE_LAYOUT_RECT ", JSON.stringify({"case": case_name, "control": label, "window": [root.size.x, root.size.y], "viewport": [root.get_visible_rect().size.x, root.get_visible_rect().size.y], "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y], "window_size": [rect.size.x * scale_xy.x, rect.size.y * scale_xy.y], "visible_fraction": visible.get_area() / rect.get_area() if rect.get_area() > 0.0 else 0.0}))

func _fully_visible(control: Control, label: String, touch: bool = false) -> bool:
	if not _check(control != null and control.is_visible_in_tree(), label + " exists and is visible"):
		return false
	_record(control, label)
	var rect := control.get_global_rect()
	if not _check(rect.get_area() > 0.0 and _visible_rect(control).grow(0.5).encloses(rect), label + " is fully inside viewport and clipping ancestors"):
		return false
	if touch:
		var size_px := rect.size * Vector2(root.size) / root.get_visible_rect().size
		if not _check(size_px.x >= 43.5 and size_px.y >= 43.5, label + " has at least 44×44 window-equivalent target"):
			return false
	return true

func _scroll_to(control: Control) -> void:
	var ancestor := control.get_parent()
	while ancestor != null:
		if ancestor is ScrollContainer:
			ancestor.ensure_control_visible(control)
			await _settle()
		ancestor = ancestor.get_parent()

func _press(text: String, touch: bool = false) -> bool:
	var button := _button(text)
	if not _check(button != null and not button.disabled, "enabled button: " + text):
		return false
	await _scroll_to(button)
	if not _fully_visible(button, text, touch):
		return false
	button.pressed.emit()
	await _settle()
	return true

func _resize(window_size: Vector2i) -> void:
	root.size = window_size
	main._on_viewport_size_changed()
	await _settle()

func _open_sample() -> bool:
	if main.current_screen == "home" and not await _press("收服新伙伴"):
		return false
	if not await _press("打开样本库"):
		return false
	for thumbnail in _nodes(main.cap_stage, "TextureButton"):
		if thumbnail.texture_normal != null and thumbnail.texture_normal.resource_path == "res://samples/" + SAMPLE_FILE:
			await _scroll_to(thumbnail)
			if not _fully_visible(thumbnail, "sample thumbnail"):
				return false
			thumbnail.pressed.emit()
			await _settle()
			return _fully_visible(_button(CONFIRM_TEXT), "confirmation action", main._portrait_mode)
	return _check(false, "tabby sample exists")

func _match() -> bool:
	if not await _press(CONFIRM_TEXT, true):
		return false
	var started := Time.get_ticks_msec()
	while _button("收下它") == null and Time.get_ticks_msec() - started < 5000:
		await create_timer(0.05).timeout
	await _settle()
	return _check(_button("收下它") != null, "real matching Tween reaches result")

func _long_attribution() -> bool:
	var credit: Label
	for label in _nodes(main.cap_stage, "Label"):
		if label.text.begins_with("署名："):
			credit = label
			break
	if not _check(credit != null, "sample attribution is retained"):
		return false
	var text := credit.text + "；补充署名用于验证长文本换行与完整滚动展示".repeat(24)
	credit.text = text
	await _settle()
	if not _check(credit.text == text and credit.size.x > 200.0 and credit.max_lines_visible < 0, "long attribution has readable width and no line truncation"):
		return false
	var scale_y := float(root.size.y) / root.get_visible_rect().size.y
	if not _check(credit.get_theme_font_size("font_size") * scale_y >= 13.9, "portrait attribution font is at least 14 window-equivalent px"):
		return false
	if not _fully_visible(_button(CONFIRM_TEXT), "confirmation with long attribution", true):
		return false
	var scroll: ScrollContainer = main.get("cap_scroll")
	var actions: Control = main.get("cap_actions")
	if not _check(scroll != null and actions != null, "body scroll and separate action area exist"):
		return false
	if not _check(scroll.get_global_rect().end.y <= actions.get_global_rect().position.y + 0.5, "scrolling body does not overlap fixed actions"):
		return false
	if not _check(scroll.get_v_scroll_bar().max_value > scroll.get_v_scroll_bar().page, "long attribution creates vertical overflow"):
		return false
	var source := _button("来源")
	if not _check(source != null, "attribution source link is retained"):
		return false
	await _scroll_to(source)
	if not _fully_visible(source, "source link reached by scrolling", true):
		return false
	if not _check(scroll.scroll_vertical > 0 and credit.get_global_rect().end.y <= scroll.get_global_rect().end.y + 0.5, "end of long attribution is reachable by scrolling"):
		return false
	return _fully_visible(_button(CONFIRM_TEXT), "confirmation after body scroll", true)

func _result_layout() -> bool:
	var edits := _nodes(main.cap_stage, "LineEdit")
	if not _check(edits.size() == 1, "one naming field"):
		return false
	edits[0].text = "伙伴长名称用于验证输入不会撑破窄屏".repeat(2)
	await _settle()
	if not _fully_visible(edits[0], "long name input", true) or not _fully_visible(_button("收下它"), "keep action", true) or not _fully_visible(_button("放弃"), "discard action", true):
		return false
	for texture in _nodes(main.cap_stage, "TextureRect"):
		await _scroll_to(texture)
		if not _fully_visible(texture, "result photo or pixel art"):
			return false
	return true

func _dex_layout() -> bool:
	if not await _press("图鉴"):
		return false
	var grids := _nodes(main.screens["dex"], "GridContainer")
	if not _check(not grids.is_empty(), "dex grids exist"):
		return false
	for grid in grids:
		for cell in grid.get_children():
			var rect: Rect2 = cell.get_global_rect()
			if not _check(rect.position.x >= -0.5 and rect.end.x <= root.get_visible_rect().end.x + 0.5, "all dex columns fit viewport width"):
				return false
	var first: GridContainer = grids[0]
	for cell in first.get_children():
		await _scroll_to(cell)
		if not _fully_visible(cell, "dex cell reached by scrolling"):
			return false
	return await _press("← 返回小屋", true)

func _battle_layout() -> bool:
	if not await _press("探索战斗") or not await _press("进入探索"):
		return false
	main.bt_timer.stop()
	for button in [main.bt_aid_btn, main.bt_swap_btn, main.bt_flee_btn, main.bt_pause_btn]:
		if not _fully_visible(button, "battle action " + button.text, true):
			return false
	# Diagnostic terminal states; this suite does not claim to play a full fight.
	main._battle_win()
	await _settle()
	if not await _press("返回探索", true):
		return false
	if not await _press("进入探索"):
		return false
	main.bt_timer.stop()
	main._battle_lose()
	await _settle()
	if not await _press("返回探索", true):
		return false
	return await _press("← 返回小屋")

func _portrait_case(window_size: Vector2i) -> bool:
	case_name = "%dx%d" % [window_size.x, window_size.y]
	root.get_node("State").data = root.get_node("State").default_data()
	main.show_screen("home")
	await _resize(window_size)
	if not await _open_sample() or not await _long_attribution() or not await _match() or not await _result_layout():
		return false
	if not await _press("放弃", true) or not _check(root.get_node("State").pets().is_empty(), "discard adds no pet"):
		return false
	if not await _open_sample() or not await _match() or not await _press("收下它", true):
		return false
	if not _check(main.current_screen == "home" and root.get_node("State").pets().size() == 1, "keep returns home with one pet"):
		return false
	if not await _dex_layout() or not await _battle_layout():
		return false
	print("PASS mobile_layout_portrait_", case_name)
	return true

func _rotation_case() -> bool:
	case_name = "rotation_844x390_to_390x844"
	await _resize(Vector2i(844, 390))
	if not await _press("收服新伙伴") or not await _press("打开样本库"):
		return false
	var grid: GridContainer = _nodes(main.cap_stage, "GridContainer")[0]
	var landscape_columns := grid.columns
	await _resize(Vector2i(390, 844))
	if not _check(grid.columns < landscape_columns and grid.columns == 2, "existing sample grid reflows on rotation"):
		return false
	for thumbnail in grid.get_children():
		var rect: Rect2 = thumbnail.get_global_rect()
		if not _check(rect.position.x >= -0.5 and rect.end.x <= root.get_visible_rect().end.x + 0.5, "rotated sample columns fit width"):
			return false
	var last: Control = grid.get_child(grid.get_child_count() - 1)
	await _scroll_to(last)
	if not _fully_visible(last, "last rotated sample reached by scrolling") or not _fully_visible(_button("← 返回"), "sample footer after rotation", true):
		return false
	if not await _press("← 返回小屋", true) or not await _press("图鉴"):
		return false
	var dex_grid: GridContainer = _nodes(main.screens["dex"], "GridContainer")[0]
	await _resize(Vector2i(844, 390))
	if not _check(dex_grid.columns == 4, "dex reflows to landscape"):
		return false
	await _resize(Vector2i(390, 844))
	if not _check(dex_grid.columns == 2, "same dex grid reflows back to portrait"):
		return false
	for cell in dex_grid.get_children():
		var rect: Rect2 = cell.get_global_rect()
		if not _check(rect.position.x >= -0.5 and rect.end.x <= root.get_visible_rect().end.x + 0.5, "rotated dex columns fit width"):
			return false
	print("PASS mobile_layout_rotation")
	return true

func _run() -> void:
	print("ENGINE=", Engine.get_version_info().string)
	print("USER_DIR=", OS.get_user_data_dir())
	root.get_node("State").data = root.get_node("State").default_data()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _settle()
	var ok := await _portrait_case(Vector2i(360, 640))
	if ok:
		ok = await _portrait_case(Vector2i(390, 844))
	if ok:
		ok = await _rotation_case()
	if ok:
		print("MOBILE_LAYOUT_PASS")
	quit(0 if ok else 1)
