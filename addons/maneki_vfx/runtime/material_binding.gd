extends RefCounted

const Compiler := preload("shader_compiler.gd")
const Values := preload("values.gd")

static var _shader_cache: Dictionary = {}
static var _texture_cache: Dictionary = {}

const _SN_TIME := &"u_time"
const _SN_LIFE := &"u_life"
const _SN_OPACITY := &"u_opacity"

var material: ShaderMaterial
var compiled: Dictionary
var _uniforms: Dictionary = {}
var _emission_scale := 1.0
var _last: Dictionary = {}
var _curve_entries: Array = []
var _constants_set := false
var _last_time := -1.0e9
var _last_life := -1.0e9
var _last_opacity := -1.0e9


func _init(parts: Dictionary) -> void:
	compiled = parts.compiled
	_uniforms = parts.uniforms
	material = ShaderMaterial.new()
	material.shader = parts.shader
	for name in parts.textures:
		material.set_shader_parameter(name, parts.textures[name])


static func prepare(mat_def: Dictionary, spec: Dictionary, palette: Dictionary, options: Dictionary = {}) -> Dictionary:
	var compiled := Compiler.compile(mat_def, spec, options)
	var uniforms := {}
	for name in compiled.uniforms:
		var entry: Dictionary = compiled.uniforms[name]
		var value = entry.value
		if entry.type == "color":
			value = Values.resolve_color(value, palette)
		uniforms[name] = {"type": entry.type, "value": value}
	var textures := {}
	var assets: Dictionary = spec.get("_assets", {})
	for name in compiled.textures:
		textures[name] = load_texture(assets.get(compiled.textures[name], {}))
	for name in compiled.gradients:
		textures[name] = ImageTexture.create_from_image(Values.bake_gradient(compiled.gradients[name], palette))
	return {"compiled": compiled, "shader": shader_for(compiled.code), "uniforms": uniforms, "textures": textures}


static func shader_for(code: String) -> Shader:
	var key := code.hash()
	if _shader_cache.has(key) and (_shader_cache[key] as Shader).code == code:
		return _shader_cache[key]
	var shader := Shader.new()
	shader.code = code
	_shader_cache[key] = shader
	return shader


static func load_texture(entry: Dictionary) -> Texture2D:
	var path: String = entry.get("path", "")
	if path == "":
		return null
	var global := ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") else path
	var key := "%s@%d" % [path, FileAccess.get_modified_time(global)]
	if _texture_cache.has(key):
		return _texture_cache[key]
	var tex: Texture2D = null
	if path.begins_with("res://") and FileAccess.file_exists(path + ".import") and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	if tex == null:
		var img := Image.new()
		if img.load(global) == OK:
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	_texture_cache[key] = tex
	return tex


func apply_style(style: Dictionary, to_srgb: bool = false) -> void:
	material.set_shader_parameter("u_edge_soft", clampf(1.0 - float(style.get("edge_hardness", 0.0)), 0.02, 1.0))
	material.set_shader_parameter("u_alpha_steps", float(style.get("alpha_steps", 0)))
	material.set_shader_parameter("u_scanlines", float(style.get("scanlines", 0.0)))
	material.set_shader_parameter("u_to_srgb", 1.0 if to_srgb else 0.0)
	_emission_scale = float(style.get("emission_scale", 1.0))


func put(name: StringName, value) -> void:
	if _last.has(name) and _last[name] == value:
		return
	_last[name] = value
	material.set_shader_parameter(name, value)


func update(u: float, time: float, opacity: float = 1.0) -> void:
	if _last_time != time:
		_last_time = time
		material.set_shader_parameter(_SN_TIME, time)
	if _last_life != u:
		_last_life = u
		material.set_shader_parameter(_SN_LIFE, u)
	if _last_opacity != opacity:
		_last_opacity = opacity
		material.set_shader_parameter(_SN_OPACITY, opacity)
	if not _constants_set:
		_constants_set = true
		for name in _uniforms:
			var entry: Dictionary = _uniforms[name]
			var key_str := str(name)
			var sn := StringName(key_str)
			var tcode: int = 0 if str(entry.type) == "float" else (1 if str(entry.type) == "vec2" else 2)
			var is_em: bool = key_str == "u_emission"
			if Values.is_curve(entry.value):
				_curve_entries.append([sn, tcode, entry.value, is_em])
			else:
				_apply_uniform(sn, tcode, entry.value, is_em, u)
	for ce in _curve_entries:
		_apply_uniform(ce[0], ce[1], ce[2], ce[3], u)


func _apply_uniform(sn: StringName, tcode: int, raw_val, is_emission: bool, u: float) -> void:
	if tcode == 0:
		var x := Values.f(raw_val, u)
		put(sn, x * _emission_scale if is_emission else x)
	elif tcode == 1:
		put(sn, Values.v2(raw_val, u))
	else:
		var c := Values.col(raw_val, u)
		put(sn, Vector4(c.r, c.g, c.b, c.a))
