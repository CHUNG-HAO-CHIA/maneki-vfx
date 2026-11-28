extends RefCounted

const Reader := preload("clip_reader.gd")
const ExtractStyle := preload("extract_style.gd")
const Picture := preload("picture_reader.gd")
const Draft := preload("style_draft.gd")
const Passes := preload("../runtime/passes.gd")
const Stage := preload("stage.gd")

const GAP := 4
const LABEL_H := 30
const HEADER_H := 22
const GUTTER := 84
const LINE_H := 16
const SWATCH := 26
const STILL_TILE := Vector2i(480, 360)
const ROI_PAD := 0.75
const FPS := 60.0
const LEAD := 3
const PAD_BOX := 0.2
const FX_DIFF := 10
const REF_DIFF := 24
const MIN_PIXELS := 6
const BUSY_SHARE := 0.85
const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "webp", "bmp", "tga", "exr", "hdr", "svg", "ktx"]

var _render: Node
var _player: Node
var _spec: Dictionary
var _stage = null


func run(render: Node, player: Node, spec: Dictionary, report: Dictionary) -> void:
	_render = render
	_player = player
	_spec = spec
	var args: Dictionary = render._args
	var ref_path: String = str(args["reference"])
	var info := {"file": ref_path}
	report["reference"] = info
	if not FileAccess.file_exists(Reader.os_path(ref_path)):
		render._errors.append("--reference: no such file: %s" % ref_path)
		return
	var ext := ref_path.get_extension().to_lower()
	var clip_report := {}
	var still: Image = null
	var ref_opts := {}
	for k in ["crop", "hit", "shot", "start", "duration"]:
		if args.has("reference-" + k):
			ref_opts[k] = args["reference-" + k]
	if ext == "json":
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(Reader.os_path(ref_path)))
		if not (parsed is Dictionary) or parsed.get("format", "") != Reader.FORMAT:
			render._errors.append("--reference %s is not a clip report from read_clip.gd (format %s)" % [ref_path, Reader.FORMAT])
			return
		clip_report = Reader.normalize(parsed)
		if not clip_report.get("ok", false):
			render._errors.append("--reference %s: that clip report says the clip could not be read: %s" % [ref_path, "; ".join(clip_report.get("errors", []))])
			return
		info["kind"] = "clip"
		info["clip"] = clip_report.get("clip", "")
		if clip_report.get("crop") is Array:
			var c: Array = clip_report["crop"]
			ref_opts["crop"] = "%d,%d,%d,%d" % [c[0], c[1], c[2], c[3]]
		if float(clip_report.get("start", 0.0)) > 0.0:
			ref_opts["start"] = clip_report["start"]
	elif ext in IMAGE_EXTENSIONS:
		info["kind"] = "still"
		still = Image.new()
		if still.load(Reader.os_path(ref_path)) != OK:
			render._errors.append("--reference: could not read the image %s" % ref_path)
			return
		if still.is_compressed():
			still.decompress()
		still.convert(Image.FORMAT_RGBA8)
		var crop := Reader.parse_crop(str(ref_opts.get("crop", "")))
		if not crop.is_empty():
			var r: Rect2i = crop["rect"].intersection(Rect2i(Vector2i.ZERO, still.get_size()))
			if r.size.x < 8 or r.size.y < 8:
				render._errors.append("--reference-crop %s is outside the %dx%d image" % [ref_opts["crop"], still.get_width(), still.get_height()])
				return
			info["crop"] = [r.position.x, r.position.y, r.size.x, r.size.y]
	else:
		info["kind"] = "clip"
		info["clip"] = ref_path
		clip_report = Reader.normalize(Reader.read(ref_path, ref_opts))
		if not clip_report.ok:
			for e in clip_report.errors:
				render._errors.append("--reference: " + str(e))
			info["clip_report"] = clip_report
			return
	if info["kind"] == "clip":
		info["clip_report"] = clip_report
		for w in clip_report.get("warnings", []):
			render._warnings.append("reference: " + str(w))
		await _clip_sheet(clip_report, ref_opts, info, report)
	else:
		await _still_sheet(still, info, report)


func _stage_up(size: Vector2i, bg: Color) -> SubViewport:
	var pv: Dictionary = _player.core.spec.get("preview", {})
	pv["background"] = "#" + bg.to_html(false)
	_player.core.spec["preview"] = pv
	var vp := SubViewport.new()
	vp.size = size
	vp.own_world_3d = true
	vp.transparent_bg = false
	if _spec["space"] == "3d":
		vp.msaa_3d = Viewport.MSAA_4X
	else:
		vp.msaa_2d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_render.add_child(vp)
	_stage = Stage.new()
	_stage.build(vp, _player)
	_render._watch(vp)
	var view := TextureRect.new()
	view.texture = vp.get_texture()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_render.add_child(view)
	var total: float = _player.duration()
	for i in 6:
		_player.seek(total * float(i) / 6.0)
		await _render._frames(2)
	return vp


func _has_model() -> bool:
	return _stage != null and _stage.has_method("has_model") and _stage.has_model()


func _frame_at(t: float, still: bool) -> Image:
	if still:
		_player.drive_camera = false
		_player.core._release_camera()
	_player.seek(t)
	await _render._frames(2)
	var img: Image = _render._grab()
	if still:
		_player.drive_camera = true
	return img


func _measure(vp: SubViewport) -> Dictionary:
	var empty: Image = await _render._background(vp, _player)
	var size := Reader.read_size(vp.size.x, vp.size.y)
	var total: float = _player.duration()
	var count := int(ceil(total * FPS)) + 1
	var frames := PackedByteArray()
	var empty_gray := _gray(empty, size)
	for i in LEAD:
		frames.append_array(empty_gray)
	for k in count:
		var t: float = minf(float(k) / FPS, total)
		var img: Image = await _frame_at(t, true)
		var gray := _gray(img, size)
		if _has_model():
			var parent := _player.get_parent()
			parent.remove_child(_player)
			await _render._frames(2)
			var bare := _gray(_render._grab(), size)
			parent.add_child(_player)
			gray = _isolate(gray, bare, empty_gray)
		frames.append_array(gray)
	for i in LEAD:
		frames.append_array(empty_gray)
	var skip: Array = []
	for k in count:
		if _render._flash_on(_spec, minf(float(k) / FPS, total)):
			skip.append(LEAD + k)
	var r := Reader.analyze(frames, count + 2 * LEAD, size.x, size.y, FPS, {"skip": skip})
	return {"report": r, "w": size.x, "h": size.y, "scale": float(vp.size.x) / float(size.x), "empty": empty, "count": count, "frames": frames, "empty_gray": empty_gray}


static func measured_box(m: Dictionary, k: int) -> Rect2:
	var w: int = m["w"]
	var h: int = m["h"]
	var fsize := w * h
	var frames: PackedByteArray = m["frames"]
	var at := (LEAD + clampi(k, 0, int(m["count"]) - 1)) * fsize
	return diff_box(frames.slice(at, at + fsize), m["empty_gray"], w, h, FX_DIFF)["box"]


static func diff_box(a: PackedByteArray, b: PackedByteArray, w: int, h: int, threshold: int) -> Dictionary:
	var xs := PackedInt32Array()
	var ys := PackedInt32Array()
	var n := mini(mini(a.size(), b.size()), w * h)
	for p in n:
		if absi(a[p] - b[p]) > threshold:
			xs.append(p % w)
			ys.append(p / w)
	var share := float(xs.size()) / float(maxi(n, 1))
	if xs.size() < MIN_PIXELS or share > BUSY_SHARE:
		return {"box": Rect2(), "share": share, "found": false}
	xs.sort()
	ys.sort()
	var lo := int(xs.size() * 0.005)
	var hi := maxi(lo, int(ceil(xs.size() * 0.995)) - 1)
	var x0 := float(xs[lo])
	var y0 := float(ys[lo])
	return {"box": Rect2(x0, y0, float(xs[hi]) + 1.0 - x0, float(ys[hi]) + 1.0 - y0), "share": share, "found": true}


static func reference_union(images: Array, picks: Array, background: Image, ref: Dictionary) -> Rect2:
	var size := Reader.read_size(background.get_width(), background.get_height())
	var bg := _gray(background, size)
	var sx := float(background.get_width()) / float(size.x)
	var sy := float(background.get_height()) / float(size.y)
	var win = ref.get("window")
	var boxes: Array = []
	for k in mini(picks.size(), images.size()):
		var i: int = picks[k]
		if _beat(ref, i):
			continue
		if win is Dictionary and (i < int(win["first"]) or i > int(win["last"])):
			continue
		var b: Rect2 = diff_box(_gray(images[k], size), bg, size.x, size.y, REF_DIFF)["box"]
		if b.has_area():
			boxes.append(Rect2(b.position.x * sx, b.position.y * sy, b.size.x * sx, b.size.y * sy))
	return union_boxes(boxes)


static func union_boxes(boxes: Array) -> Rect2:
	var out := Rect2()
	var any := false
	for b in boxes:
		if not (b is Rect2) or not b.has_area():
			continue
		out = b if not any else out.merge(b)
		any = true
	return out


static func _isolate(img: PackedByteArray, bare: PackedByteArray, empty: PackedByteArray) -> PackedByteArray:
	var out := empty.duplicate()
	for p in img.size():
		if absi(img[p] - bare[p]) > 6:
			out[p] = img[p]
	return out


static func _gray(img: Image, size: Vector2i) -> PackedByteArray:
	var g: Image = img.duplicate()
	g.convert(Image.FORMAT_RGB8)
	g.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	var data := g.get_data()
	var out := PackedByteArray()
	out.resize(size.x * size.y)
	for p in size.x * size.y:
		out[p] = int(0.299 * data[p * 3] + 0.587 * data[p * 3 + 1] + 0.114 * data[p * 3 + 2])
	return out


static func effect_hit(spec: Dictionary) -> Dictionary:
	var first := INF
	var from := ""
	for l in spec.get("layers", []):
		if l["type"] == "screen_flash" and l.get("mode") != "dim" and l.get("enabled", true) and float(l.get("start", 0.0)) < first:
			first = float(l.get("start", 0.0))
			from = "first screen_flash (%s)" % l.get("mode", "flash")
	for kind in ["hit_stop", "shake"]:
		if first != INF:
			break
		for e in spec.get("events", []):
			if e["type"] == kind and float(e["at"]) < first:
				first = float(e["at"])
				from = "first %s" % kind
	if first == INF:
		return {}
	return {"time": play_time(spec, first), "from": from}


static func play_time(spec: Dictionary, t_eff: float) -> float:
	var t := t_eff
	for e in spec.get("events", []):
		if e["type"] == "hit_stop" and float(e["at"]) < t_eff:
			t += float(e.get("duration", 0.0))
	return t


static func choose_frames(first: int, last: int, zero: int, count: int, mode: String, shot_a: int, shot_b: int) -> Array:
	var out: Array = []
	count = maxi(count, 1)
	if mode == "consecutive":
		var begin := clampi(zero - 2, shot_a, maxi(shot_a, shot_b - count + 1))
		for i in range(begin, mini(begin + count, shot_b + 1)):
			out.append(i)
		return out
	zero = clampi(zero, first, last)
	if last - first + 1 <= count:
		for i in range(first, last + 1):
			out.append(i)
		var lo := first - 1
		var hi := last + 1
		while out.size() < count and (lo >= shot_a or hi <= shot_b):
			if hi <= shot_b:
				out.append(hi)
				hi += 1
			if out.size() < count and lo >= shot_a:
				out.push_front(lo)
				lo -= 1
		return out
	var before := zero - first
	var after := last - zero
	var kb := 0
	if before > 0:
		kb = clampi(int(round(float(count - 1) * float(before) / float(last - first))), 1, mini(before, count - 1))
	if after > 0 and count - 1 - kb < 1:
		kb = count - 2
	kb = mini(kb, before)
	var ka := mini(count - 1 - kb, after)
	for j in kb:
		out.append(first + int(round(float(j) * float(before) / float(kb))))
	out.append(zero)
	for j in range(1, ka + 1):
		out.append(zero + int(round(float(j) * float(after) / float(ka))))
	var unique: Array = []
	for i in out:
		if unique.is_empty() or int(i) > int(unique[-1]):
			unique.append(int(i))
	return unique


static func fit_box(box: Rect2, aspect: float, pad: float = PAD_BOX) -> Rect2:
	var b := box.grow_individual(box.size.x * pad, box.size.y * pad, box.size.x * pad, box.size.y * pad)
	var c := b.get_center()
	var w := b.size.x
	var h := b.size.y
	if w / maxf(h, 0.001) < aspect:
		w = h * aspect
	else:
		h = w / aspect
	return Rect2(c.x - w / 2.0, c.y - h / 2.0, w, h)


static func crop_to(img: Image, box: Rect2, size: Vector2i, bg: Color, nearest: bool = false) -> Image:
	var src: Image = img.duplicate()
	src.convert(Image.FORMAT_RGB8)
	var b := Rect2i(int(floor(box.position.x)), int(floor(box.position.y)), maxi(1, int(round(box.size.x))), maxi(1, int(round(box.size.y))))
	var canvas := Image.create(b.size.x, b.size.y, false, Image.FORMAT_RGB8)
	canvas.fill(bg)
	var inside := b.intersection(Rect2i(Vector2i.ZERO, src.get_size()))
	if inside.has_area():
		canvas.blit_rect(src, inside, inside.position - b.position)
	canvas.resize(size.x, size.y, Image.INTERPOLATE_NEAREST if nearest and size.x >= b.size.x else Image.INTERPOLATE_LANCZOS)
	return canvas


static func border_color(img: Image) -> Color:
	var w := img.get_width()
	var h := img.get_height()
	var bw := maxi(1, int(w * 0.05))
	var bh := maxi(1, int(h * 0.05))
	var rs: Array = []
	var gs: Array = []
	var bs: Array = []
	var step := maxi(1, (w + h) / 400)
	for y in range(0, h, step):
		for x in range(0, w, step):
			if x < bw or x >= w - bw or y < bh or y >= h - bh:
				var c := img.get_pixel(x, y)
				rs.append(c.r)
				gs.append(c.g)
				bs.append(c.b)
	return Color(Reader._median(rs), Reader._median(gs), Reader._median(bs))


static func median_color(img: Image) -> Color:
	var rs: Array = []
	var gs: Array = []
	var bs: Array = []
	var step := maxi(1, (img.get_width() + img.get_height()) / 300)
	for y in range(0, img.get_height(), step):
		for x in range(0, img.get_width(), step):
			var c := img.get_pixel(x, y)
			rs.append(c.r)
			gs.append(c.g)
			bs.append(c.b)
	return Color(Reader._median(rs), Reader._median(gs), Reader._median(bs))


static func still_box(img: Image, bg: Color) -> Dictionary:
	var xs: Array = []
	var ys: Array = []
	var n := 0
	var step := maxi(1, (img.get_width() + img.get_height()) / 500)
	for y in range(0, img.get_height(), step):
		for x in range(0, img.get_width(), step):
			n += 1
			var c := img.get_pixel(x, y)
			if absf(c.r - bg.r) + absf(c.g - bg.g) + absf(c.b - bg.b) > 0.25:
				xs.append(x)
				ys.append(y)
	var share := float(xs.size()) / float(maxi(n, 1))
	if xs.size() < 4 or share > 0.85:
		return {"box": Rect2(Vector2.ZERO, Vector2(img.get_size())), "share": share, "busy": xs.size() >= 4}
	xs.sort()
	ys.sort()
	var lo := int(xs.size() * 0.02)
	var hi := int(xs.size() * 0.98) - 1
	var x0: float = xs[lo]
	var x1: float = xs[maxi(hi, lo)] + step
	var y0: float = ys[lo]
	var y1: float = ys[maxi(hi, lo)] + step
	return {"box": Rect2(x0, y0, x1 - x0, y1 - y0), "share": share, "busy": false}


static func wrap_text(text: String, width: int) -> Array:
	var out: Array = []
	var line := ""
	for word in text.split(" "):
		if line != "" and line.length() + 1 + word.length() > width:
			out.append(line)
			line = "    " + word
		else:
			line = word if line == "" else line + " " + word
	if line != "":
		out.append(line)
	return out


static func _box_arr(b: Rect2) -> Array:
	return [int(round(b.position.x)), int(round(b.position.y)), int(round(b.size.x)), int(round(b.size.y))]


static func _beat(ref: Dictionary, i: int) -> bool:
	for k in ["flashes", "inverted"]:
		for f in ref.get(k, []):
			if int(f) == i:
				return true
	return false


static func unpremultiply(black: Image, white: Image) -> Image:
	var b: Image = black.duplicate()
	var w: Image = white.duplicate()
	b.convert(Image.FORMAT_RGBA8)
	w.convert(Image.FORMAT_RGBA8)
	var n := b.get_width() * b.get_height()
	var bd := b.get_data()
	var wd := w.get_data()
	var out := PackedByteArray()
	out.resize(n * 4)
	var lin := PackedFloat32Array()
	lin.resize(256)
	for v in 256:
		var c := float(v) / 255.0
		lin[v] = c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)
	for i in n:
		var o := i * 4
		var lb := Vector3(lin[bd[o]], lin[bd[o + 1]], lin[bd[o + 2]])
		var lw := Vector3(lin[wd[o]], lin[wd[o + 1]], lin[wd[o + 2]])
		var a := clampf(1.0 - ((lw.x - lb.x) + (lw.y - lb.y) + (lw.z - lb.z)) / 3.0, 0.0, 1.0)
		var rgb := Vector3(bd[o], bd[o + 1], bd[o + 2])
		if a < 0.9 and lw.x > 0.97 and lw.y > 0.97 and lw.z > 0.97:
			a = maxf(lb.x, maxf(lb.y, lb.z))
			if a > 0.0:
				var k := 1.0 / a
				rgb = Vector3(_srgb(lb.x * k), _srgb(lb.y * k), _srgb(lb.z * k)) * 255.0
		elif a > 0.004 and a < 0.9:
			rgb = Vector3(_srgb(lb.x / a), _srgb(lb.y / a), _srgb(lb.z / a)) * 255.0
		out[o] = clampi(int(round(rgb.x)), 0, 255)
		out[o + 1] = clampi(int(round(rgb.y)), 0, 255)
		out[o + 2] = clampi(int(round(rgb.z)), 0, 255)
		out[o + 3] = clampi(int(round(a * 255.0)), 0, 255)
	return Image.create_from_data(b.get_width(), b.get_height(), false, Image.FORMAT_RGBA8, out)


static func _srgb(c: float) -> float:
	var x := clampf(c, 0.0, 1.0)
	return x * 12.92 if x <= 0.0031308 else 1.055 * pow(x, 1.0 / 2.4) - 0.055


static func auto_roi(reading: Dictionary, size: Vector2i) -> Rect2:
	var pal: Dictionary = reading.get("palette", {})
	for e in pal.get("accents", []):
		var b = e.get("box")
		if b is Array and b.size() == 4 and float(b[2]) >= 2.0 and float(b[3]) >= 2.0:
			var box := Rect2(float(b[0]), float(b[1]), float(b[2]), float(b[3]))
			var grow := maxf(box.size.x, box.size.y) * ROI_PAD
			return box.grow(grow).intersection(Rect2(Vector2.ZERO, Vector2(size)))
	return Rect2()


static func same_scale(ref_box: Rect2, ref_per_game: float, fx_box: Rect2, aspect: float) -> Dictionary:
	var need := ref_box.size / maxf(ref_per_game, 0.0001)
	var w := need.x
	var h := need.y
	if w / maxf(h, 0.001) < aspect:
		w = h * aspect
	else:
		h = w / aspect
	var game := Vector2(w, h)
	var rc := ref_box.get_center()
	var fc := fx_box.get_center() if fx_box.has_area() else Vector2.ZERO
	var fx_size := fx_box.size * (1.0 + 2.0 * PAD_BOX) if fx_box.has_area() else Vector2.ZERO
	return {
		"game": game,
		"reference": Rect2(rc - game * ref_per_game * 0.5, game * ref_per_game),
		"effect": Rect2(fc - game * 0.5, game),
		"effect_overflows": fx_size.x > game.x * 1.02 or fx_size.y > game.y * 1.02,
		"effect_in_reference": Rect2(rc - fx_box.size * ref_per_game * 0.5, fx_box.size * ref_per_game),
	}


static func stitch(images: Array) -> Image:
	return ExtractStyle.stitch(images)


static func _region(img: Image, box: Rect2) -> Image:
	var r := Rect2i(box).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if r.size.x < 2 or r.size.y < 2:
		return null
	return img.get_region(r)


static func _bg_colors(reading: Dictionary, min_share: float = 0.01) -> Array:
	var out: Array = []
	for e in reading.get("palette", {}).get("clusters", []):
		if float(e["share"]) >= min_share:
			out.append(Color(e["color"]))
	return out


static func swatches(reading: Dictionary, as_effect: bool) -> Array:
	var out: Array = []
	var pal: Dictionary = reading.get("palette", {})
	if as_effect:
		for e in pal.get("clusters", []).slice(0, 5):
			out.append([e["color"], e.get("name", "")])
		return out
	for e in pal.get("accents", []).slice(0, 4):
		out.append([e["color"], e.get("name", "")])
	if not pal.get("background", []).is_empty():
		out.append([pal["background"][0]["color"], "ground"])
	return out


static func comparison_lines(ref: Dictionary, fx: Dictionary, style: Dictionary, scale_note: String) -> Array:
	var lines: Array = []
	var rg: Dictionary = ref.get("pixel_grid", {})
	var fg: Dictionary = fx.get("pixel_grid", {})
	var block := 0.0
	for p in style.get("_passes", []):
		if p.get("pass", "") == "pixelate":
			block = float(p.get("size", 0.0))
	var r_text := ("1 art pixel = 1/%d of the frame's width" % int(round(float(rg["art_width"])))) if rg.get("found", false) else "no pixel grid"
	var f_text := ("measured 1/%d of the frame's width" % int(round(float(fg["art_width"])))) if fg.get("found", false) else "no grid measured"
	if block > 0.0:
		f_text += ", the style's pixelate %s game pixels" % Picture._num(block)
	lines.append("pixel grid: reference %s; effect %s" % [r_text, f_text])
	var ro: Dictionary = ref.get("outline", {})
	var fo: Dictionary = fx.get("outline", {})
	var ro_text := ("%s, %s %s wide, round %d%% of the shapes" % [ro["color"], Picture._num(ro["width"]), ro["unit"], int(round(float(ro["share_of_shapes"]) * 100.0))]) if ro.get("found", false) else "none"
	var fo_text := ("%s round %d%% of the shapes" % [fo["color"], int(round(float(fo["share_of_shapes"]) * 100.0))]) if fo.get("found", false) else "none found"
	lines.append("outline: reference %s; effect %s" % [ro_text, fo_text])
	var re: Dictionary = ref.get("edges", {})
	var fe: Dictionary = fx.get("edges", {})
	if re.get("measured", false) and fe.get("measured", false):
		lines.append("edge_hardness (one measure, edges at a 640-pixel-wide frame%s): reference %s, effect %s" % [scale_note, Picture._num(re["hardness"]), Picture._num(fe["hardness"])])
	else:
		lines.append("edge_hardness: not compared (%s has too few edges to measure)" % ("the reference" if not re.get("measured", false) else "the effect"))
	var rgw: Dictionary = ref.get("glow", {})
	var fgw: Dictionary = fx.get("glow", {})
	lines.append("glow: reference %s; effect %s" % [
		("halos round %d of %d small bright shapes" % [int(rgw["with_halo"]), int(rgw["shapes"])]) if rgw.get("found", false) else "none",
		("halos round %d of %d small bright shapes" % [int(fgw["with_halo"]), int(fgw["shapes"])]) if fgw.get("found", false) else "none found",
	])
	var rc: Dictionary = ref.get("colors", {})
	var fc: Dictionary = fx.get("colors", {})
	lines.append("colors: reference %s; effect %d main colors" % [
		("about %d to a small shape" % int(rc["per_shape"])) if int(rc.get("per_shape", 0)) > 0 else "%d main colors" % int(rc.get("main", 0)),
		int(fc.get("main", 0)),
	])
	return lines


func _clip_sheet(ref: Dictionary, ref_opts: Dictionary, info: Dictionary, report: Dictionary) -> void:
	var args: Dictionary = _render._args
	var tile: Vector2i = _render.parse_size(args.get("tile", ""), Vector2i(256, 192))
	var count: int = clampi(int(args.get("cols", "8")), 2, 16)
	var mode: String = str(args.get("reference-frames", "spread"))
	if mode != "spread" and mode != "consecutive":
		_render._errors.append("--reference-frames must be spread or consecutive (got %s)" % mode)
		return
	var clip: String = info["clip"]
	var fps: float = ref["fps"]
	var win: Dictionary = ref["window"]
	var zero: int = int(Reader.zero_frame(ref))
	var shot: Array = ref["shot_frames"]
	var picks := choose_frames(int(win["first"]), int(win["last"]), zero, count, mode, int(shot[0]), int(shot[1]))
	var wanted: Array = picks.duplicate()
	wanted.append(int(shot[0]))
	var images := Reader.extract_frames(clip, wanted, ref_opts, 1280)
	if images.size() != wanted.size():
		_render._errors.append("--reference: ffmpeg could not extract the reference's frames %s from %s" % [str(wanted), clip])
		return
	var first_frame: Image = images.pop_back()
	var bg := median_color(first_frame)
	info["background"] = "#" + bg.to_html(false)
	info["background_from"] = "the median color of the shot's first frame (%d)" % int(shot[0])

	var fsize := Vector2(first_frame.get_size())
	var src_size := Vector2(ref["size"][0], ref["size"][1])
	var offset := Vector2.ZERO
	if ref.get("crop") is Array:
		offset = Vector2(ref["crop"][0], ref["crop"][1])
		src_size = Vector2(ref["crop"][2], ref["crop"][3])
	var aspect := float(tile.x) / float(tile.y)
	var ref_box := Rect2(Vector2.ZERO, fsize)
	if ref.get("effect_box") is Array:
		var eb: Array = ref["effect_box"]
		var k := fsize.x / src_size.x
		ref_box = Rect2((Vector2(eb[0], eb[1]) - offset) * k, Vector2(eb[2], eb[3]) * k)
	var ref_union := reference_union(images, picks, first_frame, ref)
	info["reference_crop_from"] = "the reader's box at the effect's largest frame"
	if ref_union.has_area():
		ref_box = ref_union
		info["reference_crop_from"] = "where its effect goes over the tiles shown"
	var ref_crop := fit_box(ref_box, aspect)
	info["reference_box"] = _box_arr(Rect2(ref_crop.position / (fsize.x / src_size.x) + offset, ref_crop.size / (fsize.x / src_size.x)))

	var vp: SubViewport = await _stage_up(tile * 3, bg)
	var m := await _measure(vp)
	var fx: Dictionary = m["report"]
	var hit := effect_hit(_spec)
	var fx_zero_t := 0.0
	var aligned := "hit"
	if not hit.is_empty() and ref.get("hit") is Dictionary:
		fx_zero_t = float(hit["time"])
		info["effect_hit"] = hit
	else:
		aligned = "first visible frame"
		if fx.get("window") is Dictionary:
			fx_zero_t = maxf(0.0, float(int(fx["window"]["first"]) - LEAD) / FPS)
		if hit.is_empty():
			_render._warnings.append("the effect has no event or full-screen flash to mark its hit: both rows count from where each effect first shows")
		else:
			_render._warnings.append("the reference's hit is unsolved (no flash; pass --reference-hit <seconds>): both rows count from where each effect first shows")
	info["aligned_on"] = aligned
	info["effect_zero_s"] = snappedf(fx_zero_t, 0.001)
	var total: float = _player.duration()
	var tile_ms: Array = []
	var tile_t: Array = []
	var fx_boxes: Array = []
	for k in picks.size():
		var i: int = picks[k]
		var ms := Reader.ms(ref, i) if aligned == "hit" else int(round(float(i - int(win["first"])) * 1000.0 / fps))
		var t := fx_zero_t + float(ms) / 1000.0
		tile_ms.append(ms)
		tile_t.append(t)
		if t < 0.0 or t > total:
			continue
		for f in [int(floor(t * FPS)), int(ceil(t * FPS))]:
			if _render._flash_on(_spec, minf(float(f) / FPS, total)):
				continue
			var b := measured_box(m, f)
			if b.has_area():
				fx_boxes.append(Rect2(b.position * m["scale"], b.size * m["scale"]))
	var fx_box := union_boxes(fx_boxes)
	info["effect_crop_from"] = "where it goes over the tiles shown"
	if not fx_box.has_area():
		fx_box = Rect2(Vector2.ZERO, Vector2(vp.size))
		if fx.get("effect_box_read") is Array:
			var eb: Array = fx["effect_box_read"]
			fx_box = Rect2(Vector2(eb[0], eb[1]) * m["scale"], Vector2(eb[2], eb[3]) * m["scale"])
			info["effect_crop_from"] = "the reader's box at its largest frame (no tile shows it)"
		else:
			info["effect_crop_from"] = "the whole frame"
			_render._warnings.append("the effect's own frames show nothing the reader can find: its tiles are not cropped")
	var fx_crop := fit_box(fx_box, aspect)
	info["effect_box"] = _box_arr(fx_crop)

	var ref_tiles: Array = []
	var ref_labels: Array = []
	var fx_tiles: Array = []
	var fx_labels: Array = []
	var tiles_info: Array = []
	var ref_for_palette: Array = []
	var fx_for_palette: Array = []
	var empty_tile := crop_to(m["empty"], fx_crop, tile, bg)
	for k in picks.size():
		var i: int = picks[k]
		var ms: int = tile_ms[k]
		var ref_img := crop_to(images[k], ref_crop, tile, bg)
		ref_tiles.append(ref_img)
		var marks: Array = []
		if i == zero and aligned == "hit":
			marks.append("HIT")
		if _beat(ref, i) and not ref.get("inverted", []).has(i):
			marks.append("flash")
		if ref.get("inverted", []).has(i):
			marks.append("inverted")
		if i < int(win["first"]) or i > int(win["last"]):
			marks.append("no effect")
		ref_labels.append(["%+d ms" % ms, "frame %d%s" % [i, ("  " + " ".join(marks)) if not marks.is_empty() else ""]])
		if not _beat(ref, i) and i >= int(win["first"]) and i <= int(win["last"]):
			var native := _region(images[k], ref_crop)
			if native != null:
				ref_for_palette.append(native)
		var t: float = tile_t[k]
		var shown := t >= 0.0 and t <= total
		var fx_img: Image
		var fx_marks: Array = []
		if shown:
			fx_img = crop_to(await _frame_at(t, false), fx_crop, tile, bg)
			if _render._flash_on(_spec, t):
				fx_marks.append("flash")
			elif fx_for_palette.size() < 6:
				fx_for_palette.append(t)
			if not hit.is_empty() and absf(t - float(hit["time"])) < 0.5 / FPS and aligned == "hit":
				fx_marks.append("HIT")
		else:
			fx_img = empty_tile
			fx_marks.append("before it starts" if t < 0.0 else "after it ends")
		fx_tiles.append(fx_img)
		fx_labels.append(["%+d ms" % ms, ("%.3f s" % t) + (("  " + " ".join(fx_marks)) if not fx_marks.is_empty() else "")])
		tiles_info.append({"ms": ms, "reference_frame": i, "effect_time": snappedf(t, 0.0001), "effect_shown": shown})
	info["tiles"] = tiles_info
	info["frames"] = mode

	var ref_read := {}
	if not ref_for_palette.is_empty():
		ref_read = Picture.read(stitch(ref_for_palette), {"frame_size": first_frame.get_size(), "background_colors": _bg_colors(Picture.read(first_frame))})
	var fx_read := await _effect_reading(fx_for_palette, fx_crop, vp)
	info["palette"] = {"reference": _brief(ref_read), "effect": _brief(fx_read)}
	var fx_summary := _effect_timing(fx, fx_zero_t, hit, aligned)
	info["effect_timing"] = fx_summary

	var lines: Array = []
	lines.append(["REFERENCE  %s" % clip.get_file(), true])
	for l in Reader.summary_lines(ref):
		lines.append([l, false])
	if aligned == "hit":
		lines.append(["on screen from %+d to %+d ms" % [Reader.ms(ref, int(win["first"])), Reader.ms(ref, int(win["last"]) + 1)], false])
	for w in ref.get("warnings", []):
		lines.append(["! " + str(w), false])
	lines.append(["EFFECT  %s  (measured by the same reader at 60 fps, camera shake off; style %s, declared frame_step %s)" % [
		_spec.get("name", ""), str(_render._args.get("style", _spec.get("style", "none"))),
		Reader._num(float(_player.core.style.get("frame_step", 0.0))),
	], true])
	for l in fx_summary["lines"]:
		lines.append([l, false])
	_compare_block(lines, ref_read, fx_read, "; the effect is framed by its preview.extent, the reference by its clip", "the reference's frames inside its effect window, against the shot's first frame", "the effect's own frames drawn over black and over white")
	var header := "%s vs %s  ·  %s  ·  row 1 the reference's own frames, row 2 the effect at the same ms from its %s  ·  each row cropped to where its own effect goes in its tiles" % [
		_spec.get("name", ""), clip.get_file(), _spec["space"],
		"hit" if aligned == "hit" else "first visible frame",
	]
	var rows := [
		{"title": "reference", "tiles": ref_tiles, "labels": ref_labels},
		{"title": "effect", "tiles": fx_tiles, "labels": fx_labels},
	]
	var sheet: Image = await _compose(rows, tile, header, [["reference accents", swatches(ref_read, false)], ["effect colors", swatches(fx_read, true)]], lines, true)
	_write(sheet, report)


func _effect_reading(times: Array, box: Rect2, vp: SubViewport) -> Dictionary:
	var parts: Array = []
	for t in times:
		_stage.set_backdrop(Color.BLACK)
		var black: Image = await _frame_at(float(t), true)
		_stage.set_backdrop(Color.WHITE)
		var white: Image = await _frame_at(float(t), true)
		_stage.set_backdrop(null)
		var b := _region(black, box)
		var w := _region(white, box)
		if b != null and w != null:
			parts.append(unpremultiply(b, w))
	await _render._frames(1)
	if parts.is_empty():
		return {}
	var r := Picture.read(stitch(parts), {"alpha": true, "frame_size": vp.size})
	return r if r.get("ok", false) else {}


static func _brief(r: Dictionary) -> Dictionary:
	if r.is_empty():
		return {}
	return {"roles": r.get("roles", {}), "accents": r.get("palette", {}).get("accents", []).slice(0, 5), "colors": r.get("palette", {}).get("clusters", []).slice(0, 6), "pixel_grid": r.get("pixel_grid", {}), "outline": r.get("outline", {}), "edges": r.get("edges", {}), "glow": r.get("glow", {}), "summary": r.get("summary", [])}


func _compare_block(lines: Array, ref_read: Dictionary, fx_read: Dictionary, scale_note: String, ref_from: String, fx_from: String) -> void:
	lines.append(["COMPARED  reference: %s; effect: %s, so the sheet's backdrop never colors it" % [ref_from, fx_from], true])
	if ref_read.is_empty() or fx_read.is_empty():
		lines.append(["%s shows nothing to measure" % ("the reference" if ref_read.is_empty() else "the effect"), false])
		return
	for l in comparison_lines(ref_read, fx_read, _player.core.style, scale_note):
		lines.append([l, false])


func _effect_timing(fx: Dictionary, zero_t: float, hit: Dictionary, aligned: String) -> Dictionary:
	var out := {"lines": []}
	if not fx.get("ok", false) and not fx.get("window") is Dictionary:
		out["lines"].append("the reader found no effect in its own frames: " + "; ".join(fx.get("errors", [])))
		out["errors"] = fx.get("errors", [])
		return out
	var to_ms := func(i: int) -> int: return int(round((float(i - LEAD) / FPS - zero_t) * 1000.0))
	var win: Dictionary = fx["window"]
	out["window_ms"] = [to_ms.call(int(win["first"])), to_ms.call(int(win["last"]) + 1)]
	out["frame_step"] = fx.get("frame_step", 0)
	out["drawings_per_s"] = fx.get("drawings_per_s", 0)
	out["holds"] = fx.get("holds", [])
	var fl: Array = []
	for i in fx.get("flashes", []):
		fl.append(to_ms.call(int(i)))
	out["flashes_ms"] = fl
	var holds: Array = []
	for e in _spec.get("events", []):
		if e["type"] == "hit_stop":
			holds.append("%+d ms for %d ms" % [int(round((play_time(_spec, float(e["at"])) - zero_t) * 1000.0)), int(round(float(e.get("duration", 0.06)) * 1000.0))])
	out["hit_stops"] = holds
	var screen: Array = []
	for l in _spec.get("layers", []):
		if l["type"] == "screen_flash" and l.get("mode") != "dim" and l.get("enabled", true):
			screen.append("%+d ms %s for %d ms" % [int(round((play_time(_spec, float(l.get("start", 0.0))) - zero_t) * 1000.0)), l.get("mode", "flash"), int(round(float(l.get("life", 0.0)) * 1000.0))])
	out["screen_flashes"] = screen
	var lines: Array = out["lines"]
	var shown_holds: Array = fx.get("holds", [])
	lines.append("%.1f drawings/s (mean hold %.2f frames) -> frame_step %d · holds %s" % [
		fx.get("drawings_per_s", 0.0), fx.get("mean_hold", 1.0), fx.get("frame_step", 0),
		" ".join(shown_holds.slice(0, 24).map(func(x): return str(x))) + (" ..." if shown_holds.size() > 24 else ""),
	])
	var hit_text := ("hit at %.3f s (%s)" % [hit["time"], hit["from"]]) if aligned == "hit" else "counted from its first visible frame (%.3f s)" % zero_t
	var peak: Dictionary = fx.get("peak", {})
	lines.append("%s · flashes seen %s · its screen_flash layers %s · hit_stops %s · brightest %+d ms, largest %+d ms" % [
		hit_text,
		("at " + ", ".join(fl.map(func(x): return "%+d" % x)) + " ms") if not fl.is_empty() else "none",
		", ".join(screen) if not screen.is_empty() else "none",
		", ".join(holds) if not holds.is_empty() else "none",
		to_ms.call(int(peak.get("brightest_not_flash", LEAD))), to_ms.call(int(peak.get("largest", LEAD))),
	])
	lines.append("on screen from %+d to %+d ms" % out["window_ms"])
	if fx.get("motion") is Dictionary:
		lines.append("motion: " + str(fx["motion"].get("summary", "")))
	return out


func _still_sheet(still: Image, info: Dictionary, report: Dictionary) -> void:
	var tile: Vector2i = _render.parse_size(_render._args.get("tile", ""), STILL_TILE)
	var aspect := float(tile.x) / float(tile.y)
	var size := still.get_size()
	info["size"] = [size.x, size.y]
	var whole := Picture.read(still, {"name": str(info["file"]).get_file()})
	if not whole.get("ok", false):
		_render._errors.append("--reference: " + "; ".join(whole.get("errors", [])))
		return
	var bg_cols: Array = []
	for e in whole["palette"]["background"]:
		bg_cols.append(Color(e["color"]))
	var roi := Rect2()
	if info.has("crop"):
		var c: Array = info["crop"]
		roi = Rect2(c[0], c[1], c[2], c[3])
		info["region_from"] = "--reference-crop"
	else:
		roi = auto_roi(whole, size)
		if roi.has_area():
			info["region_from"] = "round the largest piece of the reference's leading color, %s" % whole["palette"]["accents"][0]["color"]
		else:
			roi = Rect2(Vector2.ZERO, Vector2(size))
			info["region_from"] = "the whole picture (no color stands out from its background)"
			_render._warnings.append("reference: no color stands out from the still's background, so the whole still is shown; pass --reference-crop x,y,w,h to frame what the effect should match")
	info["region"] = _box_arr(roi)
	var reading := whole
	if Rect2i(roi) != Rect2i(Vector2i.ZERO, size):
		reading = Picture.read(still, {"crop": Rect2i(roi), "background_colors": bg_cols, "grid": whole["pixel_grid"], "frame_size": size, "name": str(info["file"]).get_file()})
		if not reading.get("ok", false):
			reading = whole
	var bg := border_color(still)
	info["background_from"] = "the median color of the still's border"
	if whole.get("roles", {}).has("background"):
		bg = Color(whole["roles"]["background"]["color"])
		info["background_from"] = "the reference's ground: its largest flat color"
	info["background"] = "#" + bg.to_html(false)

	var design := Draft.design_size()
	var vp: SubViewport = await _stage_up(design, bg)
	var framing := "framed by its preview.extent (a 3D camera's distance is not in a screenshot)"
	if _spec["space"] == "2d":
		_stage.frame_2d(float(mini(design.x, design.y)) / (_stage.extent * 2.2))
		await _render._frames(2)
		framing = "at camera zoom 1, one canvas unit to a game pixel"
	var m := await _measure(vp)
	var fx: Dictionary = m["report"]
	var fx_box := Rect2()
	var t := 0.0
	var times: Array = []
	if fx.get("peak") is Dictionary:
		var largest := int(fx["peak"]["largest"]) - LEAD
		t = clampf(float(largest) / FPS, 0.0, _player.duration())
		fx_box = measured_box(m, largest)
		fx_box = Rect2(fx_box.position * m["scale"], fx_box.size * m["scale"])
		if not fx_box.has_area() and fx.get("effect_box_read") is Array:
			var eb: Array = fx["effect_box_read"]
			fx_box = Rect2(Vector2(eb[0], eb[1]) * m["scale"], Vector2(eb[2], eb[3]) * m["scale"])
		times.append(t)
		var bright := clampf(float(int(fx["peak"]["brightest_not_flash"]) - LEAD) / FPS, 0.0, _player.duration())
		if absf(bright - t) > 0.5 / FPS and not _render._flash_on(_spec, bright):
			times.append(bright)
	else:
		_render._warnings.append("the effect's own frames show nothing the reader can find: its tile is not cropped")
	var per_game := float(size.x) / float(design.x)
	var sc := same_scale(roi, per_game, fx_box, aspect)
	if not fx_box.has_area():
		sc["effect"] = Rect2(Vector2(design) * 0.5 - sc["game"] * 0.5, sc["game"])
	info["reference_box"] = _box_arr(sc["reference"])
	info["effect_box"] = _box_arr(sc["effect"])
	info["game_pixels_shown"] = [int(round(sc["game"].x)), int(round(sc["game"].y))]
	info["effect_time"] = snappedf(t, 0.0001)
	var ref_tile := crop_to(still, sc["reference"], tile, bg, true)
	var fx_tile := crop_to(await _frame_at(t, true), sc["effect"], tile, bg, true)
	var context := context_tile(still, sc["reference"], tile, sc["effect_in_reference"] if fx_box.has_area() else Rect2())
	if sc["effect_overflows"]:
		_render._warnings.append("the effect at its largest is %dx%d game pixels, bigger than the reference's region (%dx%d): its tile shows its middle at the region's scale, and the whole still shows its full size as a cyan box" % [int(fx_box.size.x), int(fx_box.size.y), int(sc["game"].x), int(sc["game"].y)])
	var fx_read := await _effect_reading(times, fx_box.grow(maxf(fx_box.size.x, fx_box.size.y) * 0.1), vp) if fx_box.has_area() else {}
	info["palette"] = {"reference": _brief(reading), "effect": _brief(fx_read)}

	var lines: Array = []
	lines.append(["REFERENCE  %s  %dx%d · region %s (%s) · ground %s" % [
		str(info["file"]).get_file(), size.x, size.y, str(info["region"]), info["region_from"], info["background"],
	], true])
	for l in reading.get("summary", []).slice(1, reading.get("summary", []).size() - 1):
		lines.append([l, false])
	lines.append(["EFFECT  %s at %.3f s, its largest frame, drawn at the game's own size (%dx%d, the project's window) %s, over the reference's ground; camera shake off" % [_spec.get("name", ""), t, design.x, design.y, framing], true])
	if fx.get("window") is Dictionary:
		lines.append(["on screen %.3f-%.3f s · %.1f drawings/s -> frame_step %d" % [
			float(int(fx["window"]["first"]) - LEAD) / FPS, float(int(fx["window"]["last"]) + 1 - LEAD) / FPS,
			fx.get("drawings_per_s", 0.0), fx.get("frame_step", 0),
		], false])
	lines.append(["LOOK  silhouettes first: the reference's region and the effect side by side, one game pixel the same size in both (%dx%d game pixels each). Then size, colors and edges. A still has no timing." % info["game_pixels_shown"], true])
	_compare_block(lines, reading, fx_read, ", both at the game's own size", "the region against the whole still's background", "its key frames drawn over black and over white")
	var header := "%s vs %s  ·  the whole still, its region, and the effect at its largest at the same scale" % [_spec.get("name", ""), str(info["file"]).get_file()]
	var rows := [{"title": "", "tiles": [context, ref_tile, fx_tile], "labels": [
		["whole still", "%dx%d: yellow the region, cyan the effect's size" % [size.x, size.y] if fx_box.has_area() else "%dx%d: yellow the region" % [size.x, size.y]],
		["reference region", "%s, %s" % [str(info["region"]), info["region_from"]]],
		["effect", "%.3f s (its largest)" % t],
	]}]
	var sheet: Image = await _compose(rows, tile, header, [["reference accents", swatches(reading, false)], ["effect colors", swatches(fx_read, true)]], lines, false)
	_write(sheet, report)


static func context_tile(still: Image, box: Rect2, tile: Vector2i, effect: Rect2 = Rect2()) -> Image:
	var src: Image = still.duplicate()
	src.convert(Image.FORMAT_RGB8)
	var k := minf(float(tile.x) / float(src.get_width()), float(tile.y) / float(src.get_height()))
	var w := maxi(1, int(round(src.get_width() * k)))
	var h := maxi(1, int(round(src.get_height() * k)))
	src.resize(w, h, Image.INTERPOLATE_LANCZOS)
	var out := Image.create(tile.x, tile.y, false, Image.FORMAT_RGB8)
	out.fill(Color(0.08, 0.08, 0.1))
	var at := Vector2i((tile.x - w) / 2, (tile.y - h) / 2)
	out.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), at)
	_frame_rect(out, Rect2i(Vector2i(box.position * k) + at, Vector2i((box.size * k).round())).intersection(Rect2i(at, Vector2i(w, h))), Color(1.0, 0.82, 0.3))
	if effect.has_area():
		_frame_rect(out, Rect2i(Vector2i(effect.position * k) + at, Vector2i((effect.size * k).round())).intersection(Rect2i(at, Vector2i(w, h))), Color(0.35, 0.9, 1.0))
	return out


static func _frame_rect(out: Image, r: Rect2i, c: Color) -> void:
	if not r.has_area():
		return
	for t in 2:
		out.fill_rect(Rect2i(r.position.x, r.position.y + t, r.size.x, 1), c)
		out.fill_rect(Rect2i(r.position.x, r.end.y - 1 - t, r.size.x, 1), c)
		out.fill_rect(Rect2i(r.position.x + t, r.position.y, 1, r.size.y), c)
		out.fill_rect(Rect2i(r.end.x - 1 - t, r.position.y, 1, r.size.y), c)


func _write(sheet: Image, report: Dictionary) -> void:
	var out_path: String = _render._args.get("out", "")
	if out_path == "":
		var spec_path: String = report.get("spec", "effect.vfx.json")
		out_path = spec_path.trim_suffix(".json").trim_suffix(".vfx") + ".vs." + str(report["reference"]["file"]).get_file().get_basename().trim_suffix(".clip") + ".png"
	_render._save(sheet, out_path)
	report["sheet"] = out_path


func _compose(rows: Array, tile: Vector2i, header: String, palettes: Array, lines: Array, gutter: bool) -> Image:
	var left := GUTTER if gutter else GAP
	var cols := 0
	for row in rows:
		cols = maxi(cols, row["tiles"].size())
	var width := left + cols * (tile.x + GAP)
	width = maxi(width, 720)
	var chars := int((width - 2 * GAP) / 6.6)
	var text: Array = []
	for l in lines:
		for k in wrap_text(str(l[0]), chars):
			text.append([k, l[1]])
	var pal_h := SWATCH + 26
	var height := HEADER_H + GAP + rows.size() * (tile.y + LABEL_H + GAP) + pal_h + GAP + text.size() * LINE_H + GAP * 2
	var vp := SubViewport.new()
	vp.size = Vector2i(width, height)
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var back := ColorRect.new()
	back.color = Color(0.05, 0.05, 0.06)
	back.size = Vector2(width, height)
	vp.add_child(back)
	_label(vp, header, Vector2(GAP + 2, 2), 13, Color(0.86, 0.86, 0.9))
	var y := HEADER_H + GAP
	for row in rows:
		if gutter:
			_label(vp, str(row["title"]).to_upper(), Vector2(GAP + 2, y + tile.y / 2 - 8), 13, Color(1.0, 0.82, 0.45))
		for i in row["tiles"].size():
			var rect := TextureRect.new()
			rect.texture = ImageTexture.create_from_image(row["tiles"][i])
			rect.position = Vector2(left + i * (tile.x + GAP), y)
			rect.size = Vector2(tile)
			vp.add_child(rect)
			var lab: Array = row["labels"][i]
			_label(vp, lab[0], Vector2(left + i * (tile.x + GAP) + 2, y + tile.y), 12, Color(0.92, 0.92, 0.96))
			_label(vp, lab[1], Vector2(left + i * (tile.x + GAP) + 2, y + tile.y + 13), 11, Color(0.62, 0.64, 0.7))
		y += tile.y + LABEL_H + GAP
	var x := GAP + 2
	for p in palettes:
		_label(vp, str(p[0]), Vector2(x, y + 4), 12, Color(0.86, 0.86, 0.9))
		x += 124
		var sw_list: Array = p[1]
		if sw_list.is_empty():
			_label(vp, "nothing measured", Vector2(x, y + 4), 11, Color(0.62, 0.64, 0.7))
			x += 120
		for e in sw_list:
			var sw := ColorRect.new()
			sw.color = Color(e[0])
			sw.position = Vector2(x, y)
			sw.size = Vector2(SWATCH, SWATCH)
			vp.add_child(sw)
			_label(vp, str(e[0]), Vector2(x, y + SWATCH + 1), 9, Color(0.62, 0.64, 0.7))
			_label(vp, str(e[1]), Vector2(x, y + SWATCH + 11), 9, Color(0.5, 0.52, 0.57))
			x += SWATCH + 38
		x += 24
	y += pal_h + GAP
	for l in text:
		_label(vp, l[0], Vector2(GAP + 2, y), 12, Color(1.0, 0.82, 0.45) if l[1] else Color(0.8, 0.81, 0.86))
		y += LINE_H
	_render.add_child(vp)
	await _render._frames(3)
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img


static func _label(parent: Node, text: String, pos: Vector2, size: int, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
