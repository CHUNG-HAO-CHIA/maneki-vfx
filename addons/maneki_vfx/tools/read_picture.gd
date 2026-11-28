extends SceneTree

const Reader := preload("picture_reader.gd")
const Draft := preload("style_draft.gd")
const Style := preload("../runtime/style.gd")

const ZOOM_LONG := 960


func _init() -> void:
	var args := _args(OS.get_cmdline_user_args())
	var errors: Array = []
	var image_path: String = args.get("image", "")
	if image_path == "":
		_done({"ok": false, "errors": ["--image <picture.png> is required"]})
		return
	var img := Reader.load_image(image_path)
	if img == null:
		_done({"ok": false, "errors": ["could not read the picture %s: %s" % [image_path, Reader.load_problem(image_path)]]})
		return
	var crop := Rect2i()
	if args.has("crop"):
		crop = Reader.parse_rect(args["crop"])
		if not crop.has_area():
			_done({"ok": false, "errors": ["--crop must be x,y,w,h in the picture's pixels (got \"%s\")" % args["crop"]]})
			return
	var frame := img.get_size()
	if args.has("frame"):
		var parts: PackedStringArray = str(args["frame"]).to_lower().split("x")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			_done({"ok": false, "errors": ["--frame must be WxH, the size of the whole game view the picture was cut from (got \"%s\")" % args["frame"]]})
			return
		frame = Vector2i(int(parts[0]), int(parts[1]))
	var name: String = args.get("name", image_path.get_file().get_basename())
	var whole := Reader.read(img, {"frame_size": frame, "name": image_path.get_file()})
	if not whole.ok:
		_done({"ok": false, "errors": whole.errors})
		return
	var reading := whole
	if crop.has_area():
		var bg: Array = []
		for e in whole["palette"]["background"]:
			bg.append(Color(e["color"]))
		reading = Reader.read(img, {"crop": crop, "frame_size": frame, "background_colors": bg, "grid": whole["pixel_grid"], "name": image_path.get_file()})
		if not reading.ok:
			_done({"ok": false, "errors": reading.errors})
			return
		reading["whole"] = {"roles": whole["roles"], "background": whole["palette"]["background"].slice(0, 4), "summary": whole["summary"]}
	for line in reading["summary"]:
		print(line)
	var result := {"ok": true, "errors": errors, "ms": reading["ms"] + (whole["ms"] if crop.has_area() else 0)}
	if args.has("out"):
		if _write_json(args["out"], reading):
			result["report"] = args["out"]
		else:
			errors.append("could not write %s" % args["out"])
	if args.has("zoom"):
		var region := img.get_region(crop) if crop.has_area() else img
		if _write_zoom(region, args["zoom"]):
			result["zoom"] = args["zoom"]
		else:
			errors.append("could not write %s" % args["zoom"])
	if args.has("style"):
		var source := image_path.get_file() + (" (region %d,%d,%d,%d)" % [crop.position.x, crop.position.y, crop.size.x, crop.size.y] if crop.has_area() else "")
		var style := Draft.draft(reading, name, source)
		var checked := Style.check(style, args["style"])
		if not checked.ok:
			errors.append_array(checked.errors)
		elif _write_json(args["style"], style):
			result["style"] = args["style"]
		else:
			errors.append("could not write %s" % args["style"])
	result["ok"] = errors.is_empty()
	result["roles"] = reading["roles"]
	_done(result)


static func _args(argv: PackedStringArray) -> Dictionary:
	var out := {}
	var i := 0
	while i < argv.size():
		var a := argv[i]
		if a.begins_with("--") and i + 1 < argv.size() and not argv[i + 1].begins_with("--"):
			out[a.substr(2)] = argv[i + 1]
			i += 1
		elif a.begins_with("--"):
			out[a.substr(2)] = "true"
		i += 1
	return out


static func _os_path(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	return p


static func _write_json(path: String, data: Dictionary) -> bool:
	var target := _os_path(path)
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "  ", false) + "\n")
	f.close()
	print("wrote ", target)
	return true


static func zoomed(region: Image) -> Image:
	var k := maxi(1, int(floor(float(ZOOM_LONG) / float(maxi(region.get_width(), region.get_height())))))
	var out: Image = region.duplicate()
	out.convert(Image.FORMAT_RGBA8)
	if k > 1:
		out.resize(region.get_width() * k, region.get_height() * k, Image.INTERPOLATE_NEAREST)
	return out


static func _write_zoom(region: Image, path: String) -> bool:
	var target := _os_path(path)
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if zoomed(region).save_png(target) != OK:
		return false
	print("wrote ", target)
	return true


func _done(result: Dictionary) -> void:
	for e in result.get("errors", []):
		print("ERROR: ", e)
	print("MVFX_PICTURE ", JSON.stringify(result, "", false))
	quit(0 if result.get("ok", false) else 1)
