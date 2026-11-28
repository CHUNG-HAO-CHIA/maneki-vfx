extends RefCounted

const HIT := 0.40


static func make(opts: Dictionary = {}) -> Dictionary:
	var fps: float = float(opts.get("fps", 60.0))
	var draw: float = float(opts.get("draw", 12.0))
	var pan: float = float(opts.get("pan", 0.0))
	var walker: bool = opts.get("walker", false)
	var with_flash: bool = opts.get("flash", true)
	var with_invert: bool = opts.get("invert", false)
	var lead: int = int(opts.get("lead_shot", 0))
	var dur: float = float(opts.get("duration", 1.2))
	var w: int = int(opts.get("w", 320))
	var h: int = int(opts.get("h", 180))
	var main_n := int(round(dur * fps))
	var n := lead + main_n

	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var bgw := w + 400
	var coarse := Image.create(bgw / 8 + 1, h / 8 + 1, false, Image.FORMAT_RGB8)
	for y in coarse.get_height():
		for x in coarse.get_width():
			var v := rng.randf()
			var g := 0.05 + 0.18 * v
			coarse.set_pixel(x, y, Color(g * 0.9, g * 0.95, minf(g * 1.15, 1.0)))
	coarse.resize(bgw, h, Image.INTERPOLATE_CUBIC)
	var other := Image.create(w, h, false, Image.FORMAT_RGB8)
	other.fill(Color(0.55, 0.42, 0.3))
	for k in 30:
		other.fill_rect(Rect2i(rng.randi_range(0, w - 40), rng.randi_range(0, h - 30), 40, 30), Color(rng.randf(), rng.randf(), rng.randf()))

	var truth := {"fps": fps, "draw": draw, "frames": n, "drawing_change": [], "flash": [], "invert": [], "hit_frame": lead + int(ceil(HIT * fps - 1e-9))}
	var rgb := PackedByteArray()
	var gray := PackedByteArray()
	rgb.resize(n * w * h * 3)
	gray.resize(n * w * h)
	var cx := w * 0.55
	var cy := h * 0.5
	var k_px := float(w) / 320.0
	var prev_key := -1
	var first_fx := -1
	var last_fx := -1
	var nflash := maxi(1, int(round(2.0 * fps / 60.0)))
	var hit_i := int(ceil(HIT * fps - 1e-9))
	for f in n:
		var frame: Image
		var fx := PackedFloat32Array()
		fx.resize(w * h * 3)
		var drew := false
		if f < lead:
			frame = other.duplicate()
		else:
			var i := f - lead
			var t := float(i) / fps
			var td: float = (floor(t * draw) + 0.5) / draw if draw > 0.0 else t
			var dkey: int = int(floor(t * draw)) if draw > 0.0 else i
			var camx := pan * t * float(w) / 320.0
			var off := int(camx) % 400
			frame = coarse.get_region(Rect2i(off, 0, w, h))
			if walker:
				var wx := int((20.0 + t * 130.0) * k_px - camx)
				frame.fill_rect(Rect2i(wx, int(h * 0.62), int(20 * k_px), int(35 * k_px)).intersection(Rect2i(0, 0, w, h)), Color(0.35, 0.27, 0.23))
			var ox := -camx
			if td >= 0.15 and td < HIT:
				var u := (td - 0.15) / (HIT - 0.15)
				var px := 30.0 * k_px + u * (cx - 30.0 * k_px) + ox
				_disc(fx, w, h, px, cy, 5.0 * k_px, Color(1.0, 0.9, 0.63))
				_bar(fx, w, h, px - 35.0 * k_px, px - 5.0 * k_px, cy, 2.0 * k_px, Color(1.0, 0.59, 0.24))
				drew = true
			if td >= HIT and td < HIT + 0.55:
				var u := (td - HIT) / 0.55
				var r := (6.0 + 75.0 * _ease_out(u)) * k_px
				var th := maxf(1.0, 9.0 * (1.0 - u) * k_px)
				var k := 1.0 - 0.7 * u
				_ring(fx, w, h, cx + ox, cy, r, th, Color(1.0 * k, 0.78 * k, 0.35 * k))
				var cr := 20.0 * (1.0 - _ease_out(u * 1.6)) * k_px
				if cr > 0.5:
					_disc(fx, w, h, cx + ox, cy, cr, Color(1.0, 0.98, 0.9))
				for s in 12:
					var ang := float(s) / 12.0 * TAU + 0.3
					var sr := (10.0 + 110.0 * _ease_out(u)) * k_px
					var sz := 2.5 * (1.0 - u) * k_px
					if sz > 0.25:
						_disc(fx, w, h, cx + ox + sr * cos(ang), cy + sr * sin(ang), sz, Color(1.0, 0.86, 0.55))
				drew = true
			if prev_key >= 0 and dkey != prev_key:
				truth["drawing_change"].append(f)
			prev_key = dkey
		var data := frame.get_data()
		var flash_on := f >= lead and with_flash and (f - lead) >= hit_i and (f - lead) < hit_i + nflash
		var invert_on := f >= lead and with_invert and (f - lead) == hit_i + nflash
		if flash_on:
			truth["flash"].append(f)
		if invert_on:
			truth["invert"].append(f)
		var base := f * w * h * 3
		var gbase := f * w * h
		for p in w * h:
			var rr := float(data[p * 3]) / 255.0 + fx[p * 3]
			var gg := float(data[p * 3 + 1]) / 255.0 + fx[p * 3 + 1]
			var bb := float(data[p * 3 + 2]) / 255.0 + fx[p * 3 + 2]
			rr = minf(rr, 1.0)
			gg = minf(gg, 1.0)
			bb = minf(bb, 1.0)
			if flash_on:
				rr += 0.7 * (1.0 - rr)
				gg += 0.7 * (1.0 - gg)
				bb += 0.7 * (1.0 - bb)
			if invert_on:
				rr = 1.0 - rr
				gg = 1.0 - gg
				bb = 1.0 - bb
			rgb[base + p * 3] = int(rr * 255.0)
			rgb[base + p * 3 + 1] = int(gg * 255.0)
			rgb[base + p * 3 + 2] = int(bb * 255.0)
			gray[gbase + p] = int((0.299 * rr + 0.587 * gg + 0.114 * bb) * 255.0)
		if drew:
			if first_fx < 0:
				first_fx = f
			last_fx = f
	truth["first_fx"] = first_fx
	truth["last_fx"] = last_fx
	return {"rgb": rgb, "gray": gray, "w": w, "h": h, "n": n, "fps": fps, "truth": truth}


static func encode(clip: Dictionary, path: String, ffmpeg: String) -> int:
	var raw := path.get_basename() + ".rgb"
	var f := FileAccess.open(raw, FileAccess.WRITE)
	if f == null:
		return -1
	f.store_buffer(clip["rgb"])
	f.close()
	var args := PackedStringArray(["-nostdin", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % [clip["w"], clip["h"]], "-r", str(clip["fps"]), "-i", raw])
	var encoders: Array = []
	OS.execute(ffmpeg, PackedStringArray(["-hide_banner", "-encoders"]), encoders, true)
	if not encoders.is_empty() and str(encoders[0]).contains("libx264"):
		args.append_array(["-c:v", "libx264", "-crf", "20", "-pix_fmt", "yuv420p"])
	else:
		args.append_array(["-c:v", "mpeg4", "-q:v", "3", "-pix_fmt", "yuv420p"])
	args.append(path)
	var out: Array = []
	var code := OS.execute(ffmpeg, args, out, true)
	DirAccess.remove_absolute(raw)
	return code


static func _ease_out(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return 1.0 - pow(1.0 - u, 3.0)


static func _add(fx: PackedFloat32Array, w: int, p: Vector2i, c: Color, a: float) -> void:
	var o := (p.y * w + p.x) * 3
	fx[o] = maxf(fx[o], c.r * a)
	fx[o + 1] = maxf(fx[o + 1], c.g * a)
	fx[o + 2] = maxf(fx[o + 2], c.b * a)


static func _disc(fx: PackedFloat32Array, w: int, h: int, x: float, y: float, r: float, c: Color) -> void:
	for py in range(maxi(0, int(y - r - 2)), mini(h, int(y + r + 3))):
		for px in range(maxi(0, int(x - r - 2)), mini(w, int(x + r + 3))):
			var d := Vector2(px + 0.5 - x, py + 0.5 - y).length()
			var a := clampf(r + 0.75 - d, 0.0, 1.0)
			if a > 0.0:
				_add(fx, w, Vector2i(px, py), c, a)


static func _ring(fx: PackedFloat32Array, w: int, h: int, x: float, y: float, r: float, th: float, c: Color) -> void:
	for py in range(maxi(0, int(y - r - 2)), mini(h, int(y + r + 3))):
		for px in range(maxi(0, int(x - r - 2)), mini(w, int(x + r + 3))):
			var d := Vector2(px + 0.5 - x, py + 0.5 - y).length()
			var a := clampf(th * 0.5 + 0.75 - absf(d - (r - th * 0.5)), 0.0, 1.0)
			if a > 0.0:
				_add(fx, w, Vector2i(px, py), c, a)


static func _bar(fx: PackedFloat32Array, w: int, h: int, xa: float, xb: float, y: float, half: float, c: Color) -> void:
	for py in range(maxi(0, int(y - half - 1)), mini(h, int(y + half + 2))):
		for px in range(maxi(0, int(xa)), mini(w, int(xb) + 1)):
			var a := clampf(half + 0.75 - absf(py + 0.5 - y), 0.0, 1.0)
			if a > 0.0:
				_add(fx, w, Vector2i(px, py), c, a)
