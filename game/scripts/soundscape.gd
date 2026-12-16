extends Node
## Preferences are device-only. They never participate in State transactions.
const PREFS := "user://soundscape.cfg"
const SKIES := ["自动", "晴天", "落叶", "萤火虫", "小雨", "飘雪"]
const LABELS := {"music": "背景音乐", "nature": "环境声", "effects": "音效"}
var enabled := {"music": true, "nature": true, "effects": true}
var weather := 0
var night := false
var battle := false
var unlocked := false
var suspended := false
var web_focus: JavaScriptObject
var web_blur: JavaScriptObject
var web_visibility: JavaScriptObject
var music := AudioStreamPlayer.new()
var nature := AudioStreamPlayer.new()
var voices: Array[AudioStreamPlayer] = []
var clips := {}
var cursor := 0
var home_weather: Button
var controls := {}

func _init() -> void:
	add_child(music)
	add_child(nature)

func _ready() -> void:
	var file := ConfigFile.new()
	if OS.has_feature("web"):
		# A reload immediately after a tap can beat the virtual filesystem flush.
		# Only the three switches and weather index use synchronous web storage.
		var saved = JavaScriptBridge.eval("(()=>{try{return localStorage.getItem('pixel-partner.soundscape.v1') || ''}catch(e){return ''}})()")
		if saved is String and saved.length() == 4 and saved[0] in ["0", "1"] and saved[1] in ["0", "1"] and saved[2] in ["0", "1"] and saved[3].is_valid_int() and int(saved[3]) < SKIES.size():
			enabled.music = saved[0] == "1"
			enabled.nature = saved[1] == "1"
			enabled.effects = saved[2] == "1"
			weather = int(saved[3])
	elif file.load(PREFS) == OK:
		for key in enabled:
			var flag = file.get_value("sound", key, true)
			if flag is bool:
				enabled[key] = flag
		var code = file.get_value("scene", "weather", 0)
		if code is int and code >= 0 and code < SKIES.size():
			weather = code
	for i in 4:
		var voice := AudioStreamPlayer.new()
		voices.append(voice)
		add_child(voice)

func _input(event: InputEvent) -> void:
	if not unlocked and (event is InputEventScreenTouch or event is InputEventMouseButton or event is InputEventKey) and event.is_pressed():
		unlocked = true
		if OS.has_feature("web"):
			var win = JavaScriptBridge.get_interface("window")
			web_focus = JavaScriptBridge.create_callback(_web_focus)
			web_blur = JavaScriptBridge.create_callback(_web_blur)
			web_visibility = JavaScriptBridge.create_callback(_web_visibility)
			win.addEventListener("blur", web_blur)
			win.addEventListener("focus", web_focus)
			win.document.addEventListener("visibilitychange", web_visibility)
		sync()

func _exit_tree() -> void:
	if web_focus:
		var win = JavaScriptBridge.get_interface("window")
		win.removeEventListener("blur", web_blur)
		win.removeEventListener("focus", web_focus)
		win.document.removeEventListener("visibilitychange", web_visibility)

func _web_blur(_args: Array) -> void:
	_suspend(true)

func _web_focus(_args: Array) -> void:
	_suspend(bool(JavaScriptBridge.get_interface("document").hidden))

func _web_visibility(args: Array) -> void:
	_web_focus(args)

func _notification(what: int) -> void:
	if not is_node_ready() or OS.has_feature("web"):
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_suspend(true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_suspend(false)

func _suspend(value: bool) -> void:
	if suspended == value:
		return
	suspended = value
	if suspended:
		music.stop()
		nature.stop()
		for voice in voices:
			voice.stop()
	else:
		sync()

func _clip(key: String) -> AudioStream:
	if not clips.has(key):
		clips[key] = load("res://assets/audio/%s.ogg" % key)
	return clips[key]

func cue(key: String) -> void:
	if not unlocked or suspended or not enabled.effects:
		return
	var player := voices[cursor]
	cursor = (cursor + 1) % voices.size()
	player.stream = _clip(key)
	player.volume_db = -21 if key == "tap" else -12
	player.play()

func _loop(player: AudioStreamPlayer, key: String, audible: bool, db: float) -> void:
	if not audible:
		player.stop()
		return
	player.volume_db = db
	var track := _clip(key) as AudioStreamOggVorbis
	if track == null:
		player.stop()
		return
	if player.stream != track:
		track.loop = true
		player.stream = track
	if not player.playing:
		player.play()

func sky(kind: String) -> int:
	if weather > 0:
		return weather
	if kind == "room":
		return 3 if night else 2
	if kind == "BG-03":
		return 3
	if kind == "BG-02":
		return 2
	return [2, 4, 1, 2, 5][int(Time.get_unix_time_from_system() / 86400.0) % 5]

func sync() -> void:
	if not is_inside_tree():
		return
	for layer in get_tree().get_nodes_in_group("outdoor_layers"):
		layer.set_weather(sky(layer.landscape))
	if is_instance_valid(home_weather):
		home_weather.tooltip_text = "天气 · " + SKIES[weather]
	for key in controls:
		var raw_b = controls[key]
		if not is_instance_valid(raw_b):
			continue
		var b: Button = raw_b
		if key == "weather":
			b.text = "天气 · " + SKIES[weather]
		else:
			b.text = LABELS[key] + (" · 开" if enabled[key] else " · 关")
	if unlocked and not suspended:
		_loop(music, "trail" if battle else ("moon" if night else "porch"), enabled.music, -16.0)
		var rain := weather == 4
		var quiet := night or weather == 3
		_loop(nature, "rain" if rain else ("crickets" if quiet else "garden"), enabled.nature and not battle and weather != 5, -22.0 if rain else -26.0)

func change(key: String) -> bool:
	if key == "weather":
		weather = (weather + 1) % SKIES.size()
	else:
		enabled[key] = not enabled[key]
		if key == "effects":
			for voice in voices:
				voice.stop()
			cue("hello")
	sync()
	if OS.has_feature("web"):
		var code := "%d%d%d%d" % [int(enabled.music), int(enabled.nature), int(enabled.effects), weather]
		return JavaScriptBridge.eval("(()=>{try{localStorage.setItem('pixel-partner.soundscape.v1','%s');return localStorage.getItem('pixel-partner.soundscape.v1')}catch(e){return ''}})()" % code) == code
	var file := ConfigFile.new()
	for category in enabled:
		file.set_value("sound", category, enabled[category])
	file.set_value("scene", "weather", weather)
	return file.save(PREFS) == OK
