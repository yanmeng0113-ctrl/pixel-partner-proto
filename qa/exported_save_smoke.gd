extends SceneTree

# Run against the actual exported PCK with a fresh isolated XDG_DATA_HOME:
# godot --headless --main-pack web/index.pck --script /absolute/path/to/this.gd
# No State subclass, source-project import cache, or filesystem sample fallback.
const SAMPLE := "res://samples/sample_cat_tabby_01.jpg"
const UNKNOWN_SAMPLE := "res://samples/exported_smoke_missing_sample.jpg"
const SAMPLE_ID := "pet_1"
const UPLOAD_ID := "pet_2"
const UPLOAD_NAME := "exported-smoke-photo.jpg"
var st: Node

func _initialize() -> void:
	# Autoloads from the PCK must be initialized before compiling or calling State.
	call_deferred("_run")

func _check(ok: bool, detail: String) -> bool:
	if not ok:
		print("FAIL exported_save_smoke ", detail)
	return ok

func _same_json_values(a: Dictionary, b: Dictionary) -> bool:
	return JSON.parse_string(JSON.stringify(a)) == JSON.parse_string(JSON.stringify(b))

func _jpeg() -> PackedByteArray:
	var image := Image.create_empty(12, 8, false, Image.FORMAT_RGB8)
	image.fill(Color(0.15, 0.35, 0.7))
	image.set_pixel(0, 0, Color.WHITE)
	image.set_pixel(11, 7, Color.BLACK)
	return image.save_jpg_to_buffer(0.9)

func _upload_files() -> Dictionary:
	var files := {}
	for name in st.list_upload_files():
		files[String(name)] = FileAccess.get_file_as_bytes(st.UPLOAD_DIR + "/" + String(name))
	return files

func _content_intact(jpeg: PackedByteArray, stage: String) -> bool:
	if not _check(st.pets().size() == 2, stage + ": exactly two pets"):
		return false
	var sample_pet: Dictionary = st.get_pet(SAMPLE_ID)
	var upload_pet: Dictionary = st.get_pet(UPLOAD_ID)
	if not _check(not sample_pet.is_empty() and not upload_pet.is_empty(), stage + ": both identities preserved"):
		return false
	if not _check(sample_pet.get("name") == "Export-Sample" and sample_pet.get("photo_kind") == "sample" and sample_pet.get("photo") == SAMPLE, stage + ": sample metadata and reference preserved"):
		return false
	if not _check(upload_pet.get("name") == "Export-Upload" and upload_pet.get("photo_kind") == "upload", stage + ": upload metadata preserved"):
		return false
	# Exported .jpg paths may only exist through .remap -> imported texture.
	if not _check(ResourceLoader.exists(String(sample_pet["photo"]), "Texture2D"), stage + ": sample resolves as an exported texture"):
		return false
	var texture: Resource = ResourceLoader.load(String(sample_pet["photo"]), "Texture2D")
	if not _check(texture is Texture2D and texture.get_width() > 0 and texture.get_height() > 0, stage + ": actual sample texture loads"):
		return false
	var photo_path := String(upload_pet.get("photo", ""))
	if not _check(photo_path.begins_with(st.UPLOAD_DIR + "/") and FileAccess.file_exists(photo_path), stage + ": uploaded photo is persisted"):
		return false
	if not _check(FileAccess.get_file_as_bytes(photo_path) == jpeg, stage + ": uploaded JPEG bytes preserved exactly"):
		return false
	if not _check(st.active_pet().get("id") == UPLOAD_ID and int(st.data.get("captures", -1)) == 2 and st.inv("meat") == 11, stage + ": active pet and progress preserved"):
		return false
	return _check(st.list_upload_files().size() == 1, stage + ": only one uploaded photo, no orphan copies")

func _exercise() -> bool:
	var data_root := OS.get_environment("XDG_DATA_HOME").simplify_path().trim_suffix("/")
	var user_dir := OS.get_user_data_dir().simplify_path()
	if not _check(data_root != "" and data_root.is_absolute_path() and user_dir.begins_with(data_root + "/"), "a dedicated absolute XDG_DATA_HOME must contain user://"):
		return false
	if not _check(not FileAccess.file_exists(st.SAVE_PATH) and st.list_upload_files().is_empty(), "smoke requires a fresh isolated save directory"):
		return false
	print("EXPORTED_SAMPLE_RESOURCE raw_file=", FileAccess.file_exists(SAMPLE), " texture_resource=", ResourceLoader.exists(SAMPLE, "Texture2D"))
	if not _check(ResourceLoader.exists(SAMPLE, "Texture2D"), "exported sample fixture exists through ResourceLoader"):
		return false
	if not _check(not ResourceLoader.exists(UNKNOWN_SAMPLE, "Texture2D"), "unknown-sample fixture must not resolve"):
		return false
	var jpeg := _jpeg()
	if not _check(not jpeg.is_empty(), "generated JPEG fixture is nonempty"):
		return false
	var incoming: Dictionary = st.default_data()
	incoming["pets"] = [
		{"id": SAMPLE_ID, "name": "Export-Sample", "species": "cat", "coat": "tabby", "photo_kind": "sample", "photo": SAMPLE},
		{"id": UPLOAD_ID, "name": "Export-Upload", "species": "dog", "coat": "golden", "photo_kind": "upload", "photo": st.UPLOAD_DIR + "/" + UPLOAD_NAME},
	]
	incoming["active_pet"] = UPLOAD_ID
	incoming["captures"] = 2
	incoming["next_pet_seq"] = 3
	incoming["inventory"]["meat"] = 11
	var bundle := {"format": st.EXPORT_FORMAT, "version": st.SAVE_VERSION, "save": incoming, "uploads": {UPLOAD_NAME: Marshalls.raw_to_base64(jpeg)}}
	if not _check(st.import_bundle(bundle), "import real sample + generated upload: " + String(st.save_error)):
		return false
	if not _content_intact(jpeg, "initial import") or not _check(st.save_game(), "save imported progress"):
		return false
	var first: Dictionary = st.data.duplicate(true)
	st.data = st.default_data()
	st.load_game()
	if not _check(_same_json_values(st.data, first), "save/reload preserves all JSON values") or not _content_intact(jpeg, "reload"):
		return false
	print("PASS exported_sample_upload_import_save_reload")
	var exported: Dictionary = st.export_bundle()
	var photo_name := String(st.get_pet(UPLOAD_ID)["photo"]).get_file()
	if not _check(exported.get("format") == st.EXPORT_FORMAT and typeof(exported.get("uploads")) == TYPE_DICTIONARY and exported["uploads"].size() == 1, "export includes one upload in a valid bundle"):
		return false
	if not _check(Marshalls.base64_to_raw(String(exported["uploads"].get(photo_name, ""))) == jpeg, "exported base64 preserves JPEG bytes"):
		return false
	# Exercise the JSON wire representation used by exported save files.
	var reparsed = JSON.parse_string(JSON.stringify(exported))
	if not _check(typeof(reparsed) == TYPE_DICTIONARY and st.import_bundle(reparsed), "reimport serialized export: " + String(st.save_error)):
		return false
	if not _content_intact(jpeg, "reimport"):
		return false
	var second: Dictionary = st.data.duplicate(true)
	st.data = st.default_data()
	st.load_game()
	if not _check(_same_json_values(st.data, second), "reimport remains durable after reload") or not _content_intact(jpeg, "reimport reload"):
		return false
	print("PASS exported_bundle_json_roundtrip")
	var invalid: Dictionary = st.export_bundle().duplicate(true)
	for pet in invalid["save"]["pets"]:
		if pet["id"] == SAMPLE_ID:
			pet["photo"] = UNKNOWN_SAMPLE
	invalid["save"]["captures"] = 999
	var before: Dictionary = st.data.duplicate(true)
	var json_before := FileAccess.get_file_as_bytes(st.SAVE_PATH)
	var photos_before := _upload_files()
	if not _check(not st.import_bundle(invalid), "unknown exported sample reference is rejected"):
		return false
	if not _check(st.data == before and FileAccess.get_file_as_bytes(st.SAVE_PATH) == json_before and _upload_files() == photos_before, "rejected sample keeps previous memory, JSON and photo bytes"):
		return false
	st.load_game()
	if not _check(_same_json_values(st.data, before), "previous save survives reload after rejection") or not _content_intact(jpeg, "rejected import reload"):
		return false
	print("PASS exported_unknown_sample_preserves_save")
	return true

func _run() -> void:
	st = root.get_node_or_null("State")
	print("EXPORTED_SAVE_SMOKE_START engine=", Engine.get_version_info().string, " user=", OS.get_user_data_dir())
	if not _check(st != null and not st.data.is_empty(), "exported State autoload is ready"):
		quit(1)
		return
	var ok := _exercise()
	if ok:
		print("EXPORTED_SAVE_SMOKE_PASS")
	quit(0 if ok else 1)
