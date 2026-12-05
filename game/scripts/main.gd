extends Control

## 《像素拍档》主界面与全部流程（单场景，代码构建 UI）
## deploy-stamp: 2026-12-05-cf-b64fix
## 核心循环：遇见→拍照收服→匹配已有形象→喂养培养升级→学技能→打怪探索→二段进化＋生境委托

const PET_DIR := "res://assets/pets/"
const PE_DIR := "res://assets/pe/"
const BG_DIR := "res://assets/bg/"
const ICON_DIR := "res://assets/icons/"

var screens: Dictionary = {}
var current_screen: String = ""
var top_info: Label
var toast_label: Label
var toast_panel: PanelContainer
var toast_tween: Tween
var _last_save_error: String = ""
var guide_tip: Label
var cap_ai_species: String = ""
var cap_ai_coat: String = ""
var cap_manual_corrected: bool = false
var cap_photo_hash: String = ""
var rng := RandomNumberGenerator.new()

const UPLOAD_NOTICE := "上传前请注意：照片会发到公开演示识别接口（Cloudflare Workers），再由 Workers AI（Llama 3.2 视觉）识别物种与花色。本 Worker 自身不落盘保存照片，但会把图像交给 Workers AI；模型服务商如何保留与处理以 Cloudflare 官方条款为准。Origin 白名单只拦浏览器跨站，不是访问凭证，请勿上传敏感照片。确认后按花色匹配已有像素形象，相遇照片会压缩后只留在你当前浏览器的本地游戏档案里。请不要上传含可辨人脸或他人肖像的照片。"

# 收服流程临时态
var cap_photo_tex: Texture2D = null
var cap_photo_ref: String = ""        # res://samples/xxx.jpg 或 user://uploads/xxx.jpg
var cap_species: String = ""
var cap_coat: String = ""
var cap_from_upload: bool = false
var cap_upload_bytes: PackedByteArray = PackedByteArray()
var cap_recog_features: Array = []
var cap_recog_label: String = ""
var cap_recog_confidence: float = -1.0
var cap_http: HTTPRequest = null
var cap_unverified: bool = false
var cap_recog_seq: int = 0
var cap_recog_active_seq: int = 0
var cap_recog_digest: String = ""
var cap_retry_ready: bool = false
var cap_session: int = 0
var cap_match_session: int = 0
var cap_upload_token: int = 0
var cap_match_tween: Tween = null
var cap_finalize_busy: bool = false
var cap_keep_btn: Button = null
var credits_layer: Control = null
var settings_layer: Control = null
var bt_swap_layer: Control = null
var _export_cb: JavaScriptObject = null
var _import_cb: JavaScriptObject = null

const RECOG_URL_DEFAULT := "https://pixel-partner-recognize.yanmeng0113.workers.dev/recognize"

# 战斗态（见 battle 段）
var battle: Dictionary = {}

func _ready() -> void:
	rng.randomize()
	# 显式挂载中文字体主题（不依赖项目设置默认字体是否生效）
	var font_res: Font = load("res://NotoSansSC-Subset.otf")
	if font_res != null:
		var th := Theme.new()
		th.default_font = font_res
		th.default_font_size = 20
		theme = th
	_build_chrome()
	_build_home()
	_build_capture()
	_build_petcare()
	_build_explore()
	_build_battle()
	_build_dex()
	_build_commission()
	_build_credits()
	move_child(toast_panel, get_child_count() - 1)  # 提示条置顶，不被各屏背景盖住
	State.state_changed.connect(_refresh_top)
	State.state_changed.connect(_on_state_changed_save_check)
	_refresh_top()
	show_screen("home")
	if State.load_warning != "":
		toast(State.load_warning, 6.0)
	elif State.pets().is_empty():
		toast("欢迎来到《像素拍档》！先去「收服新伙伴」，把现实里的小家伙变成像素拍档吧。", 6.0)
	_build_settings()
	_request_persistent_storage()
	_publish_qa_hook()
	if not get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.connect(_on_viewport_size_changed)
	_on_viewport_size_changed()

# ================= 基础 UI 工具 =================
func _build_chrome() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.11, 0.16)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	chrome_top = HBoxContainer.new()
	chrome_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	chrome_top.add_theme_constant_override("separation", 12)
	chrome_top.offset_left = 16
	chrome_top.offset_top = 10
	chrome_top.offset_right = -16
	add_child(chrome_top)
	chrome_title = Label.new()
	chrome_title.text = "像素拍档"
	chrome_title.add_theme_font_size_override("font_size", 30)
	chrome_title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	chrome_top.add_child(chrome_title)
	chrome_sub = Label.new()
	chrome_sub.text = "现实相遇 · 像素相伴"
	chrome_sub.add_theme_font_size_override("font_size", 15)
	chrome_sub.add_theme_color_override("font_color", Color(0.75, 0.8, 0.9))
	chrome_top.add_child(chrome_sub)
	top_info = Label.new()
	top_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_info.add_theme_font_size_override("font_size", 16)
	top_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chrome_top.add_child(top_info)

	toast_panel = PanelContainer.new()
	toast_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	toast_panel.offset_left = 16
	toast_panel.offset_right = -16
	# 顶栏约到 y=50，各屏返回钮在全局约 y=64～104；下移到顶栏与返回钮之下，避免挡住
	toast_panel.offset_top = 112
	toast_panel.grow_vertical = Control.GROW_DIRECTION_END
	toast_panel.custom_minimum_size = Vector2(0, 44)
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.z_index = 40
	toast_panel.clip_contents = true
	var toast_sb := StyleBoxFlat.new()
	toast_sb.bg_color = Color(0.08, 0.1, 0.16, 0.94)
	toast_sb.border_color = Color(1.0, 0.85, 0.4, 0.85)
	toast_sb.set_border_width_all(2)
	toast_sb.set_corner_radius_all(8)
	toast_sb.content_margin_left = 16
	toast_sb.content_margin_right = 16
	toast_sb.content_margin_top = 8
	toast_sb.content_margin_bottom = 8
	toast_panel.add_theme_stylebox_override("panel", toast_sb)
	toast_label = Label.new()
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_label.add_theme_font_size_override("font_size", 19)
	toast_label.add_theme_color_override("font_color", Color(1, 0.95, 0.6))
	toast_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toast_label.max_lines_visible = 3
	toast_panel.add_child(toast_label)
	toast_panel.modulate.a = 0.0
	add_child(toast_panel)

func toast(msg: String, dur: float = 3.2) -> void:
	toast_label.text = msg
	var w := maxf(size.x - 32.0, 200.0)
	toast_panel.custom_minimum_size = Vector2(w, 44)
	toast_label.custom_minimum_size = Vector2(maxf(w - 40.0, 160.0), 0)
	if toast_tween and is_instance_valid(toast_tween):
		toast_tween.kill()
	toast_tween = create_tween()
	toast_panel.modulate.a = 1.0
	toast_tween.tween_interval(dur)
	toast_tween.tween_property(toast_panel, "modulate:a", 0.0, 0.6)


func _on_state_changed_save_check() -> void:
	if State.save_error != "" and State.save_error != _last_save_error:
		_last_save_error = State.save_error
		toast(State.save_error, 4.5)
	elif State.save_error == "":
		_last_save_error = ""

func _refresh_top() -> void:
	if top_info == null:
		return
	top_info.text = "食材 肉%d 草%d 杂%d ｜ 技能书 %d ｜ 进化材料 %d ｜ 伙伴 %d" % [
		State.inv("meat"), State.inv("grass"), State.inv("mix"),
		State.inv("book"), State.inv("evo_mat"), State.pets().size()]

func show_screen(name: String) -> void:
	var prev := current_screen
	for k in screens.keys():
		screens[k].visible = (k == name)
	current_screen = name
	if prev == "capture" and name != "capture":
		# 离开收服屏：作废整次收服会话（选图/识别/匹配动画）
		_cap_abort_session(false)
	match name:
		"home": _refresh_home()
		"petcare": _refresh_petcare()
		"dex": _refresh_dex()
		"commission": _refresh_commission()
		"capture": _refresh_capture()
	_publish_qa_hook()

func make_screen() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_top = 56
	c.visible = false
	add_child(c)
	return c

func btn(text: String, min_w: int = 0) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 20)
	b.custom_minimum_size.y = 48
	if min_w > 0:
		b.custom_minimum_size.x = maxi(min_w, 120)
	else:
		b.custom_minimum_size.x = 96
	return b

func lbl(text: String, size: int = 18, color: Color = Color(0.92, 0.94, 0.98)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _placeholder_tex(path_hint: String, col: Color = Color(0.35, 0.4, 0.55)) -> Texture2D:
	push_warning("纹理加载失败: %s" % path_hint)
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(col)
	# 画一条对角提示线
	for i in 64:
		img.set_pixel(i, i, Color(0.9, 0.85, 0.4, 1))
	return ImageTexture.create_from_image(img)

func _load_user_image(path: String) -> Texture2D:
	if not FileAccess.file_exists(path):
		return _placeholder_tex(path)
	var img := Image.new()
	var err := img.load(path)
	if err != OK:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return _placeholder_tex(path)
		var buf := f.get_buffer(f.get_length())
		f.close()
		if img.load_jpg_from_buffer(buf) != OK and img.load_png_from_buffer(buf) != OK and img.load_webp_from_buffer(buf) != OK:
			return _placeholder_tex(path)
	return ImageTexture.create_from_image(img)

func load_tex(path: String) -> Texture2D:
	if path == "" or not ResourceLoader.exists(path):
		return _placeholder_tex(path)
	var tex = load(path)
	if tex == null or not (tex is Texture2D):
		return _placeholder_tex(path)
	return tex

func bg_image(parent: Control, code: String) -> TextureRect:
	var tr := TextureRect.new()
	# 背景已压成 jpg
	tr.texture = load_tex(BG_DIR + code + ".webp")
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.modulate = Color(0.55, 0.55, 0.6, 1)
	parent.add_child(tr)
	parent.set_anchors_preset(Control.PRESET_FULL_RECT)
	return tr

func pet_has_stage2_art(pet: Dictionary) -> bool:
	return GameData.stage2_pack(String(pet.get("species","")), String(pet.get("coat",""))) != ""

func pet_texture(pet: Dictionary) -> Texture2D:
	var coat := GameData.coat_info(pet["species"], pet["coat"])
	if int(pet["stage"]) >= 2:
		var pe := GameData.stage2_pack(pet["species"], pet["coat"])
		if pe != "":
			return load_tex(PE_DIR + pe + ".png")
		# 无独立二段原画：回退一段图（调用方应提示「成熟形原画制作中」）
	return load_tex(PET_DIR + String(coat["pack"]) + ".png")

func icon_tex(code: String) -> Texture2D:
	return load_tex(ICON_DIR + code.to_lower() + ".png")

func panel_box(parent: Control, pos: Vector2, size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = pos
	p.size = size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.16, 0.23, 0.92)
	sb.border_color = Color(0.45, 0.52, 0.68)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p

func pet_display_name(pet: Dictionary) -> String:
	var sp: Dictionary = GameData.SPECIES[pet["species"]]
	var s: String = pet["name"]
	if bool(pet.get("variant", false)):
		s += "（变异·S级邂逅）"
	if bool(pet.get("unverified", false)):
		s += "（未验证）"
	return s

func tier_badge(pet: Dictionary) -> String:
	if bool(pet.get("variant", false)):
		return "S 级邂逅 · 变异个体"
	var sp: Dictionary = GameData.SPECIES[pet["species"]]
	return String(sp["tier"]) + " 级物种"

# ================= 主页 · 宠物小屋 =================
var home_pet_tex: TextureRect
var home_pet_info: Label
var home_pet_row: HBoxContainer
var home_commission_tip: Label
var home_float_tween: Tween
var home_root_v: VBoxContainer
var home_mid: BoxContainer
var home_stage_panel: PanelContainer
var home_side: VBoxContainer
var home_buttons: Array = []
var chrome_top: HBoxContainer
var chrome_title: Label
var chrome_sub: Label
var _portrait_mode: bool = false
var cap_choice_row: BoxContainer

func _build_home() -> void:
	var s := make_screen()
	screens["home"] = s
	bg_image(s, "BG-04")
	home_root_v = VBoxContainer.new()
	home_root_v.set_anchors_preset(Control.PRESET_FULL_RECT)
	home_root_v.offset_left = 24
	home_root_v.offset_right = -24
	home_root_v.offset_top = 8
	home_root_v.offset_bottom = -16
	home_root_v.add_theme_constant_override("separation", 10)
	s.add_child(home_root_v)

	home_commission_tip = lbl("", 16, Color(1.0, 0.9, 0.55))
	home_root_v.add_child(home_commission_tip)

	home_mid = BoxContainer.new()
	home_mid.vertical = false
	home_mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	home_mid.add_theme_constant_override("separation", 16)
	home_root_v.add_child(home_mid)

	home_stage_panel = panel_box(home_mid, Vector2.ZERO, Vector2(560, 420))
	home_stage_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_stage_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var stage_v := VBoxContainer.new()
	home_stage_panel.add_child(stage_v)
	var stage_title := lbl("宠物小屋", 20, Color(1.0, 0.85, 0.4))
	stage_v.add_child(stage_title)
	home_pet_tex = TextureRect.new()
	home_pet_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	home_pet_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	home_pet_tex.custom_minimum_size = Vector2(480, 330)
	home_pet_tex.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage_v.add_child(home_pet_tex)
	home_pet_info = lbl("", 17)
	stage_v.add_child(home_pet_info)

	home_side = VBoxContainer.new()
	home_side.custom_minimum_size.x = 300
	home_side.add_theme_constant_override("separation", 10)
	home_mid.add_child(home_side)
	home_buttons.clear()
	var b1 := btn("收服新伙伴", 280)
	b1.pressed.connect(func() -> void: show_screen("capture"))
	home_side.add_child(b1)
	home_buttons.append(b1)
	var b2 := btn("探索战斗", 280)
	b2.pressed.connect(func() -> void: show_screen("explore"))
	home_side.add_child(b2)
	home_buttons.append(b2)
	var b3 := btn("养成（喂养/技能/进化）", 280)
	b3.pressed.connect(func() -> void: show_screen("petcare"))
	home_side.add_child(b3)
	home_buttons.append(b3)
	var b4 := btn("图鉴", 280)
	b4.pressed.connect(func() -> void: show_screen("dex"))
	home_side.add_child(b4)
	home_buttons.append(b4)
	var b5 := btn("生境委托", 280)
	b5.pressed.connect(func() -> void: show_screen("commission"))
	home_side.add_child(b5)
	home_buttons.append(b5)
	home_side.add_child(lbl("出战伙伴（点击切换）：", 16, Color(0.75, 0.8, 0.9)))
	var pet_scroll := ScrollContainer.new()
	pet_scroll.custom_minimum_size = Vector2(280, 56)
	pet_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	pet_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	home_side.add_child(pet_scroll)
	home_pet_row = HBoxContainer.new()
	home_pet_row.add_theme_constant_override("separation", 6)
	pet_scroll.add_child(home_pet_row)
	guide_tip = lbl("", 16, Color(1.0, 0.85, 0.55))
	guide_tip.visible = false
	home_side.add_child(guide_tip)
	var credits_b := btn("样本致谢", 160)
	credits_b.pressed.connect(_show_credits)
	home_side.add_child(credits_b)
	home_buttons.append(credits_b)
	var settings_b := btn("设置 / 存档", 160)
	settings_b.pressed.connect(_show_settings)
	home_side.add_child(settings_b)
	home_buttons.append(settings_b)

func _on_viewport_size_changed() -> void:
	var win := get_window()
	if win == null:
		return
	var sz := win.size
	if sz.x <= 0 or sz.y <= 0:
		sz = get_viewport().get_visible_rect().size
	var portrait := sz.y > sz.x
	# Portrait uses a taller base so touch targets stay usable after scale.
	if portrait:
		win.content_scale_size = Vector2i(720, 1280)
	else:
		win.content_scale_size = Vector2i(1280, 720)
	_apply_responsive_layout(portrait)


func _apply_responsive_layout(portrait: bool) -> void:
	_portrait_mode = portrait
	if chrome_title:
		chrome_title.add_theme_font_size_override("font_size", 24 if portrait else 30)
	if chrome_sub:
		chrome_sub.visible = not portrait
	if top_info:
		top_info.add_theme_font_size_override("font_size", 14 if portrait else 16)
		top_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if portrait else HORIZONTAL_ALIGNMENT_RIGHT
	if home_mid:
		home_mid.vertical = portrait
		home_mid.add_theme_constant_override("separation", 12 if portrait else 16)
	if home_stage_panel:
		home_stage_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		home_stage_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if portrait:
			home_stage_panel.custom_minimum_size = Vector2(0, 280)
		else:
			home_stage_panel.custom_minimum_size = Vector2(560, 420)
	if home_pet_tex:
		home_pet_tex.custom_minimum_size = Vector2(300, 220) if portrait else Vector2(480, 330)
	if home_side:
		home_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		home_side.custom_minimum_size.x = 0 if portrait else 300
	for b in home_buttons:
		if b == null or not is_instance_valid(b):
			continue
		if portrait:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size.x = 0
			b.custom_minimum_size.y = 52
		else:
			b.size_flags_horizontal = Control.SIZE_FILL
			if b.text in ["样本致谢", "设置 / 存档"]:
				b.custom_minimum_size.x = 160
			else:
				b.custom_minimum_size.x = 280
			b.custom_minimum_size.y = 48
	if cap_choice_row and is_instance_valid(cap_choice_row):
		cap_choice_row.vertical = portrait
		cap_choice_row.add_theme_constant_override("separation", 12 if portrait else 16)
	_apply_capture_layout()
	_apply_battle_layout()
	_apply_dex_layout()
	if toast_panel:
		toast_panel.offset_top = 96 if portrait else 112


func _style_mobile_controls(parent: Node) -> void:
	# Portrait scales 720 logical units to a 360 px window. Keep body text at
	# least 14 px and interactive rows at least 44 px at that reference size.
	if parent is Control and (parent is Label or parent is Button or parent is LineEdit or parent is ItemList):
		if not parent.has_meta("layout_base_font"):
			parent.set_meta("layout_base_font", parent.get_theme_font_size("font_size"))
			parent.set_meta("layout_base_height", parent.custom_minimum_size.y)
		if not parent.has_meta("layout_portrait") or bool(parent.get_meta("layout_portrait")) != _portrait_mode:
			var base_font := int(parent.get_meta("layout_base_font"))
			var font_size := maxi(28, int(round(base_font * 1.35))) if _portrait_mode else base_font
			parent.add_theme_font_size_override("font_size", font_size)
			if parent is Button or parent is LineEdit:
				var base_height := float(parent.get_meta("layout_base_height"))
				parent.custom_minimum_size.y = maxf(88.0, base_height) if _portrait_mode else base_height
			parent.set_meta("layout_portrait", _portrait_mode)
	for child in parent.get_children():
		if not child.is_queued_for_deletion():
			_style_mobile_controls(child)


func _refresh_home() -> void:
	if home_pet_tex == null:
		return
	var pet := State.active_pet()
	# 委托提示
	var c := State.ensure_commission()
	var cdef: Dictionary = GameData.COMMISSIONS[int(c["idx"])]
	if bool(c.get("done", false)) and not bool(c.get("claimed", false)):
		home_commission_tip.text = "今日生境委托已完成，去「生境委托」领取奖励（进化材料 +2）！"
	elif not bool(c.get("done", false)):
		home_commission_tip.text = "今日生境委托：" + String(cdef["text"])
	else:
		var next_idx: int = int(c.get("next_idx", State.commission_idx_for_date(State.tomorrow_str())))
		home_commission_tip.text = "今日生境委托已领取。明日约定：" + String(GameData.COMMISSIONS[next_idx]["text"])
	if guide_tip:
		var gp := State.active_pet()
		if not gp.is_empty() and bool(gp.get("guide_evo", false)) and int(gp.get("stage", 1)) < 2:
			guide_tip.visible = true
			guide_tip.text = "新手任务：去「养成」完成首宠引导进化（将扣除 20 进化材料）。"
		else:
			guide_tip.visible = false
	# 伙伴切换行
	for ch in home_pet_row.get_children():
		ch.queue_free()
	for p in State.pets():
		var b := btn(String(p["name"]), 0)
		if p["id"] == pet.get("id", ""):
			b.text = "▶" + String(p["name"])
		b.pressed.connect(func(pid := String(p["id"])) -> void:
			State.set_active(pid)
			_refresh_home())
		home_pet_row.add_child(b)
	_stop_home_float()
	if pet.is_empty():
		home_pet_tex.texture = null
		home_pet_info.text = "还没有伙伴。去收服第一只像素拍档吧！"
		return
	home_pet_tex.texture = pet_texture(pet)
	var st := GameData.stats_of(pet)
	var bs := GameData.bond_stage_of(int(pet["bond"]))
	home_pet_info.text = "%s · Lv%d %s · %s\n战力 %.0f ｜ 亲密度 %s（%d）｜ 形态 %s" % [
		pet_display_name(pet), int(pet["level"]), GameData.SPECIES[pet["species"]]["name"],
		tier_badge(pet), float(st["power"]), GameData.BOND_STAGES[bs], int(pet["bond"]),
		"二段·成熟形" if int(pet["stage"]) >= 2 else "一段·本真形"]
	# 待机浮动（程序位移表现，GDD 第六章口径）；刷新前已停掉旧 Tween，避免叠加
	home_pet_tex.position.y = 0
	home_float_tween = create_tween().set_loops()
	home_float_tween.tween_property(home_pet_tex, "position:y", -8.0, 1.1).set_trans(Tween.TRANS_SINE)
	home_float_tween.tween_property(home_pet_tex, "position:y", 0.0, 1.1).set_trans(Tween.TRANS_SINE)

func _stop_home_float() -> void:
	if home_float_tween != null:
		home_float_tween.kill()
		home_float_tween = null
	if home_pet_tex != null:
		home_pet_tex.position.y = 0

# ================= 收服 =================
var cap_stage: VBoxContainer
var cap_scroll: ScrollContainer
var cap_body: VBoxContainer
var cap_actions: VBoxContainer
var cap_content_row: BoxContainer
var cap_result_row: BoxContainer
var cap_sample_grid: GridContainer
var sample_entries: Array = []

func _build_capture() -> void:
	var s := make_screen()
	screens["capture"] = s
	bg_image(s, "BG-01")
	var back := btn("← 返回小屋", 150)
	back.position = Vector2(20, 8)
	back.pressed.connect(func() -> void: show_screen("home"))
	s.add_child(back)
	cap_stage = VBoxContainer.new()
	cap_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	cap_stage.offset_left = 60
	cap_stage.offset_right = -60
	cap_stage.offset_top = 60
	cap_stage.offset_bottom = -24
	cap_stage.add_theme_constant_override("separation", 12)
	s.add_child(cap_stage)
	cap_scroll = ScrollContainer.new()
	cap_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cap_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cap_stage.add_child(cap_scroll)
	cap_body = VBoxContainer.new()
	cap_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_body.add_theme_constant_override("separation", 12)
	cap_scroll.add_child(cap_body)
	cap_body.resized.connect(_cap_update_grid_columns)
	cap_actions = VBoxContainer.new()
	cap_actions.add_theme_constant_override("separation", 12)
	cap_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_stage.add_child(cap_actions)
	_load_sample_index()


func _apply_capture_layout() -> void:
	if cap_stage == null:
		return
	cap_stage.offset_left = 24 if _portrait_mode else 60
	cap_stage.offset_right = -24 if _portrait_mode else -60
	cap_stage.offset_top = 112 if _portrait_mode else 60
	cap_actions.visible = cap_actions.get_child_count() > 0
	if cap_choice_row and is_instance_valid(cap_choice_row):
		cap_choice_row.vertical = _portrait_mode
	if cap_content_row and is_instance_valid(cap_content_row):
		cap_content_row.vertical = _portrait_mode
	if cap_photo_rect and is_instance_valid(cap_photo_rect):
		cap_photo_rect.custom_minimum_size = Vector2(0, 260) if _portrait_mode else Vector2(430, 340)
		cap_photo_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _portrait_mode else Control.SIZE_FILL
	if cap_result_row and is_instance_valid(cap_result_row):
		cap_result_row.vertical = _portrait_mode
		for child in cap_result_row.get_children():
			child.custom_minimum_size = Vector2(0, 235) if _portrait_mode else Vector2(340, 235)
			child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_mobile_controls(screens["capture"])
	call_deferred("_cap_update_grid_columns")


func _cap_update_grid_columns() -> void:
	if cap_sample_grid == null or not is_instance_valid(cap_sample_grid):
		return
	# Children have no fixed width, so the old grid cannot force its scroll
	# viewport wider during a rotation. Height still reserves usable thumbnails.
	var width := maxf(cap_scroll.size.x - cap_scroll.get_v_scroll_bar().get_combined_minimum_size().x, 1.0)
	var preferred := 280.0 if _portrait_mode else 210.0
	cap_sample_grid.columns = clampi(int(floor((width + 10.0) / (preferred + 10.0))), 1, 5)
	for child in cap_sample_grid.get_children():
		child.custom_minimum_size = Vector2(0, 180 if _portrait_mode else 150)


func _cap_action_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_actions.add_child(row)
	return row

func _load_sample_index() -> void:
	sample_entries.clear()
	var path := "res://samples/index.json"
	if not FileAccess.file_exists(path):
		push_warning("样本索引缺失: %s" % path)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_ARRAY:
		push_warning("样本索引解析失败: %s" % path)
		toast("样本库清单读取失败，请稍后重试。", 3.5)
		return
	sample_entries = parsed

func _refresh_capture() -> void:
	_cap_show_source_choice()

func _cap_clear() -> void:
	for container in [cap_body, cap_actions]:
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()
	cap_choice_row = null
	cap_content_row = null
	cap_result_row = null
	cap_sample_grid = null
	cap_photo_rect = null
	cap_scroll.scroll_vertical = 0
	# Builders add their controls synchronously after clearing. Style and size
	# the completed tree once, including recognition/retry pages.
	call_deferred("_apply_capture_layout")

func _cap_abort_session(reset_ui: bool = true) -> void:
	# 统一作废：临时照片、识别 HTTP、匹配动画、上传回调
	cap_session += 1
	cap_match_session += 1
	cap_upload_token += 1
	cap_recog_active_seq = -1
	cap_retry_ready = false
	cap_finalize_busy = false
	cap_keep_btn = null
	if cap_match_tween and is_instance_valid(cap_match_tween):
		cap_match_tween.kill()
	cap_match_tween = null
	if cap_http:
		cap_http.cancel_request()
		cap_http.queue_free()
		cap_http = null
	_web_clear_upload_cb()
	cap_upload_bytes = PackedByteArray()
	cap_photo_tex = null
	cap_photo_ref = ""
	cap_from_upload = false
	cap_unverified = false
	cap_photo_hash = ""
	cap_recog_features = []
	cap_recog_label = ""
	cap_recog_confidence = -1.0
	cap_species = ""
	cap_coat = ""
	cap_ai_species = ""
	cap_ai_coat = ""
	cap_manual_corrected = false
	if reset_ui and current_screen == "capture":
		_cap_show_source_choice()

func _cap_show_source_choice() -> void:
	_cap_clear()
	cap_body.add_child(lbl("遇见 · 拍照收服", 26, Color(1.0, 0.85, 0.4)))
	cap_body.add_child(lbl("把现实里的小动物拍下来，确认物种与花色后，将按花色匹配已有像素形象；相遇照片（压缩后）进入本地档案。同一张照片只能收服一次（裁剪/另存另算，本批不处理）。演示用完样本请重置存档。", 16, Color(0.8, 0.85, 0.95)))
	cap_choice_row = BoxContainer.new()
	cap_choice_row.vertical = _portrait_mode
	cap_choice_row.add_theme_constant_override("separation", 12 if _portrait_mode else 16)
	cap_choice_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_body.add_child(cap_choice_row)
	var p1 := panel_box(cap_choice_row, Vector2.ZERO, Vector2(380, 220))
	p1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v1 := VBoxContainer.new()
	p1.add_child(v1)
	v1.add_child(lbl("样本照片库", 22))
	v1.add_child(lbl("从内置样本照片中选一张（这些照片已离线走 B 路线处理成像素素材包）。", 15, Color(0.8, 0.85, 0.95)))
	var bb1 := btn("打开样本库", 200)
	bb1.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _portrait_mode else Control.SIZE_FILL
	bb1.pressed.connect(_cap_show_samples)
	v1.add_child(bb1)
	var p2 := panel_box(cap_choice_row, Vector2.ZERO, Vector2(380, 220))
	p2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v2 := VBoxContainer.new()
	p2.add_child(v2)
	v2.add_child(lbl("上传我的照片", 22))
	v2.add_child(lbl("上传你自己拍的照片：识别服务会判断物种与花色，你确认后按花色匹配已有像素形象，原图进入档案。", 15, Color(0.8, 0.85, 0.95)))
	var bb2 := btn("选择照片上传", 200)
	bb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _portrait_mode else Control.SIZE_FILL
	bb2.pressed.connect(_cap_upload)
	v2.add_child(bb2)
	var notice := lbl(UPLOAD_NOTICE, 14, Color(1.0, 0.88, 0.6))
	notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_body.add_child(notice)
	var credit_row := VBoxContainer.new()
	credit_row.add_theme_constant_override("separation", 12)
	credit_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_body.add_child(credit_row)
	var credit_l := lbl("样本照片来自 Wikimedia Commons（CC BY / BY-SA / 公有领域）。", 14, Color(0.75, 0.8, 0.9))
	credit_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	credit_row.add_child(credit_l)
	var cred_b := btn("样本致谢", 140)
	cred_b.pressed.connect(_show_credits)
	credit_row.add_child(cred_b)

func _cap_show_samples() -> void:
	_cap_clear()
	cap_body.add_child(lbl("样本照片库（点选一张）", 24, Color(1.0, 0.85, 0.4)))
	cap_body.add_child(lbl("这些照片来自 Wikimedia Commons，作者与许可见「样本致谢」。", 15, Color(0.75, 0.8, 0.9)))
	cap_sample_grid = GridContainer.new()
	cap_sample_grid.add_theme_constant_override("h_separation", 10)
	cap_sample_grid.add_theme_constant_override("v_separation", 10)
	cap_sample_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_body.add_child(cap_sample_grid)
	for e in sample_entries:
		var tb := TextureButton.new()
		tb.texture_normal = load("res://samples/" + String(e["file"]))
		tb.custom_minimum_size = Vector2(0, 180 if _portrait_mode else 150)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.ignore_texture_size = true
		tb.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_COVERED
		var entry: Dictionary = e
		tb.pressed.connect(func() -> void: _cap_pick_sample(entry))
		cap_sample_grid.add_child(tb)
	var back_row := _cap_action_row()
	var back := btn("← 返回", 140)
	back.pressed.connect(_cap_show_source_choice)
	back_row.add_child(back)
	var cred_b := btn("样本致谢", 140)
	cred_b.pressed.connect(_show_credits)
	back_row.add_child(cred_b)

func _cap_pick_sample(entry: Dictionary) -> void:
	# 切到样本：清空上次上传字节，避免摘要串到旧上传图
	cap_session += 1
	cap_match_session += 1
	cap_upload_token += 1
	_web_clear_upload_cb()
	if cap_http:
		cap_http.queue_free()
		cap_http = null
	cap_recog_active_seq = -1
	cap_retry_ready = false
	cap_upload_bytes = PackedByteArray()
	cap_from_upload = false
	cap_unverified = false
	cap_recog_confidence = -1.0
	cap_photo_ref = "res://samples/" + String(entry["file"])
	cap_photo_hash = "sample|" + String(entry["file"])
	cap_photo_tex = load(cap_photo_ref)
	cap_species = String(entry["species"])
	cap_coat = String(entry["coat"])
	cap_ai_species = cap_species
	cap_ai_coat = cap_coat
	cap_manual_corrected = false
	cap_recog_features = []
	cap_recog_confidence = -1.0
	_cap_show_confirm()

func _cap_upload() -> void:
	if OS.has_feature("web"):
		_web_pick_file()
	else:
		toast("当前环境不支持网页上传，请用样本照片库。", 3.5)

var _upload_cb: JavaScriptObject = null

func _web_clear_upload_cb() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("""
		(function(){
			var task = window.__pp_upload_task;
			if (task) {
				task.cancelled = true;
				if (task.input) task.input.remove();
				if (window.__pp_upload_task === task) delete window.__pp_upload_task;
			} else {
				var old = document.getElementById('pp_file_input');
				if (old) old.remove();
			}
			try { delete window.__pp_upload_cb; } catch(e) { window.__pp_upload_cb = null; }
		})();
		""")
	_upload_cb = null

func _web_pick_file() -> void:
	_cap_abort_session(false)
	var upload_tok := cap_upload_token
	_upload_cb = JavaScriptBridge.create_callback(func(args: Array) -> void:
		if upload_tok != cap_upload_token or current_screen != "capture":
			return
		_on_web_file(args))
	var win = JavaScriptBridge.get_interface("window")
	win.__pp_upload_cb = _upload_cb
	JavaScriptBridge.eval("""
	(function(){
		// 每次选择独占回调和 input；异步完成不能借用下一次选择的全局回调。
		var callback = window.__pp_upload_cb;
		var i = document.createElement('input');
		var generation = (window.__pp_upload_generation || 0) + 1;
		window.__pp_upload_generation = generation;
		var task = { input: i, callback: callback, generation: generation, cancelled: false, started: false };
		window.__pp_upload_task = task;
		function ownsTask() {
			return !task.cancelled && window.__pp_upload_task === task && window.__pp_upload_generation === generation;
		}
		function cleanup() {
			task.cancelled = true;
			i.remove();
			if (window.__pp_upload_task === task) {
				delete window.__pp_upload_task;
				if (window.__pp_upload_cb === callback) delete window.__pp_upload_cb;
			}
		}
		function finish(value) {
			if (!ownsTask()) { cleanup(); return; }
			try { if (callback) callback(value); } finally { cleanup(); }
		}
		i.type = 'file'; i.id = 'pp_file_input';
		i.accept = 'image/jpeg,image/png,image/webp,image/*';
		i.setAttribute('capture', 'environment');
		i.style.display = 'none';
		i.oncancel = cleanup;
		i.onchange = async function(){
			if (!ownsTask() || task.started) return;
			var f = i.files && i.files[0];
			if (!f) { cleanup(); return; }
			task.started = true;
			var name = (f.name||'').toLowerCase();
			var type = (f.type||'').toLowerCase();
			if (type.indexOf('heic')>=0 || type.indexOf('heif')>=0 || name.endsWith('.heic') || name.endsWith('.heif')) {
				finish('__ERR_HEIC__');
				return;
			}
			async function ppEncodeOriented(file) {
				var maxSide = 1280;
				var bmp;
				try {
					bmp = await createImageBitmap(file, { imageOrientation: 'from-image' });
				} catch (e1) {
					if (!ownsTask()) return '';
					try { bmp = await createImageBitmap(file); }
					catch (e2) { throw new Error('decode_fallback_disabled'); }
				}
				try {
					if (!ownsTask()) return '';
					var sc = Math.min(1, maxSide / Math.max(bmp.width, bmp.height));
					var w = Math.max(1, Math.round(bmp.width * sc));
					var h = Math.max(1, Math.round(bmp.height * sc));
					var canvas = document.createElement('canvas');
					canvas.width = w; canvas.height = h;
					var ctx = canvas.getContext('2d');
					ctx.drawImage(bmp, 0, 0, w, h);
					return canvas.toDataURL('image/jpeg', 0.85).split(',')[1] || '';
				} finally {
					if (bmp && bmp.close) bmp.close();
				}
			}
			try {
				var b64 = await ppEncodeOriented(f);
				finish(b64);
			} catch (err) {
				finish('__ERR_DECODE__');
			}
		};
		document.body.appendChild(i);
		i.click();
	})();
	""")
	toast("请先阅读上传说明，并选一张没有人物面孔的宠物照片。", 3.5)

func _on_web_file(args: Array) -> void:
	# 新上传开启会话，作废上一张照片的识别、回调和已确认字段。
	_cap_abort_session(false)
	if args.is_empty():
		return
	var b64 := String(args[0])
	if b64 == "__ERR_HEIC__":
		toast("暂不支持 HEIC/HEIF 格式，请用 JPEG 或 PNG 再试。", 4.0)
		return
	if b64 == "__ERR_DECODE__":
		toast("这张图片无法解码，请换一张 JPEG/PNG。", 4.0)
		return
	cap_upload_bytes = Marshalls.base64_to_raw(b64)
	var img := Image.new()
	var err := ERR_INVALID_DATA
	if img.load_jpg_from_buffer(cap_upload_bytes) == OK:
		err = OK
	elif img.load_png_from_buffer(cap_upload_bytes) == OK:
		err = OK
	elif img.load_webp_from_buffer(cap_upload_bytes) == OK:
		err = OK
	if err != OK:
		cap_upload_bytes = PackedByteArray()
		toast("这张图片读不出来，换一张试试。", 3.5)
		return
	cap_from_upload = true
	cap_unverified = true
	cap_photo_ref = ""
	cap_photo_tex = ImageTexture.create_from_image(img)
	cap_recog_features = []
	cap_recog_label = ""
	cap_recog_confidence = -1.0
	_cap_recognize(img)

func _recog_endpoint() -> String:
	# 可配置：Web 读 window.__PP_RECOG_URL；否则项目设置 pixel_partner/recog_url；默认现有 workers.dev
	if OS.has_feature("web"):
		var from_js = JavaScriptBridge.eval("window.__PP_RECOG_URL || ''", true)
		if typeof(from_js) == TYPE_STRING and String(from_js).strip_edges() != "":
			return String(from_js).strip_edges()
	if ProjectSettings.has_setting("pixel_partner/recog_url"):
		var from_ps := String(ProjectSettings.get_setting("pixel_partner/recog_url", "")).strip_edges()
		if from_ps != "":
			return from_ps
	return RECOG_URL_DEFAULT

func _digest_bytes(buf: PackedByteArray) -> String:
	var n := mini(buf.size(), 64)
	var acc := buf.size()
	for i in n:
		acc = ((acc << 5) - acc + int(buf[i])) & 0x7fffffff
	return "%d_%d" % [buf.size(), acc]

func _cap_recognize(img: Image) -> void:
	_cap_reset_recognition_result()
	_cap_clear()
	cap_body.add_child(lbl("正在识别这张照片…", 24, Color(1.0, 0.85, 0.4)))
	cap_body.add_child(lbl("照片正在发往公开演示识别接口（Workers AI），用于识别物种与花色；Worker 自身不落盘。确认后按花色匹配已有形象，不会按这张照片即时生成新形象。", 15, Color(0.8, 0.85, 0.95)))
	var small: Image = img.duplicate()
	var max_side := 768.0
	var sc := minf(1.0, max_side / float(maxi(small.get_width(), small.get_height())))
	if sc < 1.0:
		small.resize(int(small.get_width() * sc), int(small.get_height() * sc), Image.INTERPOLATE_LANCZOS)
	var jpg := small.save_jpg_to_buffer(0.82)
	var payload := JSON.stringify({"image": Marshalls.raw_to_base64(jpg)})
	# 作废旧请求：新会话绑定序号与照片摘要；旧回调不得写结果或释放新 HTTPRequest
	if cap_http:
		cap_http.cancel_request()
		cap_http.queue_free()
		cap_http = null
	cap_recog_seq += 1
	cap_recog_active_seq = cap_recog_seq
	cap_recog_digest = _digest_bytes(jpg)
	var seq := cap_recog_active_seq
	var digest := cap_recog_digest
	cap_http = HTTPRequest.new()
	cap_http.timeout = 45.0
	add_child(cap_http)
	cap_http.request_completed.connect(func(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
		_on_recog_done(seq, digest, result, code, headers, body))
	if _send_recognition_request(payload) != OK:
		_recog_unavailable("识别服务连接失败")

func _send_recognition_request(payload: String) -> Error:
	# 唯一网络边界；离线回归只替换这一步，其余重试和回调使用真实流程。
	return cap_http.request(_recog_endpoint(), ["Content-Type: application/json"], HTTPClient.METHOD_POST, payload)

func _cap_reset_recognition_result() -> void:
	cap_retry_ready = false
	cap_unverified = true
	cap_species = ""
	cap_coat = ""
	cap_ai_species = ""
	cap_ai_coat = ""
	cap_manual_corrected = false
	cap_photo_hash = ""
	cap_recog_features = []
	cap_recog_label = ""
	cap_recog_confidence = -1.0

func _recog_success_valid(parsed: Dictionary) -> bool:
	if typeof(parsed.get("ok")) != TYPE_BOOL or not parsed["ok"]:
		return false
	var species = parsed.get("species")
	var coat = parsed.get("coat")
	var confidence = parsed.get("confidence")
	if typeof(species) != TYPE_STRING or not GameData.COATS.has(species) or typeof(coat) != TYPE_STRING:
		return false
	if typeof(confidence) != TYPE_FLOAT and typeof(confidence) != TYPE_INT:
		return false
	if not is_finite(float(confidence)) or float(confidence) < 0.7 or float(confidence) > 1.0:
		return false
	if typeof(parsed.get("features")) != TYPE_ARRAY:
		return false
	for feature in parsed["features"]:
		if typeof(feature) != TYPE_STRING:
			return false
	for entry in GameData.COATS[species]:
		if String(entry["slug"]) == coat:
			return true
	return false

func _on_recog_done(seq: int, digest: String, result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	# 旧回调：不碰当前 HTTPRequest，不写确认页
	if seq != cap_recog_active_seq or digest != cap_recog_digest:
		return
	if current_screen != "capture":
		return
	# 一个请求只能消费一次；失败页或成功页不能再被同一次请求的迟到消息改写。
	cap_recog_active_seq = -1
	if cap_http:
		cap_http.queue_free()
		cap_http = null
	if result != HTTPRequest.RESULT_SUCCESS:
		_recog_unavailable("识别服务暂时不可用或已超时")
		return
	var parser := JSON.new()
	var parsed = parser.data if parser.parse(body.get_string_from_utf8()) == OK else null
	if code == 200 and typeof(parsed) == TYPE_DICTIONARY and parsed.get("ok") == true:
		if not _recog_success_valid(parsed):
			_recog_unavailable("识别结果格式异常")
			return
		cap_species = String(parsed["species"])
		cap_coat = String(parsed["coat"])
		cap_recog_features = []
		for f in parsed.get("features", []):
			var fs := String(f)
			if _feature_usable(fs):
				cap_recog_features.append(fs)
		cap_recog_confidence = float(parsed["confidence"])
		cap_retry_ready = false
		cap_unverified = false
		cap_ai_species = cap_species
		cap_ai_coat = cap_coat
		cap_manual_corrected = false
		cap_recog_label = "识别结果（物种已锁定，可修正花色）："
		_cap_show_confirm()
		return
	# 非 200 也先解析正文 reason；明确拒绝走 abort，不可达/未知走 unavailable（不开手选）
	var reason := ""
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("reason")) == TYPE_STRING:
		reason = parsed["reason"]
	if reason == "no_animal":
		_recog_abort("没有在这张照片里认出小动物，请换一张照片")
	elif reason == "uncertain":
		_recog_abort("识别把握不大，或这不是清单内的物种，请换一张照片")
	elif reason == "face":
		_recog_abort("图中有可辨人脸，请换一张没有人物的照片")
	elif reason == "budget":
		_recog_abort("今日全站识别次数已用完，请明天再试")
	elif reason == "rate_limited" or code == 429:
		_recog_abort("识别次数过多，请稍后再试")
	elif reason == "forbidden" or code == 403:
		_recog_abort("当前页面不在识别服务的允许来源内")
	elif reason == "bad_image" or reason == "bad_json" or reason == "no_client_ip":
		_recog_abort("这张照片无法用于识别，请换一张")
	else:
		_recog_unavailable("识别服务暂时不可用")

func _recog_abort(why: String) -> void:
	# 明确拒绝（人脸、未认出动物、限流等）：丢弃该照片，不进确认页、不能手选收服
	_cap_abort_session(false)
	toast(why, 4.5)
	_cap_show_source_choice()

func _recog_unavailable(why: String) -> void:
	# 暂时故障只保留当前内存中的压缩照片；用户主动重试成功后才能收服。
	if cap_http:
		cap_http.cancel_request()
		cap_http.queue_free()
		cap_http = null
	cap_recog_active_seq = -1
	_cap_reset_recognition_result()
	if not cap_from_upload or cap_upload_bytes.is_empty() or cap_photo_tex == null:
		_recog_abort(why)
		return
	cap_retry_ready = true
	_cap_clear()
	cap_body.add_child(lbl(why + "，还没有完成识别。", 24, Color(1.0, 0.85, 0.4)))
	cap_body.add_child(lbl("这张压缩照片暂时保留在当前页面内存中。点「重试这张」会再次发送到识别接口；识别成功前不能收服。换一张或返回会清除这张临时照片。", 16, Color(0.8, 0.85, 0.95)))
	var preview := TextureRect.new()
	preview.texture = cap_photo_tex
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.custom_minimum_size = Vector2(0, 180)
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_body.add_child(preview)
	var retry_session := cap_session
	var retry_seq := cap_recog_seq
	var retry := btn("重试这张")
	retry.pressed.connect(func() -> void:
		if retry_session == cap_session and retry_seq == cap_recog_seq:
			_cap_retry_recognition())
	cap_actions.add_child(retry)
	var change := btn("换一张")
	change.pressed.connect(func() -> void:
		if retry_session == cap_session and retry_seq == cap_recog_seq and cap_retry_ready:
			_cap_abort_session(true))
	cap_actions.add_child(change)
	var back := btn("返回")
	back.pressed.connect(func() -> void:
		if retry_session == cap_session and retry_seq == cap_recog_seq and cap_retry_ready:
			show_screen("home"))
	cap_actions.add_child(back)

func _cap_retry_recognition() -> void:
	if current_screen != "capture" or not cap_retry_ready or not cap_from_upload:
		return
	cap_retry_ready = false
	var img := Image.new()
	if img.load_jpg_from_buffer(cap_upload_bytes) != OK and img.load_png_from_buffer(cap_upload_bytes) != OK and img.load_webp_from_buffer(cap_upload_bytes) != OK:
		_recog_abort("这张临时照片已无法读取，请重新选图")
		return
	_cap_recognize(img)

func _has_cjk(t: String) -> bool:
	for i in t.length():
		var c := t.unicode_at(i)
		if c >= 0x4E00 and c <= 0x9FFF:
			return true
	return false

func _has_latin(t: String) -> bool:
	for i in t.length():
		var c := t.unicode_at(i)
		if (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A):
			return true
	return false

# 含拉丁字母的条目整条丢弃；须有汉字。过滤后全空则由调用方回退花色预设。
func _feature_usable(t: String) -> bool:
	var s := t.strip_edges()
	return not s.is_empty() and _has_cjk(s) and not _has_latin(s)

var cap_sp_opt: ItemList
var cap_coat_opt: ItemList
var cap_photo_rect: TextureRect
var cap_feat_label: Label

func _cap_show_confirm() -> void:
	# 未识别成功的上传不能通过确认页获得手选入口。
	if cap_from_upload and (cap_unverified or cap_ai_species == ""):
		_recog_unavailable("照片尚未识别成功")
		return
	_cap_clear()
	cap_body.add_child(lbl("识别与关键特征确认", 24, Color(1.0, 0.85, 0.4)))
	cap_content_row = BoxContainer.new()
	cap_content_row.vertical = _portrait_mode
	cap_content_row.add_theme_constant_override("separation", 16)
	cap_body.add_child(cap_content_row)
	cap_photo_rect = TextureRect.new()
	cap_photo_rect.texture = cap_photo_tex
	cap_photo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cap_photo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	cap_photo_rect.custom_minimum_size = Vector2(430, 340)
	cap_content_row.add_child(cap_photo_rect)
	var p := panel_box(cap_content_row, Vector2.ZERO, Vector2(560, 340))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	p.add_child(v)
	if cap_from_upload:
		v.add_child(lbl(cap_recog_label if cap_recog_label != "" else "识别结果（物种已锁定，可修正花色）：", 16, Color(0.85, 0.9, 1.0)))
	else:
		v.add_child(lbl("识别结果（样本物种与花色固定）：", 16, Color(0.85, 0.9, 1.0)))
	v.add_child(lbl("物种：" + String(GameData.SPECIES[cap_species]["name"]), 20))
	cap_sp_opt = ItemList.new()
	cap_sp_opt.select_mode = ItemList.SELECT_SINGLE
	cap_sp_opt.custom_minimum_size = Vector2(0, 120)
	cap_sp_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sid in GameData.SPECIES.keys():
		cap_sp_opt.add_item(String(GameData.SPECIES[sid]["name"]))
		cap_sp_opt.set_item_metadata(cap_sp_opt.item_count - 1, sid)
	var sp_idx := GameData.SPECIES.keys().find(cap_species)
	if sp_idx >= 0:
		cap_sp_opt.select(sp_idx)
	# 物种来自样本或成功识别；信号也不能反写权威状态。
	cap_sp_opt.item_selected.connect(func(_i: int) -> void:
		_cap_select_choice(cap_sp_opt, cap_species))
	# Keep the authoritative locked list for the existing selection guards, but
	# present a readable value instead of a disabled species menu.
	cap_sp_opt.visible = false
	v.add_child(cap_sp_opt)
	cap_coat_opt = ItemList.new()
	cap_coat_opt.select_mode = ItemList.SELECT_SINGLE
	cap_coat_opt.custom_minimum_size = Vector2(0, 120)
	cap_coat_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_coat_opt.visible = cap_from_upload
	v.add_child(cap_coat_opt)
	if not cap_from_upload:
		v.add_child(lbl("花色：" + String(GameData.coat_info(cap_species, cap_coat)["name"]), 20))
	# 上传识别成功：锁定物种只改花色；样本库：物种花色都固定。识别不可用不开手选（走样本库）。
	_cap_set_choice_locked(cap_sp_opt, true)
	v.add_child(lbl("物种已由识别/样本锁定；上传图仅可改花色。", 14, Color(0.75, 0.8, 0.9)))
	cap_feat_label = lbl("", 16, Color(0.85, 0.9, 1.0))
	v.add_child(cap_feat_label)
	_cap_rebuild_coats()
	_cap_update_features()
	if cap_from_upload and not cap_unverified and cap_recog_confidence >= 0.0:
		v.add_child(lbl("识别把握：%d%%" % int(round(cap_recog_confidence * 100.0)), 15, Color(0.75, 0.8, 0.9)))
	if not cap_from_upload:
		var cred := _credit_for_sample_file(cap_photo_ref.get_file())
		var credit_line := "署名：" + _credit_author_text(cred)
		var lic := String(cred.get("license", "")).strip_edges() if not cred.is_empty() else ""
		if lic != "":
			credit_line += "  ·  " + lic
		# Attribution must keep its own line; a long author name cannot compete
		# with the source link for the last pixels of the confirmation panel.
		var credit_row := VBoxContainer.new()
		credit_row.add_theme_constant_override("separation", 8)
		var credit_l := lbl(credit_line, 14, Color(0.75, 0.8, 0.9))
		credit_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		credit_row.add_child(credit_l)
		var source_url := String(cred.get("source", "")).strip_edges() if not cred.is_empty() else ""
		if source_url != "":
			credit_row.add_child(_credit_link_button("来源", source_url, 80))
		v.add_child(credit_row)
	var brow := _cap_action_row()
	var ok := btn("确认无误 · 匹配已有形象", 260)
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.pressed.connect(_cap_start_ritual)
	brow.add_child(ok)
	var back := btn("换一张", 140)
	back.pressed.connect(_cap_show_source_choice)
	brow.add_child(back)
	if cap_from_upload:
		var notice := lbl(UPLOAD_NOTICE, 14, Color(1.0, 0.88, 0.6))
		notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cap_body.add_child(notice)

func _cap_rebuild_coats() -> void:
	cap_coat_opt.clear()
	for c in GameData.COATS[cap_species]:
		cap_coat_opt.add_item(String(c["name"]))
		cap_coat_opt.set_item_metadata(cap_coat_opt.item_count - 1, String(c["slug"]))
	var idx := 0
	for i in GameData.COATS[cap_species].size():
		if String(GameData.COATS[cap_species][i]["slug"]) == cap_coat:
			idx = i
	if cap_coat_opt.item_count > 0:
		cap_coat_opt.select(idx)
		cap_coat = String(cap_coat_opt.get_item_metadata(idx))
	# clear/add_item 会创建新项，每次重建都重新应用锁定。
	_cap_set_choice_locked(cap_coat_opt, not _cap_can_edit_coat())
	if not cap_coat_opt.item_selected.is_connected(_on_coat_selected):
		cap_coat_opt.item_selected.connect(_on_coat_selected)

func _cap_set_choice_locked(list: ItemList, locked: bool) -> void:
	for i in list.item_count:
		list.set_item_selectable(i, not locked)
	list.focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL
	list.mouse_filter = Control.MOUSE_FILTER_IGNORE if locked else Control.MOUSE_FILTER_STOP
	list.ensure_current_is_visible()

func _cap_select_choice(list: ItemList, value: String) -> void:
	list.deselect_all()
	for i in list.item_count:
		if String(list.get_item_metadata(i)) == value:
			list.select(i)
			return

func _cap_can_edit_coat() -> bool:
	return current_screen == "capture" and cap_from_upload and not cap_unverified and cap_ai_species != ""

func _on_coat_selected(i: int) -> void:
	if not _cap_can_edit_coat():
		_cap_select_choice(cap_coat_opt, cap_coat)
		return
	if i < 0 or i >= cap_coat_opt.item_count:
		return
	cap_coat = String(cap_coat_opt.get_item_metadata(i))
	if cap_ai_coat != "" and cap_coat != cap_ai_coat:
		cap_manual_corrected = true
		# 手改花色后不再展示旧识别特征，避免与玩家修正打架
		cap_recog_features = []
		cap_recog_confidence = -1.0
	_cap_update_features()

func _cap_update_features() -> void:
	# 展示从权威状态读取，不能通过程序改选或迟到信号绕过锁定。
	_cap_select_choice(cap_sp_opt, cap_species)
	_cap_select_choice(cap_coat_opt, cap_coat)
	var coat := GameData.coat_info(cap_species, cap_coat)
	var sp: Dictionary = GameData.SPECIES[cap_species]
	var feats: PackedStringArray = []
	if cap_from_upload and cap_recog_features.size() > 0:
		for f in cap_recog_features:
			var fs := String(f)
			if _feature_usable(fs):
				feats.append("· " + fs)
	if feats.is_empty():
		for f in coat.get("features", []):
			feats.append("· " + String(f))
	cap_feat_label.text = "物种：%s（%s 级 · %s系 · %s生）\n关键特征（用于对照已有形象）：\n%s" % [
		sp["name"], sp["tier"], sp["diet"], sp["eco"], "\n".join(feats)]

func _cap_start_ritual() -> void:
	_cap_clear()
	if cap_match_tween and is_instance_valid(cap_match_tween):
		cap_match_tween.kill()
	cap_match_session += 1
	var match_sess := cap_match_session
	cap_body.add_child(lbl("匹配已有形象", 26, Color(1.0, 0.85, 0.4)))
	cap_body.add_child(lbl("正在按花色匹配已有像素形象……", 16, Color(0.8, 0.85, 0.95)))
	var stars := HBoxContainer.new()
	stars.alignment = BoxContainer.ALIGNMENT_CENTER
	stars.add_theme_constant_override("separation", 18)
	cap_body.add_child(stars)
	for i in 5:
		var tr := TextureRect.new()
		tr.texture = icon_tex("IC-07")
		tr.custom_minimum_size = Vector2(54, 54)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.modulate.a = 0.15
		stars.add_child(tr)
		var tw := create_tween()
		tw.tween_interval(0.25 * i)
		tw.tween_property(tr, "modulate:a", 1.0, 0.3)
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = 100
	bar.value = 0
	bar.custom_minimum_size = Vector2(0, 26)
	cap_body.add_child(bar)
	cap_match_tween = create_tween()
	cap_match_tween.tween_property(bar, "value", 100.0, 1.6)
	cap_match_tween.tween_callback(func() -> void:
		if match_sess != cap_match_session or current_screen != "capture":
			return
		_cap_show_result())

func _photo_content_hash() -> String:
	# 样本库身份=样本文件名。Web 导出 PCK 通常只有导入纹理、不含原 JPG，
	# FileAccess 读 res://samples/*.jpg 会得到空字节，导致 photo_hash 为空并跳过去重。
	if (not cap_from_upload) and cap_photo_ref.begins_with("res://samples/"):
		var fname := cap_photo_ref.get_file()
		if fname != "":
			return "sample|" + fname
	var buf := PackedByteArray()
	if cap_from_upload and cap_upload_bytes.size() > 0:
		buf = cap_upload_bytes
	elif (not cap_from_upload) and cap_photo_ref != "" and (cap_photo_ref.begins_with("res://") or FileAccess.file_exists(cap_photo_ref)):
		var f := FileAccess.open(cap_photo_ref, FileAccess.READ)
		if f:
			buf = f.get_buffer(f.get_length())
			f.close()
	elif cap_upload_bytes.size() > 0:
		# 兜底：仅当未标明样本时
		buf = cap_upload_bytes
	if buf.is_empty():
		return ""
	# 轻量摘要：长度 + 采样字节（足以识别同一文件，无需加密哈希）
	var acc := buf.size()
	var step := maxi(1, int(buf.size() / 64))
	var i := 0
	while i < buf.size():
		acc = ((acc << 5) - acc + int(buf[i])) & 0x7fffffff
		i += step
	return "%d_%d" % [buf.size(), acc]

func _find_existing_capture_pet(photo_hash: String, photo_ref: String = "") -> Dictionary:
	if photo_hash != "":
		var by_hash: Dictionary = State.find_pet_by_photo_hash(photo_hash)
		if not by_hash.is_empty():
			return by_hash
	# 兼容旧档空 hash：同样本路径仍只允许一只
	var ref := photo_ref if photo_ref != "" else cap_photo_ref
	if ref.begins_with("res://samples/"):
		return State.find_pet_by_photo_ref(ref)
	return {}

func _redirect_existing_capture(existing: Dictionary) -> void:
	State.set_active(String(existing["id"]))
	toast("这张照片已收服为伙伴「%s」。同一张照片只能收服一次。" % String(existing.get("name", "")), 4.5)
	show_screen("petcare")

func _sanitize_pet_name(raw: String, fallback: String) -> String:
	var s := raw.strip_edges()
	var out := ""
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 32 or c == 127:
			continue
		var ch := String.chr(c)
		# 生僻字若不在子集字体中，用间隔号回退，避免方框
		if c >= 0x4E00 and c <= 0x9FFF and not _font_has_char(c):
			ch = "·"
		out += ch
		if out.length() >= 16:
			break
	if out.strip_edges() == "" or out.replace("·", "").strip_edges() == "":
		return fallback
	return out

func _font_has_char(codepoint: int) -> bool:
	if theme == null or theme.default_font == null:
		return true
	return theme.default_font.has_char(codepoint)

func _cap_show_result() -> void:
	if current_screen != "capture":
		return
	_cap_clear()
	# 样本用稳定路径摘要；上传用字节摘要。空 hash 仍用样本路径兜底查重。
	cap_finalize_busy = false
	cap_keep_btn = null
	cap_photo_hash = _photo_content_hash()
	var existing: Dictionary = _find_existing_capture_pet(cap_photo_hash, cap_photo_ref)
	if not existing.is_empty():
		_redirect_existing_capture(existing)
		return
	var seeded := RandomNumberGenerator.new()
	if cap_photo_hash != "":
		seeded.seed = State.seed_from_photo_hash(cap_photo_hash)
	else:
		seeded.randomize()
	# 未验证旧口径宠物：不出变异
	var allow_variant := not (cap_from_upload and cap_unverified)
	var variant := allow_variant and seeded.randf() < 0.08
	var floatval := 1.30 if variant else GameData.roll_float(seeded)
	var coat := GameData.coat_info(cap_species, cap_coat)
	var sp: Dictionary = GameData.SPECIES[cap_species]
	var pet: Dictionary = {
		"id": State.alloc_pet_id(),
		"species": cap_species, "coat": cap_coat, "name": "",
		"level": 1, "xp": 0, "float": floatval, "variant": variant,
		"stage": 1, "bond": 0, "skills": [], "photo": cap_photo_ref,
		"photo_kind": "upload" if cap_from_upload else "sample",
		"photo_hash": cap_photo_hash,
		"ai_species": cap_ai_species,
		"ai_coat": cap_ai_coat,
		"manual_corrected": cap_manual_corrected or (cap_ai_species != "" and (cap_species != cap_ai_species or cap_coat != cap_ai_coat)),
		"voucher": false, "guide_evo": false, "battles": 0,
		"tendency": {"wild": 0, "spirit": 0, "bond": 0},
		"met_date": State.today_str(),
		"unverified": cap_from_upload and cap_unverified,
		"odd_skill_locked": variant,  # 奇遇技展示但未开放，不占技能槽
	}
	var st := GameData.stats_of(pet)
	cap_body.add_child(lbl("已匹配已有形象！", 26, Color(1.0, 0.85, 0.4)))
	cap_result_row = BoxContainer.new()
	cap_result_row.vertical = _portrait_mode
	cap_result_row.add_theme_constant_override("separation", 16)
	cap_body.add_child(cap_result_row)
	var photo_tr := TextureRect.new()
	photo_tr.texture = cap_photo_tex
	photo_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo_tr.custom_minimum_size = Vector2(340, 235)
	cap_result_row.add_child(photo_tr)
	var spr := TextureRect.new()
	spr.texture = load_tex(PET_DIR + String(coat["pack"]) + ".png")
	spr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	spr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	spr.custom_minimum_size = Vector2(340, 235)
	cap_result_row.add_child(spr)
	var stars_txt := ""
	if variant:
		stars_txt = "变异个体 · 专属标识（S 级邂逅）· 浮动顶格 1.30 · 领悟奇遇技「%s」（效果后续开放·不占技能位）" % String(sp["odd_skill"])
	else:
		var n := GameData.stars_of(floatval, false)
		stars_txt = "资质 %s（个体浮动 %.2f）" % ["★".repeat(n) + "☆".repeat(5 - n), floatval]
	var unverified_txt := "本次收服标记为「未验证」（识别服务当时不可用，物种与花色为手选）。\n" if cap_unverified else ""
	var info := lbl(unverified_txt + "原图（左）已进入档案。右侧是按花色匹配的已有像素形象，不是按这张照片即时生成的。归属由花色大特征、原图与名字共同记录。\n%s · %s · %s\n战力 %.0f ｜ 力 %.0f 灵 %.0f 体 %.0f 精 %.0f ｜ HP %d\n%s" % [
		String(sp["name"]), String(coat["name"]), ("S 级邂逅" if variant else String(sp["tier"]) + " 级物种"),
		float(st["power"]), float(st["str"]), float(st["agi"]), float(st["con"]), float(st["spr"]), int(st["hp"]), stars_txt], 17)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_body.add_child(info)
	var name_row := VBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	cap_actions.add_child(name_row)
	var name_lbl := lbl("给它起个名字：", 18)
	name_row.add_child(name_lbl)
	var name_edit := LineEdit.new()
	name_edit.text = String(sp["name"]) + "·" + String(coat["name"]).substr(0, 2)
	name_edit.custom_minimum_size = Vector2(0, 48)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_edit)
	var action_row := _cap_action_row()
	var keep := btn("收下它", 160)
	keep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_keep_btn = keep
	keep.pressed.connect(func() -> void:
		if cap_finalize_busy or keep.disabled:
			return
		pet["name"] = _sanitize_pet_name(name_edit.text, String(sp["name"]))
		_cap_finalize(pet))
	action_row.add_child(keep)
	var drop := btn("放弃", 120)
	drop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drop.pressed.connect(func() -> void: _cap_abort_session(true))
	action_row.add_child(drop)

func _cap_finalize(pet: Dictionary) -> void:
	if cap_finalize_busy:
		return
	# 结果页与收下瞬间都再查一次，防止同样本走完两遍或双击入第二只
	var ph := String(pet.get("photo_hash", ""))
	if ph == "":
		ph = _photo_content_hash()
		pet["photo_hash"] = ph
	var dup: Dictionary = _find_existing_capture_pet(ph, String(pet.get("photo", cap_photo_ref)))
	if not dup.is_empty():
		_redirect_existing_capture(dup)
		return
	cap_finalize_busy = true
	if cap_keep_btn != null and is_instance_valid(cap_keep_btn):
		cap_keep_btn.disabled = true
	# 上传照片落盘持久化（缩小后存 user://uploads）；写盘失败不指向不存在的文件
	var photo_save_failed := false
	if cap_from_upload and cap_upload_bytes.size() > 0:
		var mk := DirAccess.make_dir_recursive_absolute(State.UPLOAD_DIR)
		var img: Image = null
		if mk == OK:
			img = Image.new()
			if img.load_jpg_from_buffer(cap_upload_bytes) != OK and img.load_png_from_buffer(cap_upload_bytes) != OK and img.load_webp_from_buffer(cap_upload_bytes) != OK:
				img = null
		else:
			photo_save_failed = true
		if img != null:
			_fit_image_long_edge(img, 512)
			var path := State.UPLOAD_DIR + "/" + String(pet["id"]) + ".jpg"
			var sav := img.save_jpg(path, 0.85)
			if sav == OK:
				pet["photo"] = path
			else:
				pet["photo"] = ""
				photo_save_failed = true
		elif cap_from_upload:
			pet["photo"] = ""
			photo_save_failed = true
	# 内存纹理仍保留在 cap_photo_tex，供本会话展示；不写无效路径
	var is_first: bool = State.pets().is_empty()
	State.add_pet(pet)
	cap_upload_bytes = PackedByteArray()
	cap_upload_token += 1
	cap_match_session += 1
	State.set_active(String(pet["id"]))
	if is_first and not bool(State.data.get("guide_done", false)):
		# 首宠首日引导：仍赠 20 材料，但进化时同样扣除（不再免费留 20）
		State.inv_add("evo_mat", 20)
		var p2 := State.get_pet(String(pet["id"]))
		p2["guide_evo"] = true
		State.update_pet(p2)
		State.data["guide_done"] = true
		State.save_game()
	var join_msgs: PackedStringArray = []
	join_msgs.append("新伙伴加入：%s" % String(pet["name"]))
	if is_first:
		join_msgs.append("新手引导：进化材料 ×20 已发放，去养成完成引导进化（将扣 20）。")
	if State.commission_matches(pet):
		var c := State.ensure_commission()
		c["done"] = true
		State.data["commission"] = c
		State.save_game()
		join_msgs.append("生境委托达成！可去委托页领奖。")
	if photo_save_failed:
		join_msgs.append("照片档案未保存，进度与宠物仍已保存")
	toast(" ".join(join_msgs), 5.5)
	_refresh_top()
	show_screen("home")

# ================= 养成 =================
var care_body: VBoxContainer
var care_scroll: ScrollContainer
var care_hero: HBoxContainer
var care_hero_tex: TextureRect
var care_hero_info: Label

func _build_petcare() -> void:
	var s := make_screen()
	screens["petcare"] = s
	bg_image(s, "BG-04")
	var back := btn("← 返回小屋", 150)
	back.position = Vector2(20, 8)
	back.pressed.connect(func() -> void: show_screen("home"))
	s.add_child(back)
	care_hero = HBoxContainer.new()
	care_hero.set_anchors_preset(Control.PRESET_TOP_WIDE)
	care_hero.offset_left = 40
	care_hero.offset_right = -40
	care_hero.offset_top = 56
	care_hero.offset_bottom = 250
	care_hero.add_theme_constant_override("separation", 16)
	s.add_child(care_hero)
	care_hero_tex = TextureRect.new()
	care_hero_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	care_hero_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	care_hero_tex.custom_minimum_size = Vector2(220, 180)
	care_hero.add_child(care_hero_tex)
	care_hero_info = lbl("", 17)
	care_hero_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	care_hero.add_child(care_hero_info)
	care_scroll = ScrollContainer.new()
	care_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	care_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	care_scroll.offset_left = 40
	care_scroll.offset_right = -40
	care_scroll.offset_top = 258
	care_scroll.offset_bottom = -16
	s.add_child(care_scroll)
	care_body = VBoxContainer.new()
	care_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	care_body.add_theme_constant_override("separation", 10)
	care_scroll.add_child(care_body)

func _refresh_petcare() -> void:
	if care_body == null:
		return
	if care_hero:
		care_hero.visible = true
	if care_scroll:
		care_scroll.offset_top = 258
	for ch in care_body.get_children():
		ch.queue_free()
	var pet := State.active_pet()
	if pet.is_empty():
		if care_hero:
			care_hero.visible = false
		if care_scroll:
			care_scroll.offset_top = 56
		care_body.add_child(lbl("还没有伙伴，先去收服一只吧。", 18))
		return
	var sp: Dictionary = GameData.SPECIES[pet["species"]]
	var coat := GameData.coat_info(pet["species"], pet["coat"])
	var st := GameData.stats_of(pet)
	var bs := GameData.bond_stage_of(int(pet["bond"]))
	# 精灵固定在页眉下方，不随养成内容滚动，避免被页眉裁切
	care_hero_tex.texture = pet_texture(pet)
	var stage_line := "二段·成熟形" if int(pet["stage"]) >= 2 else "一段·本真形"
	if int(pet["stage"]) >= 2 and not pet_has_stage2_art(pet):
		stage_line = "二段·成熟形（成熟形原画制作中，暂以一段形象+光晕表示）"
	var src_tag := "上传照片" if String(pet.get("photo_kind","")) == "upload" else ("样本库" if String(pet.get("photo_kind","")) == "sample" else "其他")
	if bool(pet.get("manual_corrected", false)):
		src_tag += " · 已手动修正识别"
	care_hero_info.text = "%s · %s（%s）· Lv%d（经验 %d/%d）\n%s ｜ 个体浮动 %.2f ｜ 形态：%s\n战力 %.0f ｜ 力 %.0f 灵 %.0f 体 %.0f 精 %.0f ｜ HP %d\n亲密度：%s %d 点 ｜ 相遇 %s · 来源 %s\n天赋技：%s——%s" % [
		pet_display_name(pet), String(sp["name"]), String(coat["name"]), int(pet["level"]), int(pet["xp"]), GameData.xp_need(int(pet["level"])),
		tier_badge(pet), float(pet["float"]), stage_line,
		float(st["power"]), float(st["str"]), float(st["agi"]), float(st["con"]), float(st["spr"]), int(st["hp"]),
		GameData.BOND_STAGES[bs], int(pet["bond"]),
		String(pet.get("met_date", "")), src_tag,
		String(GameData.TALENTS[sp["talent"]]["name"]), GameData.talent_desc(String(sp["talent"]), int(pet["stage"]))]
	var photo_path := String(pet.get("photo", ""))
	if photo_path != "" and (photo_path.begins_with("res://") or photo_path.begins_with("user://")):
		var prow := HBoxContainer.new()
		prow.add_theme_constant_override("separation", 12)
		care_body.add_child(lbl("相遇档案（原图 ↔ 像素形象）", 16, Color(0.85, 0.9, 1.0)))
		care_body.add_child(prow)
		var meet := TextureRect.new()
		meet.texture = load_tex(photo_path) if photo_path.begins_with("res://") else _load_user_image(photo_path)
		meet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		meet.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		meet.custom_minimum_size = Vector2(160, 120)
		prow.add_child(meet)
		var pix := TextureRect.new()
		pix.texture = pet_texture(pet)
		pix.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pix.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pix.custom_minimum_size = Vector2(160, 120)
		if int(pet["stage"]) >= 2 and not pet_has_stage2_art(pet):
			pix.modulate = Color(1.08, 1.05, 0.85, 1.0)
		prow.add_child(pix)

	# ---- 喂养 ----
	care_body.add_child(lbl("喂养（食材按食性分肉/草/杂：喂对食性加成高，喂错只果腹）", 20, Color(1.0, 0.85, 0.4)))
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 10)
	care_body.add_child(frow)
	for fkey in ["meat", "grass", "mix"]:
		var f: Dictionary = GameData.FOODS[fkey]
		var b := btn("%s ×%d" % [String(f["name"]), State.inv(fkey)], 170)
		var key: String = fkey
		b.pressed.connect(func() -> void: _feed(key))
		frow.add_child(b)
	care_body.add_child(lbl("它的食性：%s系" % String(sp["diet"]), 15, Color(0.75, 0.8, 0.9)))

	# ---- 技能 ----
	care_body.add_child(lbl("技能（每宠 4 位：天赋＋奇遇＋技能书所学）", 20, Color(1.0, 0.85, 0.4)))
	var skill_lines: Array = ["天赋技：%s" % String(GameData.TALENTS[sp["talent"]]["name"])]
	if bool(pet.get("variant", false)):
		skill_lines.append("奇遇技：%s（变异专属·效果后续开放·不占技能位）" % String(sp["odd_skill"]))
	for sid in pet["skills"]:
		skill_lines.append("通用技：%s——%s" % [String(GameData.LEARNABLE[sid]["name"]), String(GameData.LEARNABLE[sid]["desc"])])
	care_body.add_child(lbl("\n".join(skill_lines), 16, Color(0.85, 0.9, 1.0)))
	var slots_used: int = 1 + pet["skills"].size()  # 奇遇技不占技能位
	care_body.add_child(lbl("技能书库存：%d ｜ 已用技能位 %d/4" % [State.inv("book"), slots_used], 15, Color(0.75, 0.8, 0.9)))
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	care_body.add_child(srow)
	for sid in GameData.LEARNABLE.keys():
		if pet["skills"].has(sid):
			continue
		var b := btn("学「%s」" % String(GameData.LEARNABLE[sid]["name"]), 150)
		b.disabled = State.inv("book") <= 0 or slots_used >= 4
		var key2: String = sid
		b.pressed.connect(func() -> void: _learn(key2))
		srow.add_child(b)

	# ---- 进化 ----
	care_body.add_child(lbl("二段进化（一段·本真形 → 二段·成熟形）", 20, Color(1.0, 0.85, 0.4)))
	var t: Dictionary = GameData.TIER[sp["tier"]]
	var need_lv: int = int(t["evo_lv"])
	var lines: Array = []
	var can := true
	if int(pet["stage"]) >= 2:
		lines.append("已完成二段进化。三段·觉醒形为二期内容（倾向已在记录中）。")
		can = false
	elif bool(pet.get("guide_evo", false)):
		var mat_ok_g: bool = State.inv("evo_mat") >= 20
		lines.append("首宠首日引导进化：等级/凭证豁免，仍需扣除进化材料 20（当前 %d）%s。" % [State.inv("evo_mat"), "，材料已齐" if mat_ok_g else "，材料不足"])
		can = mat_ok_g
	else:
		var lv_ok: bool = int(pet["level"]) >= need_lv
		var mat_ok: bool = State.inv("evo_mat") >= 20
		var vou_ok: bool = bool(pet.get("voucher", false))
		var mark_ok := "已达成"
		var mark_no := "未达成"
		lines.append("等级 Lv%d / 需 Lv%d %s" % [int(pet["level"]), need_lv, mark_ok if lv_ok else mark_no])
		lines.append("进化材料 %d / 20 %s（探索掉落 20%%/场，连续 4 场未掉第 5 场必得）" % [State.inv("evo_mat"), mark_ok if mat_ok else mark_no])
		lines.append("现实凭证（带它赢过一场探索）%s" % (mark_ok if vou_ok else mark_no))
		can = lv_ok and mat_ok and vou_ok
	var evo_status := lbl("\n".join(lines), 16, Color(0.85, 0.9, 1.0))
	evo_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	care_body.add_child(evo_status)
	if int(pet["stage"]) < 2:
		var eb := btn("进化！", 180)
		eb.disabled = not can
		eb.pressed.connect(_evolve)
		care_body.add_child(eb)
	var care_tail := Control.new()
	care_tail.custom_minimum_size = Vector2(0, 28)
	care_body.add_child(care_tail)

func _feed(fkey: String) -> void:
	var pet := State.active_pet()
	if pet.is_empty() or State.inv(fkey) <= 0:
		return
	State.inv_add(fkey, -1)
	var sp: Dictionary = GameData.SPECIES[pet["species"]]
	var right: bool = String(GameData.FOODS[fkey]["diet"]) == String(sp["diet"])
	var xp_gain := 6 if right else 3
	var bond_gain := 4 if right else 2
	pet["bond"] = int(pet["bond"]) + bond_gain
	pet["tendency"]["bond"] = int(pet["tendency"]["bond"]) + 1
	var msgs := State.gain_xp(pet, xp_gain)
	State.update_pet(pet)
	_refresh_top()
	_refresh_petcare()
	toast(("喂对了食性，它吃得很香！" if right else "它勉强吃了下去（食性不对）。") + " 亲密度+%d 经验+%d %s" % [bond_gain, xp_gain, " ".join(msgs)], 3.2)

func _learn(sid: String) -> void:
	var pet := State.active_pet()
	if pet.is_empty():
		return
	if State.inv("book") <= 0:
		toast("技能书不足。", 2.5)
		return
	if pet["skills"].has(sid):
		toast("已经学会了。", 2.5)
		return
	var slots_used: int = 1 + pet["skills"].size()
	if slots_used >= 4:
		toast("技能位已满。", 2.5)
		return
	if not GameData.LEARNABLE.has(sid):
		return
	State.inv_add("book", -1)
	pet["skills"].append(sid)
	State.update_pet(pet)
	_refresh_top()
	_refresh_petcare()
	toast("学会了「%s」！" % String(GameData.LEARNABLE[sid]["name"]), 3.0)

func _evolve_apply() -> bool:
	# 可无头调用：重校验条件、扣材料、清 guide_evo。UI 仪式由 _evolve 负责。
	var pet := State.active_pet()
	if pet.is_empty() or int(pet["stage"]) >= 2:
		return false
	var guide := bool(pet.get("guide_evo", false))
	var sp: Dictionary = GameData.SPECIES[pet["species"]]
	var need_lv: int = int(GameData.TIER[sp["tier"]]["evo_lv"])
	if State.inv("evo_mat") < 20:
		return false
	if not guide:
		if int(pet["level"]) < need_lv:
			return false
		if not bool(pet.get("voucher", false)):
			return false
	State.inv_add("evo_mat", -20)
	pet["guide_evo"] = false
	pet["stage"] = 2
	State.update_pet(pet)
	return true

func _evolve() -> void:
	var pet := State.active_pet()
	if pet.is_empty() or int(pet["stage"]) >= 2:
		return
	if State.inv("evo_mat") < 20:
		toast("进化材料不足（需要 20）。", 3.0)
		return
	var guide := bool(pet.get("guide_evo", false))
	if not guide:
		var sp: Dictionary = GameData.SPECIES[pet["species"]]
		var need_lv: int = int(GameData.TIER[sp["tier"]]["evo_lv"])
		if int(pet["level"]) < need_lv:
			toast("等级不足，无法进化。", 3.0)
			return
		if not bool(pet.get("voucher", false)):
			toast("需要现实凭证（带它赢过一场探索）才能进化。", 3.5)
			return
	if not _evolve_apply():
		toast("当前无法进化。", 3.0)
		return
	pet = State.active_pet()
	_refresh_top()
	# 进化仪式：前后对比卡
	if care_hero:
		care_hero.visible = false
	if care_scroll:
		care_scroll.offset_top = 56
	for ch in care_body.get_children():
		ch.queue_free()
	care_body.add_child(lbl("进化仪式", 26, Color(1.0, 0.85, 0.4)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	care_body.add_child(row)
	var coat := GameData.coat_info(pet["species"], pet["coat"])
	var before := TextureRect.new()
	before.texture = load_tex(PET_DIR + String(coat["pack"]) + ".png")
	before.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	before.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	before.custom_minimum_size = Vector2(300, 240)
	row.add_child(before)
	row.add_child(lbl("→", 40, Color(1.0, 0.85, 0.4)))
	var after := TextureRect.new()
	after.texture = pet_texture(pet)
	after.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	after.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	after.custom_minimum_size = Vector2(340, 260)
	row.add_child(after)
	var st := GameData.stats_of(pet)
	var evo_copy := lbl("%s 进化为二段·成熟形！花色、斑纹、变异与相遇档案全程继承——还是它本人，只是长大了。\n新战力 %.0f ｜ HP %d ｜ 天赋技已进阶：%s" % [String(pet["name"]), float(st["power"]), int(st["hp"]), GameData.talent_desc(String(GameData.SPECIES[pet["species"]]["talent"]), 2)], 17)
	evo_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	care_body.add_child(evo_copy)
	var back := btn("返回养成", 160)
	back.pressed.connect(_refresh_petcare)
	care_body.add_child(back)
	toast("进化完成！", 3.0)

# ================= 探索 =================
func _build_explore() -> void:
	var s := make_screen()
	screens["explore"] = s
	bg_image(s, "BG-01")
	var back := btn("← 返回小屋", 150)
	back.position = Vector2(20, 8)
	back.pressed.connect(func() -> void: show_screen("home"))
	s.add_child(back)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 60
	v.offset_right = -60
	v.offset_top = 60
	v.offset_bottom = -24
	v.add_theme_constant_override("separation", 12)
	s.add_child(v)
	v.add_child(lbl("探索（章节按现实生境分；野怪为 NPC 动物，击败只是赶跑，不见血）", 22, Color(1.0, 0.85, 0.4)))
	for ch in GameData.CHAPTERS:
		var p := panel_box(v, Vector2.ZERO, Vector2(900, 130))
		var pv := VBoxContainer.new()
		p.add_child(pv)
		pv.add_child(lbl("%s（野怪约 Lv%d 起）" % [String(ch["name"]), int(ch["base_lv"])], 20))
		pv.add_child(lbl(String(ch["desc"]) + " 出没：" + "、".join(_wild_names(ch)), 15, Color(0.8, 0.85, 0.95)))
		var b := btn("进入探索", 160)
		var chid: String = ch["id"]
		b.pressed.connect(func() -> void: _start_battle(chid))
		pv.add_child(b)
	v.add_child(lbl("溪流湿地章节为二期内容。体力制阶段 B 起启用，本验证版不启用。", 14, Color(0.65, 0.7, 0.8)))

func _wild_names(ch: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for w in ch["wild"]:
		out.append(String(GameData.SPECIES[w]["name"]))
	return out

# ================= 战斗 =================
var bt_bg: TextureRect
var bt_enemy_tex: TextureRect
var bt_pet_tex: TextureRect
var bt_enemy_hp: ProgressBar
var bt_pet_hp: ProgressBar
var bt_enemy_name: Label
var bt_pet_name: Label
var bt_log: Label
var bt_log_scroll: ScrollContainer
var bt_end_btn: Button
var bt_aid_btn: Button
var bt_swap_btn: Button
var bt_flee_btn: Button
var bt_pause_btn: Button
var bt_pet_hp_lbl: Label
var bt_enemy_hp_lbl: Label
var bt_timer: Timer
var bt_log_lines: Array = []
var bt_auto_paused: bool = false
var _bt_log_scroll_gen: int = 0
var bt_layout: VBoxContainer
var bt_enemy_info: VBoxContainer
var bt_pet_info: VBoxContainer
var bt_actions_grid: GridContainer

func _build_battle() -> void:
	var s := make_screen()
	screens["battle"] = s
	bt_bg = TextureRect.new()
	bt_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bt_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bt_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	s.add_child(bt_bg)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 40
	v.offset_right = -40
	v.offset_top = 12
	v.offset_bottom = -16
	v.add_theme_constant_override("separation", 8)
	s.add_child(v)
	bt_layout = v
	# 敌方
	var erow := HBoxContainer.new()
	v.add_child(erow)
	var einfo := VBoxContainer.new()
	bt_enemy_info = einfo
	einfo.custom_minimum_size.x = 460
	erow.add_child(einfo)
	bt_enemy_name = lbl("", 19, Color(1.0, 0.8, 0.7))
	einfo.add_child(bt_enemy_name)
	bt_enemy_hp = ProgressBar.new()
	bt_enemy_hp.custom_minimum_size = Vector2(420, 22)
	bt_enemy_hp.show_percentage = false
	einfo.add_child(bt_enemy_hp)
	bt_enemy_hp_lbl = lbl("", 15, Color(0.95, 0.9, 0.85))
	einfo.add_child(bt_enemy_hp_lbl)
	bt_enemy_tex = TextureRect.new()
	bt_enemy_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bt_enemy_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bt_enemy_tex.custom_minimum_size = Vector2(300, 210)
	bt_enemy_tex.flip_h = true
	erow.add_child(bt_enemy_tex)
	# 我方
	var prow := HBoxContainer.new()
	v.add_child(prow)
	bt_pet_tex = TextureRect.new()
	bt_pet_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bt_pet_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bt_pet_tex.custom_minimum_size = Vector2(300, 210)
	prow.add_child(bt_pet_tex)
	var pinfo := VBoxContainer.new()
	bt_pet_info = pinfo
	pinfo.custom_minimum_size.x = 460
	prow.add_child(pinfo)
	bt_pet_name = lbl("", 19, Color(0.8, 1.0, 0.85))
	pinfo.add_child(bt_pet_name)
	bt_pet_hp = ProgressBar.new()
	bt_pet_hp.custom_minimum_size = Vector2(420, 22)
	bt_pet_hp.show_percentage = false
	pinfo.add_child(bt_pet_hp)
	bt_pet_hp_lbl = lbl("", 15, Color(0.85, 1.0, 0.9))
	pinfo.add_child(bt_pet_hp_lbl)
	# 日志：可滚动，结算/掉落行始终能看到；高度随剩余空间伸展，但不侵占底部操作区
	var lp := panel_box(v, Vector2.ZERO, Vector2(1100, 170))
	lp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lp.custom_minimum_size = Vector2(0, 120)
	bt_log_scroll = ScrollContainer.new()
	bt_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bt_log_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bt_log_scroll.resized.connect(_battle_fit_log)
	lp.add_child(bt_log_scroll)
	bt_log = lbl("", 16, Color(0.9, 0.93, 1.0))
	bt_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bt_log_scroll.add_child(bt_log)
	# Actions reserve their own bottom area. The terminal action replaces this
	# grid instead of becoming a fifth button beyond the right edge.
	var orow := GridContainer.new()
	bt_actions_grid = orow
	orow.columns = 4
	orow.add_theme_constant_override("h_separation", 12)
	orow.add_theme_constant_override("v_separation", 12)
	orow.custom_minimum_size.y = 48
	orow.size_flags_vertical = Control.SIZE_SHRINK_END
	orow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(orow)
	bt_aid_btn = btn("援护技（伙伴协助/治疗）", 300)
	bt_aid_btn.tooltip_text = "伙伴协助 / 治疗"
	bt_aid_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_aid_btn.pressed.connect(_battle_aid)
	orow.add_child(bt_aid_btn)
	bt_swap_btn = btn("替换伙伴", 160)
	bt_swap_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_swap_btn.pressed.connect(_battle_swap_menu)
	orow.add_child(bt_swap_btn)
	bt_flee_btn = btn("撤退", 120)
	bt_flee_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_flee_btn.pressed.connect(_battle_flee)
	orow.add_child(bt_flee_btn)
	bt_pause_btn = btn("暂停自动", 160)
	bt_pause_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_pause_btn.pressed.connect(_battle_toggle_pause)
	orow.add_child(bt_pause_btn)
	bt_end_btn = btn("返回探索", 160)
	bt_end_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_end_btn.visible = false
	bt_end_btn.pressed.connect(func() -> void:
		bt_end_btn.visible = false
		show_screen("explore"))
	v.add_child(bt_end_btn)
	bt_timer = Timer.new()
	bt_timer.wait_time = 2.4
	bt_timer.timeout.connect(_battle_round)
	add_child(bt_timer)


func _apply_battle_layout() -> void:
	if bt_layout == null:
		return
	bt_layout.offset_left = 24 if _portrait_mode else 40
	bt_layout.offset_right = -24 if _portrait_mode else -40
	bt_enemy_info.custom_minimum_size.x = 0 if _portrait_mode else 460
	bt_pet_info.custom_minimum_size.x = 0 if _portrait_mode else 460
	bt_enemy_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_pet_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for texture in [bt_enemy_tex, bt_pet_tex]:
		texture.custom_minimum_size = Vector2(220, 180) if _portrait_mode else Vector2(300, 210)
	for hp in [bt_enemy_hp, bt_pet_hp]:
		hp.custom_minimum_size = Vector2(0, 24) if _portrait_mode else Vector2(420, 22)
	bt_actions_grid.columns = 2 if _portrait_mode else 4
	bt_aid_btn.custom_minimum_size.x = 0 if _portrait_mode else 300
	var aid_cd := int(battle.get("aid_cd", 0))
	bt_aid_btn.text = "援护技（冷却 %d）" % aid_cd if aid_cd > 0 else ("援护技（治疗）" if _portrait_mode else "援护技（伙伴协助/治疗）")
	_style_mobile_controls(screens["battle"])
	_battle_fit_log()

func _mk_combatant(pet: Dictionary, is_enemy: bool, lv: int, floatval: float) -> Dictionary:
	var tmp := pet.duplicate(true)
	tmp["level"] = lv
	tmp["float"] = floatval
	var st := GameData.stats_of(tmp)
	return {
		"pet": pet, "is_enemy": is_enemy, "hp": int(st["hp"]), "max_hp": int(st["hp"]),
		"shield": 0, "st": st, "aid_cd": 0, "heal_cd": 0, "atk_count": 0, "name": "",
	}

func _start_battle(chid: String) -> void:
	var pet := State.active_pet()
	if pet.is_empty():
		toast("先收服一只伙伴再来探索吧。", 3.0)
		return
	var ch: Dictionary = {}
	for c in GameData.CHAPTERS:
		if c["id"] == chid:
			ch = c
	if ch.is_empty():
		return
	var wild: Array = ch["wild"]
	var esp: String = String(wild[rng.randi_range(0, wild.size() - 1)])
	var main_lv: int = int(pet["level"])
	var e_lv: int = clampi(maxi(int(ch["base_lv"]), int(round((float(ch["base_lv"]) + float(main_lv)) / 2.0))) + rng.randi_range(0, 1), 1, 30)
	var ecoats: Array = GameData.COATS[esp]
	var ecoat: Dictionary = ecoats[rng.randi_range(0, ecoats.size() - 1)]
	var epet: Dictionary = {
		"id": "wild", "species": esp, "coat": String(ecoat["slug"]), "name": "野生的" + String(GameData.SPECIES[esp]["name"]),
		"level": e_lv, "xp": 0, "float": clampf(rng.randf_range(0.95, 1.05), 0.85, 1.15), "variant": false,
		"stage": 1, "bond": 0, "skills": [], "photo": "", "photo_kind": "wild",
		"voucher": false, "guide_evo": false, "battles": 0, "tendency": {"wild": 0, "spirit": 0, "bond": 0}, "met_date": "",
	}
	var me_c := _mk_combatant(pet, false, int(pet["level"]), float(pet["float"]))
	me_c["name"] = String(pet["name"])
	battle = {
		"chapter": ch, "me": me_c,
		"foe": _mk_combatant(epet, true, e_lv, float(epet["float"])),
		"round": 0, "over": false, "aid_cd": 0, "swap_cd": 0,
		"partners": _partner_pets(String(pet["id"])),
		"roster": {},  # pet_id -> 本场战斗态（HP/护盾/冷却/攻击计数）
	}
	battle["roster"][String(pet["id"])] = me_c
	battle["foe"]["name"] = String(epet["name"]) + " Lv" + str(e_lv)
	# 泡泡盾天赋
	if String(GameData.SPECIES[pet["species"]]["talent"]) == "paodun":
		battle["me"]["shield"] = int(round(float(battle["me"]["max_hp"]) * 0.2))
	if String(GameData.SPECIES[esp]["talent"]) == "paodun":
		battle["foe"]["shield"] = int(round(float(battle["foe"]["max_hp"]) * 0.2))
	bt_bg.texture = load_tex(BG_DIR + String(ch["bg"]) + ".webp")
	bt_pet_tex.texture = pet_texture(pet)
	bt_enemy_tex.texture = load_tex(PET_DIR + String(ecoat["pack"]) + ".png")
	bt_auto_paused = false
	if bt_end_btn:
		bt_end_btn.visible = false
	if bt_pause_btn:
		bt_pause_btn.text = "暂停自动"
		bt_pause_btn.disabled = false
	bt_log_lines = ["在%s遇到了%s！战斗会自动推进，但节奏已放慢。你可以随时点「暂停自动」再使用援护技、替换伙伴或撤退。" % [String(ch["name"]), String(epet["name"])]]
	_battle_sync_ui()
	show_screen("battle")
	bt_timer.start()

func _partner_pets(exclude_id: String) -> Array:
	var out: Array = []
	for p in State.pets():
		if p["id"] != exclude_id:
			out.append(p)
	return out

func _battle_sync_ui() -> void:
	if battle.is_empty():
		return
	if bt_pet_name == null or bt_enemy_name == null:
		return
	var me: Dictionary = battle["me"]
	var foe: Dictionary = battle["foe"]
	bt_pet_name.text = "%s Lv%d（护盾 %d）" % [String(me["name"]), int(me["pet"]["level"]), int(me["shield"])]
	bt_enemy_name.text = String(foe["name"])
	bt_pet_hp.max_value = me["max_hp"]
	bt_pet_hp.value = me["hp"]
	bt_enemy_hp.max_value = foe["max_hp"]
	bt_enemy_hp.value = foe["hp"]
	if bt_pet_hp_lbl:
		bt_pet_hp_lbl.text = "HP %d / %d" % [int(me["hp"]), int(me["max_hp"])]
	if bt_enemy_hp_lbl:
		bt_enemy_hp_lbl.text = "HP %d / %d" % [int(foe["hp"]), int(foe["max_hp"])]
	bt_log.text = "\n".join(bt_log_lines)
	_battle_fit_log()
	call_deferred("_battle_scroll_log")
	var over: bool = bool(battle.get("over", false))
	bt_aid_btn.disabled = int(battle.get("aid_cd", 0)) > 0 or over
	bt_aid_btn.text = "援护技（冷却 %d）" % int(battle["aid_cd"]) if int(battle.get("aid_cd", 0)) > 0 else ("援护技（治疗）" if _portrait_mode else "援护技（伙伴协助/治疗）")
	var swap_cd := int(battle.get("swap_cd", 0))
	if bt_swap_btn:
		bt_swap_btn.disabled = over or battle["partners"].is_empty() or swap_cd > 0
		bt_swap_btn.text = ("替换冷却 %d" % swap_cd) if swap_cd > 0 else "替换伙伴"
	bt_flee_btn.disabled = over
	if bt_pause_btn:
		bt_pause_btn.disabled = over
		bt_pause_btn.text = "继续自动" if bt_auto_paused and not over else "暂停自动"
	bt_actions_grid.visible = not over
	bt_end_btn.visible = over

func _blog(line: String) -> void:
	bt_log_lines.append(line)

func _battle_fit_log() -> void:
	if bt_log == null or bt_log_scroll == null:
		return
	# Let ScrollContainer allocate the wrapping label's current width. Saving
	# yesterday's width as a minimum prevents the parent shrinking on rotation.
	bt_log.custom_minimum_size.x = 0

func _battle_scroll_log() -> void:
	# 等文本布局完成后再滚到底；只 deferred 一次时 max_value 往往还是旧值
	_bt_log_scroll_gen += 1
	var gen := _bt_log_scroll_gen
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if gen != _bt_log_scroll_gen or bt_log_scroll == null:
		return
	_battle_fit_log()
	await get_tree().process_frame
	if gen != _bt_log_scroll_gen or bt_log_scroll == null:
		return
	_battle_fit_log()
	var bar := bt_log_scroll.get_v_scroll_bar()
	if bar == null:
		return
	# Godot 4 可滚动上限是 max_value - page（page 为可视高度）
	var max_scroll := int(round(bar.max_value - bar.page))
	if max_scroll < 0:
		max_scroll = 0
	bt_log_scroll.scroll_vertical = max_scroll

func _dmg_calc(att: Dictionary, def: Dictionary) -> Dictionary:
	var ast: Dictionary = att["st"]
	var dst: Dictionary = def["st"]
	var ap: Dictionary = att["pet"]
	var dp: Dictionary = def["pet"]
	# 闪避：灵巧差 + 天赋/被动
	var dodge: float = clampf((float(dst["agi"]) - float(ast["agi"])) * 0.004, -0.05, 0.15)
	var dtalent: String = String(GameData.SPECIES[dp["species"]]["talent"])
	if dtalent == "jifeng": dodge += 0.15
	elif dtalent == "guichao": dodge += 0.10
	elif dtalent == "jipao": dodge += 0.20
	if dp["skills"].has("jifengshan"): dodge += 0.15
	if rng.randf() < dodge:
		return {"miss": true, "dmg": 0, "crit": false}
	var dmg: float = float(ast["str"]) * 1.15 * rng.randf_range(0.9, 1.1) - float(dst["con"]) * 0.25
	var atalent: String = String(GameData.SPECIES[ap["species"]]["talent"])
	if atalent == "yuelang":
		dmg *= 1.16 if int(ap["stage"]) >= 2 else 1.10
	if ap["skills"].has("guwu"):
		dmg *= 1.15
	var crit := false
	if atalent == "tantiao" and rng.randf() < 0.20:
		crit = true
		dmg *= 1.5
	# 防御减伤
	var reduce := 0.0
	if dtalent == "tieqiao":
		reduce += 0.32 if int(dp["stage"]) >= 2 else 0.25
	if dp["skills"].has("tiebi"):
		reduce += 0.15
	dmg *= (1.0 - clampf(reduce, 0.0, 0.6))
	return {"miss": false, "dmg": maxi(2, int(round(dmg))), "crit": crit}

func _apply_hit(att: Dictionary, def: Dictionary, tex: TextureRect) -> void:
	var r := _dmg_calc(att, def)
	if bool(r["miss"]):
		_blog("%s 的攻击被 %s 闪开了！" % [String(att["name"]), String(def["name"])])
		return
	var dmg: int = int(r["dmg"])
	if int(def["shield"]) > 0:
		var absorbed: int = mini(int(def["shield"]), dmg)
		def["shield"] = int(def["shield"]) - absorbed
		dmg -= absorbed
		if absorbed > 0:
			_blog("泡泡盾吸收了 %d 点伤害。" % absorbed)
	def["hp"] = maxi(0, int(def["hp"]) - dmg)
	_blog("%s 命中 %s，造成 %d 点伤害%s。" % [String(att["name"]), String(def["name"]), dmg, "（暴击！）" if bool(r["crit"]) else ""])
	# 受击位移表现（程序位移，GDD 第六章）
	var tw := create_tween()
	var ox := tex.position.x
	tw.tween_property(tex, "position:x", ox + (14.0 if not bool(def["is_enemy"]) else -14.0), 0.07)
	tw.tween_property(tex, "position:x", ox, 0.12)
	# 天赋连击
	var ap: Dictionary = att["pet"]
	if String(GameData.SPECIES[ap["species"]]["talent"]) == "lianji" and int(def["hp"]) > 0:
		var chance := 0.35 if int(ap["stage"]) >= 2 else 0.25
		if rng.randf() < chance:
			var r2 := _dmg_calc(att, def)
			if not bool(r2["miss"]):
				var d2: int = int(round(float(r2["dmg"]) * 0.6))
				def["hp"] = maxi(0, int(def["hp"]) - d2)
				_blog("连击！追加一击 %d 点。" % d2)

func _battle_round() -> void:
	if battle.is_empty() or bool(battle["over"]):
		return
	battle["round"] = int(battle["round"]) + 1
	if int(battle["aid_cd"]) > 0:
		battle["aid_cd"] = int(battle["aid_cd"]) - 1
	if int(battle.get("swap_cd", 0)) > 0:
		battle["swap_cd"] = int(battle["swap_cd"]) - 1
	var me: Dictionary = battle["me"]
	var foe: Dictionary = battle["foe"]
	# 治愈术自动触发
	for c in [me, foe]:
		var cp: Dictionary = c["pet"]
		if cp["skills"].has("zhiyu") and int(c["hp"]) > 0 and float(c["hp"]) < float(c["max_hp"]) * 0.4 and int(c["heal_cd"]) <= 0:
			var heal: int = int(round(float(c["max_hp"]) * 0.25))
			c["hp"] = mini(int(c["max_hp"]), int(c["hp"]) + heal)
			c["heal_cd"] = 4
			_blog("%s 的治愈术发动，回复 %d 点生命。" % [String(c["name"]), heal])
		if int(c["heal_cd"]) > 0:
			c["heal_cd"] = int(c["heal_cd"]) - 1
	# 先手：疾风天赋或灵巧高者
	var me_first: bool = float(me["st"]["agi"]) >= float(foe["st"]["agi"]) or String(GameData.SPECIES[me["pet"]["species"]]["talent"]) == "jifeng"
	var order: Array = [me, foe] if me_first else [foe, me]
	for att in order:
		var def: Dictionary = foe if att == me else me
		if int(att["hp"]) <= 0 or int(def["hp"]) <= 0:
			continue
		att["atk_count"] = int(att["atk_count"]) + 1
		# 猛咬：每 3 次攻击重击
		if att["pet"]["skills"].has("mengyao") and int(att["atk_count"]) % 3 == 0:
			var save_st: Dictionary = att["st"]
			var boosted: Dictionary = save_st.duplicate()
			boosted["str"] = float(boosted["str"]) * 1.4
			att["st"] = boosted
			_apply_hit(att, def, bt_enemy_tex if bool(def["is_enemy"]) else bt_pet_tex)
			att["st"] = save_st
			_blog("（猛咬重击！）")
		else:
			_apply_hit(att, def, bt_enemy_tex if bool(def["is_enemy"]) else bt_pet_tex)
	# 伙伴自动援护（概率受亲密度阶梯影响）
	if int(foe["hp"]) > 0 and int(me["hp"]) > 0:
		for pp in battle["partners"]:
			var bs := GameData.bond_stage_of(int(pp["bond"]))
			if rng.randf() < 0.22 + 0.08 * bs:
				var pst := GameData.stats_of(pp)
				var dmg: int = maxi(2, int(round(float(pst["str"]) * 0.5 * rng.randf_range(0.9, 1.1))))
				foe["hp"] = maxi(0, int(foe["hp"]) - dmg)
				_blog("伙伴 %s 援护攻击，造成 %d 点！" % [String(pp["name"]), dmg])
				break
	_battle_sync_ui()
	if int(foe["hp"]) <= 0:
		_battle_win()
	elif int(me["hp"]) <= 0:
		_battle_lose()

func _battle_toggle_pause() -> void:
	if battle.is_empty() or bool(battle.get("over", false)):
		return
	bt_auto_paused = not bt_auto_paused
	if bt_auto_paused:
		bt_timer.stop()
		_blog("已暂停自动推进，你可以手动使用援护、替换或撤退。")
	else:
		_blog("继续自动推进。")
		bt_timer.start()
	_battle_sync_ui()

func _battle_aid() -> void:
	if battle.is_empty() or bool(battle["over"]) or int(battle["aid_cd"]) > 0:
		return
	battle["aid_cd"] = 4
	var me: Dictionary = battle["me"]
	var foe: Dictionary = battle["foe"]
	if battle["partners"].is_empty():
		# 无伙伴时：自援护（小治疗）
		var heal: int = int(round(float(me["max_hp"]) * 0.15))
		me["hp"] = mini(int(me["max_hp"]), int(me["hp"]) + heal)
		_blog("你为 %s 鼓劲，回复 %d 点生命。" % [String(me["name"]), heal])
	else:
		var pp: Dictionary = battle["partners"][0]
		for cand in battle["partners"]:
			if int(cand["bond"]) > int(pp["bond"]):
				pp = cand
		if float(me["hp"]) < float(me["max_hp"]) * 0.4:
			var heal2: int = int(round(float(me["max_hp"]) * 0.25))
			if String(GameData.SPECIES[pp["species"]]["talent"]) == "shouhu":
				heal2 = int(round(float(heal2) * 1.5))
			me["hp"] = mini(int(me["max_hp"]), int(me["hp"]) + heal2)
			_blog("援护！%s 为 %s 治疗，回复 %d 点。" % [String(pp["name"]), String(me["name"]), heal2])
		else:
			var pst := GameData.stats_of(pp)
			var dmg: int = maxi(2, int(round(float(pst["str"]) * 0.8 * rng.randf_range(0.9, 1.1))))
			foe["hp"] = maxi(0, int(foe["hp"]) - dmg)
			_blog("援护！%s 全力协助攻击，造成 %d 点！" % [String(pp["name"]), dmg])
	_battle_sync_ui()
	if int(foe["hp"]) <= 0:
		_battle_win()

func _battle_store_me() -> void:
	if battle.is_empty():
		return
	var me: Dictionary = battle["me"]
	var pid := String(me["pet"]["id"])
	battle["roster"][pid] = me

func _battle_combatant_for(pet: Dictionary) -> Dictionary:
	var pid := String(pet["id"])
	if battle["roster"].has(pid):
		var kept: Dictionary = battle["roster"][pid]
		# 用最新宠物档案刷新嵌套 pet，但保留本场 HP/护盾/冷却/攻击计数
		kept["pet"] = pet
		kept["name"] = String(pet["name"])
		return kept
	var c := _mk_combatant(pet, false, int(pet["level"]), float(pet["float"]))
	c["name"] = String(pet["name"])
	if String(GameData.SPECIES[pet["species"]]["talent"]) == "paodun":
		c["shield"] = int(round(float(c["max_hp"]) * 0.2))
	battle["roster"][pid] = c
	return c

func _battle_apply_swap(np: Dictionary) -> void:
	var me_pet: Dictionary = battle["me"]["pet"]
	_battle_store_me()
	battle["me"] = _battle_combatant_for(np)
	# 其余伙伴按「未出战」列出，保证第三只也能上场（不再总把旧主角插回队头导致卡死）
	var new_partners: Array = []
	for p in State.pets():
		if String(p["id"]) != String(np["id"]):
			new_partners.append(p)
	battle["partners"] = new_partners
	battle["swap_cd"] = 3
	if bt_pet_tex:
		bt_pet_tex.texture = pet_texture(np)
	_blog("替换！%s 上场（%s 回到辅助位，保留各自本场状态）。" % [String(np["name"]), String(me_pet["name"])])
	_battle_sync_ui()
	_publish_qa_hook()

func _battle_hide_swap_picker() -> void:
	if bt_swap_layer and is_instance_valid(bt_swap_layer):
		bt_swap_layer.queue_free()
	bt_swap_layer = null

func _battle_swap_menu() -> void:
	if battle.is_empty() or bool(battle["over"]):
		return
	if int(battle.get("swap_cd", 0)) > 0:
		toast("替换冷却中（%d 回合）。" % int(battle["swap_cd"]), 2.5)
		return
	var others: Array = battle["partners"]
	if others.is_empty():
		return
	bt_timer.stop()
	_battle_hide_swap_picker()
	# 一只时直接换；多只时弹出明确选宠
	if others.size() == 1:
		_battle_apply_swap(others[0])
		if not bt_auto_paused and not bool(battle.get("over", false)):
			bt_timer.start()
		return
	bt_swap_layer = Control.new()
	bt_swap_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	bt_swap_layer.z_index = 40
	add_child(bt_swap_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	bt_swap_layer.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.offset_left = -220
	box.offset_right = 220
	box.offset_top = -160
	box.offset_bottom = 160
	box.add_theme_constant_override("separation", 10)
	bt_swap_layer.add_child(box)
	box.add_child(lbl("选择上场伙伴", 22, Color(1.0, 0.85, 0.4)))
	for o in others:
		var pet: Dictionary = o
		var b := btn("%s  Lv%d" % [String(pet["name"]), int(pet["level"])], 360)
		var pid := String(pet["id"])
		b.pressed.connect(func() -> void:
			var target := State.get_pet(pid)
			_battle_hide_swap_picker()
			if not target.is_empty():
				_battle_apply_swap(target)
			if not bt_auto_paused and not bool(battle.get("over", false)):
				bt_timer.start())
		box.add_child(b)
	var cancel := btn("取消", 160)
	cancel.pressed.connect(func() -> void:
		_battle_hide_swap_picker()
		if not bt_auto_paused and not bool(battle.get("over", false)):
			bt_timer.start())
	box.add_child(cancel)

func _battle_flee() -> void:
	if battle.is_empty():
		return
	bt_timer.stop()
	battle["over"] = true
	toast("撤退了。战败与撤退都不会有资产损失。", 3.0)
	show_screen("explore")

func _battle_win() -> void:
	bt_timer.stop()
	battle["over"] = true
	var pet := State.get_pet(String(battle["me"]["pet"]["id"]))
	var foe_lv: int = int(battle["foe"]["pet"]["level"])
	State.data["battles"] = int(State.data["battles"]) + 1
	State.data["battles_won"] = int(State.data["battles_won"]) + 1
	# 经验与亲密度
	var xp_gain: int = 16 + foe_lv * 2
	var msgs := State.gain_xp(pet, xp_gain)
	pet["bond"] = int(pet["bond"]) + 3
	pet["battles"] = int(pet.get("battles", 0)) + 1
	pet["voucher"] = true  # 到对应生境实地探索获胜 = 现实凭证（演示口径）
	pet["tendency"]["wild"] = int(pet["tendency"]["wild"]) + 1
	pet["tendency"]["spirit"] = int(pet["tendency"]["spirit"]) + 1
	State.update_pet(pet)
	# 掉落（GDD 第七章：食材期望 0.5–0.6/场；进化材料 20%＋4 场保底；技能书 8%＋30 场保底）
	var drops: Array = []
	if rng.randf() < 0.55:
		var fk: String = ["meat", "grass", "mix"][rng.randi_range(0, 2)]
		State.inv_add(fk, 1)
		drops.append(String(GameData.FOODS[fk]["name"]) + "×1")
	var pity: Dictionary = State.data["pity"]
	if rng.randf() < 0.20 or int(pity["mat_miss"]) >= 4:
		State.inv_add("evo_mat", 1)
		pity["mat_miss"] = 0
		drops.append("进化材料×1")
	else:
		pity["mat_miss"] = int(pity["mat_miss"]) + 1
	if rng.randf() < 0.08 or int(pity["book_miss"]) >= 30:
		State.inv_add("book", 1)
		pity["book_miss"] = 0
		drops.append("技能书×1")
	else:
		pity["book_miss"] = int(pity["book_miss"]) + 1
	State.data["pity"] = pity
	State.save_game()
	_refresh_top()
	_blog("胜利！%s 获得经验 %d。掉落：%s %s" % [String(pet["name"]), xp_gain, "、".join(drops) if drops.size() > 0 else "无", " ".join(msgs)])
	_battle_sync_ui()
	toast("战斗胜利！回小屋看看伙伴，或继续探索。", 3.5)
	if bt_end_btn:
		bt_end_btn.visible = true

func _battle_lose() -> void:
	bt_timer.stop()
	battle["over"] = true
	var pet := State.get_pet(String(battle["me"]["pet"]["id"]))
	State.data["battles"] = int(State.data["battles"]) + 1
	State.gain_xp(pet, 4)
	pet["battles"] = int(pet.get("battles", 0)) + 1
	State.update_pet(pet)
	_blog("败下阵来……但伙伴不会死亡、不会消失，喂点东西再来就好。安慰经验 +4。")
	_battle_sync_ui()
	if bt_end_btn:
		bt_end_btn.visible = true

# ================= 图鉴 =================
var dex_body: VBoxContainer
var dex_scroll: ScrollContainer
var dex_grids: Array[GridContainer] = []

func _build_dex() -> void:
	var s := make_screen()
	screens["dex"] = s
	bg_image(s, "BG-02")
	var back := btn("← 返回小屋", 150)
	back.position = Vector2(20, 8)
	back.pressed.connect(func() -> void: show_screen("home"))
	s.add_child(back)
	var scroll := ScrollContainer.new()
	dex_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = 40
	scroll.offset_right = -40
	scroll.offset_top = 56
	scroll.offset_bottom = -16
	s.add_child(scroll)
	dex_body = VBoxContainer.new()
	dex_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dex_body.add_theme_constant_override("separation", 8)
	scroll.add_child(dex_body)
	scroll.resized.connect(_update_dex_columns)


func _apply_dex_layout() -> void:
	if dex_scroll == null:
		return
	dex_scroll.offset_left = 24 if _portrait_mode else 40
	dex_scroll.offset_right = -24 if _portrait_mode else -40
	dex_scroll.offset_top = 112 if _portrait_mode else 56
	_style_mobile_controls(screens["dex"])
	call_deferred("_update_dex_columns")


func _update_dex_columns() -> void:
	if dex_scroll == null:
		return
	var width := maxf(dex_scroll.size.x - dex_scroll.get_v_scroll_bar().get_combined_minimum_size().x, 1.0)
	var preferred := 280.0 if _portrait_mode else 240.0
	var columns := clampi(int(floor((width + 12.0) / (preferred + 12.0))), 1, 4)
	for grid in dex_grids:
		if is_instance_valid(grid):
			grid.columns = columns

func _refresh_dex() -> void:
	if dex_body == null:
		return
	for ch in dex_body.get_children():
		dex_body.remove_child(ch)
		ch.queue_free()
	dex_grids.clear()
	dex_body.add_child(lbl("图鉴 · 身边册（按梯度陈列、花色分格、变异专区）", 22, Color(1.0, 0.85, 0.4)))
	var dex: Dictionary = State.data.get("dex", {})
	var got := 0
	var total := 0
	for sid in GameData.SPECIES.keys():
		var sp: Dictionary = GameData.SPECIES[sid]
		dex_body.add_child(lbl("%s（%s 级）" % [String(sp["name"]), String(sp["tier"])], 18, Color(0.95, 0.96, 1.0)))
		var grid := GridContainer.new()
		dex_grids.append(grid)
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 6)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for c in GameData.COATS[sid]:
			total += 1
			var key: String = sid + ":" + String(c["slug"])
			var cell: Label
			if dex.has(key):
				got += 1
				cell = lbl("✓ %s" % String(c["name"]), 16, Color(0.85, 1.0, 0.8))
			else:
				cell = lbl("%s（未收服）" % String(c["name"]), 16, Color(0.85, 0.88, 0.95))
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.custom_minimum_size = Vector2.ZERO
			grid.add_child(cell)
		dex_body.add_child(grid)
	dex_body.add_child(lbl("已点亮 %d / %d 格" % [got, total], 17, Color(1.0, 0.9, 0.55)))
	# 变异专区（无变异时也保留标题，避免标题空许）
	var vars: Array = []
	for p in State.pets():
		if bool(p.get("variant", false)):
			vars.append("%s（%s · S 级邂逅 · %s 相遇）" % [String(p["name"]), String(GameData.SPECIES[p["species"]]["name"]), String(p.get("met_date", ""))])
	dex_body.add_child(lbl("变异专区", 20, Color(1.0, 0.7, 0.85)))
	if vars.size() > 0:
		dex_body.add_child(lbl("\n".join(vars), 16, Color(1.0, 0.85, 0.9)))
	else:
		dex_body.add_child(lbl("暂无变异个体。", 16, Color(0.8, 0.75, 0.85)))
	# 我的伙伴一览（含相遇档案）
	dex_body.add_child(lbl("我的伙伴", 20, Color(1.0, 0.85, 0.4)))
	for p in State.pets():
		dex_body.add_child(lbl("%s · %s Lv%d · 相遇 %s · 出战 %d 场" % [
			pet_display_name(p), String(GameData.SPECIES[p["species"]]["name"]), int(p["level"]),
			String(p.get("met_date", "")), int(p.get("battles", 0))], 16, Color(0.9, 0.93, 1.0)))
	_apply_dex_layout()

# ================= 生境委托 =================
var com_body: VBoxContainer

func _build_commission() -> void:
	var s := make_screen()
	screens["commission"] = s
	bg_image(s, "BG-03")
	var back := btn("← 返回小屋", 150)
	back.position = Vector2(20, 8)
	back.pressed.connect(func() -> void: show_screen("home"))
	s.add_child(back)
	com_body = VBoxContainer.new()
	com_body.set_anchors_preset(Control.PRESET_FULL_RECT)
	com_body.offset_left = 60
	com_body.offset_right = -60
	com_body.offset_top = 60
	com_body.offset_bottom = -24
	com_body.add_theme_constant_override("separation", 10)
	s.add_child(com_body)

func _refresh_commission() -> void:
	if com_body == null:
		return
	for ch in com_body.get_children():
		ch.queue_free()
	var c := State.ensure_commission()
	var def: Dictionary = GameData.COMMISSIONS[int(c["idx"])]
	com_body.add_child(lbl("生境委托（游戏层派发的现实拍摄目标）", 24, Color(1.0, 0.85, 0.4)))
	com_body.add_child(lbl("今日委托：%s" % String(def["text"]), 19))
	var how := lbl("完成方式：在现实里拍到符合条件的动物并在「收服」里完成收服（样本库选图同样计打卡）。判定只比对物种标签或生态位，不采精确坐标。完不成没有惩罚，只是拿不到当天的奖励。", 15, Color(0.8, 0.85, 0.95))
	how.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	com_body.add_child(how)
	var status := "未完成"
	if bool(c.get("claimed", false)):
		status = "已完成并领取奖励"
	elif bool(c.get("done", false)):
		status = "已达成，待领取"
	com_body.add_child(lbl("状态：%s" % status, 17, Color(1.0, 0.9, 0.55)))
	var claim := btn("领取奖励（进化材料 +2 · 出战伙伴亲密度 +10）", 460)
	claim.disabled = not (bool(c.get("done", false)) and not bool(c.get("claimed", false)))
	claim.pressed.connect(func() -> void:
		var cc := State.ensure_commission()
		if String(cc.get("date", "")) != State.today_str():
			toast("委托日期已变更，请刷新后再领。", 3.5)
			_refresh_commission()
			return
		if not bool(cc.get("done", false)) or bool(cc.get("claimed", false)):
			toast("当前没有可领取的委托奖励。", 3.0)
			_refresh_commission()
			return
		cc["claimed"] = true
		State.data["commission"] = cc
		State.inv_add("evo_mat", 2)
		var pet := State.active_pet()
		if not pet.is_empty():
			pet["bond"] = int(pet["bond"]) + 10
			pet["tendency"]["spirit"] = int(pet["tendency"]["spirit"]) + 1
			State.update_pet(pet)
		State.save_game()
		_refresh_top()
		_refresh_commission()
		toast("委托奖励已领取！", 3.0))
	com_body.add_child(claim)
	var next_idx: int = int(c.get("next_idx", State.commission_idx_for_date(State.tomorrow_str())))
	var next_def: Dictionary = GameData.COMMISSIONS[next_idx % GameData.COMMISSIONS.size()]
	com_body.add_child(lbl("明日约定（与次日生成共用日期函数）：%s" % String(next_def["text"]), 16, Color(0.75, 0.85, 0.75)))
	com_body.add_child(lbl("每日探索目标（纯游戏内，可选）：赢 1 场探索战斗 / 喂食 1 次——只做提醒，不与任何惩罚挂钩。", 14, Color(0.65, 0.7, 0.8)))

func _fit_image_long_edge(img: Image, max_side: int) -> void:
	# 按比例缩放，长边不超过 max_side，避免 4:3 被压成正方形
	var w := img.get_width()
	var h := img.get_height()
	var long_side := maxi(w, h)
	if long_side <= max_side:
		return
	var scale := float(max_side) / float(long_side)
	var nw := maxi(1, int(round(float(w) * scale)))
	var nh := maxi(1, int(round(float(h) * scale)))
	img.resize(nw, nh, Image.INTERPOLATE_LANCZOS)

func _build_credits() -> void:
	credits_layer = Control.new()
	credits_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	credits_layer.visible = false
	credits_layer.z_index = 30
	add_child(credits_layer)
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.06, 0.1, 0.94)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	credits_layer.add_child(dim)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 36
	v.offset_right = -36
	v.offset_top = 24
	v.offset_bottom = -24
	v.add_theme_constant_override("separation", 10)
	credits_layer.add_child(v)
	v.add_child(lbl("样本照片致谢", 26, Color(1.0, 0.85, 0.4)))
	var intro := "演示用样本照片全部来自 Wikimedia Commons，许可为 CC BY、CC BY-SA 或公有领域。作者与许可按来源页面登记；完整链接见致谢清单。\n引擎：Godot 4.4.1（MIT）。字体：Noto Sans SC 子集（OFL 1.1）。识别演示：Built with Llama（Cloudflare Workers AI）；客户端不放共享密钥。详仓 docs/THIRD-PARTY.md 与 LICENSE。"
	var credits = _load_sample_credits()
	if typeof(credits) == TYPE_DICTIONARY and String(credits.get("intro", "")) != "":
		intro = String(credits["intro"])
	var intro_l := lbl(intro, 15, Color(0.8, 0.85, 0.95))
	intro_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(intro_l)
	var credits_doc_url := String(credits.get("credits_doc_url", "")).strip_edges() if typeof(credits) == TYPE_DICTIONARY else ""
	if credits_doc_url != "":
		v.add_child(_credit_link_button("完整致谢清单", credits_doc_url, 200))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var items: Array = credits.get("items", []) if typeof(credits) == TYPE_DICTIONARY else []
	if items.is_empty():
		list.add_child(lbl("致谢清单见仓库 docs/CREDITS.md。", 16))
	else:
		for e in items:
			var line := String(e.get("label", "")) + "  ·  " + _credit_author_text(e) + "  ·  " + String(e.get("license", ""))
			if not bool(e.get("in_sample_library", true)):
				line += "  （来源清单收录，当前试玩样本库未放入）"
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			var line_l := lbl(line, 15, Color(0.9, 0.92, 0.96))
			line_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(line_l)
			var source_url := String(e.get("source", "")).strip_edges() if typeof(e) == TYPE_DICTIONARY else ""
			if source_url != "":
				row.add_child(_credit_link_button("来源", source_url, 80))
			var license_url := String(e.get("license_url", "")).strip_edges() if typeof(e) == TYPE_DICTIONARY else ""
			if license_url != "":
				row.add_child(_credit_link_button("许可", license_url, 80))
			list.add_child(row)
	var close_b := btn("关闭", 160)
	close_b.pressed.connect(_hide_credits)
	v.add_child(close_b)

func _load_sample_credits() -> Dictionary:
	var path := "res://samples/credits.json"
	if not FileAccess.file_exists(path):
		push_warning("样本致谢缺失: %s" % path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("样本致谢解析失败: %s" % path)
		toast("样本致谢读取失败。", 3.0)
		return {}
	return parsed

func _credit_for_sample_file(filename: String) -> Dictionary:
	var credits := _load_sample_credits()
	var items: Array = credits.get("items", [])
	for e in items:
		if typeof(e) == TYPE_DICTIONARY and String(e.get("file", "")) == filename:
			return e
	return {}

func _credit_author_text(entry: Dictionary) -> String:
	if entry.is_empty():
		return "作者未从来源页取到"
	var author_val: Variant = entry.get("author", null)
	if typeof(author_val) == TYPE_STRING and String(author_val).strip_edges() != "":
		return String(author_val).strip_edges()
	return "作者未从来源页取到"

func _credit_link_button(text: String, url: String, min_w: int = 80) -> Button:
	var b := btn(text, min_w)
	var captured := url
	b.pressed.connect(func() -> void:
		_open_safe_credit_url(captured))
	return b

func _open_safe_credit_url(url: String) -> void:
	if not _is_safe_credit_url(url):
		toast("该链接不在允许范围内，已拦截。", 3.0)
		return
	OS.shell_open(url)

# https，且主机为 commons.wikimedia.org、creativecommons.org，
# 或 github.com 且路径以 /yanmeng0113-ctrl/ 开头。与 qa/check-credits.js 同一套规则。
func _is_safe_credit_url(url: String) -> bool:
	var s := url.strip_edges()
	if s.is_empty():
		return false
	if s.substr(0, 8).to_lower() != "https://":
		return false
	for i in s.length():
		var code := s.unicode_at(i)
		if code <= 32 or code == 92 or code == 127:
			return false
	if s.contains("@"):
		return false
	var rest := s.substr(8)
	if rest.is_empty() or rest.begins_with("/") or rest.begins_with("["):
		return false
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.substr(0, slash)
	var path_and_more := "/" if slash < 0 else rest.substr(slash)
	if hostport.is_empty():
		return false
	var host := hostport
	var colon := hostport.find(":")
	if colon >= 0:
		var port := hostport.substr(colon + 1)
		host = hostport.substr(0, colon)
		if port != "443":
			return false
	host = host.to_lower()
	if host != "commons.wikimedia.org" and host != "creativecommons.org" and host != "github.com":
		return false
	if host == "github.com":
		var path_only := path_and_more
		var q := path_only.find("?")
		if q >= 0:
			path_only = path_only.substr(0, q)
		var hash_at := path_only.find("#")
		if hash_at >= 0:
			path_only = path_only.substr(0, hash_at)
		return path_only.begins_with("/yanmeng0113-ctrl/")
	return true

func _show_credits() -> void:
	if credits_layer == null:
		return
	credits_layer.visible = true
	move_child(credits_layer, get_child_count() - 1)
	if toast_panel:
		move_child(toast_panel, get_child_count() - 1)

func _hide_credits() -> void:
	if credits_layer:
		credits_layer.visible = false


# ================= 设置 / 存档导出导入 / 持久化 / QA =================
func _request_persistent_storage() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("""
	(function(){
		try {
			if (navigator.storage && navigator.storage.persist) {
				navigator.storage.persist().then(function(ok){
					window.__PP_PERSIST = !!ok;
				}).catch(function(){ window.__PP_PERSIST = false; });
			}
		} catch (e) { window.__PP_PERSIST = false; }
	})();
	""")

func _publish_qa_hook() -> void:
	# 供无头 QA 做状态断言（形态、材料、技能、战斗结算等），避免只靠截图像素假阳性
	if not OS.has_feature("web"):
		return
	var pet := State.active_pet()
	var me_hp := -1
	var foe_hp := -1
	var over := false
	if not battle.is_empty():
		me_hp = int(battle["me"]["hp"])
		foe_hp = int(battle["foe"]["hp"])
		over = bool(battle.get("over", false))
	var payload := {
		"screen": current_screen,
		"pets": State.pets().size(),
		"active_id": String(pet.get("id", "")) if not pet.is_empty() else "",
		"stage": int(pet.get("stage", 0)) if not pet.is_empty() else 0,
		"level": int(pet.get("level", 0)) if not pet.is_empty() else 0,
		"skills": pet.get("skills", []) if not pet.is_empty() else [],
		"book": State.inv("book"),
		"evo_mat": State.inv("evo_mat"),
		"guide_evo": bool(pet.get("guide_evo", false)) if not pet.is_empty() else false,
		"battle_over": over,
		"me_hp": me_hp,
		"foe_hp": foe_hp,
		"guide_done": bool(State.data.get("guide_done", false)),
	}
	var js := "window.__PP_QA = %s;" % JSON.stringify(payload)
	JavaScriptBridge.eval(js)

func _build_settings() -> void:
	settings_layer = Control.new()
	settings_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_layer.visible = false
	settings_layer.z_index = 35
	add_child(settings_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -280
	panel.offset_right = 280
	panel.offset_top = -240
	panel.offset_bottom = 240
	settings_layer.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	v.add_child(lbl("设置 / 存档", 24, Color(1.0, 0.85, 0.4)))
	v.add_child(lbl("许可：仓库 LICENSE（MIT）｜Godot MIT｜Noto CJK OFL 1.1｜Built with Llama。详见 docs/THIRD-PARTY.md。", 13, Color(0.7, 0.75, 0.85)))
	v.add_child(lbl("导出含进度 JSON 与已上传照片；换域名前请先备份。Web 端会申请持久存储。", 14, Color(0.8, 0.85, 0.95)))
	var exp_b := btn("导出存档包", 240)
	exp_b.pressed.connect(_export_save_bundle)
	v.add_child(exp_b)
	var imp_b := btn("导入存档包", 240)
	imp_b.pressed.connect(_import_save_bundle)
	v.add_child(imp_b)
	var retry_b := btn("重试保存", 240)
	retry_b.pressed.connect(func() -> void:
		if State.save_game():
			toast("存档已写入。", 2.5)
		else:
			toast(State.save_error if State.save_error != "" else "保存失败，请导出备份。", 4.0))
	v.add_child(retry_b)
	v.add_child(lbl("重置会清空进度。可选择是否同时删除已上传照片。", 14, Color(1.0, 0.7, 0.6)))
	var reset_keep := btn("重置存档（保留上传照片）", 320)
	reset_keep.pressed.connect(func() -> void: _confirm_reset(false))
	v.add_child(reset_keep)
	var reset_all := btn("重置存档并删除上传照片", 320)
	reset_all.pressed.connect(func() -> void: _confirm_reset(true))
	v.add_child(reset_all)
	var close_b := btn("关闭", 120)
	close_b.pressed.connect(_hide_settings)
	v.add_child(close_b)

func _show_settings() -> void:
	if settings_layer == null:
		return
	settings_layer.visible = true
	move_child(settings_layer, get_child_count() - 1)
	if toast_panel:
		move_child(toast_panel, get_child_count() - 1)

func _hide_settings() -> void:
	if settings_layer:
		settings_layer.visible = false

func _confirm_reset(clear_uploads: bool) -> void:
	# 二次确认层
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.z_index = 50
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.offset_left = -260
	box.offset_right = 260
	box.offset_top = -120
	box.offset_bottom = 120
	box.add_theme_constant_override("separation", 10)
	layer.add_child(box)
	var msg := "确认重置存档？进度将不可恢复。"
	if clear_uploads:
		msg += "\n将同时删除 user://uploads 中已上传的照片。"
	else:
		msg += "\n已上传照片会保留在本地档案目录。"
	box.add_child(lbl(msg, 16, Color(1.0, 0.85, 0.8)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var no := btn("取消", 160)
	no.pressed.connect(func() -> void: layer.queue_free())
	row.add_child(no)
	var yes := btn("确认重置", 160)
	yes.pressed.connect(func() -> void:
		layer.queue_free()
		State.reset_game(clear_uploads)
		_hide_settings()
		_refresh_top()
		_refresh_home()
		var bak_msg := ""
		if FileAccess.file_exists(State.SAVE_RESET_BAK_PATH):
			bak_msg = "原存档已备份为 user://save-before-reset.json。"
		toast("存档已重置。" + ("上传照片已删除。" if clear_uploads else "上传照片已保留。") + bak_msg, 4.5)
		_publish_qa_hook())
	row.add_child(yes)
	# 默认焦点在取消，避免误触确认
	no.grab_focus()

func _export_save_bundle() -> void:
	var bundle := State.export_bundle()
	var text := JSON.stringify(bundle)
	if OS.has_feature("web"):
		# download_buffer 走引擎原生下载，避免 eval+属性赋值在部分浏览器静默失败
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), "pixel-partner-save.json", "application/json")
		toast("已开始下载存档包（含照片）。", 3.0)
	else:
		var path := "user://pixel-partner-export.json"
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			toast("导出失败：无法写文件。", 3.5)
			return
		f.store_string(text)
		f.close()
		toast("已导出到 %s" % path, 3.5)

func _import_save_bundle() -> void:
	if OS.has_feature("web"):
		_import_cb = JavaScriptBridge.create_callback(_on_import_web_file)
		var win = JavaScriptBridge.get_interface("window")
		win.__pp_import_cb = _import_cb
		JavaScriptBridge.eval("""
		(function(){
			var old = document.getElementById('pp_import_input');
			if (old) old.remove();
			var i = document.createElement('input');
			i.type = 'file'; i.id = 'pp_import_input'; i.accept = 'application/json,.json';
			i.style.display = 'none';
			i.onchange = function(){
				var f = i.files[0]; if(!f) return;
				var r = new FileReader();
				r.onload = function(){ window.__pp_import_cb(r.result); };
				r.readAsText(f);
			};
			document.body.appendChild(i);
			i.click();
		})();
		""")
		toast("请选择之前导出的存档包。", 3.0)
	else:
		toast("请在 Web 试玩页使用导入；桌面调试可把包放到 user:// 后手动处理。", 4.0)

func _on_import_web_file(args: Array) -> void:
	if args.is_empty():
		return
	var text := String(args[0])
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		toast("存档包无法解析。", 3.5)
		return
	if not State.import_bundle(parsed):
		toast(State.save_error if State.save_error != "" else "导入失败。", 4.0)
		return
	_hide_settings()
	_refresh_top()
	_refresh_home()
	if State.load_warning != "":
		toast(State.load_warning, 5.0)
	else:
		toast("存档包已导入。", 3.0)
	_publish_qa_hook()

func _notify_save_result(ok: bool) -> void:
	if ok:
		return
	toast(State.save_error if State.save_error != "" else "保存失败，旧档仍保留。可在设置里重试或导出。", 4.5)
