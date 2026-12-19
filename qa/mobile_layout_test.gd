extends SceneTree

const Look = preload("res://scripts/appearance.gd")

# Native geometry and rendered-scale regression with the production scene, font and textures.
# Run through qa/run_godot_tests.py (isolated user directory); this is not an iPhone/WebGL test.
const CONFIRM_TEXT := "确认无误 · 匹配已有形象"
const SAMPLE_FILE := "sample_cat_tabby_01.jpg"
const LOGICAL_SIZES := [Vector2i(1280, 720), Vector2i(720, 1280), Vector2i(720, 960), Vector2i(540, 960), Vector2i(1280, 600), Vector2i(960, 540)]
const CSS_SIZES := [Vector2i(390, 844), Vector2i(375, 667), Vector2i(430, 932), Vector2i(320, 568), Vector2i(390, 600)]

var main: Control
var failures := 0
var finished := false

func _initialize() -> void:
	call_deferred("_run")

func S() -> Node:
	return root.get_node("State")

func _check(ok: bool, message: String) -> bool:
	if not ok:
		failures += 1
		print("FAIL ", message)
	return ok

func _settle() -> void:
	for frame in range(6):
		await process_frame

func _nodes(parent: Node, type: String) -> Array:
	var result: Array = []
	if not is_instance_valid(parent) or parent.is_queued_for_deletion():
		return result
	if parent.is_class(type) and (not parent is CanvasItem or parent.is_visible_in_tree()):
		result.append(parent)
	for child in parent.get_children():
		result.append_array(_nodes(child, type))
	return result

func _button(parent: Node, text: String) -> Button:
	for candidate in _nodes(parent, "Button"):
		if candidate.text == text:
			return candidate
	return null

func _inside(control: Control, area: Rect2, label: String) -> void:
	if not _check(is_instance_valid(control), label + ": control missing"):
		return
	area = area.intersection(root.get_visible_rect())
	var actual := control.get_global_rect()
	_check(control.is_visible_in_tree() and actual.size.x > 0 and actual.size.y > 0 and area.grow(1.0).encloses(actual), label + ": actual=" + str(actual) + " area=" + str(area))

func _on_screen(control: Control, label: String) -> void:
	_inside(control, root.get_visible_rect(), label)

func _fits_width(control: Control, area: Rect2, label: String) -> void:
	area = area.intersection(root.get_visible_rect())
	var actual := control.get_global_rect()
	_check(actual.position.x >= area.position.x - 1.0 and actual.end.x <= area.end.x + 1.0, label + ": horizontal bounds=" + str(actual) + " area=" + str(area))

func _resize(logical_size: Vector2i) -> void:
	# Disable display scaling only for this test: assertions use actual logical Control bounds,
	# including shorter/narrower canvases than the two production scale presets.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = logical_size
	await _settle()
	_check(root.get_visible_rect().size.is_equal_approx(Vector2(logical_size)) and main.size.is_equal_approx(Vector2(logical_size)), "test viewport must really be " + str(logical_size))

func _open_sample() -> void:
	main.show_screen("capture")
	main._cap_pick_sample({"file": SAMPLE_FILE, "species": "cat", "coat": "tabby"})
	await _settle()

func _capture_state() -> String:
	return JSON.stringify({
		"data": S().data, "species": main.cap_species, "coat": main.cap_coat,
		"corrected": main.cap_manual_corrected, "photo": main.cap_photo_ref,
		"bytes_hash": hash(main.cap_upload_bytes), "session": main.cap_session,
		"match": main.cap_match_session, "upload_token": main.cap_upload_token,
		"recognition": main.cap_recog_seq, "active_recognition": main.cap_recog_active_seq,
	})

func _check_confirm(label: String) -> void:
	_on_screen(_button(main.cap_stage, CONFIRM_TEXT), label + " confirm")
	_on_screen(_button(main.cap_stage, "换一张"), label + " change-photo")
	_fits_width(main.cap_photo_rect, main.cap_stage.get_global_rect(), label + " photo")
	_fits_width(main.cap_summary_label, main.cap_stage.get_global_rect(), label + " species/coat summary")
	_check(not main.cap_sp_opt.is_visible_in_tree(), label + " locked species must be a summary, not a list")
	if main.cap_coat_opt.is_visible_in_tree():
		_fits_width(main.cap_coat_opt, main.cap_stage.get_global_rect(), label + " coat")
	if not main.cap_from_upload:
		_check(not main.cap_coat_opt.is_visible_in_tree() and not main.cap_coat_toggle.is_visible_in_tree(), label + " locked sample must not show editable coat controls")
	_check(main.cap_photo_rect.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED, label + " photo must remain whole, not cropped into a strip")
	_check(main.cap_stage.get_global_rect().position.y >= main.cap_home_back.get_global_rect().end.y, label + " confirmation must start below the back button")
	for action in _nodes(main.cap_stage, "Button"):
		_check(action.text not in ["照片来源", "来源", "许可", "样本致谢"], label + " confirmation must not add external attribution actions")
	for text_label in _nodes(main.cap_stage, "Label"):
		_check(not text_label.text.begins_with("署名："), label + " attribution belongs in the existing credits page")

func _check_existing_credits() -> void:
	var entry := _button(main.screens["home"], "样本致谢")
	if not _check(entry != null, "existing home credits entry remains available"):
		return
	entry.pressed.emit()
	await _settle()
	_check(main.credits_layer.visible, "existing credits entry opens its page")
	var credits: Dictionary = main._load_sample_credits()
	var items: Array = credits.get("items", [])
	_check(items.size() == 31, "credits retain all 31 sample photos")
	var rows := _nodes(main.credits_layer, "Label")
	for item in items:
		var found := false
		for text_label in rows:
			if text_label.text.contains(item["label"]) and text_label.text.contains(item["author"]) and text_label.text.contains(item["license"]):
				var source := _button(text_label.get_parent(), "来源")
				var license_link := _button(text_label.get_parent(), "许可")
				found = source != null and license_link != null and not source.get_signal_connection_list("pressed").is_empty() and not license_link.get_signal_connection_list("pressed").is_empty()
				break
		_check(found, "credits still display full author/license and connected source/license links for " + String(item["file"]))
		_check(main._is_safe_credit_url(item["source"]) and main._is_safe_credit_url(item["license_url"]), "retained attribution URLs remain usable for " + String(item["file"]))
	_check(_button(main.credits_layer, "完整致谢清单") != null, "complete credit document remains accessible")
	_button(main.credits_layer, "关闭").pressed.emit()
	_check(not main.credits_layer.visible, "credits page can close without changing capture")
	print("PASS confirmation_attribution_kept_in_existing_credits")

func _css_scale() -> float:
	var stretch := root.get_stretch_transform().get_scale()
	return minf(stretch.x, stretch.y)

func _css_rect(control: Control) -> Rect2:
	return root.get_stretch_transform() * control.get_global_rect()

func _check_css_button(button: Button, label: String) -> void:
	_on_screen(button, label)
	var actual := _css_rect(button)
	_check(actual.size.y >= 43.9, label + ": touch target CSS height=" + str(actual.size.y))
	_check(button.get_theme_font_size("font_size") * _css_scale() >= 15.9, label + ": readable button font after scaling")
	_check(button.size.x + 1.0 >= button.get_minimum_size().x, label + ": button text must fit without clipping")

func _resize_css(css_size: Vector2i) -> void:
	# Keep the real production canvas_items/expand transform; window pixels stand in for CSS
	# pixels here. This validates the logical-to-display conversion, not a browser or device DPR.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = css_size
	await _settle()
	var rendered := root.get_stretch_transform() * main.get_global_rect()
	_check(rendered.size.is_equal_approx(Vector2(css_size)), "scaled canvas must fill the simulated CSS window " + str(css_size) + ": " + str(rendered))
	_check(_css_scale() < 0.8, "CSS regression must really downscale, not silently use logical bounds")

func _check_scaled_confirmation(label: String) -> void:
	_check_confirm(label)
	_check_css_button(main.cap_confirm_ok, label + " primary")
	_check_css_button(main.cap_confirm_back, label + " change-photo")
	_check_css_button(main.cap_home_back, label + " home")
	var scale := _css_scale()
	_check(main.cap_feat_label.get_theme_font_size("font_size") * scale >= 15.9, label + ": body must render at least 16 CSS px")
	_check(main.cap_summary_label.get_theme_font_size("font_size") * scale >= 19.9, label + ": summary must render at least 20 CSS px")
	for text_label in main.cap_confirm_labels:
		_check(text_label.get_theme_font_size("font_size") * scale >= 13.9, label + ": caption/privacy must render at least 14 CSS px: " + text_label.text.substr(0, 20))
	var actions := _css_rect(main.cap_confirm_actions)
	_check(actions.end.y <= root.size.y - 95.0, label + ": keep CSS space below controls for HTML import entry and iOS safe area")
	if main._portrait_mode:
		var texture: Texture2D = main.cap_photo_rect.texture
		var photo := _css_rect(main.cap_photo_rect)
		var image_scale := minf(photo.size.x / texture.get_width(), photo.size.y / texture.get_height())
		_check(texture.get_height() * image_scale >= 139.0, label + ": full cat photo must not become a short banner")
	print("CSS_CONFIRM ", label, " logical=", root.get_visible_rect().size, " scale=", scale,
		" body_px=", main.cap_feat_label.get_theme_font_size("font_size") * scale,
		" button_px=", _css_rect(main.cap_confirm_ok).size.y, " photo=", _css_rect(main.cap_photo_rect).size)

func _scaled_confirmation_readability() -> void:
	for css_size in CSS_SIZES:
		await _resize_css(css_size)
		main.show_screen("capture")
		await _settle()
		for label in _nodes(main.cap_stage, "Label"):
			_check(label.get_theme_font_size("font_size") * _css_scale() >= 13.9, "source text on " + str(css_size) + ": " + label.text.left(16))
			_fits_width(label, main.cap_stage.get_global_rect(), "capture source")
		for action in _nodes(main.cap_stage, "Button") + [main.cap_home_back]:
			_check(_css_rect(action).size.y >= 43.9, "capture source touch height on " + str(css_size) + ": " + action.text)
		var source_scroll: ScrollContainer = _nodes(main.cap_stage, "ScrollContainer")[0]
		var credits := _button(main.cap_stage, "样本致谢")
		source_scroll.ensure_control_visible(credits)
		await _settle()
		_inside(credits, source_scroll.get_global_rect(), "last source action reachable on " + str(css_size))
		main.show_screen("dex")
		await _settle()
		var smallest := INF
		for label in main.dex_labels:
			smallest = minf(smallest, label.get_theme_font_size("font_size") * _css_scale())
		_check(not main.dex_labels.is_empty() and smallest >= 14.9, "readable dex labels at " + str(css_size))
		_check_css_button(_nodes(main.dex_body, "Button")[0], "dex collection goal")
		_check(_css_rect(main.chrome_top).end.y <= _css_rect(main.screens["dex"]).position.y + 1, "inventory header stays above the page")
		var grid: GridContainer = _nodes(main.dex_body, "GridContainer")[0]
		var first_cell: Label = grid.get_child(0)
		_check(not first_cell.text.contains("未收服") and not first_cell.text.contains("待收服"), "coat cells use the shared status key")
		main.show_screen("petcare")
		await _settle()
		_check(main.care_hero_name.get_theme_color("font_color") != main.care_hero_level.get_theme_color("font_color"), "partner name and progress have distinct text roles")
		_check(main.care_hero_info.get_theme_font_size("font_size") * _css_scale() >= 13.9, "partner identity remains readable at phone scale")
		var feed_button: Button = _nodes(main.care_body, "Button")[0]
		_check(main.care_xp.value == S().active_pet().xp and main.care_xp.max_value == GameData.xp_need(S().active_pet().level), "experience gauge uses current level")
		for food in feed_button.get_parent().get_children():
			_fits_width(food, main.care_scroll.get_global_rect(), "food on " + str(css_size))
		_check(feed_button.get_theme_font_size("font_size") * _css_scale() >= 13.9 and _css_rect(feed_button).size.y >= 43.9, "feeding buttons retain readable text and touch height")
		_check(_css_rect(main.care_scroll).position.y >= _css_rect(main.care_hero).end.y - 1, "partner header leaves room for scrolling actions")
		print("CSS_DEX ", css_size, " body_min_px=", smallest)
		main.show_screen("capture")
		# The exact cat/coat shown in IMG_0663, rather than a synthetic text-only fixture.
		main._cap_pick_sample({"file": "sample_cat_calico_01.jpg", "species": "cat", "coat": "calico"})
		await _settle()
		var before := _capture_state()
		var summary_id: int = main.cap_summary_label.get_instance_id()
		for display_size in [css_size, Vector2i(css_size.y, css_size.x), css_size]:
			await _resize_css(display_size)
			_check_scaled_confirmation(str(display_size))
			_check(main.cap_summary_label.text == "猫 · 三花", "screenshot sample must show the selected species and coat clearly")
			_check(main.cap_summary_label.get_instance_id() == summary_id and _capture_state() == before, "CSS rotation must not recreate controls or change capture state")
		# Only uploads expose coat correction; species stays read-only, including forged signals.
		main.cap_from_upload = true
		main.cap_ai_species = "cat"
		main.cap_ai_coat = "calico"
		main.cap_unverified = false
		main.cap_upload_bytes = FileAccess.get_file_as_bytes("res://samples/sample_cat_calico_01.jpg")
		main._cap_show_confirm()
		await _settle()
		_check_scaled_confirmation("upload " + str(css_size))
		main.cap_confirm_scroll.ensure_control_visible(main.cap_coat_toggle)
		await _settle()
		_inside(main.cap_coat_toggle, main.cap_confirm_scroll.get_global_rect(), "coat edit entry is reachable")
		_check_css_button(main.cap_coat_toggle, "coat edit entry")
		main.cap_coat_toggle.pressed.emit()
		await _settle()
		_check(main.cap_coat_opt.is_visible_in_tree(), "coat correction button opens the existing list")
		_inside(main.cap_coat_opt, main.cap_confirm_scroll.get_global_rect(), "expanded coat options are reachable")
		var item_height: float = main.cap_coat_opt.get_item_rect(0).size.y * _css_scale()
		_check(item_height >= 43.9, "coat option rows must be touch sized in CSS, actual=" + str(item_height))
		for index in main.cap_sp_opt.item_count:
			if String(main.cap_sp_opt.get_item_metadata(index)) == "dog":
				main.cap_sp_opt.item_selected.emit(index)
		_check(main.cap_species == "cat", "visible coat editor must not unlock species")
		for index in main.cap_coat_opt.item_count:
			if String(main.cap_coat_opt.get_item_metadata(index)) == "black":
				main.cap_coat_opt.item_selected.emit(index)
		await _settle()
		_check(main.cap_coat == "black" and main.cap_summary_label.text == "猫 · 纯黑", "coat correction updates the readable summary")
		_check(not main.cap_coat_opt.is_visible_in_tree(), "choosing a coat returns to the concise summary")
		_check_css_button(main.cap_confirm_ok, "corrected upload primary")
	print("PASS scaled_confirmation_readability")

func _check_result(label: String) -> void:
	var edits := _nodes(main.cap_stage, "LineEdit")
	if _check(edits.size() == 1, label + " exactly one name input"):
		_on_screen(edits[0], label + " name")
	_on_screen(_button(main.cap_stage, "收下它"), label + " keep")
	_on_screen(_button(main.cap_stage, "放弃"), label + " abandon")
	for picture in _nodes(main.cap_stage, "TextureRect"):
		_fits_width(picture, main.cap_stage.get_global_rect(), label + " result photo/art")

func _check_care(label: String) -> void:
	main.show_screen("petcare")
	await _settle()
	main.toast("学会了「猛咬」！")
	await _settle()
	_check(not main.toast_panel.get_global_rect().intersects(main.care_back.get_global_rect()), label + " care toast leaves back visible")
	_fits_width(main.toast_panel, root.get_visible_rect(), label + " care toast")
	var scroll: ScrollContainer = main.care_scroll
	for care_label in _nodes(main.care_body, "Label"):
		if care_label.text.begins_with("喂养  ·") and care_label.is_visible_in_tree():
			_check(care_label.get_line_count() == 1, label + " feeding heading stays horizontal")
	_check(scroll.get_global_rect().position.y >= main.care_hero.get_global_rect().end.y, label + " care content must not overlap the fixed header")
	var found := 0
	for button in _nodes(main.care_body, "Button"):
		if button.text.begins_with("学「"):
			found += 1
			_fits_width(button, scroll.get_global_rect(), label + " " + button.text)
			scroll.ensure_control_visible(button)
			await _settle()
			_inside(button, scroll.get_global_rect(), label + " reachable " + button.text)
	_check(found == 5, label + " must check all five learnable skills")
	var first := _button(main.care_body, "学「猛咬」")
	var last := _button(main.care_body, "学「铁壁」")
	if first and last and S().inv("book") > 0:
		var before: Dictionary = S().data.duplicate(true)
		first.pressed.emit()
		await _settle()
		_check(S().data == before, label + " preview does not spend a book")
		var trial: Node = main.skill_ring
		_check(trial != null and not trial.accept.visible, label + " preview requires winning the actual trial")
		_check(main.import_entry_suppressed, label + " no overlapping import button")
		trial.back.pressed.emit()
		last.pressed.emit()
		await _settle()
		trial = main.skill_ring
		_check(trial.sid == "tiebi" and S().data == before, label + " changing preview is free")
		for move in ["guard", "hit", "guard", "burst"]:
			trial.drill.play(move)
		trial._refresh()
		await _settle()
		var confirm := _button(trial, "学会「铁壁」 · 技能书 ×1")
		if _check(confirm != null and confirm.visible, label + " trial offers a separate learn action"):
			_on_screen(confirm, label + " trial settlement")
			var books: int = S().inv("book")
			confirm.pressed.emit()
			_check(not confirm.visible and S().inv("book") == books - 1, label + " commit retires the skill control")
			confirm.pressed.emit()
			_check(S().inv("book") == books - 1, label + " queued skill tap cannot charge a second book")
		trial.back.pressed.emit()
		S().data = before
		main._refresh_petcare()
		await _settle()
		first = _button(main.care_body, "学「猛咬」")
		last = _button(main.care_body, "学「铁壁」")
	if root.size.x <= 720 and first and last:
		_check(last.position.y > first.position.y, label + " skills must wrap on a narrow canvas")

func _check_dex(label: String) -> void:
	main.show_screen("dex")
	await _settle()
	var scroll: ScrollContainer = main.dex_body.get_parent()
	var grids := 0
	for child in main.dex_body.get_children():
		if child is GridContainer:
			grids += 1
			_fits_width(child, scroll.get_global_rect(), label + " dex grid")
			for cell in child.get_children():
				_fits_width(cell, scroll.get_global_rect(), label + " dex cell")
			if root.size.x == 1280:
				_check(child.columns == 4, label + " desktop retains four dex columns")
			if root.size.x <= 720:
				_check(child.columns <= 2, label + " narrow dex uses at most two columns")
	_check(grids > 0, label + " dex must contain grids")

func _check_battle(label: String) -> void:
	main._start_battle("park")
	main.bt_timer.stop()
	await _settle()
	_fits_width(main.bt_journal, root.get_visible_rect(), label + " battle report fits")
	_check(main.bt_pet_tex.flip_h and not main.bt_enemy_tex.flip_h, label + " both combatants face inward")
	main._battle_toggle_pause()
	_check(main.bt_status.text.contains("已暂停"), label + " pause visible in header")
	main._battle_toggle_pause()
	main.bt_timer.stop()
	_check(main.bt_status.text.contains("自动战斗"), label + " resume visible in header")
	var target := {"hp": 12, "shield": 8}
	_check(main._deal_damage(target, 6) == 0 and target == {"hp": 12, "shield": 2}, label + " shield absorbs a hit")
	_check(main._deal_damage(target, 5) == 3 and target == {"hp": 9, "shield": 0}, label + " shield carries over to follow-up hits")
	_check(main._deal_damage(target, 20) == 9 and target.hp == 0, label + " damage capped at remaining HP")
	main._battle_aid()
	_check(main.bt_aid_btn.disabled and main.battle.aid_cd == 0, label + " full-health solo aid costs no cooldown")
	main.battle.me.hp -= 1
	main._battle_sync_ui()
	_check(not main.bt_aid_btn.disabled, label + " injured solo pet can be healed")
	main._battle_aid()
	var feedback: Tween = main.feedback._motion
	feedback.custom_step(0.7)
	_check(main.battle.me.hp == main.battle.me.max_hp and main.battle.aid_cd == 4 and main.bt_log.text.contains("回复 1 点生命"), label + " solo aid reports actual heal")
	for button in [main.bt_aid_btn, main.bt_swap_btn, main.bt_flee_btn, main.bt_pause_btn]:
		_on_screen(button, label + " active battle " + button.text)
	_fits_width(main.bt_pet_tex.get_parent(), root.get_visible_rect(), label + " player row")
	_fits_width(main.bt_enemy_tex.get_parent(), root.get_visible_rect(), label + " enemy row")
	var prior_rating := int(S().data.get("wild_rating", 0))
	main._battle_lose()
	await _settle()
	_check(S().data.wild_rating == maxi(-42, prior_rating - 3), label + " defeat updates matchmaking once")
	_on_screen(main.bt_end_btn, label + " battle ended return")
	_check(String(main.battle["result_text"]).contains("\n安慰经验 +4"), label + " loss reward on its own line")
	_check(main.bt_status.text.contains("战败") and not main.bt_aid_btn.visible, label + " result replaces combat controls")
	for button in [main.bt_aid_btn, main.bt_swap_btn, main.bt_flee_btn, main.bt_pause_btn]:
		_check(not button.is_visible_in_tree() and button.disabled, label + " ended battle cannot trigger " + button.text)
	main.bt_end_btn.pressed.emit()
	_check(main.current_screen == "explore", label + " battle return action remains connected")

func _check_battle_save_boundary() -> void:
	main._start_battle("park")
	main.bt_timer.stop()
	var before: Dictionary = S().data.duplicate(true)
	DirAccess.make_dir_absolute(S().SAVE_TMP_PATH)
	main._battle_win()
	_check(main.bt_end_btn.text == "重试保存" and S().data == before, "all battle rewards roll back on failed save")
	_check(main.bt_status.text.contains("保存失败") and not main.bt_status.text.contains("胜利"), "failed save cannot claim victory")
	var result := String(main.battle["result_text"])
	_check(result.contains("经验 +") and result.contains("亲密度 +3") and not result.contains("掉落：无"), "compact, explicit battle rewards")
	_check(not result.contains("掉落") or result.contains("\n掉落"), "drops occupy their own line")
	var rolled: Dictionary = main.battle["settlement"].duplicate(true)
	_check(rolled.wild_rating == int(before.get("wild_rating", 0)) + 2, "match rating is staged with the reward")
	DirAccess.remove_absolute(S().SAVE_TMP_PATH)
	main.bt_end_btn.pressed.emit()
	_check(S().data == rolled and S().data["commission"].get("won", false), "retry commits same reward and daily victory")
	_check(main.bt_status.text.contains("胜利") and main.bt_log.get_theme_color("font_color") == main.INK, "reward heading leaves log readable")
	main.bt_review.pressed.emit()
	_check(main.bt_review.text == "返回战果" and main.bt_history.visible, "open battle report after a victory")
	main.bt_review.pressed.emit()
	_check(main.bt_log.text == main.battle.result_text and not main.bt_history.visible, "return to compact rewards")
	var exit_label: String = main.bt_end_btn.text
	main._battle_win()
	_check(S().data == rolled and main.bt_end_btn.text == exit_label, "completed battle cannot reward twice")
	main.bt_end_btn.pressed.emit()
	main._start_battle("park")
	main._on_import_web_file_text(JSON.stringify(S().export_bundle()))
	_check(main.current_screen == "home" and main.bt_timer.is_stopped() and main.battle.is_empty(), "import stops previous battle")
	before = S().data.duplicate(true)
	main._battle_round()
	_check(S().data == before, "late battle tick cannot mutate imported progress")

func _rotation_preserves_confirmation() -> void:
	await _resize(Vector2i(1280, 720))
	await _open_sample()
	# Simulate the already successful recognition boundary only; no external upload/request.
	main.cap_from_upload = true
	main.cap_ai_species = "cat"
	main.cap_ai_coat = "tabby"
	main.cap_unverified = false
	main.cap_upload_bytes = FileAccess.get_file_as_bytes("res://samples/" + SAMPLE_FILE)
	main.cap_recog_features = ["橘色毛发", "尖耳朵", "长胡须", "猫🐾"]
	main._cap_show_confirm()
	await _settle()
	var details := String(main.cap_feat_label.text)
	_check(details.contains("橘色毛发") and details.contains("尖耳朵") and details.contains("长胡须"), "real recognition features remain readable in the shipped font")
	_check(not details.contains("🐾"), "no missing glyphs in recognized features")
	_check(main.cap_recog_features[1] == "尖耳朵", "display fallback must leave recognition data unchanged")
	var choice: ItemList = main.cap_coat_opt
	for index in choice.item_count:
		if String(choice.get_item_metadata(index)) == "black":
			choice.item_selected.emit(index)
	var before := _capture_state()
	var list_id := choice.get_instance_id()
	var confirm := _button(main.cap_stage, CONFIRM_TEXT)
	var button_id := confirm.get_instance_id()
	for logical_size in [Vector2i(720, 1280), Vector2i(1280, 720), Vector2i(720, 960)]:
		await _resize(logical_size)
		_check_confirm("rotate " + str(logical_size))
		_check(main.cap_coat_opt.get_instance_id() == list_id and _button(main.cap_stage, CONFIRM_TEXT).get_instance_id() == button_id, "rotation must keep original controls and signal connections")
		_check(main.cap_photo_rect.get_parent().vertical == (logical_size.y > logical_size.x), "confirmation row must reflow for current orientation")
		_check(main.cap_species == "cat" and main.cap_coat == "black" and main.cap_manual_corrected, "rotation preserves manually corrected coat")
		_check(_capture_state() == before and main.cap_http == null and main.cap_match_tween == null, "rotation must not change save/session/recognition or start matching")
		var chosen: PackedInt32Array = main.cap_coat_opt.get_selected_items()
		_check(chosen.size() == 1 and String(main.cap_coat_opt.get_item_metadata(chosen[0])) == "black", "rotation preserves visible coat selection")
	print("PASS rotation_preserves_confirmation_state")

func _rotation_preserves_result() -> void:
	await _resize(Vector2i(1280, 720))
	await _open_sample()
	main._cap_show_result()
	await _settle()
	var edit: LineEdit = _nodes(main.cap_stage, "LineEdit")[0]
	edit.text = "保留名字"
	var toggle := _button(main.cap_stage, "调整造型")
	toggle.pressed.emit()
	var eye := _button(main.cap_stage, "眼睛 · 原色")
	eye.pressed.emit()
	var sprite: TextureRect = main.cap_result_images.get_child(1)
	_check(eye.text == "眼睛 · 蓝色" and sprite.material is ShaderMaterial, "capture preview changes without adopting")
	var edit_id := edit.get_instance_id()
	var before := _capture_state()
	for logical_size in [Vector2i(720, 1280), Vector2i(1280, 720)]:
		await _resize(logical_size)
		_check_result("rotate result " + str(logical_size))
		_check(is_instance_valid(edit) and edit.get_instance_id() == edit_id and edit.text == "保留名字", "rotation preserves in-progress name editing")
		_check(_capture_state() == before, "rotation must not allocate another pet or alter result state")
		_check(eye.text == "眼睛 · 蓝色" and sprite.material != null, "rotation preserves edited appearance")
		_fits_width(eye, main.cap_result_scroll.get_global_rect(), "appearance controls")
	_button(main.cap_stage, "恢复原样").pressed.emit()
	_check(sprite.material == null, "reset returns to the original sprite")
	_button(main.cap_stage, "照片花纹").pressed.emit()
	await _settle()
	var editor: Node = main.pattern_editor
	_check(main.import_entry_suppressed and editor.z_index > main.cap_home_back.z_index, "photo editor covers navigation")
	for viewport_size in [Vector2i(720,1280), Vector2i(1280,720)]:
		await _resize(viewport_size)
		_on_screen(_button(editor, "应用花纹"), "apply markings")
		_on_screen(_button(editor, "定位双眼"), "align face")
		_on_screen(editor.photo, "photo picker")
	_button(editor, "定位双眼").pressed.emit()
	editor._select(Vector2(0.4,0.47))
	editor._select(Vector2(0.6,0.5))
	_check(editor.working.appearance.has("face") and sprite.material == null, "alignment edits only a preview")
	_button(editor, "取消").pressed.emit()
	await _settle()
	_check(not main.import_entry_suppressed and sprite.material == null, "cancel restores import and draft")
	_button(main.cap_stage, "照片花纹").pressed.emit()
	await _settle()
	_button(main.pattern_editor, "定位双眼").pressed.emit()
	main.pattern_editor._select(Vector2(0.4,0.47))
	main.pattern_editor._select(Vector2(0.6,0.5))
	_button(main.pattern_editor, "应用花纹").pressed.emit()
	await _settle()
	_check(sprite.material != null and sprite.material.get_shader_parameter("mapped_face"), "face map reaches the capture sprite")
	_check(_capture_state() == before and edit.text == "保留名字", "appearance editor preserves capture state")
	print("PASS rotation_preserves_result_state")

func _check_commission_samples() -> void:
	var before: Dictionary = S().data.duplicate(true)
	var entries: Array = main.sample_entries
	var definitions: Array = preload("res://scripts/gamedata.gd").COMMISSIONS
	for idx in definitions.size():
		var goal := {"idx": idx, "done": false}
		var sample: Dictionary = main._commission_sample(goal)
		if not _check(not sample.is_empty() and S()._matches_commission(sample, goal), "matching unowned sample for commission %d" % idx):
			continue
		main.sample_entries = [sample]
		S().data["pets"][0]["photo"] = "res://samples/" + String(sample["file"])
		_check(main._commission_sample(goal).is_empty(), "do not recommend a used legacy sample")
		S().data["pets"][0]["photo"] = ""
		S().data["pets"][0]["photo_hash"] = "sample|" + String(sample["file"])
		_check(main._commission_sample(goal).is_empty(), "do not recommend a used sample hash")
		S().data["pets"][0]["photo_hash"] = ""
		goal.done = true
		_check(main._commission_sample(goal).is_empty(), "no sample shortcut after completion")
		main.sample_entries = entries
	_check(S().data == before, "recommendations do not grant rewards or change the pet")

func _check_resource_bar() -> void:
	var keys := ["meat", "grass", "mix", "book", "evo_mat", "partners"]
	var icons := ["ic-01", "ic-02", "ic-03", "ic-04", "ic-05", "nav-03"]
	var names := ["肉系食材", "草系食材", "杂系食材", "技能书", "进化材料", "伙伴"]
	if not _check(main.resource_buttons.size() == 6, "six resource counters"):
		return
	var original: Dictionary = S().data["inventory"].duplicate(true)
	var inventory: Dictionary = S().data["inventory"]
	for i in 5:
		inventory[keys[i]] = [0, 1, 20, 999, 10425][i]
	S().state_changed.emit()
	var expected := ["0", "1", "20", "999", "999+", str(S().pets().size())]
	for i in 6:
		var counter: Button = main.resource_buttons[i]
		_check(counter.name == keys[i] and counter.text == expected[i], "resource quantity " + keys[i])
		_check(counter.icon is AtlasTexture and counter.icon.atlas.resource_path.ends_with("/" + icons[i] + ".png"), "resource artwork " + keys[i])
		var exact: int = S().pets().size() if i == 5 else inventory[keys[i]]
		counter.pressed.emit()
		_check(main.resource_tip.visible and main.resource_tip.text == "%s  ×  %d" % [names[i], exact], "resource tap shows full name and exact amount")
	for i in 5:
		inventory[keys[i]] = 10000
	S().state_changed.emit()
	for viewport in [Vector2i(320, 568), Vector2i(390, 688), Vector2i(430, 932), Vector2i(568, 320), Vector2i(844, 390)]:
		await _resize_css(viewport)
		_on_screen(main.chrome_top, "resource header " + str(viewport))
		var last := _css_rect(main.chrome_title).end.x
		for counter in main.resource_buttons:
			var rect := _css_rect(counter)
			_check(rect.position.x >= last - 0.5 and rect.end.x <= viewport.x + 0.5, "counters clear title and neighbours")
			_check(rect.size.y >= 43.9 and rect.size.x >= 29.9, "resource touch area " + str(viewport))
			_check(counter.size.x + 1.0 >= counter.get_minimum_size().x, "resource amount fits without clipping")
			counter.pressed.emit()
			_on_screen(main.resource_tip, "resource details " + str(viewport))
			_check(_css_rect(main.resource_tip).position.x >= _css_rect(main.chrome_title).end.x - 1.0, "tip stays clear of back controls")
			last = rect.end.x
	S().data["inventory"] = original
	S().state_changed.emit()
	_check(not main.resource_tip.visible, "resource details dismiss when values change")
	_check(main.resource_buttons[4].tooltip_text.ends_with(str(S().inv("evo_mat"))), "inventory restores on state change")
	print("PASS resource_icons_and_exact_amounts")

func _check_feedback(label: String, action: Control) -> void:
	var notice: Label = main.toast_label
	_on_screen(main.toast_panel, label + " feedback")
	_check(main.toast_panel.modulate.a > 0.0 and notice.get_theme_font_size("font_size") * _css_scale() >= 13.9, label + " readable feedback")
	_check(notice.get_line_count() == notice.get_visible_line_count(), label + " full message")
	_check(not main.toast_panel.get_global_rect().intersects(main.chrome_top.get_global_rect()), label + " leaves inventory clear")
	_check(not main.toast_panel.get_global_rect().intersects(action.get_global_rect()), label + " leaves action clear")

func _check_phone_feedback() -> void:
	for viewport in [Vector2i(320, 568), Vector2i(384, 687), Vector2i(568, 320)]:
		await _resize_css(viewport)
		S().data = S().default_data()
		main.show_screen("home")
		main.show_screen("explore")
		main._start_battle("park")
		await _settle()
		_check_feedback("first encounter " + str(viewport), main.cap_home_back)
		# A first capture can also complete today's commission. Keep the reward,
		# evolution cost and claim hint visible even with a 16-character name.
		main._cap_pick_sample(main._commission_sample(S().ensure_commission()))
		main._cap_show_result()
		main.cap_result_name_edit.text = "小白".repeat(8)
		main.cap_keep_btn.pressed.emit()
		await _settle()
		_check(main.current_screen == "home" and main.toast_label.text.contains("×20") and main.toast_label.text.contains("领奖"), "first capture and commission")
		_check_feedback("join " + str(viewport), main.home_light)
		for page in ["explore", "commission", "dex", "petcare"]:
			main.show_screen(page)
			main.toast("伙伴回来时受了轻伤，照料后立即恢复。")
			await _settle()
			var back := _button(main.screens[page], "← 返回小屋")
			_check_feedback(page + str(viewport), back)
			back.pressed.emit()
			_check(main.current_screen == "home", page + " back remains connected")
	print("CHECKED phone feedback and navigation")

func _check_first_win_summary() -> void:
	main._start_battle("park")
	main.bt_timer.stop()
	main._battle_win()
	# Use the observed first-win text independent of the random roll and level.
	main.battle.result_text = "路遇 · 金鱼 · 红白花  ✓ 图鉴\n猫·橘色  ·  经验 +20  ·  亲密度 +3\n升到 Lv2！\n掉落  ·  杂系食材×1\n解锁 5 个专属位  ·  郊野田野开放"
	main._battle_sync_ui()
	var saved: Dictionary = S().data.duplicate(true)
	for viewport in [Vector2i(320, 568), Vector2i(568, 320), Vector2i(844, 390), Vector2i(384, 687)]:
		await _resize_css(viewport)
		var visible: Rect2 = main.bt_content_scroll.get_global_rect().intersection(main.bt_log_scroll.get_global_rect())
		_inside(main.bt_log, visible, "all five first-win lines " + str(viewport))
		_inside(main.bt_medal, visible, "visitor remains visible " + str(viewport))
		_on_screen(main.bt_review, "review " + str(viewport))
		_on_screen(main.bt_end_btn, "return " + str(viewport))
		main.bt_review.pressed.emit()
		await _settle()
		_check(main.bt_history.visible and main.bt_history.get_global_rect().end.y <= main.bt_log.get_global_rect().position.y, "review still stacks battle history")
		main.bt_review.pressed.emit()
		await _settle()
		_inside(main.bt_log, visible, "return to full result " + str(viewport))
	_check(S().data == saved, "reading the result never changes rewards")
	main.bt_end_btn.pressed.emit()
	print("CHECKED first win, visitor, review and rotation")

func _check_gallery_and_home() -> void:
	for viewport in [Vector2i(320, 568), Vector2i(390, 780), Vector2i(430, 932)]:
		await _resize_css(viewport)
		main.show_screen("home")
		await _settle()
		_check(main.home_shortcuts.columns == 2, "two home shortcuts per row")
		_check_css_button(main.home_light, "cottage light")
		_check(not main.home_light.get_global_rect().intersects(main.home_pet_tex.get_global_rect()), "light switch clear of partner")
		_check(main.chrome_mark.texture != null and main.chrome_mark.size.x * _css_scale() >= 30, "camera mark fits phone header")
		for action in main.home_buttons:
			_fits_width(action, main.home_scroll.get_global_rect(), "home " + action.text)
			_check(_css_rect(action).size.y >= 43.9 and action.icon != null, "touch and icon " + action.text)
		main.show_screen("capture")
		main._cap_show_samples()
		await _settle()
		var grid: GridContainer = main.cap_samples_grid
		_check(grid.columns == 2 and grid.get_child_count() == 31, "all samples in mobile gallery")
		_fits_width(grid, grid.get_parent().get_global_rect(), "sample gallery")
		var back := _button(main.cap_stage, "← 返回")
		_on_screen(back, "sample gallery back")
		_check(grid.get_parent().get_global_rect().end.y <= back.get_global_rect().position.y, "sticky footer clears last photo")
		await _resize_css(Vector2i(960, 540))
		_check(grid.columns == 5, "same gallery reflows on rotation")
		_fits_width(grid, grid.get_parent().get_global_rect(), "landscape gallery")
	for viewport in [Vector2i(568, 320), Vector2i(820, 390)]:
		await _resize_css(viewport)
		main.show_screen("home")
		await _settle()
		_fits_width(main.chrome_top, root.get_visible_rect(), "phone landscape header")
		_check(_css_rect(main.home_scroll).end.y <= viewport.y - 60, "landscape clears web import button")
		for action in main.home_buttons:
			_fits_width(action, main.home_scroll.get_global_rect(), "phone landscape " + action.text)
			_check(_css_rect(action).size.y >= 43.9 and action.get_theme_font_size("font_size") * _css_scale() >= 13.9, "phone landscape action size")
	print("PASS home_gallery_touch_and_rotation")

func _check_appearance() -> void:
	var details := Look.infer(["琥珀色眼睛", "白胸白爪", "鼻梁有白色斑纹"], "cat", "orange", "deep")
	_check(details == {"eye": "gold", "socks": "white", "bib": "white", "blaze": "white", "tone": "deep"}, "photo details supplement the coat")
	_check(Look.infer(["蓝灰短毛", "无白爪", "疑似白胸", "蓝眼睛", "绿眼睛"], "cat", "blue", "deep").is_empty(), "uncertain, conflicting or unrelated colours are ignored")
	_check(Look.infer(["白色爪子", "蓝色眼睛"], "frog", "green", "") == {"eye": "blue"}, "mammal markings never transfer to other species")
	_check(Look.clean({"eye": 42, "tone": [], "unexpected": "data"}, "dog").is_empty(), "ignore unsupported appearance values")
	var image := Image.create_empty(60, 60, false, Image.FORMAT_RGB8)
	image.fill(Color("ae6737"))
	_check(Look.Pattern.analyze(image,"orange").is_empty(), "whole-frame warm background is ambiguous")
	image.fill(Color("405ba8"))
	image.fill_rect(Rect2i(12, 12, 36, 36), Color("864516"))
	_check(Look.Pattern.tone(Look.Pattern.analyze(image,"orange")) == "deep", "dark ginger subject")
	image.fill_rect(Rect2i(12, 12, 36, 36), Color("f5b860"))
	_check(Look.Pattern.tone(Look.Pattern.analyze(image,"orange")) == "light", "light ginger subject")
	print("PASS appearance_suggestions")

func _check_soundscape() -> void:
	main.show_screen("home")
	await _settle()
	var stored: Dictionary = S().data.duplicate(true)
	var seed_before: int = main.rng.state
	var sound = main.sound
	var pet = main.life
	main._set_home_light(false)
	_check(sound.sky("room") == 2, "daylight leaves")
	main._set_home_light(true)
	_check(sound.sky("room") == 3, "moonlight fireflies")
	pet.elapsed = 9
	pet._update_pose()
	_check(pet.asleep and pet.pose.get_shader_parameter("lids") == 1, "night sleep")
	pet.greet()
	_check(not pet.asleep and pet.pose.get_shader_parameter("lids") == 2, "greeting wakes a sleeping pet")
	for i in range(1, 7):
		sound.change("weather")
		_check(sound.weather == i % 6, "weather cycles without losing automatic mode")
		if i < 6:
			_check(sound.sky("BG-03") == i and sound.sky("room") == i, "manual weather follows scenes")
	for key in ["music", "nature", "effects"]:
		sound.change(key)
		_check(not sound.enabled[key], "mute " + key)
		sound.change(key)
	for key in ["porch", "moon", "trail", "rain", "garden", "crickets", "tap", "hello", "win", "heal", "feed", "shield", "dodge", "bite", "hit"]:
		var clip: AudioStream = sound._clip(key)
		_check(clip != null and clip.get_length() > 0.1, "packaged audio " + key)
		_check(clip.loop == (key in ["porch", "moon", "trail", "rain", "garden", "crickets"]), "loop policy " + key)
	_check(stored == S().data and seed_before == main.rng.state, "soundscape preserves progress and RNG")
	main._set_home_light(false)
	main.show_screen("explore")
	_check(not pet.is_processing(), "hidden cottage stops updating")
	main.show_screen("home")
	_check(pet.is_processing(), "return resumes companion")
	print("PASS soundscape_and_pet_pose")

func _check_evolution_art() -> void:
	await _resize(Vector2i(720, 1280))
	var artwork := {}
	var samples := {}
	for entry in main.sample_entries:
		samples["%s:%s" % [entry.species, entry.coat]] = true
	for species in GameData.COATS:
		for coat in GameData.COATS[species]:
			var key := "%s:%s" % [species, coat.slug]
			var candidate := {"species": species, "coat": coat.slug, "stage": 1}
			_check(samples.has(key), "licensed sample for " + key)
			_check(main.pet_has_stage2_art(candidate), "evolution art for " + key)
			for stage in [1, 2]:
				candidate.stage = stage
				var tex: Texture2D = main.pet_texture(candidate)
				_check(tex.get_size() == Vector2(256, 256), "normalized canvas for " + key)
				_check(not artwork.has(tex.resource_path), "unique sprite for " + key)
				var pack := tex.resource_path.get_file().get_basename()
				if _check(Look.ANCHORS.has(pack), "eye anchors for " + pack):
					var anchors: Vector4 = Look.ANCHORS[pack][0]
					var image := tex.get_image()
					_check(image.get_pixel(int(anchors.x), int(anchors.y)).a > 0.9 and image.get_pixel(int(anchors.z), int(anchors.w)).a > 0.9, "both eyes inside " + pack)
				artwork[tex.resource_path] = true
	_check(artwork.size() == 62 and samples.size() == 31, "complete sprite and sample library")
	for coat in ["black", "orange"]:
		var pet: Dictionary = S()._default_pet_template("qa_evolve")
		pet["species"] = "cat"
		pet["coat"] = coat
		pet["guide_evo"] = true
		S().data = S().default_data()
		S().data["pets"] = [pet]
		S().data["active_pet"] = pet["id"]
		S().data["inventory"]["evo_mat"] = 20
		main.show_screen("home")
		await _settle()
		main._set_home_light(false)
		_check(main.home_scene.texture.resource_path.ends_with("BG-05.webp"), "home has a sunlit rug for dark coats")
		var stored: Dictionary = S().data.duplicate(true)
		main.home_light.pressed.emit()
		_check(main.home_scene.texture.resource_path.ends_with("BG-06.webp") and main.home_light.text == "切至日光", "moonlit room and daylight action")
		main.home_light.pressed.emit()
		_check(main.home_light.text == "切至月光" and S().data == stored, "changing light preserves progress")
		_check(main.home_scene.get_global_rect().encloses(main.home_pet_tex.get_global_rect()), "home sprite fits room")
		main.show_screen("petcare")
		await _settle()
		var plate: Panel = main.care_hero_tex.get_node_or_null("ContrastPlate")
		_check(plate != null and plate.visible == (coat == "black"), "dark card contrast follows selected coat")
		_button(main.care_body, "调整造型").pressed.emit()
		_button(main.care_body, "眼睛 · 原色").pressed.emit()
		_check(S().data == stored and main.care_hero_tex.material != null, "preview cannot modify a saved pet")
		_button(main.care_body, "取消调整").pressed.emit()
		_check(S().data == stored and main.care_hero_tex.material == null, "cancel restores original art")
		_button(main.care_body, "调整造型").pressed.emit()
		_button(main.care_body, "眼睛 · 原色").pressed.emit()
		_button(main.care_body, "保存造型").pressed.emit()
		_check(S().active_pet().appearance == {"eye": "blue"}, "edited appearance saved")
		main._evolve()
		await _settle()
		var images := _nodes(main.care_body, "TextureRect")
		_check(images.size() == 2 and images[0].texture != images[1].texture, "distinct evolution art for " + coat)
		_check(images[0].material != null and images[1].material != null and S().active_pet().appearance == {"eye": "blue"}, "both stages show the same personalisation")
		var arrow: Label = images[0].get_parent().get_child(1)
		var advance := arrow.get_theme_font("font").get_string_size("→", HORIZONTAL_ALIGNMENT_LEFT, -1, arrow.get_theme_font_size("font_size")).x
		_check(arrow.text == "→" and arrow.size.x >= advance - 1.0, "evolution arrow has full glyph width")
		_check(arrow.get_global_rect().end.x <= images[1].get_global_rect().position.x, "arrow stays clear of second sprite")
		for picture in images:
			_fits_width(picture, main.care_scroll.get_global_rect(), "evolution art " + coat)
		var lines := PackedStringArray()
		for item in _nodes(main.care_body, "Label"):
			lines.append(item.text)
		var copy := "\n".join(lines)
		_check(copy.contains("战力") and copy.contains("HP") and copy.count("→") >= 2, "evolution shows old and new stats")
		_check(not copy.contains("暂用一段形象") and copy.count("已进阶") == 1, "art and talent captions match actual state")

func _key(key: Key, shift := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.shift_pressed = shift
		event.pressed = down
		root.push_input(event)
		await process_frame

func _modal_keys() -> void:
	var opener := _button(main.screens.home, "设置 / 存档")
	if not _check(opener != null, "settings opener visible"):
		return
	var before: Dictionary = S().data.duplicate(true)
	var night: bool = main.home_night
	opener.grab_focus()
	await _key(KEY_ENTER)
	await _settle()
	if not _check(main.settings_layer != null and main.settings_layer.visible and not main.credits_layer, "settings opens independently"):
		return
	var first := root.gui_get_focus_owner()
	_check(first != null and main.settings_layer.is_ancestor_of(first), "settings takes keyboard focus")
	for reverse in [false, true]:
		for step in 15:
			await _key(KEY_TAB, reverse)
			var focused := root.gui_get_focus_owner()
			_check(focused != null and main.settings_layer.is_ancestor_of(focused), "Tab stays inside settings")
	var reset := _button(main.settings_layer, "重置存档（保留上传照片）")
	reset.grab_focus()
	await _key(KEY_ENTER)
	await _settle()
	if not _check(is_instance_valid(main.reset_layer), "reset opens"):
		return
	var cancel := _button(main.reset_layer, "取消")
	var confirm := _button(main.reset_layer, "确认重置")
	_check(root.gui_get_focus_owner() == cancel, "reset defaults to cancel")
	for direction in [KEY_TAB, KEY_RIGHT, KEY_LEFT]:
		await _key(direction)
		_check(root.gui_get_focus_owner() == confirm, "navigate to confirmation")
		await _key(direction)
		_check(root.gui_get_focus_owner() == cancel, "reset focus wraps")
	await _key(KEY_TAB, true)
	_check(root.gui_get_focus_owner() == confirm, "reverse reset focus wraps")
	main.home_light.grab_focus()
	await _key(KEY_ENTER)
	_check(root.gui_get_focus_owner() == cancel and main.home_night == night, "background activation blocked even after stray focus")
	await _key(KEY_ESCAPE)
	_check(main.reset_layer == null and main.settings_layer.visible and root.gui_get_focus_owner() == reset, "Escape restores reset opener")
	await _key(KEY_ESCAPE)
	_check(not main.settings_layer.visible and root.gui_get_focus_owner() == opener, "second Escape restores settings opener")
	_check(main.current_screen == "home" and S().data == before, "navigation never changes save or underlying page")
	print("CHECKED nested keyboard dialogs, forward/reverse/arrow wrapping, stray focus and Escape restoration")

func _run() -> void:
	create_timer(40.0).timeout.connect(func() -> void:
		if not finished:
			print("FAIL mobile layout watchdog timeout")
			quit(1))
	S().data = S().default_data()
	var pet: Dictionary = S()._default_pet_template("layout_pet")
	pet["species"] = "cat"
	pet["coat"] = "black"
	pet["name"] = "布局测试伙伴"
	S().data["pets"] = [pet]
	S().data["active_pet"] = "layout_pet"
	var scene := load("res://main.tscn") as PackedScene
	main = scene.instantiate()
	root.add_child(main)
	await _settle()
	_check(main.screens.keys() == ["home"], "only the cottage is built on startup")
	_check(main.settings_layer == null and main.credits_layer == null and main.bt_timer == null, "no inactive panels or battle timer before first use")
	_check(main.sample_entries.size() == 31, "sample index is ready before opening capture")
	_check_commission_samples()
	_check_appearance()
	main.show_screen("commission")
	await _settle()
	_check(main.screens.size() == 2 and not main.screens.has("capture"), "opening commissions first does not construct capture")
	var first: Control = main.screens["commission"]
	main.show_screen("home")
	main.show_screen("commission")
	_check(main.screens["commission"] == first, "second visit reuses the same page")
	main.show_screen("home")
	await _modal_keys()
	main.show_screen("explore")
	_check(main.bt_timer == null, "exploration does not prepare combat until needed")
	main.show_screen("home")
	await _settle()
	pet["variant"] = true
	pet["unverified"] = true
	main._refresh_home()
	_check(main.home_pet_info.text.count("邂逅") == 1 and main.home_pet_info.text.contains("未验证"), "home shows rarity once while preserving the verification label")
	_check(main.pet_display_name(pet).contains("变异"), "collection names retain rarity without a separate badge")
	pet["variant"] = false
	pet["unverified"] = false
	main._refresh_home()
	_check(main.theme != null and main.theme.default_font != null and main.theme.default_font.resource_path == "res://NotoSansSC-Subset.woff2", "geometry must use the production Chinese font")
	var supported: String = main.theme.default_font.get_supported_chars()
	for character in "已匹配特征调整造型恢复原样收起取消保存造型已保存收下后保留照片与造型。也可在伙伴养成中调整。眼睛鼻梁白纹黑纹胸爪蓝色绿色金色棕色原色变亮加深冷色":
		_check(supported.contains(character), "appearance has a glyph for " + character)
	for character in "背景音乐音效环境声天气自动晴天落叶萤火虫小雨飘雪视听设置开关设置保存失败仅本次生效":
		_check(supported.contains(character), "soundscape glyph " + character)
	for character in "动态效果轻量完整正在核对存档前往郊野田野查看路遇图鉴":
		_check(supported.contains(character), "motion and continue glyph " + character)
	for character in main.UPLOAD_NOTICE:
		if character.unicode_at(0) >= 0x3000:
			_check(supported.contains(character), "upload notice has a glyph for " + character)
	main._show_settings()
	for viewport_size in [Vector2i(375,667), Vector2i(1366,610), Vector2i(1280,720), Vector2i(375,667)]:
		root.size = viewport_size
		await _settle()
		var title: Label = main.settings_scroll.get_child(0).get_child(0)
		var close_rect: Rect2 = main.settings_close.get_global_rect()
		var title_rect: Rect2 = title.get_global_rect()
		_check(title.text == "视听设置" and title_rect.position.y >= close_rect.end.y + 4, "settings first section clears close " + str(viewport_size) + ": " + str([close_rect, title_rect]))
		_inside(title, main.settings_scroll.get_global_rect(), "settings whole first heading visible " + str(viewport_size))
		print("SETTINGS_GEOMETRY ", viewport_size, " close=", close_rect, " first_heading=", title_rect)
		_check(not main.settings_close.get_global_rect().intersects(main.chrome_title.get_global_rect()), "settings close clears brand " + str(viewport_size))
		_check(_button(main.settings_scroll, "导入存档包") != null, "settings import accessible " + str(viewport_size))
	main._hide_settings()
	await _check_existing_credits()
	_check_battle_save_boundary()
	for logical_size in LOGICAL_SIZES:
		await _resize(logical_size)
		var label := str(logical_size)
		await _open_sample()
		_check_confirm(label)
		main._cap_show_result()
		await _settle()
		_check_result(label)
		await _check_care(label)
		await _check_dex(label)
		await _check_battle(label)
		print("CHECKED logical viewport ", logical_size)
	await _rotation_preserves_confirmation()
	await _rotation_preserves_result()
	await _scaled_confirmation_readability()
	await _check_resource_bar()
	await _check_gallery_and_home()
	await _check_soundscape()
	await _check_evolution_art()
	await _check_phone_feedback()
	await _check_first_win_summary()
	# Injected key presses unlock real streams in the headless mixer. Stop
	# them through the production blur path and let pending mixes drain.
	main.sound._suspend(true)
	_check(not main.sound.music.playing and not main.sound.nature.playing, "background audio stops on blur")
	for voice in main.sound.voices:
		_check(not voice.playing, "effects stop on blur")
	await create_timer(0.25).timeout
	finished = true
	main.queue_free()
	await _settle()
	if failures == 0:
		print("MOBILE_LAYOUT_PASS")
		quit(0)
	else:
		print("MOBILE_LAYOUT_FAIL count=", failures)
		quit(1)
