extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Compiler := preload("../../addons/maneki_vfx/runtime/shader_compiler.gd")


static func _mat(space: String, nodes: Array, extra: Dictionary = {}) -> Dictionary:
	var m := {"nodes": nodes}
	m.merge(extra, true)
	return Fx.spec(space, [Fx.sprite({"material": m})], {"assets": {"tex": Fx.texture_path()}})


static func _compiled(raw: Dictionary) -> Dictionary:
	var r := Fx.check(raw)
	if not T.no_errors(r, "the spec should validate"):
		return {}
	var m: Dictionary = r.spec.layers[0].material
	return {"material": m, "c": Compiler.compile(m, r.spec)}


static func test_part_of_uv() -> void:
	var out := _compiled(_mat("3d", [{"op": "erode", "id": "e", "in": "uv.y", "amount": 0.2}], {"alpha": "uv.x"}))
	if out.is_empty():
		return
	T.ok(out.c.body.contains("float n_e = mvfx_erode(uv.y, u_n0_amount,"), "\"uv.y\" reads v as a number: %s" % out.c.body)
	T.eq(out.c.alpha, "uv.x", "alpha \"uv.x\" reads u")


static func test_part_of_a_uv_node() -> void:
	var out := _compiled(_mat("2d", [{"op": "polar", "id": "p"}, {"op": "remap", "id": "r", "in": "p.y", "from": [0, 1], "to": [1, 0]}, {"op": "math", "id": "m", "a": "p.x", "b": "r"}]))
	if out.is_empty():
		return
	T.ok(out.c.body.contains("float n_r = mvfx_remap(n_p.y,"), "\"p.y\" reads the polar node's radius: %s" % out.c.body)
	T.ok(out.c.body.contains("mvfx_math(0.000000, n_p.x, n_r)"), "\"p.x\" reads its angle: %s" % out.c.body)
	T.eq(out.material["alpha"], "m", "a part input does not change the alpha default (last number node)")


static func test_part_of_a_color_node() -> void:
	var out := _compiled(_mat("3d", [
		{"op": "noise", "id": "a"},
		{"op": "gradient_map", "id": "g", "in": "a", "gradient": [[0, "#00000000"], [1, "$core"]]},
		{"op": "erode", "id": "e", "in": "g.a"},
	], {"color": "g", "alpha": "g.a"}))
	if out.is_empty():
		return
	T.ok(out.c.body.contains("mvfx_erode(n_g.a,"), "\"g.a\" reads the ramp's alpha: %s" % out.c.body)
	T.eq(out.c.alpha, "n_g.a", "alpha \"g.a\"")
	var gray := _compiled(_mat("3d", [{"op": "noise", "id": "a"}, {"op": "gradient_map", "id": "g", "in": "a", "gradient": [[0, "$dark"], [1, "$core"]]}], {"color": "g.r"}))
	if not gray.is_empty():
		T.eq(gray.c.color, "vec4(vec3(n_g.r), 1.0)", "a color input given one channel reads it as gray")
	var mix := _compiled(_mat("3d", [{"op": "noise", "id": "a"}, {"op": "gradient_map", "id": "g", "in": "a", "gradient": [[0, "$dark"], [1, "$core"]]}, {"op": "mix", "id": "m", "a": "g.r", "b": 1.0, "t": 0.5}]))
	if not mix.is_empty():
		T.eq(mix.material.nodes[2]["_out"], "float", "a mix of one channel and a number outputs a number")


static func test_bad_parts_are_errors() -> void:
	T.has_error(Fx.check(_mat("3d", [{"op": "erode", "in": "uv.z"}])), "layers[0].material.nodes[0].in", "\"uv.z\": \"uv\" has no part \"z\". Write \"uv.x\" or \"uv.y\"")
	T.has_error(Fx.check(_mat("3d", [{"op": "noise", "id": "a"}, {"op": "gradient_map", "id": "g", "in": "a", "gradient": [[0, "$dark"], [1, "$core"]]}, {"op": "erode", "in": "g.x"}])), "layers[0].material.nodes[2].in", "\"g\" has no part \"x\". Write \"g.r\" or \"g.g\" or \"g.b\" or \"g.a\"")
	T.has_error(Fx.check(_mat("3d", [{"op": "polar", "id": "p"}, {"op": "erode", "in": "p.r"}])), "layers[0].material.nodes[1].in", "\"p\" has no part \"r\". Write \"p.x\" or \"p.y\"")
	T.has_error(Fx.check(_mat("3d", [{"op": "noise", "id": "n"}, {"op": "erode", "in": "n.x"}])), "layers[0].material.nodes[1].in", "\"n.x\": \"n\" outputs one number and has no parts. Write \"n\"")
	T.has_error(Fx.check(_mat("3d", [{"op": "erode", "in": "ghost.x"}])), "layers[0].material.nodes[0].in", "\"ghost\" is not a node above this one")
	T.has_error(Fx.check(_mat("3d", [{"op": "erode", "in": "later.x"}, {"op": "polar", "id": "later"}])), "layers[0].material.nodes[0].in", "\"later\" is not a node above this one")
	T.has_error(Fx.check(_mat("3d", [{"op": "erode", "in": "uv.x.y"}])), "layers[0].material.nodes[0].in", "\"uv.x.y\"")
	T.has_error(Fx.check(_mat("3d", [{"op": "polar", "id": "p"}, {"op": "noise", "uv": "p.x"}])), "layers[0].material.nodes[1].uv", "expected \"uv\" or the id of a node above this one that outputs UVs")


static func test_combine_builds_uvs_from_two_numbers() -> void:
	var out := _compiled(_mat("3d", [
		{"op": "combine", "id": "c", "x": "uv.y", "y": 0.5},
		{"op": "noise", "id": "n", "uv": "c"},
	]))
	if out.is_empty():
		return
	T.eq(out.material.nodes[0]["_out"], "vec2", "combine outputs UVs")
	T.ok(out.c.body.contains("\tvec2 n_c = vec2(uv.y, u_n0_y);"), "combine compiles to vec2(x, y): %s" % out.c.body)
	T.eq(out.c.uniforms.get("u_n0_y"), {"type": "float", "value": 0.5}, "a number y is a float uniform")
	T.ok(out.c.body.contains("mvfx_noise(n_c,"), "a node reads the combined UVs")
	T.eq(out.material["alpha"], "n", "the noise is the last number node")
	var curve := _compiled(_mat("2d", [{"op": "combine", "id": "c", "x": {"curve": [[0, 0.0], [1, 1.0]]}, "y": "life"}, {"op": "shape", "uv": "c"}]))
	if not curve.is_empty():
		T.ok(curve.c.body.contains("vec2 n_c = vec2(u_n0_x, u_life);"), "x as a curve, y as life: %s" % curve.c.body)
	T.has_error(Fx.check(_mat("3d", [{"op": "combine", "x": 0.5}])), "layers[0].material.nodes[0].y", "required")
	T.has_error(Fx.check(_mat("3d", [{"op": "combine", "id": "c", "x": 0.5, "y": 0.5}, {"op": "erode", "in": "c.z"}])), "layers[0].material.nodes[1].in", "\"c\" has no part \"z\"")


static func _manifest_with_project_node(arg_default = null) -> String:
	Fx.texture_path()
	var inc := Fx.temp_file("tinted.gdshaderinc", "vec4 my_tinted(vec2 uv, sampler2D tex, float k) { return texture(tex, uv) * k; }\n")
	var tex_arg := {"name": "tex", "type": "texture"}
	if arg_default != null:
		tex_arg["default"] = arg_default
	return Fx.temp_file("node_manifest.json", JSON.stringify({
		"assets": {"white": "white.png"},
		"nodes": {"tinted": {"include": inc.get_file(), "fn": "my_tinted", "out": "vec4", "args": [{"name": "uv", "type": "uv"}, tex_arg, {"name": "k", "type": "value", "default": 0.5}]}},
	}))


static func test_project_node_with_a_texture_arg() -> void:
	var manifest := _manifest_with_project_node()
	var raw := Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "tinted", "id": "t", "tex": "white"}], "color": "t"}})])
	var r := Fx.check(raw, {"manifest": manifest})
	if not T.no_errors(r, "a project node with a texture arg"):
		return
	T.ok(str(r.godot_only).contains("tinted"), "the effect is marked Godot-only: %s" % T.show(r.godot_only))
	var c := Compiler.compile(r.spec.layers[0].material, r.spec)
	T.ok(c.body.contains("\tvec4 n_t = my_tinted(uv, u_tex_0, u_n0_k);"), "the texture reaches the function as a sampler, in the args' order: %s" % c.body)
	T.eq(c.textures, {"u_tex_0": "white"}, "the texture table")
	T.eq(c.uniforms.get("u_n0_k"), {"type": "float", "value": 0.5}, "the arg default is used")
	T.ok(c.code.contains("uniform sampler2D u_tex_0 :") and c.code.contains("vec4 my_tinted(vec2 uv, sampler2D tex, float k)"), "the sampler is declared and the include is in the code")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "tinted"}]}})]), {"manifest": manifest}), "layers[0].material.nodes[0].tex", "required")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "tinted", "tex": "nope"}]}})]), {"manifest": manifest}), "layers[0].material.nodes[0].tex", "no asset named \"nope\"")


static func test_project_node_texture_arg_default_is_checked() -> void:
	var manifest := _manifest_with_project_node("nope")
	var r := Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "tinted"}]}})]), {"manifest": manifest})
	T.ok(not r.ok, "a texture arg whose default names no asset should not validate (errors: %s)" % T.show(r.errors))
