extends RefCounted

## Cosmetic only. Keep a few option IDs, never raw model text or a second copy of a photo.
const LOOK_SHADER := preload("res://scripts/pet_look.gdshader")
const Pattern = preload("res://scripts/photo_pattern.gd")
const OPTIONS := {
	"eye": {"": "原色", "blue": "蓝色", "green": "绿色", "gold": "金色", "brown": "棕色"},
	"tone": {"": "原色", "light": "变亮", "deep": "加深", "warm": "金色", "cool": "冷色"},
	"blaze": {"": "原样", "white": "白纹", "dark": "黑纹"},
	"bib": {"": "原样", "white": "白色"},
	"socks": {"": "原样", "white": "白色"},
}
const LABELS := {"eye": "眼睛", "tone": "色调", "blaze": "鼻梁", "bib": "胸", "socks": "爪"}
const IRIS := {"blue": Color("4fbcff"), "green": Color("76dd8d"), "gold": Color("ffc448"), "brown": Color("b37550")}
# Eye centres and ground level in each individual 256px texture. Mirroring uses the same UVs.
const ANCHORS := {
	"BC-01": [Vector4(75, 111, 129, 122), 237],
	"PE-10": [Vector4(53, 106, 104, 112), 233],
	"BC-02": [Vector4(75, 110, 128, 121), 237],
	"PE-11": [Vector4(51, 106, 102, 113), 235],
	"BC-03": [Vector4(76, 107, 128, 118), 237],
	"PE-12": [Vector4(50, 103, 101, 110), 235],
	"BC-04": [Vector4(74, 113, 128, 122), 237],
	"PE-01": [Vector4(51, 107, 102, 114), 235],
	"BC-05": [Vector4(81, 102, 135, 112), 237],
	"PE-13": [Vector4(52, 99, 102, 105), 233],
	"BC-06": [Vector4(82, 102, 136, 113), 237],
	"PE-14": [Vector4(52, 99, 102, 106), 233],
	"BC-07": [Vector4(81, 100, 135, 112), 237],
	"PE-15": [Vector4(51, 96, 101, 102), 234],
	"BC-08": [Vector4(81, 101, 135, 110), 237],
	"PE-16": [Vector4(51, 96, 101, 102), 234],
	"BC-09": [Vector4(76, 107, 129, 117), 237],
	"PE-17": [Vector4(50, 102, 97, 108), 227],
	"BC-11": [Vector4(78, 107, 130, 121), 237],
	"PE-19": [Vector4(50, 107, 97, 113), 229],
	"BC-12": [Vector4(78, 111, 130, 120), 237],
	"PE-20": [Vector4(48, 101, 95, 109), 229],
	"BC-13": [Vector4(77, 104, 129, 115), 237],
	"PE-21": [Vector4(55, 102, 99, 109), 222],
	"BD-01": [Vector4(67, 83, 109, 90), 230],
	"PE-02": [Vector4(54, 75, 86, 81), 223],
	"BD-02": [Vector4(66, 79, 110, 85), 234],
	"PE-22": [Vector4(48, 76, 80, 81), 219],
	"BD-03": [Vector4(66, 76, 110, 82), 235],
	"PE-23": [Vector4(48, 77, 80, 82), 218],
	"BD-04": [Vector4(75, 94, 117, 102), 237],
	"PE-24": [Vector4(58, 93, 91, 100), 224],
	"BD-05": [Vector4(70, 106, 108, 114), 237],
	"PE-25": [Vector4(50, 93, 85, 100), 240],
	"BD-07": [Vector4(73, 82, 113, 92), 236],
	"PE-27": [Vector4(53, 76, 87, 84), 229],
	"BD-08": [Vector4(73, 96, 116, 105), 237],
	"PE-28": [Vector4(48, 86, 87, 93), 239],
	"BD-09": [Vector4(80, 76, 123, 84), 237],
	"PE-29": [Vector4(57, 70, 91, 77), 230],
	"BD-10": [Vector4(71, 113, 133, 124), 237],
	"PE-30": [Vector4(59, 101, 116, 110), 244],
	"BD-11": [Vector4(68, 74, 117, 83), 236],
	"PE-31": [Vector4(49, 69, 90, 78), 232],
	"PS-05": [Vector4(78, 139, 122, 143), 237],
	"PE-06": [Vector4(58, 125, 101, 127), 244],
	"PS-04": [Vector4(42, 106, 86, 110), 204],
	"PE-05": [Vector4(31, 78, 69, 83), 209],
	"PS-01": [Vector4(54, 82, 123, 95), 231],
	"PE-03": [Vector4(42, 74, 99, 86), 228],
	"PS-02": [Vector4(57, 68, 116, 80), 228],
	"PE-08": [Vector4(42, 53, 93, 63), 243],
	"PS-06": [Vector4(43, 120, 96, 131), 214],
	"PE-07": [Vector4(34, 115, 82, 122), 215],
	"PS-07": [Vector4(38, 124, 81, 134), 192],
	"PE-04": [Vector4(29, 121, 68, 130), 189],
	"BC-10": [Vector4(82, 102, 134, 110), 237],
	"PE-18": [Vector4(50, 106, 99, 111), 222],
	"BD-06": [Vector4(79, 88, 126, 95), 237],
	"PE-26": [Vector4(62, 89, 102, 96), 236],
	"PS-03": [Vector4(55, 101, 128, 108), 220],
	"PE-09": [Vector4(55, 93, 127, 105), 228],
}

static func available(key: String, species: String) -> bool:
	return key in ["eye", "tone"] or species in ["cat", "dog"]

static func clean(raw: Variant, species: String) -> Dictionary:
	var result := {}
	if raw is Dictionary:
		for key in OPTIONS:
			var value: Variant = raw.get(key)
			if value is String and value != "" and OPTIONS[key].has(value) and available(key, species):
				result[key] = value
		if Pattern.valid(raw.get("pattern")):
			result["pattern"] = raw.pattern
		if species in ["cat", "dog", "rabbit"] and Pattern.valid(raw.get("face"),true):
			result["face"] = raw.face
	return result

# Use the existing short Chinese feature phrases only when both colour and body part are clear.
const EYE_WORDS := {
	"blue": ["蓝", "碧蓝", "天蓝", "浅蓝", "深蓝"],
	"green": ["绿", "碧绿", "翠绿", "浅绿"],
	"gold": ["黄", "金", "金黄", "琥珀", "铜"],
	"brown": ["棕", "深棕", "褐", "棕褐", "深褐"],
}
const MARKS := {
	"blaze": {"white": ["白鼻梁", "鼻梁白", "鼻梁有白", "白脸中线", "鼻梁上有白"], "dark": ["黑鼻梁", "鼻梁黑", "鼻梁有黑"]},
	"bib": {"white": ["白胸", "胸白", "胸部白", "胸前白", "胸前有白", "胸口白"]},
	"socks": {"white": ["白爪", "白袜", "白手套", "白脚", "爪子白", "脚尖白", "四爪白", "四肢末端白"]},
	"tone": {"deep": ["深色毛", "深橘", "深棕毛", "深金毛", "毛色较深"], "light": ["浅色毛", "浅橘", "浅棕毛", "浅金毛", "毛色较浅"]},
}

static func _note(found: Dictionary, key: String, value: String) -> void:
	# A conflict remains unresolved even if the same colour appears a third time.
	found[key] = value if found.get(key, value) == value else ""

# "Tabby" describes a pattern. Only use the orange pack when the model
# explicitly names orange fur or stripes, never for an eye, collar or background.
static func match_coat(species: String, coat: String, features: Array) -> String:
	if species != "cat" or coat != "tabby":
		return coat
	var orange := false
	for raw in features:
		if not raw is String:
			continue
		var phrase := String(raw).strip_edges().replace("色", "").replace("的", "")
		# The model uses 虎斑纹, 虎斑条纹 and 虎斑花纹 for the same marking.
		# Normalize only that noun and still require a whole feature match.
		phrase = phrase.replace("虎斑条纹", "虎斑纹").replace("虎斑花纹", "虎斑纹")
		for conflict in ["橘白", "橙白", "白底", "大面积白", "三花", "玳瑁", "银虎斑", "灰虎斑", "棕虎斑", "狸花", "可能", "疑似", "或", "不是橘", "非橘"]:
			if phrase.contains(conflict):
				return coat
		if phrase in ["橘虎斑纹", "橘虎斑", "橘虎斑猫", "橘条纹", "橘毛发", "橘短毛", "橘猫", "橘黄虎斑纹", "橙虎斑纹", "橙虎斑", "橙条纹", "橙毛发"]:
			orange = true
	return "orange" if orange else coat

static func infer(features: Array, species: String, coat: String, photo_tone: String) -> Dictionary:
	var found := {}
	for raw in features:
		if not raw is String:
			continue
		var phrase := String(raw).replace("色", "").replace("的", "").replace("呈", "").replace("为", "").replace("是", "")
		var uncertain := false
		for qualifier in ["不", "没", "无", "未", "可能", "似", "或", "异瞳", "鸳鸯", "模糊", "黄绿", "蓝绿"]:
			if phrase.contains(qualifier):
				uncertain = true
				break
		if uncertain:
			continue
		for eye in EYE_WORDS:
			for word in EYE_WORDS[eye]:
				if phrase.contains(word + "眼") or phrase.contains(word + "瞳") or phrase.contains("眼睛" + word) or phrase.contains("双眼" + word) or phrase.contains("虹膜" + word):
					_note(found, "eye", eye)
		for key in MARKS:
			for value in MARKS[key]:
				for token in MARKS[key][value]:
					if phrase.contains(token.replace("色", "").replace("的", "")):
						_note(found, key, value)
	if not found.has("tone") and coat in ["orange", "orangewhite", "golden", "yellowlab", "shiba"]:
		found["tone"] = photo_tone
	return clean(found, species)

static func apply(sprite: TextureRect, pet: Dictionary) -> void:
	sprite.material = null
	var look := clean(pet.get("appearance"), String(pet.get("species", "")))
	if look.is_empty() or not sprite.texture:
		return
	var pack := sprite.texture.resource_path.get_file().get_basename()
	if not ANCHORS.has(pack):
		return
	var mat := ShaderMaterial.new()
	mat.shader = LOOK_SHADER
	mat.set_shader_parameter("eyes", ANCHORS[pack][0])
	mat.set_shader_parameter("ground", float(ANCHORS[pack][1]))
	mat.set_shader_parameter("seated_cat", pack.begins_with("BC-"))
	if look.has("pattern") or look.has("face"):
		mat.set_shader_parameter("coat_map", Pattern.atlas(look.get("pattern",""),look.get("face","")))
		mat.set_shader_parameter("mapped_body", look.has("pattern"))
		mat.set_shader_parameter("mapped_face", look.has("face"))
	mat.set_shader_parameter("iris", IRIS.get(look.get("eye", ""), Color.TRANSPARENT))
	mat.set_shader_parameter("tone", OPTIONS.tone.keys().find(look.get("tone", "")))
	mat.set_shader_parameter("blaze", OPTIONS.blaze.keys().find(look.get("blaze", "")))
	mat.set_shader_parameter("bib", look.has("bib"))
	mat.set_shader_parameter("socks", look.has("socks"))
	sprite.material = mat
