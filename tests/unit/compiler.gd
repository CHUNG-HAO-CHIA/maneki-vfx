extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Compiler := preload("../../addons/maneki_vfx/runtime/shader_compiler.gd")
const Values := preload("../../addons/maneki_vfx/runtime/values.gd")
const ToHlsl := preload("../../experimental/hlsl/to_hlsl.gd")

const IDENT := "^[A-Za-z_][A-Za-z0-9_]*$"


static func _materials(path: String) -> Array:
	var r := Spec.load_file(path)
	if not T.no_errors(r, path):
		return []
	var space: String = r.spec["space"]
	var out := []
	for layer in r.spec.layers:
		if not layer.has("material"):
			continue
		var opts := {"space": space}
		if layer["type"] in ["sprite", "distortion"]:
			opts["billboard"] = space == "3d" and layer.get("billboard", true)
		if layer["type"] == "distortion":
			opts["mode"] = "distortion"
			opts["wobble"] = layer.get("mode", "radial") == "wobble"
		out.append({"where": "%s %s" % [path.get_file(), layer["id"]], "material": layer["material"], "spec": r.spec, "options": opts, "space": space})
	return out


static func _all_materials() -> Array:
	return _materials(Fx.FIXTURE_3D) + _materials(Fx.FIXTURE_2D)


static func _functions_part(code: String) -> String:
	var at := code.length()
	for head in ["void vertex()", "void fragment()"]:
		var i := code.find(head)
		if i >= 0:
			at = mini(at, i)
	return code.substr(at)


static func _declared(code: String) -> Dictionary:
	var out := {}
	var re := RegEx.create_from_string("(?m)^uniform\\s+(\\w+)\\s+(\\w+)")
	for m in re.search_all(code):
		var name := m.get_string(2)
		out[name] = out.get(name, []) + [m.get_string(1)]
	return out


static func test_shader_type_first() -> void:
	for m in _all_materials():
		var c := Compiler.compile(m.material, m.spec, m.options)
		var first := ""
		for line in c.code.split("\n"):
			if line.strip_edges() != "" and not line.begins_with("//"):
				first = line
				break
		T.eq(first, "shader_type spatial;" if m.space == "3d" else "shader_type canvas_item;", "%s: first line of code" % m.where)


static func test_every_uniform_used_is_declared_once() -> void:
	var token := RegEx.create_from_string("\\bu_[a-z0-9_]+\\b")
	for m in _all_materials():
		var c := Compiler.compile(m.material, m.spec, m.options)
		var declared := _declared(c.code)
		for name in declared:
			T.ok(declared[name].size() == 1, "%s: uniform %s is declared %d times" % [m.where, name, declared[name].size()])
		var missing := {}
		for t in token.search_all(_functions_part(c.code)):
			if not declared.has(t.get_string()):
				missing[t.get_string()] = true
		T.ok(missing.is_empty(), "%s: used but not declared: %s" % [m.where, ", ".join(missing.keys())])


static func test_node_variables_are_defined_above_their_use() -> void:
	var decl_re := RegEx.create_from_string("^\\t(float|vec2|vec4) (n_[a-z0-9_]+) = (.*);$")
	var use_re := RegEx.create_from_string("\\bn_[a-z0-9_]+\\b")
	for m in _all_materials():
		var c := Compiler.compile(m.material, m.spec, m.options)
		var defined := {}
		var problems := []
		for line in _functions_part(c.code).split("\n"):
			var d := decl_re.search(line)
			var rhs := line
			if d != null:
				rhs = d.get_string(3)
			for u in use_re.search_all(rhs):
				if not defined.has(u.get_string()):
					problems.append("%s used before its line" % u.get_string())
			if d != null:
				if defined.has(d.get_string(2)):
					problems.append("%s defined twice" % d.get_string(2))
				defined[d.get_string(2)] = d.get_string(1)
		T.ok(problems.is_empty(), "%s: %s" % [m.where, ", ".join(problems)])
		T.eq(defined.size(), m.material.nodes.size(), "%s: one variable per node" % m.where)
		for n in m.material.nodes:
			T.eq(defined.get("n_" + n["id"], "?"), n["_out"], "%s: n_%s has the node's output type" % [m.where, n["id"]])


static func _expected_uniforms(material: Dictionary) -> Dictionary:
	var cat := Spec.catalog()
	var out := {}
	for index in material.nodes.size():
		var n: Dictionary = material.nodes[index]
		var params: Dictionary = cat["nodes"][n["op"]]["params"]
		for p in params:
			var t: String = params[p]["type"]
			if not (t in ["value", "value2", "input", "color_input"]) or not n.has(p):
				continue
			var v = n[p]
			if v is String and not Values.is_palette_ref(v) and not Values.is_hex(v):
				continue
			var gl := "float"
			if t == "value2" or (n["op"] == "distort" and p == "by"):
				gl = "vec2"
			elif t == "color_input" and n["_out"] == "vec4" and not (v is float or v is int) and not _number_curve(v):
				gl = "color"
			out["u_n%d_%s" % [index, p]] = {"type": gl, "value": v}
	for key in ["color", "alpha"]:
		var v = material.get(key)
		if v is String and not Values.is_palette_ref(v) and not Values.is_hex(v):
			continue
		var gl := "float"
		if key == "color" and not (v is float or v is int) and not _number_curve(v):
			gl = "color"
		out["u_" + key] = {"type": gl, "value": v}
	out["u_emission"] = {"type": "float", "value": material.get("emission")}
	return out


static func _number_curve(v) -> bool:
	return v is Dictionary and v.get("curve") is Array and not v["curve"].is_empty() and v["curve"][0] is Array and (v["curve"][0][1] is float or v["curve"][0][1] is int)


static func test_uniform_tables_match_the_material() -> void:
	for m in _all_materials():
		var c := Compiler.compile(m.material, m.spec, m.options)
		T.eq(c.uniforms, _expected_uniforms(m.material), "%s: uniform table" % m.where)
		var declared := _declared(c.code)
		for name in c.uniforms:
			var want: String = "vec4" if c.uniforms[name]["type"] == "color" else c.uniforms[name]["type"]
			T.eq(declared.get(name, ["(not declared)"])[0], want, "%s: %s's declared type" % [m.where, name])
		var want_tex := {}
		var want_grad := {}
		for n in m.material.nodes:
			if n["op"] in ["texture", "scroll"] and n.has("texture"):
				want_tex[n["texture"]] = true
			if n["op"] == "gradient_map":
				want_grad["u_grad_" + n["id"]] = n["gradient"]
		T.eq(c.gradients, want_grad, "%s: gradient table" % m.where)
		T.eq(c.textures.values(), want_tex.keys(), "%s: texture table names each asset once" % m.where)
		for name in c.textures.keys() + c.gradients.keys():
			T.eq(declared.get(name, ["(not declared)"])[0], "sampler2D", "%s: %s is a sampler" % [m.where, name])


static func test_compile_is_deterministic() -> void:
	var again := _all_materials()
	var first := _all_materials()
	for i in first.size():
		var a := Compiler.compile(first[i].material, first[i].spec, first[i].options)
		var b := Compiler.compile(first[i].material, first[i].spec, first[i].options)
		var c := Compiler.compile(again[i].material, again[i].spec, again[i].options)
		T.ok(a.code == b.code, "%s: two compiles of one material differ" % first[i].where)
		T.ok(a.code == c.code, "%s: compiles of two loads of the same file differ" % first[i].where)
		T.eq(a.uniforms.keys(), c.uniforms.keys(), "%s: uniform order" % first[i].where)


static func test_billboard_adds_the_vertex_block() -> void:
	var mat := {"nodes": [], "color": "$core", "alpha": 1.0, "emission": 1.0, "blend": "add", "depth_test": true}
	var spec := {"space": "3d"}
	var with: String = Compiler.compile(mat, spec, {"billboard": true}).code
	var without: String = Compiler.compile(mat, spec, {}).code
	T.ok(with.contains("void vertex()") and with.contains("MODELVIEW_MATRIX = mv;") and with.contains("u_roll"), "billboard writes a vertex() that faces the camera")
	T.ok(not without.contains("void vertex()"), "no billboard, no vertex()")


static func test_distortion_samples_the_screen() -> void:
	var mat := {"nodes": [], "color": "$core", "alpha": 0.5, "emission": 1.0, "blend": "add", "depth_test": true}
	for space in ["3d", "2d"]:
		var code: String = Compiler.compile(mat, {"space": space}, {"space": space, "mode": "distortion"}).code
		T.ok(code.contains("hint_screen_texture") and code.contains("texture(u_screen, SCREEN_UV + dir * a * u_amount)"), "%s distortion reads the screen behind it" % space)
		T.ok(code.contains("blend_mix"), "%s distortion replaces what is behind (blend_mix)" % space)
		T.ok(code.contains("normalize(UV - 0.5"), "%s radial distortion pushes from the center" % space)
		var wobble: String = Compiler.compile(mat, {"space": space}, {"space": space, "mode": "distortion", "wobble": true}).code
		T.ok(wobble.contains("dFdx(a)"), "%s wobble pushes along the strength's slope" % space)


static func test_render_modes() -> void:
	var mat := {"nodes": [], "color": "$core", "alpha": 1.0, "emission": 1.0, "blend": "mix", "depth_test": false}
	var code3: String = Compiler.compile(mat, {"space": "3d"}).code
	T.ok(code3.contains("blend_mix") and code3.contains("depth_test_disabled"), "3D blend mix and depth_test false")
	mat["blend"] = "add"
	mat["depth_test"] = true
	code3 = Compiler.compile(mat, {"space": "3d"}).code
	T.ok(code3.contains("blend_add") and not code3.contains("depth_test_disabled"), "3D blend add with depth test")
	var code2: String = Compiler.compile(mat, {"space": "2d"}).code
	T.ok(code2.contains("render_mode unshaded, blend_add;") and code2.contains("u_to_srgb"), "2D canvas shader")


static func test_fresnel_per_space() -> void:
	var mat3: Dictionary = Fx.layer0(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "fresnel"}]}})])).get("material", {})
	var mat2: Dictionary = Fx.layer0(Fx.spec("2d", [Fx.sprite({"material": {"nodes": [{"op": "fresnel"}]}})])).get("material", {})
	T.ok(Compiler.compile(mat3, {"space": "3d"}).body.contains("mvfx_fresnel(dot(normalize(NORMAL), normalize(VIEW))"), "3D fresnel uses the surface normal")
	T.ok(Compiler.compile(mat2, {"space": "2d"}).body.contains("mvfx_fresnel_2d(uv"), "2D fresnel uses the quad's edge")


static func test_to_hlsl_leaves_no_glsl_types() -> void:
	for m in _all_materials():
		var h := ToHlsl.to_hlsl(Compiler.compile(m.material, m.spec, m.options).body)
		T.ok(not RegEx.create_from_string("\\bvec[234]\\b|\\btexture\\(u_|\\bmix\\(|\\bfract\\(").search(h), "%s: HLSL body still has GLSL: %s" % [m.where, h.left(200)])


static func test_distinct_params_never_share_a_uniform() -> void:
	var mat: Dictionary = Fx.layer0(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [
		{"op": "mask", "id": "m", "feather_end": 0.3},
		{"op": "mask", "id": "m_feather", "end": 0.7},
	]}})])).get("material", {})
	var c := Compiler.compile(mat, {"space": "3d"})
	T.eq(c.uniforms.size(), 10, "uniform count for two mask nodes (names: %s)" % ", ".join(c.uniforms.keys()))
	T.eq([c.uniforms.get("u_n0_feather_end", {}).get("value"), c.uniforms.get("u_n1_end", {}).get("value")], [0.3, 0.7], "each param keeps its own value")


static func test_texture_uniform_names_are_identifiers() -> void:
	var tex := Fx.texture_path()
	var raw := Fx.spec("3d", [Fx.sprite({"material": {"nodes": [
		{"op": "texture", "id": "t1", "texture": "fx+glow (1)"},
		{"op": "texture", "id": "t2", "texture": "a-b"},
		{"op": "texture", "id": "t3", "texture": "a_b"},
	]}})], {"assets": {"fx+glow (1)": tex, "a-b": tex, "a_b": tex}})
	var r := Fx.check(raw)
	if not T.no_errors(r, "asset names are free text in a spec"):
		return
	var c := Compiler.compile(r.spec.layers[0].material, r.spec)
	var re := RegEx.create_from_string(IDENT)
	for name in c.textures:
		T.ok(re.search(name) != null, "texture uniform \"%s\" is not a shader identifier" % name)
	T.eq(c.textures, {"u_tex_0": "fx+glow (1)", "u_tex_1": "a-b", "u_tex_2": "a_b"}, "three assets, three samplers in order of use")
	var twice := Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "texture", "id": "p", "texture": "a_b"}, {"op": "scroll", "id": "q", "texture": "a_b"}, {"op": "texture", "id": "s", "texture": "a-b"}]}})], {"assets": {"a-b": tex, "a_b": tex}}))
	if T.no_errors(twice, "one asset used twice"):
		var c2 := Compiler.compile(twice.spec.layers[0].material, twice.spec)
		T.eq(c2.textures, {"u_tex_0": "a_b", "u_tex_1": "a-b"}, "an asset used twice shares its sampler")
		T.ok(c2.body.contains("texture(u_tex_0, mvfx_scroll("), "the scroll samples the shared sampler: %s" % c2.body)
