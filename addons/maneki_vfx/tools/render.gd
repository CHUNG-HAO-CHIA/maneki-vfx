extends Node

const Vfx := preload("../maneki_vfx.gd")
const Stage := preload("stage.gd")
const Spec := preload("../runtime/spec.gd")

const GAP := 4
const LABEL_H := 16
const HEADER_H := 22
const SPARSE_SPREAD := 0.3

var _args := {}
var _errors: Array = []
var _warnings: Array = []
var _log = null
var _source: SubViewport
var _converter: SubViewport
var _layout: Array = []

const LINEAR_TO_SRGB := """shader_type canvas_item;
render_mode unshaded;
void fragment() {
	vec3 c = clamp(texture(TEXTURE, UV).rgb, 0.0, 1.0);
	vec3 lo = c * 12.92;
	vec3 hi = 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055;
	COLOR = vec4(mix(hi, lo, step(c, vec3(0.0031308))), 1.0);
}
"""


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	_args = parse_args(OS.get_cmdline_user_args())
	if ClassDB.class_exists("Logger"):
		var script = load("res://addons/maneki_vfx/tools/error_log.gd")
		if script != null:
			_log = script.new()
			OS.call("add_logger", _log)
	_run.call_deferred()


static func parse_args(argv: PackedStringArray) -> Dictionary:
	var out := {}
	var i := 0
	while i < argv.size():
		var a := argv[i]
		if a.begins_with("--"):
			var key := a.substr(2)
			if i + 1 < argv.size() and not argv[i + 1].begins_with("--"):
				out[key] = argv[i + 1]
				i += 1
			else:
				out[key] = "true"
		i += 1
	return out


static func parse_size(text: String, fallback: Vector2i) -> Vector2i:
	var parts := text.to_lower().split("x")
	if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
		return Vector2i(max(int(parts[0]), 16), max(int(parts[1]), 16))
	return fallback


func _finish(report: Dictionary) -> void:
	if _log != null:
		for line in _log.shader_errors:
			_errors.append("shader: " + line)
		for line in _log.script_errors:
			_errors.append("runtime: " + line)
	report["seconds"] = snappedf(float(Time.get_ticks_msec()) / 1000.0, 0.01)
	report["frames_drawn"] = Engine.get_frames_drawn()
	report["errors"] = _errors
	report["warnings"] = _warnings
	report["ok"] = _errors.is_empty()
	for e in _errors:
		print("ERROR: ", e)
	for w in _warnings:
		print("WARNING: ", w)
	print("MVFX_REPORT ", JSON.stringify(report))
	get_tree().quit(0 if _errors.is_empty() else 1)


func _frames(n: int) -> void:
	for i in n + (1 if _converter != null else 0):
		await get_tree().process_frame
		RenderingServer.force_draw(false)


func _grab() -> Image:
	return (_converter if _converter != null else _source).get_texture().get_image()


func _watch(vp: SubViewport) -> void:
	_source = vp
	if not vp.use_hdr_2d:
		return
	_converter = SubViewport.new()
	_converter.size = vp.size
	_converter.disable_3d = true
	_converter.transparent_bg = false
	_converter.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var rect := TextureRect.new()
	rect.texture = vp.get_texture()
	rect.size = Vector2(vp.size)
	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = LINEAR_TO_SRGB
	mat.shader = shader
	rect.material = mat
	_converter.add_child(rect)
	add_child(_converter)


func _run() -> void:
	var spec_path: String = _args.get("spec", "")
	if spec_path == "":
		_errors.append("--spec <file> is required")
		_finish({})
		return
	var options := {}
	if _args.has("style"):
		options["style"] = _args["style"]
	if _args.has("manifest"):
		options["manifest"] = _args["manifest"]
	var loaded := Vfx.load_effect(spec_path, options)
	_warnings.append_array(loaded.warnings)
	if not loaded.ok:
		_errors.append_array(loaded.errors)
		_finish({"spec": spec_path})
		return
	var player: Node = loaded.player
	var spec: Dictionary = loaded.spec
	if player.spec().has("sustain"):
		player.set_loops(int(player.spec()["preview"].get("loops", 2)))
	var report := {"spec": spec_path, "space": spec["space"], "duration": player.duration(), "godot_only": loaded.godot_only}

	if OS.has_feature("movie"):
		await _movie(player)
		_finish(report)
		return

	if _args.has("reference"):
		var comparison = load(get_script().resource_path.get_base_dir().path_join("reference_sheet.gd")).new()
		await comparison.run(self, player, spec, report)
		_finish(report)
		return

	var tile := parse_size(_args.get("tile", ""), Vector2i(256, 192))
	var single := _args.has("frame")
	if single:
		tile = parse_size(_args.get("size", ""), Vector2i(960, 540))

	var vp := SubViewport.new()
	vp.size = tile
	vp.own_world_3d = true
	vp.transparent_bg = false
	if spec["space"] == "3d":
		vp.msaa_3d = Viewport.MSAA_4X
	else:
		vp.msaa_2d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var stage := Stage.new()
	stage.build(vp, player)
	if stage.model != null:
		_warnings.append_array(stage.model.warnings)
	_watch(vp)

	var view := TextureRect.new()
	view.texture = vp.get_texture()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	add_child(view)

	var total: float = player.duration()
	for i in 6:
		player.seek(total * float(i) / 6.0)
		await _frames(2)

	var out_path: String = _args.get("out", "")
	if single:
		var t := frame_time(float(_args["frame"]), total, spec.get("loop", false))
		player.seek(t)
		await _frames(3)
		if out_path == "":
			out_path = spec_path.get_basename() + ".frame.png"
		_save(_grab(), out_path)
		report["frame"] = out_path
		report["time"] = t
		_finish(report)
		return

	var cols: int = clampi(int(_args.get("cols", "6")), 2, 12)
	var is_3d: bool = spec["space"] == "3d"
	var count := cols * 2
	var times: Array[float] = []
	for i in count:
		times.append(snappedf(total * (float(i) + 0.35) / float(count), 0.001))
	var strip_n := cols * 2
	var strip_at := 0.0
	if _args.has("strip-at"):
		strip_at = float(_args["strip-at"])
	else:
		var first := INF
		for e in spec.get("events", []):
			first = min(first, float(e["at"]))
		for l in spec["layers"]:
			if l["type"] == "screen_flash" and l.get("mode") != "dim":
				first = min(first, float(l.get("start", 0.0)))
		strip_at = max(first - 2.0 / 60.0, 0.0) if first != INF else 0.0
	strip_at = clampf(strip_at, 0.0, max(total - float(strip_n) / 60.0, 0.0))
	var strip_times: Array[float] = []
	for i in strip_n:
		strip_times.append(snappedf(strip_at + float(i) / 60.0, 0.0001))

	var rows: Array = []
	var coverage: Array = []
	var passes: Array = Stage.CAMERAS_3D if is_3d else [["", 0.0, 0.0]]
	for p in passes.size():
		var cam: Array = passes[p]
		if is_3d:
			stage.set_view(cam[1], cam[2])
		var background := await _background(vp, player)
		var wanted: Array[float] = times if p == 0 else _every_other(times)
		var tiles: Array = []
		var labels: Array = []
		var measured: Array = []
		var backgrounds: Array = []
		for t in wanted:
			player.seek(t)
			await _frames(2)
			var img := _grab()
			tiles.append(img)
			labels.append("%.3fs%s" % [t, (" " + cam[0]) if is_3d else ""])
			if p == 0:
				var still := img
				var lights: Array = player.core.layers.filter(func(l): return l.node is Light3D or l.node is Light2D)
				if player.core.shake_offset != Vector2.ZERO or not lights.is_empty():
					player.drive_camera = false
					player.core._release_camera()
					player.seek(t)
					for l in lights:
						l.node.visible = false
					await _frames(2)
					still = _grab()
					player.drive_camera = true
					player.seek(t)
				measured.append(still)
				if stage.has_model():
					backgrounds.append(await _background(vp, player))
				coverage.append(1.0 if _flash_on(spec, t) else snappedf(_coverage(still, backgrounds[-1] if stage.has_model() else background), 0.001))
		for r in range(0, tiles.size(), cols):
			rows.append({"tiles": tiles.slice(r, r + cols), "labels": labels.slice(r, r + cols), "size": tile})
		if p == 0:
			var strip_tiles: Array = []
			var strip_labels: Array = []
			var small := Vector2i(tile.x / 2, tile.y / 2)
			for t in strip_times:
				player.seek(t)
				await _frames(2)
				var img := _grab()
				img.resize(small.x, small.y, Image.INTERPOLATE_LANCZOS)
				strip_tiles.append(img)
				strip_labels.append("%.3f" % t)
			rows.append({"tiles": strip_tiles, "labels": strip_labels, "size": small, "strip": true})
			_check_coverage(coverage, measured, backgrounds if stage.has_model() else background)
		if _args.has("frames-dir"):
			for i in tiles.size():
				_save(tiles[i], str(_args["frames-dir"]).path_join("%s_%s.png" % [cam[0] if is_3d else "frame", ("%.3f" % wanted[i]).replace(".", "_")]))

	if is_3d and rows.size() >= 4:
		var strip_row = rows[2]
		rows.remove_at(2)
		rows.append(strip_row)

	var style_name: String = str(_args.get("style", spec.get("style", "none")))
	var header := "%s  ·  %s  ·  %.2fs  ·  style: %s  ·  rows: frames through the effect%s, then %d consecutive frames at 60 fps from %.3fs" % [
		spec.get("name", spec_path.get_file()), spec["space"], total, style_name,
		" (front, then high camera)" if is_3d else "", strip_n, strip_at,
	]
	var sheet := await _compose(rows, header)
	if out_path == "":
		out_path = spec_path.trim_suffix(".json").trim_suffix(".vfx") + ".sheet.png"
	_save(sheet, out_path)
	report["sheet"] = out_path
	report["times"] = times
	report["strip_times"] = strip_times
	report["coverage"] = coverage
	report["layout"] = _layout[0] + _layout[1] if _layout.size() >= 2 else []
	_finish(report)


static func frame_time(requested: float, total: float, looping: bool) -> float:
	if looping:
		return maxf(requested, 0.0)
	return clampf(requested, 0.0, total)


func _every_other(times: Array[float]) -> Array[float]:
	var out: Array[float] = []
	for i in range(0, times.size(), 2):
		out.append(times[i])
	return out


func _background(vp: SubViewport, player: Node) -> Image:
	var parent := player.get_parent()
	parent.remove_child(player)
	await _frames(2)
	var img := _grab()
	parent.add_child(player)
	await _frames(1)
	return img


func _flash_on(spec: Dictionary, t: float) -> bool:
	var t_eff := Spec.effect_time(spec, t)
	for l in spec["layers"]:
		var full_screen: bool = (l["type"] == "screen_flash" and l.get("mode") != "dim") or l["type"] == "screen"
		if not full_screen or not l.get("enabled", true):
			continue
		var since: float = t_eff - float(l.get("start", 0.0))
		if since >= 0.0 and since <= float(l.get("life", 0.0)):
			return true
	return false


func _coverage(img: Image, background: Image) -> float:
	var hits := 0
	var n := 0
	for y in range(0, img.get_height(), 3):
		for x in range(0, img.get_width(), 3):
			var a := img.get_pixel(x, y)
			var b := background.get_pixel(x, y)
			if abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) > 0.06:
				hits += 1
			n += 1
	return float(hits) / float(max(n, 1))


static func spread(img: Image, background: Image) -> float:
	var lo := Vector2i(img.get_width(), img.get_height())
	var hi := Vector2i(-1, -1)
	for y in range(0, img.get_height(), 3):
		for x in range(0, img.get_width(), 3):
			var a := img.get_pixel(x, y)
			var b := background.get_pixel(x, y)
			if abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) > 0.06:
				lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
				hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	if hi.x < 0:
		return 0.0
	return maxf(float(hi.x - lo.x) / float(img.get_width()), float(hi.y - lo.y) / float(img.get_height()))


static func small_advice(peak: float, reach: float) -> String:
	if peak >= 0.01 or reach >= SPARSE_SPREAD:
		return ""
	return "the effect covers under 1% of the frame at its largest and stays within a small part of it: lower preview.extent so it can be judged"


func _check_coverage(coverage: Array, tiles: Array, backgrounds) -> void:
	var peak := 0.0
	var peak_i := -1
	for i in coverage.size():
		if coverage[i] > peak and coverage[i] < 0.9:
			peak = coverage[i]
			peak_i = i
	var plain: Array = coverage.filter(func(c): return c < 0.9)
	if not plain.is_empty() and plain.max() < 0.003:
		_warnings.append("nothing shows in any frame: the effect may be outside the camera (see preview.extent and preview.center), fully eroded, or its opacity or alpha may be 0")
		return
	if peak_i < 0:
		return
	var img: Image = tiles[peak_i]
	var background: Image = backgrounds[peak_i] if backgrounds is Array else backgrounds
	var edge := 0
	var n := 0
	for x in range(0, img.get_width(), 2):
		for y in [1, img.get_height() - 2]:
			var a := img.get_pixel(x, y)
			var b := background.get_pixel(x, y)
			if abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) > 0.12:
				edge += 1
			n += 1
	for y in range(0, img.get_height(), 2):
		for x in [1, img.get_width() - 2]:
			var a := img.get_pixel(x, y)
			var b := background.get_pixel(x, y)
			if abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) > 0.12:
				edge += 1
			n += 1
	if float(edge) / float(max(n, 1)) > 0.2:
		_warnings.append("the effect runs off the frame at its largest: raise preview.extent so the sheet shows all of it")
	var advice := small_advice(peak, spread(img, background) if peak < 0.01 else 1.0)
	if advice != "":
		_warnings.append(advice)


func _compose(rows: Array, header: String) -> Image:
	var width := 0
	var height := HEADER_H + GAP
	for row in rows:
		var size: Vector2i = row["size"]
		width = max(width, row["tiles"].size() * (size.x + GAP) + GAP)
		height += size.y + LABEL_H + GAP
	var vp := SubViewport.new()
	vp.size = Vector2i(width, height)
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06)
	bg.size = Vector2(width, height)
	vp.add_child(bg)
	var title := Label.new()
	title.text = header
	title.position = Vector2(GAP + 2, 2)
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.86, 0.86, 0.9))
	vp.add_child(title)
	var y := HEADER_H + GAP
	_layout = []
	for row in rows:
		var size: Vector2i = row["size"]
		var rects: Array = []
		for i in row["tiles"].size():
			rects.append([GAP + i * (size.x + GAP), y, size.x, size.y])
			var rect := TextureRect.new()
			rect.texture = ImageTexture.create_from_image(row["tiles"][i])
			rect.position = Vector2(GAP + i * (size.x + GAP), y)
			rect.size = Vector2(size)
			vp.add_child(rect)
			var label := Label.new()
			label.text = row["labels"][i]
			label.position = Vector2(GAP + i * (size.x + GAP) + 2, y + size.y - 1)
			label.add_theme_font_size_override("font_size", 11)
			label.add_theme_color_override("font_color", Color(0.62, 0.64, 0.7))
			vp.add_child(label)
		_layout.append(rects)
		y += size.y + LABEL_H + GAP
	add_child(vp)
	await _frames(3)
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img


func _save(img: Image, path: String) -> void:
	var target := path
	if target.begins_with("res://") or target.begins_with("user://"):
		target = ProjectSettings.globalize_path(target)
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var err := img.save_png(target)
	if err != OK:
		_errors.append("could not write %s (error %d)" % [target, err])
	else:
		print("wrote ", target)


func _movie(player: Node) -> void:
	var stage := Stage.new()
	stage.build(get_viewport(), player)
	for i in 4:
		await get_tree().process_frame
	player.play()
	if player.spec().get("loop", false):
		await get_tree().create_timer(player.duration() * 2.0).timeout
	else:
		await player.finished
	await get_tree().process_frame
