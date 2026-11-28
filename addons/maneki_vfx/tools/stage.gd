extends RefCounted

const Style := preload("../runtime/style.gd")
const Values := preload("../runtime/values.gd")
const StageModel := preload("stage_model.gd")

const GRID_3D := """shader_type spatial;
render_mode cull_disabled, shadows_disabled;
uniform vec3 u_bg;
varying vec3 world_pos;
void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float grid(vec2 p, float cell) {
	vec2 g = abs(fract(p / cell - 0.5) - 0.5) / fwidth(p / cell);
	return 1.0 - min(min(g.x, g.y), 1.0);
}
void fragment() {
	float d = length(world_pos.xz);
	float fade = 1.0 - smoothstep(4.0, 16.0, d);
	float lines = max(grid(world_pos.xz, 1.0) * 0.55, grid(world_pos.xz, 0.25) * 0.18);
	EMISSION = u_bg * 1.35 + vec3(0.11, 0.12, 0.15) * lines * fade;
	ALBEDO = vec3(0.5) + vec3(0.25) * lines;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	AO = 0.0;
	AO_LIGHT_AFFECT = 0.0;
}
void light() {
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR * max(dot(NORMAL, LIGHT), 0.0) / PI;
	}
}
"""

const LIT_2D := """shader_type canvas_item;
render_mode blend_add;
uniform float u_albedo = 0.45;
void fragment() { COLOR = vec4(0.0, 0.0, 0.0, 1.0); }
void light() { LIGHT = vec4(LIGHT_COLOR.rgb * LIGHT_COLOR.a * LIGHT_ENERGY * u_albedo, 1.0); }
"""

const GRID_2D := """shader_type canvas_item;
render_mode unshaded;
uniform vec3 u_bg;
uniform vec2 u_size = vec2(256.0, 192.0);
uniform float u_cell = 32.0;
void fragment() {
	vec2 p = (UV - 0.5) * u_size;
	vec2 g = abs(fract(p / u_cell - 0.5) - 0.5) * u_cell;
	float line = 1.0 - smoothstep(0.0, 1.2, min(g.x, g.y));
	vec2 checker = floor(p / (u_cell * 4.0));
	float tone = mod(checker.x + checker.y, 2.0) * 0.0025;
	COLOR = vec4(u_bg + tone + vec3(0.007, 0.0075, 0.01) * line, 1.0);
}
"""

const CAMERAS_3D := [["front", 22.0, 18.0], ["high", -58.0, 52.0]]

var viewport: Viewport
var player: Node
var is_3d := true
var camera_3d: Camera3D
var camera_2d: Camera2D
var environment: Environment
var extent := 2.0
var center := Vector3.ZERO
var yaw := 22.0
var pitch := 18.0
var zoom := 1.0
var _nodes: Array[Node] = []
var model = null
var _backdrop_material: Material = null
var _backdrop_color = null


func build(target: Viewport, effect_player: Node, options: Dictionary = {}) -> void:
	viewport = target
	player = effect_player
	var spec: Dictionary = player.core.spec
	var preview: Dictionary = spec.get("preview", {})
	is_3d = spec.get("space", "3d") == "3d"
	extent = float(preview.get("extent", 2.0 if is_3d else 300.0))
	center = Values.v3(preview.get("center", 0), 0.0, 0.0) if is_3d else Vector3(Values.v2(preview.get("center", 0), 0.0).x, Values.v2(preview.get("center", 0), 0.0).y, 0.0)
	var bg: Color = Values.resolve_color(preview.get("background", "#0d0e13"), {})

	environment = Environment.new()
	var glow: Dictionary = Style.glow(spec, player.core.style)
	environment.glow_enabled = true
	environment.glow_intensity = glow["intensity"]
	environment.glow_strength = glow["strength"]
	environment.glow_bloom = glow["bloom"]
	environment.glow_hdr_threshold = glow["threshold"]
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world_env := WorldEnvironment.new()
	world_env.environment = environment
	_add(world_env)

	if is_3d:
		viewport.use_hdr_2d = false
		environment.background_mode = Environment.BG_COLOR
		environment.background_color = bg.linear_to_srgb()
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_color = Color(0.2, 0.2, 0.25)
		var ground := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(60, 60)
		ground.mesh = plane
		var gmat := ShaderMaterial.new()
		var gshader := Shader.new()
		gshader.code = GRID_3D
		gmat.shader = gshader
		gmat.set_shader_parameter("u_bg", Vector3(bg.r, bg.g, bg.b))
		ground.material_override = gmat
		ground.position = Vector3(0.0, float(preview.get("ground", -1.0)), 0.0)
		_add(ground)
		camera_3d = Camera3D.new()
		camera_3d.fov = 40.0
		camera_3d.current = true
		_add(camera_3d)
		_add(player)
		if spec.get("preview", {}).has("model") or spec.has("motion"):
			var args := OS.get_cmdline_user_args()
			model = StageModel.new()
			model.build(viewport, player, spec, options.get("anchors", "--anchors" in args), options.get("live", "--live" in args or preview.get("live", false)))
			_nodes.append_array(model.nodes)
		set_view(CAMERAS_3D[0][1], CAMERAS_3D[0][2])
	else:
		viewport.use_hdr_2d = true
		environment.background_mode = Environment.BG_CANVAS
		var back := CanvasLayer.new()
		back.layer = -50
		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mat := ShaderMaterial.new()
		var shader := Shader.new()
		shader.code = GRID_2D
		mat.shader = shader
		mat.set_shader_parameter("u_bg", Vector3(bg.r, bg.g, bg.b))
		rect.material = mat
		back.add_child(rect)
		_add(back)
		_nodes.append(rect)
		var lit := MeshInstance2D.new()
		lit.mesh = preload("../runtime/meshes.gd").quad(Vector2(400000.0, 400000.0), false)
		var lit_mat := ShaderMaterial.new()
		var lit_shader := Shader.new()
		lit_shader.code = LIT_2D
		lit_mat.shader = lit_shader
		lit.material = lit_mat
		lit.z_index = RenderingServer.CANVAS_ITEM_Z_MIN
		_add(lit)
		camera_2d = Camera2D.new()
		_add(camera_2d)
		camera_2d.make_current()
		_add(player)
		frame_2d()
	player.drive_camera = true


func set_backdrop(color) -> void:
	var plain: bool = color is Color
	for n in _nodes:
		if not is_instance_valid(n):
			continue
		if n is MeshInstance3D and n != player:
			n.visible = not plain
		elif n is ColorRect:
			var rect := n as ColorRect
			if plain:
				if rect.material != null:
					_backdrop_material = rect.material
				rect.material = null
				rect.color = color
			elif _backdrop_material != null:
				rect.material = _backdrop_material
	if model != null:
		for n in model.nodes:
			if is_instance_valid(n) and n is Node3D:
				n.visible = not plain
	if is_3d and environment != null:
		if plain:
			if _backdrop_color == null:
				_backdrop_color = environment.background_color
			environment.background_color = color
		elif _backdrop_color != null:
			environment.background_color = _backdrop_color
			_backdrop_color = null


func has_model() -> bool:
	return model != null and model.has_model()


func _add(n: Node) -> void:
	viewport.add_child(n)
	_nodes.append(n)


func set_view(yaw_deg: float, pitch_deg: float, zoom_factor: float = 1.0) -> void:
	yaw = yaw_deg
	pitch = pitch_deg
	zoom = zoom_factor
	if camera_3d == null:
		return
	var size := Vector2(viewport.get_visible_rect().size)
	var aspect: float = size.x / max(size.y, 1.0)
	var half_fov := deg_to_rad(camera_3d.fov * 0.5)
	var fit: float = min(1.0, aspect)
	var distance: float = extent * 1.25 / (tan(half_fov) * fit) * zoom
	var dir := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)), sin(deg_to_rad(pitch)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)))
	var target: Vector3 = (player as Node3D).global_position + center if player.is_inside_tree() else center
	camera_3d.position = target + dir * distance
	camera_3d.look_at(target, Vector3.UP)


func frame_2d(zoom_factor: float = 1.0) -> void:
	zoom = zoom_factor
	if camera_2d == null:
		return
	var size := Vector2(viewport.get_visible_rect().size)
	var z: float = min(size.x, size.y) / (extent * 2.2) / zoom
	camera_2d.zoom = Vector2(z, z)
	camera_2d.position = Vector2(center.x, center.y)
	for n in _nodes:
		if n is ColorRect:
			(n.material as ShaderMaterial).set_shader_parameter("u_size", size)
			(n.material as ShaderMaterial).set_shader_parameter("u_cell", max(size.y / 6.0, 8.0))


func free_stage() -> void:
	for n in _nodes:
		if is_instance_valid(n) and n.get_parent() == viewport:
			n.queue_free()
	_nodes.clear()
