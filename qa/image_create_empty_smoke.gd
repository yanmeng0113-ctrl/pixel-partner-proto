extends SceneTree
# Smoke: Image.create_empty must exist (replacement for deprecated Image.create).
func _init() -> void:
	var img := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 0, 0, 1))
	assert(img.get_width() == 8)
	assert(img.get_height() == 8)
	print("IMAGE_CREATE_EMPTY_OK")
	quit(0)
