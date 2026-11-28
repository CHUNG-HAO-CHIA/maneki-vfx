extends RefCounted

const FORMAT := "maneki-clip/0"
const READ_WIDTH := 320
const BLOCK := 8
const MARGIN := 4
const SCDET_THRESHOLD := 12
const DUP_DEFAULT := 0.02
const DUP_GAP := 2.5
const FLASH_RISE := 0.08
const FLASH_SHARE := 0.6
const FLASH_LIFT := 0.03
const INVERT_CORR := -0.3
const FX_FLOOR := 0.02
const STEPS := [30, 24, 20, 15, 12, 10, 8, 6, 4]
const MAX_FRAMES := 1800
const BAND := 0.15
const PAN_SEARCH := 12


static func find_tools(opts: Dictionary = {}) -> Dictionary:
	var out := {"ok": false, "ffmpeg": "", "ffprobe": "", "errors": []}
	var ffmpeg := str(opts.get("ffmpeg", ""))
	if ffmpeg == "":
		ffmpeg = OS.get_environment("FFMPEG_BIN")
	var ffprobe := str(opts.get("ffprobe", ""))
	if ffprobe == "":
		ffprobe = OS.get_environment("FFPROBE_BIN")
	if ffmpeg == "":
		ffmpeg = _on_path("ffmpeg")
	if ffprobe == "" and ffmpeg != "":
		var beside := ffmpeg.get_base_dir().path_join("ffprobe" + (".exe" if ffmpeg.ends_with(".exe") else ""))
		if ffmpeg.contains("/") and FileAccess.file_exists(beside):
			ffprobe = beside
	if ffprobe == "":
		ffprobe = _on_path("ffprobe")
	var install := "Install ffmpeg (it brings ffprobe): https://ffmpeg.org/download.html, or on macOS: brew install ffmpeg. Then put both on PATH, or set FFMPEG_BIN and FFPROBE_BIN to their paths."
	for pair in [["ffmpeg", ffmpeg], ["ffprobe", ffprobe]]:
		var tool_name: String = pair[0]
		var bin: String = pair[1]
		if bin == "":
			out.errors.append("%s was not found: reading a clip needs ffmpeg and ffprobe. %s" % [tool_name, install])
		elif not _runs(bin):
			out.errors.append("%s at %s does not run (\"%s -version\" failed). %s" % [tool_name, bin, bin.get_file(), install])
	out.ffmpeg = ffmpeg
	out.ffprobe = ffprobe
	out.ok = out.errors.is_empty()
	return out


static func _on_path(tool_name: String) -> String:
	var windows := OS.get_name() == "Windows"
	var dirs: Array = Array(OS.get_environment("PATH").split(";" if windows else ":", false))
	dirs.append_array(["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/snap/bin"])
	for d in dirs:
		for ext in ([".exe", ""] if windows else [""]):
			var p: String = str(d).path_join(tool_name + ext)
			if FileAccess.file_exists(p):
				return p
	return ""


static func _runs(bin: String) -> bool:
	if bin.contains("/") and not FileAccess.file_exists(bin):
		return false
	var output: Array = []
	return OS.execute(bin, PackedStringArray(["-version"]), output, true) == 0


static func read(clip: String, opts: Dictionary = {}) -> Dictionary:
	var report := {"format": FORMAT, "clip": clip, "ok": false, "errors": [], "warnings": []}
	var tools := find_tools(opts)
	if not tools.ok:
		report.errors = tools.errors
		report["missing_tools"] = true
		return report
	var path := os_path(clip)
	if not FileAccess.file_exists(path):
		report.errors.append("no such clip: %s" % clip)
		return report
	var info := probe(path, tools)
	if not info.ok:
		report.errors = info.errors
		return report
	var crop := parse_crop(str(opts.get("crop", "")))
	if str(opts.get("crop", "")) != "" and crop.is_empty():
		report.errors.append("--crop must be x,y,w,h in the clip's pixels (got \"%s\")" % opts.get("crop"))
		return report
	if not crop.is_empty():
		var c: Rect2i = crop["rect"]
		if c.position.x < 0 or c.position.y < 0 or c.end.x > int(info.width) or c.end.y > int(info.height) or c.size.x < 16 or c.size.y < 16:
			report.errors.append("--crop %d,%d,%d,%d does not fit inside the clip's %dx%d frame (or is under 16 px)" % [c.position.x, c.position.y, c.size.x, c.size.y, info.width, info.height])
			return report
	var decoded := decode(path, info, opts, tools)
	if not decoded.ok:
		report.errors = decoded.errors
		return report
	var a_opts := opts.duplicate()
	a_opts["cuts"] = decoded.cuts
	if opts.has("hit") and str(opts["hit"]) != "":
		a_opts["hit_frame"] = int(round((float(opts["hit"]) - float(opts.get("start", 0.0))) * float(info.fps)))
	var r := analyze(decoded.frames, decoded.n, decoded.w, decoded.h, float(info.fps), a_opts)
	r["clip"] = clip
	r["avg_fps"] = info.avg_fps
	r["size"] = [info.width, info.height]
	r["read_size"] = [decoded.w, decoded.h]
	r["start"] = float(opts.get("start", 0.0))
	r["crop"] = [crop["rect"].position.x, crop["rect"].position.y, crop["rect"].size.x, crop["rect"].size.y] if not crop.is_empty() else null
	r["truncated"] = decoded.truncated
	if decoded.truncated:
		r.warnings.append("only the first %d frames were read: trim the clip, or pass --start and --duration" % MAX_FRAMES)
	if opts.has("hit") and str(opts["hit"]) != "":
		r["hit_option"] = float(opts["hit"])
	if r.get("effect_box_read") is Array:
		var b: Array = r["effect_box_read"]
		var sx: float = float(crop["rect"].size.x if not crop.is_empty() else info.width) / float(decoded.w)
		var sy: float = float(crop["rect"].size.y if not crop.is_empty() else info.height) / float(decoded.h)
		var ox: int = crop["rect"].position.x if not crop.is_empty() else 0
		var oy: int = crop["rect"].position.y if not crop.is_empty() else 0
		r["effect_box"] = [ox + int(round(b[0] * sx)), oy + int(round(b[1] * sy)), int(round(b[2] * sx)), int(round(b[3] * sy))]
	_add_times(r)
	return r


static func probe(path: String, tools: Dictionary) -> Dictionary:
	var out := {"ok": false, "errors": []}
	var output: Array = []
	var args := PackedStringArray(["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,r_frame_rate,avg_frame_rate,nb_frames:format=duration", "-of", "json", path])
	var code := OS.execute(tools.ffprobe, args, output, true)
	var text: String = output[0] if not output.is_empty() else ""
	var parsed = JSON.parse_string(text) if code == 0 else null
	if not (parsed is Dictionary) or not (parsed.get("streams") is Array) or parsed["streams"].is_empty():
		out.errors.append("ffprobe could not read a video stream from %s%s" % [path, (": " + text.strip_edges().left(300)) if text.strip_edges() != "" else ""])
		return out
	var s: Dictionary = parsed["streams"][0]
	out.width = int(s.get("width", 0))
	out.height = int(s.get("height", 0))
	var r := _rate(str(s.get("r_frame_rate", "0/1")))
	var avg := _rate(str(s.get("avg_frame_rate", "0/1")))
	var fps: float = r if (r > 0.0 and (avg <= 0.0 or r <= avg * 2.0)) else avg
	if fps <= 0.0 or out.width <= 0 or out.height <= 0:
		out.errors.append("ffprobe found no frame rate or size in %s" % path)
		return out
	out.fps = snappedf(fps, 0.001)
	out.avg_fps = snappedf(avg, 0.001)
	out.frames = int(s.get("nb_frames", "0")) if str(s.get("nb_frames", "")).is_valid_int() else 0
	out.duration = float(parsed.get("format", {}).get("duration", "0"))
	out.ok = true
	return out


static func _rate(text: String) -> float:
	var p := text.split("/")
	if p.size() == 2 and p[1].to_float() != 0.0:
		return p[0].to_float() / p[1].to_float()
	return text.to_float()


static func parse_crop(text: String) -> Dictionary:
	if text.strip_edges() == "":
		return {}
	var p := text.split(",")
	if p.size() != 4:
		return {}
	for v in p:
		if not v.strip_edges().is_valid_int():
			return {}
	return {"rect": Rect2i(int(p[0]), int(p[1]), int(p[2]), int(p[3]))}


static func read_size(src_w: int, src_h: int, width: int = READ_WIDTH) -> Vector2i:
	var w: int = mini(width, src_w)
	var h: int = maxi(2, int(round(float(src_h) * float(w) / float(src_w) / 2.0)) * 2)
	return Vector2i(w, h)


static func _seek_args(opts: Dictionary) -> PackedStringArray:
	var a := PackedStringArray()
	if float(opts.get("start", 0.0)) > 0.0:
		a.append_array(["-ss", str(float(opts["start"]))])
	return a


static func _limit_args(opts: Dictionary) -> PackedStringArray:
	var a := PackedStringArray()
	if float(opts.get("duration", 0.0)) > 0.0:
		a.append_array(["-t", str(float(opts["duration"]))])
	return a


static func _crop_filter(opts: Dictionary) -> String:
	var c := parse_crop(str(opts.get("crop", "")))
	if c.is_empty():
		return ""
	var r: Rect2i = c["rect"]
	return "crop=%d:%d:%d:%d," % [r.size.x, r.size.y, r.position.x, r.position.y]


static func temp_dir() -> String:
	var d := ProjectSettings.globalize_path("user://maneki_vfx_clip")
	DirAccess.make_dir_recursive_absolute(d)
	return d


static func decode(path: String, info: Dictionary, opts: Dictionary, tools: Dictionary) -> Dictionary:
	var out := {"ok": false, "errors": [], "cuts": [], "truncated": false}
	var c := parse_crop(str(opts.get("crop", "")))
	var src := Vector2i(int(info.width), int(info.height))
	if not c.is_empty():
		src = c["rect"].size
	var size := read_size(src.x, src.y, int(opts.get("width", READ_WIDTH)))
	var raw := temp_dir().path_join("frames_%d.gray" % Time.get_ticks_usec())
	var vf := "%sscale=%d:%d:flags=area,format=gray,scdet=threshold=%d,metadata=mode=print" % [_crop_filter(opts), size.x, size.y, SCDET_THRESHOLD]
	var args := PackedStringArray(["-nostdin", "-hide_banner", "-v", "info"])
	args.append_array(_seek_args(opts))
	args.append_array(["-i", path])
	args.append_array(_limit_args(opts))
	args.append_array(["-map", "0:v:0", "-fps_mode", "passthrough", "-vf", vf, "-frames:v", str(MAX_FRAMES + 1), "-f", "rawvideo", "-y", raw])
	var output: Array = []
	var code := OS.execute(tools.ffmpeg, args, output, true)
	var log_text: String = output[0] if not output.is_empty() else ""
	if code != 0 or not FileAccess.file_exists(raw):
		out.errors.append("ffmpeg could not decode %s (exit %d): %s" % [path, code, _tail(log_text)])
		return out
	var bytes := FileAccess.get_file_as_bytes(raw)
	DirAccess.remove_absolute(raw)
	var frame_bytes := size.x * size.y
	var n := bytes.size() / frame_bytes
	if n > MAX_FRAMES:
		n = MAX_FRAMES
		bytes.resize(n * frame_bytes)
		out.truncated = true
	if n < 8:
		out.errors.append("%s has %d frames: too few to read timing from" % [path, n])
		return out
	out.frames = bytes
	out.n = n
	out.w = size.x
	out.h = size.y
	out.cuts = parse_scdet(log_text)
	out.ok = true
	return out


static func parse_scdet(log_text: String) -> Array:
	var cuts: Array = []
	var frame := -1
	for line in log_text.split("\n"):
		var i := line.find("frame:")
		if i >= 0 and line.find("pts:") > i:
			frame = line.substr(i + 6).strip_edges().split(" ")[0].to_int()
		elif line.contains("lavfi.scd.time=") and frame > 0:
			if not cuts.has(frame):
				cuts.append(frame)
	return cuts


static func _tail(text: String) -> String:
	var lines := Array(text.strip_edges().split("\n")).filter(func(l): return not str(l).contains("Parsed_metadata") and not str(l).contains("lavfi.scd"))
	return " / ".join(lines.slice(maxi(lines.size() - 3, 0))).left(400)


static func extract_frames(clip: String, indices: Array, opts: Dictionary, max_width: int = 1280, tools: Dictionary = {}) -> Array:
	if indices.is_empty():
		return []
	if tools.is_empty():
		tools = find_tools(opts)
		if not tools.ok:
			return []
	var path := os_path(clip)
	var info := probe(path, tools)
	if not info.ok:
		return []
	var c := parse_crop(str(opts.get("crop", "")))
	var src := Vector2i(int(info.width), int(info.height))
	if not c.is_empty():
		src = c["rect"].size
	var size := src
	if src.x > max_width:
		size = Vector2i(max_width, maxi(2, int(round(float(src.y) * float(max_width) / float(src.x) / 2.0)) * 2))
	var wanted: Array = indices.duplicate()
	wanted.sort()
	var unique: Array = []
	for i in wanted:
		if unique.is_empty() or unique[-1] != int(i):
			unique.append(int(i))
	var terms: Array = []
	for i in unique:
		terms.append("eq(n,%d)" % i)
	var raw := temp_dir().path_join("rgb_%d.raw" % Time.get_ticks_usec())
	var vf := "select='%s',%sscale=%d:%d:flags=area,format=rgb24" % ["+".join(terms), _crop_filter(opts), size.x, size.y]
	var args := PackedStringArray(["-nostdin", "-hide_banner", "-v", "error"])
	args.append_array(_seek_args(opts))
	args.append_array(["-i", path])
	args.append_array(_limit_args(opts))
	args.append_array(["-map", "0:v:0", "-fps_mode", "passthrough", "-vf", vf, "-f", "rawvideo", "-y", raw])
	var output: Array = []
	if OS.execute(tools.ffmpeg, args, output, true) != 0 or not FileAccess.file_exists(raw):
		return []
	var bytes := FileAccess.get_file_as_bytes(raw)
	DirAccess.remove_absolute(raw)
	var fb := size.x * size.y * 3
	var by_index := {}
	for k in mini(unique.size(), bytes.size() / fb):
		by_index[unique[k]] = Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGB8, bytes.slice(k * fb, (k + 1) * fb))
	var images: Array = []
	for i in indices:
		if by_index.has(int(i)):
			images.append(by_index[int(i)])
	return images


const INDEX_LISTS := ["flashes", "inverted", "holds", "drawing_starts", "skipped", "cuts_ignored", "shot_frames", "size", "read_size", "effect_box", "effect_box_read", "crop"]


static func normalize(r: Dictionary) -> Dictionary:
	for k in INDEX_LISTS:
		if r.get(k) is Array:
			r[k] = _ints(r[k])
	if r.get("shots") is Array:
		r["shots"] = r["shots"].map(func(s): return _ints(s) if s is Array else s)
	for k in ["shot", "frames"]:
		if r.get(k) is float:
			r[k] = int(r[k])
	if r.get("window") is Dictionary:
		for k in ["first", "last", "frames"]:
			if r["window"].get(k) is float:
				r["window"][k] = int(r["window"][k])
	if r.get("hit") is Dictionary and r["hit"].get("frame") is float:
		r["hit"]["frame"] = int(r["hit"]["frame"])
	if r.get("peak") is Dictionary:
		for k in r["peak"]:
			if r["peak"][k] is float:
				r["peak"][k] = int(r["peak"][k])
	return r


static func _ints(a: Array) -> Array:
	return a.map(func(x): return int(x) if x is float else x)


static func os_path(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	return p


static func analyze(frames: PackedByteArray, n: int, w: int, h: int, fps: float, opts: Dictionary = {}) -> Dictionary:
	var r := {"format": FORMAT, "fps": fps, "frames": n, "ok": false, "errors": [], "warnings": []}
	var fsize := w * h
	var nbx: int = (w - 2 * MARGIN) / BLOCK
	var nby: int = (h - 2 * MARGIN) / BLOCK
	if n < 8 or nbx < 2 or nby < 2:
		r.errors.append("too few frames or too small a frame to read (%d frames of %dx%d)" % [n, w, h])
		return r
	var nb := nbx * nby
	var bcol := PackedInt32Array()
	bcol.resize(w)
	for x in w:
		bcol[x] = clampi((x - MARGIN) / BLOCK, 0, nbx - 1)
	var x0 := MARGIN
	var x1 := MARGIN + nbx * BLOCK
	var y0 := MARGIN
	var y1 := MARGIN + nby * BLOCK
	var region := float((x1 - x0) * (y1 - y0))
	var block_px := float(BLOCK * BLOCK) * 255.0
	var band_y := int(h * BAND)
	var band_x := int(w * BAND)

	var mean := PackedFloat32Array()
	mean.resize(n)
	var dmax := PackedFloat32Array()
	dmax.resize(n)
	dmax[0] = 1.0
	var corr := PackedFloat32Array()
	corr.resize(n)
	var rsum := PackedFloat64Array()
	rsum.resize(n)
	var rsq := PackedFloat64Array()
	rsq.resize(n)
	var col_prof: Array = []
	var row_prof: Array = []
	for i in n:
		var o := i * fsize
		var sums := PackedInt32Array()
		sums.resize(nb)
		var total := 0
		var s_reg := 0
		var s_sq := 0
		var s_ab := 0
		var cp := PackedFloat32Array()
		cp.resize(w)
		var rp := PackedFloat32Array()
		rp.resize(h)
		var right := w - band_x
		for y in h:
			var row := o + y * w
			var rsum_band := 0
			if y < band_y or y >= h - band_y:
				for x in w:
					var a: int = frames[row + x]
					total += a
					cp[x] += a
			else:
				for x in w:
					total += frames[row + x]
			for x in band_x:
				rsum_band += frames[row + x] + frames[row + right + x]
			rp[y] = float(rsum_band) / float(2 * band_x)
			if y < y0 or y >= y1:
				continue
			if i > 0:
				var brow := ((y - y0) / BLOCK) * nbx
				var prow := row - fsize
				for x in range(x0, x1):
					var a: int = frames[row + x]
					var b: int = frames[prow + x]
					sums[brow + bcol[x]] += absi(a - b)
					s_reg += a
					s_sq += a * a
					s_ab += a * b
			else:
				for x in range(x0, x1):
					var a: int = frames[row + x]
					s_reg += a
					s_sq += a * a
		for x in w:
			cp[x] /= float(2 * band_y)
		col_prof.append(cp)
		row_prof.append(rp)
		mean[i] = float(total) / float(fsize) / 255.0
		rsum[i] = float(s_reg)
		rsq[i] = float(s_sq)
		if i > 0:
			var mx := 0
			for k in nb:
				mx = maxi(mx, sums[k])
			dmax[i] = float(mx) / block_px
			var ma := rsum[i] / region
			var mb := rsum[i - 1] / region
			var cov := float(s_ab) / region - ma * mb
			var va := rsq[i] / region - ma * ma
			var vb := rsq[i - 1] / region - mb * mb
			corr[i] = cov / sqrt(max(va * vb, 1e-9))

	var flash: Array = []
	var invert: Array = []
	for i in n:
		var lo := maxi(0, i - 6)
		var hi := mini(n, i + 7)
		var near: Array = []
		for k in range(lo, hi):
			near.append(mean[k])
		if mean[i] - _median(near) > FLASH_RISE:
			var j := i - 1
			while j > 0 and flash.has(j):
				j -= 1
			if _brighter_share(frames, i, maxi(j, 0), fsize) > FLASH_SHARE:
				flash.append(i)
		if i > 0 and corr[i] < INVERT_CORR and not invert.has(i - 1):
			invert.append(i)
	flash = flash.filter(func(i): return not invert.has(i))
	var beats := {}
	for i in flash:
		beats[i] = true
	for i in invert:
		beats[i] = true
	var skipped: Array = []
	for i in opts.get("skip", []):
		if int(i) >= 0 and int(i) < n and not beats.has(int(i)):
			beats[int(i)] = true
			skipped.append(int(i))
	r["skipped"] = skipped

	var asked: Array = []
	for c in opts.get("cuts", []):
		if int(c) > 0 and int(c) < n and not asked.has(int(c)):
			asked.append(int(c))
	asked.sort()
	var cuts: Array = []
	var dropped: Array = []
	var seg_start := 0
	var horizon := int(ceil(3.0 * fps))
	for ci in asked:
		if beats.has(ci) or beats.has(ci - 1):
			dropped.append(ci)
			continue
		if _returns(frames, ci - 1, ci, n, fsize, horizon) or _returns(frames, seg_start, ci, n, fsize, horizon):
			dropped.append(ci)
			continue
		cuts.append(ci)
		seg_start = ci
	r["cuts_ignored"] = dropped
	var shots: Array = []
	var begin := 0
	for c in cuts:
		if c - begin >= 1:
			shots.append([begin, c - 1])
		begin = c
	shots.append([begin, n - 1])
	r["shots"] = shots
	var pick := -1
	if opts.has("shot") and str(opts["shot"]) != "":
		pick = int(opts["shot"]) - 1
		if pick < 0 or pick >= shots.size():
			r.errors.append("--shot %s: the clip has %d shot%s (%s)" % [opts["shot"], shots.size(), "" if shots.size() == 1 else "s", _shot_list(shots, fps)])
			return r
	else:
		var longest := -1
		for k in shots.size():
			if longest < 0 or shots[k][1] - shots[k][0] > shots[longest][1] - shots[longest][0]:
				longest = k
		pick = longest
	r["shot"] = pick + 1
	var sa: int = shots[pick][0]
	var sb: int = shots[pick][1]
	r["shot_frames"] = [sa, sb]
	if shots.size() > 1:
		r.warnings.append("the clip has %d shots (%s); read shot %d, frames %d-%d%s. Pass --shot <n> to read another." % [
			shots.size(), _shot_list(shots, fps), pick + 1, sa, sb,
			"" if opts.has("shot") else ", the longest",
		])
	if sb - sa + 1 < 8:
		r.errors.append("shot %d has %d frames: too short to read timing from" % [pick + 1, sb - sa + 1])
		return r
	flash = flash.filter(func(i): return i >= sa and i <= sb)
	invert = invert.filter(func(i): return i >= sa and i <= sb)
	r["flashes"] = flash
	r["inverted"] = invert

	var ends: Array = []
	for k in range(sa, mini(sa + 3, sb + 1)):
		ends.append(k)
	for k in range(maxi(sb - 2, sa + 3), sb + 1):
		ends.append(k)
	var bg := _median_frame(frames, ends, fsize)
	var first3 := _median_frame(frames, ends.slice(0, mini(3, ends.size())), fsize)
	var last3 := _median_frame(frames, ends.slice(maxi(ends.size() - 3, 0)), fsize)
	var ends_differ := _block_max(first3, 0, last3, 0, w, nbx, nby, bcol)

	var fxb := {}
	var fx_blocks := {}
	for i in range(sa, sb + 1):
		var blocks := _block_mad(frames, i * fsize, bg, 0, w, nbx, nby, bcol)
		fx_blocks[i] = blocks
		var mx := 0.0
		for k in nb:
			mx = max(mx, blocks[k])
		fxb[i] = mx
	var end_vals: Array = []
	for k in ends:
		end_vals.append(fxb[k])
	var fx_t: float = max(FX_FLOOR, 3.0 * _median(end_vals))
	r["fx_threshold"] = snappedf(fx_t, 0.0001)
	r["ends_differ"] = snappedf(ends_differ, 0.001)
	var on: Array = []
	for i in range(sa, sb + 1):
		if fxb[i] > fx_t and not beats.has(i):
			on.append(i)

	var lag := maxi(1, int(round(fps / 15.0)))
	var moved := 0
	var pairs := 0
	for i in range(sa + lag, sb + 1):
		if beats.has(i) or beats.has(i - lag):
			continue
		pairs += 1
		if _shifted(col_prof[i], col_prof[i - lag]) != 0 or _shifted(row_prof[i], row_prof[i - lag]) != 0:
			moved += 1
	var camera_moving := pairs >= 3 and float(moved) / float(pairs) >= 0.3
	r["camera_moving"] = camera_moving
	r["camera_moving_share"] = snappedf(float(moved) / float(maxi(pairs, 1)), 0.01)

	if on.is_empty():
		if ends_differ > 0.1:
			r.errors.append("shot %d (frames %d-%d) starts and ends on different pictures (they differ by %.2f): the effect is probably already on screen at its first frame or still there at its last, and the reader needs a shot in which the effect enters and leaves. Give a clip that starts before the effect and ends after it%s." % [pick + 1, sa, sb, ends_differ, ", or pick another with --shot" if shots.size() > 1 else ""])
		else:
			r.errors.append("no effect found in shot %d (frames %d-%d): no frame differs from the background by more than %.3f. The effect may be in every frame (the clip must start before it and end after it), or too faint at this size: pass --crop around it." % [pick + 1, sa, sb, fx_t])
		_add_warnings_for_background(r, camera_moving, false)
		return r
	var first: int = on[0]
	var last: int = on[-1]
	r["window"] = {"first": first, "last": last, "frames": last - first + 1, "duration_s": snappedf(float(last - first + 1) / fps, 0.001)}

	var quiet: Array = []
	for i in range(sa + 1, sb + 1):
		if (i < first - 1 or i > last + 1) and not beats.has(i) and not beats.has(i - 1):
			quiet.append(i)
	var restless := 0
	for i in quiet:
		if dmax[i] > 0.05:
			restless += 1
	var busy := (quiet.size() >= 3 and float(restless) / float(quiet.size()) > 0.5) or ends_differ > 0.12
	r["busy_background"] = busy
	_add_warnings_for_background(r, camera_moving, busy)

	if first <= sa or last >= sb:
		var where := "already on screen at the shot's first frame" if first <= sa else "still on screen at the shot's last frame"
		if first <= sa and last >= sb:
			where = "on screen from the shot's first frame to its last"
		r.errors.append("the effect is %s (shot %d, frames %d-%d; effect frames %d-%d): the reader needs a shot in which the effect enters and leaves. Give a clip that starts before the effect and ends after it%s." % [where, pick + 1, sa, sb, first, last, ", or pick another with --shot" if shots.size() > 1 else ""])
		return r

	var dup_t := DUP_DEFAULT
	var dup_source := "default"
	var v: Array = []
	for i in range(first + 1, last + 1):
		if not beats.has(i) and not beats.has(i - 1) and dmax[i] > 0.002 and dmax[i] < 0.3:
			v.append(dmax[i])
	v.sort()
	if v.size() > 4:
		var best_k := -1
		var best_g := 0.0
		for k in v.size() - 1:
			var g: float = log(v[k + 1]) - log(v[k])
			if g > best_g:
				best_g = g
				best_k = k
		if best_k >= 0 and best_g > log(DUP_GAP):
			dup_t = exp((log(v[best_k]) + log(v[best_k + 1])) / 2.0)
			dup_source = "gap"
	var runs: Array = []
	var touch: Array = []
	var starts: Array = [first]
	var run := 1
	for i in range(first + 1, last + 1):
		if beats.has(i) or beats.has(i - 1):
			if run > 0:
				runs.append(run)
				touch.append(runs.size() - 1)
			run = 0 if beats.has(i) else 1
			if run > 0:
				touch.append(runs.size())
				starts.append(i)
			continue
		if dmax[i] < dup_t:
			run += 1
		else:
			if run > 0:
				runs.append(run)
			run = 1
			starts.append(i)
	if run > 0:
		runs.append(run)
	var inner: Array = []
	for k in runs.size():
		if k > 0 and k < runs.size() - 1 and not touch.has(k):
			inner.append(runs[k])
	var few := inner.is_empty()
	if few:
		inner = runs.duplicate()
	var mean_hold := 1.0
	if not inner.is_empty():
		var acc := 0.0
		for x in inner:
			acc += float(x)
		mean_hold = acc / float(inner.size())
	var dps := fps / mean_hold
	var step := snap_step(dps, fps)
	r["holds"] = runs
	r["drawing_starts"] = starts
	r["mean_hold"] = snappedf(mean_hold, 0.01)
	r["median_hold"] = _median(inner) if not inner.is_empty() else 1.0
	r["drawings_per_s"] = snappedf(dps, 0.1)
	r["frame_step"] = step
	r["dup_threshold"] = snappedf(dup_t, 0.0001)
	r["dup_threshold_from"] = dup_source
	if few:
		r.warnings.append("the window has too few holds between its first and last (%s): frame_step %d is a guess" % [str(runs), step])
	elif step == 0 and dps < 0.8 * fps:
		r.warnings.append("%.1f drawings a second matches no common frame_step within 15%%: use frame_step %d" % [dps, int(round(dps))])
		r["frame_step"] = int(round(dps))
	if r["frame_step"] == 0 and fps < 50.0:
		r.warnings.append("every frame is a new drawing at this clip's %s fps: the effect is smooth, or animated on ones at %s (frame_step %s). The clip cannot tell which." % [
			_num(fps), _num(fps), _num(round(fps)),
		])

	var hit = null
	if opts.has("hit_frame"):
		var hf := clampi(int(opts["hit_frame"]), 0, n - 1)
		hit = {"frame": hf, "from": "--hit"}
	elif not flash.is_empty() or not invert.is_empty():
		var fl: int = flash[0] if not flash.is_empty() else n
		var iv: int = invert[0] if not invert.is_empty() else n
		hit = {"frame": mini(fl, iv), "from": "first flash" if fl <= iv else "first inverted frame"}
	else:
		r.warnings.append("the hit is unsolved: the clip has no flash or inverted frame to mark it, and the largest brightness rise is not a reliable stand-in. Times are counted from the window's first frame (%d) instead; pass --hit <seconds> to set it." % first)
	r["hit"] = hit
	var brightest := first
	var brightest_nf := -1
	var largest := -1
	var largest_n := -1
	for i in range(first, last + 1):
		if mean[i] > mean[brightest]:
			brightest = i
		if beats.has(i):
			continue
		if brightest_nf < 0 or mean[i] > mean[brightest_nf]:
			brightest_nf = i
		var cnt := 0
		var blocks: PackedFloat32Array = fx_blocks[i]
		for k in nb:
			if blocks[k] > fx_t:
				cnt += 1
		if cnt > largest_n:
			largest_n = cnt
			largest = i
	if brightest_nf < 0:
		brightest_nf = brightest
	if largest < 0:
		largest = brightest_nf
	r["peak"] = {"brightest": brightest, "brightest_not_flash": brightest_nf, "largest": largest}

	var lb: PackedFloat32Array = fx_blocks[largest]
	var bx0 := nbx
	var by0 := nby
	var bx1 := -1
	var by1 := -1
	for by in nby:
		for bxi in nbx:
			if lb[by * nbx + bxi] > fx_t:
				bx0 = mini(bx0, bxi)
				by0 = mini(by0, by)
				bx1 = maxi(bx1, bxi)
				by1 = maxi(by1, by)
	if bx1 >= 0:
		r["effect_box_read"] = [x0 + bx0 * BLOCK, y0 + by0 * BLOCK, (bx1 - bx0 + 1) * BLOCK, (by1 - by0 + 1) * BLOCK]
	r["effect_share"] = snappedf(float(largest_n) / float(nb), 0.001)

	var before: Array = []
	var after: Array = []
	for i in range(first, last + 1):
		if beats.has(i):
			continue
		var blocks: PackedFloat32Array = fx_blocks[i]
		var cx := 0.0
		var cy := 0.0
		var cnt := 0
		for by in nby:
			for bxi in nbx:
				if blocks[by * nbx + bxi] > fx_t:
					cx += (float(bxi) + 0.5) / float(nbx)
					cy += (float(by) + 0.5) / float(nby)
					cnt += 1
		if cnt == 0:
			continue
		var sample := [float(i) / fps, cx / cnt, cy / cnt, float(cnt) / float(nb)]
		if i < brightest_nf:
			before.append(sample)
		else:
			after.append(sample)
	r["motion"] = motion(before, after)
	r["ok"] = r.errors.is_empty()
	_add_times(r)
	return r


static func _add_warnings_for_background(r: Dictionary, camera_moving: bool, busy: bool) -> void:
	if camera_moving:
		r.warnings.append("the camera moves (the frame's edges shift in %d%% of the shot): the window, holds and frame_step are not reliable. Give a clip where the camera holds still, or --crop to a part of the frame the camera does not sweep." % int(r["camera_moving_share"] * 100.0))
	if busy and not camera_moving:
		r.warnings.append("the background is not still (it changes outside the effect's window, or differs between the shot's start and end: gameplay or something moving behind the effect): the window and holds may be wrong. Pass --crop x,y,w,h to keep only the effect.")


static func snap_step(dps: float, fps: float) -> int:
	if dps >= 0.8 * fps:
		return 0
	var best := 0
	var best_err := 0.15
	for cand in STEPS:
		var err: float = absf(dps - float(cand)) / float(cand)
		if err < best_err:
			best_err = err
			best = cand
	return best


static func motion(before: Array, after: Array) -> Dictionary:
	var m := {}
	var words: Array = []
	if before.size() > 2:
		var vx := _slope(before, 1)
		var vy := _slope(before, 2)
		m["before_peak_travel_screens_per_s"] = [snappedf(vx, 0.01), snappedf(vy, 0.01)]
		var speed := Vector2(vx, vy).length()
		if speed >= 0.15:
			words.append("before the peak it travels %s at %.1f screens/s" % [_direction(vx, vy), speed])
		else:
			words.append("before the peak it stays in place")
	if after.size() > 2:
		var growth := _slope(after, 3)
		var dx := _slope(after, 1)
		var dy := _slope(after, 2)
		m["after_peak_area_growth_per_s"] = snappedf(growth, 0.001)
		m["after_peak_drift_screens_per_s"] = [snappedf(dx, 0.01), snappedf(dy, 0.01)]
		var part := "after it, it %s" % ("grows" if growth > 0.02 else ("shrinks" if growth < -0.02 else "keeps its size"))
		if Vector2(dx, dy).length() >= 0.15:
			part += " and drifts %s" % _direction(dx, dy)
		words.append(part)
	m["summary"] = "; ".join(words) if not words.is_empty() else "too few frames to read a motion"
	return m


static func _direction(vx: float, vy: float) -> String:
	var parts: Array = []
	if absf(vx) >= 0.5 * absf(vy):
		parts.append("right" if vx > 0.0 else "left")
	if absf(vy) >= 0.5 * absf(vx):
		parts.append("down" if vy > 0.0 else "up")
	return " and ".join(parts)


static func _slope(samples: Array, k: int) -> float:
	var n := float(samples.size())
	var st := 0.0
	var sv := 0.0
	for s in samples:
		st += s[0]
		sv += s[k]
	st /= n
	sv /= n
	var num := 0.0
	var den := 0.0
	for s in samples:
		num += (s[0] - st) * (s[k] - sv)
		den += (s[0] - st) * (s[0] - st)
	return num / den if den > 0.0 else 0.0


static func _shifted(a: PackedFloat32Array, b: PackedFloat32Array) -> int:
	var n := a.size()
	if n < 4 * PAN_SEARCH:
		return 0
	var mean_a := 0.0
	for x in n:
		mean_a += a[x]
	mean_a /= float(n)
	var var_a := 0.0
	for x in n:
		var_a += (a[x] - mean_a) * (a[x] - mean_a)
	if sqrt(var_a / float(n)) < 2.0:
		return 0
	var best := 0
	var best_err := INF
	var zero_err := 0.0
	for s in range(-PAN_SEARCH, PAN_SEARCH + 1):
		var err := 0.0
		for x in range(PAN_SEARCH, n - PAN_SEARCH):
			err += absf(a[x] - b[x + s])
		if s == 0:
			zero_err = err
		if err < best_err:
			best_err = err
			best = s
	var span := float(n - 2 * PAN_SEARCH)
	if best == 0 or zero_err / span < 0.75 or best_err > 0.6 * zero_err:
		return 0
	return best


static func _returns(frames: PackedByteArray, before: int, c: int, n: int, fsize: int, horizon: int) -> bool:
	var jump := _mad(frames, before * fsize, frames, c * fsize, fsize)
	if jump <= 0.0:
		return true
	for k in range(1, horizon + 1):
		if c + k >= n:
			break
		if _mad(frames, before * fsize, frames, (c + k) * fsize, fsize) < 0.5 * jump:
			return true
	return false


static func _mad(a: PackedByteArray, ao: int, b: PackedByteArray, bo: int, size: int) -> float:
	var s := 0
	for p in range(0, size, 3):
		s += absi(a[ao + p] - b[bo + p])
	return float(s) / float((size + 2) / 3) / 255.0


static func _brighter_share(frames: PackedByteArray, i: int, j: int, fsize: int) -> float:
	var lift := int(round(FLASH_LIFT * 255.0))
	var o := i * fsize
	var po := j * fsize
	var cnt := 0
	for p in fsize:
		if frames[o + p] > frames[po + p] + lift:
			cnt += 1
	return float(cnt) / float(fsize)


static func _median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var s := values.duplicate()
	s.sort()
	var m := s.size() / 2
	return float(s[m]) if s.size() % 2 == 1 else (float(s[m - 1]) + float(s[m])) / 2.0


static func _median_frame(frames: PackedByteArray, which: Array, fsize: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(fsize)
	var k := which.size()
	if k == 0:
		return out
	var offs := PackedInt32Array()
	for i in which:
		offs.append(int(i) * fsize)
	var vals := PackedInt32Array()
	vals.resize(k)
	for p in fsize:
		for j in k:
			vals[j] = frames[offs[j] + p]
		vals.sort()
		out[p] = (vals[(k - 1) / 2] + vals[k / 2]) / 2
	return out


static func _block_mad(a: PackedByteArray, ao: int, b: PackedByteArray, bo: int, w: int, nbx: int, nby: int, bcol: PackedInt32Array) -> PackedFloat32Array:
	var sums := PackedInt32Array()
	sums.resize(nbx * nby)
	for y in range(MARGIN, MARGIN + nby * BLOCK):
		var row := y * w
		var brow := ((y - MARGIN) / BLOCK) * nbx
		for x in range(MARGIN, MARGIN + nbx * BLOCK):
			sums[brow + bcol[x]] += absi(a[ao + row + x] - b[bo + row + x])
	var out := PackedFloat32Array()
	out.resize(nbx * nby)
	var scale := 1.0 / (float(BLOCK * BLOCK) * 255.0)
	for k in nbx * nby:
		out[k] = float(sums[k]) * scale
	return out


static func _block_max(a: PackedByteArray, ao: int, b: PackedByteArray, bo: int, w: int, nbx: int, nby: int, bcol: PackedInt32Array) -> float:
	var blocks := _block_mad(a, ao, b, bo, w, nbx, nby, bcol)
	var mx := 0.0
	for v in blocks:
		mx = max(mx, v)
	return mx


static func _shot_list(shots: Array, fps: float) -> String:
	var parts: Array = []
	for k in shots.size():
		parts.append("%d: frames %d-%d, %.2f-%.2f s" % [k + 1, shots[k][0], shots[k][1], shots[k][0] / fps, (shots[k][1] + 1) / fps])
	return "; ".join(parts)


static func _num(x: float) -> String:
	return str(int(x)) if is_equal_approx(x, round(x)) else "%.2f" % x


static func _add_times(r: Dictionary) -> void:
	var fps: float = r.get("fps", 0.0)
	if fps <= 0.0:
		return
	var start: float = r.get("start", 0.0)
	var zero = zero_frame(r)
	if r.get("hit") is Dictionary:
		r["hit"]["time_s"] = snappedf(start + float(r["hit"]["frame"]) / fps, 0.001)
	if r.get("window") is Dictionary:
		r["window"]["start_s"] = snappedf(start + float(r["window"]["first"]) / fps, 0.001)
		r["window"]["end_s"] = snappedf(start + float(r["window"]["last"] + 1) / fps, 0.001)
	if zero != null:
		r["ms_from"] = "hit" if r.get("hit") is Dictionary else "window start"
		var fl: Array = []
		for i in r.get("flashes", []):
			fl.append(ms(r, int(i)))
		r["flashes_ms"] = fl
		if r.get("peak") is Dictionary:
			r["peak_ms"] = {}
			for k in r["peak"]:
				r["peak_ms"][k] = ms(r, int(r["peak"][k]))


static func zero_frame(r: Dictionary):
	if r.get("hit") is Dictionary:
		return int(r["hit"]["frame"])
	if r.get("window") is Dictionary:
		return int(r["window"]["first"])
	return null


static func ms(r: Dictionary, i: int) -> int:
	var z = zero_frame(r)
	if z == null:
		return 0
	return int(round(float(i - int(z)) * 1000.0 / float(r["fps"])))


static func summary_lines(r: Dictionary) -> Array:
	var lines: Array = []
	var fps: float = r.get("fps", 0.0)
	if not r.get("window") is Dictionary:
		return ["no effect window: " + "; ".join(r.get("errors", []))]
	var win: Dictionary = r["window"]
	lines.append("%s fps · shot %d of %d (frames %d-%d) · effect frames %d-%d (%d frames, %.0f ms)" % [
		_num(fps), int(r.get("shot", 1)), r.get("shots", [[]]).size(), r["shot_frames"][0],
		r["shot_frames"][1], win["first"], win["last"], win["frames"], float(win["frames"]) * 1000.0 / fps,
	])
	if r.has("drawings_per_s"):
		var holds: Array = r.get("holds", [])
		var shown := " ".join(holds.slice(0, 24).map(func(x): return str(int(x)))) + (" ..." if holds.size() > 24 else "")
		lines.append("%.1f drawings/s (mean hold %.2f frames) -> frame_step %d · holds %s" % [r["drawings_per_s"], r["mean_hold"], r["frame_step"], shown])
	var hit_text := "hit unsolved (no flash): counted from the window's start"
	if r.get("hit") is Dictionary:
		hit_text = "hit: frame %d (%s)" % [int(r["hit"]["frame"]), r["hit"]["from"]]
	var fl: Array = []
	for i in r.get("flashes", []):
		fl.append("%+d" % ms(r, int(i)))
	var iv: Array = []
	for i in r.get("inverted", []):
		iv.append("%+d" % ms(r, int(i)))
	var peak_text := ""
	if r.get("peak") is Dictionary:
		peak_text = " · brightest %+d ms, largest %+d ms" % [ms(r, int(r["peak"]["brightest_not_flash"])), ms(r, int(r["peak"]["largest"]))]
	lines.append("%s · flashes %s · inverted %s%s" % [
		hit_text, ("at " + ", ".join(fl) + " ms") if not fl.is_empty() else "none",
		("at " + ", ".join(iv) + " ms") if not iv.is_empty() else "none", peak_text,
	])
	if r.get("motion") is Dictionary:
		lines.append("motion: " + str(r["motion"].get("summary", "")))
	return lines
