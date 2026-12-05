extends SceneTree
func _init() -> void:
	var s = load("res://scripts/main.gd")
	if s == null:
		push_error("FAILED_LOAD_MAIN")
		quit(1)
		return
	print("MAIN_SCRIPT_LOAD_OK class=", s.get_class())
	quit(0)
