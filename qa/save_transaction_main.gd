extends "res://scripts/main.gd"

# Loaded after the State autoload exists. Business methods are unchanged;
# quiet presentation keeps native failure tests independent of a live UI tree.
var messages: Array = []

func toast(message: String, _duration: float = 3.2) -> void:
	messages.append(message)

func _refresh_top() -> void:
	pass

func _refresh_petcare() -> void:
	pass

func show_screen(screen_name: String) -> void:
	current_screen = screen_name
