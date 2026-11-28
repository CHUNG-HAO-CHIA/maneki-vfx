extends RefCounted

const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Compat := preload("../../addons/maneki_vfx/runtime/compat.gd")
const Player3D := preload("../../addons/maneki_vfx/runtime/player_3d.gd")
const Player2D := preload("../../addons/maneki_vfx/runtime/player_2d.gd")

const ROOT := "res://tests/compat"
const CHANGES := "res://tests/compat/look-changes.json"
const META := ["corpus.json", "catalog.json", "look.json"]
const NOT_GROUPS := ["types", "eases", "builtin_palette", "about", "about_structure", "format", "compat", "asset_manifest"]
const TIMES := [0.2, 0.5, 0.8]
const STYLE_TIMES := [0.2, 0.5, 0.8]
const BUILTIN_STYLES := "files/addons/maneki_vfx/styles/"
const DIGITS := 6
const TOLERANCE := 1e-4


static func versions() -> Array:
	var out := []
	var dir := DirAccess.open(ROOT)
	if dir == null:
		return out
	for d in dir.get_directories():
		if Compat.parse_version(d) != [0, 0, 0] and d.count(".") == 2:
			out.append(d)
	out.sort_custom(func(a, b): return Compat.compare(a, b) < 0)
	return out


static func folder(version: String) -> String:
	return ROOT.path_join(version)


static func read_json(path: String):
	return JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null


static func groups(cat: Dictionary) -> Array:
	var out := []
	for key in cat:
		if key in NOT_GROUPS or Compat.KINDS.has(key):
			continue
		if Compat._is_fields(cat[key]):
			out.append([key, cat[key]])
	for sect in Compat.KINDS:
		for kind in cat.get(sect, {}):
			out.append(["%s.%s" % [sect, kind], Compat._group_defs("%s.%s" % [sect, kind], cat)])
	for part in ["asset", "node"]:
		out.append(["asset_manifest." + part, cat.get("asset_manifest", {}).get(part, {})])
	return out


static func entries(cat: Dictionary) -> Dictionary:
	var out := {}
	for g in groups(cat):
		for field in g[1]:
			var def: Dictionary = g[1][field]
			out["%s.%s" % [g[0], field]] = {"group": g[0], "field": field}
			if def.get("type") in ["enum", "enum_list"]:
				for o in def.get("options", []):
					out["%s.%s=%s" % [g[0], field, o]] = {"group": g[0], "field": field, "option": o}
	for sect in Compat.KINDS:
		for kind in cat.get(sect, {}):
			out["%s.%s" % [sect, kind]] = {"kind": sect, "name": kind}
	for e in cat.get("eases", []):
		out["ease=%s" % e] = {"ease": e}
	return out


static func _map_group(g: String, renames: Array) -> String:
	var dot := g.find(".")
	if dot < 0:
		return g
	var sect := g.substr(0, dot)
	var kind := g.substr(dot + 1)
	for r in renames:
		if r["in"] == sect and r["old"] == kind and not r.has("field"):
			var end := Compat.follow(renames, r)
			if end.get("new") is String:
				return "%s.%s" % [sect, end["new"]]
	return g


static func _removed_group(g: String, renames: Array) -> bool:
	var dot := g.find(".")
	if dot < 0:
		return false
	var sect := g.substr(0, dot)
	var kind := g.substr(dot + 1)
	return Compat.KINDS.has(sect) and renames.any(func(r): return r["in"] == sect and r["old"] == kind and not r.has("field") and not (Compat.follow(renames, r).get("new") is String))


static func _map_field(groups: Array, f: String, renames: Array):
	for r in renames:
		if r["in"] in groups and r["old"] == f and not r.has("field"):
			var end := Compat.follow(renames, r)
			return end.get("new") if end.get("new") is String else false
	return f


static func _all_renames(snap: Dictionary, cat: Dictionary) -> Array:
	var out := []
	var from := Compat.format_number(str(snap.get("format", "maneki-vfx/0")))
	for f in Compat.formats(cat):
		if Compat.format_number(f["format"]) > from:
			for r in f.get("renames", []):
				if r is Dictionary and r.get("in") is String and r.get("old") is String:
					out.append(r)
	out.append_array(Compat.renames(cat))
	return out


static func catalog_problems(snap: Dictionary, cat: Dictionary, version: String) -> Array:
	var now := entries(cat)
	var renames := _all_renames(snap, cat)
	var problems := []
	var gone := []
	for g in groups(snap):
		if _removed_group(g[0], renames):
			continue
		var g2 := _map_group(g[0], renames)
		var defs := Compat._group_defs(g2, cat)
		for f in g[1]:
			var f2 = _map_field([g[0], g2], f, renames)
			if f2 is bool:
				continue
			var where := "%s.%s" % [g[0], f]
			if not now.has("%s.%s" % [g2, f2]):
				gone.append(where)
				continue
			var was: Dictionary = g[1][f]
			var is_now: Dictionary = defs[f2]
			if is_now.get("required", false) and not was.get("required", false):
				problems.append("%s became required since %s, so a file without it stops loading" % [where, version])
			for key in ["default", "default_2d"]:
				if not was.has(key) or (is_now.has(key) and JSON.stringify(is_now[key]) == JSON.stringify(was[key])):
					continue
				var record := Compat.defaults_changed(cat).filter(func(d): return d["in"] == g2 and d["field"] == f2 and Compat.compare(d["since"], version) > 0 and JSON.stringify(d.get("was_2d" if key == "default_2d" else "was", d["was"])) == JSON.stringify(was[key]))
				if record.is_empty():
					problems.append("the %s of %s was %s in %s and is %s now, with no record in the catalog's compat.defaults (add {\"in\": \"%s\", \"field\": \"%s\", \"was\": %s, \"since\": \"<the release that changes it>\"}, and name it in the changelog)" % [
						key, where, JSON.stringify(was[key]), version, JSON.stringify(is_now.get(key)), g2, f2, JSON.stringify(was[key]),
					])
			if was.get("type") in ["enum", "enum_list"]:
				for o in was.get("options", []):
					var o2 = o
					for r in renames:
						if r.get("field") == f2 and r["in"] in [g[0], g2] and r["old"] == o:
							o2 = Compat.follow(renames, r).get("new", false)
					if o2 is String and not (o2 in is_now.get("options", [])):
						gone.append("%s=%s" % [where, o])
	for sect in Compat.KINDS:
		for kind in snap.get(sect, {}):
			var k2 := _map_group("%s.%s" % [sect, kind], renames)
			if not now.has(k2) and not renames.any(func(r): return r["in"] == sect and r["old"] == kind and not (Compat.follow(renames, r).get("new") is String)):
				gone.append("%s.%s" % [sect, kind])
	for e in snap.get("eases", []):
		if not (e in cat.get("eases", [])):
			gone.append("ease %s" % e)
	if not gone.is_empty():
		problems.append("names of %s are gone with no record in the catalog's compat.renames: %s" % [version, ", ".join(gone.slice(0, 12))])
	return problems


static func coverage(files: Array, cat: Dictionary) -> Dictionary:
	var covers := {}
	for f in files:
		if not (f.kind in ["effect", "style", "manifest"]):
			continue
		var raw = read_json(f.path)
		if raw is Dictionary:
			covers.merge(Compat.coverage(raw, f.kind, cat).covers)
	return covers


static func load_style(ref: String, base_dir: String, version: String, pin_from: String) -> Dictionary:
	if not ref.ends_with(".json"):
		return Style.load_style(ref, base_dir)
	var path := Spec.resolve_path(ref, base_dir)
	var raw = read_json(path)
	if not (raw is Dictionary):
		return Style.load_style(ref, base_dir)
	return style_from(raw, path, version, pin_from)


static func style_from(raw: Dictionary, path: String, version: String, pin_from: String) -> Dictionary:
	var p := Compat.plan(raw, "style", Spec.catalog(), version, "style", pin_from)
	if p.stop:
		return {"ok": false, "errors": p.errors, "warnings": [], "style": Style.defaults()}
	var st := Style.check(p.data, path)
	st.warnings = p.warnings + st.warnings
	return st


static func load_effect(path: String, version: String, pin_from: String, style_override: Dictionary = {}) -> Dictionary:
	var raw = read_json(path)
	if not (raw is Dictionary):
		return {"ok": false, "errors": ["%s is not a JSON object" % path], "warnings": []}
	var p := Compat.plan(raw, "effect", Spec.catalog(), version, "", pin_from)
	if p.stop:
		return {"ok": false, "errors": p.errors, "warnings": []}
	var r := Spec.check(p.data, path)
	var out := {"ok": r.ok, "errors": r.errors, "warnings": p.warnings + r.warnings, "spec": r.spec, "style": {}}
	if not r.ok:
		return out
	var st := style_override
	if st.is_empty():
		st = load_style(str(r.spec.get("style", "")), r.spec.get("_dir", ""), version, pin_from)
	if not st.get("ok", false):
		out.ok = false
		out.errors = out.errors + st.get("errors", [])
		return out
	out.style = st.style
	return out


static func player(loaded: Dictionary) -> Node:
	var p: Node = Player3D.new() if loaded.spec.get("space", "3d") == "3d" else Player2D.new()
	p.setup(loaded.spec, loaded.style)
	(Engine.get_main_loop() as SceneTree).root.add_child(p)
	return p


static func play_length(p) -> float:
	var total: float = p.duration()
	if is_inf(total) and p.has_method("set_loops"):
		p.set_loops(1)
		total = p.duration()
	return total


static func round_num(x: float) -> float:
	if x == 0.0 or is_nan(x) or is_inf(x):
		return 0.0 if is_nan(x) else x
	var places := DIGITS - int(ceil(log(absf(x)) / log(10.0)))
	return snappedf(x, pow(10.0, -places))


static func numbers(v):
	if v is float or v is int:
		return round_num(float(v))
	if v is bool or v is String or v is StringName:
		return v if not (v is StringName) else str(v)
	if v is Vector2 or v is Vector2i:
		return [round_num(v.x), round_num(v.y)]
	if v is Vector3 or v is Vector3i:
		return [round_num(v.x), round_num(v.y), round_num(v.z)]
	if v is Vector4 or v is Quaternion:
		return [round_num(v.x), round_num(v.y), round_num(v.z), round_num(v.w)]
	if v is Color:
		return [round_num(v.r), round_num(v.g), round_num(v.b), round_num(v.a)]
	if v is Transform3D:
		return numbers(v.basis.x) + numbers(v.basis.y) + numbers(v.basis.z) + numbers(v.origin)
	if v is Transform2D:
		return numbers(v.x) + numbers(v.y) + numbers(v.origin)
	if v is ImageTexture:
		var img: Image = v.get_image()
		if img == null:
			return "texture"
		if img.get_height() > 1:
			return {"size": [img.get_width(), img.get_height()]}
		var px := []
		for i in 4:
			var c := img.get_pixel(int(round((img.get_width() - 1) * i / 3.0)), 0)
			px.append_array(numbers(c))
		return {"size": [img.get_width(), img.get_height()], "px": px}
	if v is Texture2D:
		return {"size": [v.get_width(), v.get_height()]}
	if v is Array or v is PackedFloat32Array or v is PackedVector2Array or v is PackedVector3Array or v is PackedColorArray:
		var out := []
		for e in v:
			out.append(numbers(e))
		return out
	if v is Dictionary:
		var out := {}
		for k in v:
			out[str(k)] = numbers(v[k])
		return out
	if v == null:
		return null
	return type_string(typeof(v))


static func _material(layer) -> ShaderMaterial:
	var b = layer.get("binding")
	if b != null and b.get("material") is ShaderMaterial:
		return b.material
	var m = layer.get("material")
	return m if m is ShaderMaterial else null


static func layer_numbers(layer) -> Dictionary:
	var node: Node = layer.node
	var e := {}
	if node == null:
		return {"node": "none"}
	e["visible"] = bool(node.get("visible")) if node.get("visible") != null else true
	if not e["visible"]:
		return e
	if node is Node3D:
		e["xform"] = numbers((node as Node3D).transform)
	elif node is Node2D:
		e["xform"] = numbers((node as Node2D).transform)
	for prop in ["light_energy", "light_color", "omni_range", "energy", "color", "texture_scale", "size", "modulate", "albedo_mix", "layer"]:
		var v = node.get(prop)
		if v != null and not (v is Object):
			e[prop] = numbers(v)
	var mat := _material(layer)
	if mat != null and mat.shader != null:
		e["shader"] = mat.shader.code.sha256_text().left(16)
		var params := {}
		for u in mat.shader.get_shader_uniform_list():
			params[u["name"]] = numbers(mat.get_shader_parameter(u["name"]))
		e["params"] = params
	var mesh = layer.get("mesh")
	if mesh is ArrayMesh and mesh.get_surface_count() > 0:
		e["mesh"] = {"vertices": mesh.surface_get_array_len(0), "aabb": numbers(mesh.get_aabb().position) + numbers(mesh.get_aabb().size)}
	return e


static func look(p: Node, times: Array = TIMES) -> Dictionary:
	var total: float = play_length(p)
	var events := []
	for ev in p.core.spec.get("events", []):
		events.append([ev["type"], round_num(float(ev.get("at", 0.0))), round_num(float(ev.get("duration", 0.0)))])
	var samples := []
	for f in times:
		p.seek(total * float(f))
		var at := {}
		for layer in p.core.layers:
			at[str(layer.def["id"])] = layer_numbers(layer)
		samples.append({"shake": numbers(p.core.shake_offset), "layers": at})
	return {"duration": round_num(total), "events": events, "samples": samples}


static func style_values(style: Dictionary) -> Dictionary:
	var out := {}
	for k in style:
		if not str(k).begins_with("_"):
			out[str(k)] = portable(numbers(style[k]))
	return out


static func portable(v):
	if v is String:
		var at: int = v.find("/files/")
		if at >= 0 and v.contains("tests/compat/"):
			return v.substr(at + 7)
		return v.trim_prefix("res://")
	if v is Array:
		return v.map(func(e): return portable(e))
	if v is Dictionary:
		var out := {}
		for k in v:
			out[k] = portable(v[k])
		return out
	return v


static func builtin_style(rel: String) -> String:
	return rel.trim_prefix(BUILTIN_STYLES).get_basename() if rel.begins_with(BUILTIN_STYLES) and not rel.trim_prefix(BUILTIN_STYLES).contains("/") else ""


static func diff(a, b, path: String = "") -> String:
	if (a is float or a is int) and (b is float or b is int):
		var x := float(a)
		var y := float(b)
		return "" if absf(x - y) <= TOLERANCE * maxf(1.0, maxf(absf(x), absf(y))) else "%s: %s, was %s" % [path, str(x), str(y)]
	if a is Array and b is Array:
		if a.size() != b.size():
			return "%s: %d items, was %d" % [path, a.size(), b.size()]
		for i in a.size():
			var d := diff(a[i], b[i], "%s[%d]" % [path, i])
			if d != "":
				return d
		return ""
	if a is Dictionary and b is Dictionary:
		for k in b:
			if not a.has(k):
				return "%s.%s: missing now" % [path, k]
		for k in a:
			if not b.has(k):
				return "%s.%s: new" % [path, k]
			var d := diff(a[k], b[k], "%s.%s" % [path, k])
			if d != "":
				return d
		return ""
	if typeof(a) != typeof(b) or a != b:
		return "%s: %s, was %s" % [path, JSON.stringify(a), JSON.stringify(b)]
	return ""


static func declared() -> Array:
	var d = read_json(CHANGES)
	if d is Dictionary and d.get("changes") is Array:
		return d["changes"]
	return []


static func is_declared(version: String, key: String) -> Dictionary:
	for c in declared():
		if c is Dictionary and c.get("corpus") == version and c.get("file") == key:
			return c
	return {}
