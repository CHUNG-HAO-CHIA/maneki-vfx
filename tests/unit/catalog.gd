extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Compiler := preload("../../addons/maneki_vfx/runtime/shader_compiler.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")
const ScreenFlash := preload("../../addons/maneki_vfx/runtime/screen_flash.gd")

const STRUCTURAL := ["palette", "assets", "glow", "glow_scale", "events", "preview", "layers", "mesh", "material", "nodes", "path", "grade", "any"]


static func _groups() -> Array:
	var cat := Spec.catalog()
	var out := []
	for key in ["effect", "preview", "glow", "layer_common", "material", "style", "grade"]:
		out.append([key, cat[key]])
	for kind in cat["events"]:
		out.append(["events.%s" % kind, cat["events"][kind]["fields"]])
	for kind in cat["layers"]:
		out.append(["layers.%s" % kind, cat["layers"][kind]["fields"]])
	for kind in cat["meshes"]:
		out.append(["meshes.%s" % kind, cat["meshes"][kind]["fields"]])
	for kind in cat["paths"]:
		out.append(["paths.%s" % kind, cat["paths"][kind]["fields"]])
	for op in cat["nodes"]:
		out.append(["nodes.%s" % op, cat["nodes"][op]["params"]])
	for key in ["asset", "node"]:
		out.append(["asset_manifest.%s" % key, cat["asset_manifest"][key]])
	return out


static func _match_arms(path: String, func_name: String) -> PackedStringArray:
	var text := FileAccess.get_file_as_string(path)
	var start := text.find("func %s(" % func_name)
	if start < 0:
		return PackedStringArray()
	var end := text.find("\nstatic func ", start + 1)
	var end2 := text.find("\nfunc ", start + 1)
	if end < 0 or (end2 >= 0 and end2 < end):
		end = end2
	var body := text.substr(start, (end - start) if end > 0 else -1)
	var re := RegEx.create_from_string("(?m)^\\t+\"([a-z0-9_]+)\":")
	var out := PackedStringArray()
	for m in re.search_all(body):
		out.append(m.get_string(1))
	return out


static func test_format_matches_the_runtime() -> void:
	T.eq(Spec.catalog()["format"], Spec.FORMAT, "catalog format vs spec.gd FORMAT")


static func test_every_field_type_is_known_to_the_validator() -> void:
	var known := _match_arms("res://addons/maneki_vfx/runtime/spec.gd", "_typed")
	T.ok(known.size() > 20, "read spec.gd's _typed arms (%d)" % known.size())
	for g in _groups():
		for key in g[1]:
			var def = g[1][key]
			if not T.ok(def is Dictionary and def.has("type"), "%s.%s has a type" % [g[0], key]):
				continue
			T.ok(def["type"] in known, "%s.%s: type \"%s\" has no case in spec.gd _typed" % [g[0], key, def["type"]])
	for t in Spec.catalog()["types"]:
		T.ok(t in known, "catalog.types documents \"%s\", which spec.gd _typed does not handle" % t)


static func test_every_leaf_type_is_documented() -> void:
	var documented: Dictionary = Spec.catalog()["types"]
	var missing := {}
	for g in _groups():
		for key in g[1]:
			var t: String = g[1][key].get("type", "")
			if t in STRUCTURAL or documented.has(t):
				continue
			missing[t] = missing.get(t, []) + ["%s.%s" % [g[0], key]]
	var lines := []
	for t in missing:
		lines.append("%s (used by %s)" % [t, ", ".join(missing[t])])
	T.ok(missing.is_empty(), "types fields use that catalog.types does not describe: %s" % "; ".join(lines))


static func test_every_enum_has_options() -> void:
	for g in _groups():
		for key in g[1]:
			var def: Dictionary = g[1][key]
			if def.get("type") != "enum":
				continue
			var opts = def.get("options")
			if not T.ok(opts is Array and not opts.is_empty(), "%s.%s: an enum needs a non-empty options list" % [g[0], key]):
				continue
			T.ok(opts.all(func(o): return o is String), "%s.%s: options are strings" % [g[0], key])
			if def.has("default"):
				T.ok(def["default"] in opts, "%s.%s: default \"%s\" is one of the options" % [g[0], key, str(def["default"])])


static func _ctx(space: String) -> Dictionary:
	var cat := Spec.catalog()
	var names := {}
	for n in cat["builtin_palette"]:
		names[n] = true
	return {"errors": [], "warnings": [], "cat": cat, "space": space, "godot_only": [], "dir": "", "assets": {}, "custom_nodes": {}, "palette_names": names, "node_types": {}, "duration": 1.0}


static func test_every_default_passes_its_own_type() -> void:
	for g in _groups():
		for key in g[1]:
			var def: Dictionary = g[1][key]
			if not def.has("default"):
				continue
			var spaces: Array = [def["space"]] if def.has("space") else ["3d", "2d"]
			for space in spaces:
				var d = def["default_2d"] if space == "2d" and def.has("default_2d") else def["default"]
				var ctx := _ctx(space)
				var normal = Spec._typed(d, def, "%s.%s" % [g[0], key], ctx)
				T.ok(ctx.errors.is_empty(), "%s.%s default %s in %s: %s" % [g[0], key, T.show(d), space, T.show(ctx.errors)])
				T.eq(normal, d, "%s.%s default is already normalized in %s" % [g[0], key, space])
			if def.has("default_2d"):
				T.ok(def.get("space", "2d") != "3d", "%s.%s is 3D-only and has a default_2d" % [g[0], key])


static func test_core_builds_every_layer_type() -> void:
	var arms := _match_arms("res://addons/maneki_vfx/runtime/core.gd", "build")
	var cat_types: Array = Spec.catalog()["layers"].keys()
	for t in arms:
		T.ok(t in cat_types, "core.gd build() handles \"%s\", which the catalog does not list" % t)
	for t in cat_types:
		T.ok(t in arms, "the catalog lists layer type \"%s\", which core.gd build() does not build" % t)


static func test_meshes_build_every_mesh_kind() -> void:
	var arms := _match_arms("res://addons/maneki_vfx/runtime/meshes.gd", "build")
	for kind in Spec.catalog()["meshes"]:
		T.ok(kind in arms, "the catalog lists mesh \"%s\", which meshes.gd build() does not build" % kind)


static func test_index_coded_options_match_the_runtime() -> void:
	var cat := Spec.catalog()
	T.eq(Burst.SHAPES, cat["layers"]["burst"]["fields"]["shape"]["options"], "burst shape options vs burst.gd SHAPES")
	T.eq(Burst.EMIT_SHAPES, cat["layers"]["burst"]["fields"]["emit_shape"]["options"], "burst emit_shape options vs burst.gd EMIT_SHAPES")
	T.eq(ScreenFlash.MODES, cat["layers"]["screen_flash"]["fields"]["mode"]["options"], "screen_flash mode options vs screen_flash.gd MODES")
	T.eq(Compiler.SHAPES, cat["nodes"]["shape"]["params"]["shape"]["options"], "shape node options vs shader_compiler.gd SHAPES")
	T.eq(Compiler.MATH_OPS, cat["nodes"]["math"]["params"]["fn"]["options"], "math fn options vs shader_compiler.gd MATH_OPS")


static func test_compiler_has_a_branch_for_every_node() -> void:
	var cat := Spec.catalog()
	var line_re := RegEx.create_from_string("(?m)^\\t(float|vec2|vec4) n_n0 = (.*);$")
	for space in ["3d", "2d"]:
		for op in cat["nodes"]:
			if cat["nodes"][op].get("space", space) != space:
				continue
			var raw := Fx.smallest(cat["nodes"][op]["params"], space)
			raw["op"] = op
			var spec := Fx.spec(space, [Fx.sprite({"material": {"nodes": [raw]}})], {"assets": {"tex": Fx.texture_path()}})
			var r := Fx.check(spec)
			if not T.no_errors(r, "one %s node in %s" % [op, space]):
				continue
			var c := Compiler.compile(r.spec.layers[0].material, r.spec)
			var m := line_re.search(c.body)
			if not T.ok(m != null, "%s %s: no line for the node in %s" % [space, op, c.body]):
				continue
			T.ok(m.get_string(2) != "0.0", "%s: shader_compiler.gd has no branch for node \"%s\" (it compiled to 0.0)" % [space, op])
			T.eq(m.get_string(1), r.spec.layers[0].material.nodes[0]["_out"], "%s %s: declared type is the node's output type" % [space, op])
