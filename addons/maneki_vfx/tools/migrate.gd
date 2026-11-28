extends SceneTree

const Spec := preload("../runtime/spec.gd")
const Compat := preload("../runtime/compat.gd")

const USAGE := "usage: godot --headless --path <project> --script res://addons/maneki_vfx/tools/migrate.gd -- <file or folder> [...] [--check | --write] [--from <version>]"

static var project_root := "res://"
static var said: Array = []

var _done := false


func _initialize() -> void:
	var code := run(OS.get_cmdline_user_args())
	_done = true
	quit(code)


func _process(_delta: float) -> bool:
	if not _done:
		_done = true
		printerr("migrate: stopped on an internal error (see the lines above)")
		quit(2)
	return false


static func run(argv: PackedStringArray) -> int:
	var roots: Array = []
	var mode := ""
	var from := ""
	var i := 0
	while i < argv.size():
		var a := argv[i]
		if a == "-h" or a == "--help":
			_say(USAGE)
			return 0
		if a == "--check" or a == "--write":
			if mode != "" and mode != a:
				_err("migrate: --check and --write do not go together\n%s" % USAGE)
				return 2
			mode = a
		elif a == "--from":
			if i + 1 >= argv.size() or Compat.parse_version(argv[i + 1]) == [0, 0, 0]:
				_err("migrate: --from needs the version the files were written for, such as 0.2.0\n%s" % USAGE)
				return 2
			from = argv[i + 1].trim_prefix("v")
			i += 1
		elif a.begins_with("--"):
			_err("migrate: unknown option %s\n%s" % [a, USAGE])
			return 2
		else:
			roots.append(a)
		i += 1
	if roots.is_empty():
		_err("migrate: no file or folder given\n%s" % USAGE)
		return 2
	var files := []
	for r in roots:
		var p := _abs(r)
		if DirAccess.dir_exists_absolute(p):
			_collect(p, files, true)
		elif FileAccess.file_exists(p):
			files.append(p)
		else:
			_err("migrate: no such file or folder: %s" % r)
			return 2
	var cat := Spec.catalog()
	var recorded := Compat.updated_from()
	var changed := Compat.defaults_changed(cat)
	if from == "" and recorded != "":
		from = recorded
		_say("migrate: --from %s, the release this project's addon was updated from (addons/maneki_vfx.updated-from)" % from)
	elif from == "" and not changed.is_empty():
		var names := ", ".join(changed.map(func(d): return "%s.%s (since %s)" % [d["in"], d["field"], d["since"]]))
		if mode == "--write":
			_err("migrate: this addon changed %s: %s. A file written for an earlier release relied on the old value, and --write cannot tell which release your files were written for. Pass --from <version>: the release the project's addon had before it was updated, or %s for files written for this one." % [_count(changed.size(), "default", "defaults"), names, Compat.addon_version()])
			return 2
		_say("migrate: note: this addon changed %s (%s); without --from this check cannot see the files that rely on the old values" % [_count(changed.size(), "default", "defaults"), names])
	var looked := 0
	var changing := 0
	var stuck := 0
	var total := 0
	for path in files:
		var kind := kind_of(path, cat)
		if kind == "":
			continue
		looked += 1
		var shown := _shown(path)
		var text := FileAccess.get_file_as_string(path)
		var r := migrate_text(text, kind, cat, "", from)
		for e in r.errors:
			_say("%s: ERROR: %s" % [shown, e])
		for c in r.changes:
			if c.op == "conflict" or c.op == "gone":
				_say("%s: %s: %s" % [shown, Compat.show_path(c.path), Compat.describe(c)])
			else:
				_say("%s: %s: %s" % [shown, Compat.show_path(c.path) if c.op != "format" else "format", Compat.describe(c).trim_prefix("format: ")])
		if not r.errors.is_empty() or r.conflicts > 0:
			stuck += 1
		if r.text == text:
			continue
		changing += 1
		total += r.edits
		if mode == "--write":
			var bom := FileAccess.get_file_as_bytes(path).slice(0, 3) == PackedByteArray([0xEF, 0xBB, 0xBF])
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f == null:
				_say("%s: ERROR: cannot write the file" % shown)
				stuck += 1
				continue
			if bom and not r.text.begins_with("\ufeff"):
				f.store_buffer(PackedByteArray([0xEF, 0xBB, 0xBF]))
			f.store_string(r.text)
			f.close()
			_say("%s: written" % shown)
	var checked := _count(looked, "file", "files")
	var edits := _count(total, "change", "changes")
	if changing == 0:
		_say("migrate: %s checked; nothing to change" % checked)
	elif mode == "--write":
		_say("migrate: %s checked; %d written (%s)" % [checked, changing, edits])
	else:
		_say("migrate: %s checked; %d would change (%s); nothing written. Run again with --write to apply." % [checked, changing, edits])
	if stuck > 0:
		_say("migrate: %s %s a hand edit (see the lines above)" % [_count(stuck, "file", "files"), "needs" if stuck == 1 else "need"])
		return 1
	if mode == "--write" and recorded != "" and Compat.compare(from, recorded) <= 0:
		if _covers_project(roots):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(Compat.updated_from_path))
			_say("migrate: removed addons/maneki_vfx.updated-from: every file in the project now holds what it relied on in %s" % recorded)
		else:
			_say("migrate: addons/maneki_vfx.updated-from stays until migrate.sh --write runs on the whole project")
	if mode == "--check" and changing > 0:
		return 1
	return 0


static func _say(line: String) -> void:
	said.append(line)
	print(line)


static func _err(line: String) -> void:
	said.append(line)
	printerr(line)


static func _covers_project(roots: Array) -> bool:
	var top := ProjectSettings.globalize_path(project_root).simplify_path().trim_suffix("/")
	for r in roots:
		if _abs(r).simplify_path().trim_suffix("/") == top:
			return true
	return false


static func _count(n: int, one: String, many: String) -> String:
	return "%d %s" % [n, one if n == 1 else many]


static func _abs(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	if p.is_absolute_path():
		return p
	return ProjectSettings.globalize_path("res://").path_join(p).simplify_path()


static func _shown(p: String) -> String:
	var local := ProjectSettings.localize_path(p)
	return local.trim_prefix("res://") if local.begins_with("res://") else p


static func _is_addon(dir: String) -> bool:
	return FileAccess.file_exists(dir.path_join("maneki_vfx.gd")) and FileAccess.file_exists(dir.path_join("catalog/catalog.json"))


static func _collect(dir: String, out: Array, top: bool) -> void:
	if not top and (dir.get_file().begins_with(".") or FileAccess.file_exists(dir.path_join(".gdignore")) or _is_addon(dir)):
		return
	var files := Array(DirAccess.get_files_at(dir))
	files.sort()
	for f in files:
		if f.ends_with(".json"):
			out.append(dir.path_join(f))
	var dirs := Array(DirAccess.get_directories_at(dir))
	dirs.sort()
	for d in dirs:
		_collect(dir.path_join(d), out, false)


static func kind_of(path: String, cat: Dictionary) -> String:
	var name := path.get_file()
	if name.ends_with(".vfx.json"):
		return "effect"
	if name.ends_with(".motion.json") or not name.ends_with(".json"):
		return ""
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return ""
	if name == "assets.json" or (parsed.has("assets") or parsed.has("nodes")) and _only(parsed, ["format", "assets", "nodes", "palette", "comment", "$schema"]):
		return "manifest"
	var style_keys: Array = cat.get("style", {}).keys() + ["format", "comment", "$schema"]
	for r in Compat.renames(cat):
		if r["in"] == "style":
			style_keys.append(r["old"])
	if not parsed.is_empty() and _only(parsed, style_keys):
		return "style"
	return ""


static func _only(d: Dictionary, keys: Array) -> bool:
	for k in d:
		if not (k in keys) and not str(k).begins_with("_"):
			return false
	return true


static func migrate_text(text: String, kind: String, cat: Dictionary, version: String = "", from: String = "") -> Dictionary:
	var out := {"text": text, "changes": [], "errors": [], "conflicts": 0, "edits": 0}
	var json := JSON.new()
	if json.parse(text) != OK:
		out.errors.append("not valid JSON (line %d: %s); fix it by hand first" % [json.get_error_line() + 1, json.get_error_message()])
		return out
	if not (json.data is Dictionary):
		out.errors.append("the top level must be an object")
		return out
	if version == "":
		version = Compat.addon_version()
	var steps := Compat.passes(json.data, kind, cat, version, "", from)
	if steps.has("error"):
		out.errors.append(steps.error)
		return out
	var data: Dictionary = json.data
	for step in steps.list:
		var w := Compat.walk(data, kind, step, cat)
		if w.changes.is_empty():
			continue
		var tree := parse_spans(out.text)
		if tree.is_empty():
			out.errors.append("internal: could not map the file's text (a maneki-vfx bug)")
			return out
		var edits := []
		var stuck := false
		for c in w.changes:
			out.changes.append(c)
			if c.op == "conflict" or c.op == "gone":
				out.conflicts += 1
				stuck = true
				continue
			var e := _edit(tree, c, out.text)
			if e.is_empty():
				out.errors.append("internal: could not find %s in the text (a maneki-vfx bug); the file is left as it is" % Compat.show_path(c.path))
				return {"text": text, "changes": out.changes, "errors": out.errors, "conflicts": out.conflicts, "edits": 0}
			edits.append(e)
		var edited := _apply(out.text, edits)
		var check = JSON.parse_string(edited)
		if not (check is Dictionary) or (not stuck and JSON.stringify(check, "", true) != JSON.stringify(w.data, "", true)):
			out.errors.append("internal: the rewritten text does not read back as planned (a maneki-vfx bug); the file is left as it is")
			return {"text": text, "changes": out.changes, "errors": out.errors, "conflicts": out.conflicts, "edits": 0}
		out.text = edited
		out.edits += edits.size()
		data = check if stuck else w.data
	return out


static func _apply(text: String, edits: Array) -> String:
	edits.sort_custom(func(a, b): return a.start > b.start or (a.start == b.start and a.end > b.end))
	var out := text
	var floor_at := text.length() + 1
	for e in edits:
		if e.end > floor_at:
			continue
		out = out.substr(0, e.start) + e.text + out.substr(e.end)
		floor_at = e.start
	return out


static func _find(tree: Dictionary, path: Array):
	var node := tree
	for p in path:
		if node.kind == "object":
			var hit = null
			for m in node.members:
				if m.key == str(p):
					hit = m
			if hit == null:
				return null
			node = hit.value
		elif node.kind == "array" and p is int and p < node.items.size():
			node = node.items[p]
		else:
			return null
	return node


static func _member(tree: Dictionary, path: Array):
	var parent = _find(tree, path.slice(0, path.size() - 1))
	if parent == null or parent.kind != "object":
		return null
	var key := str(path[-1])
	for i in parent.members.size():
		if parent.members[i].key == key:
			return {"parent": parent, "index": i, "member": parent.members[i]}
	return {"parent": parent, "index": -1, "member": null}


static func _edit(tree: Dictionary, c: Dictionary, text: String) -> Dictionary:
	match c.op:
		"key":
			var m = _member(tree, c.path)
			if m == null or m.member == null:
				return {}
			return {"start": m.member.key_start, "end": m.member.key_end, "text": JSON.stringify(c.new)}
		"value", "format":
			if c.path[-1] is int:
				var item = _find(tree, c.path)
				if item == null:
					return {}
				return {"start": item.start, "end": item.end, "text": JSON.stringify(c.new)}
			var m = _member(tree, c.path)
			if m == null:
				return {}
			if m.member != null:
				return {"start": m.member.value.start, "end": m.member.value.end, "text": JSON.stringify(c.new)}
			if c.op == "format":
				return _insert_first(m.parent, "format", JSON.stringify(c.new), text)
			return {}
		"remove":
			if c.path[-1] is int:
				return _remove_item(tree, c.path)
			var m = _member(tree, c.path)
			if m == null or m.member == null:
				return {}
			var members: Array = m.parent.members
			if m.index + 1 < members.size():
				return {"start": m.member.key_start, "end": members[m.index + 1].key_start, "text": ""}
			if m.index > 0:
				return {"start": members[m.index - 1].value.end, "end": m.member.value.end, "text": ""}
			return {"start": m.member.key_start, "end": m.member.value.end, "text": ""}
		"insert":
			var m = _member(tree, c.path)
			if m == null or m.member != null:
				return {}
			return _insert_last(m.parent, str(c.path[-1]), JSON.stringify(c.new), text)
	return {}


static func _remove_item(tree: Dictionary, path: Array) -> Dictionary:
	var list = _find(tree, path.slice(0, path.size() - 1))
	var i: int = path[-1]
	if list == null or list.kind != "array" or i >= list.items.size():
		return {}
	var items: Array = list.items
	if i + 1 < items.size():
		return {"start": items[i].start, "end": items[i + 1].start, "text": ""}
	if i > 0:
		return {"start": items[i - 1].end, "end": items[i].end, "text": ""}
	return {"start": items[i].start, "end": items[i].end, "text": ""}


static func _gap(text: String, before: int, after: int) -> String:
	return text.substr(before, after - before)


static func _insert_first(obj: Dictionary, key: String, value: String, text: String) -> Dictionary:
	var at: int = obj.start + 1
	if obj.members.is_empty():
		return {"start": at, "end": at, "text": "%s: %s" % [JSON.stringify(key), value]}
	var lead := _gap(text, at, obj.members[0].key_start)
	return {"start": at, "end": at, "text": "%s%s: %s," % [lead, JSON.stringify(key), value]}


static func _insert_last(obj: Dictionary, key: String, value: String, text: String) -> Dictionary:
	if obj.members.is_empty():
		var at: int = obj.start + 1
		return {"start": at, "end": at, "text": "%s: %s" % [JSON.stringify(key), value]}
	var last: Dictionary = obj.members[-1]
	var lead := " "
	if obj.members.size() > 1:
		var prev: Dictionary = obj.members[-2]
		var between := _gap(text, prev.value.end, last.key_start)
		lead = between.substr(between.find(",") + 1) if between.contains(",") else between
	else:
		lead = _gap(text, obj.start + 1, last.key_start)
	return {"start": last.value.end, "end": last.value.end, "text": ",%s%s: %s" % [lead, JSON.stringify(key), value]}


static func parse_spans(text: String) -> Dictionary:
	var p := {"text": text, "i": 0, "ok": true}
	_ws(p)
	var node := _value(p)
	if not p.ok:
		return {}
	return node


static func _ws(p: Dictionary) -> void:
	var t: String = p.text
	while p.i < t.length():
		var c := t[p.i]
		if c == " " or c == "\t" or c == "\n" or c == "\r" or c == "﻿":
			p.i += 1
		else:
			return


static func _value(p: Dictionary) -> Dictionary:
	var t: String = p.text
	if p.i >= t.length():
		p.ok = false
		return {}
	var c := t[p.i]
	var start: int = p.i
	if c == "{":
		p.i += 1
		var members := []
		while p.ok:
			_ws(p)
			if p.i < t.length() and t[p.i] == "}":
				p.i += 1
				break
			if p.i >= t.length() or t[p.i] != "\"":
				p.ok = false
				break
			var ks: int = p.i
			_string(p)
			var ke: int = p.i
			_ws(p)
			if p.i >= t.length() or t[p.i] != ":":
				p.ok = false
				break
			p.i += 1
			_ws(p)
			var v := _value(p)
			var key = JSON.parse_string(t.substr(ks, ke - ks))
			members.append({"key": str(key), "key_start": ks, "key_end": ke, "value": v})
			_ws(p)
			if p.i < t.length() and t[p.i] == ",":
				p.i += 1
		return {"kind": "object", "start": start, "end": p.i, "members": members}
	if c == "[":
		p.i += 1
		var items := []
		while p.ok:
			_ws(p)
			if p.i < t.length() and t[p.i] == "]":
				p.i += 1
				break
			items.append(_value(p))
			_ws(p)
			if p.i < t.length() and t[p.i] == ",":
				p.i += 1
			if p.i >= t.length():
				p.ok = false
		return {"kind": "array", "start": start, "end": p.i, "items": items}
	if c == "\"":
		_string(p)
		return {"kind": "string", "start": start, "end": p.i}
	while p.i < t.length() and not (t[p.i] in ",]} \t\r\n"):
		p.i += 1
	if p.i == start:
		p.ok = false
	return {"kind": "scalar", "start": start, "end": p.i}


static func _string(p: Dictionary) -> void:
	var t: String = p.text
	p.i += 1
	while p.i < t.length():
		var c := t[p.i]
		if c == "\\":
			p.i += 2
			continue
		p.i += 1
		if c == "\"":
			return
	p.ok = false
