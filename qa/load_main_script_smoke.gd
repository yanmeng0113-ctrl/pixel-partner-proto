extends SceneTree

func _initialize() -> void:
	# Autoloads are not available during SceneTree._init().
	call_deferred("_run")

func _run() -> void:
	if not root.has_node("State"):
		push_error("STATE_AUTOLOAD_NOT_READY")
		quit(1)
		return
	var s = load("res://scripts/main.gd")
	if s == null or not s.can_instantiate():
		push_error("FAILED_LOAD_MAIN")
		quit(1)
		return
	print("MAIN_SCRIPT_LOAD_OK class=", s.get_class())
	quit(0)
