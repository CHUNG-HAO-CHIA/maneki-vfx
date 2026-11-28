extends SceneTree

const CATALOG := "res://addons/maneki_vfx/catalog/catalog.json"
const SCHEMA_OUT := "res://addons/maneki_vfx/catalog/effect.schema.json"
const SKILL_DIR := "skills/maneki-vfx"
const MD_OUT := "references/catalog.md"
const USAGE := "usage: godot --headless --path <project> --script res://addons/maneki_vfx/tools/gen_reference.gd -- [--check] [--skill-dir <dir>]"

const TITLES := {
	"types": "Value types", "eases": "Eases", "builtin_palette": "Built-in palette", "effect": "Effect",
	"preview": "Preview", "glow": "Glow", "events": "Events", "layer_common": "Layer common fields",
	"layers": "Layer types", "material": "Material", "meshes": "Meshes", "paths": "Paths",
	"nodes": "Shader nodes", "style": "Style profile", "grade": "Grade", "asset_manifest": "Asset manifest",
	"compat": "Compatibility",
}

const KIND_KEY := {"events": "type", "layers": "type", "meshes": "shape", "paths": "type", "nodes": "op"}

const ID_PATTERN := "^[a-z][a-z0-9_]{0,31}$"
const INPUT_PATTERN := "^[a-z][a-z0-9_]{0,31}(\\.(x|y|r|g|b|a))?$"
const HEX_PATTERN := "^#([0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$"

var _done := false


func _initialize() -> void:
	var code := run(OS.get_cmdline_user_args())
	_done = true
	quit(code)


func _process(_delta: float) -> bool:
	if not _done:
		_done = true
		printerr("gen_reference: stopped on an internal error (see the lines above)")
		quit(2)
	return false


static func run(argv: PackedStringArray) -> int:
	var check := false
	var skill := ProjectSettings.globalize_path("res://").path_join(SKILL_DIR)
	var i := 0
	while i < argv.size():
		if argv[i] == "--check":
			check = true
		elif argv[i] == "--skill-dir" and i + 1 < argv.size():
			skill = argv[i + 1]
			i += 1
		elif argv[i] == "-h" or argv[i] == "--help":
			print(USAGE)
			return 0
		else:
			printerr("gen_reference: unknown argument %s\n%s" % [argv[i], USAGE])
			return 2
		i += 1
	var cat = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if not (cat is Dictionary):
		printerr("gen_reference: cannot read %s" % CATALOG)
		return 2
	var warnings := {}
	var targets := [[ProjectSettings.globalize_path(SCHEMA_OUT), JSON.stringify(_ints(schema(cat, warnings)), "  ", false) + "\n"]]
	var md := markdown(cat, warnings)
	for w in warnings:
		print("gen_reference: WARNING: ", w)
	if DirAccess.dir_exists_absolute(skill):
		targets.append([skill.path_join(MD_OUT), md])
	else:
		print("gen_reference: no skill folder at %s, so %s is skipped (it ships with the skill, from the maneki-vfx repo)" % [skill, MD_OUT])
	var stale := 0
	for t in targets:
		var path: String = t[0]
		var current := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
		if current == t[1]:
			print("up to date: ", path)
		elif check:
			print("stale: %s. Regenerate it: godot --headless --path <project> --script res://addons/maneki_vfx/tools/gen_reference.gd" % path)
			stale += 1
		else:
			DirAccess.make_dir_recursive_absolute(path.get_base_dir())
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f == null:
				printerr("gen_reference: cannot write %s" % path)
				return 2
			f.store_string(t[1])
			f.close()
			print("wrote ", path)
	return 1 if stale > 0 else 0


static func _ints(v):
	if v is float and v == floorf(v) and absf(v) < 1e15:
		return int(v)
	if v is Array:
		return v.map(func(e): return _ints(e))
	if v is Dictionary:
		var out := {}
		for k in v:
			out[k] = _ints(v[k])
		return out
	return v


static func _default_in(def: Dictionary, space: String):
	return def["default_2d"] if space == "2d" and def.has("default_2d") else def.get("default")


static func _is_fields(v) -> bool:
	if not (v is Dictionary) or v.is_empty():
		return false
	for k in v:
		if not (v[k] is Dictionary) or not v[k].has("type"):
			return false
	return true


static func _is_kinds(v) -> bool:
	if not (v is Dictionary) or v.is_empty():
		return false
	for k in v:
		if not (v[k] is Dictionary) or not (v[k].has("fields") or v[k].has("params")):
			return false
	return true


static func _kind_fields(kind: Dictionary) -> Dictionary:
	return kind.get("fields", kind.get("params", {}))


static func _section_for(t: String, cat: Dictionary) -> String:
	for key in [t, t + "s", t + "es"]:
		if cat.has(key) and not (key in ["types", "about", "about_structure", "format"]) and (cat[key] is Dictionary or cat[key] is Array):
			return key
	return ""


static func markdown(cat: Dictionary, warnings: Dictionary) -> String:
	var notes: Dictionary = cat.get("about_structure", {})
	var used_by := _used_by(cat)
	var lines := PackedStringArray()
	lines.append("Generated from addons/maneki_vfx/catalog/catalog.json (format %s) by addons/maneki_vfx/tools/gen_reference.gd. Do not edit by hand: change the catalog and run the tool." % cat.get("format", ""))
	lines.append("")
	lines.append("# maneki-vfx format reference")
	lines.append("")
	lines.append(str(cat.get("about", "")))
	var conventions := []
	for k in notes:
		if notes[k] is String and _section_for(k, cat) == "":
			conventions.append(notes[k])
	if not conventions.is_empty():
		lines.append("")
		for c in conventions:
			lines.append("- " + c)
	var toc := PackedStringArray()
	for key in cat:
		if _is_section(key, cat):
			toc.append("[%s](#%s)" % [_title(key), _anchor(_title(key))])
	lines.append("")
	lines.append("Sections: " + " · ".join(toc))
	for key in cat:
		if not _is_section(key, cat):
			continue
		var v = cat[key]
		lines.append("")
		lines.append("## " + _title(key))
		lines.append("")
		var intro := PackedStringArray()
		if notes.get(key) is String:
			intro.append(notes[key])
		elif KIND_KEY.has(key):
			intro.append("Each is written {\"%s\": \"<name>\", ...its fields}." % KIND_KEY[key])
		if key == "layers" and cat.has("layer_common"):
			intro.append("Every layer also takes the [%s](#%s)." % [_title("layer_common").to_lower(), _anchor(_title("layer_common"))])
		if used_by.has(key):
			intro.append("Used by: %s." % ", ".join(used_by[key].map(func(w): return "`%s`" % w)))
		if not intro.is_empty():
			lines.append(" ".join(intro))
			lines.append("")
		match key:
			"types":
				_types_md(cat, lines, warnings)
			"eases":
				lines.append(", ".join(v.map(func(e): return "`%s`" % e)))
			"builtin_palette":
				lines.append("| name | color |")
				lines.append("|---|---|")
				for name in v:
					lines.append("| `$%s` | `%s` |" % [name, v[name]])
			"asset_manifest":
				_manifest_md(cat, v, lines)
			"compat":
				_compat_md(v, lines)
			_:
				if _is_fields(v):
					_fields_md(v, cat, lines)
				elif _is_kinds(v):
					_kinds_md(key, v, cat, lines)
				else:
					lines.append("`" + _fmt(v) + "`")
	return "\n".join(lines) + "\n"


static func _is_section(key: String, cat: Dictionary) -> bool:
	return not (key in ["format", "about", "about_structure"]) and (cat[key] is Dictionary or cat[key] is Array)


static func _title(key: String) -> String:
	return TITLES.get(key, key.capitalize())


static func _anchor(title: String) -> String:
	var out := ""
	for c in title.to_lower().replace(" ", "-"):
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "-":
			out += c
	return out


static func _used_by(cat: Dictionary) -> Dictionary:
	var out := {}
	var owners := []
	for key in cat:
		var v = cat[key]
		if _is_fields(v):
			owners.append([key, v])
		elif _is_kinds(v):
			for name in v:
				owners.append([key + "." + name, _kind_fields(v[name])])
		elif key == "asset_manifest" and v is Dictionary:
			for part in v:
				if _is_fields(v[part]):
					owners.append([key + "." + part, v[part]])
	for o in owners:
		for f in o[1]:
			var section := _section_for(str(o[1][f].get("type", "")), cat)
			if section != "":
				if not out.has(section):
					out[section] = []
				out[section].append("%s.%s" % [o[0], f])
	return out


static func _types_md(cat: Dictionary, lines: PackedStringArray, warnings: Dictionary) -> void:
	lines.append("| type | what to write |")
	lines.append("|---|---|")
	for t in cat["types"]:
		lines.append("| `%s` | %s |" % [t, _cell(cat["types"][t])])
	var used := {}
	_collect_types(cat, used)
	for t in used:
		if not cat["types"].has(t) and _section_for(t, cat) == "":
			warnings["the catalog uses the type \"%s\" but does not describe it in \"types\"" % t] = true


static func _collect_types(x, used: Dictionary) -> void:
	if x is Dictionary:
		if x.get("type") is String and (x.has("doc") or x.has("default") or x.has("required") or x.has("min") or x.has("options") or x.size() == 1):
			used[x["type"]] = true
		for k in x:
			if k != "types":
				_collect_types(x[k], used)


static func _type_md(def: Dictionary, cat: Dictionary) -> String:
	var t: String = def["type"]
	if t == "enum":
		return "enum: " + ", ".join(def.get("options", []).map(func(o): return "`%s`" % o))
	var section := _section_for(t, cat)
	if section != "":
		return "%s (see [%s](#%s))" % [t, _title(section), _anchor(_title(section))]
	return t


static func _range_md(def: Dictionary) -> String:
	if def.has("min") and def.has("max"):
		return "%s..%s" % [_fmt(def["min"]), _fmt(def["max"])]
	if def.has("min"):
		return ">= " + _fmt(def["min"])
	if def.has("max"):
		return "<= " + _fmt(def["max"])
	return ""


static func _default_md(def: Dictionary) -> String:
	if def.get("required", false):
		return "**required**"
	if not def.has("default"):
		return ""
	if def.has("default_2d"):
		return "`%s` (2D: `%s`)" % [_fmt(def["default"]), _fmt(def["default_2d"])]
	return "`%s`" % _fmt(def["default"])


static func _fields_md(defs: Dictionary, cat: Dictionary, lines: PackedStringArray, label: String = "field") -> void:
	lines.append("| %s | type | default | range | notes |" % label)
	lines.append("|---|---|---|---|---|")
	for name in defs:
		var def: Dictionary = defs[name]
		var notes := str(def.get("doc", ""))
		if def.has("space"):
			notes = ("%s only. %s" % [str(def["space"]).to_upper(), notes]).strip_edges()
		lines.append("| `%s` | %s | %s | %s | %s |" % [name, _cell(_type_md(def, cat)), _cell(_default_md(def)), _cell(_range_md(def)), _cell(notes)])


static func _kinds_md(key: String, kinds: Dictionary, cat: Dictionary, lines: PackedStringArray) -> void:
	var outputs: Dictionary = cat.get("about_structure", {}).get("node_outputs", {})
	var first := true
	for name in kinds:
		var kind: Dictionary = kinds[name]
		if not first:
			lines.append("")
		first = false
		lines.append("### " + name)
		lines.append("")
		var head := str(kind.get("summary", ""))
		if kind.has("space"):
			head = "%s only. %s" % [str(kind["space"]).to_upper(), head]
		if kind.has("out"):
			var out: String = kind["out"]
			head += " Output: %s." % outputs.get(name, outputs.get(out, "`%s`" % out))
		if head.strip_edges() != "":
			lines.append(head.strip_edges())
			lines.append("")
		var fields := _kind_fields(kind)
		if fields.is_empty():
			lines.append("No fields of its own.")
		else:
			_fields_md(fields, cat, lines, "param" if kind.has("params") else "field")


static func _manifest_md(cat: Dictionary, m: Dictionary, lines: PackedStringArray) -> void:
	if m.get("about", "") != "":
		lines.append(str(m["about"]))
	for part in m:
		if not _is_fields(m[part]):
			continue
		lines.append("")
		lines.append("### " + part)
		lines.append("")
		_fields_md(m[part], cat, lines)


static func _compat_md(c: Dictionary, lines: PackedStringArray) -> void:
	if c.get("about", "") != "":
		lines.append(str(c["about"]))
		lines.append("")
	var formats := []
	for f in c.get("formats", []):
		formats.append("`%s` (since %s)" % [f.get("format", ""), f.get("since", "?")])
	lines.append("Formats this addon reads, oldest first: %s." % ", ".join(formats))
	var renames: Array = c.get("renames", [])
	lines.append("")
	if renames.is_empty():
		lines.append("Renamed or removed: none.")
	else:
		lines.append("| old name | in | now | since | the old name |")
		lines.append("|---|---|---|---|---|")
		for r in renames:
			var at := str(r.get("in", ""))
			if r.has("field"):
				at += "." + str(r["field"])
			var now := "`%s`" % r["new"] if r.get("new") is String else "removed: %s" % str(r.get("note", ""))
			var until: String = str(r["error_from"]) if r.get("error_from") is String else ""
			var works := "is an error" if until == str(r.get("since", "")) else "works, with a warning, until %s" % (until if until != "" else "the next minor release")
			lines.append("| `%s` | %s | %s | %s | %s |" % [r.get("old", ""), at, _cell(now), r.get("since", "?"), works])
	var defaults: Array = c.get("defaults", [])
	if not defaults.is_empty():
		lines.append("")
		lines.append("Defaults that changed (scripts/migrate.sh --from <your old release> writes the old value into your files):")
		lines.append("")
		lines.append("| field | was | since |")
		lines.append("|---|---|---|")
		for d in defaults:
			lines.append("| %s.%s | `%s` | %s |" % [d.get("in", ""), d.get("field", ""), _fmt(d.get("was")), d.get("since", "?")])


static func _cell(s) -> String:
	return str(s).replace("|", "\\|").replace("\n", " ")


static func _fmt(v) -> String:
	if v is float:
		return str(int(v)) if v == floorf(v) and absf(v) < 1e15 else str(v)
	if v is String:
		return JSON.stringify(v)
	if v is Array:
		return "[" + ", ".join(v.map(func(e): return _fmt(e))) + "]"
	if v is Dictionary:
		var parts := PackedStringArray()
		for k in v:
			parts.append("%s: %s" % [JSON.stringify(str(k)), _fmt(v[k])])
		return "{" + ", ".join(parts) + "}"
	return str(v)


static func schema(cat: Dictionary, warnings: Dictionary) -> Dictionary:
	var c3 := {"cat": cat, "warnings": warnings, "space": "3d"}
	var required := []
	for k in cat["effect"]:
		if cat["effect"][k].get("required", false):
			required.append(k)
	var root := {
		"$schema": "https://json-schema.org/draft/2020-12/schema",
		"title": "maneki-vfx effect spec (%s)" % cat.get("format", ""),
		"description": "Generated from addons/maneki_vfx/catalog/catalog.json by addons/maneki_vfx/tools/gen_reference.gd; do not edit. For editors: it checks structure, required fields, options, numeric ranges and the defaults of each space (a 2D and a 3D branch, picked by \"space\"). It does not check cross-references (node ids, asset names, palette names) or timing. tools/validate.gd checks all of that and is the reference.",
		"type": "object",
		"required": required,
		"properties": {"space": _field(cat["effect"]["space"], c3)},
		"if": {"properties": {"space": {"const": "2d"}}, "required": ["space"]},
		"then": {"$ref": "#/$defs/effect_2d"},
		"else": {"$ref": "#/$defs/effect_3d"},
	}
	var defs := _shared_defs(c3)
	for space in ["2d", "3d"]:
		var ctx := {"cat": cat, "warnings": warnings, "space": space}
		var eff := _object(cat["effect"], ctx)
		eff["properties"]["$schema"] = {"type": "string", "description": "Path or URL of this schema, for editors."}
		eff["properties"]["format"]["const"] = cat.get("format", "")
		defs["effect_" + space] = eff
		defs["preview_" + space] = _object(cat["preview"], ctx)
		defs["material_" + space] = _material(ctx)
		defs["position_" + space] = _value_schema({"anyOf": [{"const": 0}, _vec({"type": "number"}, [2 if space == "2d" else 3])]})
		defs["scale_" + space] = _value_schema({"anyOf": [{"type": "number"}, _vec({"type": "number"}, [2 if space == "2d" else 3])]})
		defs["rotation_" + space] = {"$ref": "#/$defs/value"} if space == "2d" else _value_schema({"anyOf": [{"const": 0}, _vec({"type": "number"}, [3])]})
	root["$defs"] = defs
	return root


static func _shared_defs(ctx: Dictionary) -> Dictionary:
	var cat: Dictionary = ctx.cat
	var num := {"type": "number"}
	var t01 := {"type": "number", "minimum": 0, "maximum": 1}
	return {
		"ease": {"enum": cat.get("eases", [])},
		"value": _value_schema(num),
		"value2": _value_schema({"anyOf": [num, _vec(num, [2])]}),
		"value3": _value_schema({"anyOf": [num, _vec(num, [3])]}),
		"input": {"anyOf": [{"type": "string", "pattern": INPUT_PATTERN}, {"$ref": "#/$defs/value"}]},
		"color_literal": {"anyOf": [
			{"type": "string", "pattern": HEX_PATTERN, "description": "Hex, sRGB."},
			{"type": "array", "items": num, "minItems": 3, "maxItems": 4, "description": "Linear [r, g, b] or [r, g, b, a]; may exceed 1."},
		]},
		"color": {"anyOf": [
			{"$ref": "#/$defs/color_literal"},
			{"type": "string", "pattern": "^\\$[A-Za-z0-9_]+$", "description": "A palette name."},
		]},
		"color_value": {"anyOf": [{"$ref": "#/$defs/color"}, _curve({"$ref": "#/$defs/color"})]},
		"gradient": {"type": "array", "minItems": 1, "items": _pair(t01, {"$ref": "#/$defs/color"})},
		"curve01": {"type": "array", "minItems": 1, "items": _pair(t01, num)},
		"glow": _object(cat["glow"], ctx),
		"grade": _object(cat["grade"], ctx),
		"asset_entry": _object(cat["asset_manifest"]["asset"], ctx),
		"span": _object(cat.get("span", {}), ctx),
	}


static func _pair(a: Dictionary, b: Dictionary) -> Dictionary:
	return {"type": "array", "prefixItems": [a, b], "minItems": 2, "maxItems": 2}


static func _curve(item: Dictionary) -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"curve": {"type": "array", "minItems": 1, "items": {
				"type": "array", "minItems": 2, "maxItems": 3,
				"prefixItems": [{"type": "number", "minimum": 0, "maximum": 1}, item, {"$ref": "#/$defs/ease"}],
			}},
			"ease": {"$ref": "#/$defs/ease"},
		},
		"required": ["curve"],
		"additionalProperties": false,
	}


static func _value_schema(item: Dictionary) -> Dictionary:
	return {"anyOf": [item, _curve(item)]}


static func _num(def: Dictionary, integer: bool = false) -> Dictionary:
	var s := {"type": "integer" if integer else "number"}
	if def.has("min"):
		s["minimum"] = def["min"]
	if def.has("max"):
		s["maximum"] = def["max"]
	return s


static func _vec(item: Dictionary, sizes: Array) -> Dictionary:
	return {"type": "array", "items": item, "minItems": sizes.min(), "maxItems": sizes.max()}


static func _field(def: Dictionary, ctx: Dictionary) -> Dictionary:
	var s := _type_schema(def, ctx)
	var doc := str(def.get("doc", ""))
	if def.has("space"):
		doc = ("%s only. %s" % [str(def["space"]).to_upper(), doc]).strip_edges()
	if def.has("default_2d"):
		doc = ("%s Default: %s in 2D, %s in 3D." % [doc, _fmt(def["default_2d"]), _fmt(def["default"])]).strip_edges()
	if doc != "":
		s["description"] = doc
	if def.has("default"):
		s["default"] = _default_in(def, ctx.space)
	return s


static func _object(defs: Dictionary, ctx: Dictionary, extra: Dictionary = {}) -> Dictionary:
	var props := extra.duplicate()
	var required := []
	for k in extra:
		required.append(k)
	for name in defs:
		var def: Dictionary = defs[name]
		if props.has(name) or (def.has("space") and def["space"] != ctx.space):
			continue
		props[name] = _field(def, ctx)
		if def.get("required", false):
			required.append(name)
	props["comment"] = {"description": "Ignored: a note for people."}
	var out := {"type": "object", "properties": props}
	if not required.is_empty():
		out["required"] = required
	out["patternProperties"] = {"^_": true}
	out["additionalProperties"] = false
	return out


static func _kinds(kinds: Dictionary, key: String, extra_common: Dictionary, ctx: Dictionary) -> Array:
	var out := []
	for name in kinds:
		var kind: Dictionary = kinds[name]
		if kind.has("space") and kind["space"] != ctx.space:
			continue
		var defs: Dictionary = extra_common.duplicate()
		defs.merge(_kind_fields(kind))
		var o := _object(defs, ctx, {key: {"const": name}})
		if kind.has("summary"):
			o = {"title": name, "description": kind["summary"]}.merged(o)
		out.append(o)
	return out


static func _material(ctx: Dictionary) -> Dictionary:
	var cat: Dictionary = ctx.cat
	var ops: Array = cat["nodes"].keys()
	var id := {"type": "string", "pattern": ID_PATTERN, "not": {"enum": ["uv", "life", "time"]}, "description": str(cat.get("about_structure", {}).get("nodes", ""))}
	var nodes := _kinds(cat["nodes"], "op", {}, ctx)
	for n in nodes:
		n["properties"]["id"] = id
	nodes.append({
		"title": "a project node",
		"description": "A node from the project's asset manifest (assets.json \"nodes\"); its params are not checked here.",
		"type": "object",
		"properties": {"op": {"type": "string", "not": {"enum": ops}}, "id": id},
		"required": ["op"],
	})
	var defs: Dictionary = cat["material"]
	var m := _object(defs, ctx)
	m["properties"]["nodes"] = {"type": "array", "items": {"oneOf": nodes}, "description": str(defs.get("nodes", {}).get("doc", ""))}
	return m


static func _type_schema(def: Dictionary, ctx: Dictionary) -> Dictionary:
	var cat: Dictionary = ctx.cat
	var t: String = def["type"]
	var space: String = ctx.space
	match t:
		"number":
			return _num(def)
		"int":
			return _num(def, true)
		"bool":
			return {"type": "boolean"}
		"string", "asset":
			return {"type": "string"}
		"uv":
			return {"type": "string", "pattern": ID_PATTERN}
		"any":
			return {}
		"enum":
			return {"enum": def.get("options", [])}
		"ease":
			return {"$ref": "#/$defs/ease"}
		"value", "value2", "value3":
			if def.has("min") or def.has("max"):
				var n := _num(def)
				return _value_schema(n if t == "value" else {"anyOf": [n, _vec(n, [2 if t == "value2" else 3])]})
			return {"$ref": "#/$defs/" + t}
		"position", "scale", "rotation":
			return {"$ref": "#/$defs/%s_%s" % [t, space]}
		"vec2":
			return {"anyOf": [_num(def), _vec(_num(def), [2])]}
		"vec3":
			return _vec(_num(def), [2, 3])
		"gravity":
			return {"anyOf": [{"type": "number"}, _vec({"type": "number"}, [2, 3])]}
		"range":
			return {"anyOf": [_num(def), _vec(_num(def), [2])]}
		"color":
			return {"$ref": "#/$defs/color"}
		"color_value":
			return {"$ref": "#/$defs/color_value"}
		"gradient":
			return {"$ref": "#/$defs/gradient"}
		"gradient_or_color":
			return {"anyOf": [{"$ref": "#/$defs/gradient"}, {"$ref": "#/$defs/color"}]}
		"curve01":
			return {"$ref": "#/$defs/curve01"}
		"input":
			if def.has("min") or def.has("max"):
				return {"anyOf": [{"type": "string", "pattern": INPUT_PATTERN}, _value_schema(_num(def))]}
			return {"$ref": "#/$defs/input"}
		"color_input":
			return {"anyOf": [{"type": "string", "pattern": INPUT_PATTERN}, {"$ref": "#/$defs/color_value"}, {"$ref": "#/$defs/value"}]}
		"palette":
			return {"type": "object", "additionalProperties": {"$ref": "#/$defs/color_literal"}}
		"assets":
			return {"type": "object", "additionalProperties": {"anyOf": [{"type": "string"}, {"$ref": "#/$defs/asset_entry"}]}}
		"glow", "grade", "span":
			return {"$ref": "#/$defs/" + t}
		"preview", "material":
			return {"$ref": "#/$defs/%s_%s" % [t, space]}
		"glow_scale":
			var g := {}
			for k in cat["glow"]:
				g[k] = {"type": "number", "minimum": 0}
			return {"type": "object", "properties": g, "additionalProperties": false}
		"events":
			return {"type": "array", "items": {"oneOf": _kinds(cat["events"], "type", {}, ctx)}}
		"layers":
			var common: Dictionary = cat["layer_common"].duplicate()
			common.erase("type")
			return {"type": "array", "minItems": 1, "items": {"oneOf": _kinds(cat["layers"], "type", common, ctx)}}
		"mesh":
			var kinds: Dictionary = cat["meshes"].duplicate()
			if kinds.has("cylinder"):
				kinds["cone"] = {"summary": kinds["cylinder"].get("summary", ""), "space": kinds["cylinder"].get("space", ""), "fields": kinds["cylinder"]["fields"]}
				if kinds["cone"]["space"] == "":
					kinds["cone"].erase("space")
			return {"anyOf": [
				{"type": "string", "description": str(cat.get("about_structure", {}).get("meshes", ""))},
				{"oneOf": _kinds(kinds, "shape", {}, ctx)},
			]}
		"path":
			return {"oneOf": _kinds(cat["paths"], "type", {}, ctx)}
		"path_points":
			return {"type": "array", "minItems": 2, "items": _pair({"type": "number", "minimum": 0, "maximum": 1}, _vec({"type": "number"}, [2 if space == "2d" else 3]))}
		"nodes":
			return {"type": "array"}
		"anchor", "point":
			return {"type": "string"}
		"points":
			return {"type": "object", "additionalProperties": _vec({"type": "number"}, [2 if space == "2d" else 3])}
		"position_or_anchor":
			return {"anyOf": [{"$ref": "#/$defs/position_%s" % space}, {"type": "string"}]}
		"anchors":
			return {"type": "object", "additionalProperties": {"anyOf": [{"type": "string"}, {"type": "array", "items": {"type": "string"}, "minItems": 2, "maxItems": 2}]}}
		"motion":
			return _object(cat["motion"], ctx)
	if cat.has(t) and _is_fields(cat[t]):
		return _object(cat[t], ctx)
	ctx.warnings["the schema does not know the catalog type \"%s\"; it accepts any value there" % t] = true
	return {}
