extends RefCounted

## Local photo analysis. Never send an image or retain source pixels in the save.
## The working grid is bounded independently of the camera resolution.
const LONG_EDGE := 64
const COLS := 16
const ROWS := 12
const FACE_COLS := 12
const FACE_ROWS := 9
const ZERO := Color(0.0, 0.0, 0.0, 0.0) # TRANSPARENT in Godot is white, unsuitable for sums or filter taps.
const SYMBOLS := ".123456789abcdefghijklmnop"
# Transparent, ink -> white, warm fur, rust, cool fur, moss, coral and amber.
const PALETTE := [
	ZERO, Color("231e2a"), Color("403643"), Color("625663"), Color("887d83"),
	Color("b1a7a5"), Color("d8d0c8"), Color("fff6e9"), Color("523332"), Color("754639"),
	Color("995837"), Color("bf7744"), Color("e3934b"), Color("ffb96a"), Color("f7d19b"),
	Color("ffe8bf"), Color("394453"), Color("59677c"), Color("8698ac"), Color("b0c1ca"),
	Color("484e31"), Color("718453"), Color("9eaf75"), Color("cc5038"), Color("f5794a"), Color("ffce60"),
]
const WARM := ["orange","orangewhite","golden","yellowlab","shiba","chocolab","goldfish","koi"]
const MULTI := ["calico","tortoiseshell","cow","bluewhite","bordercollie","bernese","husky","dalmatian"]

static func valid(value: Variant, face: bool = false) -> bool:
	if not value is String or value.length() != (FACE_COLS * FACE_ROWS if face else COLS * ROWS):
		return false
	var filled := 0
	for i in value.length():
		var symbol: String = value[i]
		if not SYMBOLS.contains(symbol):
			return false
		if symbol != ".":
			filled += 1
	return filled >= 12

static func _swatch(c: Color) -> int:
	if c.a < 0.5:
		return 0
	var hue := c.h
	var olive := hue >= 0.19 and hue < 0.44 and c.s > 0.21
	var best := INF
	var choice := 1
	for i in range(1, PALETTE.size()):
		if i >= 20 and i <= 22 and not olive:
			continue
		if i >= 16 and i <= 19 and (c.b < c.r or c.s < 0.06):
			continue
		var d: Color = PALETTE[i] - c
		var score := d.r*d.r + 1.25*d.g*d.g + d.b*d.b
		if score < best:
			choice = i
			best = score
	return choice

static func _coat_weight(c: Color, coat: String) -> float:
	var warm := c.r > c.b + 0.075 and c.r > c.g and c.g >= c.b - 0.03
	var dark := c.v < 0.36
	var white := c.s < 0.26 and c.v > 0.68
	if coat not in ["frog", "turtle"] and c.h >= 0.19 and c.h < 0.45 and c.s > 0.28:
		return -0.94
	if coat in WARM:
		if warm:
			return 0.36 if c.s > 0.24 else 0.12
		if white and coat in ["orangewhite","yellowlab","golden","shiba","goldfish","koi"]:
			return 0.11
		return -0.29 if c.s > 0.3 else -0.08
	if coat in ["black","blacklab"]:
		return 0.38 if dark else -0.29
	if coat in ["white","bichon","rabbit"]:
		return 0.35 if white else (0.08 if c.s < 0.18 and c.v > 0.48 else -0.22)
	if coat in MULTI:
		return 0.15 if dark or white or warm else -0.16
	if coat in ["blue","silvertabby","tabby","siamese","ragdoll","frenchie"]:
		return 0.06 if c.s < 0.30 or warm else -0.23
	return 0.0

static func _border_key(c: Color) -> int:
	return roundi(c.r*6.0)*49 + roundi(c.g*6.0)*7 + roundi(c.b*6.0)

static func _edge(a: Color, b: Color) -> float:
	return maxf(absf(a.a-b.a), (absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b))*0.3333)

# Minimum colour barrier to an image edge. A gradual change in sky/grass stays
# connected to the background, unlike a sharp edge around the subject.
static func _barriers(colors: PackedColorArray, w: int, h: int) -> PackedFloat32Array:
	var dist := PackedFloat32Array()
	dist.resize(colors.size())
	dist.fill(1.0)
	for i in colors.size():
		if i < w or i >= colors.size()-w or i % w == 0 or i % w == w-1 or colors[i].a < 0.5:
			dist[i] = 0.0
	for step in [1, -1, 1, -1]:
		var delta: int = step
		for n in range(w, (h-1)*w):
			var i := n if delta == 1 else colors.size()-1-n
			if dist[i] == 0.0:
				continue
			var j := i - delta
			var k := i - w * delta
			dist[i] = minf(dist[i], minf(maxf(dist[j], _edge(colors[i],colors[j])), maxf(dist[k], _edge(colors[i],colors[k]))))
	return dist

static func _component(mask: PackedByteArray, w: int, h: int, focus: Vector2) -> PackedInt32Array:
	var seen := mask.duplicate()
	var winner := PackedInt32Array()
	var best := 0.0
	for start in mask.size():
		if seen[start] == 0:
			continue
		var queue := PackedInt32Array([start])
		seen[start] = 0
		var pos := 0
		var distance := 2.0
		var mass := 0.0
		while pos < queue.size():
			var i := queue[pos]
			pos += 1
			var x := i % w
			@warning_ignore("integer_division")
			var y := i / w
			var d := Vector2((x+0.5)/w,(y+0.5)/h).distance_squared_to(focus)
			distance = minf(distance,d)
			mass += maxf(0.08,1.0-3.6*d)
			for offset in [-w, -1, 1, w]:
				var j: int = i + offset
				if j < 0 or j >= mask.size() or absi(j % w - x) > 1 or seen[j] == 0:
					continue
				seen[j] = 0
				queue.append(j)
		var score := mass/(1.0+80.0*distance)
		if score > best:
			best = score
			winner = queue
	return winner

static func analyze(source: Image, coat: String, focus := Vector2(-1,-1)) -> Dictionary:
	if source == null or source.is_empty() or source.get_width() < 24 or source.get_height() < 24:
		return {}
	var size := Vector2(source.get_size())
	var scale := LONG_EDGE/maxf(size.x, size.y)
	var w := roundi(size.x*scale)
	var h := roundi(size.y*scale)
	if mini(w,h) < 20:
		return {}
	var img := source.duplicate() as Image
	if img.is_compressed() and img.decompress() != OK:
		return {}
	img.resize(w,h,Image.INTERPOLATE_BILINEAR)
	var pixels := PackedColorArray()
	var rim := {}
	var core := {}
	var coverage := 0
	var manual := focus.x >= 0.0
	var center := focus if manual else Vector2(0.5,0.5)
	for y in h:
		for x in w:
			var c := img.get_pixel(x,y)
			pixels.append(c)
			if c.a < 0.5:
				continue
			coverage += 1
			var key := _border_key(c)
			if x < 2 or y < 2 or x >= w-2 or y >= h-2:
				rim[key] = int(rim.get(key,0))+1
			elif Vector2((x+0.5)/w,(y+0.5)/h).distance_to(center) < 0.29:
				core[key] = int(core.get(key,0))+1
	if core.is_empty():
		return {}
	var alpha := coverage < w*h*0.84 and rim.size() <= 2
	var barrier := _barriers(pixels,w,h)
	var mask := PackedByteArray()
	mask.resize(pixels.size())
	var peak := 0.0
	var inner := 0
	for i in pixels.size():
		var c := pixels[i]
		if c.a < 0.5:
			continue
		if alpha:
			mask[i] = 1
			continue
		var key := _border_key(c)
		var r := float(rim.get(key,0)) / (4.0*(w+h)-16.0)
		var m := float(core.get(key,0)) / (0.264*w*h)
		var novelty := clampf((m-r)/(m+r+0.018),-1.0,1.0)
		var uv := Vector2((i%w+0.5)/w,(floori(float(i)/w)+0.5)/h)
		var dist := uv.distance_to(center)
		var edge := minf(minf(uv.x,1.0-uv.x),minf(uv.y,1.0-uv.y))
		var score := minf(0.69,barrier[i]*4.25) + 0.43*novelty + _coat_weight(c,coat)
		score += (0.5 if manual else 0.25) * maxf(0.0,1.0-dist*3.0)
		score -= maxf(0.0,dist-0.28)*0.85 + maxf(0.0,0.08-edge)*3.0
		if score > 0.67:
			inner += 1
		peak = maxf(peak,barrier[i])
		mask[i] = int(score > 0.44)
	if not alpha and (peak < 0.065 or inner < w*h*0.026):
		return {}
	# Majority pass closes small gaps without filling empty corners of the bounding box.
	for pass_id in 2:
		var prev := mask.duplicate()
		for y in range(1,h-1):
			for x in range(1,w-1):
				var i := x + y*w
				var count := 0
				for j in range(i-w,i+w+1,w):
					count += prev[j-1]+prev[j]+prev[j+1]
				mask[i] = int(pixels[i].a >= 0.5 and count >= (4 if pass_id == 0 else 5))
	var part := _component(mask,w,h,center)
	if part.size() < w*h*0.055 or part.size() > w*h*0.84:
		return {}
	mask.fill(0)
	var low := Vector2i(w,h)
	var high := Vector2i.ZERO
	var nearest := 1.0
	for i in part:
		mask[i] = 1
		@warning_ignore("integer_division")
		var point := Vector2i(i%w,i/w)
		low = low.min(point)
		high = high.max(point)
		nearest = minf(nearest,(Vector2(point)+Vector2(0.5,0.5)).distance_to(center*Vector2(w,h))/mini(w,h))
	var box := Rect2i(low, high-low+Vector2i.ONE)
	if nearest > (0.08 if manual else 0.21) or mini(box.size.x,box.size.y) < 8:
		return {}
	var output := Image.create_empty(box.size.x+2,box.size.y+2,false,Image.FORMAT_RGBA8)
	output.fill(ZERO)
	for i in part:
		@warning_ignore("integer_division")
		var point := Vector2i(i%w,i/w)-low+Vector2i.ONE
		output.set_pixelv(point, PALETTE[_swatch(pixels[i])])
	# Rim on the preview only. Its colour must never leak into the fur map.
	var silhouette := output.duplicate() as Image
	for y in output.get_height():
		for x in output.get_width():
			if silhouette.get_pixel(x,y).a > 0.0:
				continue
			for delta in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var q: Vector2i = Vector2i(x,y)+delta
				if q.x >= 0 and q.y >= 0 and q.x < output.get_width() and q.y < output.get_height() and silhouette.get_pixelv(q).a > 0.0:
					output.set_pixel(x,y,Color("281f30"))
					break
	var pattern := _pattern(pixels, mask, w, box)
	if not valid(pattern):
		return {}
	var perimeter := 0
	for i in part:
		for n in [i+1,i-1,i+w,i-w]:
			if n < 0 or n >= mask.size() or mask[n] == 0:
				perimeter += 1
	var fill := float(part.size()) / box.get_area()
	var reliable := alpha or (fill > 0.40 and perimeter*perimeter < part.size()*82 and part.size() < w*h*0.56 and (box.size.x < w-2 or box.size.y < h-2))
	return {"pattern": pattern, "image": output, "box": box, "mask": mask, "grid": Vector2i(w,h), "reliable": reliable}

static func tone(analysis: Dictionary) -> String:
	var portrait: Image = analysis.get("image")
	if portrait == null or not analysis.get("reliable",false):
		return ""
	var bright: Array[float] = []
	for y in portrait.get_height():
		for x in portrait.get_width():
			var c := portrait.get_pixel(x,y)
			if c.a > 0.5 and c.h >= 0.03 and c.h <= 0.14 and c.s > 0.22:
				bright.append(c.v)
	if bright.size() < 24:
		return ""
	bright.sort()
	var median := bright[bright.size() >> 1]
	return "deep" if median < 0.56 else ("light" if median > 0.91 else "")

static func _pattern(colors: PackedColorArray, mask: PackedByteArray, w: int, box: Rect2i) -> String:
	var sums := PackedColorArray()
	var count := PackedInt32Array()
	sums.resize(COLS*ROWS)
	sums.fill(ZERO)
	count.resize(sums.size())
	for y in box.size.y:
		for x in box.size.x:
			var i := (y+box.position.y)*w + x + box.position.x
			if mask[i] == 0:
				continue
			@warning_ignore("integer_division")
			var index := (y*ROWS/box.size.y)*COLS + x*COLS/box.size.x
			sums[index] += colors[i]
			count[index] += 1
	var result := ""
	for i in count.size():
		result += "." if not count[i] else SYMBOLS[_swatch(sums[i]/float(count[i]))]
	return result
# Two eye taps define a face coordinate system independent of tilt, image size
# or which eye was selected first. Never infer symmetry from a profile.
static func face_pattern(source: Image, first: Vector2, second: Vector2) -> String:
	if source == null or source.is_empty():
		return ""
	var size := Vector2(source.get_size())
	var a := (first if first.x < second.x else second) * size
	var b := (second if first.x < second.x else first) * size
	var across := b-a
	var down := Vector2(-across.y,across.x)
	if across.x < maxf(6.0, 0.035*minf(size.x,size.y)) or absf(across.y) > across.x or across.length() > 0.77*size.x:
		return ""
	var center := (a+b)*0.5
	var code := ""
	for y in FACE_ROWS:
		for x in FACE_COLS:
			var u := (x+0.5)*2.0/FACE_COLS - 1.0
			var v := (y+0.5)*1.5/FACE_ROWS - 0.9
			var sample := ZERO
			var count := 0
			# Ignore the background outside the face, eye highlights, nose and mouth.
			if Vector2(u,v+0.12).length() < 0.90 and Vector2(absf(u)-0.5,v).length() > 0.17 and (v < 0.18 or absf(u) > 0.2):
				for dx in [-0.05,0.0,0.05]:
					for dy in [-0.05,0.0,0.05]:
						var pos := center + across*(u+float(dx)) + down*(v+float(dy))
						if pos.x < 0.0 or pos.y < 0.0 or pos.x >= size.x or pos.y >= size.y:
							continue
						var c := source.get_pixelv(Vector2i(pos))
						if c.a > 0.6:
							sample += c
							count += 1
			code += "." if count < 5 else SYMBOLS[_swatch(sample/float(count))]
	return code if valid(code,true) else ""

# Only the fixed-size, quantised swatches go into the save. No paths, arbitrary
# colours, coordinates or additional photo files are accepted by the renderer.
static func atlas(body: String, face: String) -> ImageTexture:
	var image := Image.create_empty(COLS,ROWS+FACE_ROWS,false,Image.FORMAT_RGBA8)
	image.fill(ZERO)
	for y in ROWS+FACE_ROWS:
		var code := body if y < ROWS else face
		if code.is_empty():
			continue
		var width := COLS if y < ROWS else FACE_COLS
		for x in width:
			var i := (y if y < ROWS else y-ROWS)*width+x
			image.set_pixel(x,y,PALETTE[SYMBOLS.find(code[i])])
	return ImageTexture.create_from_image(image)
