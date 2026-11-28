extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Compiler := preload("../../addons/maneki_vfx/runtime/shader_compiler.gd")

const FIRE := "res://addons/maneki_vfx/textures/flipbooks/fire_loop_8x8.png"
const SMOKE := "res://addons/maneki_vfx/textures/flipbooks/smoke_puff_8x8.png"


static func _compile(space: String, nodes: Array, options: Dictionary = {}) -> Dictionary:
	var r := Fx.check(Fx.spec(space, [Fx.sprite({"material": {"nodes": nodes}})], {"assets": {"fire": {"path": FIRE, "tiles": "none"}, "tex": Fx.texture_path()}}))
	if not T.no_errors(r, "the spec should validate (%s)" % T.show(nodes)):
		return {"code": "", "body": "", "spec": {}}
	var opts := {"space": space}
	opts.merge(options, true)
	var c := Compiler.compile(r.spec.layers[0].material, r.spec, opts)
	c["spec"] = r.spec
	return c


static func test_flipbook_frames() -> void:
	var by_fps := _compile("3d", [{"op": "flipbook", "id": "f", "texture": "fire", "fps": 24, "start": 3}])
	T.ok(by_fps.body.contains("float n_f = mvfx_flipbook(u_tex_0, uv, vec2(8.000000, 8.000000), 64.000000, u_n0_start + u_time * 24.000000, 1.0, 1.0).r;"), "fps: frame from the layer's clock, looping, blended, red channel: %s" % by_fps.body)
	T.ok(by_fps.code.contains("uniform sampler2D u_tex_0 : filter_linear_mipmap, repeat_disable;"), "an atlas with tiles none does not repeat")
	var over_life := _compile("2d", [{"op": "flipbook", "id": "f", "texture": "fire", "tiles": [4, 2], "blend": false, "channel": "rgba"}])
	T.ok(over_life.body.contains("vec4 n_f = mvfx_flipbook(u_tex_0, uv, vec2(4.000000, 2.000000), 8.000000, u_n0_start + min(u_life * 8.000000, 7.999000), 0.0, 0.0);"), "over life: once through, holding the last frame, stepped, color: %s" % over_life.body)
	var looped := _compile("3d", [{"op": "flipbook", "id": "f", "texture": "fire", "frames": 10, "loops": 2}])
	T.ok(looped.body.contains("10.000000, u_n0_start + min(u_life * 20.000000, 19.999000), 1.0, 1.0)"), "loops 2 over life wraps; frames sets the count: %s" % looped.body)
	T.eq(Fx.layer0(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "flipbook", "texture": "tex", "channel": "rgba"}]}})], {"assets": {"tex": Fx.texture_path()}})).material.nodes[0]["_out"], "vec4", "rgba outputs color")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "flipbook"}]}})])), "layers[0].material.nodes[0].texture", "required")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "flipbook", "texture": "nope"}]}})])), "layers[0].material.nodes[0].texture", "no asset named")
	var n: Dictionary = Fx.layer0(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "flipbook", "texture": "tex"}]}})], {"assets": {"tex": Fx.texture_path()}})).material.nodes[0]
	T.eq([n["tiles"], n["frames"], n["fps"], n["loops"], n["start"], n["blend"], n["channel"]], [[8, 8], 0, 0, 1, 0, true, "r"], "flipbook defaults")


static func test_flipbook_frame_uv_is_clamped() -> void:
	var glsl := _function_body(Compiler.library(), "mvfx_flipbook(sampler2D")
	var hlsl := _function_body(FileAccess.get_file_as_string("res://experimental/hlsl/nodes.hlsl"), "mvfx_flipbook(sampler2D")
	T.ok(glsl.contains("vec2 q = clamp(uv, vec2(0.0), vec2(1.0));"), "GLSL: q is uv clamped to 0..1: %s" % glsl)
	T.ok(hlsl.contains("float2 q = clamp(uv, float2(0.0, 0.0), float2(1.0, 1.0));"), "HLSL: the same clamp: %s" % hlsl)
	for body in [glsl, hlsl]:
		T.ok(not body.contains("floor(min(uv") and not body.contains("fract(uv") and not body.contains("frac(uv"), "no wrap of uv into the frame")


static func _function_body(code: String, signature: String) -> String:
	var at := code.find(signature)
	if at < 0:
		return ""
	var end := code.find("\n}\n", at)
	return code.substr(at, end - at + 2) if end > at else ""


static func test_depth_fade_reads_this_frames_depth() -> void:
	var c := _compile("3d", [{"op": "shape", "id": "s"}, {"op": "depth_fade", "id": "d", "distance": 0.4, "near": {"curve": [[0, 0], [1, 2]]}}, {"op": "math", "id": "a", "a": "s", "b": "d"}])
	T.ok(c.code.contains("uniform sampler2D u_depth : hint_depth_texture"), "the depth texture is declared")
	T.ok(c.code.contains("float mvfx_scene_depth = -mvfx_scene_view.z;") and c.code.contains("float mvfx_surface_depth = -VERTEX.z;"), "the prologue works out both depths")
	T.ok(c.body.contains("float n_d = mvfx_depth_fade(mvfx_scene_depth, mvfx_surface_depth, u_n1_distance, u_n1_near);"), "the node calls the library: %s" % c.body)
	T.eq(c.uniforms.get("u_n1_near"), {"type": "float", "value": {"curve": [[0, 0], [1, 2]]}}, "near can be a curve")
	var code_start: int = c.code.find("void fragment() {")
	T.ok(c.code.find("mvfx_raw_depth", code_start) < c.code.find("float n_s", code_start), "the depths come before the node body")
	T.has_error(Fx.check(Fx.spec("2d", [Fx.sprite({"material": {"nodes": [{"op": "depth_fade"}]}})])), "layers[0].material.nodes[0].op", "\"depth_fade\" works only in a 3d material")


static func test_surface_materials_keep_the_plain_frame() -> void:
	for path in [Fx.FIXTURE_3D, Fx.FIXTURE_2D]:
		var r := Spec.load_file(path)
		for layer in r.spec.get("layers", []):
			if not layer.has("material"):
				continue
			var opts := {"space": r.spec["space"]}
			if layer["type"] == "distortion":
				opts["mode"] = "distortion"
			var c := Compiler.compile(layer["material"], r.spec, opts)
			var where := "%s %s" % [path.get_file(), layer["id"]]
			T.ok(c.code.contains("void fragment() {\n\tvec2 uv = UV;\n"), "%s: the plain fragment opening" % where)
			T.ok(not c.code.contains("u_depth") and not c.code.contains("u_screen_origin") and not c.code.contains("mvfx_decal;"), "%s: no depth, screen or decal frame code" % where)
			if r.spec["space"] == "3d":
				T.ok(c.code.contains("render_mode unshaded, cull_disabled, depth_draw_never"), "%s: the same render modes" % where)


static func test_frame_modes() -> void:
	var decal := _compile("3d", [{"op": "shape", "id": "s"}], {"mode": "decal"})
	T.ok(decal.code.contains("render_mode unshaded, cull_front,") and decal.code.contains("depth_test_disabled"), "decal: far faces, no depth test")
	T.ok(decal.code.contains("float a = clamp(n_s, 0.0, 1.0) * col.a * u_opacity * mvfx_decal;"), "decal: coverage multiplies alpha")
	T.eq(decal.code.count("mvfx_raw_depth = "), 1, "decal: depth read once")
	var both := _compile("3d", [{"op": "depth_fade", "id": "d"}], {"mode": "decal"})
	T.eq(both.code.count("mvfx_raw_depth = "), 1, "decal with a depth_fade: still one depth read")
	var screen := _compile("2d", [{"op": "shape", "id": "s"}], {"mode": "screen"})
	T.ok(screen.code.contains("uniform vec2 u_screen_origin = vec2(0.5);"), "screen: its uniforms")
	var screen_3d_flag := _compile("3d", [{"op": "shape", "id": "s"}], {"mode": "screen"})
	T.ok(not screen_3d_flag.code.contains("u_screen_origin"), "screen mode only means something to a 2D material")
