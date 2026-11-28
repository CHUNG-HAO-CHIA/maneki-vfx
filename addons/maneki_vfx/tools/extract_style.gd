extends SceneTree

const Style := preload("../runtime/style.gd")
const Reader := preload("clip_reader.gd")
const Picture := preload("picture_reader.gd")
const Draft := preload("style_draft.gd")


func _init() -> void:
	var images: Array = []
	var clip_report_path := ""
	var out_path := ""
	var name := ""
	var crop := ""
	var argv := OS.get_cmdline_user_args()
	var i := 0
	while i < argv.size():
		var a := argv[i]
		var has_next := i + 1 < argv.size()
		if a == "--image" and has_next:
			images.append(argv[i + 1])
			i += 1
		elif a == "--clip" and has_next:
			clip_report_path = argv[i + 1]
			i += 1
		elif a == "--out" and has_next:
			out_path = argv[i + 1]
			i += 1
		elif a == "--name" and has_next:
			name = argv[i + 1]
			i += 1
		elif a == "--crop" and has_next:
			crop = argv[i + 1]
			i += 1
		i += 1
	var errors: Array = []
	if images.is_empty() and clip_report_path == "":
		errors.append("give at least one --image <reference.png>, or --clip <report.clip.json> from read_clip.gd")
	if out_path == "":
		errors.append("--out <style.json> is required")
	if crop != "" and not Picture.parse_rect(crop).has_area():
		errors.append("--crop must be x,y,w,h in the first picture's pixels (got \"%s\")" % crop)
	if not errors.is_empty():
		_done(errors, out_path, {})
		return
	if name == "":
		name = out_path.get_file().get_basename()

	var loaded: Array = []
	for p in images:
		var img := Picture.load_image(_os_path(p))
		if img == null:
			errors.append("could not read %s" % p)
			continue
		loaded.append(img)
	if crop != "" and not loaded.is_empty():
		var r := Picture.parse_rect(crop).intersection(Rect2i(Vector2i.ZERO, (loaded[0] as Image).get_size()))
		if r.size.x < 8 or r.size.y < 8:
			errors.append("--crop %s is outside the %dx%d picture" % [crop, loaded[0].get_width(), loaded[0].get_height()])
		else:
			loaded[0] = (loaded[0] as Image).get_region(r)
	var clip := {}
	if clip_report_path != "":
		clip = clip_frames(clip_report_path)
		if not clip.ok:
			errors.append_array(clip.errors)
		else:
			loaded.append_array(clip.images)
	if not errors.is_empty():
		_done(errors, out_path, {})
		return

	var sources: Array = images.duplicate()
	if not clip.is_empty():
		sources.append(str(clip.report.get("clip", clip_report_path)))
	var style := extract(loaded, name, sources, clip.get("background", null))
	if not clip.is_empty():
		apply_clip(style, clip)
	var checked := Style.check(style, out_path)
	if not checked.ok:
		_done(checked.errors, out_path, style)
		return
	var f := FileAccess.open(_os_path(out_path), FileAccess.WRITE)
	if f == null:
		_done(["could not write %s" % out_path], out_path, style)
		return
	f.store_string(JSON.stringify(style, "  ", false) + "\n")
	f.close()
	for line in style.get("_extracted", {}).get("summary", []):
		print(line)
	print("wrote ", _os_path(out_path))
	_done([], out_path, style)


static func clip_frames(report_path: String) -> Dictionary:
	var out := {"ok": false, "errors": [], "report": {}, "images": [], "frames": [], "background": null}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(_os_path(report_path)))
	if not (parsed is Dictionary) or parsed.get("format", "") != Reader.FORMAT:
		out.errors.append("%s is not a clip report from read_clip.gd (format %s)" % [report_path, Reader.FORMAT])
		return out
	var report: Dictionary = parsed
	out.report = report
	if not report.get("ok", false) or not (report.get("window") is Dictionary):
		out.errors.append("%s says the clip could not be read (%s): read it again with read-clip.sh, with --crop, --shot or --hit as its errors say" % [report_path, "; ".join(report.get("errors", []))])
		return out
	var clip: String = str(report.get("clip", ""))
	if not FileAccess.file_exists(_os_path(clip)):
		out.errors.append("%s names the clip %s, which is not there" % [report_path, clip])
		return out
	var win: Dictionary = report["window"]
	var beats := {}
	for f in report.get("flashes", []) + report.get("inverted", []):
		beats[int(f)] = true
	var inside: Array = []
	for i in range(int(win["first"]), int(win["last"]) + 1):
		if not beats.has(i):
			inside.append(i)
	if inside.is_empty():
		out.errors.append("%s: every frame of the effect's window (frames %d-%d) is a flash or an inverted frame, so there is no frame to read colors from: give a clip with more of the effect, or a still with --image" % [report_path, int(win["first"]), int(win["last"])])
		return out
	var picks: Array = []
	var want := mini(6, inside.size())
	for k in want:
		picks.append(inside[int(round(float(k) * float(inside.size() - 1) / float(maxi(want - 1, 1))))])
	var opts := {}
	if report.get("crop") is Array:
		var c: Array = report["crop"]
		opts["crop"] = "%d,%d,%d,%d" % [int(c[0]), int(c[1]), int(c[2]), int(c[3])]
	if float(report.get("start", 0.0)) > 0.0:
		opts["start"] = report["start"]
	var wanted: Array = picks.duplicate()
	var shot = report.get("shot_frames")
	var bg_index := int(shot[0]) if shot is Array and not shot.is_empty() else -1
	if bg_index >= 0 and not beats.has(bg_index) and bg_index < int(win["first"]):
		wanted.append(bg_index)
	var frames := Reader.extract_frames(clip, wanted, opts, 640)
	if frames.size() != wanted.size():
		out.errors.append("ffmpeg could not extract frames %s from %s (it needs ffmpeg and ffprobe on PATH, or FFMPEG_BIN and FFPROBE_BIN)" % [str(wanted), clip])
		return out
	if wanted.size() > picks.size():
		out.background = frames.pop_back()
	out["frame_width"] = (frames[0] as Image).get_width() if not frames.is_empty() else 0
	if report.get("effect_box") is Array:
		var eb: Array = report["effect_box"]
		var src := Vector2(float(report["size"][0]), float(report["size"][1]))
		var offset := Vector2.ZERO
		if report.get("crop") is Array:
			offset = Vector2(float(report["crop"][0]), float(report["crop"][1]))
			src = Vector2(float(report["crop"][2]), float(report["crop"][3]))
		for k in frames.size():
			var img: Image = frames[k]
			var scale := float(img.get_width()) / src.x
			var box := Rect2((Vector2(float(eb[0]), float(eb[1])) - offset) * scale, Vector2(float(eb[2]), float(eb[3])) * scale)
			box = box.grow(maxf(box.size.x, box.size.y) * 0.1)
			var r := Rect2i(box).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
			if r.size.x >= 8 and r.size.y >= 8:
				frames[k] = img.get_region(r)
	out.images = frames
	out.frames = picks
	out.ok = true
	return out


static func stitch(images: Array) -> Image:
	if images.size() == 1:
		return images[0]
	var w := 0
	var h := 0
	for img in images:
		w += (img as Image).get_width() + 4
		h = maxi(h, (img as Image).get_height())
	var canvas := Image.create(w, h, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(0, 0, 0, 0))
	var x := 0
	for img in images:
		var src: Image = (img as Image).duplicate()
		src.convert(Image.FORMAT_RGBA8)
		canvas.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i(x, 0))
		x += src.get_width() + 4
	return canvas


static func extract(images: Array, name: String, sources: Array, background = null) -> Dictionary:
	var files: Array = []
	for s in sources:
		files.append(str(s).get_file())
	var source := ", ".join(files)
	if images.is_empty():
		return Draft.draft({}, name, source if source != "" else "no picture")
	var opts := {"frame_size": (images[0] as Image).get_size(), "name": source}
	if background is Image:
		var bg_reading := Picture.read(background)
		var colors: Array = []
		for e in bg_reading.get("palette", {}).get("clusters", []):
			if float(e["share"]) >= 0.01:
				colors.append(Color(e["color"]))
		opts["background_colors"] = colors
	var reading := Picture.read(stitch(images), opts)
	if not reading.get("ok", false):
		return Draft.draft({}, name, source)
	return Draft.draft(reading, name, source)


static func apply_clip(style: Dictionary, clip: Dictionary) -> void:
	var report: Dictionary = clip.report
	style["frame_step"] = int(report.get("frame_step", 0))
	style["_frame_step"] = "measured: %s drawings a second from the clip's holds (%s)" % [str(report.get("drawings_per_s", 0)), str(report.get("clip", "")).get_file()]
	var extracted: Dictionary = style.get("_extracted", {})
	extracted["clip"] = {
		"clip": str(report.get("clip", "")).get_file(),
		"frames": clip.frames,
		"fps": report.get("fps", 0),
		"drawings_per_s": report.get("drawings_per_s", 0),
		"frame_step": style["frame_step"],
		"background_from": "the shot's first frame, before the effect" if clip.get("background") is Image else "the frames themselves",
		"warnings": report.get("warnings", []),
	}
	style["_extracted"] = extracted
	style["summary"] = str(style.get("summary", "")) + " frame_step %d from the clip's holds (%s drawings a second), colors from %d of its frames." % [int(style["frame_step"]), str(report.get("drawings_per_s", 0)), clip.frames.size()]


func _done(errors: Array, out_path: String, style: Dictionary) -> void:
	for e in errors:
		print("ERROR: ", e)
	print("MVFX_STYLE ", JSON.stringify({"ok": errors.is_empty(), "out": out_path, "style": style, "errors": errors}, "", false))
	quit(0 if errors.is_empty() else 1)


static func _os_path(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	return p
