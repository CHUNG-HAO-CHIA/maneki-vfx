extends SceneTree

const Spec := preload("res://addons/maneki_vfx/runtime/spec.gd")
const Style := preload("res://addons/maneki_vfx/runtime/style.gd")
const Compat := preload("res://addons/maneki_vfx/runtime/compat.gd")
const Vfx := preload("res://addons/maneki_vfx/maneki_vfx.gd")
const Corpus := preload("res://tests/lib/corpus.gd")

const EFFECT_DIRS := ["res://addons/maneki_vfx/examples", "res://tests/fixtures"]
const STYLE_DIR := "res://addons/maneki_vfx/styles"
const MANIFEST_DIR := "res://tests/fixtures"
const PROBE := "files/addons/maneki_vfx/examples/slash_3d.vfx.json"
const STYLE_PROBES := ["files/tests/fixtures/style_probe_3d.vfx.json", "files/tests/fixtures/style_probe_2d.vfx.json"]
const USAGE := """usage: godot --headless --path <repo> --script res://tools/compat_corpus.gd -- <version>

Freezes the compatibility corpus of a release in tests/compat/<version>/: a copy of every shipped example,
test fixture, built-in style and assets.json (with the files they reference, at their own paths under files/),
plus generated files that use each catalog entry nothing else uses, so every layer type, node, role, pass, field
and option of the release appears at least once. It also writes catalog.json (the catalog as released),
corpus.json (every file, its kind and its SHA-256) and look.json (what a set of them builds, as numbers).
It replaces the folder, so it refuses a version whose tag v<version> exists: a released corpus never changes.
Exit: 0 written; 1 an entry could not be covered or a file does not validate (the lines above say which); 2
could not run."""

var _started := false
var _done := false


func _process(_delta: float) -> bool:
	if _started:
		if not _done:
			_done = true
			printerr("compat_corpus: stopped on an internal error (see the lines above)")
			quit(2)
		return false
	_started = true
	var code := run(OS.get_cmdline_user_args())
	_done = true
	quit(code)
	return false


static func run(argv: PackedStringArray) -> int:
	if argv.size() != 1 or argv[0].begins_with("-"):
		print(USAGE)
		return 0 if argv.size() == 1 and argv[0] in ["-h", "--help"] else 2
	var version := argv[0].trim_prefix("v")
	if Compat.parse_version(version) == [0, 0, 0] or version.count(".") != 2:
		printerr("compat_corpus: %s is not a version such as 0.2.0" % argv[0])
		return 2
	if _tag_exists(version):
		printerr("compat_corpus: v%s is tagged, so its corpus is frozen; it is never written again" % version)
		return 2
	var out_dir := ProjectSettings.globalize_path(Corpus.folder(version))
	_remove_tree(out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var cat := Spec.catalog()
	var state := {"out": out_dir, "files": [], "copied": {}, "failed": 0}
	for path in _find(EFFECT_DIRS, ".vfx.json"):
		_add_source(state, path, "effect")
	for path in _find([STYLE_DIR], ".json", false):
		_add_source(state, path, "style")
	for path in _find([MANIFEST_DIR], "assets.json"):
		_add_source(state, path, "manifest")
	if state.failed > 0:
		return 1
	var copies: int = state.files.size()
	var want := Corpus.entries(cat)
	var have := Corpus.coverage(_abs_files(state), cat)
	var missing := []
	for e in want:
		if not have.has(e):
			missing.append(e)
	missing.sort()
	var made := _cover(state, missing, want, have, cat)
	var still := []
	for e in missing:
		if not have.has(e):
			still.append(e)
	for e in still:
		print("compat_corpus: ERROR: nothing in the corpus uses %s, and no generated file could. Add an example or a tests/fixtures spec that uses it, then run this again." % e)
	if not still.is_empty():
		return 1
	var look := _look(state, version)
	if look.has("error"):
		printerr("compat_corpus: %s" % look.error)
		return 1
	var catalog_text := FileAccess.get_file_as_string(Spec.CATALOG_PATH)
	_write(out_dir.path_join("catalog.json"), catalog_text)
	_write(out_dir.path_join("look.json"), look_text(look))
	var index := {
		"version": version, "format": Compat.current_format(cat),
		"about": "The compatibility corpus of maneki-vfx %s. Never edit these files: every later release must load, validate and build all of them, directly or through migrate.sh. tools/compat_corpus.gd wrote them." % version,
		"files": [],
	}
	var listed := {}
	for f in state.files:
		listed[f.path] = true
	for rel in state.copied:
		if not listed.has(rel):
			state.files.append({"path": rel, "kind": "data"})
	state.files.sort_custom(func(a, b): return a.path < b.path)
	for f in state.files:
		var entry := {"path": f.path, "kind": f.kind, "sha256": FileAccess.get_sha256(out_dir.path_join(f.path))}
		if f.has("with"):
			entry["with"] = f["with"]
		if f.has("made"):
			entry["made"] = f["made"]
		index.files.append(entry)
	_write(out_dir.path_join("corpus.json"), JSON.stringify(index, "  ", false) + "\n")
	print("compat_corpus: wrote %s: %d files (%d specs, styles and manifests copied, %d generated to cover %d entries, %d data files they use), %d catalog entries covered, %d effects in the look set" % [
		Corpus.folder(version), state.files.size(), copies, made, missing.size(), state.files.size() - copies - made, want.size(), look.effects.size(),
	])
	return 0


static func look_text(look: Dictionary) -> String:
	var lines := PackedStringArray()
	lines.append("{\"version\": %s, \"times\": %s, \"style_times\": %s," % [JSON.stringify(look.version), JSON.stringify(look.times), JSON.stringify(look.style_times)])
	lines.append("\"durations\": %s," % JSON.stringify(look.durations, "", false))
	for part in ["effects", "styles"]:
		lines.append("\"%s\": {" % part)
		var keys: Array = look[part].keys()
		for i in keys.size():
			lines.append("%s: %s%s" % [JSON.stringify(keys[i]), JSON.stringify(look[part][keys[i]], "", false), "," if i < keys.size() - 1 else ""])
		lines.append("}," if part == "effects" else "}")
	lines.append("}")
	return "\n".join(lines) + "\n"


static func look_keys(spec: Dictionary) -> Array:
	var space := str(spec.get("space", "3d"))
	var keys := []
	for l in spec.get("layers", []):
		keys.append("%s %s" % [space, l["type"]])
		if l["type"] == "screen_flash":
			keys.append("%s screen_flash %s" % [space, l.get("mode", "flash")])
		if l["type"] == "trail" and l.get("path") is Dictionary:
			keys.append("%s trail %s" % [space, l["path"].get("type", "arc")])
		for f in ["span", "follow", "parent"]:
			if l.has(f):
				keys.append("%s %s" % [space, f])
		var mat = l.get("material")
		for f in ["backing", "keep_hue"]:
			if (l.get(f, 0) not in [0, 0.0, false]) or (mat is Dictionary and mat.get(f, 0) not in [0, 0.0, false]):
				keys.append("%s %s" % [space, f])
		if l.get("leave_behind", false):
			keys.append("%s leave_behind" % space)
	for ev in spec.get("events", []):
		keys.append("event %s" % ev["type"])
	for f in ["sustain", "points", "motion", "loop", "style"]:
		if spec.get(f) not in [null, false, "", {}]:
			keys.append("%s %s" % [space, f])
	return keys


static func _tag_exists(version: String) -> bool:
	var out := []
	var root := ProjectSettings.globalize_path("res://")
	var code := OS.execute("git", ["-C", root, "rev-parse", "-q", "--verify", "refs/tags/v" + version], out, true)
	return code == 0


static func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(sub))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


static func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


static func _find(dirs: Array, suffix: String, recursive: bool = true) -> Array:
	var out := []
	for d in dirs:
		_walk(d, suffix, recursive, out)
	out.sort()
	return out


static func _walk(dir: String, suffix: String, recursive: bool, out: Array) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(suffix):
			out.append(dir.path_join(f))
	if recursive:
		for sub in DirAccess.get_directories_at(dir):
			_walk(dir.path_join(sub), suffix, true, out)


static func _rel(res_path: String) -> String:
	return "files/" + res_path.trim_prefix("res://")


static func _abs_files(state: Dictionary) -> Array:
	return state.files.map(func(f): return {"path": state.out.path_join(f.path), "kind": f.kind})


static func _copy(state: Dictionary, res_path: String) -> bool:
	var rel := _rel(res_path)
	if state.copied.has(rel):
		return true
	if not FileAccess.file_exists(res_path):
		return false
	var dest: String = state.out.path_join(rel)
	DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
	if DirAccess.copy_absolute(ProjectSettings.globalize_path(res_path), dest) != OK:
		return false
	state.copied[rel] = true
	return true


static func _local(ref: String, base: String) -> String:
	if ref == "" or ref.begins_with("res://") or ref.begins_with("user://") or ref.is_absolute_path():
		return ""
	var p := base.path_join(ref).simplify_path()
	return p if p.begins_with("res://") else ""


static func _add_source(state: Dictionary, path: String, kind: String) -> void:
	var raw = Corpus.read_json(path)
	var dir := path.get_base_dir()
	var errors := []
	match kind:
		"effect":
			var r := Spec.load_file(path)
			errors = r.errors
			if r.ok and r.spec.get("style") is String and r.spec["style"] != "":
				var st := Style.load_style(r.spec["style"], dir)
				errors = errors + st.errors
		"style":
			errors = Style.check(raw, path).errors if raw is Dictionary else ["not a JSON object"]
	if not errors.is_empty():
		print("compat_corpus: ERROR: %s does not validate, so it cannot go into the corpus: %s" % [path, errors[0]])
		state.failed += 1
		return
	_copy(state, path)
	var entry := {"path": _rel(path), "kind": kind}
	if not (raw is Dictionary):
		state.files.append(entry)
		return
	match kind:
		"effect":
			var assets = raw.get("assets", {})
			if assets is Dictionary:
				for name in assets:
					var a = assets[name]
					var ref: String = a if a is String else str(a.get("path", "")) if a is Dictionary else ""
					var local := _local(ref, dir)
					if local != "" and _copy(state, local) and local.ends_with(".motion.json"):
						var m = Corpus.read_json(local)
						if m is Dictionary:
							_copy(state, _local(str(m.get("model", "")), local.get_base_dir()))
			if raw.get("style") is String and raw["style"].ends_with(".json"):
				var sp := _local(raw["style"], dir)
				if sp != "" and _copy(state, sp) and not state.files.any(func(f): return f.path == _rel(sp)):
					state.files.append({"path": _rel(sp), "kind": "style"})
		"style":
			var kit = raw.get("kit", {})
			if kit is Dictionary:
				for name in kit:
					var v = kit[name]
					if name == "folder" and v is String:
						var folder := _local(v, dir)
						if folder != "" and DirAccess.dir_exists_absolute(folder):
							for f in DirAccess.get_files_at(folder):
								if not f.ends_with(".import"):
									_copy(state, folder.path_join(f))
					else:
						var ref: String = v if v is String else str(v.get("path", "")) if v is Dictionary else ""
						var local := _local(ref, dir)
						if local != "":
							_copy(state, local)
		"manifest":
			for name in raw.get("assets", {}):
				var a = raw["assets"][name]
				var ref: String = a if a is String else str(a.get("path", "")) if a is Dictionary else ""
				var local := _local(ref, dir)
				if local != "":
					_copy(state, local)
			for name in raw.get("nodes", {}):
				var n = raw["nodes"][name]
				if n is Dictionary:
					var local := _local(str(n.get("include", "")), dir)
					if local != "":
						_copy(state, local)
			for f in DirAccess.get_files_at(dir):
				if f.ends_with(".vfx.json"):
					entry["with"] = _rel(dir.path_join(f))
					break
	state.files.append(entry)


static func _candidates(def: Dictionary, space: String, seen: Dictionary) -> Array:
	var out := []
	var t: String = str(def.get("type", ""))
	if def.has("default_2d") and space == "2d":
		out.append(def["default_2d"])
	if def.has("default"):
		out.append(def["default"])
	for v in seen.get(t, []):
		out.append(v)
	var lo = def.get("min", 0.0)
	var hi = def.get("max", 1.0)
	var n := 2 if space == "2d" else 3
	match t:
		"number", "value":
			out.append_array([lo, hi, (float(lo) + float(hi)) / 2.0, 1.0, 0.5])
		"int":
			out.append_array([int(lo) if int(lo) >= 1 else 1, 2, int(hi)])
		"bool":
			out.append_array([true, false])
		"string":
			out.append("corpus")
		"enum":
			out.append_array(def.get("options", []))
		"enum_list":
			for o in def.get("options", []):
				out.append([o])
		"value2", "vec2":
			out.append([1.0, 1.0])
		"value3", "vec3":
			out.append([0.0, 1.0, 0.0])
		"range":
			out.append([0.5, 1.0])
		"color", "color_value", "gradient_or_color", "color_input":
			out.append_array(["#ffffff", "$core"])
		"gradient":
			out.append([[0, "#000000"], [1, "#ffffff"]])
		"curve01":
			out.append([[0, 1], [1, 0]])
		"input":
			out.append("life")
		"uv":
			out.append("uv")
		"position", "position_or_anchor":
			out.append([0.0, 0.0] if n == 2 else [0.0, 0.0, 0.0])
		"rotation":
			out.append(0.0 if n == 2 else [0.0, 0.0, 0.0])
		"scale", "gravity":
			out.append(1.0)
		"ease":
			out.append("out")
		"mesh":
			out.append("quad")
		"path":
			out.append({"type": "arc"})
		"path_points":
			out.append([[0, [0, 0]], [1, [1, 1]]] if n == 2 else [[0, [0, 0, 0]], [1, [1, 1, 1]]])
		"palette":
			out.append({"core": "#ffffff"})
		"glow_scale":
			out.append({"intensity": 1.0})
		"material", "glow", "preview", "grade", "direction", "style_rules", "roles", "role_rule", "kit":
			out.append({})
		"passes", "events", "nodes":
			out.append([])
		"asset":
			out.append_array(["kit:spark", "kit:noise"])
		"kit_texture":
			out.append("kit/ink/spark.png")
		"any":
			out.append_array([["corpus"], 1.0])
	return out


static func _required(defs: Dictionary, skip: Array, space: String, seen: Dictionary) -> Dictionary:
	var out := {}
	for k in defs:
		if k in skip or not defs[k].get("required", false):
			continue
		var c := _candidates(defs[k], space, seen)
		if not c.is_empty():
			out[k] = c[0]
	return out


static func _variants(base: Dictionary, defs: Dictionary, skip: Array, space: String, seen: Dictionary) -> Array:
	var first := base.duplicate(true)
	first.merge(_required(defs, skip, space, seen))
	var out := [first]
	for k in defs:
		if k in skip or not defs[k].get("required", false):
			continue
		for c in _candidates(defs[k], space, seen).slice(1, 8):
			var v := first.duplicate(true)
			v[k] = c
			out.append(v)
	return out


static func _at_path(data, path: Array):
	var node = data
	for p in path:
		if node is Dictionary and node.has(p):
			node = node[p]
		elif node is Array and p is int and p < node.size():
			node = node[p]
		else:
			return null
	return node


static func _valid(kind: String, data: Dictionary, abs_path: String, with_abs: String) -> bool:
	match kind:
		"effect":
			var r := Spec.check(data, abs_path)
			if not r.ok:
				return false
			var ref = r.spec.get("style", "")
			return ref == "" or Style.load_style(str(ref), abs_path.get_base_dir()).ok
		"style":
			return Style.check(data, abs_path).ok
		"manifest":
			var tmp := abs_path.get_base_dir().path_join(".corpus_probe.json")
			_write(tmp, JSON.stringify(data))
			var raw = Corpus.read_json(with_abs)
			var ok: bool = raw is Dictionary and Spec.check(raw, with_abs, {"manifest": tmp}).ok
			DirAccess.remove_absolute(tmp)
			return ok
	return false


static func _mods(entry: String, info: Dictionary, cat: Dictionary, space: String, seen: Dictionary) -> Array:
	if info.has("ease"):
		return [{"group": "paths.arc", "field": "ease", "values": [info.ease]}, {"group": "paths.points", "field": "ease", "values": [info.ease]}]
	if info.has("option") or info.has("field"):
		var def: Dictionary = Compat._group_defs(info.group, cat)[info.field]
		var values := _candidates(def, space, seen)
		if info.has("option"):
			values = [[info.option] if def.get("type") == "enum_list" else info.option]
		var mods := [{"group": info.group, "field": info.field, "values": values}]
		if info.group.begins_with("asset_manifest."):
			mods.append({"group": info.group, "field": info.field, "values": values, "clone": true})
		return mods
	var sect: String = info.kind
	var name: String = info.name
	var kdef: Dictionary = cat[sect][name]
	var own := Compat._group_defs("%s.%s" % [sect, name], cat)
	match sect:
		"layers":
			return _appends("effect", "layers", _variants({"type": name}, own, [], str(kdef.get("space", space)), seen), kdef.get("space", ""))
		"nodes":
			return _appends("material", "nodes", _variants({"op": name, "id": "cover_" + name}, own, [], space, seen), kdef.get("space", ""))
		"events":
			return _appends("effect", "events", _variants({"type": name, "at": 0.0}, own, ["at"], space, seen))
		"passes":
			return _appends("style", "passes", _variants({"pass": name}, own, [], space, seen))
		"meshes":
			var meshes := _variants({"shape": name}, own, [], space, seen)
			var shells := meshes.map(func(m): return {"type": "mesh_shell", "mesh": m, "material": {}})
			return [{"group": "layers.mesh_shell", "field": "mesh", "values": meshes}] + _appends("effect", "layers", shells)
		"paths":
			return [{"group": "layers.trail", "field": "path", "values": _variants({"type": name}, own, [], space, seen)}]
	return []


static func _appends(group: String, field: String, elements: Array, space: String = "") -> Array:
	return elements.map(func(el): return {"group": group, "field": field, "append": el, "space": space})


static func _cover(state: Dictionary, missing: Array, want: Dictionary, have: Dictionary, cat: Dictionary) -> int:
	var sources := []
	for f in state.files:
		var raw = Corpus.read_json(state.out.path_join(f.path))
		if raw is Dictionary and f.kind != "motion":
			var c := Compat.coverage(raw, f.kind, cat)
			var size := FileAccess.get_file_as_string(state.out.path_join(f.path)).length()
			sources.append({"file": f, "raw": raw, "hosts": c.hosts, "seen": c.seen, "copies": [], "size": size})
	sources.sort_custom(func(a, b): return a.size < b.size or (a.size == b.size and a.file.path < b.file.path))
	var made := 0
	for e in missing:
		if have.has(e):
			continue
		var info: Dictionary = want[e]
		var done := false
		for s in sources:
			if done:
				break
			var space := str(s.raw.get("space", "3d"))
			for mod in _mods(e, info, cat, space, s.seen):
				if done:
					break
				if mod.get("space", "") != "" and mod.space != space:
					continue
				for path in s.hosts.get(mod.group, []).slice(0, 12):
					if done:
						break
					for value in mod.get("values", [null]):
						if _try(state, s, path, mod, value, cat, have):
							done = true
							break
		if done:
			continue
	for s in sources:
		for c in s.copies:
			made += 1
			var stem: String = s.file.path.get_file()
			var ext := ".vfx.json" if stem.ends_with(".vfx.json") else ".json"
			var name := "%s.cover-%d%s" % [stem.trim_suffix(ext), c.n, ext]
			var rel: String = s.file.path.get_base_dir().path_join(name)
			_write(state.out.path_join(rel), JSON.stringify(c.data, "  ", false) + "\n")
			var entry := {"path": rel, "kind": s.file.kind, "made": "cover"}
			if s.file.has("with"):
				entry["with"] = s.file["with"]
			state.files.append(entry)
	return made


static func _try(state: Dictionary, s: Dictionary, path: Array, mod: Dictionary, value, cat: Dictionary, have: Dictionary) -> bool:
	var abs_path: String = state.out.path_join(s.file.path)
	var with_abs: String = state.out.path_join(s.file.get("with", ""))
	var targets: Array = s.copies.duplicate()
	targets.append(null)
	for c in targets:
		var data: Dictionary = (c.data if c != null else s.raw).duplicate(true)
		var key := "%s|%s" % [JSON.stringify(path), mod.field]
		if c != null and c.touched.has(key) and not mod.has("append"):
			continue
		var host = _at_path(data, path)
		if not (host is Dictionary):
			continue
		if mod.get("clone", false):
			var parent = _at_path(data, path.slice(0, path.size() - 1))
			if not (parent is Dictionary) or path.is_empty():
				continue
			var twin: Dictionary = host.duplicate(true)
			parent["cover_%d" % parent.size()] = twin
			host = twin
		if mod.has("append"):
			if not (host.get(mod.field, []) is Array):
				continue
			var list: Array = host.get(mod.field, []).duplicate(true)
			list.append(mod.append.duplicate(true))
			host[mod.field] = list
		else:
			host[mod.field] = value
		if not _valid(s.file.kind, data, abs_path, with_abs):
			continue
		have.merge(Compat.coverage(data, s.file.kind, cat).covers)
		if c != null:
			c.data = data
			c.touched[key] = true
		else:
			s.copies.append({"data": data, "touched": {key: true}, "n": s.copies.size() + 1})
		return true
	return false


static func _look(state: Dictionary, version: String) -> Dictionary:
	var effects := []
	var styles := []
	for f in state.files:
		if f.kind == "effect":
			effects.append(f.path)
		elif f.kind == "style" and not f.has("made"):
			styles.append(f.path)
	effects.sort_custom(func(a, b):
		if a.contains(".cover-") != b.contains(".cover-"):
			return b.contains(".cover-")
		return a < b
	)
	var durations := {}
	var picked := {}
	var built := {}
	for rel in effects:
		var loaded := Corpus.load_effect(state.out.path_join(rel), Vfx.VERSION, "")
		if not loaded.ok:
			return {"error": "%s does not load: %s" % [rel, loaded.errors[0] if not loaded.errors.is_empty() else "?"]}
		var p := Corpus.player(loaded)
		durations[rel] = Corpus.round_num(Corpus.play_length(p))
		p.free()
		built[rel] = loaded.spec.get("layers", []).size()
		for key in look_keys(loaded.spec):
			if not picked.has(key) or built[rel] < built[picked[key]]:
				picked[key] = rel
	var chosen := []
	if PROBE in effects:
		chosen.append(PROBE)
	var keys := picked.keys()
	keys.sort()
	for k in keys:
		if not (picked[k] in chosen):
			chosen.append(picked[k])
	var looks := {}
	for rel in chosen:
		var p := Corpus.player(Corpus.load_effect(state.out.path_join(rel), Vfx.VERSION, ""))
		looks[rel] = Corpus.look(p)
		p.free()
	var style_looks := {}
	for rel in styles:
		var raw = Corpus.read_json(state.out.path_join(rel))
		var st := Corpus.style_from(raw, state.out.path_join(rel), Vfx.VERSION, "")
		if not st.ok:
			return {"error": "%s does not load: %s" % [rel, st.errors[0] if not st.errors.is_empty() else "?"]}
		var entry := {"values": Corpus.style_values(st.style), "probes": {}}
		var name := Corpus.builtin_style(rel)
		if name != "" and Corpus.diff(Corpus.style_values(Style.load_style(name).style), entry.values) != "":
			return {"error": "the built-in style %s and its copy %s differ: %s" % [name, rel, Corpus.diff(Corpus.style_values(Style.load_style(name).style), entry.values)]}
		for probe in STYLE_PROBES:
			if not (probe in effects):
				return {"error": "the style probe %s is not in the corpus" % probe}
			var loaded := Corpus.load_effect(state.out.path_join(probe), Vfx.VERSION, "", st)
			var p := Corpus.player(loaded)
			entry.probes[probe] = Corpus.look(p, Corpus.STYLE_TIMES)
			p.free()
		style_looks[rel] = entry
	return {"version": version, "times": Corpus.TIMES, "style_times": Corpus.STYLE_TIMES, "durations": durations, "effects": looks, "styles": style_looks}
