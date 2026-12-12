extends SceneTree

const Pattern = preload("res://scripts/photo_pattern.gd")
const Look = preload("res://scripts/appearance.gd")
var failed := false

func check(ok: bool, message: String) -> void:
	if not ok:
		print("FAIL ", message)
		failed = true

func _initialize() -> void:
	var source := Image.create_empty(64,64,false,Image.FORMAT_RGBA8)
	source.fill(Color("174767"))
	check(Pattern.analyze(source,"orange").is_empty(), "monochrome photo stays original")
	check(Pattern.analyze(null,"orange").is_empty(), "missing image stays original")
	source.fill_rect(Rect2i(12,12,20,40),Color("ef9a4e"))
	source.fill_rect(Rect2i(32,12,20,40),Color("422d25"))
	source.fill_rect(Rect2i(2,3,7,6),Color("ee994d"))
	var a := Pattern.analyze(source,"calico")
	if not a.is_empty():
		var overlap := 0
		var union := 0
		for y in 64:
			for x in 64:
				var expected := x >= 12 and x < 52 and y >= 12 and y < 52
				var predicted: bool = a.mask[y*64+x] != 0
				overlap += int(predicted and expected)
				union += int(predicted or expected)
		var iou := float(overlap)/maxi(1,union)
		print("Known silhouette overlap ",iou)
		check(iou > 0.95 and a.reliable,"segment subject and exclude distant warm distractor")
		check(a.mask[4*64+4] == 0 and a.mask[30*64+32] == 1, "background disconnected")
		check(Pattern.valid(a.pattern), "compact map")
		check(Pattern.analyze(source,"calico").pattern == a.pattern,"reproducible across loads")
	else:
		check(false,"distinct subject segmented")
	var left := Vector2(0.35,0.5)
	var right := Vector2(0.65,0.5)
	var face := Pattern.face_pattern(source,left,right)
	var blank := Pattern.atlas("","").get_image().get_pixel(0,0)
	check(blank == Color(0,0,0,0), "empty filter taps have zero RGB and alpha")
	check(Pattern.valid(face,true),"two taps yield an aligned face")
	check(face == Pattern.face_pattern(source,right,left),"tap order does not mirror markings")
	check(Pattern.face_pattern(source,left,left) == "", "ignore coincident eyes")
	check(Pattern.face_pattern(source,left,Vector2(0.35,0.8)) == "", "reject invalid landmarks")
	var reversed := source.duplicate() as Image
	reversed.flip_x()
	var opposite := Pattern.face_pattern(reversed,left,right)
	var b := Pattern.analyze(reversed,"calico")
	check(opposite != face and a.get("pattern","") != b.get("pattern",""), "same coat with reversed patches is distinct")
	for i in Pattern.FACE_ROWS:
		for x in Pattern.FACE_COLS:
			var j := i*Pattern.FACE_COLS
			check(face[j+x] == opposite[j+Pattern.FACE_COLS-1-x], "left/right patch orientation")
	check(Look.clean({"pattern":"?".repeat(192),"face":"1".repeat(400),"eye":"blue"},"cat") == {"eye":"blue"},"reject corrupt maps and retain legacy controls")
	check(Look.clean({"pattern":[], "face":face},"koi").is_empty(),"non-mammal never receives a face mask")
	var path := "res://samples/index.json"
	var samples: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var counts := [0,0,0]
	for item in samples:
		var image := Image.new()
		check(image.load_jpg_from_buffer(FileAccess.get_file_as_bytes("res://samples/" + item.file)) == OK, "sample decode")
		var result := Pattern.analyze(image,item.coat)
		if result.is_empty():
			counts[2] += 1
			continue
		check(Pattern.valid(result.pattern) and result.image.get_width() <= 66 and result.image.get_height() <= 66, "bounded output " + item.file)
		counts[0 if result.reliable else 1] += 1
	check(samples.size() == 31 and counts[0] > 0, "all licensed photos processed")
	print("Photo samples auto / review / fallback ",counts)
	print("PHOTO_PATTERN_FAIL" if failed else "PHOTO_PATTERN_PASS")
	quit(1 if failed else 0)
