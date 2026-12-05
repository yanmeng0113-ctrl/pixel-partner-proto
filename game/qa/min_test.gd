extends SceneTree
func _ready() -> void:
	call_deferred("_run")
func _run() -> void:
	print("MIN_OK")
	var st = root.get_node("State")
	print("STATE ", st != null)
	st.reset_game(false)
	print("RESET_OK")
	quit(0)
