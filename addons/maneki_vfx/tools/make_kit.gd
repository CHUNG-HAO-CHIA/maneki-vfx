extends SceneTree

const OUT_DIR := "res://addons/maneki_vfx/styles/kit"

var _check := false
var _stale := 0


func _init() -> void:
	var out_dir := OUT_DIR
	var argv := OS.get_cmdline_user_args()
	for i in argv.size():
		if argv[i] == "--out" and i + 1 < argv.size():
			out_dir = argv[i + 1]
		elif argv[i] == "--check":
			_check = true
	var root := ProjectSettings.globalize_path(out_dir) if out_dir.begins_with("res://") else out_dir
	var ok := true
	ok = _save_l(root, "streak", 256, 64, func(x, y, w, h): return streak(x, y, w, h, 18, 1.0)) and ok
	ok = _save_l(root, "noise", 128, 128, func(x, y, w, h): return clouds(x, y, w, h, 4, 3)) and ok
	ok = _save_shape(root, "smoke", 128, 128, func(x, y, w, h): return smoke(x, y, w, h, 0.55)) and ok
	ok = _save_shape(root, "spark", 64, 64, func(x, y, w, h): return glint(x, y, w, h, 5.0)) and ok
	ok = _save_shape(root, "puff", 128, 128, func(x, y, w, h): return puff(x, y, w, h, 1.5)) and ok
	ok = _save_rgb(root, "ramp", 256, 8, func(x, _y, w, _h): return ramp(x, w)) and ok
	ok = _save_l(root, "stroke", 256, 64, func(x, y, w, h): return stroke(x, y, w, h, 0.5)) and ok
	ok = _save_shape(root, "star", 128, 128, func(x, y, w, h): return star(x, y, w, h, 0.42, 2.0)) and ok
	var px := root.path_join("pixel_art")
	ok = _save_shape(px, "spark", 16, 16, func(x, y, w, h): return pixel_spark(x, y, w, h)) and ok
	ok = _save_shape(px, "puff", 16, 16, func(x, y, w, h): return pixel_puff(x, y, w, h)) and ok
	ok = _save_shape(px, "smoke", 16, 16, func(x, y, w, h): return pixel_puff(x, y, w, h), func(x, y, w, h): return pixel_smoke_shade(x, y, w, h)) and ok
	ok = _save_shape(px, "star", 16, 16, func(x, y, w, h): return snap01(star(x, y, w, h, 0.45, 0.0), 0.5)) and ok
	ok = _save_l(px, "streak", 32, 8, func(x, y, w, h): return pixel_streak(x, y, w, h)) and ok
	ok = _save_l(px, "noise", 16, 16, func(x, y, w, h): return snapn(clouds(x, y, w, h, 2, 2), 4)) and ok
	var ink := root.path_join("ink")
	ok = _save_l(ink, "stroke", 256, 64, func(x, y, w, h): return stroke(x, y, w, h, 1.0)) and ok
	ok = _save_shape(ink, "smoke", 128, 128, func(x, y, w, h): return blot(x, y, w, h)) and ok
	ok = _save_shape(ink, "spark", 64, 64, func(x, y, w, h): return dab(x, y, w, h)) and ok
	ok = _save_l(ink, "streak", 256, 64, func(x, y, w, h): return stroke(x, y, w, h, 0.8) * 0.9) and ok
	var paint := root.path_join("painterly")
	ok = _save_shape(paint, "smoke", 128, 128, func(x, y, w, h): return wash(x, y, w, h)) and ok
	ok = _save_shape(paint, "puff", 128, 128, func(x, y, w, h): return wash(x, y, w, h) * 0.9 + 0.1 * float(wash(x, y, w, h) > 0.02)) and ok
	ok = _save_shape(paint, "spark", 64, 64, func(x, y, w, h): return dab(x, y, w, h) * 0.85) and ok
	var story := root.path_join("storybook")
	ok = _save_shape(story, "puff", 128, 128, func(x, y, w, h): return puff(x, y, w, h, 14.0)) and ok
	ok = _save_shape(story, "smoke", 128, 128, func(x, y, w, h): return puff(x, y, w, h, 14.0)) and ok
	ok = _save_shape(story, "star", 128, 128, func(x, y, w, h): return star(x, y, w, h, 0.55, 14.0)) and ok
	ok = _save_shape(story, "spark", 128, 128, func(x, y, w, h): return star(x, y, w, h, 0.5, 14.0)) and ok
	var drawn := root.path_join("flipbook_drawn")
	ok = _save_shape(drawn, "puff", 128, 128, func(x, y, w, h): return puff(x, y, w, h, 1.5), func(x, y, w, h): return drawn_shade(x, y, w, h, PUFF) * puff(x, y, w, h, 1.5)) and ok
	ok = _save_shape(drawn, "smoke", 128, 128, func(x, y, w, h): return lobes(x, y, w, h, SMOKE, 1.5), func(x, y, w, h): return drawn_shade(x, y, w, h, SMOKE) * lobes(x, y, w, h, SMOKE, 1.5)) and ok
	ok = _save_shape(drawn, "spark", 64, 64, func(x, y, w, h): return glint(x, y, w, h, 4.0), func(x, y, w, h): return snapn(glint(x, y, w, h, 4.0), 3)) and ok
	var retro := root.path_join("retro_3d")
	ok = _save_shape(retro, "smoke", 32, 32, func(x, y, w, h): return smoke(x, y, w, h, 0.55)) and ok
	ok = _save_shape(retro, "spark", 16, 16, func(x, y, w, h): return glint(x, y, w, h, 3.0)) and ok
	ok = _save_l(retro, "noise", 32, 32, func(x, y, w, h): return clouds(x, y, w, h, 4, 2)) and ok
	ok = _save_l(retro, "streak", 64, 16, func(x, y, w, h): return streak(x, y, w, h, 6, 1.0)) and ok
	if _check and _stale > 0:
		print("make_kit: %d file(s) differ; run make_kit.gd without --check" % _stale)
	quit(0 if ok and _stale == 0 else 1)


func _save_l(dir: String, name: String, w: int, h: int, fn: Callable) -> bool:
	var bytes := PackedByteArray()
	bytes.resize(w * h * 4)
	for y in h:
		for x in w:
			var v := int(round(clampf(float(fn.call(x, y, w, h)), 0.0, 1.0) * 255.0))
			var i := (y * w + x) * 4
			bytes[i] = v
			bytes[i + 1] = v
			bytes[i + 2] = v
			bytes[i + 3] = v
	return _write(dir, name, Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes))


func _save_shape(dir: String, name: String, w: int, h: int, alpha_fn: Callable, gray_fn = null) -> bool:
	var bytes := PackedByteArray()
	bytes.resize(w * h * 4)
	for y in h:
		for x in w:
			var a := int(round(clampf(float(alpha_fn.call(x, y, w, h)), 0.0, 1.0) * 255.0))
			var g := 255 if gray_fn == null else int(round(clampf(float(gray_fn.call(x, y, w, h)), 0.0, 1.0) * 255.0))
			var i := (y * w + x) * 4
			bytes[i] = g
			bytes[i + 1] = g
			bytes[i + 2] = g
			bytes[i + 3] = a
	return _write(dir, name, Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes))


func _save_rgb(dir: String, name: String, w: int, h: int, fn: Callable) -> bool:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, fn.call(x, y, w, h))
	return _write(dir, name, img)


func _write(dir: String, name: String, img: Image) -> bool:
	var path := dir.path_join(name + ".png")
	var bytes := img.save_png_to_buffer()
	if _check:
		if not FileAccess.file_exists(path) or FileAccess.get_file_as_bytes(path) != bytes:
			print("stale: ", path)
			_stale += 1
		return true
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("could not write %s" % path)
		return false
	f.store_buffer(bytes)
	f.close()
	print("wrote %s (%d bytes)" % [path, bytes.size()])
	return true


static func hash01(a: int, b: int, c: int) -> float:
	var h: int = a * 374761393 + b * 668265263 + c * 1442695041
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / float(0xFFFFFF)


static func vnoise(x: float, y: float, period_x: int, period_y: int, seed: int) -> float:
	var xi := int(floorf(x))
	var yi := int(floorf(y))
	var fx := x - floorf(x)
	var fy := y - floorf(y)
	var ux := fx * fx * (3.0 - 2.0 * fx)
	var uy := fy * fy * (3.0 - 2.0 * fy)
	var a := hash01(posmod(xi, period_x), posmod(yi, period_y), seed)
	var b := hash01(posmod(xi + 1, period_x), posmod(yi, period_y), seed)
	var c := hash01(posmod(xi, period_x), posmod(yi + 1, period_y), seed)
	var d := hash01(posmod(xi + 1, period_x), posmod(yi + 1, period_y), seed)
	return lerpf(lerpf(a, b, ux), lerpf(c, d, ux), uy)


static func clouds(x: int, y: int, w: int, h: int, cells: int, octaves: int) -> float:
	var sum := 0.0
	var amp := 0.5
	var norm := 0.0
	var c := cells
	for o in octaves:
		sum += amp * vnoise(float(x) / float(w) * c, float(y) / float(h) * c, c, c, 11 + o * 7)
		norm += amp
		amp *= 0.5
		c *= 2
	return clampf((sum / norm - 0.25) / 0.5, 0.0, 1.0)


static func snap01(v: float, at: float) -> float:
	return 1.0 if v >= at else 0.0


static func snapn(v: float, levels: int) -> float:
	return floorf(v * float(levels) + 0.5) / float(levels)


static func centered(x: int, y: int, w: int, h: int) -> Vector2:
	return Vector2((float(x) + 0.5) / float(w) * 2.0 - 1.0, (float(y) + 0.5) / float(h) * 2.0 - 1.0)


static func aa_fill(d: float, px: float) -> float:
	return clampf(0.5 - d / max(px, 0.0001), 0.0, 1.0)


static func streak(x: int, y: int, w: int, h: int, count: int, gain: float) -> float:
	var v := 0.0
	for i in count:
		var cy := hash01(i, 1, 3) * float(h)
		var thick := lerpf(1.0, 4.0, hash01(i, 2, 3)) * float(h) / 64.0
		var dy := absf(float(y) - cy)
		var across := clampf(1.0 - dy / max(thick, 0.5), 0.0, 1.0)
		var head := hash01(i, 4, 3) * float(w)
		var span := lerpf(0.3, 0.9, hash01(i, 5, 3)) * float(w)
		var behind := fposmod(head - float(x), float(w))
		var along := clampf(1.0 - behind / span, 0.0, 1.0)
		v = max(v, across * across * pow(along, 1.5) * lerpf(0.5, 1.0, hash01(i, 6, 3)))
	return clampf(v * gain, 0.0, 1.0)


static func smoke(x: int, y: int, w: int, h: int, edge: float) -> float:
	var p := centered(x, y, w, h)
	var n := clouds(x, y, w, h, 3, 3)
	var body := clampf(1.0 - p.length() / 0.95, 0.0, 1.0)
	return clampf(smoothstep(edge * 0.6, 1.0, body * (0.55 + 0.9 * n)), 0.0, 1.0)


static func glint(x: int, y: int, w: int, h: int, thin: float) -> float:
	var p := centered(x, y, w, h)
	var along := clampf(1.0 - absf(p.x) / 0.95, 0.0, 1.0)
	var across := clampf(1.0 - absf(p.y) * thin / max(along, 0.05), 0.0, 1.0)
	return pow(along, 1.2) * pow(across, 1.5)


const PUFF := [Vector3(0.0, 0.08, 0.62), Vector3(-0.42, 0.2, 0.42), Vector3(0.42, 0.22, 0.4), Vector3(-0.2, -0.32, 0.4), Vector3(0.24, -0.3, 0.42)]
const SMOKE := [
	Vector3(-0.05, 0.12, 0.5), Vector3(-0.5, 0.28, 0.32), Vector3(0.46, 0.3, 0.3), Vector3(-0.3, -0.25, 0.36),
	Vector3(0.22, -0.36, 0.33), Vector3(0.58, -0.05, 0.22), Vector3(-0.66, -0.02, 0.2),
]


static func lobes_d(p: Vector2, circles: Array) -> float:
	var d := INF
	for c in circles:
		d = min(d, p.distance_to(Vector2(c.x, c.y)) - c.z)
	return d


static func lobes(x: int, y: int, w: int, h: int, circles: Array, aa: float) -> float:
	var d := lobes_d(centered(x, y, w, h), circles)
	var px := 2.0 / float(w)
	return aa_fill(d, px * aa) if aa > 0.0 else (1.0 if d <= 0.0 else 0.0)


static func puff(x: int, y: int, w: int, h: int, aa: float) -> float:
	return lobes(x, y, w, h, PUFF, aa)


static func ramp(x: int, w: int) -> Color:
	var u := float(x) / float(w - 1)
	var stops := [[0.0, Color("#140302")], [0.35, Color("#a3260b")], [0.65, Color("#ff9d2e")], [0.9, Color("#fff1c4")], [1.0, Color("#ffffff")]]
	for i in stops.size() - 1:
		if u <= stops[i + 1][0]:
			return (stops[i][1] as Color).lerp(stops[i + 1][1], (u - stops[i][0]) / (stops[i + 1][0] - stops[i][0]))
	return Color.WHITE


static func stroke(x: int, y: int, w: int, h: int, dry: float) -> float:
	var u := (float(x) + 0.5) / float(w)
	var v := (float(y) + 0.5) / float(h) * 2.0 - 1.0
	var width := 0.8 * (1.0 - pow(absf(u * 2.0 - 1.0), 6.0))
	var edge := 0.08 * (vnoise(u * 9.0, 0.5, 9, 4, 5) - 0.5)
	var inside := 1.0 - smoothstep(width - 0.06, width, absf(v) + edge)
	var bristle := vnoise(float(y) / float(h) * 22.0, 0.3, 22, 3, 8)
	var breaks := vnoise(u * 18.0, float(y) / float(h) * 22.0, 18, 22, 9)
	var dryness := smoothstep(0.25 + 0.35 * dry * u, 0.6 + 0.2 * dry, bristle * 0.6 + breaks * 0.4 + (1.0 - u) * 0.25)
	return clampf(inside * lerpf(1.0, dryness, dry * 0.85), 0.0, 1.0)


static func star(x: int, y: int, w: int, h: int, inner: float, aa: float) -> float:
	var p := centered(x, y, w, h) * Vector2(1.0, -1.0)
	var sector := TAU / 5.0
	var a := atan2(p.x, p.y)
	var b := absf(fposmod(a + sector * 0.5, sector) - sector * 0.5)
	var r := p.length()
	var q := Vector2(sin(b), cos(b)) * r
	var tip := Vector2(0.0, 0.92)
	var valley := Vector2(sin(sector * 0.5), cos(sector * 0.5)) * 0.92 * inner
	var e := (valley - tip).normalized()
	var n := Vector2(e.y, -e.x)
	var d := (q - tip).dot(-n) - 0.06
	var px := 2.0 / float(w)
	return aa_fill(d, px * aa) if aa > 0.0 else (1.0 if d <= 0.0 else 0.0)


static func pixel_spark(x: int, y: int, w: int, h: int) -> float:
	var cx := float(x) - (float(w) - 1.0) * 0.5
	var cy := float(y) - (float(h) - 1.0) * 0.5
	if (absf(cx) < 1.0 and absf(cy) < 5.0) or (absf(cy) < 1.0 and absf(cx) < 5.0):
		return 1.0
	return 0.0


static func pixel_puff(x: int, y: int, w: int, h: int) -> float:
	return lobes(x, y, w, h, [Vector3(0.0, 0.05, 0.58), Vector3(-0.48, 0.2, 0.38), Vector3(0.48, 0.2, 0.38), Vector3(-0.24, -0.38, 0.36), Vector3(0.26, -0.36, 0.36)], 0.0)


static func pixel_smoke_shade(x: int, y: int, w: int, h: int) -> float:
	return 0.66 if float(y) > float(h) * 0.62 else 1.0


static func pixel_streak(x: int, y: int, w: int, h: int) -> float:
	var row := y - h / 2
	if row < -1 or row > 0:
		return 0.0
	return 1.0 if x > w / 3 else (0.66 if x % 2 == 0 else 0.33)


static func blot(x: int, y: int, w: int, h: int) -> float:
	var p := centered(x, y, w, h)
	var n := vnoise(atan2(p.y, p.x) / TAU * 12.0 + 6.0, 0.5, 12, 2, 21)
	var d := p.length() - (0.55 + 0.22 * n)
	var px := 2.0 / float(w)
	var v := aa_fill(d, px * 1.5)
	for i in 6:
		var c := Vector2(hash01(i, 1, 22) * 1.6 - 0.8, hash01(i, 2, 22) * 1.6 - 0.8)
		var r := lerpf(0.03, 0.08, hash01(i, 3, 22))
		v = max(v, aa_fill(p.distance_to(c) - r, px * 1.5))
	return v


static func dab(x: int, y: int, w: int, h: int) -> float:
	var p := centered(x, y, w, h) * Vector2(1.0, 2.5)
	var u := p.x * 0.5 + 0.5
	var half := 0.85 * sin(clampf(u, 0.0, 1.0) * PI) * (1.0 - 0.5 * u)
	var bristle := vnoise(float(y) / float(h) * 10.0, u * 3.0, 10, 3, 31)
	var inside := 1.0 - smoothstep(half - 0.08, half, absf(p.y))
	return clampf(inside * (0.6 + 0.4 * bristle), 0.0, 1.0)


static func wash(x: int, y: int, w: int, h: int) -> float:
	var p := centered(x, y, w, h)
	var n := clouds(x, y, w, h, 3, 3)
	var r := p.length() / (0.72 + 0.2 * n)
	if r >= 1.0:
		return 0.0
	var pooled := lerpf(0.45, 0.95, smoothstep(0.6, 0.95, r))
	var grain := 0.85 + 0.15 * hash01(x, y, 41)
	return clampf(pooled * grain * (1.0 - smoothstep(0.95, 1.0, r)), 0.0, 1.0)


static func drawn_shade(x: int, y: int, w: int, h: int, circles: Array) -> float:
	var p := centered(x, y, w, h)
	var best := INF
	var lobe := Vector3.ZERO
	for c in circles:
		var d: float = p.distance_to(Vector2(c.x, c.y)) - c.z
		if d < best:
			best = d
			lobe = c
	var n: Vector2 = (p - Vector2(lobe.x, lobe.y)) / maxf(lobe.z, 0.001)
	var light := clampf(0.55 - 0.5 * (n.x * 0.6 + n.y * 0.8), 0.0, 1.0)
	var shade := 0.45 if light < 0.4 else (0.7 if light < 0.85 else 1.0)
	var edge := lobes_d(p, circles)
	return 0.2 if edge > -0.09 else shade
