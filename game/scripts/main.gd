extends Control

## 《像素拍档》主界面与全部流程（单场景，代码构建 UI）
## deploy-stamp: 2026-12-13-window-weather
const Fx = preload("res://scripts/companion_fx.gd")
const Detail = preload("res://scripts/pixel_detail.gd")
const PixelUI = preload("res://scripts/pixel_theme.gd")
const WildMatch = preload("res://scripts/wild_match.gd")
const Outing = preload("res://scripts/pet_outing.gd")
const Journal = preload("res://scripts/field_journal.gd")
const Growth = preload("res://scripts/partner_growth.gd")
const Appearance = preload("res://scripts/appearance.gd")
const Pattern = preload("res://scripts/photo_pattern.gd")
const PatternEditor = preload("res://scripts/pattern_editor.gd")
const Soundscape = preload("res://scripts/soundscape.gd")
const CompanionLife = preload("res://scripts/companion_life.gd")
const BattleFeedback = preload("res://scripts/battle_feedback.gd")
const Tactics = preload("res://scripts/battle_tactics.gd")
var sound := Soundscape.new()
var life: CompanionLife
var battle_sky: Control
var feedback: BattleFeedback
var reduced_motion := false
var motion_button: Button
var sky_label: Label
var sky_hint: Tween
var pattern_editor: ColorRect
## 核心循环：遇见→拍照收服→匹配已有形象→喂养培养升级→学技能→打怪探索→二段进化＋生境委托

const PET_DIR := "res://assets/pets/"
const PE_DIR := "res://assets/pe/"
const BG_DIR := "res://assets/bg/"
const ICON_DIR := "res://assets/icons/"

const GOLD := Color("#ffda87")
const SKY := Color("#9bd4ff")
const MINT := Color("#94edc5")
const CORAL := Color("#ffae9a")
const INK := Color("#eff4fa")
const MUTED := Color("#b9c9db")
const PAPER := Color("101e32f7")
const SCREEN_BACK_POSITION := Vector2(20, 8)
var reading_scale := 1.0

var screens: Dictionary = {}
var screen_back: Dictionary = {}
var current_screen: String = ""
var resource_bar: HBoxContainer
var resource_buttons: Array[Button] = []
var resource_tip: Label
var resource_tip_timer: Timer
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

const UPLOAD_NOTICE := "请选择有权使用且不含人脸的动物照片。\n压缩照片经 Cloudflare Workers 发给 Kimi（Moonshot AI），识别物种与花色。\n收服后，照片保存在本机浏览器。Worker 不保存照片。"

# 收服流程临时态
var cap_photo_tex: Texture2D = null
var cap_photo_ref: String = ""        # res://samples/xxx.jpg 或 user://uploads/xxx.jpg
var cap_species: String = ""
var cap_coat: String = ""
var cap_from_upload: bool = false
var cap_upload_bytes: PackedByteArray = PackedByteArray()
var cap_recog_features: Array = []
var cap_source: Image
var cap_recog_label: String = ""
var cap_recog_confidence: float = -1.0
var cap_http: HTTPRequest = null
var cap_unverified: bool = false
var cap_recog_seq: int = 0
var cap_recog_active_seq: int = 0
var cap_recog_digest: String = ""
var cap_session: int = 0
var cap_match_session: int = 0
var cap_upload_token: int = 0
var cap_match_tween: Tween = null
var cap_finalize_busy: bool = false
var cap_keep_btn: Button = null
var credits_layer: Control = null
var settings_layer: Control = null
var settings_close: Button
var settings_scroll: ScrollContainer
var reset_layer: Control = null
var _settings_opener: Control
var _reset_opener: Control
var _sample_credits_cache: Dictionary = {}
var _sample_credits_loaded := false
var bt_swap_layer: Control = null
var _export_cb: JavaScriptObject = null
var _import_ui_busy: bool = false
var _import_poll_timer: Timer = null
var _import_mailbox_armed: bool = false
var _css_size_poll: Timer = null
var _last_css_w: float = 0.0
var _last_css_h: float = 0.0

const RECOG_URL_DEFAULT := "https://pixel-partner-recognize.pages.dev/recognize"
# Complete JSON bundle, including base64 photos; keep in sync with web_shell.html.
const MAX_IMPORT_BUNDLE_BYTES := 128 * 1024 * 1024

# 战斗态（见 battle 段）
var battle: Dictionary = {}

func _init() -> void:
	# Own audio nodes even when a preview constructs the screen off-tree.
	add_child(sound)

func _ready() -> void:
	rng.randomize()
	# 显式挂载中文字体主题（不依赖项目设置默认字体是否生效）
	var font_res: Font = load("res://NotoSansSC-Subset.woff2")
	if font_res != null:
		var th := Theme.new()
		th.default_font = font_res
		th.default_font_size = 20
		theme = th
	_load_motion_preference()
	_build_chrome()
	_build_home()
	# 图鉴和委托可以先于收服页打开，共享的样本索引独立于页面。
	_load_sample_index()
	move_child(toast_panel, get_child_count() - 1)  # 提示条置顶，不被各屏背景盖住
	State.state_changed.connect(_refresh_top)
	State.state_changed.connect(_on_state_changed_save_check)
	_refresh_top()
	show_screen("home")
	if State.load_warning != "":
		toast(State.load_warning, 6.0)
	# 启动阶段禁止 get_interface / 亮按钮 / 开信箱轮询（由页面 startGame.then 亮按钮）
	# 信箱：欢迎淡出后约 8s 用 eval 轮询；首次画布输入也可提前武装
	if OS.has_feature("web"):
		var arm := Timer.new()
		arm.wait_time = 8.0
		arm.one_shot = true
		arm.autostart = true
		add_child(arm)
		arm.timeout.connect(_arm_import_mailbox_poll)
	_request_persistent_storage()
	_publish_qa_hook()
	if not get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.connect(_on_viewport_size_changed)
	_on_viewport_size_changed()
	_start_css_size_poll()

# ================= 基础 UI 工具 =================
func _build_chrome() -> void:
	var bg := ColorRect.new()
	bg.color = Color("101e32")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	chrome_top = HBoxContainer.new()
	chrome_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	chrome_top.add_theme_constant_override("separation", 12)
	chrome_top.offset_left = 16
	chrome_top.offset_top = 10
	chrome_top.offset_right = -16
	add_child(chrome_top)
	chrome_mark = TextureRect.new()
	chrome_mark.texture = icon_tex("partner")
	chrome_mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chrome_mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chrome_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chrome_top.add_child(chrome_mark)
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
	_build_resource_bar()
	chrome_top.resized.connect(_layout_header)

	toast_panel = PanelContainer.new()
	toast_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	toast_panel.offset_left = 16
	toast_panel.offset_right = -16
	toast_panel.grow_vertical = Control.GROW_DIRECTION_END
	toast_panel.custom_minimum_size = Vector2(0, 44)
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.z_index = 40
	toast_panel.clip_contents = true
	var toast_sb := PixelUI.frame(Color("182b41fa"), GOLD)
	toast_sb.content_margin_left = 16
	toast_sb.content_margin_right = 16
	toast_sb.content_margin_top = 8
	toast_sb.content_margin_bottom = 8
	toast_panel.add_theme_stylebox_override("panel", toast_sb)
	toast_label = Label.new()
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_label.add_theme_color_override("font_color", Color(1, 0.95, 0.6))
	toast_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toast_label.max_lines_visible = 4
	toast_panel.add_child(toast_label)
	toast_panel.modulate.a = 0.0
	add_child(toast_panel)

func _layout_toast() -> void:
	if not toast_panel or not toast_label:
		return
	toast_label.add_theme_font_size_override("font_size", maxi(19, ceili(14.0 / reading_scale)))
	# Noto 中文行框自带上下留白。小屏收紧行距，为小屋场景里的照料和天气按钮留空。
	toast_label.add_theme_constant_override("line_spacing", -ceili(2.0 / reading_scale) if reading_scale < 0.8 else 3)
	var left := 16.0
	var top := 96.0 if _portrait_mode else 112.0
	var page: Control = screens.get(current_screen)
	var back: Button = screen_back.get(current_screen)
	if page:
		top = maxf(top, page.offset_top)
	# 竖屏提示与返回键共用一行。页面切换和旋转时都要重算，不能让反馈遮住返回键。
	if page and back:
		var edge := back.position.x + maxf(back.size.x, back.get_combined_minimum_size().x)
		if size.x - edge >= 240.0:
			left = edge + 12.0
			top = page.offset_top + (0.0 if reading_scale < 0.8 else back.position.y + 4.0)
		else:
			top = page.offset_top + back.get_rect().end.y + 6.0
	var width := maxf(size.x - left - 16.0, 0.0)
	toast_label.custom_minimum_size.x = maxf(width - 40.0, 0.0)
	toast_panel.custom_minimum_size.x = width
	toast_panel.offset_left = left
	toast_panel.offset_right = -16.0
	toast_panel.offset_top = top
	toast_panel.offset_bottom = top + 44.0

func toast(msg: String, dur: float = 3.2) -> void:
	if resource_tip:
		resource_tip.hide()
	toast_label.text = msg
	_layout_toast()
	if toast_tween and is_instance_valid(toast_tween):
		toast_tween.kill()
	toast_tween = create_tween()
	toast_panel.modulate.a = 1.0
	toast_tween.tween_interval(dur)
	toast_tween.tween_property(toast_panel, "modulate:a", 0.0, 0.6)


func _on_state_changed_save_check() -> void:
	if is_instance_valid(skill_ring) and not skill_ring.busy and not _owns_trial(skill_ring):
		_leave_trial(skill_ring, false)
	if State.save_error != "" and State.save_error != _last_save_error:
		_last_save_error = State.save_error
		toast(State.save_error, 4.5)
	elif State.save_error == "":
		_last_save_error = ""

# 图标复用喂养、技能、进化和伙伴入口的原画。仅去除透明外沿，让小图在顶栏等大。
const RESOURCE_ICONS := [
	["meat", "肉系食材", "ic-01", Rect2(2, 2, 124, 124)],
	["grass", "草系食材", "ic-02", Rect2(2, 2, 124, 124)],
	["mix", "杂系食材", "ic-03", Rect2(2, 2, 124, 124)],
	["book", "技能书", "ic-04", Rect2(2, 2, 124, 124)],
	["evo_mat", "进化材料", "ic-05", Rect2(2, 2, 124, 124)],
	["partners", "伙伴", "nav-03", Rect2(2, 2, 92, 92)],
]

func _build_resource_bar() -> void:
	resource_bar = HBoxContainer.new()
	resource_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resource_bar.alignment = BoxContainer.ALIGNMENT_END
	resource_bar.add_theme_constant_override("separation", 0)
	chrome_top.add_child(resource_bar)
	for item in RESOURCE_ICONS:
		var art := AtlasTexture.new()
		art.atlas = icon_tex(item[2])
		art.region = item[3]
		var counter := Button.new()
		counter.name = item[0]
		counter.flat = true
		counter.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		PixelUI.icon(counter, art)
		counter.pressed.connect(_show_resource.bind(counter))
		resource_bar.add_child(counter)
		resource_buttons.append(counter)
	# 局部提示不占用存档警告的提示条，也不拦截返回键。
	resource_tip = Label.new()
	resource_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resource_tip.z_index = 35
	resource_tip.add_theme_color_override("font_color", GOLD)
	var bubble := PixelUI.frame(Color("16293efa"), Color("547892"), 2)
	bubble.content_margin_left = 14
	bubble.content_margin_right = 14
	bubble.content_margin_top = 6
	bubble.content_margin_bottom = 6
	resource_tip.add_theme_stylebox_override("normal", bubble)
	resource_tip.hide()
	add_child(resource_tip)
	resource_tip_timer = Timer.new()
	resource_tip_timer.one_shot = true
	resource_tip_timer.timeout.connect(resource_tip.hide)
	resource_tip.add_child(resource_tip_timer)

func _layout_resource_bar() -> void:
	var width := size.x * reading_scale
	var stacked := _portrait_mode or width < 560.0
	var cell_width := clampf(floorf((width - 128.0) / RESOURCE_ICONS.size()), 30.0, 44.0) if stacked else 72.0
	for counter in resource_buttons:
		counter.custom_minimum_size = Vector2(floorf(cell_width / reading_scale), ceilf(44.0 / reading_scale))
		counter.alignment = HORIZONTAL_ALIGNMENT_CENTER if stacked else HORIZONTAL_ALIGNMENT_LEFT
		counter.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if stacked else HORIZONTAL_ALIGNMENT_LEFT
		counter.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP if stacked else VERTICAL_ALIGNMENT_CENTER
		counter.add_theme_constant_override("icon_max_width", ceili((21.0 if stacked else 26.0) / reading_scale))
		counter.add_theme_constant_override("h_separation", 0 if stacked else ceili(4.0 / reading_scale))
		counter.add_theme_font_size_override("font_size", ceili((13.0 if stacked else 16.0) / reading_scale))

func _show_resource(counter: Button) -> void:
	if not Input.is_action_pressed("ui_accept"):
		counter.release_focus()
	resource_tip.text = counter.tooltip_text
	resource_tip.add_theme_font_size_override("font_size", maxi(19, ceili(14.0 / reading_scale)))
	resource_tip.reset_size()
	var center := resource_bar.position.x + counter.position.x + counter.size.x * 0.5
	var left := minf(resource_bar.position.x, chrome_top.size.x - resource_tip.size.x)
	resource_tip.position = chrome_top.position + Vector2(
		clampf(center - resource_tip.size.x * 0.5, left, chrome_top.size.x - resource_tip.size.x),
		chrome_top.size.y + 5.0)
	resource_tip.show()
	resource_tip_timer.start(1.8)

func _refresh_top() -> void:
	if resource_bar == null:
		return
	resource_tip.hide()
	if OS.has_feature("web"):
		# 网页导入只需知道当前伙伴数，照片、名字和存档不传入确认框。
		JavaScriptBridge.eval("window.__PP_localPartners = %d;" % State.pets().size())
	for i in resource_buttons.size():
		var counter := resource_buttons[i]
		var item: Array = RESOURCE_ICONS[i]
		var count := State.pets().size() if item[0] == "partners" else State.inv(item[0])
		counter.text = str(count) if count <= 999 else "999+"
		counter.tooltip_text = "%s  ×  %d" % [item[1], count]
		counter.add_theme_color_override("font_color", INK if count > 0 else MUTED)

func _ensure_screen(name: String) -> void:
	if screens.has(name):
		return
	match name:
		"capture": _build_capture()
		"petcare": _build_petcare()
		"explore": _build_explore()
		"battle": _build_battle()
		"dex": _build_dex()
		"commission": _build_commission()
		_: return
	# 首次打开可能已经过旋转或窗口缩放，沿用当前屏幕的触控布局。
	_apply_responsive_layout(_portrait_mode)
	move_child(toast_panel, get_child_count() - 1)

func show_screen(name: String) -> void:
	_close_trial()
	if name in ["explore", "petcare"] and _outing_guard():
		return
	_close_pattern_editor()
	if resource_tip:
		resource_tip.hide()
	_ensure_screen(name)
	if not screens.has(name):
		return
	var prev := current_screen
	if prev == "home" and name != prev and life:
		life.rest()
	for k in screens.keys():
		screens[k].visible = (k == name)
	current_screen = name
	if resource_bar:
		resource_bar.visible = name != "home" or not first_visit
	_layout_toast()
	sound.battle = name == "battle"
	sound.sync()
	if prev == "capture" and name != "capture":
		# 离开收服屏：作废整次收服会话（选图/识别/匹配动画）
		_cap_abort_session(false)
	if prev == "battle" and name != "battle":
		bt_timer.stop()
		if bt_save_check:
			bt_save_check.stop()
		_stop_combat_motion()
		if feedback:
			feedback.release_strike_art()
		_battle_hide_swap_picker()
		battle = {}
	match name:
		"home": _refresh_home()
		"petcare": _refresh_petcare()
		"dex": _dex_reset()
		"commission": _refresh_commission()
		"capture": _refresh_capture()
		"explore": _refresh_areas()
	_publish_qa_hook()

func make_screen() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_top = 56
	c.visible = false
	add_child(c)
	return c

func _add_screen_back(page: String, action: Callable = Callable()) -> Button:
	var back := reading_button("← 返回小屋", 150)
	back.position = SCREEN_BACK_POSITION
	back.z_index = 1
	back.pressed.connect(action if action.is_valid() else show_screen.bind("home"))
	screens[page].add_child(back)
	screen_back[page] = back
	return back

func btn(text: String, min_w: int = 0) -> Button:
	var b := Button.new()
	b.text = text
	b.button_down.connect(sound.cue.bind("tap"))
	b.add_theme_font_size_override("font_size", 20)
	b.custom_minimum_size.y = 48
	if min_w > 0:
		b.custom_minimum_size.x = maxi(min_w, 120)
	else:
		b.custom_minimum_size.x = 96
	PixelUI.button(b)
	return b

func _style_capture_action(button: Button) -> void:
	PixelUI.button(button, Color("ffda86"), Color("b97640"))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, Color("392235"))

func reading_button(text: String, min_w: int) -> Button:
	var button := btn(text, min_w)
	button.add_to_group("reading_buttons")
	_size_reading_button(button)
	return button

func _size_reading_button(button: Button) -> void:
	button.add_theme_font_size_override("font_size", maxi(20, ceili((16.0 if button.has_meta("dex_chip") else 14.0) / reading_scale)))
	button.custom_minimum_size.y = maxf(48.0, ceilf(44.0 / reading_scale))

func lbl(text: String, size: int = 18, color: Color = Color(0.92, 0.94, 0.98)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

# Size text in logical pixels on desktop and keep it legible on scaled phone canvases.
func reading_label(text: String, base: int, color: Color = INK) -> Label:
	var label := lbl(text, base, color)
	label.set_meta("reading_base", base)
	label.add_to_group("reading_labels")
	_size_reading_label(label)
	return label

func _size_reading_label(label: Label) -> void:
	var base := int(label.get_meta("reading_base"))
	var minimum := 17 if base >= 20 else (14 if base <= 16 else 15)
	label.add_theme_font_size_override("font_size", maxi(base, ceili(minimum / reading_scale)))
	label.add_theme_constant_override("line_spacing", ceili(4.0 / reading_scale))

func _reading_paper(screen: Control) -> void:
	var paper := Panel.new()
	paper.add_theme_stylebox_override("panel", PixelUI.frame(PAPER, Color("375671"), 3))
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paper.set_anchors_preset(Control.PRESET_FULL_RECT)
	paper.offset_left = 16
	paper.offset_right = -16
	paper.offset_top = 56
	paper.offset_bottom = -16
	screen.add_child(paper)

func _nav_bottom() -> float:
	return 16 + maxf(48.0, ceilf(44.0 / reading_scale))

func _reading_page(screen: Control) -> VBoxContainer:
	_reading_paper(screen)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = 40
	scroll.offset_right = -40
	scroll.offset_top = _nav_bottom() + 8
	scroll.offset_bottom = -28
	if screen != settings_layer:
		scroll.add_to_group("reading_pages")
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	screen.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	scroll.add_child(body)
	return body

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
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.texture = load_tex(BG_DIR + code + ".webp")
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.modulate = Color(0.36, 0.4, 0.46, 1) if code == "BG-04" else Color(0.55, 0.55, 0.6, 1)
	parent.add_child(tr)
	parent.set_anchors_preset(Control.PRESET_FULL_RECT)
	return tr

func pet_has_stage2_art(pet: Dictionary) -> bool:
	var pack := GameData.stage2_pack(String(pet.get("species", "")), String(pet.get("coat", "")))
	return not pack.is_empty() and ResourceLoader.exists(PE_DIR + pack + ".png")

func _set_pet_contrast(sprite: TextureRect, pet: Dictionary) -> void:
	Appearance.apply(sprite, pet)
	# 只在深色卡片上的纯黑花色后面衬浅底，保持原画、照片和点击区域不变。
	var plate := sprite.get_node_or_null("ContrastPlate") as Panel
	if pet.get("coat", "") not in ["black", "blacklab", "tortoiseshell"]:
		if plate:
			plate.hide()
		return
	if not plate:
		plate = Panel.new()
		plate.name = "ContrastPlate"
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.show_behind_parent = true
		var style := StyleBoxFlat.new()
		style.bg_color = Color("9ab8ce")
		style.set_corner_radius_all(16)
		plate.add_theme_stylebox_override("panel", style)
		sprite.add_child(plate)
		sprite.resized.connect(_fit_pet_plate.bind(sprite, plate))
	plate.show()
	_fit_pet_plate(sprite, plate)

func _fit_pet_plate(sprite: TextureRect, plate: Panel) -> void:
	plate.size = Vector2(minf(sprite.size.x, sprite.size.y * 1.35), sprite.size.y)
	plate.position = (sprite.size - plate.size) * 0.5

func pet_texture(pet: Dictionary) -> Texture2D:
	var coat := GameData.coat_info(pet["species"], pet["coat"])
	if int(pet["stage"]) >= 2:
		var pe := GameData.stage2_pack(pet["species"], pet["coat"])
		if pet_has_stage2_art(pet):
			return load_tex(PE_DIR + pe + ".png")
		# 损坏或不完整的资源包仍可显示原形。
	return load_tex(PET_DIR + String(coat["pack"]) + ".png")

func icon_tex(code: String) -> Texture2D:
	return load_tex(ICON_DIR + code.to_lower() + ".png")

func panel_box(parent: Control, pos: Vector2, size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = pos
	p.size = size
	var sb := PixelUI.frame(Color("172d45f7"), Color("41637e"))
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p

func pet_display_name(pet: Dictionary, include_variant := true) -> String:
	var s: String = pet["name"]
	if include_variant and bool(pet.get("variant", false)):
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
var home_roster: VBoxContainer
var home_commission_tip: Label
var home_goals: HFlowContainer
var home_dex_button: Button
var home_scene: TextureRect
var home_shortcuts: GridContainer
var home_capture: Button
var cap_samples_grid: GridContainer
var home_scroll: ScrollContainer
var home_root_v: VBoxContainer
var home_mid: BoxContainer
var home_stage_panel: PanelContainer
var home_side: VBoxContainer
var home_buttons: Array = []
var chrome_top: HBoxContainer
var chrome_mark: TextureRect
var home_light: Button
var home_night := false
var chrome_title: Label
var chrome_sub: Label
var _portrait_mode: bool = false
var cap_choice_row: BoxContainer

# Session-only invitation. Even an empty pre-existing save skips it. Check
# before ensure_commission() gets a chance to create a save on first launch.
var first_visit := false
var home_invite: PanelContainer
var home_brief: PanelContainer
var first_sample: Button
var first_photo: Button

func _build_invitation() -> void:
	first_visit = State.data == State.default_data() and State.load_warning.is_empty() and State.save_error.is_empty()
	for path in [State.SAVE_PATH, State.SAVE_BAK_PATH, State.SAVE_TMP_PATH, State.SAVE_RESET_BAK_PATH]:
		if FileAccess.file_exists(path):
			first_visit = false
	if not first_visit:
		return
	home_invite = panel_box(home_mid, Vector2.ZERO, Vector2.ZERO)
	PixelUI.trim(home_invite, Color("142943fb"), Color("71abbc"), 16, 16)
	home_invite.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_invite.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	home_invite.add_child(v)
	v.add_child(reading_label("先领一只伙伴", 28, GOLD))
	v.add_child(reading_label("收下它，一起去城市公园探索。", 17, INK))
	first_sample = reading_button("从样本领一只", 0)
	_style_capture_action(first_sample)
	PixelUI.icon(first_sample, icon_tex("nav-04"), 44)
	first_sample.pressed.connect(_first_sample_gallery)
	v.add_child(first_sample)
	v.add_child(reading_label("不用上传照片，不占专属位。", 16, MINT))
	first_photo = reading_button("用我的宠物照片", 0)
	PixelUI.icon(first_photo, icon_tex("nav-01"), 42)
	first_photo.pressed.connect(show_screen.bind("capture"))
	v.add_child(first_photo)
	var settings := reading_button("设置 / 存档", 0)
	PixelUI.button(settings, Color("14253c"), Color("344f70"))
	settings.pressed.connect(_show_settings)
	v.add_child(settings)

func _first_sample_gallery() -> void:
	if first_visit and current_screen == "home" and State.pets().is_empty():
		show_screen("capture")
		_cap_show_samples()

func _build_home() -> void:
	var s := make_screen()
	screens["home"] = s
	var village := bg_image(s, "BG-07")
	# Keep the valley in proportion. Let the sunlit room carry the brightest colours.
	village.modulate = Color("586386")
	home_scroll = ScrollContainer.new()
	home_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	home_scroll.offset_left = 24
	home_scroll.offset_right = -24
	home_scroll.offset_top = 8
	home_scroll.offset_bottom = -16
	home_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.add_child(home_scroll)
	home_root_v = VBoxContainer.new()
	home_root_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_root_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	home_root_v.add_theme_constant_override("separation", 10)
	home_scroll.add_child(home_root_v)

	var brief := panel_box(home_root_v, Vector2.ZERO, Vector2.ZERO)
	home_brief = brief
	PixelUI.trim(brief, Color("192d44f7"), Color("47617b"), 14, 9)
	var brief_body := VBoxContainer.new()
	brief_body.add_theme_constant_override("separation", 8)
	brief.add_child(brief_body)
	home_commission_tip = reading_label("", 18, GOLD)
	brief_body.add_child(home_commission_tip)
	home_goals = HFlowContainer.new()
	home_goals.add_theme_constant_override("h_separation", 22)
	brief_body.add_child(home_goals)

	home_mid = BoxContainer.new()
	home_mid.vertical = false
	home_mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	home_mid.add_theme_constant_override("separation", 16)
	home_root_v.add_child(home_mid)

	home_stage_panel = panel_box(home_mid, Vector2.ZERO, Vector2(560, 420))
	PixelUI.trim(home_stage_panel, Color("15263ffb"), Color("bd905d"), 10, 10)
	home_stage_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_stage_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var stage_v := VBoxContainer.new()
	home_stage_panel.add_child(stage_v)
	stage_v.add_theme_constant_override("separation", 10)
	home_scene = TextureRect.new()
	home_scene.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	home_scene.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	home_scene.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	home_scene.size_flags_vertical = Control.SIZE_EXPAND_FILL
	home_scene.clip_contents = true
	home_scene.mouse_filter = Control.MOUSE_FILTER_PASS
	stage_v.add_child(home_scene)
	var room_fx = Fx.scenery(home_scene, "room", reduced_motion)
	home_pet_tex = TextureRect.new()
	home_pet_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	home_pet_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	home_scene.add_child(home_pet_tex)
	Detail.add_to(home_pet_tex, Detail.Kind.SHADE)
	Detail.add_to(home_scene, Detail.Kind.ROOM)
	# 缩小约 18%，保持脚底落在地毯上。
	home_pet_tex.anchor_left = 0.27
	home_pet_tex.anchor_right = 0.73
	home_pet_tex.anchor_top = 0.35
	home_pet_tex.anchor_bottom = 0.88
	home_pet_tex.mouse_filter = Control.MOUSE_FILTER_PASS
	home_pet_tex.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	home_pet_tex.gui_input.connect(_pet_greeting)
	room_fx.shadow_subject = home_pet_tex
	home_pet_tex.visibility_changed.connect(room_fx.queue_redraw)
	home_light = reading_button("", 0)
	home_light.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	home_light.position = Vector2(12, 12)
	home_light.pressed.connect(func() -> void: _set_home_light(not home_night))
	home_scene.add_child(home_light)
	life = CompanionLife.new()
	home_pet_tex.add_child(life)
	life.set_reduced_motion(reduced_motion)
	_build_outing()
	sound.home_weather = btn("")
	var sky_button := sound.home_weather
	home_scene.add_child(sky_button)
	sky_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	sky_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	PixelUI.icon(sky_button, icon_tex("nav-08"), 40)
	PixelUI.button(sky_button, Color("172946ed"), Color("8bc8ef"))
	sky_button.pressed.connect(_change_soundscape.bind("weather"))
	sky_label = reading_label("", 18, GOLD)
	sky_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	sky_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sky_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sky_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sky_label.add_theme_stylebox_override("normal", PixelUI.frame(Color("15263e"), Color("6394b5"), 2))
	sky_button.add_child(sky_label)
	sky_label.hide()
	var hour := int(Time.get_time_dict_from_system().hour)
	_set_home_light(hour < 6 or hour >= 18)
	home_pet_info = reading_label("", 17, INK)
	home_pet_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stage_v.add_child(home_pet_info)

	_build_invitation()
	home_side = VBoxContainer.new()
	home_side.custom_minimum_size.x = 300
	home_side.add_theme_constant_override("separation", 10)
	home_mid.add_child(home_side)
	home_buttons.clear()
	home_capture = btn("收服新伙伴")
	_style_capture_action(home_capture)
	PixelUI.icon(home_capture, icon_tex("nav-01"), 42)
	home_capture.pressed.connect(show_screen.bind("capture"))
	home_side.add_child(home_capture)
	home_buttons.append(home_capture)
	home_shortcuts = GridContainer.new()
	home_shortcuts.columns = 2
	home_shortcuts.add_theme_constant_override("h_separation", 12)
	home_shortcuts.add_theme_constant_override("v_separation", 12)
	home_side.add_child(home_shortcuts)
	_home_action("探索战斗", "nav-02", show_screen.bind("explore"))
	_home_action("伙伴养成", "nav-03", show_screen.bind("petcare"))
	home_dex_button = _home_action("图鉴", "nav-04", show_screen.bind("dex"))
	_home_action("生境委托", "nav-05", show_screen.bind("commission"))
	_home_action("样本致谢", "nav-07", _show_credits)
	_home_action("设置 / 存档", "nav-06", _show_settings)
	home_roster = VBoxContainer.new()
	home_side.add_child(home_roster)
	var roster_title := reading_label("切换出战伙伴", 16, SKY)
	roster_title.add_theme_stylebox_override("normal", PixelUI.frame(Color("15293eed"), Color("426280"), 2))
	home_roster.add_child(roster_title)
	var pet_scroll := ScrollContainer.new()
	pet_scroll.custom_minimum_size = Vector2(280, 56)
	pet_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	pet_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	home_roster.add_child(pet_scroll)
	home_pet_row = HBoxContainer.new()
	home_pet_row.add_theme_constant_override("separation", 6)
	pet_scroll.add_child(home_pet_row)
	guide_tip = reading_label("", 16, GOLD)
	guide_tip.visible = false
	guide_tip.add_theme_stylebox_override("normal", PixelUI.frame(Color("15293eed"), Color("426280"), 2))
	home_side.add_child(guide_tip)

# 只在本次打开时切换光线，不改变委托日期、照片、随机数或存档。
func _set_home_light(night: bool) -> void:
	home_night = night
	sound.night = night
	sound.sync()
	life.set_night(night)
	home_scene.texture = load_tex(BG_DIR + ("BG-06.webp" if night else "BG-05.webp"))
	home_light.text = "切至日光" if night else "切至月光"
	home_light.tooltip_text = "切换小屋 · " + home_light.text
	PixelUI.button(home_light, Color("172946ed"), Color("fdcd80") if night else Color("93c2ef"))
	home_light.add_theme_color_override("font_color", GOLD if night else SKY)

func _home_action(title: String, art: String, action: Callable) -> Button:
	var button := btn(title)
	PixelUI.icon(button, icon_tex(art))
	match art:
		"nav-02": PixelUI.button(button, Color("235577"), Color("72b3dd"))
		"nav-03": PixelUI.button(button, Color("185254"), Color("6ac7b2"))
		"nav-04": PixelUI.button(button, Color("243653"), Color("516d92"))
		"nav-05": PixelUI.button(button, Color("243653"), Color("516d92"))
		_: PixelUI.button(button, Color("14253c"), Color("344f70"))
	button.pressed.connect(action)
	home_shortcuts.add_child(button)
	home_buttons.append(button)
	return button

func _browser_css_size() -> Vector2:
	# Web 上 win.size / visible_rect 常看不到真实 CSS 画布；用 eval 返回值读 inner/canvas。
	if not OS.has_feature("web"):
		return Vector2.ZERO
	var raw = JavaScriptBridge.eval("""
	(function(){
		try {
			var c = document.getElementById('canvas');
			var w = 0, h = 0;
			if (c && c.clientWidth > 0 && c.clientHeight > 0) {
				w = c.clientWidth; h = c.clientHeight;
			} else {
				w = window.innerWidth || document.documentElement.clientWidth || 0;
				h = window.innerHeight || document.documentElement.clientHeight || 0;
			}
			return JSON.stringify({w: w, h: h});
		} catch (e) {
			return JSON.stringify({w: 0, h: 0});
		}
	})();
	""", true)
	if typeof(raw) != TYPE_STRING:
		return Vector2.ZERO
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return Vector2.ZERO
	return Vector2(float(parsed.get("w", 0)), float(parsed.get("h", 0)))


func _start_css_size_poll() -> void:
	if not OS.has_feature("web") or _css_size_poll != null:
		return
	_css_size_poll = Timer.new()
	_css_size_poll.wait_time = 0.4
	_css_size_poll.one_shot = false
	_css_size_poll.autostart = true
	_css_size_poll.timeout.connect(_on_viewport_size_changed.bind(true))
	add_child(_css_size_poll)


func _on_viewport_size_changed(from_css_poll: bool = false) -> void:
	var win := get_window()
	if win == null:
		return
	var sz := Vector2(win.size)
	if sz.x <= 0 or sz.y <= 0:
		sz = get_viewport().get_visible_rect().size
	var css := _browser_css_size()
	if css.x > 1.0 and css.y > 1.0:
		# 只跳过无变化的轮询；真实 viewport 信号仍需按落稳后的逻辑尺寸重排。
		if from_css_poll and _last_css_w > 0.0 and absf(css.x - _last_css_w) < 2.0 and absf(css.y - _last_css_h) < 2.0:
			return
		_last_css_w = css.x
		_last_css_h = css.y
		sz = css
	# 短横屏仍用横屏基准；窄屏内容由现有原位布局和 CSS 字号补偿处理。
	var portrait := sz.y > sz.x
	var target_scale_size := Vector2i(720, 1280) if portrait else Vector2i(1280, 720)
	if win.content_scale_size != target_scale_size:
		win.content_scale_size = target_scale_size
	_apply_responsive_layout(portrait)


func _layout_header() -> void:
	var content_top := maxf(56.0, ceilf(chrome_top.position.y + chrome_top.size.y + 5.0))
	for screen in screens.values():
		screen.offset_top = content_top
	if is_instance_valid(settings_close):
		# This unparented-by-container button can keep its previous portrait height
		# after rotation. Use the actual post-layout bounds for the scroll viewport.
		settings_close.reset_size()
		settings_close.position = SCREEN_BACK_POSITION + Vector2(0, content_top)
		settings_scroll.offset_top = ceilf(settings_close.position.y + settings_close.size.y) + 12.0
	_layout_toast()


func _apply_responsive_layout(portrait: bool) -> void:
	_portrait_mode = portrait
	reading_scale = _ui_display_scale()
	if is_instance_valid(skill_ring):
		skill_ring.layout()
	for label in get_tree().get_nodes_in_group("reading_labels"):
		_size_reading_label(label)
	for button in get_tree().get_nodes_in_group("reading_buttons"):
		_size_reading_button(button)
	if chrome_title:
		chrome_mark.custom_minimum_size = Vector2.ONE * (ceilf(31.0 / reading_scale) if portrait else 42.0)
		chrome_top.add_theme_constant_override("separation", ceili(5.0 / reading_scale) if portrait else 14)
		chrome_title.add_theme_font_size_override("font_size", ceili(16.0 / reading_scale) if portrait else maxi(30, ceili(16.0 / reading_scale)))
	if chrome_sub:
		chrome_sub.visible = not portrait and reading_scale >= 0.8
	if resource_bar:
		_layout_resource_bar()
		chrome_top.offset_top = 5 if portrait else 10
		chrome_top.offset_bottom = chrome_top.offset_top
		_refresh_top()
		_layout_header()
	# 各页返回键和正文共用触控尺寸，短屏也保留底部网页按钮的空间。
	var bottom := -ceilf(64.0 / reading_scale) if portrait or OS.has_feature("web") or reading_scale < 0.8 else -26.0
	var short_phone := size.y * reading_scale < 620.0
	if is_instance_valid(home_scroll):
		home_scroll.offset_bottom = bottom
	for body in get_tree().get_nodes_in_group("reading_pages"):
		body.offset_top = _nav_bottom() + 8
		body.offset_bottom = bottom
	if is_instance_valid(care_scroll):
		care_scroll.offset_bottom = bottom
	if is_instance_valid(dex_scroll):
		dex_scroll.offset_top = _nav_bottom() + 6
		dex_scroll.offset_bottom = bottom
	if home_mid:
		home_mid.vertical = portrait
		home_mid.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if portrait else Control.SIZE_EXPAND_FILL
		home_mid.add_theme_constant_override("separation", 12 if portrait else 16)
	if home_stage_panel:
		home_stage_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		home_stage_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if portrait else Control.SIZE_EXPAND_FILL
		if portrait:
			home_stage_panel.custom_minimum_size = Vector2(0, 280)
		else:
			home_stage_panel.custom_minimum_size = Vector2(560, 420)
	if home_scene:
		var room_height := 360 if short_phone else 410
		home_scene.custom_minimum_size = Vector2(0, room_height if portrait else 300)
		home_light.add_theme_font_size_override("font_size", maxi(20, ceili(16.0 / reading_scale)))
		home_light.custom_minimum_size = Vector2(ceilf(52.0 / reading_scale), ceilf(44.0 / reading_scale))
		home_light.reset_size()
		outing_button.add_theme_font_size_override("font_size", maxi(20, ceili(16.0 / reading_scale)))
		outing_button.custom_minimum_size.x = maxf(180.0, ceilf(132.0 / reading_scale))
		var side := maxf(48.0, ceilf(44.0 / reading_scale))
		if is_instance_valid(sound.home_weather):
			sound.home_weather.custom_minimum_size = Vector2.ONE * side
			sound.home_weather.offset_left = -12.0 - side
			sound.home_weather.offset_right = -12.0
			sound.home_weather.offset_top = 12.0
			sound.home_weather.offset_bottom = 12.0 + side
			sound.home_weather.add_theme_constant_override("icon_max_width", roundi(side * 0.65))
		if is_instance_valid(sky_label):
			sky_label.position = Vector2(-side * 1.6, side * 0.15)
			sky_label.size = Vector2(side * 1.5, side * 0.70)
	if home_side:
		home_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		home_side.custom_minimum_size.x = 0 if portrait else 300
	for b in home_buttons:
		if b == null or not is_instance_valid(b):
			continue
		var px := maxi(20, ceili(14.0 / reading_scale))
		var primary: bool = b == home_capture
		b.add_theme_font_size_override("font_size", px + (3 if primary else 0))
		b.add_theme_constant_override("icon_max_width", ceili(px * (2.35 if primary else 1.95)))
		for state in ["normal", "hover", "pressed", "disabled"]:
			var style: StyleBox = b.get_theme_stylebox(state)
			style.content_margin_left = px
			style.content_margin_right = px
		b.add_theme_constant_override("h_separation", ceili(px * 0.65))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var touch := (48 if primary else 44) if short_phone else (54 if primary else 48)
		b.custom_minimum_size = Vector2(0, maxf(54, ceilf(touch / reading_scale)))
	if home_shortcuts:
		home_shortcuts.columns = 2 if portrait or size.x > 1080 else 1
	if is_instance_valid(cap_samples_grid):
		_layout_sample_tiles()
	if cap_choice_row and is_instance_valid(cap_choice_row):
		cap_choice_row.vertical = portrait
		cap_choice_row.add_theme_constant_override("separation", 12 if portrait else 16)
	if cap_stage and is_instance_valid(cap_stage):
		# 竖屏给底部操作钮留空，避免被系统栏 / HTML 导入钮视觉挤兑
		cap_stage.offset_left = 28 if portrait else 60
		cap_stage.offset_right = -28 if portrait else -60
		cap_stage.offset_top = 56 if portrait else 60
		cap_stage.offset_bottom = bottom
	_layout_capture()
	_layout_petcare()
	_layout_battle()
	_layout_dex()
	# 已经显示的提示也需要缩到新画布宽度，不能保留横屏时的最小宽度。
	_layout_toast()


func _fit_scroll_body(scroll: ScrollContainer, body: Control, available_width: float) -> void:
	if not is_instance_valid(scroll) or not is_instance_valid(body):
		return
	# 始终预留纵向滚动条宽度，避免滚动条出现/消失时反复触发布局。
	# 宽度来自画布约束，不读可能已被旧横屏最小宽度撑大的 Scroll.size。
	var bar_width := scroll.get_v_scroll_bar().get_combined_minimum_size().x
	body.custom_minimum_size.x = maxf(available_width - bar_width, 0.0)


func _layout_capture() -> void:
	# 只调整现存控件：旋转屏幕不能重建确认/结果页或重新分配宠物与会话。
	var available_width := maxf(size.x - (56.0 if _portrait_mode else 120.0), 0.0)
	var compact := _portrait_mode or available_width < 1050.0
	if is_instance_valid(cap_confirm_row) and is_instance_valid(cap_confirm_ok) and is_instance_valid(cap_confirm_back):
		# 手机画布仍用 720 逻辑宽；按实际 CSS 缩放补偿字号和触达面积，不能把 15 逻辑像素当成 15 CSS 像素。
		var display_scale := _ui_display_scale()
		var phone := display_scale < 0.8 or _portrait_mode
		var touch_height := maxf(48.0, ceilf(48.0 / display_scale)) if phone else 48.0
		var button_font := maxi(20, ceili(16.0 / display_scale)) if phone else 20
		for text_label in cap_confirm_labels:
			var desktop_font := int(text_label.get_meta("confirm_desktop_font"))
			var css_font := float(text_label.get_meta("confirm_css_font"))
			text_label.add_theme_font_size_override("font_size", maxi(desktop_font, ceili(css_font / display_scale)) if phone else desktop_font)
		for action in cap_confirm_touch_buttons:
			action.add_theme_font_size_override("font_size", button_font)
			action.custom_minimum_size.y = touch_height
		cap_home_back.add_theme_font_size_override("font_size", button_font)
		cap_home_back.custom_minimum_size = Vector2(150, touch_height)
		cap_stage.offset_top = cap_home_back.position.y + touch_height + (12.0 / display_scale if phone else 4.0)
		# 预留 HTML「导入存档」+ iOS 底栏安全区；确认页同时会 suppress 导入钮。
		var bottom_css := _html_bottom_reserve_css() if phone else 24.0
		cap_stage.offset_bottom = -maxf(bottom_css, ceilf(bottom_css / display_scale)) if phone else -24.0
		cap_confirm_row.vertical = compact
		cap_confirm_row.add_theme_constant_override("separation", ceili(12.0 / display_scale) if phone else 16)
		var photo_height := 340.0
		if compact:
			var aspect := cap_photo_tex.get_width() / float(maxi(cap_photo_tex.get_height(), 1)) if cap_photo_tex else 1.5
			var max_photo_height := minf(240.0 / display_scale, maxf(160.0 / display_scale, cap_confirm_scroll.size.y * 0.48))
			photo_height = clampf(available_width / maxf(aspect, 0.1), 160.0 / display_scale, max_photo_height)
		cap_photo_rect.custom_minimum_size = Vector2(0, photo_height) if compact else Vector2(430, 340)
		cap_photo_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL if compact else Control.SIZE_FILL
		# 窄屏给确认栏明确宽度，避免 Autowrap 在宽度为 0 时一字竖排。
		cap_confirm_panel.custom_minimum_size = Vector2(maxf(available_width - 8.0, 0.0), 0) if compact else Vector2(560, 340)
		cap_confirm_text.add_theme_constant_override("separation", ceili(6.0 / display_scale) if phone else 8)
		var panel_style := cap_confirm_panel.get_theme_stylebox("panel") as StyleBoxFlat
		panel_style.content_margin_left = ceilf(12.0 / display_scale) if phone else 14.0
		panel_style.content_margin_right = panel_style.content_margin_left
		panel_style.content_margin_top = ceilf(12.0 / display_scale) if phone else 10.0
		panel_style.content_margin_bottom = panel_style.content_margin_top
		cap_coat_opt.add_theme_font_size_override("font_size", button_font)
		# ItemList 的行高来自字体高度 + v_separation；展开后每一行也要有真实触达面积。
		var line_height := cap_coat_opt.get_theme_font("font").get_height(button_font)
		cap_coat_opt.add_theme_constant_override("v_separation", maxi(4, ceili(touch_height - line_height)))
		cap_coat_opt.custom_minimum_size = Vector2(0, touch_height * 3.0 + 12.0)
		cap_confirm_ok.custom_minimum_size = Vector2(0 if phone else 260, touch_height)
		cap_confirm_back.custom_minimum_size = Vector2(0 if phone else 140, touch_height)
		cap_confirm_actions.vertical = available_width < cap_confirm_ok.get_minimum_size().x + cap_confirm_back.get_minimum_size().x + 12.0
		cap_confirm_ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL if phone else Control.SIZE_FILL
		cap_confirm_back.size_flags_horizontal = Control.SIZE_EXPAND_FILL if cap_confirm_actions.vertical else Control.SIZE_FILL
		_fit_scroll_body(cap_confirm_scroll, cap_confirm_body, available_width)
		for text_label in cap_confirm_labels:
			text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	elif is_instance_valid(cap_home_back):
		var display_scale := _ui_display_scale()
		_size_reading_button(cap_home_back)
		cap_stage.offset_top = _nav_bottom()
		var reserve := _html_bottom_reserve_css() if _portrait_mode else 64.0
		cap_stage.offset_bottom = -ceilf(reserve / display_scale) if _portrait_mode or OS.has_feature("web") else -24.0
	if is_instance_valid(cap_result_controls) and is_instance_valid(cap_result_name_edit):
		cap_result_controls.vertical = _portrait_mode
		cap_result_name_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cap_result_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cap_result_name_edit.custom_minimum_size.x = 0 if _portrait_mode else 260
		cap_result_name_edit.custom_minimum_size.y = maxf(48.0, ceilf(44.0 / reading_scale))
		cap_result_name_edit.add_theme_font_size_override("font_size", maxi(20, ceili(16.0 / reading_scale)))
		for picture in cap_result_images.get_children():
			picture.custom_minimum_size = Vector2(0, 220) if _portrait_mode else Vector2(340, 235)
			picture.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _portrait_mode else Control.SIZE_FILL
		_fit_scroll_body(cap_result_scroll, cap_result_body, available_width)
	if is_instance_valid(cap_stage):
		cap_stage.offset_right = -28 if _portrait_mode else -60


func _ui_display_scale() -> float:
	var scale := minf(get_viewport().get_stretch_transform().get_scale().x, get_viewport().get_stretch_transform().get_scale().y)
	if OS.has_feature("web"):
		# 按画布实际显示宽度换算触控尺寸和文字。
		# 高 DPR 的 canvas 像素尺寸不能代表用户看到的 CSS 尺寸。
		var css_width: Variant = JavaScriptBridge.eval("(function(){var c=document.getElementById('canvas');return c ? c.getBoundingClientRect().width : 0;})()")
		if (typeof(css_width) == TYPE_FLOAT or typeof(css_width) == TYPE_INT) and float(css_width) > 0.0:
			scale = float(css_width) / maxf(size.x, 1.0)
	return clampf(scale, 0.2, 1.0)


func _layout_petcare() -> void:
	if not is_instance_valid(care_scroll) or not is_instance_valid(care_hero):
		return
	care_hero_tex.custom_minimum_size = Vector2(160, 160) if _portrait_mode else Vector2(220, 180)
	_fit_scroll_body(care_scroll, care_body, size.x - 80.0)
	care_scroll.offset_right = -40
	care_hero.offset_top = _nav_bottom()
	if not care_hero.visible:
		care_scroll.offset_top = _nav_bottom()
	else:
		# 中文信息换行后可能高于原先固定的 194px，正文必须接在真实页眉之后。
		care_hero.offset_bottom = care_hero.offset_top + maxf(194.0, care_hero.get_combined_minimum_size().y)
		care_scroll.offset_top = maxf(258.0, care_hero.position.y + care_hero.size.y + 8.0)


func _fit_arena_art() -> void:
	if bt_scape == null or bt_bg.size.x < 1 or bt_bg.size.y < 1:
		return
	var image_size := bt_scape.get_size()
	var visible_height := image_size.x * bt_bg.size.y / bt_bg.size.x
	if visible_height >= image_size.y:
		bt_bg.texture = bt_scape
		return
	# Wide scenes should crop the sky, not the ground beneath the pets.
	var ground := AtlasTexture.new()
	ground.atlas = bt_scape
	ground.region = Rect2(0, (image_size.y - visible_height) * 0.79, image_size.x, visible_height)
	bt_bg.texture = ground

func _layout_battle() -> void:
	if not is_instance_valid(bt_content_scroll):
		return
	_fit_scroll_body(bt_content_scroll, bt_content, size.x - 80.0)
	var compact := _portrait_mode or size.x - 80.0 < 800.0
	# 两只伙伴等比例缩小到原高度的约 75%，左右共用同一条基线。
	var height := size.y * reading_scale
	var summary := _battle_result_ready()
	var split := not compact and (height < 760.0 if summary else height < 560.0 and size.x * reading_scale >= 640.0)
	# 短屏结算给战果留出空间，横屏让路遇伙伴和奖励并排。
	bt_hud.visible = not (summary and height < 360.0)
	bt_board.size_flags_stretch_ratio = 0.75 if split and summary and height < 560.0 else 1.5
	bt_feed.vertical = not (split and summary and not battle.get("review", false))
	bt_log.size_flags_vertical = Control.SIZE_FILL if bt_feed.vertical else Control.SIZE_SHRINK_CENTER
	bt_log.add_theme_constant_override("line_spacing", -ceili(2.0 / reading_scale) if summary and height < 360.0 else ceili((2.0 if summary else 4.0) / reading_scale))
	bt_content.vertical = not split
	bt_board.size_flags_vertical = Control.SIZE_EXPAND_FILL if split else Control.SIZE_FILL
	bt_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL if split else Control.SIZE_FILL
	var side := 120.0 if compact else (134.0 if split else 158.0)
	bt_actions.columns = 2 if compact or _battle_result_visible() else 4
	# Keep both fighters above the controls and the Web import button.
	var narrow_deck := not compact and not summary and height < 480.0
	bt_deck.vertical = not narrow_deck
	bt_pet_hp_lbl.visible = not narrow_deck or height >= 380.0
	bt_enemy_hp_lbl.visible = bt_pet_hp_lbl.visible
	for action in [bt_aid_btn, bt_swap_btn, bt_flee_btn, bt_pause_btn]:
		if not action.has_meta("long_text"):
			continue
		action.text = action.get_meta("short_text" if narrow_deck else "long_text")
	if bt_medal:
		bt_medal.visible = bt_medal.texture != null and (size.y * reading_scale >= 620.0 or battle.has("visitor"))
	bt_bg.custom_minimum_size.y = clampf(size.y * 0.30, 264.0, 465.0) if compact else (180.0 if split else 212.0)
	if narrow_deck:
		var arena_height := clampf((height - (246.0 if height < 380.0 else 282.0)) / reading_scale, 125.0, 185.0)
		bt_bg.custom_minimum_size.y = arena_height
		side = minf(side, floorf(arena_height * 0.75))
	if summary and compact:
		# 为顶栏、血条、路遇图、五行奖励、按钮和网页底栏留出空间。
		bt_bg.custom_minimum_size.y = clampf((height - 520.0) / reading_scale, 180.0, bt_bg.custom_minimum_size.y)
	for picture in [bt_enemy_tex, bt_pet_tex]:
		picture.get_parent().custom_minimum_size = Vector2(side, side)
	_battle_fit_log()
	bt_content_scroll.get_parent().offset_right = -40
	bt_content_scroll.get_parent().offset_bottom = -ceilf(64.0 / reading_scale) if _portrait_mode or OS.has_feature("web") else -16.0


func _layout_dex() -> void:
	if not is_instance_valid(dex_scroll) or not is_instance_valid(dex_body) or not dex_scroll.is_visible_in_tree():
		return
	_fit_scroll_body(dex_scroll, dex_body, size.x - 80.0)
	var available := maxf(size.x - 80.0 - dex_scroll.get_v_scroll_bar().get_combined_minimum_size().x, 1.0)
	var display_scale := _ui_display_scale()
	var cell_width := maxf(240.0, ceilf(128.0 / display_scale))
	var columns := clampi(int(floor((available + 12.0) / (cell_width + 12.0))), 1, 4)
	for label in dex_labels:
		var base := int(label.get_meta("desktop_font"))
		var css_size := 15.0 if base <= 16 else 17.0
		label.add_theme_font_size_override("font_size", maxi(base, ceili(css_size / display_scale)))
	for child in dex_body.get_children():
		if child.is_queued_for_deletion():
			continue
		if child.has_meta("dex_band"):
			child.vertical = available * display_scale < 620.0
		elif child is Button:
			child.custom_minimum_size.y = maxf(48.0, ceilf(44.0 / display_scale))
			child.add_theme_font_size_override("font_size", maxi(20, ceili(16.0 / display_scale)))
		elif child is GridContainer:
			child.columns = columns
			var tile_width := floorf((available - (columns - 1) * child.get_theme_constant("h_separation")) / columns)
			for cell: Label in child.get_children():
				cell.custom_minimum_size.x = minf(cell_width, available)
				var caption := String(cell.get_meta("coat_caption"))
				var text_width := cell.get_theme_font("font").get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, cell.get_theme_font_size("font_size")).x
				var room := tile_width - cell.get_theme_stylebox("normal").get_minimum_size().x
				cell.text = caption.replace("（", "\n（") if text_width > room else caption
	dex_scroll.offset_right = -40


# A trip is scheduled only in the cottage. The alarm is local to this
# session. A trip that actually started uses stored timestamps across boots.
var outing_rng := RandomNumberGenerator.new()
var outing_pet := ""
var outing_alarm := 0
var outing_button: Button
var outing_slot: CenterContainer
var outing_timer: Timer
var outing_info: Button
var outing_help: Label

func _build_outing() -> void:
	outing_rng.randomize()
	outing_slot = CenterContainer.new()
	outing_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home_scene.add_child(outing_slot)
	outing_button = reading_button("提前回家", 0)
	outing_button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	PixelUI.icon(outing_button, icon_tex("nav-02"), 42)
	_style_capture_action(outing_button)
	outing_button.pressed.connect(_outing_intervene)
	outing_slot.add_child(outing_button)
	outing_slot.hide()
	outing_timer = Timer.new()
	outing_timer.wait_time = 1.0
	outing_timer.timeout.connect(_outing_tick)
	add_child(outing_timer)
	outing_timer.start()

func _outing_now() -> int:
	return int(Time.get_unix_time_from_system())

func _outing_tick() -> void:
	if current_screen == "petcare":
		_update_outing_info()
		return
	# Resolve an existing trip while choosing a region, never during combat.
	if current_screen not in ["home", "explore"] or _import_ui_busy or (settings_layer and settings_layer.visible) or (credits_layer and credits_layer.visible):
		return
	var now := _outing_now()
	var trip: Dictionary = State.data.get("outing", {})
	if trip.get("phase") in ["away", "rest"]:
		if now >= Outing.due(trip) and State.save_error.is_empty():
			_finish_outing(now, false)
		elif current_screen == "home":
			_update_outing_view(now)
		return
	if current_screen != "home":
		return
	var pet := State.active_pet()
	if not Outing.eligible(State.data, pet, now) or not State.save_error.is_empty():
		outing_pet = ""
		return
	var ticks := Time.get_ticks_msec()
	if outing_pet != pet.id:
		outing_pet = pet.id
		outing_alarm = ticks + 1000 * outing_rng.randi_range(Outing.WAIT_MIN, Outing.WAIT_MAX)
		return
	if ticks < outing_alarm or life.greeting > 0:
		return
	var duration := outing_rng.randi_range(Outing.TRIP_MIN, Outing.TRIP_MAX)
	var candidate := Outing.begin(State.data, pet, now, duration, outing_rng.randi_range(0, 99))
	outing_pet = ""
	if not candidate.is_empty() and State.commit_transaction(candidate):
		_refresh_home()
		sound.cue("tap")

func _finish_outing(now: int, intervene: bool) -> void:
	var candidate := Outing.advance(State.data, now, intervene)
	if candidate.is_empty():
		return
	if not State.commit_transaction(candidate):
		_update_outing_view(now)
		return
	var trip: Dictionary = State.data.get("outing", {})
	var pet := State.get_pet(String(trip.get("id", "")))
	if current_screen == "home":
		_refresh_home()
		if String(trip.get("phase", "")) == "rest" and outing_slot.visible:
			home_scroll.scroll_vertical = 0
	_publish_qa_hook()
	toast("%s · %s" % [pet_display_name(pet, false), Outing.report(trip)], 5.0)
	if String(trip.get("phase", "")) == "home":
		sound.cue("hello")

func _outing_intervene() -> void:
	if current_screen == "home" and Outing.busy(State.data, State.active_pet().get("id", "")):
		_finish_outing(_outing_now(), true)

func _update_outing_view(now: int) -> void:
	var pet := State.active_pet()
	var busy := Outing.busy(State.data, pet.get("id", ""))
	outing_slot.visible = busy
	if not busy:
		home_pet_tex.show()
		return
	var trip: Dictionary = State.data.get("outing", {})
	var phase := String(trip.get("phase", ""))
	var away: bool = phase == "away"
	home_pet_tex.visible = not away
	if outing_button.get_meta("outing_phase", "") != phase:
		outing_button.set_meta("outing_phase", phase)
		outing_button.icon = icon_tex("nav-02" if away else "ic-06")
		outing_slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		outing_slot.anchor_top = 0.34 if away else 0.0
		outing_slot.anchor_bottom = 1.0 if away else 0.30
	var seconds := Outing.remaining(trip, now)
	var action := "提前回家" if away else "立即照料"
	outing_button.text = "重试保存" if seconds == 0 and not State.save_error.is_empty() else action
	var status := "在" + Outing.destination(pet) if away else "轻伤 · 养伤中"
	var clock := "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]
	var note := clock + (" 后回家 · 提前回家无道具" if away else " 后恢复 · 照料不需要道具")
	home_pet_info.add_theme_color_override("font_color", SKY if away else GOLD)
	home_pet_info.text = "%s · %s\n%s" % [pet_display_name(pet, false), status, note]

func _outing_guard() -> bool:
	var id := String(State.active_pet().get("id", ""))
	var trip: Dictionary = State.data.get("outing", {})
	if trip.get("phase") not in ["away", "rest"]:
		return false
	# Check the traveler before building the party even if another pet leads.
	# A tap can arrive after the deadline but before the next timer tick.
	var now := _outing_now()
	if now >= Outing.due(trip) and (State.save_error.is_empty() or id == trip.id):
		_finish_outing(now, false)
	if not Outing.busy(State.data, id):
		return false
	show_screen("home")
	# On a short phone, the roster can scroll the care button behind the toast.
	home_scroll.scroll_vertical = 0
	var away: bool = String(State.data.get("outing", {}).get("phase", "")) == "away"
	toast("伙伴外出中，可以提前回家。" if away else "伙伴在养伤，点立即照料就能恢复。", 3.0)
	return true

func _refresh_home() -> void:
	if home_pet_tex == null:
		return
	var pet := State.active_pet()
	first_visit = first_visit and State.pets().is_empty()
	home_brief.visible = not first_visit
	home_side.visible = not first_visit
	if is_instance_valid(resource_bar):
		resource_bar.visible = not first_visit
	if home_invite:
		home_invite.visible = first_visit
	if first_visit:
		home_pet_tex.hide()
		home_pet_info.text = "小屋还空着，带一只伙伴回家吧。"
		home_pet_info.add_theme_color_override("font_color", GOLD)
		return
	# 委托提示
	var collection := _collection_progress()
	home_dex_button.text = "图鉴 %d/%d" % [collection.seen.size(), collection.total]
	var c := State.ensure_commission()
	if bool(c.get("done", false)) and not bool(c.get("claimed", false)):
		home_commission_tip.text = "委托已完成 · 去领取进化材料 ×2"
	elif not bool(c.get("done", false)):
		home_commission_tip.text = "今日委托 · " + _commission_brief(int(c.idx))
	else:
		var next_idx: int = int(c.get("next_idx", State.commission_idx_for_date(State.tomorrow_str())))
		home_commission_tip.text = "明日约定 · " + _commission_brief(next_idx)
	home_goals.visible = not pet.is_empty()
	if home_goals.visible:
		_daily_goals(home_goals, c)
	if guide_tip:
		var gp := State.active_pet()
		if not gp.is_empty() and bool(gp.get("guide_evo", false)) and int(gp.get("stage", 1)) < 2:
			guide_tip.visible = true
			guide_tip.text = "伙伴养成 · 首次进化需 20 进化材料"
		else:
			guide_tip.visible = false
	# 伙伴切换行
	home_roster.visible = State.pets().size() > 1
	for ch in home_pet_row.get_children():
		ch.queue_free()
	for p in State.pets():
		var b := reading_button(String(p["name"]), 0)
		if Outing.busy(State.data, p.id):
			b.text += " · 外出" if String(State.data.get("outing", {}).get("phase", "")) == "away" else " · 养伤"
		if p["id"] == pet.get("id", ""):
			b.text = "▶" + b.text
		b.pressed.connect(func(pid := String(p["id"])) -> void:
			if not State.set_active(pid):
				toast(State.save_error, 4.5)
				return
			_refresh_home()
			if outing_slot.visible:
				home_scroll.scroll_vertical = 0
			_publish_qa_hook())
		home_pet_row.add_child(b)
	outing_slot.hide()
	home_pet_tex.show()
	if pet.is_empty():
		home_pet_tex.material = null
		home_pet_tex.texture = load_tex(PET_DIR + String(GameData.coat_info("cat", "orange")["pack"]) + ".png")
		home_pet_info.text = "拍照或选样本，收服第一只伙伴"
		life.bind_art()
		home_pet_info.add_theme_color_override("font_color", INK)
		return
	home_pet_tex.texture = pet_texture(pet)
	Appearance.apply(home_pet_tex, pet)
	life.bind_art()
	home_pet_info.add_theme_color_override("font_color", PixelUI.rank_color("S" if pet.get("variant") else GameData.SPECIES[pet["species"]]["tier"]))
	var st := GameData.stats_of(pet)
	var display := pet_display_name(pet, false)
	var species := String(GameData.SPECIES[pet["species"]]["name"])
	if not display.replace(" ", "").begins_with(species + "·"):
		display += " · " + species
	home_pet_info.text = "%s   Lv%d   ·   %s\n战力 %.0f  ·  亲密度 %d  ·  %s" % [
		display, int(pet["level"]), tier_badge(pet), float(st["power"]), int(pet["bond"]),
		"二段·成熟形" if int(pet["stage"]) >= 2 else "一段·本真形"]
	_update_outing_view(_outing_now())

func _pet_greeting(event: InputEvent) -> void:
	if outing_slot.visible or not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed):
		return
	life.greet()
	sound.cue("hello")
	Fx.burst(home_pet_tex, icon_tex("ic-06"), CORAL, 6, "", reduced_motion)

# ================= 收服 =================
var cap_stage: VBoxContainer
var cap_home_back: Button
var sample_entries: Array = []

func _build_capture() -> void:
	var s := make_screen()
	screens["capture"] = s
	bg_image(s, "BG-01")
	_reading_paper(s)
	cap_home_back = _add_screen_back("capture")
	cap_stage = VBoxContainer.new()
	cap_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	cap_stage.offset_left = 60
	cap_stage.offset_right = -60
	cap_stage.offset_top = 60
	cap_stage.offset_bottom = -24
	cap_stage.add_theme_constant_override("separation", 10)
	s.add_child(cap_stage)
	cap_stage.resized.connect(_layout_capture)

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
	_close_pattern_editor()
	cap_samples_grid = null
	cap_choice_row = null
	cap_keep_btn = null
	cap_confirm_row = null
	cap_confirm_scroll = null
	cap_confirm_body = null
	cap_confirm_panel = null
	cap_confirm_ok = null
	cap_confirm_back = null
	cap_confirm_actions = null
	cap_confirm_text = null
	cap_summary_label = null
	cap_confidence_label = null
	cap_coat_toggle = null
	cap_confirm_labels.clear()
	cap_confirm_touch_buttons.clear()
	cap_result_controls = null
	cap_result_scroll = null
	cap_result_body = null
	cap_result_images = null
	cap_result_name_row = null
	cap_result_name_edit = null
	for ch in cap_stage.get_children():
		ch.queue_free()
	_set_import_entry_suppressed(false)
	_layout_capture()

func _capture_session_is_current(expected_session: int) -> bool:
	return current_screen == "capture" and expected_session == cap_session


func _cap_abort_session(reset_ui: bool = true) -> void:
	_close_pattern_editor()
	# 统一作废：临时照片、识别 HTTP、匹配动画、上传回调
	cap_session += 1
	cap_match_session += 1
	cap_upload_token += 1
	cap_recog_active_seq = -1
	cap_finalize_busy = false
	cap_keep_btn = null
	if cap_match_tween and is_instance_valid(cap_match_tween):
		cap_match_tween.kill()
	cap_match_tween = null
	if cap_http:
		cap_http.queue_free()
		cap_http = null
	_web_clear_upload_session()
	cap_upload_bytes = PackedByteArray()
	cap_photo_tex = null
	cap_source = null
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
	# 确认页会藏起网页右下「导入存档」；作废收服会话（含从确认页直接返回小屋）时恢复。
	_set_import_entry_suppressed(false)
	if reset_ui and current_screen == "capture":
		_cap_show_source_choice()

func _cap_show_source_choice() -> void:
	_web_clear_upload_session()
	_cap_clear()
	var paper := panel_box(cap_stage, Vector2.ZERO, Vector2.ZERO)
	paper.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	paper.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	scroll.add_child(body)
	body.add_child(reading_label("遇见新伙伴", 26, GOLD))
	var p := Growth.progress(State.data)
	var usage := "专属伙伴 %d / %d" % [p.used, maxi(p.used, p.earned)]
	if p.used > p.earned:
		usage = "已保留 %d 只  ·  已解锁 %d 位" % [p.used, p.earned]
	body.add_child(reading_label(usage, 20, MINT))
	body.add_child(reading_label(Growth.next_goal(p), 16, SKY))
	cap_choice_row = BoxContainer.new()
	cap_choice_row.vertical = _portrait_mode
	cap_choice_row.add_theme_constant_override("separation", 12 if _portrait_mode else 16)
	cap_choice_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(cap_choice_row)
	var mine := _source_panel()
	mine.add_child(reading_label("我的宠物", 20, GOLD))
	var status := "拍照或从相册选择，同一张照片只能收服一次。"
	if p.full:
		status = "专属位已满，已有伙伴都已保留。可去养成、探索或体验样本。"
	mine.add_child(reading_label(status, 16, GOLD if p.full else INK))
	var pick := reading_button("选择照片上传", 0)
	PixelUI.icon(pick, icon_tex("nav-01"))
	_style_capture_action(pick)
	pick.disabled = p.full
	pick.pressed.connect(_cap_upload)
	mine.add_child(pick)
	var samples := _source_panel()
	samples.add_child(reading_label("样本照片库", 20, SKY))
	samples.add_child(reading_label("无需识别，不占专属位，也能解锁生境。", 16))
	var library := reading_button("打开样本库", 0)
	PixelUI.icon(library, icon_tex("nav-04"))
	library.pressed.connect(_cap_show_samples)
	samples.add_child(library)
	var goals := reading_button("查看成长目标", 0)
	goals.pressed.connect(_show_growth)
	body.add_child(goals)
	body.add_child(reading_label("照片如何使用", 20, GOLD))
	body.add_child(reading_label(UPLOAD_NOTICE, 16))
	body.add_child(reading_label("样本照片来自 Wikimedia Commons（CC BY / BY-SA / 公有领域）。", 15, MUTED))
	var cred_b := reading_button("样本致谢", 140)
	cred_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cred_b.pressed.connect(_show_credits)
	body.add_child(cred_b)
	_layout_capture()

func _source_panel() -> VBoxContainer:
	var panel := panel_box(cap_choice_row, Vector2.ZERO, Vector2.ZERO)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	return v

func _show_growth() -> void:
	_cap_clear()
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cap_stage.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 16)
	scroll.add_child(v)
	var p := Growth.progress(State.data)
	v.add_child(reading_label("伙伴成长", 26, GOLD))
	v.add_child(reading_label("探索胜利 %d 场  ·  已进化 %d 只" % [p.wins, p.evolved], 17, SKY))
	for i in Growth.STEPS.size():
		var done: bool = i <= p.rank
		var row := panel_box(v, Vector2.ZERO, Vector2.ZERO)
		var lines := VBoxContainer.new()
		row.add_child(lines)
		var reward := "%d 个专属位" % int(Growth.STEPS[i].slots)
		if i == 1:
			reward += "  ·  郊野田野"
		elif i == 2:
			reward += "  ·  山林"
		elif i == 0:
			reward += "  ·  城市公园"
		lines.add_child(reading_label(("✓ " if done else "") + reward, 19, MINT if done else GOLD))
		if not done:
			lines.add_child(reading_label(Growth.requirements(p, i), 16))
	if p.legacy:
		v.add_child(reading_label("原存档已保留全部生境。", 16, MINT))
	v.add_child(reading_label("喂食或获胜提升亲密度。达到 %d 后，专属伙伴可用新照片调整花纹。" % Growth.FRIEND_BOND, 16, MUTED))
	var back := reading_button("返回收服", 0)
	back.pressed.connect(_cap_show_source_choice)
	cap_stage.add_child(back)

func _admit_photo() -> bool:
	var p := Growth.progress(State.data)
	if p.full:
		toast("专属位已满。" + Growth.next_goal(p), 4.0)
		return false
	return true

func _cap_show_samples() -> void:
	_cap_clear()
	var panel := panel_box(cap_stage, Vector2.ZERO, Vector2.ZERO)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var gallery := VBoxContainer.new()
	panel.add_child(gallery)
	gallery.add_theme_constant_override("separation", 8)
	gallery.add_child(reading_label("样本照片库 · 点选一张", 22, GOLD))
	gallery.add_child(reading_label("上下滑动查看更多样本 · 照片来自 Wikimedia Commons", 15, MUTED))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	gallery.add_child(scroll)
	var grid := GridContainer.new()
	cap_samples_grid = grid
	var collection := _collection_progress()
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	var empty_style := StyleBoxEmpty.new()
	var focus_style := PixelUI.frame(Color.TRANSPARENT, GOLD, 2)
	focus_style.draw_center = false
	for e in sample_entries:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", empty_style)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(card)
		var content := VBoxContainer.new()
		content.name = "Content"
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_theme_constant_override("separation", 0)
		card.add_child(content)
		var photo := TextureRect.new()
		photo.name = "Photo"
		photo.texture = load("res://samples/" + String(e["file"]))
		photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(photo)
		var label := String(GameData.coat_info(e.species, e.coat)["name"]).get_slice("（", 0)
		if e.species not in ["cat", "dog"]:
			label = String(GameData.SPECIES[e.species]["name"])
		var key := Journal.key_for(e)
		var owned: bool = collection.lit.has(key)
		var seen: bool = collection.seen.has(key)
		var caption := reading_label(("✓ " if owned else "· " if seen else "") + label, 16, MINT if owned else SKY if seen else INK)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.add_theme_stylebox_override("normal", PixelUI.frame(Color("182f46"), Color("426280"), 2))
		caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(caption)
		var select_button := Button.new()
		select_button.name = "SelectSample"
		select_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		select_button.tooltip_text = label if label == String(GameData.SPECIES[e.species].name) else String(GameData.SPECIES[e.species].name) + " · " + label
		for style in ["normal", "hover", "pressed"]:
			select_button.add_theme_stylebox_override(style, empty_style)
		select_button.add_theme_stylebox_override("focus", focus_style)
		select_button.pressed.connect(_cap_pick_sample.bind(e))
		card.add_child(select_button)
	_layout_sample_tiles()
	# 底栏按当前触控尺寸参与排版，旋转时不覆盖最后一行。
	var back_row := HBoxContainer.new()
	back_row.add_theme_constant_override("separation", 12)
	gallery.add_child(back_row)
	var back := reading_button("← 返回", 140)
	back.pressed.connect(_cap_show_source_choice)
	back_row.add_child(back)
	var cred_b := reading_button("样本致谢", 140)
	cred_b.pressed.connect(_show_credits)
	back_row.add_child(cred_b)

func _layout_sample_tiles() -> void:
	cap_samples_grid.columns = 2 if _portrait_mode else 5
	for card in cap_samples_grid.get_children():
		var photo := card.get_node("Content/Photo") as TextureRect
		photo.custom_minimum_size.y = 214 if _portrait_mode else 148

func _cap_pick_sample(entry: Dictionary) -> void:
	# 切到样本：清空上次上传字节，避免摘要串到旧上传图
	cap_session += 1
	cap_match_session += 1
	cap_upload_token += 1
	_web_clear_upload_session()
	if cap_http:
		cap_http.queue_free()
		cap_http = null
	cap_recog_active_seq = -1
	cap_upload_bytes = PackedByteArray()
	cap_from_upload = false
	cap_unverified = false
	cap_recog_confidence = -1.0
	cap_photo_ref = "res://samples/" + String(entry["file"])
	cap_photo_hash = "sample|" + String(entry["file"])
	cap_photo_tex = load(cap_photo_ref)
	cap_source = null
	cap_species = String(entry["species"])
	cap_coat = String(entry["coat"])
	cap_ai_species = cap_species
	cap_ai_coat = cap_coat
	cap_manual_corrected = false
	cap_recog_features = []
	cap_recog_confidence = -1.0
	_cap_show_confirm()

func _cap_upload() -> void:
	if not _admit_photo():
		_cap_show_source_choice()
		return
	if OS.has_feature("web"):
		_web_pick_file()
	else:
		toast("当前环境不支持网页上传，请用样本照片库。", 3.5)

# Bound to a single picker token. A supplementary photo never enters recognition.
var supplement_id := ""
var _upload_poll_timer: Timer = null

func _eval_upload_js(code: String) -> Variant:
	# The release template supports eval but not JavaScriptObject callbacks/interfaces.
	if not OS.has_feature("web"):
		return null
	return JavaScriptBridge.eval(code, true)

# 记录最近一次要求的状态，供原生 QA 断言（原生环境没有网页「导入存档」）。
var import_entry_suppressed := false

func _set_import_entry_suppressed(suppressed: bool) -> void:
	import_entry_suppressed = suppressed
	if not OS.has_feature("web"):
		return
	_eval_upload_js(
		"window.__PP_setImportEntrySuppressed && window.__PP_setImportEntrySuppressed(%s);"
		% ("true" if suppressed else "false")
	)

func _html_bottom_reserve_css() -> float:
	# 导入钮约 40px + 底边距（含 iOS safe-area）+ 余量。非 Web 用固定值。
	if not OS.has_feature("web"):
		return 96.0
	var raw = JavaScriptBridge.eval("""
	(function(){
		var safe = 0;
		try {
			var probe = document.createElement('div');
			probe.style.cssText = 'position:absolute;visibility:hidden;padding-bottom:env(safe-area-inset-bottom,0px);';
			document.body.appendChild(probe);
			safe = parseFloat(getComputedStyle(probe).paddingBottom) || 0;
			probe.remove();
		} catch (e) {}
		return Math.max(96, 40 + Math.max(12, safe) + 20);
	})();
	""", true)
	if typeof(raw) in [TYPE_FLOAT, TYPE_INT] and float(raw) > 0.0:
		return float(raw)
	return 96.0

func _web_clear_upload_session() -> void:
	supplement_id = ""
	cap_upload_token += 1
	if _upload_poll_timer != null:
		_upload_poll_timer.stop()
		_upload_poll_timer.queue_free()
		_upload_poll_timer = null
	_eval_upload_js("""
		(function(){
			var session = window.__pp_upload_session;
			if (session && typeof session.cleanup === 'function') session.cleanup();
			else if (session) session.cancelled = true;
			try { delete window.__pp_upload_session; } catch(e) { window.__pp_upload_session = null; }
			try { delete window.__pp_upload_mailbox; } catch(e) { window.__pp_upload_mailbox = null; }
			var old = document.getElementById('pp_file_input');
			if (old) { old.onchange = null; old.oncancel = null; old.remove(); }
			var overlay = document.getElementById('pp-photo-overlay');
			if (overlay) {
				overlay.classList.remove('open');
				overlay.setAttribute('aria-hidden', 'true');
			}
			var canvas = document.getElementById('canvas');
			if (canvas) canvas.classList.remove('pp-overlay-block');
		})();
	""")

func _web_pick_file() -> void:
	_web_clear_upload_session()
	var opened = _eval_upload_js("""
	(function(){
		var old = document.getElementById('pp_file_input');
		if (old) old.remove();
		var token = %d;
		var session = { token: token, cancelled: false, decoding: false };
		window.__pp_upload_session = session;
		var overlay = document.getElementById('pp-photo-overlay');
		var slot = document.getElementById('pp-photo-input-slot');
		var cancelBtn = document.getElementById('pp-photo-cancel');
		var status = document.getElementById('pp-photo-status');
		var i = document.createElement('input');
		i.type = 'file'; i.id = 'pp_file_input';
		i.accept = 'image/jpeg,image/png,image/webp,image/heic,image/heif,image/*,.heic,.heif';
		// Keep a visible native control: its own trusted DOM tap opens the system chooser.
		// No capture attribute, so iPhone can offer both the photo library and camera.
		i.setAttribute('aria-labelledby', 'pp-photo-label');
		i.setAttribute('aria-describedby', 'pp-photo-help');
		// Warm only the chosen recognition connection while the system picker is open.
		// No image, API call or automatic POST retry is involved.
		var warm = null;
		i.addEventListener('click', function () {
			if (warm || session.localOnly || !isCurrent()) return;
			try {
				var service = new URL(%s);
				if (service.protocol !== 'https:') return;
				warm = document.createElement('link');
				warm.rel = 'preconnect';
				warm.href = service.origin;
				warm.crossOrigin = 'anonymous';
				document.head.appendChild(warm);
			} catch (_) {}
		});
		function isCurrent() {
			return !session.cancelled && window.__pp_upload_session === session;
		}
		function setCanvasBlocked(on) {
			var canvas = document.getElementById('canvas');
			if (!canvas) return;
			if (on) canvas.classList.add('pp-overlay-block');
			else canvas.classList.remove('pp-overlay-block');
		}
		var help = document.getElementById('pp-photo-help');
		var title = document.getElementById('pp-photo-title');
		var use = document.getElementById('pp-cam-use');
		var labels = [help, title, use].filter(Boolean).map(el => [el, el.textContent]);
		session.useLocally = function () {
			if (!isCurrent()) return;
			session.localOnly = true;
			if (title) title.textContent = '用新照片调整花纹';
			if (use) use.textContent = '使用照片';
			if (help) help.textContent = '仅在本机提取花纹，不上传照片。原相遇照会保留。';
		};
		function cleanup() {
			session.cancelled = true;
			if (warm) warm.remove();
			if (session.cancelImage) session.cancelImage();
			if (session.disposeCamera) session.disposeCamera();
			i.onchange = null; i.oncancel = null; i.remove();
			if (cancelBtn) cancelBtn.removeEventListener('click', cancel);
			if (overlay) overlay.removeEventListener('click', onBackdrop);
			document.removeEventListener('keydown', onKey);
			// Late cleanup from an older picker must not close the current picker.
			if (window.__pp_upload_session !== session) return;
			if (session.localOnly) labels.forEach(([el, text]) => { el.textContent = text; });
			if (overlay) {
				if (overlay.contains(document.activeElement)) document.activeElement.blur();
				overlay.classList.remove('open');
				overlay.setAttribute('aria-hidden', 'true');
			}
			setCanvasBlocked(false);
			try { delete window.__pp_upload_session; } catch(e) { window.__pp_upload_session = null; }
		}
		function deliver(value) {
			if (!isCurrent()) return;
			window.__pp_upload_mailbox = { token: String(token), payload: String(value) };
			cleanup();
		}
		function cancel() { deliver('__CANCEL_PICKER__'); }
		function onBackdrop(e) { if (e.target === overlay) cancel(); }
		function onKey(e) {
			if (isCurrent() && (e.key === 'Escape' || e.key === 'Esc')) { e.preventDefault(); cancel(); }
		}
		session.cleanup = cleanup;
		i.oncancel = cancel;
		i.onchange = function(){ return readPhoto(i.files && i.files[0]); };
		async function readPhoto(f, frame) {
			if (!isCurrent() || session.decoding) return;
			if (!f && !frame) {
				cancel();
				return;
			}
			session.decoding = true;
			i.disabled = true;
			if (status) status.textContent = '正在读取照片…可以取消并返回游戏。';
			var name = (f && f.name || '').toLowerCase();
			var type = (f && f.type || '').toLowerCase();
			var isHeic = type.indexOf('heic') >= 0 || type.indexOf('heif') >= 0 || name.endsWith('.heic') || name.endsWith('.heif');
			function ppDecodeImage(file) {
				return new Promise(function(resolve, reject) {
					var img = new Image(), url = '', settled = false, disposed = false;
					function dispose() {
						if (disposed) return;
						disposed = true;
						img.onload = null; img.onerror = null;
						img.removeAttribute('src');
						if (url) { URL.revokeObjectURL(url); url = ''; }
						if (session.cancelImage === cancelDecode) session.cancelImage = null;
					}
					function cancelDecode() {
						dispose();
						if (!settled) { settled = true; resolve(null); }
					}
					session.cancelImage = cancelDecode;
					img.onload = function() {
						if (settled) return;
						if (!isCurrent()) { cancelDecode(); return; }
						settled = true;
						resolve({ source: img, width: img.naturalWidth, height: img.naturalHeight, close: dispose });
					};
					img.onerror = function() {
						if (settled) return;
						settled = true; dispose(); reject(new Error('image decode failed'));
					};
					try { url = URL.createObjectURL(file); img.src = url; }
					catch (err) { settled = true; dispose(); reject(err); }
				});
			}
			async function ppEncodeOriented(file) {
				var maxSide = 1280;
				var bmp = frame || null;
				if (!bmp && typeof createImageBitmap === 'function') {
					try { bmp = await createImageBitmap(file, { imageOrientation: 'from-image' }); }
					catch (e1) {
						if (!isCurrent()) return '';
						// Older implementations may reject the orientation option.
						try { bmp = await createImageBitmap(file); } catch (e2) {}
					}
				}
				// Safari can display HEIC even when its bitmap API cannot decode that file.
				if (!bmp && isCurrent()) bmp = await ppDecodeImage(file);
				try {
					if (!isCurrent() || !bmp) return '';
					if (!(bmp.width > 0 && bmp.height > 0)) throw new Error('empty image');
					var sc = Math.min(1, maxSide / Math.max(bmp.width, bmp.height));
					var w = Math.max(1, Math.round(bmp.width * sc));
					var h = Math.max(1, Math.round(bmp.height * sc));
					var canvas = document.createElement('canvas');
					canvas.width = w; canvas.height = h;
					var ctx = canvas.getContext('2d');
					if (!ctx) throw new Error('canvas unavailable');
					ctx.drawImage(bmp.source || bmp, 0, 0, w, h);
					var jpeg = canvas.toDataURL('image/jpeg', 0.85);
					if (jpeg.indexOf('data:image/jpeg;base64,') !== 0) throw new Error('JPEG encoding failed');
					return jpeg.split(',')[1] || '';
				} finally {
					if (bmp && bmp.close) bmp.close();
				}
			}
			try {
				var b64 = await ppEncodeOriented(f);
				deliver(b64);
			} catch (err) {
				deliver(isHeic ? '__ERR_HEIC__' : '__ERR_DECODE__');
			}
		}
		if (!overlay || !slot || !cancelBtn) { cleanup(); return 'missing'; }
		cancelBtn.addEventListener('click', cancel);
		overlay.addEventListener('click', onBackdrop);
		document.addEventListener('keydown', onKey);
		slot.appendChild(i);
		if (window.ppBindCamera) {
			session.disposeCamera = window.ppBindCamera(function(frame){ return readPhoto(null, frame); });
		}
		if (status) status.textContent = '';
		setCanvasBlocked(true);
		overlay.classList.add('open');
		overlay.setAttribute('aria-hidden', 'false');
		// Opening this layer needs no activation. Only the next physical input/label tap
		// requests files; never forward a Godot canvas gesture through input.click().
		try { i.focus(); } catch (e) {}
		return overlay.classList.contains('open') ? 'ok' : 'failed';
	})();
	""" % [cap_upload_token, JSON.stringify(_recog_endpoint())])
	if str(opened) != "ok":
		_web_clear_upload_session()
		toast("照片选择器未能打开，请刷新页面后重试。", 4.5)
		return
	_start_upload_mailbox_poll()

func _start_upload_mailbox_poll() -> void:
	if _upload_poll_timer != null:
		return
	_upload_poll_timer = Timer.new()
	_upload_poll_timer.wait_time = 0.2
	_upload_poll_timer.one_shot = false
	_upload_poll_timer.autostart = true
	_upload_poll_timer.timeout.connect(_poll_upload_mailbox)
	add_child(_upload_poll_timer)

func _poll_upload_mailbox() -> void:
	if _upload_poll_timer == null:
		return
	if current_screen != "capture":
		_web_clear_upload_session()
		return
	var raw = _eval_upload_js("""
	(function(){
		var event = window.__pp_upload_mailbox;
		if (!event) return '';
		delete window.__pp_upload_mailbox;
		return JSON.stringify(event);
	})();
	""")
	if typeof(raw) != TYPE_STRING:
		_web_clear_upload_session()
		toast("照片读取结果未能接收，请重新选择照片。", 4.0)
		return
	if String(raw).is_empty():
		return
	var event = JSON.parse_string(String(raw))
	if typeof(event) != TYPE_DICTIONARY:
		return
	if typeof(event.get("token")) != TYPE_STRING or event["token"] != str(cap_upload_token):
		return
	if typeof(event.get("payload")) != TYPE_STRING:
		_web_clear_upload_session()
		toast("照片读取结果无效，请重新选择照片。", 4.0)
		return
	_on_web_file([event["payload"]])

func _on_web_file(args: Array) -> void:
	var target := supplement_id
	_web_clear_upload_session()
	if not target.is_empty():
		_receive_supplement(target, args)
		return
	if args.is_empty():
		return
	var b64 := String(args[0])
	if b64 == "__CANCEL_PICKER__":
		return
	if b64 == "__ERR_PICKER__":
		toast("照片选择器未加载，请刷新页面后重试。", 4.0)
		return
	# 新上传开启会话，丢弃样本路径残留
	cap_session += 1
	cap_match_session += 1
	if b64 == "__ERR_HEIC__":
		toast("当前浏览器无法读取这张 HEIC/HEIF 照片，请改用 JPG/PNG 后重试。", 4.5)
		return
	if b64 == "__ERR_DECODE__":
		toast("这张图片无法解码，请换一张 JPEG/PNG。", 4.0)
		return
	cap_upload_bytes = Marshalls.base64_to_raw(b64)
	var img := _decode_image_buffer(cap_upload_bytes)
	if img == null:
		toast("这张图片读不出来，换一张试试。", 3.5)
		return
	cap_from_upload = true
	cap_unverified = false
	cap_photo_ref = ""
	# 与确认、落档共用判重规则。已收服的照片无需再次上传识别。
	var existing := _find_existing_capture_pet(_photo_content_hash())
	if not existing.is_empty():
		_redirect_existing_capture(existing)
		return
	cap_photo_tex = ImageTexture.create_from_image(img)
	cap_recog_features = []
	cap_recog_label = ""
	cap_recog_confidence = -1.0
	_cap_recognize(img)

func _recog_endpoint() -> String:
	# 网页和项目配置可覆盖默认的识别服务地址。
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
	if not _admit_photo():
		_cap_abort_session()
		return
	_cap_clear()
	cap_stage.add_child(lbl("正在识别这张照片…", 24, Color(1.0, 0.85, 0.4)))
	cap_stage.add_child(reading_label("Kimi 正在识别物种与花色。你可以返回小屋。", 16, MUTED))
	var small: Image = img.duplicate()
	var max_side := 768.0
	var sc := minf(1.0, max_side / float(maxi(small.get_width(), small.get_height())))
	if sc < 1.0:
		small.resize(maxi(1, int(small.get_width() * sc)), maxi(1, int(small.get_height() * sc)), Image.INTERPOLATE_LANCZOS)
	cap_source = small
	var jpg := small.save_jpg_to_buffer(0.82)
	var payload := JSON.stringify({"image": Marshalls.raw_to_base64(jpg)})
	# 作废旧请求：新会话绑定序号与照片摘要；旧回调不得写结果或释放新 HTTPRequest
	if cap_http:
		cap_http.queue_free()
		cap_http = null
	cap_recog_seq += 1
	cap_recog_active_seq = cap_recog_seq
	cap_recog_digest = _digest_bytes(jpg)
	var seq := cap_recog_active_seq
	var digest := cap_recog_digest
	cap_http = HTTPRequest.new()
	cap_http.timeout = 105.0  # Allow the Worker deadline (90 s) plus network transit.
	add_child(cap_http)
	cap_http.request_completed.connect(func(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
		_on_recog_done(seq, digest, result, code, headers, body))
	var url := _recog_endpoint()
	if cap_http.request(url, ["Content-Type: application/json"], HTTPClient.METHOD_POST, payload) != OK:
		_recog_unavailable("识别服务连接失败")

func _on_recog_done(seq: int, digest: String, result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	# 旧回调：不碰当前 HTTPRequest，不写确认页
	if seq != cap_recog_active_seq or digest != cap_recog_digest:
		return
	if current_screen != "capture":
		return
	if cap_http:
		cap_http.queue_free()
		cap_http = null
	if result != HTTPRequest.RESULT_SUCCESS:
		_recog_unavailable("识别服务暂时不可用或已超时")
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if code == 200 and typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("ok")) == TYPE_BOOL and parsed["ok"]:
		if seq != cap_recog_active_seq or current_screen != "capture":
			return
		var species = parsed.get("species")
		var coat = parsed.get("coat")
		var confidence = parsed.get("confidence")
		if (typeof(species) != TYPE_STRING or not GameData.SPECIES.has(species)
				or typeof(coat) != TYPE_STRING or not State._coat_exists(species, coat)
				or typeof(parsed.get("features")) != TYPE_ARRAY
				or typeof(confidence) not in [TYPE_INT, TYPE_FLOAT]
				or not is_finite(float(confidence)) or confidence < 0.7 or confidence > 1.0):
			_recog_unavailable("识别结果无效，请重新选择照片。")
			return
		cap_species = String(parsed["species"])
		cap_coat = String(parsed["coat"])
		cap_recog_features = []
		for f in parsed.get("features", []):
			var fs := String(f)
			if _feature_usable(fs):
				cap_recog_features.append(fs)
		cap_recog_confidence = float(confidence)
		cap_unverified = false
		cap_ai_species = cap_species
		cap_ai_coat = cap_coat
		cap_coat = Appearance.match_coat(cap_species, cap_ai_coat, cap_recog_features)
		cap_manual_corrected = false
		cap_recog_label = "识别结果（物种已锁定，可修正花色）："
		_cap_show_confirm()
		return
	# 非 200 也先解析正文 reason；明确拒绝走 abort，不可达/未知走 unavailable（不开手选）
	var reason := ""
	if typeof(parsed) == TYPE_DICTIONARY:
		reason = String(parsed.get("reason", ""))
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
	if cap_http:
		cap_http.queue_free()
		cap_http = null
	cap_photo_tex = null
	cap_source = null
	cap_photo_ref = ""
	cap_upload_bytes = PackedByteArray()
	cap_from_upload = false
	cap_unverified = false
	cap_recog_features = []
	cap_recog_label = ""
	cap_recog_confidence = -1.0
	toast(why, 4.5)
	_cap_show_source_choice()

func _recog_unavailable(why: String) -> void:
	# 不可达/超时/连接失败：不开手选，提示用样本库并回来源选择
	if cap_http:
		cap_http.queue_free()
		cap_http = null
	cap_unverified = false
	cap_photo_tex = null
	cap_source = null
	cap_photo_ref = ""
	cap_upload_bytes = PackedByteArray()
	cap_from_upload = false
	cap_recog_features = []
	cap_recog_label = ""
	cap_recog_confidence = -1.0
	toast("识别暂不可用，请用样本库（%s）" % why, 4.5)
	_cap_show_source_choice()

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

# 只调整展示文案，保留识别原文。精简字体不含“朵”“胡”等字。
func _feature_for_display(text: String, supported: String) -> String:
	var result := text.strip_edges()
	if not supported.contains("朵"):
		result = result.replace("耳朵", "耳")
	if not supported.contains("胡"):
		result = result.replace("胡须", "须")
	for ch in result:
		if not supported.contains(ch):
			return ""
	return result

var cap_sp_opt: ItemList
var cap_coat_opt: ItemList
var cap_photo_rect: TextureRect
var cap_confidence_label: Label
var cap_feat_label: Label
var cap_confirm_row: BoxContainer
var cap_confirm_scroll: ScrollContainer
var cap_confirm_body: VBoxContainer
var cap_confirm_panel: PanelContainer
var cap_confirm_ok: Button
var cap_confirm_back: Button
var cap_confirm_actions: BoxContainer
var cap_confirm_text: VBoxContainer
var cap_summary_label: Label
var cap_coat_toggle: Button
var cap_confirm_labels: Array[Label] = []
var cap_confirm_touch_buttons: Array[Button] = []
var cap_result_scroll: ScrollContainer
var cap_result_body: VBoxContainer
var cap_result_images: HBoxContainer
var cap_result_controls: BoxContainer
var cap_result_name_row: HBoxContainer
var cap_result_name_edit: LineEdit

func _cap_confirm_label(text: String, desktop_font: int, css_font: int, color: Color = Color(0.85, 0.9, 1.0)) -> Label:
	var text_label := lbl(text, desktop_font, color)
	text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_label.set_meta("confirm_desktop_font", desktop_font)
	text_label.set_meta("confirm_css_font", css_font)
	cap_confirm_labels.append(text_label)
	return text_label


func _cap_show_confirm() -> void:
	# 未识别成功的上传不能通过确认页获得手选入口。
	if cap_from_upload and (cap_unverified or cap_ai_species == ""):
		_recog_unavailable("照片尚未识别成功")
		return
	var confirm_session := cap_session
	_cap_clear()
	cap_stage.add_child(_cap_confirm_label("识别与关键特征确认", 24, 20, Color(1.0, 0.85, 0.4)))

	# 可滚动内容 + 底部固定操作行：竖屏避免确认钮被挤出画布
	var scroll := ScrollContainer.new()
	cap_confirm_scroll = scroll
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cap_stage.add_child(scroll)
	var body := VBoxContainer.new()
	cap_confirm_body = body
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)
	# BoxContainer 可原位切换方向，旋转时保留选择、识别状态和已有信号。
	var row := BoxContainer.new()
	cap_confirm_row = row
	row.vertical = _portrait_mode
	row.add_theme_constant_override("separation", 12 if _portrait_mode else 16)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(row)

	cap_photo_rect = TextureRect.new()
	cap_photo_rect.texture = cap_photo_tex
	cap_photo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# 原照片完整可见，不再把横向撑满当成裁切主体的理由。
	cap_photo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _portrait_mode:
		cap_photo_rect.custom_minimum_size = Vector2(0, 200)
		cap_photo_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		cap_photo_rect.custom_minimum_size = Vector2(430, 340)
	row.add_child(cap_photo_rect)

	var panel_size := Vector2(0, 0) if _portrait_mode else Vector2(560, 340)
	var p := panel_box(row, Vector2.ZERO, panel_size)
	cap_confirm_panel = p
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _portrait_mode:
		p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		p.custom_minimum_size = Vector2(0, 0)
	var v := VBoxContainer.new()
	cap_confirm_text = v
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_child(v)
	if cap_from_upload:
		v.add_child(_cap_confirm_label("识别结果 · 物种已确认", 16, 14))
	else:
		v.add_child(_cap_confirm_label("样本照片 · 物种与花色固定", 16, 14))
	cap_summary_label = _cap_confirm_label("", 26, 20, Color(1.0, 0.95, 0.75))
	v.add_child(cap_summary_label)
	# 隐藏的 ItemList 保留权威值、锁定约束和既有信号；只读信息不再伪装成两个可编辑列表。
	cap_sp_opt = ItemList.new()
	cap_sp_opt.select_mode = ItemList.SELECT_SINGLE
	cap_sp_opt.visible = false
	for sid in GameData.SPECIES.keys():
		cap_sp_opt.add_item(String(GameData.SPECIES[sid]["name"]))
		cap_sp_opt.set_item_metadata(cap_sp_opt.item_count - 1, sid)
	var sp_idx := GameData.SPECIES.keys().find(cap_species)
	if sp_idx >= 0:
		cap_sp_opt.select(sp_idx)
	# 物种来自样本或成功识别；信号也不能反写权威状态。
	cap_sp_opt.item_selected.connect(func(_i: int) -> void:
		if _capture_session_is_current(confirm_session):
			_cap_select_choice(cap_sp_opt, cap_species))
	v.add_child(cap_sp_opt)
	cap_coat_toggle = btn("修正花色", 0)
	cap_coat_toggle.visible = _cap_can_edit_coat()
	cap_coat_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_coat_toggle.pressed.connect(func() -> void:
		if not _capture_session_is_current(confirm_session) or not _cap_can_edit_coat():
			return
		cap_coat_opt.visible = not cap_coat_opt.visible
		cap_coat_toggle.text = "收起花色选项" if cap_coat_opt.visible else "修正花色"
		if cap_coat_opt.visible:
			cap_coat_opt.ensure_current_is_visible()
			cap_confirm_scroll.ensure_control_visible.call_deferred(cap_coat_opt))
	v.add_child(cap_coat_toggle)
	cap_confirm_touch_buttons.append(cap_coat_toggle)
	cap_coat_opt = ItemList.new()
	cap_coat_opt.select_mode = ItemList.SELECT_SINGLE
	cap_coat_opt.visible = false
	cap_coat_opt.max_columns = 1
	cap_coat_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(cap_coat_opt)
	# 上传识别成功：锁定物种只改花色；样本库：物种花色都固定。识别不可用不开手选（走样本库）。
	_cap_set_choice_locked(cap_sp_opt, true)
	cap_feat_label = _cap_confirm_label("", 18, 16)
	v.add_child(cap_feat_label)
	_cap_rebuild_coats()
	if cap_from_upload and not cap_unverified and cap_recog_confidence >= 0.0:
		cap_confidence_label = _cap_confirm_label("", 15, 14, Color(0.75, 0.8, 0.9))
		v.add_child(cap_confidence_label)
	_cap_update_features()

	var brow := BoxContainer.new()
	cap_confirm_actions = brow
	brow.add_theme_constant_override("separation", 12)
	brow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_stage.add_child(brow)
	var ok := btn("确认无误 · 匹配已有形象", 0 if _portrait_mode else 260)
	cap_confirm_ok = ok
	cap_confirm_touch_buttons.append(ok)
	_style_capture_action(ok)
	if _portrait_mode:
		ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ok.custom_minimum_size = Vector2(0, 52)
	ok.pressed.connect(func() -> void:
		if _capture_session_is_current(confirm_session) and cap_confirm_ok == ok:
			_cap_start_ritual())
	brow.add_child(ok)
	var back := btn("换一张", 100 if _portrait_mode else 140)
	cap_confirm_back = back
	cap_confirm_touch_buttons.append(back)
	if _portrait_mode:
		back.custom_minimum_size = Vector2(100, 52)
	back.pressed.connect(func() -> void:
		if _capture_session_is_current(confirm_session) and cap_confirm_back == back:
			_cap_abort_session(true))
	brow.add_child(back)
	if cap_from_upload:
		# Species alone cannot identify a pet. Only the player can opt in.
		var companion := State.active_pet()
		if companion.get("species") == cap_species and Growth.supplement_ready(companion):
			var update := reading_button("给当前伙伴更新花纹", 0)
			body.add_child(_cap_confirm_label("如果这是「%s」，可只更新造型，保留等级、相遇照。" % companion.name, 16, 14, MINT))
			body.add_child(update)
			update.pressed.connect(func() -> void:
				if _capture_session_is_current(confirm_session) and State.active_pet().get("id") == companion.id:
					_preview_supplement(companion.id, cap_photo_tex))
		var notice := _cap_confirm_label(UPLOAD_NOTICE, 14, 14, Color(1.0, 0.88, 0.6))
		body.add_child(notice)
	_set_import_entry_suppressed(true)
	scroll.resized.connect(_layout_capture)
	_layout_capture()
	# 首帧滚动区宽高可能尚未落稳；再排一次，避免窄宽导致中文一字竖排。
	call_deferred("_layout_capture")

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
	var on_selected := _on_coat_selected.bind(cap_session)
	if not cap_coat_opt.item_selected.is_connected(on_selected):
		cap_coat_opt.item_selected.connect(on_selected)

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

func _on_coat_selected(i: int, expected_session: int) -> void:
	if not _capture_session_is_current(expected_session):
		return
	if not _cap_can_edit_coat():
		_cap_select_choice(cap_coat_opt, cap_coat)
		return
	if i < 0 or i >= cap_coat_opt.item_count:
		return
	var previous := cap_coat
	cap_coat = String(cap_coat_opt.get_item_metadata(i))
	if cap_coat != previous:
		cap_manual_corrected = true
		# 手改花色后不再展示旧识别特征，避免与玩家修正打架
		cap_recog_features = []
		cap_recog_confidence = -1.0
	cap_coat_opt.visible = false
	cap_coat_toggle.text = "修正花色"
	_cap_update_features()

func _cap_update_features() -> void:
	# 展示从权威状态读取，不能通过程序改选或迟到信号绕过锁定。
	_cap_select_choice(cap_sp_opt, cap_species)
	_cap_select_choice(cap_coat_opt, cap_coat)
	var coat := GameData.coat_info(cap_species, cap_coat)
	var sp: Dictionary = GameData.SPECIES[cap_species]
	cap_summary_label.text = "%s · %s" % [sp["name"], coat["name"]]
	var feats: PackedStringArray = []
	if cap_from_upload and cap_recog_features.size() > 0:
		var supported := cap_feat_label.get_theme_font("font").get_supported_chars()
		for f in cap_recog_features:
			var fs := _feature_for_display(String(f), supported)
			if _feature_usable(fs):
				feats.append("· " + fs)
	if feats.is_empty():
		for f in coat.get("features", []):
			feats.append("· " + String(f))
	var heading := "花色示例" if cap_manual_corrected else "关键特征"
	cap_feat_label.text = "%s\n%s" % [heading, "\n".join(feats)]
	if is_instance_valid(cap_confidence_label):
		if cap_manual_corrected:
			cap_confidence_label.text = "已手动修正花色"
		elif cap_ai_coat != cap_coat:
			cap_confidence_label.text = "已按橘色特征匹配花色"
		else:
			cap_confidence_label.text = "识别把握：%d%%" % int(round(cap_recog_confidence * 100.0))

func _cap_start_ritual() -> void:
	_cap_clear()
	if cap_match_tween and is_instance_valid(cap_match_tween):
		cap_match_tween.kill()
	cap_match_session += 1
	var match_sess := cap_match_session
	cap_stage.add_child(lbl("匹配已有形象", 26, Color(1.0, 0.85, 0.4)))
	cap_stage.add_child(lbl("正在按花色匹配已有像素形象……", 16, Color(0.8, 0.85, 0.95)))
	var stars := HBoxContainer.new()
	stars.alignment = BoxContainer.ALIGNMENT_CENTER
	stars.add_theme_constant_override("separation", 18)
	cap_stage.add_child(stars)
	for i in 5:
		var tr := TextureRect.new()
		tr.texture = icon_tex("IC-07")
		tr.custom_minimum_size = Vector2(54, 54)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.modulate.a = 0.15
		stars.add_child(tr)
		var tw := tr.create_tween()
		tw.tween_interval(0.25 * i)
		tw.tween_property(tr, "modulate:a", 1.0, 0.3)
	var bar := ProgressBar.new()
	PixelUI.gauge(bar)
	bar.add_theme_stylebox_override("fill", _hp_fill(MINT))
	bar.min_value = 0
	bar.max_value = 100
	bar.value = 0
	bar.custom_minimum_size = Vector2(600, 26)
	cap_stage.add_child(bar)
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
	if not State.set_active(String(existing["id"])):
		show_screen("home")
		toast(State.save_error, 4.5)
		return
	toast("这张照片已收服为伙伴「%s」。同一张照片只能收服一次。" % String(existing.get("name", "")), 4.5)
	show_screen("petcare")

func _sanitize_pet_name(raw: String, fallback: String) -> String:
	var s := raw.strip_edges()
	var out := ""
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 32 or c == 127:
			continue
		# 字体缺字不应改变存档中玩家输入的名字。
		out += String.chr(c)
		if out.length() >= 16:
			break
	if out.strip_edges() == "":
		return fallback
	return out

func _cap_show_result() -> void:
	if current_screen != "capture":
		return
	var result_session := cap_session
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
	var verified := not (cap_from_upload and cap_unverified)
	var variant := verified and seeded.randf() < 0.08
	var floatval := 1.30 if variant else GameData.roll_float(seeded)
	var coat := GameData.coat_info(cap_species, cap_coat)
	var sp: Dictionary = GameData.SPECIES[cap_species]
	var source := "upload" if cap_from_upload else "sample"
	var first := verified and State.record_encounter("%s:%s" % [cap_species, cap_coat], source)
	var pet: Dictionary = {
		"id": State.alloc_pet_id(),
		"species": cap_species, "coat": cap_coat, "name": "",
		"level": 1, "xp": 0, "float": floatval, "variant": variant,
		"stage": 1, "bond": 0, "skills": [], "photo": cap_photo_ref,
		"photo_kind": source,
		"photo_hash": cap_photo_hash,
		"ai_species": cap_ai_species,
		"ai_coat": cap_ai_coat,
		"manual_corrected": cap_manual_corrected or (cap_ai_species != "" and (cap_species != cap_ai_species or cap_coat != Appearance.match_coat(cap_ai_species, cap_ai_coat, cap_recog_features))),
		"voucher": false, "guide_evo": false, "battles": 0,
		"tendency": {"wild": 0, "spirit": 0, "bond": 0},
		"met_date": State.today_str(),
		"unverified": cap_from_upload and cap_unverified,
		"odd_skill_locked": variant,  # 奇遇技展示但未开放，不占技能槽
	}
	pet["appearance"] = {}
	if cap_from_upload and not cap_unverified and not pet["manual_corrected"]:
		var analysis := Pattern.analyze(cap_source,cap_coat)
		pet["appearance"] = Appearance.infer(cap_recog_features, cap_species, cap_coat, Pattern.tone(analysis))
		if analysis.get("reliable",false):
			pet["appearance"]["pattern"] = analysis.pattern
	var st := GameData.stats_of(pet)
	cap_stage.add_child(reading_label("初次遇见 · 已记入图鉴" if first else "相遇结果", 26, GOLD))
	cap_result_scroll = ScrollContainer.new()
	cap_result_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cap_result_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_result_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cap_stage.add_child(cap_result_scroll)
	cap_result_body = VBoxContainer.new()
	cap_result_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap_result_body.add_theme_constant_override("separation", 10)
	cap_result_scroll.add_child(cap_result_body)
	var row := HBoxContainer.new()
	cap_result_images = row
	row.add_theme_constant_override("separation", 16)
	cap_result_body.add_child(row)
	var photo_tr := TextureRect.new()
	photo_tr.texture = cap_photo_tex
	photo_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	photo_tr.custom_minimum_size = Vector2(340, 235)
	row.add_child(photo_tr)
	var spr := TextureRect.new()
	spr.texture = load_tex(PET_DIR + String(coat["pack"]) + ".png")
	spr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	spr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	spr.custom_minimum_size = Vector2(340, 235)
	row.add_child(spr)
	_set_pet_contrast(spr, pet)
	Fx.burst(spr, icon_tex("ic-07"), GOLD)
	_add_look_controls(cap_result_body, spr, pet, true, cap_photo_tex)
	var stars_txt := ""
	if variant:
		stars_txt = "变异个体 · 专属标识（S 级邂逅）· 浮动顶格 1.30 · 领悟奇遇技「%s」（效果后续开放·不占技能位）" % String(sp["odd_skill"])
	else:
		var n := GameData.stars_of(floatval, false)
		stars_txt = "资质 %s（个体浮动 %.2f）" % ["★".repeat(n) + "☆".repeat(5 - n), floatval]
	if cap_unverified:
		cap_result_body.add_child(reading_label("未验证 · 识别服务暂不可用，本次物种与花色为手选。", 16, CORAL))
	var result_card := panel_box(cap_result_body, Vector2.ZERO, Vector2.ZERO)
	var result_copy := VBoxContainer.new()
	result_copy.add_theme_constant_override("separation", 9)
	result_card.add_child(result_copy)
	result_copy.add_child(reading_label("%s · %s    %s" % [sp["name"], coat["name"], ("S 级邂逅" if variant else String(sp["tier"]) + " 级物种")], 23, PixelUI.rank_color("S" if variant else sp["tier"])))
	result_copy.add_child(reading_label(stars_txt, 17, MINT))
	result_copy.add_child(reading_label("战力 %.0f    HP %d\n力 %.0f    灵 %.0f    体 %.0f    精 %.0f" % [
		st["power"], st["hp"], st["str"], st["agi"], st["con"], st["spr"]], 17, INK))
	result_copy.add_child(reading_label("收下后保留照片与造型。也可在伙伴养成中调整。", 15, MUTED))
	# 内容可以滚动；命名和接受/放弃始终固定在可用画布的底部。
	cap_result_controls = BoxContainer.new()
	cap_result_controls.vertical = _portrait_mode
	cap_result_controls.add_theme_constant_override("separation", 10)
	cap_stage.add_child(cap_result_controls)
	var name_row := HBoxContainer.new()
	cap_result_name_row = name_row
	name_row.add_theme_constant_override("separation", 10)
	cap_result_controls.add_child(name_row)
	var name_lbl := reading_label("伙伴名字", 18)
	name_lbl.custom_minimum_size.x = 150
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_row.add_child(name_lbl)
	var name_edit := LineEdit.new()
	cap_result_name_edit = name_edit
	name_edit.text = String(sp["name"]) + "·" + String(coat["name"]).substr(0, 2)
	name_edit.custom_minimum_size.x = 260
	name_row.add_child(name_edit)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	cap_result_controls.add_child(actions)
	var keep := reading_button("收下它", 160)
	_style_capture_action(keep)
	cap_keep_btn = keep
	keep.pressed.connect(func() -> void:
		if not _capture_session_is_current(result_session) or cap_keep_btn != keep or cap_finalize_busy or keep.disabled:
			return
		pet["name"] = _sanitize_pet_name(name_edit.text, String(sp["name"]))
		_cap_finalize(pet, result_session))
	actions.add_child(keep)
	var drop := reading_button("放弃", 120)
	drop.pressed.connect(func() -> void:
		if _capture_session_is_current(result_session) and cap_keep_btn == keep:
			_cap_abort_session(true))
	actions.add_child(drop)
	cap_result_scroll.resized.connect(_layout_capture)
	_layout_capture()

func _close_pattern_editor() -> void:
	if is_instance_valid(pattern_editor):
		pattern_editor.hide()
		pattern_editor.queue_free()
		pattern_editor = null
		_set_import_entry_suppressed(false)

func _open_pattern_editor(draft: Dictionary, photo: Texture2D, base: Texture2D, accept: Callable) -> void:
	if is_instance_valid(pattern_editor):
		return
	var editor := PatternEditor.new()
	pattern_editor = editor
	add_child(editor)
	_set_import_entry_suppressed(true)
	editor.tree_exiting.connect(func() -> void:
		if pattern_editor == editor:
			pattern_editor = null
			_set_import_entry_suppressed(false))
	editor.setup(self,draft,photo,base,accept)

func _add_look_controls(parent: VBoxContainer, sprite: TextureRect, pet: Dictionary, capture: bool, photo: Texture2D, archive: TextureRect = null) -> void:
	# Capture is a private draft until 收下它. In care, never mutate State before a successful save.
	var draft := pet if capture else pet.duplicate(true)
	var species := String(pet["species"])
	draft["appearance"] = Appearance.clean(pet.get("appearance"), species)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	parent.add_child(bar)
	var toggle := reading_button("调整造型", 0)
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(toggle)
	var pattern := reading_button("照片花纹", 0)
	pattern.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pattern.visible = photo != null
	bar.add_child(pattern)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	grid.hide()
	parent.add_child(grid)
	var buttons := {}
	var preview := func() -> void:
		pattern.text = "已用照片花纹" if draft.appearance.has("pattern") or draft.appearance.has("face") else "照片花纹"
		for key in buttons:
			var choice: String = draft["appearance"].get(key, "")
			buttons[key].text = Appearance.LABELS[key] + " · " + Appearance.OPTIONS[key][choice]
		Appearance.apply(sprite, draft)
		if is_instance_valid(archive):
			Appearance.apply(archive, draft)
	for key in Appearance.OPTIONS:
		if not Appearance.available(key, species):
			continue
		var option := reading_button("", 0)
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(option)
		buttons[key] = option
		option.pressed.connect(func() -> void:
			var values: Array = Appearance.OPTIONS[key].keys()
			var index := values.find(draft["appearance"].get(key, ""))
			if index + 1 == values.size():
				draft["appearance"].erase(key)
			else:
				draft["appearance"][key] = values[index + 1]
			preview.call())
	var reset := reading_button("恢复原样", 0)
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(reset)
	reset.pressed.connect(func() -> void:
		draft["appearance"] = {}
		preview.call())
	if not capture:
		var save := reading_button("保存造型", 0)
		_style_capture_action(save)
		grid.add_child(save)
		save.pressed.connect(func() -> void:
			var current := State.active_pet().duplicate(true)
			if current_screen != "petcare" or current.get("id") != draft["id"] or grid.is_queued_for_deletion():
				return
			current["appearance"] = draft["appearance"].duplicate()
			if not State.commit_pet_update(current):
				toast(State.save_error)
				return
			grid.hide()
			toggle.text = "调整造型"
			toast("造型已保存"))
	var session := cap_session
	pattern.pressed.connect(func() -> void:
		if photo == null or grid.is_queued_for_deletion():
			return
		var apply_pattern := func(look: Dictionary) -> bool:
			if not is_instance_valid(grid) or grid.is_queued_for_deletion():
				return false
			if capture:
				if not _capture_session_is_current(session) or cap_finalize_busy:
					return false
			else:
				var current := State.active_pet().duplicate(true)
				if current_screen != "petcare" or current.get("id") != draft["id"]:
					return false
				current["appearance"] = Appearance.clean(look,species)
				if not State.commit_pet_update(current):
					return false
				grid.hide()
				toggle.text = "调整造型"
				toast("造型已保存")
			draft["appearance"] = Appearance.clean(look,species)
			preview.call()
			return true
		_open_pattern_editor(draft,photo,sprite.texture,apply_pattern))
	pattern.text = "已用照片花纹" if draft.appearance.has("pattern") or draft.appearance.has("face") else "照片花纹"
	toggle.pressed.connect(func() -> void:
		grid.visible = not grid.visible
		if not capture:
			draft["appearance"] = Appearance.clean(State.active_pet().get("appearance"), species)
		toggle.text = ("收起" if capture else "取消调整") if grid.visible else "调整造型"
		preview.call())

func _cap_finalize(pet: Dictionary, expected_session: int) -> void:
	# A queued result must not commit after an import or into a later capture session.
	if not _capture_session_is_current(expected_session) or cap_finalize_busy:
		return
	pet = pet.duplicate(true)
	# 结果页与收下瞬间都再查一次，防止同样本走完两遍或双击入第二只
	var ph := String(pet.get("photo_hash", ""))
	if ph == "":
		ph = _photo_content_hash()
		pet["photo_hash"] = ph
	var dup: Dictionary = _find_existing_capture_pet(ph, String(pet.get("photo", cap_photo_ref)))
	if not dup.is_empty():
		_redirect_existing_capture(dup)
		return
	if cap_from_upload and Growth.progress(State.data).full:
		toast("专属位已满，伙伴未更改。", 4.0)
		_cap_abort_session()
		return
	cap_finalize_busy = true
	if cap_keep_btn != null and is_instance_valid(cap_keep_btn):
		cap_keep_btn.disabled = true
	# 照片写入新路径，宠物/图鉴/首宠奖励/委托统一提交。失败保留结果页，允许直接重试。
	var created_photos: Array = []
	if cap_from_upload:
		var img := Image.new()
		var photo_path := ""
		if cap_upload_bytes.size() > 0 and (img.load_jpg_from_buffer(cap_upload_bytes) == OK or img.load_png_from_buffer(cap_upload_bytes) == OK or img.load_webp_from_buffer(cap_upload_bytes) == OK):
			_fit_image_long_edge(img, 512)
			photo_path = State.store_photo_without_overwrite(String(pet["id"]) + ".jpg", img.save_jpg_to_buffer(0.85), created_photos)
		else:
			State.save_error = "本次照片无法保存，请重新选择照片后重试。"
		if photo_path == "":
			State.discard_uncommitted_photos(created_photos)
			cap_finalize_busy = false
			if cap_keep_btn != null and is_instance_valid(cap_keep_btn):
				cap_keep_btn.disabled = false
			_notify_save_result(false)
			return
		pet["photo"] = photo_path
	var is_first: bool = State.pets().is_empty()
	var guide_granted := is_first and not bool(State.data.get("guide_done", false))
	var commission_before: Dictionary = State.data.get("commission", {}).duplicate(true)
	if not State.commit_capture(pet):
		State.discard_uncommitted_photos(created_photos)
		cap_finalize_busy = false
		if cap_keep_btn != null and is_instance_valid(cap_keep_btn):
			cap_keep_btn.disabled = false
		_notify_save_result(false)
		return
	cap_upload_bytes = PackedByteArray()
	cap_upload_token += 1
	cap_match_session += 1
	var join_msgs: PackedStringArray = []
	join_msgs.append("新伙伴加入：%s" % String(pet["name"]))
	if guide_granted and first_visit:
		join_msgs.append("进化材料 ×20。先选想遇见的伙伴。")
	elif guide_granted:
		join_msgs.append("获得进化材料 ×20。去伙伴养成，首次进化需 20 份。")
	var commission_after: Dictionary = State.data.get("commission", {})
	if bool(commission_after.get("done", false)) and (commission_before.get("date", "") != commission_after.get("date", "") or not bool(commission_before.get("done", false))):
		join_msgs.append("生境委托已完成，可领奖。")
	toast(" ".join(join_msgs), 5.5)
	_refresh_top()
	if first_visit and is_first:
		first_visit = false
		show_screen("explore")
		sound.cue("hello")
		return
	show_screen("home")
	sound.cue("hello")
	Fx.burst(home_pet_tex, icon_tex("ic-06"), CORAL, 8)

# ================= 养成 =================
const SkillTrial = preload("res://scripts/skill_trial.gd")
const SkillRing = preload("res://scripts/skill_ring.gd")
var skill_ring: SkillRing
var care_body: VBoxContainer
var care_scroll: ScrollContainer
var care_hero: HBoxContainer
var care_back: Button
var care_hero_tex: TextureRect
var care_hero_info: Label
var care_hero_name: Label
var care_hero_level: Label
var care_xp: ProgressBar

func _build_petcare() -> void:
	var s := make_screen()
	screens["petcare"] = s
	bg_image(s, "BG-04")
	_reading_paper(s)
	care_back = _add_screen_back("petcare")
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
	Detail.add_to(care_hero_tex, Detail.Kind.PORTRAIT)
	var identity := VBoxContainer.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.alignment = BoxContainer.ALIGNMENT_CENTER
	identity.add_theme_constant_override("separation", 7)
	care_hero.add_child(identity)
	care_hero_name = reading_label("", 25, GOLD)
	care_hero_level = reading_label("", 18, MINT)
	care_hero_info = reading_label("", 16, MUTED)
	identity.add_child(care_hero_name)
	identity.add_child(care_hero_level)
	care_xp = _progress_track(identity, MINT)
	identity.add_child(care_hero_info)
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
	care_body.add_theme_constant_override("separation", 16)
	care_scroll.add_child(care_body)
	care_scroll.resized.connect(_layout_petcare)
	care_hero.resized.connect(_layout_petcare)

func _care_section(title: String, icon: String) -> void:
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 12)
	care_body.add_child(strip)
	var art := TextureRect.new()
	art.texture = icon_tex(icon)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2.ONE * 36
	strip.add_child(art)
	var heading := reading_label(title, 22, SKY)
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	strip.add_child(heading)
	var rule := Control.new()
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(rule)
	Detail.add_to(rule, Detail.Kind.RULE, Color("547d9e"))

func _update_outing_info() -> void:
	if not is_instance_valid(outing_info) or outing_info.is_queued_for_deletion():
		return
	var status := Outing.summary(State.data, State.active_pet(), _outing_now())
	var caption := "外出  ·  %s   %s" % [status, "▲" if outing_help.visible else "▼"]
	if outing_info.text != caption:
		outing_info.text = caption

func _add_outing_info(pet: Dictionary) -> void:
	outing_info = reading_button("", 0)
	outing_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outing_info.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	PixelUI.icon(outing_info, icon_tex("nav-02"), 38)
	PixelUI.button(outing_info, Color("19384a"), Color("5286a0"))
	care_body.add_child(outing_info)
	var trip: Dictionary = State.data.get("outing", {})
	if trip.get("id") == pet.id and trip.phase in ["home", "recalled"]:
		care_body.add_child(reading_label("伙伴自主外出 · " + Outing.report(trip), 16, MINT))
	outing_help = reading_label(Outing.rules(), 16, SKY)
	outing_help.hide()
	care_body.add_child(outing_help)
	outing_info.pressed.connect(func() -> void:
		outing_help.visible = not outing_help.visible
		_update_outing_info())
	_update_outing_info()

func _refresh_petcare() -> void:
	_close_trial()
	_close_pattern_editor()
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
			care_scroll.offset_top = _nav_bottom()
		care_body.add_child(reading_label("还没有伙伴，先去收服一只吧。", 18, INK))
		var first := reading_button("收服新伙伴", 180)
		first.pressed.connect(show_screen.bind("capture"))
		care_body.add_child(first)
		return
	var sp: Dictionary = GameData.SPECIES[pet["species"]]
	var coat := GameData.coat_info(pet["species"], pet["coat"])
	var st := GameData.stats_of(pet)
	var bs := GameData.bond_stage_of(int(pet["bond"]))
	# 精灵固定在页眉下方，不随养成内容滚动，避免被页眉裁切
	care_hero_tex.texture = pet_texture(pet)
	_set_pet_contrast(care_hero_tex, pet)
	var stage_line := "二段·成熟形" if int(pet["stage"]) >= 2 else "一段·本真形"
	if int(pet["stage"]) >= 2 and not pet_has_stage2_art(pet):
		stage_line = "二段·成熟形（暂用一段形象）"
	var src_tag := "上传照片" if String(pet.get("photo_kind","")) == "upload" else ("样本库" if String(pet.get("photo_kind","")) == "sample" else "其他")
	if bool(pet.get("manual_corrected", false)):
		src_tag += " · 已手动修正识别"
	care_hero_name.text = pet_display_name(pet, false)
	care_hero_level.text = "Lv%d    经验 %d / %d" % [int(pet["level"]), int(pet["xp"]), GameData.xp_need(int(pet["level"]))]
	care_xp.max_value = GameData.xp_need(int(pet["level"]))
	care_xp.value = int(pet["xp"])
	var kind := "%s · %s" % [sp["name"], coat["name"]]
	care_hero_info.add_theme_color_override("font_color", PixelUI.rank_color("S" if pet.get("variant") else sp["tier"]))
	care_hero_info.text = "%s    %s" % [tier_badge(pet), stage_line] if care_hero_name.text.replace(" ", "") == kind.replace(" ", "") else "%s · %s\n%s" % [kind, tier_badge(pet), stage_line]
	# ---- 喂养 ----
	_care_section("喂养  ·  %s系" % sp["diet"], "ic-03")
	care_body.add_child(reading_label("喂%s系食材，获得更多经验与亲密度。" % sp["diet"], 16, MUTED))
	var frow := GridContainer.new()
	frow.columns = 3
	frow.add_theme_constant_override("h_separation", 10)
	frow.add_theme_constant_override("v_separation", 10)
	care_body.add_child(frow)
	for fkey in ["meat", "grass", "mix"]:
		var f: Dictionary = GameData.FOODS[fkey]
		var b := reading_button("%s系 ×%d" % [f["diet"], State.inv(fkey)], 0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if f["diet"] == sp["diet"]:
			_style_capture_action(b)
		b.disabled = State.inv(fkey) <= 0
		PixelUI.icon(b, icon_tex(f["icon"]), 44)
		var key: String = fkey
		b.pressed.connect(func() -> void: _feed(key))
		frow.add_child(b)

	# Keep the feeding controls in place after the first outing.
	_add_outing_info(pet)
	# ---- 技能 ----
	_care_section("技能", "ic-04")
	var skill_lines: Array = ["天赋 · %s    %s" % [GameData.TALENTS[sp["talent"]]["name"], GameData.talent_desc(String(sp["talent"]), int(pet["stage"]))]]
	if bool(pet.get("variant", false)):
		skill_lines.append("奇遇技：%s（变异专属·效果后续开放·不占技能位）" % String(sp["odd_skill"]))
	for sid in pet["skills"]:
		skill_lines.append("通用技：%s——%s" % [String(GameData.LEARNABLE[sid]["name"]), String(GameData.LEARNABLE[sid]["desc"])])
	care_body.add_child(reading_label("\n".join(skill_lines), 16, INK))
	var slots_used: int = 1 + pet["skills"].size()  # 奇遇技不占技能位
	care_body.add_child(reading_label("技能书 %d    已用技能位 %d/4" % [State.inv("book"), slots_used], 16, MUTED))
	care_body.add_child(reading_label("对战试技能，过关再用书。只试不扣书。", 16, SKY))
	var srow := HFlowContainer.new()
	srow.add_theme_constant_override("h_separation", 10)
	srow.add_theme_constant_override("v_separation", 10)
	care_body.add_child(srow)
	for sid in GameData.LEARNABLE.keys():
		var prefix := "已学" if pet.skills.has(sid) else "学"
		var b := reading_button("%s「%s」" % [prefix, GameData.LEARNABLE[sid].name], 150)
		b.pressed.connect(_open_trial.bind(sid, pet.id))
		srow.add_child(b)

	# ---- 进化 ----
	_care_section("二段进化", "ic-05")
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
		lines.append("进化材料 %d / 20 %s（每次获胜有 20%% 概率掉落。获胜 4 次未掉，下次获胜必得）" % [State.inv("evo_mat"), mark_ok if mat_ok else mark_no])
		lines.append("现实凭证（带它赢过一场探索）%s" % (mark_ok if vou_ok else mark_no))
		can = lv_ok and mat_ok and vou_ok
	var evo_status := reading_label("\n".join(lines), 16, MINT if can or int(pet["stage"]) >= 2 else MUTED)
	evo_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	care_body.add_child(evo_status)
	if int(pet["stage"]) < 2:
		var eb := reading_button("进化！", 180)
		PixelUI.icon(eb, icon_tex("ic-05"))
		_style_capture_action(eb)
		eb.disabled = not can
		eb.pressed.connect(_evolve)
		care_body.add_child(eb)
	_care_section("伙伴档案", "nav-03")
	care_body.add_child(reading_label("战力 %.0f    HP %d    个体浮动 %.2f\n力 %.0f    灵 %.0f    体 %.0f    精 %.0f" % [
		st["power"], st["hp"], pet["float"], st["str"], st["agi"], st["con"], st["spr"]], 17))
	care_body.add_child(reading_label("亲密度 · %s %d\n相遇 · %s    %s" % [
		GameData.BOND_STAGES[bs], pet["bond"], pet.get("met_date", ""), src_tag], 16, MUTED))
	var archive_sprite: TextureRect
	var archive_photo: Texture2D
	var photo_path := String(pet.get("photo", ""))
	if photo_path != "" and (photo_path.begins_with("res://") or photo_path.begins_with("user://")):
		var prow := HBoxContainer.new()
		prow.add_theme_constant_override("separation", 12)
		care_body.add_child(reading_label("相遇照片   /   像素形象", 17, SKY))
		care_body.add_child(prow)
		var meet := TextureRect.new()
		meet.texture = load_tex(photo_path) if photo_path.begins_with("res://") else _load_user_image(photo_path)
		archive_photo = meet.texture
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
		_set_pet_contrast(pix, pet)
		archive_sprite = pix
	_add_look_controls(care_body, care_hero_tex, pet, false, archive_photo, archive_sprite)
	if pet.get("photo_kind") == "upload":
		var ready := Growth.supplement_ready(pet)
		var extra := reading_button("用新照片调整花纹" if ready else "新照片  ·  亲密度 %d/%d" % [pet.bond, Growth.FRIEND_BOND], 0)
		extra.disabled = not ready
		extra.pressed.connect(_pick_supplement.bind(String(pet.id)))
		care_body.add_child(extra)
		care_body.add_child(reading_label("保留相遇照与成长记录。新照片仅在本机使用，无需识别。", 15, MUTED))

	var care_tail := Control.new()
	care_tail.custom_minimum_size = Vector2(0, 28)
	care_body.add_child(care_tail)
	call_deferred("_layout_petcare")

func _pick_supplement(pid: String) -> void:
	var pet := State.active_pet()
	if current_screen != "petcare" or pet.get("id") != pid or not Growth.supplement_ready(pet):
		return
	if not OS.has_feature("web"):
		toast("请在网页中选择新照片。")
		return
	show_screen("capture")
	_web_pick_file()
	if _upload_poll_timer != null:
		supplement_id = pid
		_eval_upload_js("""
		(function(){
			var session = window.__pp_upload_session;
			if (session && session.useLocally) session.useLocally();
		})();
		""")
	else:
		show_screen("petcare")

func _decode_image_buffer(bytes: PackedByteArray) -> Image:
	if bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_jpg_from_buffer(bytes) == OK and not img.is_empty():
		return img
	if img.load_png_from_buffer(bytes) == OK and not img.is_empty():
		return img
	if img.load_webp_from_buffer(bytes) == OK and not img.is_empty():
		return img
	return null

func _receive_supplement(pid: String, args: Array) -> void:
	if current_screen != "capture" or State.active_pet().get("id") != pid:
		return
	var raw := String(args[0]) if not args.is_empty() else ""
	if raw == "" or raw == "__CANCEL_PICKER__":
		show_screen("petcare")
		return
	if raw == "__ERR_HEIC__":
		show_screen("petcare")
		toast("当前浏览器无法读取这张 HEIC/HEIF 照片，请改用 JPG/PNG 后重试。", 4.5)
		return
	if raw.begins_with("__ERR"):
		show_screen("petcare")
		toast("无法读取新照片，原造型已保留。", 4.0)
		return
	var img := _decode_image_buffer(Marshalls.base64_to_raw(raw))
	if img == null:
		show_screen("petcare")
		toast("无法读取新照片，原造型已保留。", 4.0)
		return
	_preview_supplement(pid, ImageTexture.create_from_image(img))

func _preview_supplement(pid: String, photo: Texture2D) -> void:
	var pet := State.active_pet()
	if photo == null or pet.get("id") != pid or not Growth.supplement_ready(pet):
		return
	show_screen("petcare")
	var accept := func(look: Dictionary) -> bool:
		var current := State.active_pet().duplicate(true)
		if current_screen != "petcare" or current.get("id") != pid or not Growth.supplement_ready(current):
			return false
		current.appearance = Appearance.clean(look, current.species)
		if not State.commit_pet_update(current):
			return false
		_refresh_petcare.call_deferred()
		toast("造型已保存，相遇照片已保留。")
		return true
	_open_pattern_editor(pet, photo, pet_texture(pet), accept)
	if is_instance_valid(pattern_editor):
		pattern_editor.hint.text = "轻点伙伴取色，或定位双眼更新脸部。保存后生效。"

func _feed(fkey: String) -> void:
	var pet := State.active_pet().duplicate(true)
	if pet.is_empty() or not GameData.FOODS.has(fkey) or State.inv(fkey) <= 0:
		return
	var sp: Dictionary = GameData.SPECIES[pet["species"]]
	var right: bool = String(GameData.FOODS[fkey]["diet"]) == String(sp["diet"])
	var xp_gain := 6 if right else 3
	var previously_unlocked := Outing.unlocked(pet)
	var bond_gain := 4 if right else 2
	pet["bond"] = int(pet["bond"]) + bond_gain
	pet["tendency"]["bond"] = int(pet["tendency"]["bond"]) + 1
	var before_growth := Growth.progress(State.data)
	var msgs := State.gain_xp(pet, xp_gain)
	if not State.commit_pet_update(pet, {fkey: -1}, true):
		_notify_save_result(false)
		return
	_refresh_top()
	_refresh_petcare()
	var unlocked := _growth_reward(before_growth)
	if not unlocked.is_empty():
		msgs.append(unlocked)
	if not previously_unlocked and Outing.unlocked(pet):
		msgs.append("已解锁外出！")
	sound.cue("feed")
	if reduced_motion:
		Fx.burst(care_hero_tex, icon_tex("ic-06"), CORAL, 1, "", true)
	else:
		Fx.snack(care_hero_tex, icon_tex(GameData.FOODS[fkey]["icon"]), icon_tex("ic-06"))
	toast(("喂对了食性，它吃得很香！" if right else "它勉强吃了下去（食性不对）。") + " 亲密度+%d 经验+%d %s" % [bond_gain, xp_gain, " ".join(msgs)], 3.2)

func _open_trial(sid: String, pid: String) -> void:
	var active := State.active_pet()
	if current_screen != "petcare" or active.get("id") != pid or is_instance_valid(skill_ring):
		return
	if not SkillTrial.DRILLS.has(sid) or not GameData.LEARNABLE.has(sid) or _outing_guard():
		return
	skill_ring = SkillRing.new()
	_set_import_entry_suppressed(true)
	screens.petcare.hide()
	skill_ring.launch(self, sid, active)

func _owns_trial(ring: SkillRing) -> bool:
	return is_instance_valid(ring) and ring == skill_ring and current_screen == "petcare" \
		and not ring.is_queued_for_deletion() and ring.is_visible_in_tree() \
		and is_same(State.active_pet(), ring.partner) and not Outing.busy(State.data, ring.partner.id)

func _close_trial() -> void:
	if is_instance_valid(skill_ring):
		skill_ring.dismiss()
		skill_ring = null
		_set_import_entry_suppressed(false)
		if current_screen == "petcare":
			screens.petcare.show()

func _leave_trial(ring: SkillRing, explore: bool) -> void:
	if ring != skill_ring or ring.busy:
		return
	var same := _owns_trial(ring)
	var refresh := ring.learned or not same
	_close_trial()
	if explore and same:
		show_screen("explore")
	elif refresh:
		_refresh_petcare()

func _learn(sid: String, ring: SkillRing) -> void:
	if not _owns_trial(ring) or ring.busy or ring.learned or ring.feedback.busy():
		return
	if not ring.drill.won or not ring.accept.visible or sid != ring.sid or sid != ring.drill.sid:
		return
	var pet := State.active_pet().duplicate(true)
	if not GameData.LEARNABLE.has(sid) or State.inv("book") <= 0 or pet.skills.has(sid) or pet.skills.size() >= 3:
		return
	ring.busy = true
	ring.accept.disabled = true
	pet.skills.append(sid)
	var saved := State.commit_pet_update(pet, {"book": -1})
	if ring == skill_ring:
		ring.finish(saved)

func _evolve_apply() -> bool:
	# 可无头调用：重校验条件、扣材料、清 guide_evo。UI 仪式由 _evolve 负责。
	var pet := State.active_pet().duplicate(true)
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
	pet["guide_evo"] = false
	pet["stage"] = 2
	return State.commit_pet_update(pet, {"evo_mat": -20})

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
	var previous_stats := GameData.stats_of(pet)
	var before_growth := Growth.progress(State.data)
	if not _evolve_apply():
		toast(State.save_error if State.save_error != "" else "当前无法进化。", 4.5)
		return
	pet = State.active_pet()
	_refresh_top()
	var unlocked := _growth_reward(before_growth)
	# 进化仪式：前后对比卡
	if care_hero:
		care_hero.visible = false
	if care_scroll:
		care_scroll.offset_top = _nav_bottom()
		care_scroll.set_deferred("scroll_vertical", 0)
	for ch in care_body.get_children():
		ch.queue_free()
	care_body.add_child(reading_label("进化仪式", 26, GOLD))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	care_body.add_child(row)
	var has_art := pet_has_stage2_art(pet)
	if has_art:
		var coat := GameData.coat_info(pet["species"], pet["coat"])
		var before := TextureRect.new()
		before.texture = load_tex(PET_DIR + String(coat["pack"]) + ".png")
		before.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		before.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		before.custom_minimum_size = Vector2(100, 240)
		before.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(before)
		_set_pet_contrast(before, pet)
		var arrow := lbl("→", 40, GOLD)
		arrow.autowrap_mode = TextServer.AUTOWRAP_OFF
		arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(arrow)
	var after := TextureRect.new()
	after.texture = pet_texture(pet)
	after.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	after.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	after.custom_minimum_size = Vector2(100, 260)
	after.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(after)
	_set_pet_contrast(after, pet)
	sound.cue("win")
	Fx.burst(after, icon_tex("ic-07"), GOLD, 14)
	var st := GameData.stats_of(pet)
	care_body.add_child(reading_label("%s 进化为二段·成熟形！" % String(pet["name"]), 22, MINT))
	care_body.add_child(reading_label("战力 %.0f → %.0f   ·   HP %d → %d" % [float(previous_stats["power"]), float(st["power"]), int(previous_stats["hp"]), int(st["hp"])], 20, SKY))
	var talent := String(GameData.SPECIES[pet["species"]]["talent"])
	care_body.add_child(reading_label("天赋 · %s   %s" % [GameData.TALENTS[talent]["name"], GameData.talent_desc(talent, 2)], 17, INK))
	var note := "花色、斑纹、变异与相遇档案都已保留。" if has_art else "此花色暂用一段形象，成长与相遇档案已保留。"
	care_body.add_child(reading_label(note, 16, MUTED))
	var back := reading_button("返回养成", 160)
	back.pressed.connect(_refresh_petcare)
	care_body.add_child(back)
	if unlocked.is_empty():
		toast("进化完成！", 3.0)
	else:
		toast("进化完成！ " + unlocked, 4.5)
	_publish_qa_hook()

# ================= 探索 =================
var area_buttons := {}
var area_hints := {}
var area_titles := {}
var trail_rows := {}
var trail_choices := {}

func _build_trail_row(parent: Control, area: String) -> void:
	var hint := reading_label("", 16, MINT)
	parent.add_child(hint)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var buttons := []
	for i in 2:
		var b := reading_button("", 0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_choose_trail.bind(area, i))
		row.add_child(b)
		buttons.append(b)
	trail_rows[area] = {"hint": hint, "row": row, "buttons": buttons, "keys": []}

# Only the actual first partner's first park encounter is introductory. No save
# flag or migration; a completed win or loss immediately restores normal matching.
func _first_park_match(area: String, pet: Dictionary, save: Dictionary) -> bool:
	if area != "park" or pet.is_empty() or not bool(save.get("guide_done", false)) or bool(save.get("legacy_areas", false)):
		return false
	if int(save.get("battles", -1)) != 0 or save.get("pets", []).size() != 1:
		return false
	if not bool(pet.get("guide_evo", false)) or int(pet.get("battles", -1)) != 0:
		return false
	# A retreat has no settled battle count, but its sighting was already recorded.
	# The starter's own sample/upload record is not a previous park encounter.
	for record in save.get("encounters", {}).values():
		if record.get("source", "") in Journal.TRAILS:
			return false
	return int(pet.get("stage", 0)) == 1 and int(pet.get("level", 0)) == 1

func _refresh_trail(area: String, seen: Dictionary, unlocked: bool) -> void:
	var group: Dictionary = trail_rows[area]
	var options := Journal.options(area, seen) if unlocked else PackedStringArray()
	group["keys"] = options
	group.hint.visible = unlocked
	group.row.visible = not options.is_empty()
	if options.is_empty():
		group.hint.text = "图鉴已记录本区域伙伴，可继续随机对战。" if unlocked else ""
		return
	group.hint.text = ("本轮可选对手 · 选一只挑战" if options.size() > 1 else "本轮对手 · 最后一只未遇见的伙伴")
	var first_choice := 0
	if _first_park_match(area, State.active_pet(), State.data):
		group.hint.text = "首次切磋 · 先试试守反，再找空当突击。"
		# Avoid recommending the shielded fish when an unshielded alternative exists.
		for j in options.size():
			if options[j].get_slice(":", 0) != "goldfish":
				first_choice = j
				break
	_choose_trail(area, first_choice)

func _choose_trail(area: String, i: int) -> void:
	var group: Dictionary = trail_rows[area]
	var options: PackedStringArray = group["keys"]
	if i < 0 or i >= options.size() or current_screen != "explore":
		return
	trail_choices[area] = options[i]
	for j in 2:
		var b: Button = group.buttons[j]
		b.visible = j < options.size()
		if not b.visible:
			continue
		var key := options[j]
		var species := key.get_slice(":", 0)
		var sp: Dictionary = GameData.SPECIES[species]
		var title := Journal.title(key).get_slice("（", 0).replace(" · ", "·")
		var talent: String = GameData.TALENTS[sp.talent].name
		b.text = ("▶ " if i == j else "") + title + "\n天赋 · " + talent
		PixelUI.button(b, Color("185254") if i == j else Color("243653"), MINT if i == j else Color("516d92"))

func _tracked_visitor() -> bool:
	return battle.has("visitor") and battle.get("trail", "") == battle.visitor

func _refresh_areas() -> void:
	trail_choices.clear()
	var p := Growth.progress(State.data)
	var seen: Dictionary = Journal.snapshot(State.data).seen
	for chapter in GameData.CHAPTERS:
		var area: String = chapter.id
		if not area_buttons.has(area):
			continue
		var visitors: Array = Journal.TRAILS[area]
		var found := visitors.filter(func(key): return seen.has(key)).size()
		area_titles[area].text = "%s  ·  Lv%d 起  ·  路遇 %d/%d" % [chapter.name, chapter.base_lv, found, visitors.size()]
		var unlocked := Growth.area_open(p, area)
		_refresh_trail(area, seen, unlocked)
		var button: Button = area_buttons[area]
		button.disabled = not unlocked
		if unlocked:
			_style_capture_action(button)
		button.text = "进入探索" if unlocked else "尚未解锁"
		var hint: Label = area_hints[area]
		hint.visible = not unlocked
		hint.text = "" if unlocked else Growth.requirements(p, Growth.AREA_STEP[area])

func _build_explore() -> void:
	var s := make_screen()
	screens["explore"] = s
	bg_image(s, "BG-01")
	_add_screen_back("explore")
	var v := _reading_page(s)
	v.add_child(reading_label("野外探索", 25, GOLD))
	v.add_child(reading_label("对手随战力与战果变化，输了也有经验。", 16, MUTED))
	for ch in GameData.CHAPTERS:
		var p := panel_box(v, Vector2.ZERO, Vector2(900, 130))
		var pv := VBoxContainer.new()
		p.add_child(pv)
		pv.add_theme_constant_override("separation", 10)
		var view := TextureRect.new()
		view.texture = load_tex(BG_DIR + String(ch["bg"]) + ".webp")
		view.custom_minimum_size.y = 128 if _portrait_mode else 104
		view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		view.clip_contents = true
		view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pv.add_child(view)
		Fx.scenery(view, ch["bg"], reduced_motion)
		Detail.add_to(view, Detail.Kind.ROOM)
		var title := reading_label("", 21, SKY)
		area_titles[ch.id] = title
		pv.add_child(title)
		pv.add_child(reading_label("随机对手  ·  " + "、".join(_wild_names(ch)), 16, MUTED))
		var b := reading_button("进入探索", 160)
		var chid: String = ch["id"]
		var hint := reading_label("", 16, GOLD)
		pv.add_child(hint)
		_build_trail_row(pv, chid)
		area_buttons[chid] = b
		area_hints[chid] = hint
		b.pressed.connect(func() -> void:
			_start_battle(chid, not bt_prefer_auto, String(trail_choices.get(chid, ""))))
		pv.add_child(b)
	v.add_child(reading_label("胜利有机会获得技能书。探索无需体力，撤退不计胜负。", 15, MUTED))

func _wild_names(ch: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for w in ch["wild"]:
		out.append(String(GameData.SPECIES[w]["name"]))
	return out

# ================= 战斗 =================
var bt_scape: Texture2D
var bt_bg: TextureRect
var bt_enemy_tex: TextureRect
var bt_pet_tex: TextureRect
var bt_enemy_hp: ProgressBar
var bt_pet_hp: ProgressBar
var bt_enemy_name: Label
var bt_pet_name: Label
var bt_log: Label
var bt_feed: BoxContainer
var bt_hud: HBoxContainer
var bt_medal: TextureRect
var bt_history: Label
var bt_last_color := INK
var bt_review: Button
var bt_actions: GridContainer
var bt_status: Label
var bt_log_scroll: ScrollContainer
var bt_end_btn: Button
var bt_save_check: Timer
var bt_confirmation := ""
var bt_aid_btn: Button
var bt_swap_btn: Button
var bt_flee_btn: Button
var bt_pause_btn: Button
var bt_pet_hp_lbl: Label
var bt_enemy_hp_lbl: Label
var bt_timer: Timer
var bt_log_lines: Array = []
var bt_auto_paused: bool = false
var bt_prefer_auto := false  # Session preference, not part of the save data.
var bt_deck: BoxContainer
var bt_intent: Label
var bt_moves: HBoxContainer
var bt_move_buttons := {}
var _bt_log_scroll_gen: int = 0
var bt_content_scroll: ScrollContainer
var bt_content: BoxContainer
var bt_board: VBoxContainer
var bt_journal: VBoxContainer

func _progress_track(parent: Control, color: Color) -> ProgressBar:
	var track := ProgressBar.new()
	track.custom_minimum_size.y = 14
	track.show_percentage = false
	PixelUI.gauge(track)
	track.add_theme_stylebox_override("fill", _hp_fill(color))
	parent.add_child(track)
	return track

func _hp_fill(color: Color) -> StyleBoxFlat:
	var bar := StyleBoxFlat.new()
	bar.bg_color = color
	bar.set_corner_radius_all(3)
	return bar

func _build_battle() -> void:
	var s := make_screen()
	screens["battle"] = s
	bg_image(s, "BG-07").modulate = Color("384363")
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 40
	v.offset_right = -40
	v.offset_top = 12
	v.offset_bottom = -16
	v.add_theme_constant_override("separation", 8)
	s.add_child(v)
	# 战斗画面与日志在短屏可滚动，操作区独立留在底部，结束后也不会挤走返回钮。
	bt_content_scroll = ScrollContainer.new()
	bt_content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bt_content_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(bt_content_scroll)
	bt_content = BoxContainer.new()
	bt_content.vertical = true
	bt_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bt_content.add_theme_constant_override("separation", 8)
	bt_content_scroll.add_child(bt_content)
	bt_board = VBoxContainer.new()
	bt_journal = VBoxContainer.new()
	for column in [bt_board, bt_journal]:
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 8)
		bt_content.add_child(column)
	bt_journal.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 两列血条与下方站位一一对应，长名字不挤走另一侧。
	bt_hud = HBoxContainer.new()
	bt_hud.add_theme_constant_override("separation", 12)
	bt_board.add_child(bt_hud)
	var pet_panel := panel_box(bt_hud, Vector2.ZERO, Vector2.ZERO)
	var enemy_panel := panel_box(bt_hud, Vector2.ZERO, Vector2.ZERO)
	PixelUI.trim(pet_panel, Color("10353f"), Color("4e9c94"), 14, 11)
	PixelUI.trim(enemy_panel, Color("3e263b"), Color("b97470"), 14, 11)
	enemy_panel.size_flags_vertical = Control.SIZE_FILL
	enemy_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var einfo := VBoxContainer.new()
	einfo.add_theme_constant_override("separation", 8)
	einfo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_panel.add_child(einfo)
	bt_enemy_name = reading_label("", 21, CORAL)
	einfo.add_child(bt_enemy_name)
	bt_enemy_hp = ProgressBar.new()
	bt_enemy_hp.custom_minimum_size = Vector2(0, 22)
	PixelUI.gauge(bt_enemy_hp)
	bt_enemy_hp.show_percentage = false
	bt_enemy_hp.add_theme_stylebox_override("fill", _hp_fill(CORAL))
	einfo.add_child(bt_enemy_hp)
	bt_enemy_hp_lbl = reading_label("", 16, Color("ffdad0"))
	einfo.add_child(bt_enemy_hp_lbl)
	# 我方
	pet_panel.size_flags_vertical = Control.SIZE_FILL
	pet_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pinfo := VBoxContainer.new()
	pinfo.add_theme_constant_override("separation", 8)
	pinfo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pet_panel.add_child(pinfo)
	bt_pet_name = reading_label("", 21, MINT)
	pinfo.add_child(bt_pet_name)
	bt_pet_hp = ProgressBar.new()
	bt_pet_hp.custom_minimum_size = Vector2(0, 22)
	PixelUI.gauge(bt_pet_hp)
	bt_pet_hp.show_percentage = false
	bt_pet_hp.add_theme_stylebox_override("fill", _hp_fill(MINT))
	pinfo.add_child(bt_pet_hp)
	bt_pet_hp_lbl = reading_label("", 16, Color("b7f9de"))
	pinfo.add_child(bt_pet_hp_lbl)
	for title in [bt_pet_name, bt_enemy_name]:
		title.autowrap_mode = TextServer.AUTOWRAP_OFF
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# 独立裁切生境，让角色始终站在场地上，避免在长屏天空中悬空。
	bt_bg = TextureRect.new()
	bt_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bt_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bt_bg.clip_contents = true
	bt_bg.resized.connect(_fit_arena_art)
	bt_bg.custom_minimum_size.y = 212
	bt_board.add_child(bt_bg)
	battle_sky = Fx.scenery(bt_bg, "BG-01", reduced_motion)
	var arena := HBoxContainer.new()
	arena.add_theme_constant_override("separation", 12)
	bt_bg.add_child(arena)
	arena.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	arena.anchor_top = 0.22
	bt_pet_tex = TextureRect.new()
	bt_enemy_tex = TextureRect.new()
	for sprite in [bt_pet_tex, bt_enemy_tex]:
		var slot := CenterContainer.new()
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		arena.add_child(slot)
		sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var footing := Control.new()
		footing.custom_minimum_size = Vector2(120, 120)
		slot.add_child(footing)
		# A fixed footprint keeps both sprites on the same baseline during reflow.
		footing.add_child(sprite)
		sprite.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		sprite.flip_h = sprite == bt_pet_tex
		Detail.add_to(sprite, Detail.Kind.SHADE)
		var pose := CompanionLife.new()
		pose.name = "Pose"
		pose.arena = true
		pose.phase = 0.9 if sprite == bt_pet_tex else 2.2
		sprite.add_child(pose)
		pose.set_reduced_motion(reduced_motion)
	Detail.add_to(bt_bg, Detail.Kind.ARENA)
	feedback = BattleFeedback.new(bt_bg, bt_pet_tex, bt_enemy_tex, sound.cue)
	feedback.reduced = reduced_motion
	feedback.impact.connect(_show_battle_hp)
	feedback.finished.connect(_on_battle_feedback_finished)
	# 日志：可滚动，结算/掉落行始终能看到；高度随剩余空间伸展，但不侵占底部操作区
	bt_status = reading_label("", 18, SKY)
	bt_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bt_status.add_theme_stylebox_override("normal", PixelUI.frame(Color("10233af5"), Color("385a77"), 2))
	bt_journal.add_child(bt_status)
	var lp := panel_box(bt_journal, Vector2.ZERO, Vector2(1100, 170))
	lp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lp.custom_minimum_size = Vector2(0, 120)
	PixelUI.trim(lp, Color("101e32f8"), Color("395674"), 18, 13)
	bt_log_scroll = ScrollContainer.new()
	bt_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bt_log_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bt_log_scroll.resized.connect(_battle_fit_log)
	lp.add_child(bt_log_scroll)
	bt_log = reading_label("", 16, INK)
	bt_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bt_feed = BoxContainer.new()
	bt_feed.vertical = true
	bt_feed.alignment = BoxContainer.ALIGNMENT_CENTER
	bt_feed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_feed.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bt_feed.add_theme_constant_override("separation", 12)
	bt_log_scroll.add_child(bt_feed)
	bt_medal = TextureRect.new()
	bt_medal.custom_minimum_size = Vector2(82, 82)
	bt_medal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bt_medal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bt_medal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bt_feed.add_child(bt_medal)
	bt_history = reading_label("", 16, MUTED)
	bt_feed.add_child(bt_history)
	bt_feed.add_child(bt_log)
	# 操作行与结束按钮预留固定底部空间，避免「返回探索」压在日志上
	bt_intent = reading_label("", 16, GOLD)
	bt_intent.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bt_intent.add_theme_stylebox_override("normal", PixelUI.frame(Color("182e46"), Color("496880"), 2))
	v.add_child(bt_intent)
	bt_deck = BoxContainer.new()
	bt_deck.vertical = true
	bt_deck.add_theme_constant_override("separation", 8)
	v.add_child(bt_deck)
	bt_moves = HBoxContainer.new()
	bt_moves.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_moves.add_theme_constant_override("separation", 7)
	bt_deck.add_child(bt_moves)
	for move in ["hit", "guard", "burst", "heal"]:
		var button := reading_button("", 0)
		button.custom_minimum_size.x = 0
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		match move:
			"guard": PixelUI.button(button, Color("185254"), Color("68c8b1"))
			"burst": _style_capture_action(button)
			"heal": PixelUI.button(button, Color("36487a"), Color("7f97c5"))
		button.pressed.connect(_battle_command.bind(move))
		bt_move_buttons[move] = button
		bt_moves.add_child(button)
	bt_actions = GridContainer.new()
	bt_actions.columns = 2
	var orow := bt_actions
	orow.add_theme_constant_override("h_separation", 12)
	orow.add_theme_constant_override("v_separation", 8)
	orow.custom_minimum_size.y = 48
	orow.size_flags_vertical = Control.SIZE_SHRINK_END
	orow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_deck.add_child(orow)
	bt_aid_btn = reading_button("援护技", 0)
	PixelUI.button(bt_aid_btn, Color("185254"), Color("68c8b1"))
	bt_aid_btn.pressed.connect(_battle_aid)
	orow.add_child(bt_aid_btn)
	bt_swap_btn = reading_button("替换伙伴", 0)
	bt_swap_btn.pressed.connect(_battle_swap_menu)
	orow.add_child(bt_swap_btn)
	bt_flee_btn = reading_button("撤退", 0)
	PixelUI.button(bt_flee_btn, Color("382d42"), Color("966371"))
	bt_flee_btn.pressed.connect(_battle_flee)
	orow.add_child(bt_flee_btn)
	bt_pause_btn = reading_button("暂停自动", 0)
	bt_pause_btn.pressed.connect(_battle_toggle_pause)
	orow.add_child(bt_pause_btn)
	for action in [bt_aid_btn, bt_swap_btn, bt_flee_btn, bt_pause_btn]:
		action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_review = reading_button("查看战报", 0)
	bt_review.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_review.hide()
	bt_review.pressed.connect(func() -> void:
		if not battle.get("over", false) or battle.has("settlement"):
			return
		battle["review"] = not battle.get("review", false)
		_battle_sync_ui())
	orow.add_child(bt_review)
	bt_end_btn = reading_button("返回探索", 0)
	_style_capture_action(bt_end_btn)
	bt_end_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt_end_btn.visible = false
	bt_end_btn.pressed.connect(_continue_from_battle)
	orow.add_child(bt_end_btn)
	bt_save_check = Timer.new()
	bt_save_check.wait_time = 0.20
	bt_save_check.timeout.connect(_check_battle_save)
	add_child(bt_save_check)
	bt_timer = Timer.new()
	bt_timer.wait_time = 1.85
	bt_timer.timeout.connect(_battle_round)
	add_child(bt_timer)
	bt_content_scroll.resized.connect(_layout_battle)

func _mk_combatant(pet: Dictionary, is_enemy: bool, lv: int, floatval: float) -> Dictionary:
	var tmp := pet.duplicate(true)
	tmp["level"] = lv
	tmp["float"] = floatval
	var st := GameData.stats_of(tmp)
	return {
		"energy": 0, "pet": pet, "is_enemy": is_enemy, "hp": int(st["hp"]), "max_hp": int(st["hp"]),
		"shield": 0, "st": st, "aid_cd": 0, "heal_cd": 0, "atk_count": 0, "name": "",
	}

func _start_battle(chid: String, manual := false, chosen_opponent := "") -> void:
	if _outing_guard():
		return
	var pet := State.active_pet()
	if pet.is_empty():
		show_screen("capture")
		toast("先收服一只伙伴再来探索吧。", 3.0)
		return
	var ch: Dictionary = {}
	for c in GameData.CHAPTERS:
		if c["id"] == chid:
			ch = c
	if ch.is_empty():
		return
	var progress := Growth.progress(State.data)
	if not Growth.area_open(progress, chid):
		toast(Growth.requirements(progress, Growth.AREA_STEP[chid]), 4.0)
		return
	# 组装首回合数据时已需访问战斗控件，不能等到 show_screen。
	_ensure_screen("battle")
	_stop_combat_motion()
	bt_save_check.stop()
	bt_confirmation = ""
	var seen: Dictionary = Journal.snapshot(State.data).seen
	var opponent := chosen_opponent if chosen_opponent in Journal.options(chid, seen) else ""
	_prepare_encounter(ch, pet, _partner_pets(String(pet["id"])), State.data, opponent)
	# A fight in progress at midnight must not complete tomorrow's task.
	var day := State._commission_snapshot(State.data.get("commission", {}))
	battle["commission_date"] = day.date
	battle["commission_idx"] = int(day.idx)
	var epet: Dictionary = battle.foe.pet
	var ecoat := GameData.coat_info(epet.species, epet.coat)
	battle_sky.set("landscape", String(ch["bg"]))
	bt_scape = load_tex(BG_DIR + String(ch["bg"]) + ".webp")
	_fit_arena_art()
	_bind_fighter(bt_pet_tex, pet_texture(pet), pet)
	_bind_fighter(bt_enemy_tex, load_tex(PET_DIR + String(ecoat["pack"]) + ".png"), epet)
	bt_log.add_theme_color_override("font_color", INK)
	bt_auto_paused = manual
	battle["manual"] = manual
	if bt_end_btn:
		bt_end_btn.visible = false
	if bt_pause_btn:
		bt_pause_btn.text = "暂停自动"
		bt_pause_btn.disabled = false
	bt_last_color = SKY
	var first := State.record_encounter(Journal.key_for(epet), chid)
	var tip := "初次遇见 · 已记入图鉴" if first else "血量低时可用援护技，或替换伙伴。"
	bt_log_lines = ["%s  ·  %s\n%s" % [String(ch["name"]), String(battle.foe.temper) + String(GameData.SPECIES[epet.species].name), tip]]
	_battle_sync_ui()
	# 刚收服就出发时，收服奖励提示不能遮住双方血条。
	if toast_tween and toast_tween.is_valid():
		toast_tween.kill()
		toast_panel.modulate.a = 0.0
	show_screen("battle")
	if pet["skills"].has("guwu"):
		_battle_fx(bt_pet_tex, "boost")
	if pet["skills"].has("tiebi") or int(battle["me"].get("shield", 0)) > 0:
		_battle_fx(bt_pet_tex, "guard")
	if manual:
		bt_timer.stop()
	else:
		bt_timer.start()

func _prepare_encounter(ch: Dictionary, pet: Dictionary, others: Array, save: Dictionary, opponent := "") -> void:
	var wild: Array = ch["wild"]
	var esp: String = String(wild[rng.randi_range(0, wild.size() - 1)])
	var main_lv: int = int(pet["level"])
	var e_lv: int = clampi(maxi(int(ch["base_lv"]), int(round((float(ch["base_lv"]) + float(main_lv)) / 2.0))) + rng.randi_range(0, 1), 1, 30)
	var intro := _first_park_match(String(ch.id), pet, save)
	if intro:
		e_lv = 1
	var ecoats: Array = GameData.COATS[esp]
	var ecoat: Dictionary = ecoats[rng.randi_range(0, ecoats.size() - 1)]
	var enemy_name := "野生的" + String(GameData.SPECIES[esp]["name"])
	if not opponent.is_empty():
		esp = opponent.get_slice(":", 0)
		ecoat = GameData.coat_info(esp, opponent.get_slice(":", 1))
		enemy_name = Journal.title(opponent).get_slice("（", 0).replace(" · ", "·")
	var epet: Dictionary = {
		"id": "wild", "species": esp, "coat": String(ecoat["slug"]), "name": enemy_name,
		"level": e_lv, "xp": 0, "float": clampf(rng.randf_range(0.95, 1.05), 0.85, 1.15), "variant": false,
		"stage": 1, "bond": 0, "skills": [], "photo": "", "photo_kind": "wild",
		"voucher": false, "guide_evo": false, "battles": 0, "tendency": {"wild": 0, "spirit": 0, "bond": 0}, "met_date": "",
	}
	var me_c := _mk_combatant(pet, false, int(pet["level"]), float(pet["float"]))
	me_c["name"] = String(pet["name"])
	battle = {
		"chapter": ch, "me": me_c, "trail": opponent,
		"foe": _mk_combatant(epet, true, e_lv, float(epet["float"])),
		"round": 0, "over": false, "aid_cd": 0, "swap_cd": 0,
		"partners": others,
		"roster": {},  # pet_id -> 本场战斗态（HP/护盾/冷却/攻击计数）
	}
	battle["roster"][String(pet["id"])] = me_c
	var temper_roll := rng.randf()
	WildMatch.match_foe(battle.foe, pet, others, save, ch.id, 0.0 if intro else temper_roll)
	battle["foe"]["name"] = String(epet["name"]) + " Lv" + str(e_lv)
	# 泡泡盾天赋
	if String(GameData.SPECIES[pet["species"]]["talent"]) == "paodun":
		battle["me"]["shield"] = int(round(float(battle["me"]["max_hp"]) * 0.2))
	if String(GameData.SPECIES[esp]["talent"]) == "paodun":
		battle["foe"]["shield"] = int(round(float(battle["foe"]["max_hp"]) * 0.2))

func _partner_pets(exclude_id: String, roster: Dictionary = {}) -> Array:
	var out: Array = []
	for p in State.pets():
		var pid := String(p["id"])
		if pid == exclude_id or Outing.busy(State.data, pid):
			continue
		if roster.has(pid) and int(roster[pid].get("hp", 0)) <= 0:
			continue
		out.append(p)
	return out

func _alive_battle_partners() -> Array:
	if battle.is_empty():
		return []
	var roster: Dictionary = battle.get("roster", {})
	var out: Array = []
	for p in battle.get("partners", []):
		var pid := String(p["id"])
		if roster.has(pid) and int(roster[pid].get("hp", 0)) <= 0:
			continue
		out.append(p)
	return out

func _bind_fighter(sprite: TextureRect, art: Texture2D, pet: Dictionary) -> void:
	sprite.texture = art
	# The arena already has a lit ground plane. Keep the original alpha and coat.
	Appearance.apply(sprite, pet)
	sprite.get_node("Pose").bind_art()

func _battle_result_visible() -> bool:
	return battle.get("over", false) and (feedback == null or not feedback.busy())

func _battle_result_ready() -> bool:
	return _battle_result_visible() and not battle.has("settlement") and bt_confirmation in ["", "saved"]

func _hp_snapshot(combatant: Dictionary) -> Vector3i:
	return Vector3i(combatant.hp, combatant.max_hp, combatant.shield)

func _show_battle_hp(target: TextureRect, hp: Vector3i) -> void:
	var friendly := target == bt_pet_tex
	var track := bt_pet_hp if friendly else bt_enemy_hp
	var label := bt_pet_hp_lbl if friendly else bt_enemy_hp_lbl
	track.max_value = hp.y
	track.value = hp.x
	target.get_node("Pose").set_exhausted(hp.x <= 0)
	label.text = "HP %d / %d" % [hp.x, hp.y]
	if hp.z > 0:
		label.text += "   护盾 %d" % hp.z

func _battle_sync_ui() -> void:
	if battle.is_empty():
		return
	if bt_pet_name == null or bt_enemy_name == null:
		return
	var me: Dictionary = battle["me"]
	var foe: Dictionary = battle["foe"]
	bt_pet_name.text = "Lv%d  %s" % [int(me["pet"]["level"]), String(me["name"])]
	bt_enemy_name.text = "%s%s  Lv%d" % [foe.get("temper", "野生"), GameData.SPECIES[foe.pet.species].name, foe.pet.level]
	if feedback == null or not feedback.busy():
		_show_battle_hp(bt_pet_tex, _hp_snapshot(me))
		_show_battle_hp(bt_enemy_tex, _hp_snapshot(foe))
		if current_screen == "battle":
			_publish_qa_hook()
	var ended := _battle_result_visible()
	var summary := _battle_result_ready() and battle.has("result_text")
	var review: bool = summary and battle.get("review", false)
	if feedback == null or not feedback.busy():
		bt_review.visible = summary
		bt_review.text = "返回战果" if review else "查看战报"
		var result := summary and not review
		var opening := not summary and bt_log_lines.size() == 1
		bt_medal.texture = null
		var plate := bt_medal.get_node_or_null("ContrastPlate")
		if plate:
			plate.hide()
		if result and battle.has("visitor"):
			var key := String(battle.visitor)
			var coat := GameData.coat_info(key.get_slice(":", 0), key.get_slice(":", 1))
			bt_medal.texture = load_tex(PET_DIR + coat.pack + ".png")
			_set_pet_contrast(bt_medal, {"coat": coat.slug})
		elif result or opening:
			bt_medal.texture = icon_tex("nav-02" if opening else ("nav-07" if battle.get("victory", false) else "ic-06"))
		bt_history.visible = not result and bt_log_lines.size() > 1
		bt_history.text = "\n".join(bt_log_lines.slice(0, -1)) if bt_history.visible else ""
		bt_log.text = String(battle.result_text) if result else String(bt_log_lines.back()) if not bt_log_lines.is_empty() else ""
		bt_log.add_theme_color_override("font_color", INK if result else bt_last_color)
		bt_log.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if result or opening else HORIZONTAL_ALIGNMENT_LEFT
		_layout_battle()
		call_deferred("_battle_scroll_log")
	var over: bool = bool(battle.get("over", false))
	for button in [bt_pause_btn, bt_flee_btn, bt_swap_btn, bt_aid_btn]:
		button.visible = not ended
	var headline := ("手动战斗" if battle.get("manual", false) else "已暂停") if bt_auto_paused else "自动战斗"
	var accent := GOLD if bt_auto_paused else SKY
	if ended and (battle.has("settlement") or bt_confirmation == "unconfirmed"):
		headline = "保存未确认 · 请重试保存" if bt_confirmation == "unconfirmed" else "保存失败 · 请重试保存"
		accent = CORAL
	elif ended and bt_confirmation in ["pending", "recheck-queued"]:
		headline = "正在核对存档…"
	elif ended:
		headline = "胜利" if battle.get("victory", false) else "战败"
		accent = GOLD if battle.get("victory", false) else CORAL
	var round_text := "%d 回合" % int(battle.get("round", 0)) if battle.get("round", 0) else "准备中"
	if bt_auto_paused and not over and not (feedback and feedback.busy()):
		round_text = "请选择行动"
	bt_status.text = "%s  ·  %s" % [headline, round_text]
	if summary:
		if battle.get("victory", false):
			bt_status.text = "★  " + bt_status.text + "  ★"
		bt_status.add_theme_stylebox_override("normal", PixelUI.frame(Color("362f35"), accent.darkened(0.35), 3))
	else:
		bt_status.add_theme_stylebox_override("normal", PixelUI.frame(Color("10233af5"), Color("385a77"), 2))
	bt_status.add_theme_color_override("font_color", accent)
	var live_partners := _alive_battle_partners()
	var full_solo: bool = live_partners.is_empty() and int(me["hp"]) >= int(me["max_hp"])
	bt_aid_btn.disabled = int(battle.get("aid_cd", 0)) > 0 or over or full_solo
	bt_aid_btn.text = "援护 · 治疗" if live_partners.is_empty() else "伙伴援护"
	if int(battle.get("aid_cd", 0)) > 0:
		bt_aid_btn.text = "援护 · 冷却 %d" % int(battle["aid_cd"])
	elif full_solo:
		bt_aid_btn.text = "援护 · 满血"
	var swap_cd := int(battle.get("swap_cd", 0))
	if bt_swap_btn:
		bt_swap_btn.disabled = over or live_partners.is_empty() or swap_cd > 0
		bt_swap_btn.text = ("替换冷却 %d" % swap_cd) if swap_cd > 0 else "替换伙伴"
	bt_flee_btn.disabled = over
	if bt_pause_btn:
		bt_pause_btn.disabled = over
		bt_pause_btn.text = "自动战斗" if bt_auto_paused and not over else "暂停自动"
	if not over:
		var compact_actions := {
			bt_aid_btn: "援护" + (str(battle.aid_cd) if battle.aid_cd else ""),
			bt_swap_btn: "替换" + (str(swap_cd) if swap_cd else ""),
			bt_flee_btn: "撤退", bt_pause_btn: "自动" if bt_auto_paused else "暂停"}
		for button in compact_actions:
			button.set_meta("long_text", button.text)
			button.set_meta("short_text", compact_actions[button])
			if not bt_deck.vertical:
				button.text = compact_actions[button]
	_refresh_tactics(over)
	_sync_battle_end_button(ended)

func _refresh_tactics(over: bool) -> void:
	bt_intent.visible = not over
	bt_moves.visible = not over
	if over:
		return
	var me: Dictionary = battle.me
	var skills: Array = me.pet.skills
	var energy := int(me.get("energy", 0))
	var threat := Tactics.intent(battle.chapter.id, battle.round)
	var action := Tactics.title(skills, "burst")
	var hint := "攻击加力" if energy < 2 else action + "可用"
	if threat == "heavy":
		hint = "守反减伤%s并满力" % ("85%" if skills.has("tiebi") else "75%")
	elif threat == "open":
		hint = action + "伤害加成" if energy == 2 else ("攻击满力" if skills.has("guwu") else "敌人攻击减弱")
	var busy := feedback != null and feedback.busy()
	var charge := ["○○", "●○", "●●"][energy] as String
	bt_intent.text = ("行动中  ·  " + String(battle.get("last_move", "自动战斗"))) if busy else "%s  敌方%s  ·  %s" % [charge, Tactics.THREATS[threat], hint]
	bt_intent.add_theme_color_override("font_color", MINT if threat == "open" else (CORAL if threat == "heavy" else SKY))
	for move in bt_move_buttons:
		var button: Button = bt_move_buttons[move]
		button.visible = move != "heal" or skills.has("zhiyu")
		button.disabled = busy or not Tactics.legal(me, move)
		button.text = Tactics.title(skills, move)
		match move:
			"hit": button.text += (" +2" if threat == "open" and skills.has("guwu") and energy == 0 else " +1") if energy < 2 else ""
			"burst": button.text += " -2"
			"heal": button.text = "冷却%d" % me.heal_cd if me.heal_cd > 0 else "治愈 -1"

func _battle_command(move: String) -> void:
	if current_screen != "battle" or battle.is_empty() or battle.over or is_instance_valid(bt_swap_layer):
		return
	if (feedback and feedback.busy()) or not Tactics.legal(battle.me, move):
		return
	bt_timer.stop()
	bt_auto_paused = true
	bt_prefer_auto = false
	battle["manual"] = true
	_battle_round(move)

func _blog(line: String, color := INK) -> void:
	bt_log_lines.append(line)
	bt_last_color = color

func _battle_fit_log() -> void:
	if bt_feed == null or bt_log_scroll == null or bt_content_scroll == null:
		return
	# 不能把旧 Scroll 宽度反馈成日志最小宽度，否则横屏日志会撑住整张竖屏。
	var panel: PanelContainer = bt_log_scroll.get_parent()
	var panel_padding := panel.get_theme_stylebox("panel").get_minimum_size().x
	var outer_bar := bt_content_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var available := size.x - 80.0 - outer_bar
	if not bt_content.vertical:
		available = floorf((available - 8.0) / (1.0 + bt_board.size_flags_stretch_ratio))
	_fit_scroll_body(bt_log_scroll, bt_feed, maxf(available - panel_padding, 0.0))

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
	bt_log_scroll.scroll_vertical = 0 if battle.get("over", false) and not battle.get("review", false) else max_scroll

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

func _deal_damage(def: Dictionary, dmg: int) -> int:
	# 普攻、连击与两种援护共用护盾，日志只报实际扣除的生命。
	if int(def["shield"]) > 0:
		var absorbed: int = mini(int(def["shield"]), dmg)
		def["shield"] = int(def["shield"]) - absorbed
		dmg -= absorbed
		if absorbed > 0:
			_blog("泡泡盾吸收了 %d 点伤害。" % absorbed)
	var lost := mini(int(def["hp"]), dmg)
	def["hp"] = int(def["hp"]) - lost
	return lost

func _stop_combat_motion() -> void:
	if feedback:
		feedback.clear()

func _battle_fx(target: TextureRect, kind: String) -> void:
	if reduced_motion:
		Fx.combat_hit(target.get_parent(), kind, "", MINT if kind == "heal" else SKY, 1.0, false, true)
	else:
		Fx.action(target, kind)
	match kind:
		"guard": sound.cue("shield")
		"crit", "boost": sound.cue("hit")
		_: sound.cue(kind)

func _queue_battle_impact(target: TextureRect, caption: String, kind: String, wide: bool, color: Color, helper: Dictionary = {}) -> void:
	if not feedback:
		return
	var defender: Dictionary = battle.me if target == bt_pet_tex else battle.foe
	var beat := {"target": target, "caption": caption, "kind": kind, "strong": wide,
		"color": color, "hp": _hp_snapshot(defender)}
	if not helper.is_empty():
		beat["support"] = helper
		beat["art"] = pet_texture(helper)
	feedback.play(beat)

func _queue_strike(target: TextureRect, caption: String, critical := false, kind := "hit") -> void:
	var tint := GOLD if critical or kind == "bite" else (CORAL if target == bt_pet_tex else INK)
	if kind in ["guard", "dodge"]:
		tint = SKY
	_queue_battle_impact(target, caption, kind, critical or kind == "bite", tint)

func _queue_heal(target: TextureRect, points: int, helper: Dictionary = {}) -> void:
	_queue_battle_impact(target, "+%d" % points, "heal", false, MINT, helper)

func _on_battle_feedback_finished() -> void:
	if current_screen != "battle" or battle.is_empty():
		return
	if battle.get("over", false):
		_refresh_battle_result()
	else:
		_battle_sync_ui()

func _show_victory_effect() -> void:
	if not _battle_result_ready() or not battle.get("victory", false) or battle.get("victory_fx", false):
		return
	battle["victory_fx"] = true
	_battle_fx(bt_pet_tex, "win")

func _apply_hit(att: Dictionary, def: Dictionary, tex: TextureRect, bite := false, factor := 1.0, guarded := false) -> void:
	var r := _dmg_calc(att, def)
	if bool(r["miss"]):
		_blog("%s 的攻击被 %s 闪开了！" % [String(att["name"]), String(def["name"])])
		_queue_strike(tex, "闪开", false, "dodge")
		return
	var dmg := _deal_damage(def, maxi(1, roundi(float(r.dmg) * factor)))
	var actor := String(GameData.SPECIES[att.pet.species].name) if att.is_enemy else String(att.name)
	var hit := "暴击" if r.crit else "命中"
	_blog("%s  ·  %s  →  %s" % [actor, hit, "伤害 %d" % dmg if dmg > 0 else "护盾"], CORAL if att.is_enemy else MINT)
	var effect := "bite" if bite else "hit"
	if guarded or dmg == 0 or (not bite and def["pet"]["skills"].has("tiebi")):
		effect = "guard"
	_queue_strike(tex, ("-%d" % dmg) if dmg > 0 else "护盾", bool(r["crit"]), effect)
	# 天赋连击
	var ap: Dictionary = att["pet"]
	if String(GameData.SPECIES[ap["species"]]["talent"]) == "lianji" and int(def["hp"]) > 0:
		var chance := 0.35 if int(ap["stage"]) >= 2 else 0.25
		if rng.randf() < chance:
			var r2 := _dmg_calc(att, def)
			if not bool(r2["miss"]):
				var d2 := maxi(1, roundi(float(r2.dmg) * 0.6 * factor))
				d2 = _deal_damage(def, d2)
				_queue_strike(tex, ("-%d" % d2) if d2 > 0 else "护盾", false, "hit" if d2 > 0 else "guard")
				_blog("连击！追加一击 %d 点。" % d2, GOLD)

func _battle_round(move := "") -> void:
	if battle.is_empty() or bool(battle["over"]) or (feedback and feedback.busy()):
		return
	if (move == "" and bt_auto_paused) or (move != "" and not Tactics.legal(battle.me, move)):
		return
	var threat := Tactics.intent(battle.chapter.id, battle.round)
	var skills: Array = battle.me.pet.skills
	var choice := Tactics.plan(skills, move, threat, battle.me.get("energy", 0))
	var label := Tactics.title(skills, move) if move != "" else "自动战斗"
	if move == "guard" and threat == "heavy":
		label = "守反满力"
	elif move == "burst" and threat == "open":
		label += "对准空当"
	battle["last_move"] = "%s  ·  对手%s" % [label, Tactics.THREATS[threat]]
	_blog(battle.last_move, GOLD)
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
		if (c.is_enemy or move == "") and cp["skills"].has("zhiyu") and int(c["hp"]) > 0 and float(c["hp"]) < float(c["max_hp"]) * 0.4 and int(c["heal_cd"]) <= 0:
			var heal: int = int(round(float(c["max_hp"]) * 0.25))
			c["hp"] = mini(int(c["max_hp"]), int(c["hp"]) + heal)
			c["heal_cd"] = 4
			_queue_heal(bt_enemy_tex if c["is_enemy"] else bt_pet_tex, heal)
			_blog("%s 的治愈术发动，回复 %d 点生命。" % [String(c["name"]), heal])
		elif int(c["heal_cd"]) > 0:
			c["heal_cd"] = int(c["heal_cd"]) - 1
	# 先手：疾风天赋或灵巧高者
	var me_first: bool = float(me["st"]["agi"]) >= float(foe["st"]["agi"]) or String(GameData.SPECIES[me["pet"]["species"]]["talent"]) == "jifeng"
	var order: Array = [me, foe] if me_first or choice.first else [foe, me]
	for att in order:
		var def: Dictionary = foe if att == me else me
		if int(att["hp"]) <= 0 or int(def["hp"]) <= 0:
			continue
		var factor: float = choice.incoming if att.is_enemy else choice.power
		if not att.is_enemy and move != "":
			# Resolve the command only if the fighter survived to act.
			me.energy = choice.energy
			if move == "heal":
				var points := mini(int(me.max_hp - me.hp), maxi(1, roundi(me.max_hp * choice.heal)))
				me.hp += points
				me.heal_cd = 4
				_queue_heal(bt_pet_tex, points)
				_blog("治愈术  ·  回复 %d 点生命" % points, MINT)
			else:
				_apply_hit(att, def, bt_enemy_tex, move == "burst", factor)
			continue
		att["atk_count"] = int(att["atk_count"]) + 1
		# 猛咬：每 3 次自动攻击重击
		if att["pet"]["skills"].has("mengyao") and int(att["atk_count"]) % 3 == 0:
			var save_st: Dictionary = att["st"]
			var boosted: Dictionary = save_st.duplicate()
			boosted["str"] = float(boosted["str"]) * 1.4
			att["st"] = boosted
			_apply_hit(att, def, bt_enemy_tex if bool(def["is_enemy"]) else bt_pet_tex, true, factor)
			att["st"] = save_st
			_blog("（猛咬重击！）")
		else:
			_apply_hit(att, def, bt_enemy_tex if bool(def["is_enemy"]) else bt_pet_tex,
				att.is_enemy and threat == "heavy", factor, att.is_enemy and move == "guard")
	# 伙伴自动援护（概率受亲密度阶梯影响）
	if int(foe["hp"]) > 0 and int(me["hp"]) > 0:
		for pp in _alive_battle_partners():
			var bs := GameData.bond_stage_of(int(pp["bond"]))
			if rng.randf() < 0.22 + 0.08 * bs:
				var pst := GameData.stats_of(pp)
				var dmg: int = maxi(2, int(round(float(pst["str"]) * 0.5 * rng.randf_range(0.9, 1.1))))
				dmg = _deal_damage(foe, dmg)
				_queue_battle_impact(bt_enemy_tex, "-%d" % dmg if dmg > 0 else "护盾",
					"aid" if dmg > 0 else "guard", false, SKY, pp)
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
	bt_prefer_auto = not bt_auto_paused
	if bt_auto_paused:
		bt_timer.stop()
		_blog("已暂停自动推进，选择攻击或守反。")
	else:
		_blog("继续自动推进。")
		bt_timer.start()
	_battle_sync_ui()

func _battle_aid() -> void:
	if battle.is_empty() or bool(battle["over"]) or int(battle["aid_cd"]) > 0:
		return
	var me: Dictionary = battle["me"]
	var foe: Dictionary = battle["foe"]
	var live_partners := _alive_battle_partners()
	if live_partners.is_empty() and int(me["hp"]) >= int(me["max_hp"]):
		return
	battle["aid_cd"] = 4
	if live_partners.is_empty():
		# 无伙伴时：自援护（小治疗）
		var heal: int = int(round(float(me["max_hp"]) * 0.15))
		heal = mini(heal, int(me["max_hp"]) - int(me["hp"]))
		me["hp"] = int(me["hp"]) + heal
		_queue_heal(bt_pet_tex, heal)
		_blog("你为 %s 鼓劲，回复 %d 点生命。" % [String(me["name"]), heal])
	else:
		var pp: Dictionary = live_partners[0]
		for cand in live_partners:
			if int(cand["bond"]) > int(pp["bond"]):
				pp = cand
		if float(me["hp"]) < float(me["max_hp"]) * 0.4:
			var heal2: int = int(round(float(me["max_hp"]) * 0.25))
			if String(GameData.SPECIES[pp["species"]]["talent"]) == "shouhu":
				heal2 = int(round(float(heal2) * 1.5))
			me["hp"] = mini(int(me["max_hp"]), int(me["hp"]) + heal2)
			_queue_heal(bt_pet_tex, heal2, pp)
			_blog("援护！%s 为 %s 治疗，回复 %d 点。" % [String(pp["name"]), String(me["name"]), heal2])
		else:
			var pst := GameData.stats_of(pp)
			var dmg: int = maxi(2, int(round(float(pst["str"]) * 0.8 * rng.randf_range(0.9, 1.1))))
			dmg = _deal_damage(foe, dmg)
			_queue_battle_impact(bt_enemy_tex, "-%d" % dmg if dmg > 0 else "护盾",
				"aid" if dmg > 0 else "guard", true, SKY, pp)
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
	var np_id := String(np["id"])
	if Outing.busy(State.data, np_id):
		return
	if battle.get("roster", {}).has(np_id) and int(battle["roster"][np_id].get("hp", 0)) <= 0:
		return
	var me_pet: Dictionary = battle["me"]["pet"]
	_battle_store_me()
	battle["me"] = _battle_combatant_for(np)
	# 其余伙伴按「未出战且存活」列出，保证第三只也能上场（不再总把旧主角插回队头导致卡死）
	battle["partners"] = _partner_pets(np_id, battle.get("roster", {}))
	battle["swap_cd"] = 3
	if bt_pet_tex:
		_stop_combat_motion()
		_bind_fighter(bt_pet_tex, pet_texture(np), np)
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
	var others := _alive_battle_partners()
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
	if battle.is_empty() or bool(battle["over"]):
		return
	bt_timer.stop()
	battle["over"] = true
	var candidate := State.data.duplicate(true)
	var pet := State.get_pet(String(battle["me"]["pet"]["id"]), candidate)
	var foe_lv: int = int(battle["foe"]["pet"]["level"])
	candidate["battles"] = int(candidate["battles"]) + 1
	candidate["battles_won"] = int(candidate["battles_won"]) + 1
	# 经验与亲密度
	var xp_gain: int = 16 + foe_lv * 2
	var msgs := State.gain_xp(pet, xp_gain)
	pet["bond"] = int(pet["bond"]) + 3
	pet["battles"] = int(pet.get("battles", 0)) + 1
	pet["voucher"] = true  # 到对应生境实地探索获胜 = 现实凭证（演示口径）
	pet["tendency"]["wild"] = int(pet["tendency"]["wild"]) + 1
	pet["tendency"]["spirit"] = int(pet["tendency"]["spirit"]) + 1
	candidate["commission"] = State._commission_snapshot(candidate["commission"])
	candidate["commission"]["won"] = true
	# Like capture, only commit the daily flag alongside the successful play.
	# A swap counts the partner actually on the field at the end of the fight.
	var day: Dictionary = candidate.commission
	var revisit: bool = (battle.get("commission_date", "") == day.date
		and int(battle.get("commission_idx", -1)) == int(day.idx)
		and State._matches_commission(pet, day) and _commission_sample(day).is_empty())
	if revisit:
		day.done = true
	# 掉落（GDD 第七章：食材期望 0.5–0.6/场；进化材料 20%＋4 场保底；技能书 8%＋30 场保底）
	var drops: Array = []
	if rng.randf() < 0.55:
		var fk: String = ["meat", "grass", "mix"][rng.randi_range(0, 2)]
		candidate["inventory"][fk] += 1
		drops.append(String(GameData.FOODS[fk]["name"]) + "×1")
	var pity: Dictionary = candidate["pity"]
	if rng.randf() < 0.20 or int(pity["mat_miss"]) >= 4:
		candidate["inventory"]["evo_mat"] += 1
		pity["mat_miss"] = 0
		drops.append("进化材料×1")
	else:
		pity["mat_miss"] = int(pity["mat_miss"]) + 1
	if rng.randf() < 0.08 or int(pity["book_miss"]) >= 30:
		candidate["inventory"]["book"] += 1
		pity["book_miss"] = 0
		drops.append("技能书×1")
	else:
		pity["book_miss"] = int(pity["book_miss"]) + 1
	candidate["pity"] = pity
	var rewards := PackedStringArray(["%s  ·  经验 +%d  ·  亲密度 +3" % [String(pet["name"]), xp_gain]])
	for msg in msgs:
		rewards.append(msg)
	if not drops.is_empty():
		rewards.append("掉落  ·  " + "、".join(drops))
	if revisit:
		rewards.append("生境委托已完成，可领奖。")
	var message := "\n".join(rewards)
	battle["victory"] = true
	_settle_battle(candidate, message)

func _battle_lose() -> void:
	if battle.is_empty() or bool(battle["over"]):
		return
	bt_timer.stop()
	battle["over"] = true
	var candidate := State.data.duplicate(true)
	var pet := State.get_pet(String(battle["me"]["pet"]["id"]), candidate)
	candidate["battles"] += 1
	var msgs := State.gain_xp(pet, 4)
	pet["battles"] += 1
	var summary := "伙伴还在，喂点东西再来吧。\n安慰经验 +4"
	for msg in msgs:
		summary += "\n" + String(msg)
	_settle_battle(candidate, summary)

func _settle_battle(candidate: Dictionary, message: String) -> void:
	WildMatch.settle(candidate, battle.get("victory", false))
	# Settle a visitor with the same commit as rewards. A retry reuses this
	# candidate, so it cannot roll a second visitor or duplicate a drop.
	var area := String(battle.get("chapter", {}).get("id", ""))
	if Journal.TRAILS.has(area):
		var opponent: Dictionary = battle.get("foe", {}).get("pet", {})
		var today := State.today_str()
		var key := Journal.key_for(opponent)
		Journal.note(candidate, key, area, today)
		if battle.get("victory", false):
			var selected: bool = key == battle.get("trail", "")
			# The selected fighter is the tracked encounter; the win does not open a second sighting.
			var visitor := key if selected else Journal.visit(candidate, area, today)
			if not visitor.is_empty():
				battle["visitor"] = visitor
				var result_label := "击败" if selected else "路遇"
				message = "%s · %s  ✓ 图鉴\n%s" % [result_label, Journal.title(visitor), message]
	battle["settlement"] = candidate
	battle["result_text"] = message
	_commit_battle_result()

func _growth_reward(before: Dictionary) -> String:
	var after := Growth.progress(State.data)
	if after.rank == before.rank:
		return ""
	var msg := "解锁 %d 个专属位" % after.earned
	if not after.legacy:
		if before.rank < 1 and after.rank >= 1:
			msg += "  ·  郊野田野开放"
		if before.rank < 2 and after.rank >= 2:
			msg += "  ·  山林开放"
	return msg

func _commit_battle_result() -> void:
	if not battle.has("settlement"):
		return
	var before := Growth.progress(State.data)
	if State.commit_transaction(battle["settlement"]):
		var unlocked := _growth_reward(before)
		if not unlocked.is_empty():
			battle["result_text"] += "\n" + unlocked
		var after := Growth.progress(State.data)
		for area in ["field", "forest"]:
			if not Growth.area_open(before, area) and Growth.area_open(after, area):
				battle["next_area"] = area
				break
		battle.erase("settlement")
		_check_battle_save()
	else:
		_notify_save_result(false)
		_refresh_battle_result()

func _browser_save_state() -> String:
	if not OS.has_feature("web"):
		return "saved"
	var result = JavaScriptBridge.eval("document.getElementById('pp-save-status')?.dataset.state || ''", true)
	return result if result in ["saved", "pending", "recheck-queued"] else "unconfirmed"

func _check_battle_save() -> void:
	# State committed the engine file once. The shell independently checks
	# the last write and all referenced photos before we offer the next route.
	var state := _browser_save_state()
	if state in ["pending", "recheck-queued"]:
		if bt_save_check.is_stopped():
			bt_save_check.start()
	else:
		bt_save_check.stop()
	if bt_confirmation != state:
		bt_confirmation = state
		_refresh_battle_result()

func _refresh_battle_result() -> void:
	if _battle_result_ready() and not battle.get("result_logged", false):
		battle["result_logged"] = true
		_blog(battle["result_text"])
	_battle_sync_ui()
	_show_victory_effect()
	_publish_qa_hook()

func _sync_battle_end_button(ended: bool) -> void:
	bt_end_btn.visible = ended
	bt_end_btn.disabled = bt_confirmation in ["pending", "recheck-queued"]
	if battle.has("settlement") or bt_confirmation == "unconfirmed":
		bt_end_btn.text = "重试保存"
	elif bt_end_btn.disabled:
		bt_end_btn.text = "正在核对存档…"
	elif battle.has("next_area") and not _tracked_visitor():
		bt_end_btn.text = "前往" + Journal.source_name(battle.next_area)
	elif battle.has("visitor"):
		bt_end_btn.text = "查看路遇图鉴"
	else:
		bt_end_btn.text = "返回探索"

func _continue_from_battle() -> void:
	if not _battle_result_visible():
		return
	if battle.has("settlement"):
		_commit_battle_result()
		return
	if bt_confirmation == "unconfirmed":
		# Retry only the browser write, with the existing battle result.
		if State.save_game():
			_check_battle_save()
		else:
			_notify_save_result(false)
		return
	if not _battle_result_ready():
		return
	if battle.has("next_area") and not _tracked_visitor():
		_start_battle(battle.next_area, bt_auto_paused)
	elif battle.has("visitor"):
		var visitor := String(battle.visitor)
		show_screen("dex")
		_dex_open(visitor)
	else:
		show_screen("explore")

# ================= 图鉴 =================
var dex_body: VBoxContainer
var dex_scroll: ScrollContainer
var dex_labels: Array[Label] = []
var dex_back: Button
var dex_entry := ""
var dex_species := ""
var dex_filter := 0
var dex_position := 0
var dex_revision := 0
var dex_choose := false
const DEX_FILTERS := ["全部", "未遇见", "待收服", "已收服"]
const DEX_STATUS := ["未遇见", "已遇见", "✓ 收服", "✓ 进化"]
const DEX_INK := [MUTED, SKY, MINT, GOLD]
const DEX_FILL := [Color("213149"), Color("213f5b"), Color("1e443f"), Color("493b35")]

func _build_dex() -> void:
	var s := make_screen()
	screens["dex"] = s
	bg_image(s, "BG-02")
	dex_back = _add_screen_back("dex", _dex_back)
	_reading_paper(s)
	var scroll := ScrollContainer.new()
	dex_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = 40
	scroll.offset_right = -40
	scroll.offset_top = 68
	scroll.offset_bottom = -24
	s.add_child(scroll)
	dex_body = VBoxContainer.new()
	dex_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dex_body.add_theme_constant_override("separation", 14)
	scroll.add_child(dex_body)
	scroll.resized.connect(_layout_dex)

func _collection_progress() -> Dictionary:
	var collection := Journal.snapshot(State.data)
	var lit: Dictionary = collection.lit
	var used_photos := {}
	for pet in State.pets():
		used_photos[String(pet.get("photo", ""))] = true
		used_photos[String(pet.get("photo_hash", ""))] = true
	var seen_species := {}
	var missing_name := ""
	for species in GameData.COATS:
		for coat in GameData.COATS[species]:
			var key := "%s:%s" % [species, coat["slug"]]
			if lit.has(key):
				seen_species[species] = true
			elif missing_name.is_empty():
				missing_name = Journal.title(key)
	var next_sample: Dictionary = {}
	var best_score := -1
	var available := {}
	for entry in sample_entries:
		var file := String(entry["file"])
		if lit.has("%s:%s" % [entry["species"], entry["coat"]]) or used_photos.has("res://samples/" + file) or used_photos.has("sample|" + file):
			continue
		available["%s:%s" % [entry["species"], entry["coat"]]] = entry
		var score := 0 if seen_species.has(entry.species) else 2
		if collection.seen.has(Journal.key_for(entry)):
			score += 1
		if score > best_score:
			best_score = score
			next_sample = entry
	collection.merge({"next_sample": next_sample, "missing_name": missing_name, "available": available})
	return collection

func _meet_dex_sample(sample: Dictionary) -> void:
	if current_screen != "dex":
		return
	show_screen("capture")
	_cap_pick_sample(sample)

func _dex_label(text: String, font_size: int, color := Color(0.92, 0.94, 0.98)) -> Label:
	var label := lbl(text, font_size, color)
	label.set_meta("desktop_font", font_size)
	dex_labels.append(label)
	return label

func _coat_tile(fill: Color) -> StyleBoxFlat:
	var tile := StyleBoxFlat.new()
	tile.bg_color = fill
	tile.set_corner_radius_all(5)
	tile.content_margin_left = 10
	tile.content_margin_right = 10
	tile.content_margin_top = 164
	tile.set_border_width_all(2)
	tile.border_color = fill.lightened(0.19)
	tile.content_margin_bottom = 6
	return tile

func _dex_reset() -> void:
	dex_filter = 0
	dex_species = ""
	dex_entry = ""
	dex_choose = false
	_refresh_dex()

func _dex_back() -> void:
	if not dex_entry.is_empty():
		dex_entry = ""
		_refresh_dex(dex_position)
	elif dex_choose:
		dex_choose = false
		_refresh_dex()
	else:
		show_screen("home")

func _dex_open(key: String) -> void:
	if current_screen != "dex" or not dex_entry.is_empty() or not Journal.known(key):
		return
	dex_position = dex_scroll.scroll_vertical
	dex_entry = key
	_refresh_dex()
	_publish_qa_hook()

func _dex_select(filter: int, species: String) -> void:
	dex_filter = filter
	dex_species = species
	dex_choose = false
	_refresh_dex()

func _dex_toggle() -> void:
	dex_choose = not dex_choose
	_refresh_dex()

func _dex_row(parent: Control, gap: int = 12) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap)
	parent.add_child(row)
	return row

func _dex_chip(parent: Control, title: String, action: Callable, selected: bool = false) -> Button:
	var chip := reading_button(title, 0)
	chip.set_meta("dex_chip", true)
	_size_reading_button(chip)
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if selected:
		_style_capture_action(chip)
	chip.pressed.connect(action)
	parent.add_child(chip)
	return chip

# Stack phone controls in portrait. Reflow the same nodes on rotation so
# landscape still exposes portraits above the fold without resetting filters.
func _dex_band() -> BoxContainer:
	var band := BoxContainer.new()
	band.set_meta("dex_band", true)
	band.add_theme_constant_override("separation", 14)
	dex_body.add_child(band)
	return band

func _dex_header(collection: Dictionary) -> void:
	var heading := _dex_band()
	var head := _dex_row(heading)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := _dex_label("伙伴图鉴", 24, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(title)
	var scope := "物种 %d/%d" % [collection.species_seen.size(), GameData.COATS.size()]
	if not dex_species.is_empty():
		scope = "物种 · " + String(GameData.SPECIES[dex_species].name)
	_dex_chip(head, scope + ("  -" if dex_choose else "  +"), _dex_toggle, dex_choose)
	if dex_choose:
		var choices := HFlowContainer.new()
		choices.add_theme_constant_override("h_separation", 10)
		choices.add_theme_constant_override("v_separation", 10)
		dex_body.add_child(choices)
		for sid in [""] + GameData.COATS.keys():
			var text := "全部" if sid == "" else String(GameData.SPECIES[sid].name)
			var chip := _dex_chip(choices, text, _dex_select.bind(dex_filter, sid), sid == dex_species)
			chip.custom_minimum_size.x = 140
	var meters := _dex_row(heading, 16)
	meters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in [["遇见", collection.seen, SKY], ["收服", collection.lit, MINT], ["进化", collection.evolved, GOLD]]:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 7)
		meters.add_child(column)
		var label := _dex_label("%s %d/%d" % [item[0], item[1].size(), collection.total], 16, item[2])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(label)
		var bar := _progress_track(column, item[2])
		bar.max_value = collection.total
		bar.value = item[1].size()
	var controls := _dex_band()
	var tabs := _dex_row(controls, 8)
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in DEX_FILTERS.size():
		_dex_chip(tabs, DEX_FILTERS[i], _dex_select.bind(i, dex_species), i == dex_filter)

	if dex_filter == 0 and dex_species.is_empty() and not dex_choose:
		_dex_goal(collection, controls)

func _dex_match(collection: Dictionary, key: String) -> bool:
	match dex_filter:
		1: return not collection.seen.has(key)
		2: return collection.seen.has(key) and not collection.lit.has(key)
		3: return collection.lit.has(key)
	return true

func _dex_portrait(parent: Control, pet: Dictionary, unlocked: bool, top: int, height: int) -> void:
	var art := TextureRect.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.texture = pet_texture(pet)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	parent.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	art.offset_top = top
	art.offset_bottom = top + height
	if unlocked:
		_set_pet_contrast(art, pet)
	else:
		art.self_modulate = Color("0c1624b5")

func _dex_status(collection: Dictionary, key: String) -> int:
	if collection.evolved.has(key):
		return 3
	if collection.lit.has(key):
		return 2
	return 1 if collection.seen.has(key) else 0

func _dex_tile(grid: GridContainer, collection: Dictionary, number: int, key: String, coat: Dictionary) -> void:
	var status := _dex_status(collection, key)
	var accent: Color = DEX_INK[status]
	var sid := key.get_slice(":", 0)
	var caption := String(coat.name)
	if dex_species.is_empty():
		if GameData.COATS[sid].size() == 1:
			caption = GameData.SPECIES[sid].name
		elif dex_filter != 0:
			caption = Journal.title(key)
	var cell := _dex_label(caption, 16, INK if status else MUTED)
	cell.set_meta("coat_caption", caption)
	var frame := _coat_tile(DEX_FILL[status])
	frame.border_color = accent.darkened(0.54 if status == 0 else 0.32)
	cell.add_theme_stylebox_override("normal", frame)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grid.add_child(cell)
	var state := _dex_label("%02d   %s" % [number, DEX_STATUS[status]], 16, accent)
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.add_child(state)
	state.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	state.offset_top = 4
	var pet: Dictionary = collection.forms.get(key, {"species": key.get_slice(":", 0), "coat": coat.slug, "stage": 1})
	_dex_portrait(cell, pet, status > 0, 47, 112)
	var open := TextureButton.new()
	open.set_meta("coat_key", key)
	open.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	open.tooltip_text = Journal.title(key)
	open.pressed.connect(_dex_open.bind(key))
	cell.add_child(open)
	open.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _dex_tiles(collection: Dictionary) -> void:
	var groups := {}
	var number := 0
	for sid in GameData.COATS:
		var group: String = sid
		if dex_species.is_empty():
			if dex_filter != 0:
				group = "filtered"
			elif GameData.COATS[sid].size() == 1:
				group = "wild"
		for coat in GameData.COATS[sid]:
			number += 1
			var key := "%s:%s" % [sid, coat.slug]
			if not dex_species.is_empty() and sid != dex_species:
				continue
			if not groups.has(group):
				groups[group] = {"entries": [], "seen": 0, "total": 0}
			groups[group].total += 1
			if collection.seen.has(key):
				groups[group].seen += 1
			if _dex_match(collection, key):
				groups[group].entries.append([number, key, coat])
	var shown := 0
	for group in groups:
		var entries: Array = groups[group].entries
		if entries.is_empty():
			continue
		shown += entries.size()
		if group != "filtered":
			var title := "水陆空伙伴" if group == "wild" else String(GameData.SPECIES[group].name)
			dex_body.add_child(_dex_label("%s  ·  遇见 %d/%d" % [title, groups[group].seen, groups[group].total], 18, SKY))
		var grid := GridContainer.new()
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 12)
		dex_body.add_child(grid)
		for entry in entries:
			_dex_tile(grid, collection, entry[0], entry[1], entry[2])
	if shown == 0:
		var text := "还没有遇见，去野外探索吧。"
		if dex_filter == 1:
			text = "这里的花色都遇见了！"
		elif dex_filter == 2:
			text = "暂无待收服的伙伴。遇见后会出现在这里。"
		elif dex_filter == 3:
			text = "还没有收服，试试样本或照片。"
		dex_body.add_child(_dex_label(text, 18, MUTED))
		_dex_chip(dex_body, "查看全部", _dex_select.bind(0, ""))

func _dex_care(id: String) -> void:
	if State.set_active(id):
		show_screen("petcare")

func _dex_detail(collection: Dictionary) -> void:
	var key := dex_entry
	var sid := key.get_slice(":", 0)
	var slug := key.get_slice(":", 1)
	var sp: Dictionary = GameData.SPECIES[sid]
	var coat := GameData.coat_info(sid, slug)
	var status := _dex_status(collection, key)
	var pet: Dictionary = collection.forms.get(key, {"species": sid, "coat": slug})
	dex_body.add_child(_dex_label(Journal.title(key), 24, GOLD))
	var forms := _dex_row(dex_body)
	for stage in [1, 2]:
		var unlocked := status >= 1 if stage == 1 else status == 3
		var caption := "初始形态" if stage == 1 else ("成熟形态" if unlocked else "进化后点亮")
		var label := _dex_label(caption, 16, (MINT if stage == 1 else GOLD) if unlocked else MUTED)
		var frame := _coat_tile(DEX_FILL[stage if unlocked else 0])
		frame.content_margin_top = 224
		label.add_theme_stylebox_override("normal", frame)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		forms.add_child(label)
		var model := pet.duplicate(true)
		model.stage = stage
		_dex_portrait(label, model, unlocked, 12, 204)
	var first: Dictionary = State.data.get("encounters", {}).get(key, {})
	var line: String = DEX_STATUS[status]
	if not first.is_empty():
		line += "  ·  初遇%s  ·  %s" % [Journal.source_name(first.source), first.date]
	elif pet.get("met_date", "") != "":
		line += "  ·  相遇 " + String(pet.met_date)
	dex_body.add_child(_dex_label(line, 16, DEX_INK[status]))
	dex_body.add_child(_dex_label(Journal.locations(key), 18, SKY))
	if collection.available.has(key):
		if Journal.TRAILS.has(first.get("source", "")):
			dex_body.add_child(_dex_label("从样本收下它，再去伙伴养成试技能。", 16, MINT))
		_dex_chip(dex_body, "样本相遇", _meet_dex_sample.bind(collection.available[key]), true)
	if collection.forms.has(key):
		var action := "去养成" if State.data.get("active_pet") == pet.id else "切换伙伴并养成"
		_dex_chip(dex_body, action, _dex_care.bind(pet.id), true)
	elif status < 2:
		_dex_chip(dex_body, "去拍照收服", show_screen.bind("capture"))
	if not State.pets().is_empty():
		_dex_chip(dex_body, "去探索", show_screen.bind("explore"))
	dex_body.add_child(_dex_label("%s 级  ·  %s系食材  ·  天赋 %s" % [sp.tier, sp.diet, GameData.TALENTS[sp.talent].name], 16, MINT))
	dex_body.add_child(_dex_label("、".join(coat.features), 16))
	if status > 0:
		dex_body.add_child(_dex_label(GameData.talent_desc(String(sp.talent), int(pet.get("stage", 1))), 16, MUTED))

func _refresh_dex(position_y: int = 0) -> void:
	if dex_body == null:
		return
	dex_labels.clear()
	for ch in dex_body.get_children():
		dex_body.remove_child(ch)
		ch.queue_free()
	var collection := _collection_progress()
	dex_back.text = "← 返回图鉴" if not dex_entry.is_empty() or dex_choose else "← 返回小屋"
	if not dex_entry.is_empty():
		_dex_detail(collection)
	else:
		_dex_header(collection)
		_dex_tiles(collection)
		if dex_filter == 0 and dex_species.is_empty():
			_dex_roster()
	_layout_dex()
	# Wait for the scroll range to reflect this specific set of controls.
	dex_revision += 1
	var revision := dex_revision
	get_tree().process_frame.connect(func() -> void:
		if revision == dex_revision:
			dex_scroll.scroll_vertical = position_y, CONNECT_ONE_SHOT)

func _dex_goal(collection: Dictionary, controls: Control) -> void:
	var sample: Dictionary = collection.next_sample
	if not sample.is_empty():
		var text := "样本相遇 · " + Journal.title(Journal.key_for(sample)).get_slice("（", 0)
		var next := _dex_chip(controls, text, _meet_dex_sample.bind(sample))
		next.add_theme_color_override("font_color", MINT)
	elif not String(collection.missing_name).is_empty():
		dex_body.add_child(_dex_label("下次拍照可以找：%s" % collection.missing_name, 18))
		_dex_chip(controls, "去拍照收服", show_screen.bind("capture"))
	else:
		dex_body.add_child(_dex_label("花色已集齐！带伙伴去探索吧。", 18, GOLD))
		_dex_chip(controls, "去探索", show_screen.bind("explore"))

func _dex_roster() -> void:
	# 变异专区（无变异时也保留标题，避免标题空许）
	var vars: Array = []
	for p in State.pets():
		if bool(p.get("variant", false)):
			vars.append("%s（%s · S 级邂逅 · %s 相遇）" % [String(p["name"]), String(GameData.SPECIES[p["species"]]["name"]), String(p.get("met_date", ""))])
	dex_body.add_child(_dex_label("变异专区", 20, Color(1.0, 0.7, 0.85)))
	if vars.size() > 0:
		dex_body.add_child(_dex_label("\n".join(vars), 16, Color(1.0, 0.85, 0.9)))
	else:
		dex_body.add_child(_dex_label("暂无变异个体。", 16, Color(0.8, 0.75, 0.85)))
	# 我的伙伴一览（含相遇档案）
	dex_body.add_child(_dex_label("我的伙伴", 20, Color(1.0, 0.85, 0.4)))
	for p in State.pets():
		dex_body.add_child(_dex_label("%s · %s Lv%d · 相遇 %s · 出战 %d 场" % [
			pet_display_name(p), String(GameData.SPECIES[p["species"]]["name"]), int(p["level"]),
			String(p.get("met_date", "")), int(p.get("battles", 0))], 16, Color(0.9, 0.93, 1.0)))

# ================= 生境委托 =================
var com_body: VBoxContainer

func _build_commission() -> void:
	var s := make_screen()
	screens["commission"] = s
	bg_image(s, "BG-03")
	_add_screen_back("commission")
	com_body = _reading_page(s)

func _commission_sample(c: Dictionary) -> Dictionary:
	for entry in sample_entries:
		if not State._matches_commission(entry, c):
			continue
		var path := "res://samples/" + String(entry["file"])
		if _find_existing_capture_pet("sample|" + String(entry["file"]), path).is_empty():
			return entry
	return {}

# Use actual photo paths / hashes, not sightings or collection flags. An
# existing partner can cover a day only once all matching samples are used.
func _commission_brief(idx: int) -> String:
	var info: Dictionary = GameData.COMMISSIONS[idx]
	if _commission_sample({"idx": idx}).is_empty():
		return "用%s赢一场探索" % info.partner
	return String(info.text).get_slice("（", 0)

func _commission_partner(c: Dictionary) -> Dictionary:
	var current := State.active_pet()
	if not current.is_empty() and State._matches_commission(current, c) and not Outing.busy(State.data, current.id):
		return current
	for pet in State.pets():
		if State._matches_commission(pet, c) and not Outing.busy(State.data, pet.id):
			return pet
	return {}

func _explore_commission(c: Dictionary, partner: Dictionary) -> void:
	if current_screen != "commission":
		return
	var day := State.ensure_commission()
	if (not is_same(partner, State.get_pet(partner.id)) or day.date != c.date or int(day.idx) != int(c.idx)
			or not State._matches_commission(partner, day) or Outing.busy(State.data, partner.id)
			or not _commission_sample(day).is_empty()):
		_refresh_commission()
		return
	if not State.set_active(partner.id):
		_notify_save_result(false)
		return
	show_screen("explore")

func _refresh_commission() -> void:
	if com_body == null:
		return
	for ch in com_body.get_children():
		ch.queue_free()
	var c := State.ensure_commission()
	var def: Dictionary = GameData.COMMISSIONS[int(c["idx"])]
	com_body.add_child(reading_label("生境委托", 25, GOLD))
	var sample := _commission_sample(c)
	var full: bool = Growth.progress(State.data).full
	var revisit := not bool(c.done) and sample.is_empty()
	var goal := String(def.text)
	var help := "实拍或使用样本收服符合条件的伙伴，即可领奖。委托不采集精确位置，错过当天也没有惩罚。"
	if c.done:
		goal = String(def.partner)
		help = "今天的委托已达成。"
	elif revisit:
		goal = _commission_brief(int(c.idx))
		help = "这类样本已收齐。获胜时，让%s留在场上。" % def.partner
		if not full:
			help += "也可拍照收服新的伙伴。"
	elif full:
		help = "专属位已满。样本伙伴不占名额，收服下方样本即可完成。"
	com_body.add_child(reading_label("今日目标   %s" % goal, 20, SKY))
	var how := reading_label(help, 16, MUTED)
	how.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	com_body.add_child(how)
	var status := "未完成"
	if bool(c.get("claimed", false)):
		status = "已完成并领取奖励"
	elif bool(c.get("done", false)):
		status = "已达成，待领取"
	com_body.add_child(reading_label(status, 18, MINT if bool(c.get("done", false)) else MUTED))
	com_body.add_child(reading_label("奖励   进化材料 +2   ·   出战伙伴亲密度 +10", 16, INK))
	if bool(c.get("done", false)):
		var claim := reading_button("领取奖励", 160)
		claim.disabled = bool(c.get("claimed", false))
		claim.pressed.connect(func() -> void:
			var claimed := State.claim_commission(String(c["date"]))
			toast("委托奖励已领取！" if claimed else State.save_error, 3.0)
			_refresh_commission())
		com_body.add_child(claim)
	else:
		if not sample.is_empty():
			var species := String(sample["species"])
			var coat := GameData.coat_info(species, String(sample["coat"]))
			var meet := reading_button("样本相遇 · %s · %s" % [GameData.SPECIES[species]["name"], coat["name"]], 160)
			meet.add_theme_color_override("font_color", MINT)
			meet.pressed.connect(func() -> void:
				show_screen("capture")
				_cap_pick_sample(sample))
			com_body.add_child(meet)
		else:
			var partner := _commission_partner(c)
			if partner.is_empty():
				var home := reading_button("回小屋查看伙伴", 160)
				home.pressed.connect(show_screen.bind("home"))
				com_body.add_child(home)
			else:
				com_body.add_child(reading_label("推荐出战 · " + String(partner.name), 17, MINT))
				var go := reading_button("带它去探索", 160)
				go.pressed.connect(_explore_commission.bind(c, partner))
				com_body.add_child(go)
		if not full:
			var capture := reading_button("去拍照收服", 160)
			capture.pressed.connect(show_screen.bind("capture"))
			com_body.add_child(capture)
	var next_idx: int = int(c.get("next_idx", State.commission_idx_for_date(State.tomorrow_str())))
	com_body.add_child(reading_label("明日约定   " + _commission_brief(next_idx), 17, MUTED))
	com_body.add_child(reading_label("今日相伴", 20, SKY))
	var goals := HFlowContainer.new()
	goals.add_theme_constant_override("h_separation", 22)
	com_body.add_child(goals)
	_daily_goals(goals, c)
	if State.pets().is_empty():
		com_body.add_child(reading_label("收服第一只伙伴后，就可以喂养、探索。", 16, MUTED))
		return
	var actions := HBoxContainer.new()
	com_body.add_child(actions)
	for action in [["去喂养", "petcare"], ["去探索", "explore"]]:
		if revisit and action[1] == "explore":
			continue  # The task route already selects a qualifying partner.
		var button := reading_button(action[0], 140)
		button.pressed.connect(show_screen.bind(action[1]))
		actions.add_child(button)

func _daily_goals(row: HFlowContainer, commission: Dictionary) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()
	for entry in [["fed", "喂养"], ["won", "探索胜利"]]:
		var done := bool(commission.get(entry[0], false))
		var goal := reading_label("%s   %d/1" % [entry[1], int(done)], 16, MINT if done else MUTED)
		goal.autowrap_mode = TextServer.AUTOWRAP_OFF
		row.add_child(goal)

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
	var intro := "演示用样本照片全部来自 Wikimedia Commons，许可为 CC BY、CC BY-SA 或公有领域。作者与许可按来源页面登记；完整链接见致谢清单。\n引擎：Godot 4.4.1（MIT）。字体：Noto Sans SC 子集（OFL 1.1）。识别演示：Kimi（Moonshot AI），经 Cloudflare Workers 发给识别服务。详仓 docs/THIRD-PARTY.md 与 LICENSE。"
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
	scroll.follow_focus = true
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
	if _sample_credits_loaded:
		return _sample_credits_cache
	var path := "res://samples/credits.json"
	if not FileAccess.file_exists(path):
		push_warning("样本致谢缺失: %s" % path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("样本致谢解析失败: %s" % path)
		toast("样本致谢读取失败。", 3.0)
		return {}
	_sample_credits_cache = parsed
	_sample_credits_loaded = true
	return _sample_credits_cache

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
		_build_credits()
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
		"battle_area": battle.get("chapter", {}).get("id", ""),
		"battle_continue": bt_end_btn.text if bt_end_btn and bt_end_btn.visible and not bt_end_btn.disabled and current_screen == "battle" else "",
		"dex_entry": dex_entry if current_screen == "dex" else "",
		"reduced_motion": reduced_motion,
		"me_hp": me_hp,
		"foe_hp": foe_hp,
		"guide_done": bool(State.data.get("guide_done", false)),
	}
	var js := "window.__PP_QA = %s;" % JSON.stringify(payload)
	JavaScriptBridge.eval(js)

func _change_soundscape(key: String) -> void:
	if not sound.change(key):
		toast("设置保存失败，仅本次生效")
	elif key == "weather" and not (settings_layer and settings_layer.visible):
		if sky_hint:
			sky_hint.kill()
		sky_label.text = Soundscape.SKIES[sound.weather]
		sky_label.show()
		sky_hint = sky_label.create_tween()
		sky_hint.tween_interval(1.3)
		sky_hint.tween_callback(sky_label.hide)

const MOTION_PREFS := "user://visuals.cfg"

func _load_motion_preference() -> void:
	if OS.has_feature("web"):
		reduced_motion = bool(JavaScriptBridge.eval("""(() => {
			let choice = null;
			try { choice = localStorage.getItem('pixel-partner.motion'); } catch (_) {}
			if (choice === 'full' || choice === 'reduced') return choice === 'reduced';
			return window.matchMedia?.('(prefers-reduced-motion: reduce)').matches === true;
		})()""", true))
		return
	var config := ConfigFile.new()
	if config.load(MOTION_PREFS) == OK:
		reduced_motion = bool(config.get_value("screen", "reduced_motion", false))

func _update_motion_label() -> void:
	motion_button.text = "动态效果 · " + ("轻量" if reduced_motion else "完整")

func _toggle_motion() -> void:
	reduced_motion = not reduced_motion
	_update_motion_label()
	life.set_reduced_motion(reduced_motion)
	for layer in get_tree().get_nodes_in_group("outdoor_layers"):
		layer.set_reduced_motion(reduced_motion)
	if feedback:
		_stop_combat_motion()
		feedback.reduced = reduced_motion
		for fighter in [bt_pet_tex, bt_enemy_tex]:
			fighter.get_node("Pose").set_reduced_motion(reduced_motion)
		_on_battle_feedback_finished()
	var written := false
	if OS.has_feature("web"):
		var choice := "reduced" if reduced_motion else "full"
		written = bool(JavaScriptBridge.eval("""(() => {
			try { localStorage.setItem('pixel-partner.motion', '%s'); return true; } catch (_) { return false; }
		})()""" % choice, true))
	else:
		var config := ConfigFile.new()
		config.set_value("screen", "reduced_motion", reduced_motion)
		written = config.save(MOTION_PREFS) == OK
	if not written:
		toast("设置保存失败，仅本次生效")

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
	var v := _reading_page(settings_layer)
	var scroll := v.get_parent() as ScrollContainer
	settings_scroll = scroll
	scroll.offset_bottom = -104
	scroll.follow_focus = true
	settings_layer.visibility_changed.connect(func() -> void:
		if settings_layer.visible:
			scroll.scroll_vertical = 0
		else:
			_restore_opener(_settings_opener)
			_settings_opener = null)
	v.add_theme_constant_override("separation", 12)
	v.add_child(reading_label("视听设置", 24, GOLD))
	var switches := GridContainer.new()
	switches.columns = 2
	switches.add_theme_constant_override("h_separation", 10)
	switches.add_theme_constant_override("v_separation", 10)
	v.add_child(switches)
	for key in ["music", "nature", "effects", "weather"]:
		var toggle := reading_button("", 0)
		toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		toggle.pressed.connect(_change_soundscape.bind(key))
		sound.controls[key] = toggle
		switches.add_child(toggle)
	motion_button = reading_button("", 0)
	motion_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	motion_button.pressed.connect(_toggle_motion)
	_update_motion_label()
	switches.add_child(motion_button)
	sound.sync()
	v.add_child(reading_label("设置 / 存档", 24, GOLD))
	var save_info := "进度保存在当前浏览器。换设备或浏览器前，请先导出备份。"
	if State.web_backup_limited:
		save_info = "本机备份空间不足或不可用，请导出备份。"
	v.add_child(reading_label(save_info, 17, CORAL if State.web_backup_limited else INK))
	v.add_child(reading_label("存档包包含伙伴照片，请放在安全的地方。", 16, SKY))
	var exp_b := reading_button("导出存档包", 240)
	exp_b.pressed.connect(_export_save_bundle)
	v.add_child(exp_b)
	var imp_b := reading_button("导入存档包", 240)
	imp_b.pressed.connect(_import_save_bundle)
	v.add_child(imp_b)
	var retry_b := reading_button("重试保存", 240)
	retry_b.pressed.connect(func() -> void:
		if State.save_game():
			toast("正在确认浏览器存档。" if OS.has_feature("web") else "存档已写入。", 2.5)
		else:
			toast(State.save_error if State.save_error != "" else "保存失败，请导出备份。", 4.0))
	v.add_child(retry_b)
	v.add_child(reading_label("重置会清空进度。保留的旧照片不随新进度导出。", 16, Color(1.0, 0.7, 0.6)))
	var reset_keep := reading_button("重置存档（保留上传照片）", 320)
	reset_keep.pressed.connect(func() -> void: _confirm_reset(false))
	v.add_child(reset_keep)
	var reset_all := reading_button("重置存档并删除上传照片", 320)
	reset_all.add_theme_color_override("font_color", Color(1.0, 0.7, 0.6))
	reset_all.pressed.connect(func() -> void: _confirm_reset(true))
	v.add_child(reset_all)
	v.add_child(reading_label("许可：仓库 LICENSE（MIT）｜Godot MIT｜Noto CJK OFL 1.1。识别服务使用 Kimi。详见 docs/THIRD-PARTY.md。", 15, MUTED))
	settings_close = reading_button("关闭", 160)
	settings_close.pressed.connect(_hide_settings)
	settings_layer.add_child(settings_close)

func _show_settings() -> void:
	if settings_layer == null:
		_build_settings()
		_apply_responsive_layout(_portrait_mode)
	if not settings_layer.visible:
		_settings_opener = get_viewport().gui_get_focus_owner()
		settings_layer.show()
		if sound.controls.has("music"):
			sound.controls.music.grab_focus()
	move_child(settings_layer, get_child_count() - 1)
	if toast_panel:
		move_child(toast_panel, get_child_count() - 1)

func _dismiss_reset(prompt_id: int = 0) -> bool:
	if not reset_layer or (prompt_id != 0 and reset_layer.get_instance_id() != prompt_id):
		return false
	reset_layer.hide()
	reset_layer.queue_free()
	reset_layer = null
	_restore_opener(_reset_opener)
	_reset_opener = null
	return true

func _hide_settings() -> void:
	# 必须先清 busy 并关设置窗；再用 eval 关导入层。eval 失败也不能挡住关闭
	_import_ui_busy = false
	if settings_layer:
		settings_layer.visible = false
	_dismiss_reset()
	_force_close_import_ui()

func _confirm_reset(clear_uploads: bool) -> void:
	# The web import button can replace the save while this prompt is open.
	# Bind both actions to this prompt, even before queue_free runs.
	_dismiss_reset()
	_reset_opener = get_viewport().gui_get_focus_owner()
	var layer := Control.new()
	reset_layer = layer
	var prompt_id := layer.get_instance_id()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.z_index = 50
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := panel_box(center, Vector2.ZERO, Vector2.ZERO)
	panel.custom_minimum_size.x = minf(560.0, size.x - 60)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	panel.add_child(box)
	box.add_child(reading_label("重置存档", 24, CORAL))
	var msg := "确认重置存档？进度将不可恢复。"
	if clear_uploads:
		msg += "\n将同时删除已上传的照片。"
	else:
		msg += "\n已上传照片会保留在本地档案目录。"
	box.add_child(reading_label(msg, 17, Color(1.0, 0.85, 0.8)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var no := reading_button("取消", 200)
	no.pressed.connect(_dismiss_reset.bind(prompt_id))
	row.add_child(no)
	var yes := reading_button("确认重置", 200)
	PixelUI.button(yes, Color("773847"), CORAL)
	yes.pressed.connect(func() -> void:
		if not _dismiss_reset(prompt_id):
			return
		if not State.reset_game(clear_uploads):
			_notify_save_result(false)
			return
		first_visit = false
		var cleanup_error := State.save_error
		outing_pet = ""
		outing_alarm = 0
		_hide_settings()
		_refresh_top()
		_refresh_home()
		var bak_msg := ""
		if FileAccess.file_exists(State.SAVE_RESET_BAK_PATH):
			bak_msg = "原存档已备份为 user://save-before-reset.json。"
		if cleanup_error != "":
			toast(cleanup_error, 4.5)
			return
		toast("存档已重置。" + ("上传照片已删除。" if clear_uploads else "上传照片已保留。") + bak_msg, 4.5)
		_publish_qa_hook())
	row.add_child(yes)
	# 默认焦点在取消，避免误触确认
	no.grab_focus()

func _export_save_bundle() -> void:
	var bundle := State.export_bundle()
	if bundle.is_empty():
		toast(State.save_error, 4.5)
		return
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

func _js_flag_on(v: Variant) -> bool:
	# 绝不用 bool(v)（bool("false")==true）；只认明确哨兵
	var s := str(v).strip_edges().to_lower()
	return s == "1" or s == "ok"

func _arm_import_mailbox_poll() -> void:
	if _import_mailbox_armed:
		return
	if not OS.has_feature("web"):
		return
	_import_mailbox_armed = true
	_start_import_mailbox_poll()

func _start_import_mailbox_poll() -> void:
	if not OS.has_feature("web"):
		return
	if _import_poll_timer != null:
		return
	_import_poll_timer = Timer.new()
	_import_poll_timer.wait_time = 0.2
	_import_poll_timer.one_shot = false
	_import_poll_timer.autostart = true
	add_child(_import_poll_timer)
	_import_poll_timer.timeout.connect(_poll_import_mailbox)

func _poll_import_mailbox() -> void:
	# 用 eval 读/清信箱；导入路径禁止 get_interface
	if not OS.has_feature("web"):
		return
	var raw = JavaScriptBridge.eval("""
	(function(){
		try {
			var busy = window.__pp_import_busy_flag || '';
			var e = window.__pp_import_event || '';
			if (!e) {
				return JSON.stringify({busy: busy, e: '', p: ''});
			}
			var p = window.__pp_import_payload || '';
			window.__pp_import_event = '';
			window.__pp_import_payload = '';
			window.__pp_import_busy_flag = '';
			return JSON.stringify({busy: '', e: e, p: p});
		} catch (err) {
			return JSON.stringify({busy: '', e: '', p: ''});
		}
	})();
	""", true)
	var parsed = JSON.parse_string(str(raw))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	if str(parsed.get("busy", "")) == "1":
		_import_ui_busy = true
	var ev := str(parsed.get("e", "")).strip_edges()
	if ev == "":
		return
	var payload := str(parsed.get("p", ""))
	if ev == "ok":
		_on_import_web_file_text(payload)
	elif ev == "cancel":
		_on_import_web_cancel()
	elif ev == "error":
		_clear_import_web_hooks()
		toast(payload if payload != "" else "存档文件读取失败，请重新选择。", 4.5)

func _clear_import_mailbox_eval() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("""
	(function(){
		try {
			window.__pp_import_event = '';
			window.__pp_import_payload = '';
			window.__pp_import_busy_flag = '';
		} catch (e) {}
	})();
	""", true)

func _web_import_overlay_open() -> bool:
	if not OS.has_feature("web"):
		return false
	var v = JavaScriptBridge.eval("""
	(function(){
		try {
			if (typeof window.__PP_importOverlayOpen === 'function') {
				return String(window.__PP_importOverlayOpen() || '0');
			}
			var o = document.getElementById('pp-import-overlay');
			return (o && o.classList.contains('open')) ? '1' : '0';
		} catch (e) { return '0'; }
	})();
	""", true)
	return str(v).strip_edges() == "1"

func _web_import_is_active() -> bool:
	if not OS.has_feature("web"):
		return false
	var v = JavaScriptBridge.eval("""
	(function(){
		try {
			if (typeof window.__PP_importSaveActive === 'function') {
				return String(window.__PP_importSaveActive() || '0');
			}
			return '0';
		} catch (e) { return '0'; }
	})();
	""", true)
	return str(v).strip_edges() == "1"

func _force_close_import_ui() -> void:
	# 先清本地忙锁；再用 eval 关层。禁止 get_interface
	_import_ui_busy = false
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("""
	(function(){
		try {
			if (typeof window.__PP_cancelImportSave === 'function') {
				window.__PP_cancelImportSave();
			}
		} catch (e) {}
		try {
			window.__pp_import_event = '';
			window.__pp_import_payload = '';
			window.__pp_import_busy_flag = '';
		} catch (e2) {}
	})();
	""", true)

func _begin_web_import_overlay() -> bool:
	# 设置「导入存档包」：只用 eval 调页面方法，禁止 get_interface / .call()
	if not OS.has_feature("web"):
		return false
	var ret = JavaScriptBridge.eval("""
	(function(){
		try {
			if (typeof window.__PP_beginImportSave !== 'function') return 'missing';
			return String(window.__PP_beginImportSave() || '');
		} catch (e) { return 'error'; }
	})();
	""", true)
	if _js_flag_on(ret):
		return true
	return _web_import_overlay_open()

func _import_save_bundle() -> void:
	if OS.has_feature("web"):
		_arm_import_mailbox_poll()
		if _import_ui_busy and _web_import_overlay_open():
			return
		_import_ui_busy = true
		var opened := _begin_web_import_overlay()
		if not opened:
			_import_ui_busy = false
			_eval_upload_js("window.__PP_revealImportFallback?.()")
			toast("请点网页的「导入存档」，或刷新后再试。", 4.5)
			return
		toast("请在弹出层选择存档包，确认后才会替换。", 3.5)
	else:
		toast("请在 Web 试玩页使用导入；桌面调试可把包放到 user:// 后手动处理。", 4.0)

func _clear_import_web_hooks() -> void:
	_import_ui_busy = false
	_clear_import_mailbox_eval()

func _on_import_web_cancel(_args: Array = []) -> void:
	_clear_import_web_hooks()
	if settings_layer and settings_layer.visible:
		move_child(settings_layer, get_child_count() - 1)
		if toast_panel:
			move_child(toast_panel, get_child_count() - 1)
	toast("已取消导入。", 2.0)

func _on_import_web_file_text(text: String) -> void:
	_clear_import_web_hooks()
	# Also guard callers bypassing the HTML FileReader entry; never parse an unbounded bundle.
	if text.length() > MAX_IMPORT_BUNDLE_BYTES or text.to_utf8_buffer().size() > MAX_IMPORT_BUNDLE_BYTES:
		toast("存档包超过 128 MiB，无法在此页面导入。原进度未改动。", 4.5)
		return
	if text.strip_edges() == "":
		toast("未读到存档文件。", 3.0)
		return
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		toast("存档包无法解析。", 3.5)
		return
	var previous_error := State.save_error
	if not State.import_bundle(parsed):
		toast(State.save_error if State.save_error != "" else "导入失败。", 4.0)
		# Validation rejects only this file. Keep real write failures blocking trips.
		if not State.import_write_attempted:
			State.save_error = previous_error
		if settings_layer and settings_layer.visible:
			move_child(settings_layer, get_child_count() - 1)
		return
	if settings_layer:
		settings_layer.visible = false
	_dismiss_reset()
	first_visit = false
	# A different save can reuse the same pet IDs. Keep its persisted trip,
	# but never inherit the old save's pending departure.
	outing_pet = ""
	outing_alarm = 0
	# Replace the save only after import commits. Normal screen teardown invalidates
	# an active capture; also clear any inactive leftovers before showing the new save.
	if current_screen != "capture":
		_cap_abort_session(false)
	_refresh_top()
	show_screen("home")
	if State.load_warning != "":
		toast(State.load_warning, 5.0)
	else:
		toast("存档包已导入。", 3.0)
	_publish_qa_hook()

func _notify_save_result(ok: bool) -> void:
	if ok:
		return
	toast(State.save_error if State.save_error != "" else "保存失败，旧档仍保留。可在设置里重试或导出。", 4.5)

func _restore_opener(opener: Control) -> void:
	if is_instance_valid(opener) and opener.is_visible_in_tree() and not opener.is_queued_for_deletion():
		opener.grab_focus()

# Mouse dimmers do not isolate keyboard focus. Route navigation only while
# a button-only dialog is open, including when it has just changed its buttons.
func _modal_navigation(event: InputEvent) -> void:
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion):
		return
	var previous := event.is_action_pressed("ui_focus_prev", true) or event.is_action_pressed("ui_up", true) or event.is_action_pressed("ui_left", true)
	var following := event.is_action_pressed("ui_focus_next", true) or event.is_action_pressed("ui_down", true) or event.is_action_pressed("ui_right", true)
	var activate := event.is_action_pressed("ui_accept", true) or event.is_action_pressed("ui_select", true)
	if not (previous or following or activate):
		return
	for layer in [skill_ring, reset_layer, bt_swap_layer, settings_layer, credits_layer]:
		if not is_instance_valid(layer) or layer.is_queued_for_deletion() or not layer.is_visible_in_tree():
			continue
		var focused := get_viewport().gui_get_focus_owner()
		if activate and focused != null and layer.is_ancestor_of(focused):
			return
		get_viewport().set_input_as_handled()
		var targets: Array[Control] = []
		for button in layer.find_children("*", "BaseButton", true, false):
			if button.is_visible_in_tree() and not button.disabled and button.focus_mode == Control.FOCUS_ALL:
				targets.append(button)
		if not targets.is_empty():
			var index := targets.find(focused)
			if index < 0:
				index = targets.size() - 1 if previous else 0
			else:
				index = wrapi(index + (-1 if previous else 1), 0, targets.size())
			targets[index].grab_focus()
		return

func _input(event: InputEvent) -> void:
	_modal_navigation(event)
	# 首次画布输入后即可武装信箱轮询（早于 8s 回退）
	if OS.has_feature("web") and not _import_mailbox_armed:
		if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey:
			if event.is_pressed():
				_arm_import_mailbox_poll()

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if is_instance_valid(skill_ring):
		_leave_trial(skill_ring, false)
		get_viewport().set_input_as_handled()
		return
	if OS.has_feature("web") and _import_ui_busy:
		var overlay_was_open := _web_import_overlay_open() or _web_import_is_active()
		_import_ui_busy = false
		_force_close_import_ui()
		if overlay_was_open:
			# 先关掉导入层；设置窗保留，再按一次 Escape / 点关闭即可退出
			if settings_layer:
				settings_layer.visible = true
				move_child(settings_layer, get_child_count() - 1)
			toast("已取消导入。", 2.0)
		else:
			# 弹出层根本没打开却占着 busy：立刻清锁并关设置
			_dismiss_reset()
			if settings_layer:
				settings_layer.visible = false
		get_viewport().set_input_as_handled()
		return
	if _dismiss_reset():
		get_viewport().set_input_as_handled()
		return
	if settings_layer and settings_layer.visible:
		_hide_settings()
		get_viewport().set_input_as_handled()
		return
	if credits_layer and credits_layer.visible:
		_hide_credits()
		get_viewport().set_input_as_handled()
		return
	if current_screen == "dex":
		_dex_back()
		get_viewport().set_input_as_handled()
