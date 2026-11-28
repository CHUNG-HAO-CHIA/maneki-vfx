extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Values := preload("../../addons/maneki_vfx/runtime/values.gd")
const Compiler := preload("../../addons/maneki_vfx/runtime/shader_compiler.gd")

const SPACES := ["3d", "2d"]


static func expected_default(def: Dictionary, space: String):
	return def["default_2d"] if space == "2d" and def.has("default_2d") else def["default"]


static func _check_defaults(normalized: Dictionary, defs: Dictionary, space: String, where: String) -> void:
	for key in defs:
		var def: Dictionary = defs[key]
		if not def.has("default"):
			continue
		if def.has("space") and def["space"] != space:
			T.ok(not normalized.has(key), "%s.%s is %s-only and must not be filled in a %s effect" % [where, key, def["space"], space])
			continue
		var want = expected_default(def, space)
		if T.ok(normalized.has(key), "%s.%s: the catalog default (%s) is missing from the normalized spec" % [where, key, T.show(want)]):
			T.eq(normalized[key], want, "%s %s.%s default" % [space, where, key])


static func _with_texture(raw: Dictionary) -> Dictionary:
	raw["assets"] = {"tex": Fx.texture_path()}
	return raw


static func test_minimal_spec_gets_effect_defaults() -> void:
	var cat := Spec.catalog()
	for space in SPACES:
		var r := Fx.check({"space": space, "duration": 0.5, "layers": [Fx.sprite()]})
		if not T.no_errors(r, "minimal %s spec" % space):
			continue
		var s: Dictionary = r.spec
		T.eq(s["format"], "maneki-vfx/0", "format is filled in")
		_check_defaults(s, cat["effect"], space, "effect")
		_check_defaults(s["glow"], cat["glow"], space, "glow")
		_check_defaults(s["preview"], cat["preview"], space, "preview")
		T.eq(s["events"], [], "events default to an empty list")
		T.eq(s["palette"], {}, "palette defaults to empty")


static func test_every_layer_type_gets_its_defaults() -> void:
	var cat := Spec.catalog()
	for space in SPACES:
		for type in cat["layers"]:
			if cat["layers"][type].get("space", space) != space:
				continue
			var defs: Dictionary = cat["layer_common"].duplicate()
			defs.merge(cat["layers"][type]["fields"])
			var raw := Fx.smallest(defs, space, ["type"])
			raw["type"] = type
			var r := Fx.check(Fx.spec(space, [raw], {"duration": 0.8}))
			if not T.no_errors(r, "smallest %s layer in %s (%s)" % [type, space, T.show(raw)]):
				continue
			var layer: Dictionary = r.spec.layers[0]
			_check_defaults(layer, defs, space, "%s %s" % [space, type])
			T.eq(layer["id"], "%s_0" % type, "%s %s: a layer without an id gets type_index" % [space, type])
			var want_life := 0.0 if type == "burst" else 0.8
			T.eq(layer["life"], want_life, "%s %s: default life (burst: 0 = all at once; others: until the end)" % [space, type])


static func test_life_default_runs_to_the_end_from_start() -> void:
	var layer := Fx.layer0(Fx.spec("3d", [Fx.sprite({"start": 0.25})], {"duration": 1.0}))
	T.near(layer.get("life"), 0.75, "life defaults to duration - start", 1e-9)


static func test_material_defaults() -> void:
	var cat := Spec.catalog()
	for space in SPACES:
		var layer := Fx.layer0(Fx.spec(space, [Fx.sprite()]))
		var m: Dictionary = layer.get("material", {})
		_check_defaults(m, cat["material"], space, "%s material" % space)
		T.eq(m.get("alpha"), 1.0, "%s: alpha is 1 when there are no nodes" % space)
		var with_nodes := Fx.layer0(Fx.spec(space, [Fx.sprite({"material": {"nodes": [{"op": "noise", "id": "a"}, {"op": "remap", "id": "b", "in": "a"}]}})]))
		T.eq(with_nodes.get("material", {}).get("alpha"), "b", "%s: alpha defaults to the last node" % space)


static func test_mesh_defaults() -> void:
	var cat := Spec.catalog()
	for space in SPACES:
		for shape in cat["meshes"]:
			var kind: Dictionary = cat["meshes"][shape]
			if shape == "asset" or (kind.has("space") and kind["space"] != space):
				continue
			var raw_mesh := Fx.smallest(kind["fields"], space)
			raw_mesh["shape"] = shape
			var layer := Fx.layer0(Fx.spec(space, [{"type": "mesh_shell", "mesh": raw_mesh, "material": {}}]))
			var mesh: Dictionary = layer.get("mesh", {})
			T.eq(mesh.get("shape"), shape, "%s mesh %s keeps its shape" % [space, shape])
			_check_defaults(mesh, kind["fields"], space, "%s mesh %s" % [space, shape])


static func test_path_defaults() -> void:
	var cat := Spec.catalog()
	for space in SPACES:
		for type in cat["paths"]:
			var raw := Fx.smallest(cat["paths"][type]["fields"], space)
			raw["type"] = type
			var layer := Fx.layer0(Fx.spec(space, [{"type": "trail", "path": raw, "material": {}}]))
			_check_defaults(layer.get("path", {}), cat["paths"][type]["fields"], space, "%s path %s" % [space, type])


static func test_node_defaults() -> void:
	var cat := Spec.catalog()
	for space in SPACES:
		for op in cat["nodes"]:
			if cat["nodes"][op].get("space", space) != space:
				continue
			var params: Dictionary = cat["nodes"][op]["params"]
			var raw := Fx.smallest(params, space)
			raw["op"] = op
			var r := Fx.check(_with_texture(Fx.spec(space, [Fx.sprite({"material": {"nodes": [raw]}})])))
			if not T.no_errors(r, "smallest %s node in %s (%s)" % [op, space, T.show(raw)]):
				continue
			var n: Dictionary = r.spec.layers[0].material.nodes[0]
			_check_defaults(n, params, space, "%s node %s" % [space, op])
			T.eq(n.get("id"), "n0", "a node without an id gets n<index>")
			T.eq(n.get("op"), op, "op is kept")
			T.ok(n.has("_out"), "%s node %s has an output type" % [space, op])


static func test_event_defaults() -> void:
	var cat := Spec.catalog()
	for kind in cat["events"]:
		var raw := Fx.smallest(cat["events"][kind]["fields"], "3d")
		raw["type"] = kind
		var r := Fx.check(Fx.spec("3d", [Fx.sprite()], {"events": [raw]}))
		if T.no_errors(r, "smallest %s event" % kind):
			_check_defaults(r.spec.events[0], cat["events"][kind]["fields"], "3d", "event %s" % kind)
			T.eq(r.spec.events[0].get("type"), kind, "event type is kept")


static func test_values_are_normalized() -> void:
	var layer := Fx.layer0(Fx.spec("3d", [{"type": "burst", "lifetime": 0.5, "speed": [1, 2], "direction": [1, 0], "count": 10.0, "spin": 90}]))
	T.eq(layer.get("lifetime"), [0.5, 0.5], "a single number range becomes [n, n]")
	T.eq(layer.get("direction"), [1, 0, 0.0], "a vec3 written as [x, y] gets z = 0")
	T.ok(typeof(layer.get("count")) == TYPE_INT, "an int field is an int after checking (got %s)" % type_string(typeof(layer.get("count"))))
	T.eq(layer.get("spin"), [90.0, 90.0], "spin as one number")
	var bad := Fx.check(Fx.spec("3d", [{"type": "burst", "emit_size": 2}]))
	T.has_error(bad, "layers[0].emit_size", "expected [x, y, z]", "emit_size is a vec3; one number is not accepted")
	var node := Fx.layer0(Fx.spec("2d", [Fx.sprite({"material": {"nodes": [{"op": "polar", "center": 0.5}]}})]))
	T.eq(node.get("material", {}).get("nodes", [{}])[0].get("center"), [0.5, 0.5], "a vec2 written as one number becomes [n, n]")


static func test_mesh_shortcuts() -> void:
	var arc: Dictionary = Fx.layer0(Fx.spec("3d", [{"type": "mesh_shell", "mesh": "arc_120", "material": {}}])).get("mesh", {})
	T.eq(arc.get("shape"), "arc", "arc_120 is an arc")
	T.eq(arc.get("angle"), 120.0, "arc_120 has angle 120")
	T.eq(arc.get("inner"), 0.6, "arc_120 keeps the arc's other defaults")
	var cone: Dictionary = Fx.layer0(Fx.spec("3d", [{"type": "mesh_shell", "mesh": "cone", "material": {}}])).get("mesh", {})
	T.eq(cone.get("shape"), "cylinder", "cone is a cylinder")
	T.eq(cone.get("radius_top"), 0.0, "cone has radius_top 0")
	T.eq(cone.get("radius_bottom"), 1.0, "cone keeps the cylinder's radius_bottom default")
	var cone2: Dictionary = Fx.layer0(Fx.spec("3d", [{"type": "mesh_shell", "mesh": {"shape": "cone", "radius_bottom": 0.5}, "material": {}}])).get("mesh", {})
	T.eq([cone2.get("shape"), cone2.get("radius_top"), cone2.get("radius_bottom")], ["cylinder", 0.0, 0.5], "{shape: cone} with options")
	var ring: Dictionary = Fx.layer0(Fx.spec("2d", [{"type": "mesh_shell", "mesh": "ring", "material": {}}])).get("mesh", {})
	T.eq([ring.get("shape"), ring.get("segments")], ["ring", 64], "\"ring\" is a ring with its defaults")
	var arc2d: Dictionary = Fx.layer0(Fx.spec("2d", [{"type": "mesh_shell", "mesh": "arc_45", "material": {}}])).get("mesh", {})
	T.ok(not arc2d.has("bow"), "a 2D arc has no 3D-only bow")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "mesh_shell", "mesh": "arc_0", "material": {}}])), "layers[0].mesh.angle", "below the minimum")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "mesh_shell", "mesh": "arc_abc", "material": {}}])), "layers[0].mesh", "unknown mesh")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "mesh_shell", "mesh": {"shape": "ring", "inner": 1, "outer": 0.5}, "material": {}}])), "layers[0].mesh", "inner must be smaller")


static func _node_out(space: String, nodes: Array) -> Array:
	var r := Fx.check(_with_texture(Fx.spec(space, [Fx.sprite({"material": {"nodes": nodes}})])))
	if not T.no_errors(r, "nodes %s" % T.show(nodes)):
		return []
	return r.spec.layers[0].material.nodes.map(func(n): return n["_out"])


static func test_node_output_types() -> void:
	T.eq(_node_out("3d", [{"op": "texture", "texture": "tex", "channel": "rgba"}]), ["vec4"], "texture rgba outputs color")
	T.eq(_node_out("3d", [{"op": "texture", "texture": "tex"}]), ["float"], "texture r (default) outputs a number")
	T.eq(_node_out("3d", [{"op": "texture", "texture": "tex", "channel": "luma"}]), ["float"], "texture luma outputs a number")
	T.eq(_node_out("3d", [{"op": "scroll"}]), ["vec2"], "scroll without a texture outputs UVs")
	T.eq(_node_out("3d", [{"op": "scroll", "texture": "tex"}]), ["float"], "scroll with a texture outputs its channel")
	T.eq(_node_out("3d", [{"op": "scroll", "texture": "tex", "channel": "rgba"}]), ["vec4"], "scroll with a texture, rgba")
	T.eq(_node_out("2d", [{"op": "mix", "a": "$primary", "b": "#ffffff", "t": 0.5}]), ["vec4"], "mix of colors outputs color")
	T.eq(_node_out("2d", [{"op": "mix", "a": 0, "b": 1, "t": 0.5}]), ["float"], "mix of numbers outputs a number")
	T.eq(_node_out("2d", [{"op": "mix", "a": 0, "b": [1, 0, 0], "t": "life"}]), ["vec4"], "mix of a number and a color array outputs color")
	T.eq(_node_out("2d", [{"op": "noise", "id": "a"}, {"op": "gradient_map", "id": "g", "in": "a", "gradient": [[0, "$dark"], [1, "$core"]]}, {"op": "mix", "a": "g", "b": 0.0, "t": "a"}]), ["float", "vec4", "vec4"], "mix of a color node and a number outputs color")
	T.eq(_node_out("2d", [{"op": "noise", "id": "a"}, {"op": "noise", "id": "b"}, {"op": "mix", "a": "a", "b": "b", "t": 0.5}]), ["float", "float", "float"], "mix of two number nodes outputs a number")
	T.eq(_node_out("3d", [{"op": "polar"}, {"op": "uv_transform"}, {"op": "distort", "by": 0.5}]), ["vec2", "vec2", "vec2"], "UV nodes output vec2")


static func test_mix_accepts_number_curves() -> void:
	var curve := {"curve": [[0, 0.0], [1, 1.0]]}
	var r := Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [
		{"op": "mix", "id": "m", "a": curve, "b": 1.0, "t": 0.5},
		{"op": "mix", "id": "c", "a": curve, "b": "$core", "t": "m"},
	]}})]))
	if not T.no_errors(r, "mix with a number curve"):
		return
	var nodes: Array = r.spec.layers[0].material.nodes
	T.eq([nodes[0]["_out"], nodes[1]["_out"]], ["float", "vec4"], "a number curve with a number gives a number; with a color, a color")
	var c := Compiler.compile(r.spec.layers[0].material, r.spec)
	T.eq(c.uniforms.get("u_n0_a"), {"type": "float", "value": curve}, "number curve in a number mix: a float uniform")
	T.eq(c.uniforms.get("u_n1_a"), {"type": "float", "value": curve}, "number curve in a color mix: a float uniform, not a color")
	T.ok(c.body.contains("mvfx_mix4(vec4(vec3(u_n1_a), 1.0), u_n1_b, n_m)"), "read as gray in the color mix: %s" % c.body)


static func test_2d_defaults_are_in_pixels() -> void:
	var cat := Spec.catalog()
	var groups := {}
	for type in cat["layers"]:
		groups["layers." + type] = cat["layers"][type]["fields"]
	for kind in cat["events"]:
		groups["events." + kind] = cat["events"][kind]["fields"]
	var same := []
	for g in groups:
		var defs: Dictionary = groups[g]
		for key in defs:
			var def: Dictionary = defs[key]
			if not def.has("default") or not str(def.get("doc", "")).to_lower().contains("in 2d"):
				continue
			if not str(def.get("doc", "")).contains("pixels"):
				continue
			var nonzero := [false]
			Spec._each_number(def["default"], func(n): nonzero[0] = nonzero[0] or n != 0.0)
			if not nonzero[0]:
				continue
			var d2 = _default_in(g, key, "2d")
			var d3 = _default_in(g, key, "3d")
			if T.differ(d2, d3) == "":
				same.append("%s.%s = %s" % [g, key, T.show(d3)])
	T.ok(same.is_empty(), "these unit-bearing defaults are the 3D value (meters) in a 2D effect too (pixels): %s" % ", ".join(same))


static func _default_in(group: String, key: String, space: String):
	var parts := group.split(".")
	if parts[0] == "events":
		var ev := {"type": parts[1], "at": 0.0}
		if parts[1] == "cue":
			ev["name"] = "x"
		var r := Fx.check(Fx.spec(space, [Fx.sprite()], {"events": [ev]}))
		return r.spec.get("events", [{}])[0].get(key)
	var cat := Spec.catalog()
	var defs: Dictionary = cat["layer_common"].duplicate()
	defs.merge(cat["layers"][parts[1]]["fields"])
	var raw := Fx.smallest(defs, space, ["type"])
	raw["type"] = parts[1]
	var r := Fx.check(Fx.spec(space, [raw]))
	return r.spec.get("layers", [{}])[0].get(key)


static func test_lone_numbers_for_vectors_are_errors() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"billboard": false, "rotation": 45})])), "layers[0].rotation", "a 3D rotation is [x, y, z] in degrees; one number does not say which axis")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"rotation": {"curve": [[0, 0], [1, 90]]}})])), "layers[0].rotation", "one number does not say which axis")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"position": 1})])), "layers[0].position", "write every axis: [x, y, z] in meters")
	T.has_error(Fx.check(Fx.spec("2d", [Fx.sprite({"position": 5})])), "layers[0].position", "write every axis: [x, y] in pixels")
	T.no_errors(Fx.check(Fx.spec("3d", [Fx.sprite({"rotation": [0, 0, 45], "position": 0})])), "a 3D rotation with every axis, and position 0")
	T.no_errors(Fx.check(Fx.spec("2d", [Fx.sprite({"rotation": 45, "position": [10, 20]})])), "a 2D rotation is one number")
	T.eq(Fx.layer0(Fx.spec("3d", [Fx.sprite({"rotation": 0})])).get("rotation"), 0.0, "rotation 0 is the default and allowed")


static func test_default_2d_every_field_both_spaces() -> void:
	var found := {}
	for g in _default_groups():
		var defs: Dictionary = g[2]
		for key in defs:
			var def: Dictionary = defs[key]
			if not def.has("default_2d"):
				continue
			found["%s.%s" % [g[1], key]] = def["default_2d"]
			T.ok(not (def.get("space", "") == "3d"), "%s.%s is 3D-only but has a default_2d" % [g[1], key])
			for space in SPACES:
				var owner := _owner_in(g[0], g[1], space)
				T.eq(owner.get(key), expected_default(def, space), "%s %s.%s through the validator" % [space, g[1], key])
				T.eq(Spec.default_of(def, space), expected_default(def, space), "Spec.default_of %s %s.%s" % [space, g[1], key])
	var listed := {"sprite.size": 120, "distortion.size": 240, "burst.speed": [120, 320], "burst.size": [5, 12], "trail.width": 18, "arc.inner": 60, "arc.outer": 100, "ring.inner": 60, "ring.outer": 100, "disc.radius": 100, "quad.size": [100, 100], "path arc.radius": 100, "shake.amplitude": 12}
	for k in listed:
		T.eq(found.get(k, "(no default_2d)"), listed[k], "default_2d of %s" % k)
	var copy = Spec.default_of(Spec.catalog()["layers"]["burst"]["fields"]["speed"], "2d")
	copy[0] = -1.0
	T.eq(Spec.catalog()["layers"]["burst"]["fields"]["speed"]["default_2d"], [120.0, 320.0], "default_of hands out a copy")


static func _default_groups() -> Array:
	var cat := Spec.catalog()
	var out := []
	for t in cat["layers"]:
		var defs: Dictionary = cat["layer_common"].duplicate()
		defs.merge(cat["layers"][t]["fields"])
		out.append(["layer", t, defs])
	for m in cat["meshes"]:
		out.append(["mesh", m, cat["meshes"][m]["fields"]])
	for p in cat["paths"]:
		out.append(["path", "path " + p, cat["paths"][p]["fields"]])
	for e in cat["events"]:
		out.append(["event", e, cat["events"][e]["fields"]])
	for op in cat["nodes"]:
		out.append(["node", "node " + op, cat["nodes"][op]["params"]])
	out.append(["material", "material", cat["material"]])
	out.append(["glow", "glow", cat["glow"]])
	out.append(["preview", "preview", cat["preview"]])
	return out


static func _owner_in(kind: String, name: String, space: String) -> Dictionary:
	var cat := Spec.catalog()
	var raw := {}
	var pick := func(r: Dictionary) -> Dictionary: return {}
	match kind:
		"layer":
			raw = Fx.spec(space, [_smallest_layer(name, space)])
			pick = func(r): return r.spec.layers[0]
		"mesh":
			if cat["meshes"][name].get("space", space) != space:
				return {}
			var m := Fx.smallest(cat["meshes"][name]["fields"], space)
			m["shape"] = name
			if name == "asset":
				return {}
			raw = Fx.spec(space, [{"type": "mesh_shell", "mesh": m, "material": {}}])
			pick = func(r): return r.spec.layers[0].mesh
		"path":
			var t := name.trim_prefix("path ")
			var pth := Fx.smallest(cat["paths"][t]["fields"], space)
			pth["type"] = t
			raw = Fx.spec(space, [{"type": "trail", "path": pth, "material": {}}])
			pick = func(r): return r.spec.layers[0].path
		"event":
			var ev := Fx.smallest(cat["events"][name]["fields"], space)
			ev["type"] = name
			raw = Fx.spec(space, [Fx.sprite()], {"events": [ev]})
			pick = func(r): return r.spec.events[0]
		"node":
			var op := name.trim_prefix("node ")
			var n := Fx.smallest(cat["nodes"][op]["params"], space)
			n["op"] = op
			raw = _with_texture(Fx.spec(space, [Fx.sprite({"material": {"nodes": [n]}})]))
			pick = func(r): return r.spec.layers[0].material.nodes[0]
		"material":
			raw = Fx.spec(space, [Fx.sprite()])
			pick = func(r): return r.spec.layers[0].material
		"glow", "preview":
			raw = Fx.spec(space, [Fx.sprite()])
			pick = func(r): return r.spec[kind]
	var r := Fx.check(raw)
	if not T.no_errors(r, "the smallest %s spec holding %s" % [space, name]):
		return {}
	return pick.call(r)


static func _smallest_layer(type: String, space: String) -> Dictionary:
	var cat := Spec.catalog()
	var defs: Dictionary = cat["layer_common"].duplicate()
	defs.merge(cat["layers"][type]["fields"])
	var raw := Fx.smallest(defs, space, ["type"])
	raw["type"] = type
	return raw


static func test_alpha_default() -> void:
	var cases := [
		[[{"op": "noise", "id": "a"}, {"op": "gradient_map", "id": "g", "in": "a", "gradient": [[0, "$dark"], [1, "$core"]]}], "a", "a trailing color node is passed over"],
		[[{"op": "noise", "id": "a"}, {"op": "remap", "id": "b", "in": "a"}, {"op": "polar", "id": "p"}], "b", "a trailing UV node is passed over"],
		[[{"op": "polar", "id": "p"}, {"op": "texture", "id": "t", "texture": "tex", "channel": "rgba"}], 1.0, "no node outputs a number"],
		[[], 1.0, "no nodes"],
		[[{"op": "texture", "id": "t", "texture": "tex"}], "t", "a texture's single channel is a number"],
	]
	for c in cases:
		var r := Fx.check(_with_texture(Fx.spec("3d", [Fx.sprite({"material": {"nodes": c[0]}})])))
		if T.no_errors(r, c[2]):
			T.eq(r.spec.layers[0].material.get("alpha"), c[1], "alpha default: " + c[2])
	var written := Fx.layer0(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "noise", "id": "a"}, {"op": "noise", "id": "b"}], "alpha": "a"}})]))
	T.eq(written.get("material", {}).get("alpha"), "a", "a written alpha is kept")


static func test_defaults_are_not_shared_with_the_catalog() -> void:
	var cat_default: Array = Spec.catalog()["layers"]["burst"]["fields"]["lifetime"]["default"]
	var before := cat_default.duplicate()
	var r1 := Fx.check(Fx.spec("3d", [{"type": "burst"}]))
	var lt: Array = r1.spec.layers[0]["lifetime"]
	lt[1] = 9.0
	var r2 := Fx.check(Fx.spec("3d", [{"type": "burst"}]))
	var shared := is_same(lt, cat_default)
	T.eq(r2.spec.layers[0]["lifetime"], before, "a second spec's default lifetime after the first spec's copy was edited")
	T.ok(not shared, "the normalized lifetime is the catalog's own array (editing one spec edits the catalog)")
	lt[1] = before[1]
	cat_default[1] = before[1]
