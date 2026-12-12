extends "res://scripts/main.gd"
var eval_replies: Array = []
var eval_calls: Array[String] = []
var messages: Array[String] = []
var recognized: Array[Vector2i] = []

func _ready() -> void:
	# Keep production screen teardown, but supply the pages that this headless
	# fixture navigates between instead of constructing the real UI without chrome.
	for screen_name in ["home", "capture", "petcare"]:
		var screen := Control.new()
		screens[screen_name] = screen
		add_child(screen)

func _eval_upload_js(code: String) -> Variant:
	eval_calls.append(code)
	return eval_replies.pop_front() if not eval_replies.is_empty() else null

func toast(msg: String, _dur: float = 3.2) -> void:
	messages.append(msg)

func _cap_recognize(img: Image) -> void:
	recognized.append(img.get_size())

func _refresh_home() -> void:
	pass

func _publish_qa_hook() -> void:
	pass
