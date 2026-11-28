extends Node

const Vfx := preload("../maneki_vfx.gd")
const Stage := preload("stage.gd")
const Render := preload("render.gd")

const GAP := 4
const LABEL_W := 92
const LABEL_H := 14
const HEADER_H := 20

var _errors: Array = []
var _warnings: Array = []
var _log = null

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
	if ClassDB.class_exists("Logger"):
		var script = load("res://addons/maneki_vfx/tools/error_log.gd")
		if script != null:
			_log = script.new()
			OS.call("add_logger", _log)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
		RenderingServer.force_draw(false)


func _finish(report: Dictionary) -> void:
	if _log != null:
		for line in _log.shader_errors:
			_errors.append("shader: " + line)
		for line in _log.script_errors:
			_errors.append("runtime: " + line)
	report["errors"] = _errors
	report["warnings"] = _warnings
	report["ok"] = _errors.is_empty()
	for e in _errors:
		print("ERROR: ", e)
	for w in _warnings:
		print("WARNING: ", w)
	print("MVFX_REPORT ", JSON.stringify(report))
	get_tree().quit(0 if _errors.is_empty() else 1)


static func moments(spec: Dictionary, total: float, n: int) -> Array:
	var first := INF
	for e in spec.get("events", []):
		first = min(first, float(e["at"]))
	for l in spec.get("layers", []):
		if l["type"] == "screen_flash" and l.get("mode") != "dim":
			first = min(first, float(l.get("start", 0.0)))
	var out := []
	if first == INF or first <= 0.0 or spec.get("loop", false):
		var ref := 0.05 if not spec.get("loop", false) else 0.0
		for i in n:
			out.append(snappedf(lerpf(ref + 0.04, total * 0.75, float(i) / float(max(n - 1, 1))), 0.001))
		return out
	var after := total - first
	var picks := [first * 0.6, first + 2.0 / 60.0, first + min(0.15, after * 0.3), first + after * 0.55]
	for i in n:
		out.append(snappedf(clampf(picks[min(i, picks.size() - 1)], 0.0, total), 0.001))
	return out


func _run() -> void:
	var args := Render.parse_args(OS.get_cmdline_user_args())
	var specs: PackedStringArray = str(args.get("specs", "")).split(",", false)
	var styles: PackedStringArray = str(args.get("styles", "none")).split(",", false)
	var out_path: String = args.get("out", "")
	if specs.is_empty() or out_path == "":
		_errors.append("--specs <a,b,...> and --out <file.png> are required")
		_finish({})
		return
	var n: int = clampi(int(args.get("frames", "3")), 1, 4)
	var tile := Render.parse_size(args.get("tile", ""), Vector2i(200, 150))
	var fixed := {}
	for part in str(args.get("times", "")).split(";", false):
		var kv := part.split("=")
		if kv.size() == 2:
			fixed[kv[0]] = Array(kv[1].split(",", false)).map(func(x): return float(x))

	var tiles := {}
	var names := []
	for path in specs:
		var name := path.get_file().trim_suffix(".json").trim_suffix(".vfx")
		names.append(name)
		tiles[name] = {}
		var times: Array = []
		for style in styles:
			var options := {} if style == "none" else {"style": style}
			var loaded := Vfx.load_effect(path, options)
			if not loaded.ok:
				_errors.append("%s under %s: %s" % [name, style, "; ".join(loaded.errors)])
				continue
			var player: Node = loaded.player
			if player.spec().has("sustain"):
				player.set_loops(int(player.spec()["preview"].get("loops", 2)))
			var total: float = player.duration()
			if times.is_empty():
				times = fixed.get(name, moments(loaded.spec, total, n))
			print("rendering %s under %s" % [name, style])
			var shots := await _shoot(player, times, tile)
			tiles[name][style] = {"images": shots, "labels": times.map(func(t): return "%.3fs" % t)}
	var sheet := await _compose(names, styles, tiles, tile, n, "maneki-vfx styles: rows are styles, column groups are effects (%s)" % ", ".join(names))
	_save(sheet, out_path)
	var singles := []
	for name in names:
		var one := await _compose([name], styles, tiles, Vector2i(tile.x * 3 / 2, tile.y * 3 / 2), n, "%s under every style" % name)
		var p: String = out_path.get_basename() + "." + str(name) + ".png"
		_save(one, p)
		singles.append(p)
	_finish({"sheet": out_path, "sheets": singles})


func _shoot(player: Node, times: Array, tile: Vector2i) -> Array:
	var vp := SubViewport.new()
	vp.size = tile
	vp.own_world_3d = true
	vp.transparent_bg = false
	vp.msaa_3d = Viewport.MSAA_4X
	vp.msaa_2d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var stage := Stage.new()
	stage.build(vp, player)
	var source: Viewport = vp
	var converter: SubViewport = null
	if vp.use_hdr_2d:
		converter = SubViewport.new()
		converter.size = vp.size
		converter.disable_3d = true
		converter.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var rect := TextureRect.new()
		rect.texture = vp.get_texture()
		rect.size = Vector2(vp.size)
		var mat := ShaderMaterial.new()
		var shader := Shader.new()
		shader.code = LINEAR_TO_SRGB
		mat.shader = shader
		rect.material = mat
		converter.add_child(rect)
		add_child(converter)
		source = converter
	var total: float = player.duration()
	for i in 4:
		player.seek(total * float(i) / 4.0)
		await _frames(2)
	var shots := []
	for t in times:
		player.seek(t)
		await _frames(3 if converter != null else 2)
		shots.append(source.get_texture().get_image())
	vp.queue_free()
	if converter != null:
		converter.queue_free()
	await _frames(1)
	return shots


func _compose(names: Array, styles: PackedStringArray, tiles: Dictionary, tile: Vector2i, n: int, header: String) -> Image:
	var group_w := n * (tile.x + 2) + GAP * 3
	var width := LABEL_W + names.size() * group_w + GAP
	var height := HEADER_H + LABEL_H + styles.size() * (tile.y + LABEL_H + GAP) + GAP
	var vp := SubViewport.new()
	vp.size = Vector2i(width, height)
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06)
	bg.size = Vector2(width, height)
	vp.add_child(bg)
	_label(vp, header, Vector2(GAP, 2), 13, Color(0.86, 0.86, 0.9))
	for g in names.size():
		_label(vp, names[g], Vector2(LABEL_W + g * group_w, HEADER_H - 2), 12, Color(0.8, 0.82, 0.9))
	var y := HEADER_H + LABEL_H
	for style in styles:
		_label(vp, style.get_file().trim_suffix(".json"), Vector2(GAP, y + tile.y / 2 - 8), 13, Color(0.92, 0.9, 0.8))
		for g in names.size():
			var entry: Dictionary = tiles.get(names[g], {}).get(style, {})
			var images: Array = entry.get("images", [])
			for i in images.size():
				var x := LABEL_W + g * group_w + i * (tile.x + 2)
				var rect := TextureRect.new()
				var img: Image = images[i]
				if img.get_size() != tile:
					img = img.duplicate()
					img.resize(tile.x, tile.y, Image.INTERPOLATE_LANCZOS)
				rect.texture = ImageTexture.create_from_image(img)
				rect.position = Vector2(x, y)
				rect.size = Vector2(tile)
				vp.add_child(rect)
				_label(vp, entry["labels"][i], Vector2(x + 2, y + tile.y - 1), 10, Color(0.6, 0.62, 0.68))
		y += tile.y + LABEL_H + GAP
	add_child(vp)
	await _frames(3)
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img


func _label(parent: Node, text: String, at: Vector2, size: int, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.position = at
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)


func _save(img: Image, path: String) -> void:
	var target := ProjectSettings.globalize_path(path) if path.begins_with("res://") else path
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if img.save_png(target) != OK:
		_errors.append("could not write %s" % target)
	else:
		print("wrote ", target)
