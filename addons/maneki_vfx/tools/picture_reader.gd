extends RefCounted

const FORMAT := "maneki-picture/0"
const WORK_MAX := 480
const ART_MAX := 720
const EDGE_SCALE := 640.0
const EDGE_T := 0.03
const GRID_MIN := 1.6
const GRID_LAGS := 40
const GRID_FOUND := 0.5
const GRID_ALIGNED := 0.9
const GRID_FLOOR := 0.02
const GRID_KEEP := 0.7
const GRID_LINES := 64
const GRID_SPAN := 640
const CLUSTER_RADIUS := 0.06
const MAX_CLUSTERS := 40
const TINY_SHARE := 0.0015
const BG_SHARE := 0.12
const BG_PIECE := 0.04
const BG_FAMILY := 0.1
const BG_HUE := 25.0
const RIDGE_MARGIN := 0.08
const OUTLINE_MATCH := 0.09
const OUTLINE_GROUND := 0.05
const BRIGHT_L := 0.8
const MIN_SPRITE := 6
const HUE_NAMES := [[15.0, "pink"], [45.0, "red"], [80.0, "orange"], [118.0, "yellow"], [138.0, "lime"], [170.0, "green"], [225.0, "cyan"], [280.0, "blue"], [315.0, "violet"], [345.0, "magenta"], [360.0, "pink"]]


static func load_image(path: String) -> Image:
	var p := path
	if p.begins_with("res://") or p.begins_with("user://"):
		p = ProjectSettings.globalize_path(p)
	var img := Image.new()
	if img.load(p) != OK:
		return null
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	return img


static func load_problem(path: String) -> String:
	var p := ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") else path
	if not FileAccess.file_exists(p):
		return "there is no such file"
	var head := FileAccess.get_file_as_bytes(p).slice(0, 64)
	var text := head.get_string_from_ascii()
	if text.begins_with("GIF8"):
		return "it is a GIF, which Godot does not read. Save one frame as a PNG and read that"
	if text.begins_with("RIFF") and text.contains("WEBP") and text.contains("ANIM"):
		return "it is an animated WebP, which Godot does not read. Save one frame as a PNG and read that"
	if text.contains("acTL"):
		return "it is an animated PNG. Save one frame as a plain PNG and read that"
	return "Godot reads still PNG, JPEG, WebP, BMP, TGA and SVG pictures, and this file is not one it could open"


static func parse_rect(text: String) -> Rect2i:
	var p := text.strip_edges().split(",")
	if p.size() != 4:
		return Rect2i()
	for v in p:
		if not v.strip_edges().is_valid_int():
			return Rect2i()
	return Rect2i(int(p[0]), int(p[1]), int(p[2]), int(p[3]))


static func read(source: Image, opts: Dictionary = {}) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var img: Image = source.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var full := img.get_size()
	var crop: Rect2i = opts.get("crop", Rect2i())
	var out := {"format": FORMAT, "ok": true, "errors": [], "notes": []}
	if crop.has_area():
		var r := crop.intersection(Rect2i(Vector2i.ZERO, full))
		if r.size.x < 8 or r.size.y < 8:
			out.ok = false
			out.errors.append("the crop %d,%d,%d,%d is outside the %dx%d picture (or under 8 pixels)" % [crop.position.x, crop.position.y, crop.size.x, crop.size.y, full.x, full.y])
			return out
		img = img.get_region(r)
		crop = r
		out["crop"] = [r.position.x, r.position.y, r.size.x, r.size.y]
	var frame: Vector2i = opts.get("frame_size", full)
	var alpha_mode: bool = opts.get("alpha", false)
	out["size"] = [img.get_width(), img.get_height()]
	out["frame_size"] = [frame.x, frame.y]
	out["alpha"] = alpha_mode

	var grid := pixel_grid(img)
	var given_grid: Dictionary = opts.get("grid", {})
	if not grid["found"] and given_grid.get("found", false):
		grid = given_grid.duplicate(true)
		var p: float = grid["pixel"]
		grid["offset"] = [fposmod(float(grid["offset"][0]) - float(crop.position.x), p), fposmod(float(grid["offset"][1]) - float(crop.position.y), p)]
		grid["from"] = "the whole picture"
	grid["fraction_of_width"] = snappedf(float(grid["pixel"]) / float(frame.x), 0.00001) if grid["found"] else 0.0
	grid["art_width"] = snappedf(float(frame.x) / float(grid["pixel"]), 0.1) if grid["found"] else 0.0
	out["pixel_grid"] = grid
	var work := work_image(img, grid)
	var wimg: Image = work["image"]
	var ww := wimg.get_width()
	var wh := wimg.get_height()
	var data := wimg.get_data()
	var npx := ww * wh

	var bins := _bin_pixels(data, ww, wh, alpha_mode)
	var clusters := _cluster(bins)
	if clusters.is_empty():
		out.ok = false
		out.errors.append("the picture has no visible pixels to read")
		return out
	var lut := PackedInt32Array()
	lut.resize(32768)
	lut.fill(-1)
	for b in bins["occupied"]:
		lut[b] = _nearest(clusters, bins["lab"][b])
	var labels := PackedInt32Array()
	labels.resize(npx)
	var pix_bin: PackedInt32Array = bins["pix"]
	for i in npx:
		labels[i] = lut[pix_bin[i]] if pix_bin[i] >= 0 else -1
	_recount(clusters, labels, bins)
	var comps := _components(labels, ww, wh, clusters.size())
	_cluster_shapes(clusters, comps, npx, ww, wh)
	var bg_given: Array = opts.get("background_colors", [])
	_classify(clusters, alpha_mode, bg_given)
	var subject := PackedByteArray()
	subject.resize(npx)
	for i in npx:
		subject[i] = 1 if labels[i] >= 0 and not clusters[labels[i]]["background"] else 0
	var lum := PackedFloat32Array()
	lum.resize(npx)
	for i in npx:
		var b := pix_bin[i]
		lum[i] = bins["lab"][b].x if b >= 0 else 0.0
	if alpha_mode:
		for i in npx:
			lum[i] *= float(data[i * 4 + 3]) / 255.0
	var glow := _glow(lum, data, ww, wh, work, frame.x)
	var lit: PackedByteArray = glow["mask"]
	glow.erase("mask")
	var in_glow := PackedInt32Array()
	in_glow.resize(clusters.size())
	for i in npx:
		if lit[i] == 1 and labels[i] >= 0:
			in_glow[labels[i]] += 1
	for k in clusters.size():
		clusters[k]["glows"] = glow["found"] and in_glow[k] >= 3 and float(in_glow[k]) >= 0.2 * float(clusters[k]["pixels"])
	_rank(clusters, crop.has_area() or not bg_given.is_empty())
	var solid := subject
	if alpha_mode:
		solid = subject.duplicate()
		for i in npx:
			if data[i * 4 + 3] < 128:
				solid[i] = 0
	var sprites := _sprites(solid, labels, ww, wh, clusters.size())
	for cl in clusters:
		var bx: Rect2i = cl.get("largest_box", Rect2i())
		var src := _to_source(Rect2(bx), work, grid) if bx.has_area() else Rect2()
		src.position += Vector2(crop.position)
		cl["box"] = [int(round(src.position.x)), int(round(src.position.y)), int(round(src.size.x)), int(round(src.size.y))] if bx.has_area() else []
	var outline := _outline(data, labels, subject, lum, sprites, clusters, ww, wh, grid, work)
	out["outline"] = outline
	if outline["found"]:
		var ink := oklab(Color(outline["color"]))
		for cl in clusters:
			cl["outline"] = (cl["lab"] as Vector3).distance_to(ink) <= OUTLINE_MATCH
	out["palette"] = _palette_report(clusters)
	out["edges"] = edges(img, lut, bins, clusters, frame.x, alpha_mode, crop)
	out["glow"] = glow
	out["colors"] = _color_count(clusters, sprites, labels, npx)
	out["roles"] = _roles(clusters, outline, glow)
	out["work"] = {"size": [ww, wh], "art_pixels": work["art"], "scale": snappedf(work["scale"], 0.0001)}
	out["ms"] = int((Time.get_ticks_usec() - t0) / 1000)
	out["summary"] = summary_lines(out, str(opts.get("name", "")))
	return out


static func _to_source(box: Rect2, work: Dictionary, grid: Dictionary) -> Rect2:
	if work["art"]:
		var p: float = grid["pixel"]
		var off := Vector2(float(grid["offset"][0]), float(grid["offset"][1]))
		return Rect2(off + box.position * p, box.size * p)
	var k: float = work["scale"]
	return Rect2(box.position / k, box.size / k)


static func pixel_grid(img: Image) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var acc := PackedFloat64Array()
	acc.resize(GRID_LAGS + 2)
	var xs := PackedFloat32Array()
	var xw := PackedFloat32Array()
	var ys := PackedFloat32Array()
	var yw := PackedFloat32Array()
	var rows := mini(GRID_LINES, h)
	for k in rows:
		var y := int((float(k) + 0.5) * float(h) / float(rows))
		_lag_scan(data, y * w * 4, 4, w, acc, xs, xw)
	var cols := mini(GRID_LINES, w)
	for k in cols:
		var x := int((float(k) + 0.5) * float(w) / float(cols))
		_lag_scan(data, x * 4, w * 4, h, acc, ys, yw)
	var out := {"found": false, "pixel": 0.0, "confidence": 0.0, "offset": [0.0, 0.0], "alignment": 0.0}
	var c := PackedFloat32Array()
	c.resize(GRID_LAGS + 1)
	var energy := 0.0
	for k in range(2, GRID_LAGS + 1):
		c[k] = acc[k] - (acc[k - 1] + acc[k + 1]) * 0.5
		energy += absf(c[k])
	if energy <= 0.0:
		return out
	var scores: Array = []
	var best_s := -INF
	var p := GRID_MIN
	while p <= float(GRID_LAGS) / 3.0:
		var s := 0.0
		for k in range(maxi(2, int(ceil(1.5 * p))), GRID_LAGS + 1):
			s += c[k] * cos(TAU * float(k) / p)
		s /= energy
		scores.append(Vector2(p, s))
		best_s = maxf(best_s, s)
		p *= 1.01
	var peaks: Array = []
	for k in scores.size():
		var v: Vector2 = scores[k]
		var left: float = scores[k - 1].y if k > 0 else -INF
		var right: float = scores[k + 1].y if k + 1 < scores.size() else -INF
		if v.y >= GRID_FOUND and v.y >= left and v.y >= right:
			peaks.append(v)
	peaks.sort_custom(func(a, b): return a.x > b.x)
	var best: Dictionary = {}
	for v in peaks:
		var cand := _candidate(c, energy, v.x, v.y, xs, xw, ys, yw)
		if best.is_empty() or cand.confidence > best.confidence:
			best = cand
		if cand.confidence >= GRID_FOUND:
			best = cand
			break
	if best.is_empty():
		out["confidence"] = snappedf(clampf(best_s, 0.0, GRID_FOUND - 0.01), 0.01)
		return out
	out["confidence"] = snappedf(best.confidence, 0.01)
	if best.confidence < GRID_FOUND:
		return out
	out["found"] = true
	out["pixel"] = snappedf(best.pixel, 0.01)
	out["offset"] = best.offset
	out["alignment"] = snappedf(best.alignment, 0.01)
	return out


static func _candidate(c: PackedFloat32Array, energy: float, p: float, score: float, xs: PackedFloat32Array, xw: PackedFloat32Array, ys: PackedFloat32Array, yw: PackedFloat32Array) -> Dictionary:
	var at := _alignment(p, xs, xw, ys, yw)
	var guard := 0
	while guard < 3 and p * 4.0 <= float(GRID_LAGS) + 1.0:
		var odd := _peak_mean(c, p, [1, 3])
		var even := _peak_mean(c, p, [2, 4])
		if even <= 0.0 or odd > 0.3 * even:
			break
		var twice := _refine(c, energy, p * 2.0)
		var then := _alignment(twice, xs, xw, ys, yw)
		if then < at - 0.05 and then < GRID_KEEP:
			break
		p = twice
		at = then
		guard += 1
	var ox := _phase(xs, xw, p)
	var oy := _phase(ys, yw, p)
	return {"pixel": p, "offset": [snappedf(ox.x, 0.01), snappedf(oy.x, 0.01)], "alignment": at, "confidence": minf(score, at / GRID_ALIGNED)}


static func _alignment(p: float, xs: PackedFloat32Array, xw: PackedFloat32Array, ys: PackedFloat32Array, yw: PackedFloat32Array) -> float:
	return (_phase(xs, xw, p).y + _phase(ys, yw, p).y) * 0.5


static func _peak_mean(c: PackedFloat32Array, p: float, mults: Array) -> float:
	var acc := 0.0
	var n := 0
	for m in mults:
		var k := int(round(float(m) * p))
		if k < 2 or k > GRID_LAGS:
			continue
		var v := c[k]
		if k - 1 >= 2:
			v = maxf(v, c[k - 1])
		if k + 1 <= GRID_LAGS:
			v = maxf(v, c[k + 1])
		acc += v
		n += 1
	return acc / float(n) if n > 0 else 0.0


static func _refine(c: PackedFloat32Array, energy: float, p0: float) -> float:
	var best := p0
	var best_s := -INF
	var p := p0 * 0.97
	while p <= p0 * 1.03:
		var s := 0.0
		for k in range(maxi(2, int(ceil(1.5 * p))), GRID_LAGS + 1):
			s += c[k] * cos(TAU * float(k) / p)
		if s > best_s:
			best_s = s
			best = p
		p += p0 * 0.002
	return best


static func _phase(pos: PackedFloat32Array, wts: PackedFloat32Array, p: float) -> Vector2:
	var c := 0.0
	var s := 0.0
	var tw := 0.0
	for k in pos.size():
		var a := TAU * pos[k] / p
		c += wts[k] * cos(a)
		s += wts[k] * sin(a)
		tw += wts[k]
	if tw <= 0.0:
		return Vector2.ZERO
	return Vector2(fposmod(atan2(s, c) / TAU * p, p), sqrt(c * c + s * s) / tw)


static func _lag_scan(data: PackedByteArray, start: int, stride: int, n: int, acc: PackedFloat64Array, pos: PackedFloat32Array, wts: PackedFloat32Array) -> void:
	var span := mini(n, GRID_SPAN)
	var first := (n - span) / 2
	if span < GRID_LAGS + 4:
		return
	var g := PackedFloat32Array()
	g.resize(span - 1)
	var mean := 0.0
	for i in span - 1:
		var o := start + (first + i) * stride
		var q := o + stride
		var d := float(absi(data[q] - data[o]) + absi(data[q + 1] - data[o + 1]) + absi(data[q + 2] - data[o + 2]) + absi(data[q + 3] - data[o + 3])) / 1020.0
		g[i] = d if d >= GRID_FLOOR else 0.0
		mean += d
	var m := g.size()
	for i in m:
		var c := g[i]
		if c < EDGE_T:
			continue
		var l := g[i - 1] if i > 0 else 0.0
		var r := g[i + 1] if i < m - 1 else 0.0
		if c < l or c <= r:
			continue
		var den := l - 2.0 * c + r
		var off := 0.0 if absf(den) < 0.000001 else clampf(0.5 * (l - r) / den, -0.5, 0.5)
		pos.append(float(first + i) + 0.5 + off)
		wts.append(c)
	mean /= float(m)
	for i in m:
		g[i] -= mean
	for k in range(1, GRID_LAGS + 2):
		var s := 0.0
		for i in m - k:
			s += g[i] * g[i + k]
		acc[k] += s


static func work_image(img: Image, grid: Dictionary) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	if grid.get("found", false):
		var p: float = grid["pixel"]
		var ox: float = grid["offset"][0]
		var oy: float = grid["offset"][1]
		var aw := int(floor((float(w) - ox) / p))
		var ah := int(floor((float(h) - oy) / p))
		if aw >= 8 and ah >= 8 and aw <= ART_MAX and ah <= ART_MAX:
			var src := img.get_data()
			var dst := PackedByteArray()
			dst.resize(aw * ah * 4)
			for j in ah:
				var sy := clampi(int(oy + (float(j) + 0.5) * p), 0, h - 1)
				for i in aw:
					var sx := clampi(int(ox + (float(i) + 0.5) * p), 0, w - 1)
					var s := (sy * w + sx) * 4
					var d := (j * aw + i) * 4
					dst[d] = src[s]
					dst[d + 1] = src[s + 1]
					dst[d + 2] = src[s + 2]
					dst[d + 3] = src[s + 3]
			return {"image": Image.create_from_data(aw, ah, false, Image.FORMAT_RGBA8, dst), "art": true, "scale": 1.0 / p}
	if maxi(w, h) <= WORK_MAX:
		return {"image": img, "art": false, "scale": 1.0}
	var k := float(WORK_MAX) / float(maxi(w, h))
	var small: Image = img.duplicate()
	small.resize(maxi(1, int(round(w * k))), maxi(1, int(round(h * k))), Image.INTERPOLATE_TRILINEAR)
	return {"image": small, "art": false, "scale": k}


static func _lin(c: float) -> float:
	return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)


static func _cbrt(x: float) -> float:
	return pow(x, 1.0 / 3.0) if x >= 0.0 else -pow(-x, 1.0 / 3.0)


static func oklab(c: Color) -> Vector3:
	var r := _lin(c.r)
	var g := _lin(c.g)
	var b := _lin(c.b)
	var l := _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
	var m := _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
	var s := _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
	return Vector3(
		0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


static func _bin_of(r: int, g: int, b: int) -> int:
	return ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)


static func _bin_pixels(data: PackedByteArray, w: int, h: int, alpha_mode: bool) -> Dictionary:
	var n := w * h
	var weight := PackedFloat32Array()
	weight.resize(32768)
	var sums := PackedFloat32Array()
	sums.resize(32768 * 3)
	var pix := PackedInt32Array()
	pix.resize(n)
	var total := 0.0
	for y in h:
		for x in w:
			var i := y * w + x
			var o := i * 4
			var a := data[o + 3]
			if a < 26:
				pix[i] = -1
				continue
			var r := data[o]
			var g := data[o + 1]
			var b := data[o + 2]
			var flat := true
			if x + 1 < w:
				var q := o + 4
				flat = absi(data[q] - r) < 20 and absi(data[q + 1] - g) < 20 and absi(data[q + 2] - b) < 20
			if flat and y + 1 < h:
				var q := o + w * 4
				flat = absi(data[q] - r) < 20 and absi(data[q + 1] - g) < 20 and absi(data[q + 2] - b) < 20
			var wt := (1.0 if flat else 0.35) * (float(a) / 255.0 if alpha_mode else 1.0)
			var bin := _bin_of(r, g, b)
			pix[i] = bin
			weight[bin] += wt
			sums[bin * 3] += wt * r
			sums[bin * 3 + 1] += wt * g
			sums[bin * 3 + 2] += wt * b
			total += wt
	var occupied := PackedInt32Array()
	var lab := {}
	var color := {}
	var count := {}
	for bin in 32768:
		if weight[bin] > 0.0:
			occupied.append(bin)
			var c := Color(sums[bin * 3] / weight[bin] / 255.0, sums[bin * 3 + 1] / weight[bin] / 255.0, sums[bin * 3 + 2] / weight[bin] / 255.0)
			color[bin] = c
			lab[bin] = oklab(c)
	for i in n:
		if pix[i] >= 0:
			count[pix[i]] = count.get(pix[i], 0) + 1
	for bin in count:
		if not color.has(bin):
			var c := Color(float((bin >> 10) & 31) / 31.0, float((bin >> 5) & 31) / 31.0, float(bin & 31) / 31.0)
			color[bin] = c
			lab[bin] = oklab(c)
			occupied.append(bin)
	return {"weight": weight, "occupied": occupied, "lab": lab, "color": color, "pix": pix, "total": total, "count": count}


static func _cluster(bins: Dictionary) -> Array:
	var order: Array = Array(bins["occupied"])
	var weight: PackedFloat32Array = bins["weight"]
	order.sort_custom(func(a, b): return weight[a] > weight[b] or (weight[a] == weight[b] and a < b))
	var centers: Array = []
	var masses: Array = []
	for b in order:
		var wt := weight[b]
		if wt <= 0.0:
			continue
		var v: Vector3 = bins["lab"][b]
		var best := -1
		var best_d := INF
		for k in centers.size():
			var d := v.distance_to(centers[k])
			if d < best_d:
				best_d = d
				best = k
		if best >= 0 and (best_d < CLUSTER_RADIUS or centers.size() >= MAX_CLUSTERS):
			var m: float = masses[best]
			centers[best] = (centers[best] * m + v * wt) / (m + wt)
			masses[best] = m + wt
		else:
			centers.append(v)
			masses.append(wt)
	for it in 3:
		var acc: Array = []
		var mass: Array = []
		for k in centers.size():
			acc.append(Vector3.ZERO)
			mass.append(0.0)
		for b in order:
			var wt := weight[b]
			if wt <= 0.0:
				continue
			var v: Vector3 = bins["lab"][b]
			var k := _nearest_center(centers, v)
			acc[k] += v * wt
			mass[k] += wt
		var kept: Array = []
		for k in centers.size():
			if mass[k] > 0.0:
				kept.append(acc[k] / mass[k])
		centers = kept
	var total: float = bins["total"]
	var changed := true
	while changed and centers.size() > 1:
		changed = false
		var mass := PackedFloat32Array()
		mass.resize(centers.size())
		for b in order:
			mass[_nearest_center(centers, bins["lab"][b])] += weight[b]
		var worst := -1
		for k in centers.size():
			if mass[k] < TINY_SHARE * total and (worst < 0 or mass[k] < mass[worst]):
				worst = k
		if worst >= 0:
			centers.remove_at(worst)
			changed = true
	var out: Array = []
	for c in centers:
		out.append({"lab": c})
	return out


static func _nearest_center(centers: Array, v: Vector3) -> int:
	var best := 0
	var best_d := INF
	for k in centers.size():
		var d := v.distance_squared_to(centers[k])
		if d < best_d:
			best_d = d
			best = k
	return best


static func _nearest(clusters: Array, v: Vector3) -> int:
	var best := 0
	var best_d := INF
	for k in clusters.size():
		var d := v.distance_squared_to(clusters[k]["lab"])
		if d < best_d:
			best_d = d
			best = k
	return best


static func _recount(clusters: Array, labels: PackedInt32Array, bins: Dictionary) -> void:
	var weight: PackedFloat32Array = bins["weight"]
	var acc: Array = []
	var mass: Array = []
	var pixels: Array = []
	for k in clusters.size():
		acc.append(Vector3.ZERO)
		mass.append(0.0)
		pixels.append(0)
	for b in bins["occupied"]:
		var wt := weight[b]
		if wt <= 0.0:
			continue
		var k := _nearest(clusters, bins["lab"][b])
		var c: Color = bins["color"][b]
		acc[k] += Vector3(c.r, c.g, c.b) * wt
		mass[k] += wt
	var visible := 0
	for i in labels.size():
		if labels[i] >= 0:
			pixels[labels[i]] += 1
			visible += 1
	for k in clusters.size():
		var cl: Dictionary = clusters[k]
		var rgb: Vector3 = acc[k] / mass[k] if mass[k] > 0.0 else Vector3.ZERO
		cl["color"] = Color(rgb.x, rgb.y, rgb.z)
		cl["lab"] = oklab(cl["color"])
		cl["pixels"] = pixels[k]
		cl["share"] = float(pixels[k]) / float(maxi(visible, 1))
		cl["chroma"] = Vector2(cl["lab"].y, cl["lab"].z).length()
		cl["hue"] = fposmod(rad_to_deg(atan2(cl["lab"].z, cl["lab"].y)), 360.0)


static func _components(labels: PackedInt32Array, w: int, h: int, k: int) -> Dictionary:
	var n := w * h
	var comp := PackedInt32Array()
	comp.resize(n)
	comp.fill(-1)
	var sizes := PackedInt32Array()
	var owner := PackedInt32Array()
	var border := PackedByteArray()
	var boxes: Array = []
	var stack := PackedInt32Array()
	for start in n:
		if comp[start] >= 0 or labels[start] < 0:
			continue
		var id := sizes.size()
		var lab := labels[start]
		var size := 0
		var touches := 0
		var x0 := w
		var y0 := h
		var x1 := -1
		var y1 := -1
		stack.resize(0)
		stack.append(start)
		comp[start] = id
		while not stack.is_empty():
			var i := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			size += 1
			var x := i % w
			var y := i / w
			x0 = mini(x0, x)
			y0 = mini(y0, y)
			x1 = maxi(x1, x)
			y1 = maxi(y1, y)
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				touches = 1
			if x > 0 and comp[i - 1] < 0 and labels[i - 1] == lab:
				comp[i - 1] = id
				stack.append(i - 1)
			if x < w - 1 and comp[i + 1] < 0 and labels[i + 1] == lab:
				comp[i + 1] = id
				stack.append(i + 1)
			if y > 0 and comp[i - w] < 0 and labels[i - w] == lab:
				comp[i - w] = id
				stack.append(i - w)
			if y < h - 1 and comp[i + w] < 0 and labels[i + w] == lab:
				comp[i + w] = id
				stack.append(i + w)
		sizes.append(size)
		owner.append(lab)
		border.append(touches)
		boxes.append(Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1))
	return {"comp": comp, "sizes": sizes, "owner": owner, "border": border, "boxes": boxes}


static func _cluster_shapes(clusters: Array, comps: Dictionary, npx: int, w: int, h: int) -> void:
	var per: Array = []
	for k in clusters.size():
		per.append([])
	var sizes: PackedInt32Array = comps["sizes"]
	var owner: PackedInt32Array = comps["owner"]
	var boxes: Array = comps["boxes"]
	for c in sizes.size():
		per[owner[c]].append(c)
	var min_piece := maxi(2, int(round(float(npx) * 0.00004)))
	for k in clusters.size():
		var cl: Dictionary = clusters[k]
		var largest := 0
		var largest_box := Rect2i()
		var pieces := 0
		var where := Vector2.ZERO
		var mass := 0.0
		var spread_min := Vector2(INF, INF)
		var spread_max := Vector2(-INF, -INF)
		for c in per[k]:
			if sizes[c] > largest:
				largest = sizes[c]
				largest_box = boxes[c]
			if sizes[c] >= min_piece:
				pieces += 1
				var center := Vector2(boxes[c].get_center())
				where += center * float(sizes[c])
				mass += float(sizes[c])
				spread_min = spread_min.min(center)
				spread_max = spread_max.max(center)
		cl["largest"] = float(largest) / float(maxi(npx, 1))
		cl["largest_box"] = largest_box
		cl["pieces"] = pieces
		cl["center"] = [snappedf(where.x / mass / float(w), 0.01), snappedf(where.y / mass / float(h), 0.01)] if mass > 0.0 else [0.5, 0.5]
		cl["spread"] = snappedf(maxf((spread_max.x - spread_min.x) / float(w), (spread_max.y - spread_min.y) / float(h)), 0.01) if pieces > 1 else 0.0


static func _classify(clusters: Array, alpha_mode: bool, given: Array) -> void:
	for cl in clusters:
		cl["background"] = false
	if not given.is_empty():
		for cl in clusters:
			for c in given:
				if (cl["lab"] as Vector3).distance_to(oklab(c)) < BG_FAMILY:
					cl["background"] = true
		return
	if alpha_mode:
		return
	var any := false
	for cl in clusters:
		if cl["share"] >= BG_SHARE or cl["largest"] >= BG_PIECE:
			cl["background"] = true
			any = true
	if not any:
		var top: Dictionary = clusters[0]
		for cl in clusters:
			if cl["share"] > top["share"]:
				top = cl
		top["background"] = true
	var seeds: Array = clusters.filter(func(c): return c["background"])
	for cl in clusters:
		if cl["background"] or cl["share"] < 0.002:
			continue
		for sd in seeds:
			if _same_family(cl, sd):
				cl["background"] = true
				break


static func _same_family(a: Dictionary, b: Dictionary) -> bool:
	if b["chroma"] < 0.04:
		return a["chroma"] < 0.04 and absf(a["lab"].x - b["lab"].x) <= 0.25
	if a["chroma"] < 0.06 or absf(a["chroma"] - b["chroma"]) > 0.08:
		return false
	return absf(angle_difference(deg_to_rad(a["hue"]), deg_to_rad(b["hue"]))) <= deg_to_rad(BG_HUE)


static func _rank(clusters: Array, focused: bool = false) -> void:
	var bg: Array = clusters.filter(func(c): return c["background"])
	var big: Array = clusters.duplicate()
	big.sort_custom(func(a, b): return a["share"] > b["share"])
	for cl in clusters:
		var v: Vector3 = cl["lab"]
		var d_bg := 1.0
		for b in bg:
			d_bg = minf(d_bg, v.distance_to(b["lab"]))
		cl["distance_from_background"] = snappedf(d_bg, 0.001)
		if cl["background"]:
			cl["score"] = 0.0
			continue
		var vivid: float = cl["chroma"] * 2.5 + maxf(0.0, v.x - 0.7) * (2.0 if cl["chroma"] >= 0.02 else 1.0)
		var share: float = cl["share"]
		var rare := (1.0 if share <= 0.08 else clampf(1.0 - (share - 0.08) / 0.2, 0.0, 1.0)) * (1.0 - 0.5 * clampf((float(cl["largest"]) - 0.01) / 0.03, 0.0, 1.0))
		var seen := clampf(share / 0.004, 0.0, 1.0)
		var repeated := (0.6 + 0.4 * clampf(float(cl["pieces"] - 1) / 3.0, 0.0, 1.0)) * (0.5 + 0.5 * clampf(cl["spread"] / 0.3, 0.0, 1.0))
		var mix := 1.0
		for i in big.size():
			var a: Dictionary = big[i]
			if a == cl or a["share"] <= share:
				continue
			for j in range(i + 1, big.size()):
				var b: Dictionary = big[j]
				if b == cl or b["share"] <= share:
					continue
				if _segment_distance(v, a["lab"], b["lab"]) < 0.025:
					mix = 0.35
		var dark := 1.0 if v.x >= 0.45 else (0.4 if v.x >= 0.35 else 0.15)
		var presence := 0.6 + 0.4 * clampf(share / 0.03, 0.0, 1.0)
		if focused:
			rare = 1.0
			repeated = 1.0
			presence = clampf(share / 0.08, 0.15, 1.0)
		var shine := 1.6 if cl.get("glows", false) else 1.0
		cl["mixed"] = mix < 1.0
		cl["score"] = snappedf(d_bg * (0.3 + vivid) * rare * seen * repeated * presence * shine * mix * dark, 0.0001)


static func _segment_distance(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 <= 0.000001:
		return p.distance_to(a)
	var t := (p - a).dot(ab) / len2
	if t <= 0.05 or t >= 0.95:
		return INF
	return p.distance_to(a + ab * t)


static func _sprites(subject: PackedByteArray, labels: PackedInt32Array, w: int, h: int, k: int) -> Array:
	var n := w * h
	var seen := PackedByteArray()
	seen.resize(n)
	var out: Array = []
	var stack := PackedInt32Array()
	for start in n:
		if seen[start] == 1 or subject[start] == 0:
			continue
		var members := PackedInt32Array()
		stack.resize(0)
		stack.append(start)
		seen[start] = 1
		while not stack.is_empty():
			var i := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			members.append(i)
			var x := i % w
			var y := i / w
			if x > 0 and seen[i - 1] == 0 and subject[i - 1] == 1:
				seen[i - 1] = 1
				stack.append(i - 1)
			if x < w - 1 and seen[i + 1] == 0 and subject[i + 1] == 1:
				seen[i + 1] = 1
				stack.append(i + 1)
			if y > 0 and seen[i - w] == 0 and subject[i - w] == 1:
				seen[i - w] = 1
				stack.append(i - w)
			if y < h - 1 and seen[i + w] == 0 and subject[i + w] == 1:
				seen[i + w] = 1
				stack.append(i + w)
		if members.size() >= MIN_SPRITE:
			out.append(members)
	return out


static func _palette_report(clusters: Array) -> Dictionary:
	var bg: Array = []
	var accents: Array = []
	var all: Array = []
	for cl in clusters:
		var entry := {
			"color": hex(cl["color"]), "name": color_name(cl["color"]), "share": snappedf(cl["share"], 0.0001),
			"pieces": cl["pieces"], "largest_piece": snappedf(cl["largest"], 0.0001), "center": cl["center"],
			"spread": cl["spread"], "lightness": snappedf(cl["lab"].x, 0.001), "chroma": snappedf(cl["chroma"], 0.001),
			"hue": int(round(cl["hue"])), "background": cl["background"], "score": cl["score"],
			"distance_from_background": cl["distance_from_background"], "glows": cl.get("glows", false),
			"box": cl.get("box", []),
		}
		all.append(entry)
		if cl["background"]:
			bg.append(entry)
		elif cl["score"] > 0.0 and not cl.get("mixed", false) and not cl.get("outline", false):
			accents.append(entry)
	bg.sort_custom(func(a, b): return a["share"] > b["share"])
	accents.sort_custom(func(a, b): return a["score"] > b["score"])
	all.sort_custom(func(a, b): return a["share"] > b["share"])
	return {"background": bg, "accents": accents.slice(0, 8), "clusters": all}


static func _ground_lightness(clusters: Array) -> float:
	var sum := 0.0
	var weight := 0.0
	for cl in clusters:
		if cl.get("background", false):
			sum += (cl["lab"] as Vector3).x * float(cl["share"])
			weight += float(cl["share"])
	return sum / weight if weight > 0.0 else -1.0


static func _outline(data: PackedByteArray, labels: PackedInt32Array, subject: PackedByteArray, lum: PackedFloat32Array, sprites: Array, clusters: Array, w: int, h: int, grid: Dictionary, work: Dictionary) -> Dictionary:
	var out := {"found": false, "color": "", "width": 0, "unit": "art pixels" if work["art"] else "pixels", "share_of_shapes": 0.0, "shapes": sprites.size()}
	var ridge_cols: Array = []
	var ridge_l: Array = []
	var width_votes := [0, 0, 0, 0]
	for axis in 2:
		var step := 1 if axis == 0 else w
		var len_a := w if axis == 0 else h
		var len_b := h if axis == 0 else w
		for b in len_b:
			for a in range(1, len_a - 1):
				var i := (b * w + a) if axis == 0 else (a * w + b)
				if labels[i] < 0 or subject[i] == 0 or data[i * 4 + 3] < 128:
					continue
				var li := lum[i]
				var lp := lum[i - step]
				if lp < li + RIDGE_MARGIN and data[(i - step) * 4 + 3] >= 128:
					continue
				for wd in range(1, 4):
					if a + wd >= len_a:
						break
					var j := i + wd * step
					var lj := lum[j]
					if lj >= li + RIDGE_MARGIN or data[j * 4 + 3] < 128:
						var edge_ok := subject[i - step] == 1 or subject[j] == 1 or labels[i - step] != labels[j]
						if edge_ok:
							width_votes[wd] += 1
							for q in wd:
								var o := (i + q * step) * 4
								ridge_cols.append(Color8(data[o], data[o + 1], data[o + 2]))
								ridge_l.append(lum[i + q * step])
						break
					if absf(lj - li) > RIDGE_MARGIN * 0.75:
						break
	if ridge_cols.size() < maxi(4, sprites.size()) or sprites.is_empty():
		out["ridges"] = ridge_cols.size()
		return out
	var order := range(ridge_cols.size())
	order.sort_custom(func(a, b): return ridge_l[a] < ridge_l[b])
	var dark: Array = []
	for k in maxi(1, order.size() / 2):
		dark.append(ridge_cols[order[k]])
	var ink := _median_color(dark)
	var ink_lab := oklab(ink)
	var ground := _ground_lightness(clusters)
	if ground >= 0.0 and ink_lab.x > ground + OUTLINE_GROUND:
		out["color"] = hex(ink)
		out["name"] = color_name(ink)
		out["lighter_than_ground"] = true
		return out
	var lined := 0
	var counted := 0
	var widths: Array = []
	for members in sprites:
		var mask := {}
		for i in members:
			mask[i] = true
		var edge := 0
		var inked := 0
		for i in members:
			var x: int = i % w
			var y: int = i / w
			var dirs: Array = []
			if x == 0 or not mask.has(i - 1):
				dirs.append(1)
			if x == w - 1 or not mask.has(i + 1):
				dirs.append(-1)
			if y == 0 or not mask.has(i - w):
				dirs.append(w)
			if y == h - 1 or not mask.has(i + w):
				dirs.append(-w)
			if dirs.is_empty():
				continue
			edge += 1
			var o: int = i * 4
			var c := Color8(data[o], data[o + 1], data[o + 2])
			if oklab(c).distance_to(ink_lab) <= OUTLINE_MATCH:
				inked += 1
				var d: int = dirs[0]
				var run := 1
				var j: int = i + d
				while run < 6 and j >= 0 and j < w * h and mask.has(j):
					var q: int = j * 4
					if oklab(Color8(data[q], data[q + 1], data[q + 2])).distance_to(ink_lab) > OUTLINE_MATCH:
						break
					run += 1
					j += d
				widths.append(run)
		if edge >= 4:
			counted += 1
			if float(inked) / float(edge) >= 0.45:
				lined += 1
	var share := float(lined) / float(maxi(counted, 1))
	out["share_of_shapes"] = snappedf(share, 0.01)
	out["shapes"] = counted
	out["color"] = hex(ink)
	out["name"] = color_name(ink)
	out["ridges"] = ridge_cols.size()
	if widths.is_empty() or share < 0.3 or counted < 1:
		return out
	widths.sort()
	var width: int = widths[widths.size() / 2]
	out["found"] = true
	out["width"] = width
	if work["art"]:
		out["width_screen_pixels"] = snappedf(width * float(grid["pixel"]), 0.1)
	else:
		out["width_screen_pixels"] = snappedf(width / float(work["scale"]), 0.1)
	return out


static func _median_color(cols: Array) -> Color:
	if cols.is_empty():
		return Color.BLACK
	var rs: Array = []
	var gs: Array = []
	var bs: Array = []
	for c in cols:
		rs.append(c.r)
		gs.append(c.g)
		bs.append(c.b)
	rs.sort()
	gs.sort()
	bs.sort()
	var m := cols.size() / 2
	return Color(rs[m], gs[m], bs[m])


static func edges(img: Image, lut: PackedInt32Array, bins: Dictionary, clusters: Array, frame_w: int, alpha_mode: bool, crop: Rect2i = Rect2i()) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var widths: Array = []
	var weights: Array = []
	var lines := 120
	for axis in 2:
		var count := mini(lines, h if axis == 0 else w)
		for k in count:
			var start := 0
			var stride := 0
			var n := 0
			if axis == 0:
				var y := int((float(k) + 0.5) * float(h) / float(count))
				start = y * w * 4
				stride = 4
				n = w
			else:
				var x := int((float(k) + 0.5) * float(w) / float(count))
				start = x * 4
				stride = w * 4
				n = h
			_transitions(data, start, stride, n, lut, bins, clusters, alpha_mode, widths, weights)
	var out := {"measured": false, "transitions": widths.size(), "hardness": 0.0, "width": 0.0, "scale": "pixels of the frame shown %d pixels wide" % int(EDGE_SCALE)}
	if widths.size() < 8:
		return out
	var order := range(widths.size())
	order.sort_custom(func(a, b): return widths[a] < widths[b])
	var total := 0.0
	for wt in weights:
		total += wt
	var acc := 0.0
	var median := 0.0
	for k in order:
		acc += weights[k]
		if acc >= total * 0.5:
			median = widths[k]
			break
	var norm := median * EDGE_SCALE / float(maxi(frame_w, 1))
	out["measured"] = true
	out["width"] = snappedf(norm, 0.01)
	out["hardness"] = snappedf(hardness_of(norm), 0.01)
	return out


static func hardness_of(width: float) -> float:
	return clampf(1.0 - (width - 1.0) / 7.0, 0.0, 1.0)


static func _subject_at(data: PackedByteArray, o: int, lut: PackedInt32Array, bins: Dictionary, clusters: Array, alpha_mode: bool) -> bool:
	if data[o + 3] < 26:
		return false
	var b := _bin_of(data[o], data[o + 1], data[o + 2])
	var k := lut[b]
	if k < 0:
		var c := Color8(data[o], data[o + 1], data[o + 2])
		k = _nearest(clusters, oklab(c))
		lut[b] = k
	return not clusters[k]["background"]


static func _transitions(data: PackedByteArray, start: int, stride: int, n: int, lut: PackedInt32Array, bins: Dictionary, clusters: Array, alpha_mode: bool, widths: Array, weights: Array) -> void:
	if n < 4:
		return
	var dv: Array = []
	var dm := PackedFloat32Array()
	dm.resize(n - 1)
	for i in n - 1:
		var o := start + i * stride
		var q := o + stride
		var a0 := float(data[o + 3]) / 255.0 if alpha_mode else 1.0
		var a1 := float(data[q + 3]) / 255.0 if alpha_mode else 1.0
		var v := Vector4(
			float(data[q]) * a1 - float(data[o]) * a0, float(data[q + 1]) * a1 - float(data[o + 1]) * a0,
			float(data[q + 2]) * a1 - float(data[o + 2]) * a0, (a1 - a0) * 255.0) / 255.0
		dv.append(v)
		dm[i] = v.length()
	var i := 0
	while i < n - 1:
		if dm[i] < 0.02:
			i += 1
			continue
		var s := i
		var e := i
		var sum: float = dm[i]
		while e + 1 < n - 1 and dm[e + 1] >= 0.02 and (dv[e + 1] as Vector4).dot(dv[e]) > 0.0:
			e += 1
			sum += dm[e]
		i = e + 1
		if sum < 0.25:
			continue
		var before := start + s * stride
		var after := start + (e + 1) * stride
		if not (_subject_at(data, before, lut, bins, clusters, alpha_mode) or _subject_at(data, after, lut, bins, clusters, alpha_mode)):
			continue
		var lo := -1.0
		var hi := -1.0
		var acc := 0.0
		for k in range(s, e + 1):
			var nxt: float = acc + dm[k]
			if lo < 0.0 and nxt >= sum * 0.1:
				lo = float(k - s) + (sum * 0.1 - acc) / dm[k]
			if hi < 0.0 and nxt >= sum * 0.9:
				hi = float(k - s) + (sum * 0.9 - acc) / dm[k]
			acc = nxt
		widths.append(maxf(hi - lo, 0.0))
		weights.append(sum)


static func _glow(lum: PackedFloat32Array, data: PackedByteArray, w: int, h: int, work: Dictionary, frame_w: int) -> Dictionary:
	var n := w * h
	var sorted := lum.duplicate()
	sorted.sort()
	var top := maxf(0.6, sorted[clampi(int(float(n) * 0.97), 0, n - 1)] - 0.01)
	var bright := PackedByteArray()
	bright.resize(n)
	for i in n:
		bright[i] = 1 if lum[i] >= top else 0
	var seen := PackedByteArray()
	seen.resize(n)
	var blobs: Array = []
	var stack := PackedInt32Array()
	var cap := maxi(4, int(float(n) * 0.03))
	for start in n:
		if bright[start] == 0 or seen[start] == 1:
			continue
		var members := PackedInt32Array()
		var cx := 0.0
		var cy := 0.0
		var level := 0.0
		stack.resize(0)
		stack.append(start)
		seen[start] = 1
		while not stack.is_empty():
			var i := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			members.append(i)
			var x := i % w
			var y := i / w
			cx += x
			cy += y
			level += lum[i]
			if x > 0 and bright[i - 1] == 1 and seen[i - 1] == 0:
				seen[i - 1] = 1
				stack.append(i - 1)
			if x < w - 1 and bright[i + 1] == 1 and seen[i + 1] == 0:
				seen[i + 1] = 1
				stack.append(i + 1)
			if y > 0 and bright[i - w] == 1 and seen[i - w] == 0:
				seen[i - w] = 1
				stack.append(i - w)
			if y < h - 1 and bright[i + w] == 1 and seen[i + w] == 0:
				seen[i + w] = 1
				stack.append(i + w)
		var size := members.size()
		if size >= 3 and size <= cap:
			blobs.append({"members": members, "size": size, "x": cx / size, "y": cy / size, "level": level / size})
	blobs.sort_custom(func(a, b): return a["level"] * sqrt(a["size"]) > b["level"] * sqrt(b["size"]))
	blobs = blobs.slice(0, 40)
	var mask := PackedByteArray()
	mask.resize(n)
	var halos := 0
	var tested := 0
	var reach: Array = []
	var hot: Array = []
	for b in blobs:
		var rho := sqrt(float(b["size"]) / PI)
		var near := _ring(lum, bright, w, h, b["x"], b["y"], rho + 2.0, rho * 2.0 + 3.0)
		var far := _ring(lum, bright, w, h, b["x"], b["y"], rho * 3.0 + 5.0, rho * 4.0 + 8.0)
		if near < 0.0 or far < 0.0:
			continue
		tested += 1
		var rise := near - far
		if rise >= 0.025 and float(b["level"]) - far > 0.08:
			halos += 1
			for i in b["members"]:
				mask[i] = 1
				hot.append(i)
			var steps := 0.0
			var r := rho + 1.0
			var half := far + rise * 0.5
			while r < rho * 4.0 + 8.0:
				var v := _ring(lum, bright, w, h, b["x"], b["y"], r, r + 1.0)
				if v >= 0.0 and v < half:
					break
				r += 1.0
				steps += 1.0
			reach.append(steps + 1.0)
	var out := {"found": false, "shapes": tested, "with_halo": halos, "reach": 0.0, "unit": "art pixels" if work["art"] else "pixels", "mask": mask}
	if halos >= 1 and float(halos) / float(maxi(tested, 1)) >= 0.25:
		out["found"] = true
		reach.sort()
		out["reach"] = reach[reach.size() / 2]
		out["reach_fraction_of_width"] = snappedf(float(out["reach"]) / float(work["scale"]) / float(maxi(frame_w, 1)), 0.0001)
		hot.sort_custom(func(a, b): return lum[a] > lum[b])
		var acc := Vector3.ZERO
		var take := maxi(1, hot.size() / 4)
		for k in take:
			var o: int = hot[k] * 4
			acc += Vector3(data[o], data[o + 1], data[o + 2]) / 255.0
		acc /= float(take)
		out["core"] = hex(Color(acc.x, acc.y, acc.z))
	else:
		mask.fill(0)
		out["mask"] = mask
	return out


static func _box_mean(v: PackedFloat32Array, w: int, h: int, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(w * h)
	var out := PackedFloat32Array()
	out.resize(w * h)
	for y in h:
		var row := y * w
		var acc := 0.0
		var cnt := 0
		for x in mini(r, w):
			acc += v[row + x]
			cnt += 1
		for x in w:
			if x + r < w:
				acc += v[row + x + r]
				cnt += 1
			if x - r - 1 >= 0:
				acc -= v[row + x - r - 1]
				cnt -= 1
			tmp[row + x] = acc / float(cnt)
	for x in w:
		var acc := 0.0
		var cnt := 0
		for y in mini(r, h):
			acc += tmp[y * w + x]
			cnt += 1
		for y in h:
			if y + r < h:
				acc += tmp[(y + r) * w + x]
				cnt += 1
			if y - r - 1 >= 0:
				acc -= tmp[(y - r - 1) * w + x]
				cnt -= 1
			out[y * w + x] = acc / float(cnt)
	return out


static func _ring(lum: PackedFloat32Array, bright: PackedByteArray, w: int, h: int, cx: float, cy: float, r0: float, r1: float) -> float:
	var acc := 0.0
	var count := 0
	var r := r0
	while r <= r1:
		for k in 16:
			var a := TAU * float(k) / 16.0
			var x := int(round(cx + cos(a) * r))
			var y := int(round(cy + sin(a) * r))
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			var i := y * w + x
			if bright[i] == 1:
				continue
			acc += lum[i]
			count += 1
		r += 1.0
	return acc / float(count) if count >= 6 else -1.0


static func _color_count(clusters: Array, sprites: Array, labels: PackedInt32Array, npx: int) -> Dictionary:
	var main := 0
	for cl in clusters:
		if cl["share"] >= 0.004:
			main += 1
	var per: Array = []
	for members in sprites:
		if members.size() < 12 or members.size() > npx / 50:
			continue
		var counts := {}
		for i in members:
			counts[labels[i]] = counts.get(labels[i], 0) + 1
		var used := 0
		for k in counts:
			if float(counts[k]) >= 0.06 * float(members.size()):
				used += 1
		per.append(used)
	var out := {"main": main, "clusters": clusters.size(), "small_shapes": per.size(), "per_shape": 0}
	if not per.is_empty():
		per.sort()
		out["per_shape"] = per[per.size() / 2]
	return out


static func _roles(clusters: Array, outline: Dictionary, glow: Dictionary) -> Dictionary:
	var bg: Array = clusters.filter(func(c): return c["background"])
	bg.sort_custom(func(a, b): return a["share"] > b["share"])
	var acc: Array = clusters.filter(func(c): return not c["background"] and c["score"] > 0.0 and not c.get("mixed", false) and not c.get("outline", false))
	acc.sort_custom(func(a, b): return a["score"] > b["score"])
	var roles := {}
	if not bg.is_empty():
		roles["background"] = _role(bg[0], "the largest flat color: %d%% of the picture" % int(round(bg[0]["share"] * 100.0)))
		var shade = null
		for cl in clusters:
			if cl == bg[0] or cl["lab"].x >= bg[0]["lab"].x - 0.08 or cl["share"] < 0.01:
				continue
			if outline.get("found", false) and (cl["lab"] as Vector3).distance_to(oklab(Color(outline["color"]))) <= OUTLINE_MATCH:
				continue
			var hue_gap := absf(angle_difference(deg_to_rad(cl["hue"]), deg_to_rad(bg[0]["hue"])))
			if hue_gap > deg_to_rad(40.0) and cl["chroma"] > 0.03:
				continue
			if shade == null or cl["share"] > shade["share"]:
				shade = cl
		if shade != null:
			roles["shadow"] = _role(shade, "a darker %s next to the background: %s of the picture" % [color_name(shade["color"]), _pct(shade["share"])])
	if outline.get("found", false):
		roles["outline"] = {"color": outline["color"], "name": outline.get("name", ""), "from": "the dark line round %d%% of the shapes" % int(round(outline["share_of_shapes"] * 100.0))}
	var chromatic: Array = acc.filter(func(c): return c["chroma"] >= 0.02 and c["lab"].x >= 0.4)
	if chromatic.is_empty():
		chromatic = acc.duplicate()
	var picks: Array = []
	for c in chromatic:
		if picks.size() >= 3:
			break
		var distinct := true
		for q in picks:
			if absf(angle_difference(deg_to_rad(c["hue"]), deg_to_rad(q["hue"]))) < deg_to_rad(30.0) and absf(c["lab"].x - q["lab"].x) < 0.15:
				distinct = false
		if distinct:
			picks.append(c)
	for c in chromatic:
		if picks.size() >= 3:
			break
		if not picks.has(c):
			picks.append(c)
	var names := ["primary", "secondary", "accent"]
	for k in picks.size():
		var c: Dictionary = picks[k]
		roles[names[k]] = _role(c, "color %d by how much it stands out from the background%s: %s of the picture in %d shapes" % [k + 1, ", and it glows" if c.get("glows", false) else "", _pct(c["share"]), c["pieces"]])
	if glow.get("core", "") != "":
		roles["core"] = {"color": glow["core"], "name": color_name(Color(glow["core"])), "from": "the brightest pixels of the %d shapes with a halo" % glow["with_halo"]}
	else:
		var core_c = null
		for c in acc.slice(0, 6):
			if c["lab"].x >= 0.8 and (core_c == null or c["lab"].x > core_c["lab"].x):
				core_c = c
		if core_c != null:
			roles["core"] = _role(core_c, "the lightest of the leading colors: %s of the picture in %d shapes" % [_pct(core_c["share"]), core_c["pieces"]])
		elif roles.has("primary"):
			var light := Color(roles["primary"]["color"]).lerp(Color.WHITE, 0.6)
			roles["core"] = {"color": hex(light), "name": color_name(light), "from": "guessed: the primary mixed 60% toward white (no light color stands out)", "guessed": true}
	return roles


static func _role(cl: Dictionary, why: String) -> Dictionary:
	return {"color": hex(cl["color"]), "name": color_name(cl["color"]), "share": snappedf(cl["share"], 0.0001), "center": cl["center"], "from": why}


static func _pct(x: float) -> String:
	if x < 0.01:
		return "%.1f%%" % (x * 100.0)
	return "%d%%" % int(round(x * 100.0))


static func hex(c: Color) -> String:
	return "#" + Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0)).to_html(false)


static func color_name(c: Color) -> String:
	var lab := oklab(c)
	var chroma := Vector2(lab.y, lab.z).length()
	var light := lab.x
	if chroma < 0.02 or (chroma < 0.035 and light > 0.25 and light < 0.86):
		if light > 0.92:
			return "white"
		if light < 0.25:
			return "black"
		return "light gray" if light > 0.7 else ("dark gray" if light < 0.45 else "gray")
	var hue := fposmod(rad_to_deg(atan2(lab.z, lab.y)), 360.0)
	var base := "pink"
	for entry in HUE_NAMES:
		if hue < entry[0]:
			base = entry[1]
			break
	if base == "red" and light > 0.75 and chroma < 0.12:
		base = "pink"
	if base == "cyan" and light < 0.6:
		base = "teal"
	if base == "green" and hue >= 155.0 and light < 0.55:
		base = "teal"
	var tone := ""
	if light > 0.86 and chroma < 0.09:
		tone = "pale "
	elif light < 0.42:
		tone = "dark "
	elif chroma < 0.06:
		tone = "grayish "
	return tone + base


static func summary_lines(r: Dictionary, name: String) -> Array:
	var lines: Array = []
	var where := "%dx%d" % [r["size"][0], r["size"][1]]
	if r.has("crop"):
		where = "the region %d,%d,%d,%d (%dx%d) of a %dx%d picture" % [r["crop"][0], r["crop"][1], r["crop"][2], r["crop"][3], r["crop"][2], r["crop"][3], r["frame_size"][0], r["frame_size"][1]]
	lines.append("%s%s" % [(name + ": ") if name != "" else "", where])
	var pal: Dictionary = r["palette"]
	if not r["alpha"]:
		var bg := PackedStringArray()
		for e in pal["background"].slice(0, 3):
			bg.append("%s %s (%s)" % [e["color"], e["name"], _pct(e["share"])])
		lines.append("Background, what effects are drawn over: %s." % (", ".join(bg) if not bg.is_empty() else "none found"))
	var acc := PackedStringArray()
	for e in pal["accents"].slice(0, 5):
		acc.append("%s %s (%s, %d shapes)" % [e["color"], e["name"], _pct(e["share"]), e["pieces"]])
	lines.append("%s %s." % ["Colors, by how much they stand out:" if not r["alpha"] else "Colors:", ", ".join(acc) if not acc.is_empty() else "none found"])
	var roles: Dictionary = r["roles"]
	var rl := PackedStringArray()
	for k in ["core", "primary", "secondary", "accent", "outline", "shadow", "background"]:
		if roles.has(k):
			rl.append("%s %s" % [k, roles[k]["color"]])
	lines.append("Suggested roles: %s." % ", ".join(rl))
	var g: Dictionary = r["pixel_grid"]
	if g["found"]:
		lines.append("Pixel art: one art pixel is %s pixels of this picture (1/%s of the frame's width), confidence %s." % [_num(g["pixel"]), _num(round(g["art_width"])), _num(g["confidence"])])
	else:
		lines.append("No pixel grid found (confidence %s): the art is smooth, or its pixels are under 2 screen pixels." % _num(g["confidence"]))
	var o: Dictionary = r["outline"]
	if o["found"]:
		lines.append("Outlines: yes, %s %s, %s %s wide, round %d%% of the shapes." % [o["color"], o.get("name", ""), _num(o["width"]), o["unit"].trim_suffix("s") if int(o["width"]) == 1 else o["unit"], int(round(o["share_of_shapes"] * 100.0))])
	else:
		lines.append("Outlines: none found (a dark line round %d%% of the %d shapes)." % [int(round(o["share_of_shapes"] * 100.0)), o["shapes"]])
	var e: Dictionary = r["edges"]
	if e["measured"]:
		var word := "hard" if e["hardness"] >= 0.75 else ("soft" if e["hardness"] <= 0.35 else "medium")
		lines.append("Edges on the %s: %s, edge_hardness %s (edges %s pixels wide at a %d-pixel-wide frame)." % ["effect" if r["alpha"] else "accents", word, _num(e["hardness"]), _num(e["width"]), int(EDGE_SCALE)])
	else:
		lines.append("Edges: too few to measure.")
	var gl: Dictionary = r["glow"]
	if gl["found"]:
		lines.append("Glow: soft halos round %d of %d small bright shapes, reaching about %s %s." % [gl["with_halo"], gl["shapes"], _num(gl["reach"]), gl["unit"]])
	else:
		lines.append("Glow: none found round %d small bright shapes." % gl["shapes"])
	var cc: Dictionary = r["colors"]
	if int(cc["per_shape"]) > 0:
		lines.append("Colors: %d main colors (each at least 0.4%% of the picture); a small shape uses about %d (the middle of %d shapes)." % [cc["main"], cc["per_shape"], cc["small_shapes"]])
	else:
		lines.append("Colors: %d main colors (each at least 0.4%% of the picture)." % cc["main"])
	lines.append("Not read: shapes, and timing (a still has none). Compare silhouettes by eye on the comparison sheet.")
	return lines


static func _num(x) -> String:
	var f := float(x)
	if is_equal_approx(f, round(f)):
		return str(int(round(f)))
	return str(snappedf(f, 0.01))
