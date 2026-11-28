extends Node

const Spec := preload("../runtime/spec.gd")

const TEXTURE_EXT := ["png", "jpg", "jpeg", "webp", "tga", "bmp", "exr", "hdr"]
const MESH_EXT := ["obj", "glb", "gltf"]
const CELL := 128
const GAP := 6
const TEXT_H := 16
const HEADER_H := 40
const LINE_CHARS := 42
const COLS := 4

var _errors: Array = []
var _warnings: Array = []


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	_run.call_deferred()


static func parse_args(argv: PackedStringArray) -> Dictionary:
	var out := {}
	var i := 0
	while i < argv.size():
		var a := argv[i]
		if a.begins_with("--"):
			if i + 1 < argv.size() and not argv[i + 1].begins_with("--"):
				out[a.substr(2)] = argv[i + 1]
				i += 1
			else:
				out[a.substr(2)] = "true"
		i += 1
	return out


static func project_path(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://") or p.is_absolute_path():
		return p.simplify_path()
	return ("res://" + p).simplify_path()


static func os_path(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	return p


func _finish(report: Dictionary) -> void:
	report["errors"] = _errors
	report["warnings"] = _warnings
	report["ok"] = _errors.is_empty()
	for e in _errors:
		print("ERROR: ", e)
	for w in _warnings:
		print("WARNING: ", w)
	print("MVFX_ASSETS ", JSON.stringify(report))
	get_tree().quit(0 if _errors.is_empty() else 1)


func _run() -> void:
	var args := parse_args(OS.get_cmdline_user_args())
	if not args.has("dir"):
		_errors.append("--dir <folder> is required")
		_finish({})
		return
	var dir := project_path(args["dir"])
	if not DirAccess.dir_exists_absolute(os_path(dir)):
		_errors.append("--dir: folder not found: %s" % dir)
		_finish({})
		return
	var manifest_path := project_path(args.get("manifest", dir.path_join("assets.json")))
	var mdir := manifest_path.get_base_dir()

	var data := {"assets": {}}
	if FileAccess.file_exists(manifest_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
		if not (parsed is Dictionary):
			_errors.append("%s is not valid JSON; fix it first, nothing was changed" % manifest_path)
			_finish({"manifest": manifest_path})
			return
		data = parsed
	if not (data.get("assets") is Dictionary):
		data["assets"] = {}
	var assets: Dictionary = data["assets"]

	var known := {}
	for name in assets:
		var p := _entry_path(assets[name])
		if p != "":
			known[Spec.resolve_path(p, mdir).simplify_path()] = name

	var files: Array = []
	_scan(dir, files)
	files.sort()
	var added: Array = []
	for f in files:
		if known.has(f):
			continue
		var ext: String = f.get_extension().to_lower()
		var kind := "mesh" if ext in MESH_EXT else "texture"
		var entry := {"path": _relative(f, mdir), "kind": kind}
		if kind == "texture":
			var img := _load_image(f)
			if img == null:
				_warnings.append("%s: could not be read as an image; skipped" % f)
				continue
			var m := measure(img)
			entry["tiles"] = m.tiles
			entry["srgb"] = m.srgb
		entry["description"] = ""
		var name := _free_name(f.get_file().get_basename(), assets)
		assets[name] = entry
		known[f] = name
		added.append(name)

	if not added.is_empty():
		var out := FileAccess.open(os_path(manifest_path), FileAccess.WRITE)
		if out == null:
			_errors.append("could not write %s" % manifest_path)
		else:
			out.store_string(JSON.stringify(data, "  ", false) + "\n")
			out.close()
			print("wrote %s (%d added)" % [manifest_path, added.size()])

	var missing: Array = []
	var undescribed: Array = []
	var textures: Array = []
	var meshes: Array = []
	for name in assets:
		var e = assets[name]
		var p := _entry_path(e)
		var full := Spec.resolve_path(p, mdir)
		if p == "" or not FileAccess.file_exists(full):
			missing.append(name)
			continue
		if not (e is Dictionary) or str(e.get("description", "")).strip_edges() == "":
			undescribed.append(name)
		var kind: String = e.get("kind", "texture") if e is Dictionary else ("mesh" if p.get_extension().to_lower() in MESH_EXT else "texture")
		if kind == "mesh":
			meshes.append(name)
		else:
			textures.append(name)
	for name in missing:
		_warnings.append("assets.%s: file not found: %s" % [name, _entry_path(assets[name])])
	for name in undescribed:
		_warnings.append("assets.%s has no description: say what it shows, how it tiles, which way it flows and which channel holds what" % name)

	var report := {"manifest": manifest_path, "added": added, "kept": assets.size() - added.size(), "missing": missing, "undescribed": undescribed, "textures": textures.size(), "meshes": meshes}
	if DisplayServer.get_name() == "headless":
		_warnings.append("no sheet: it needs a window. Run without --headless to draw it")
	elif textures.is_empty():
		_warnings.append("no sheet: the manifest has no textures")
	else:
		var sheet_path := project_path(args.get("sheet", mdir.path_join("assets.sheet.png")))
		var sheet := await _sheet(assets, textures, meshes, mdir, manifest_path)
		DirAccess.make_dir_recursive_absolute(os_path(sheet_path).get_base_dir())
		if sheet.save_png(os_path(sheet_path)) != OK:
			_errors.append("could not write %s" % sheet_path)
		else:
			print("wrote ", os_path(sheet_path))
			report["sheet"] = sheet_path
	_finish(report)


static func _entry_path(e) -> String:
	if e is String:
		return e
	if e is Dictionary and e.get("path") is String:
		return e["path"]
	return ""


func _scan(dir: String, out: Array) -> void:
	var d := DirAccess.open(os_path(dir))
	if d == null:
		return
	d.include_hidden = false
	for f in d.get_files():
		var ext := f.get_extension().to_lower()
		if f.ends_with(".sheet.png") or f.ends_with(".frame.png"):
			continue
		if ext in TEXTURE_EXT or ext in MESH_EXT:
			out.append(dir.path_join(f).simplify_path())
	for sub in d.get_directories():
		if sub.begins_with(".") or sub == "addons":
			continue
		_scan(dir.path_join(sub), out)


static func _relative(f: String, mdir: String) -> String:
	var base := mdir.trim_suffix("/") + "/"
	if f.begins_with(base):
		return f.substr(base.length())
	return f


static func _free_name(stem: String, assets: Dictionary) -> String:
	var s := ""
	for c in stem.to_lower():
		s += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") else "_"
	if s == "" or not (s[0] >= "a" and s[0] <= "z"):
		s = "tex_" + s
	var name := s
	var n := 2
	while assets.has(name):
		name = "%s_%d" % [s, n]
		n += 1
	return name


static func _load_image(path: String) -> Image:
	var img := Image.new()
	if img.load(os_path(path)) != OK:
		return null
	if img.is_compressed():
		img.decompress()
	return img


static func _luma(c: Color) -> float:
	return c.r * 0.299 + c.g * 0.587 + c.b * 0.114


static func measure(img: Image) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var sx: int = max(1, w / 256)
	var sy: int = max(1, h / 256)
	var has_alpha := img.detect_alpha() != Image.ALPHA_NONE
	var border := 0.0
	for x in range(0, w, sx):
		for y in [0, h - 1]:
			var c := img.get_pixel(x, y)
			border = max(border, c.a if has_alpha else _luma(c))
	for y in range(0, h, sy):
		for x in [0, w - 1]:
			var c := img.get_pixel(x, y)
			border = max(border, c.a if has_alpha else _luma(c))
	var gray := true
	var inner_u := 0.0
	var inner_v := 0.0
	var n := 0
	for y in range(0, h - 1, sy):
		for x in range(0, w - 1, sx):
			var c := img.get_pixel(x, y)
			if gray and (abs(c.r - c.g) > 0.02 or abs(c.g - c.b) > 0.02):
				gray = false
			inner_u += abs(_luma(c) - _luma(img.get_pixel(x + 1, y)))
			inner_v += abs(_luma(c) - _luma(img.get_pixel(x, y + 1)))
			n += 1
	inner_u /= max(n, 1)
	inner_v /= max(n, 1)
	var wrap_u := 0.0
	var nu := 0
	for y in range(0, h, sy):
		wrap_u += abs(_luma(img.get_pixel(0, y)) - _luma(img.get_pixel(w - 1, y)))
		nu += 1
	wrap_u /= max(nu, 1)
	var wrap_v := 0.0
	var nv := 0
	for x in range(0, w, sx):
		wrap_v += abs(_luma(img.get_pixel(x, 0)) - _luma(img.get_pixel(x, h - 1)))
		nv += 1
	wrap_v /= max(nv, 1)
	var seam_u: float = wrap_u / max(inner_u, 0.002)
	var seam_v: float = wrap_v / max(inner_v, 0.002)
	var tiles := "none"
	var why := ""
	if border < 0.02:
		why = "empty border: one shape, clamp it"
	else:
		var tu := seam_u < 2.0
		var tv := seam_v < 2.0
		tiles = "both" if tu and tv else ("u" if tu else ("v" if tv else "none"))
		why = "wrap step %.1fx (u), %.1fx (v) a neighbor step" % [seam_u, seam_v]
	return {"tiles": tiles, "srgb": not gray, "seam_u": snappedf(seam_u, 0.01), "seam_v": snappedf(seam_v, 0.01), "why": why}


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw


static func tiled_view(img: Image) -> Image:
	var src := img.duplicate() as Image
	if src.get_format() != Image.FORMAT_RGBA8:
		src.convert(Image.FORMAT_RGBA8)
	var k: float = float(CELL) / float(max(src.get_width(), src.get_height()))
	var tw: int = max(1, int(round(src.get_width() * k)))
	var th: int = max(1, int(round(src.get_height() * k)))
	src.resize(tw, th, Image.INTERPOLATE_LANCZOS)
	var out := Image.create(tw * 2, th * 2, false, Image.FORMAT_RGBA8)
	for i in 2:
		for j in 2:
			out.blit_rect(src, Rect2i(0, 0, tw, th), Vector2i(i * tw, j * th))
	return out


func _label(parent: Node, text: String, pos: Vector2, size: int, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)


static func wrap_lines(text: String, chars: int, max_lines: int) -> PackedStringArray:
	var lines := PackedStringArray()
	var line := ""
	var words := text.split(" ", false)
	for i in words.size():
		var w: String = words[i]
		var next := w if line == "" else line + " " + w
		if next.length() <= chars:
			line = next
			continue
		lines.append(line)
		line = w
		if lines.size() == max_lines:
			lines[max_lines - 1] = lines[max_lines - 1].left(chars - 3) + "..."
			return lines
	if line != "":
		lines.append(line)
	return lines


func _sheet(assets: Dictionary, textures: Array, meshes: Array, mdir: String, manifest_path: String) -> Image:
	var card_w := CELL * 2 + GAP
	var card_h := CELL * 2 + TEXT_H * 5 + GAP
	var cols: int = min(COLS, textures.size())
	var rows: int = int(ceil(float(textures.size()) / float(cols)))
	var width: int = max(cols * card_w + GAP, 640)
	var height := HEADER_H + rows * card_h + GAP
	var vp := SubViewport.new()
	vp.size = Vector2i(width, height)
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06)
	bg.size = Vector2(width, height)
	vp.add_child(bg)
	_label(vp, "%s  ·  %d textures" % [manifest_path, textures.size()], Vector2(GAP, 2), 13, Color(0.86, 0.86, 0.9))
	var mesh_line := "each tiled 2x2: a seam shows as a line through the middle  ·  meshes: " + (", ".join(meshes) if not meshes.is_empty() else "none")
	_label(vp, mesh_line, Vector2(GAP, 20), 11, Color(0.62, 0.64, 0.7))
	for i in textures.size():
		var name: String = textures[i]
		var e = assets[name]
		var entry: Dictionary = e if e is Dictionary else {"path": e}
		var img := _load_image(Spec.resolve_path(entry["path"], mdir))
		var x := GAP + (i % cols) * card_w
		var y := HEADER_H + (i / cols) * card_h
		if img == null:
			_label(vp, "%s: unreadable" % name, Vector2(x, y), 12, Color(1, 0.4, 0.3))
			continue
		var m := measure(img)
		var rect := TextureRect.new()
		rect.texture = ImageTexture.create_from_image(tiled_view(img))
		rect.position = Vector2(x, y)
		rect.size = Vector2(CELL * 2, CELL * 2)
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		vp.add_child(rect)
		var ty := y + CELL * 2 + 1
		_label(vp, "%s  %dx%d" % [name, img.get_width(), img.get_height()], Vector2(x, ty), 12, Color(0.92, 0.92, 0.96))
		var said := "manifest: tiles %s, srgb %s" % [entry.get("tiles", "both"), str(entry.get("srgb", false))]
		var seen := "measured: tiles %s, srgb %s" % [m.tiles, str(m.srgb)]
		var agree: bool = str(entry.get("tiles", "both")) == m.tiles and bool(entry.get("srgb", false)) == m.srgb
		_label(vp, said, Vector2(x, ty + TEXT_H), 11, Color(0.62, 0.64, 0.7))
		_label(vp, seen, Vector2(x, ty + TEXT_H * 2), 11, Color(0.62, 0.64, 0.7) if agree else Color(1.0, 0.62, 0.3))
		var desc := str(entry.get("description", "")).strip_edges()
		if desc == "":
			_label(vp, "no description yet", Vector2(x, ty + TEXT_H * 3), 11, Color(1.0, 0.45, 0.35))
		else:
			var lines := wrap_lines(desc, LINE_CHARS, 2)
			for k in lines.size():
				_label(vp, lines[k], Vector2(x, ty + TEXT_H * (3 + k)), 11, Color(0.62, 0.64, 0.7))
	add_child(vp)
	await _frames(3)
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img
