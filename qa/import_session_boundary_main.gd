extends "res://scripts/main.gd"

# Presentation-only harness. The production import, screen transition, abort,
# confirmation/result buttons, matching Tween and finalize methods stay intact.
# No recognition request is started: tests inject only its completed response.
var messages: Array[String] = []
var eval_replies: Array = []
var eval_calls: Array[String] = []
var fixture_texture: Texture2D

func _ready() -> void:
	var img := Image.create_empty(4, 4, false, Image.FORMAT_RGB8)
	img.fill(Color(0.3, 0.5, 0.7))
	fixture_texture = ImageTexture.create_from_image(img)
	for screen_name in ["home", "capture", "petcare"]:
		var screen := Control.new()
		screens[screen_name] = screen
		add_child(screen)
	cap_stage = VBoxContainer.new()
	screens["capture"].add_child(cap_stage)
	settings_layer = Control.new()
	add_child(settings_layer)
	settings_layer.visible = false

func toast(message: String, _duration: float = 3.2) -> void:
	messages.append(message)

func _eval_upload_js(code: String) -> Variant:
	eval_calls.append(code)
	return eval_replies.pop_front() if not eval_replies.is_empty() else null

func load_tex(_path: String) -> Texture2D:
	return fixture_texture

func _layout_capture() -> void:
	pass

func _refresh_top() -> void:
	pass

func _refresh_home() -> void:
	pass

func _refresh_petcare() -> void:
	pass

func _publish_qa_hook() -> void:
	pass
