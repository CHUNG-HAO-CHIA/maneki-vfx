extends SceneTree

const Spec := preload("../runtime/spec.gd")
const Style := preload("../runtime/style.gd")
const Lint := preload("../runtime/lint.gd")

const USAGE := "usage: godot --headless --path <project> --script res://addons/maneki_vfx/tools/validate.gd -- <spec.vfx.json|style.json> [...] [--style <name|file>] [--manifest <assets.json>]   (--style alone prints the style's brief)"

var _done := false
static var _log = null


func _initialize() -> void:
	if ClassDB.class_exists("Logger"):
		var script = load("res://addons/maneki_vfx/tools/error_log.gd")
		if script != null:
			_log = script.new()
			OS.call("add_logger", _log)
	var code := run(OS.get_cmdline_user_args())
	_done = true
	quit(code)


func _process(_delta: float) -> bool:
	if not _done:
		_done = true
		printerr("validate: the validator stopped on an internal error (see the lines above)")
		quit(2)
	return false


static func run(argv: PackedStringArray) -> int:
	var files: Array = []
	var options := {}
	var style_ref := ""
	var i := 0
	while i < argv.size():
		var a := argv[i]
		if a == "-h" or a == "--help":
			print(USAGE)
			return 0
		if a == "--style" or a == "--manifest":
			if i + 1 >= argv.size():
				printerr("validate: %s needs a value\n%s" % [a, USAGE])
				return 2
			if a == "--style":
				style_ref = argv[i + 1]
			else:
				options["manifest"] = _abs(argv[i + 1])
			i += 2
			continue
		if a.begins_with("--"):
			printerr("validate: unknown option %s\n%s" % [a, USAGE])
			return 2
		files.append(_shown(a))
		i += 1
	if style_ref.ends_with(".json"):
		style_ref = _abs(style_ref)
	if files.is_empty() and style_ref != "":
		var st := Style.load_style(style_ref)
		if not st.ok:
			for e in st.errors:
				print("%s: ERROR: %s" % [style_ref, e])
			return 1
		print(Style.brief(st.style))
		return 0
	if files.is_empty():
		printerr("validate: no files given\n%s" % USAGE)
		return 2

	var report := {"ok": true, "files": []}
	for f in files:
		var seen: int = _log.script_errors.size() if _log != null else 0
		var r = check_file(f, style_ref, options)
		if not (r is Dictionary):
			r = {"path": f, "ok": false, "errors": ["internal: the validator stopped on this file (a maneki-vfx bug)"], "warnings": [], "godot_only": []}
		if _log != null and _log.script_errors.size() > seen:
			r.errors.append("internal: the validator hit a script error on this file, so the check is incomplete (a maneki-vfx bug): %s" % _log.script_errors[seen])
			r.ok = false
		for e in r.errors:
			print("%s: ERROR: %s" % [f, e])
		for w in r.warnings:
			print("%s: WARNING: %s" % [f, w])
		for g in r.godot_only:
			print("%s: godot-only: %s" % [f, g])
		if r.get("roles", "") != "":
			print("%s: roles: %s" % [f, r.roles])
		if r.ok:
			print("%s: ok" % f)
		else:
			report.ok = false
		report.files.append(r)
	print("MVFX_REPORT ", JSON.stringify(report))
	return 0 if report.ok else 1


static func _shown(p: String) -> String:
	if p.is_absolute_path() and not p.begins_with("res://") and not p.begins_with("user://"):
		var local := ProjectSettings.localize_path(p)
		if local.begins_with("res://"):
			return local.trim_prefix("res://")
	return p


static func _abs(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://") or p.is_absolute_path():
		return p
	return ProjectSettings.globalize_path("res://").path_join(p).simplify_path()


static func check_file(display: String, style_ref: String, options: Dictionary) -> Dictionary:
	var path := _abs(display)
	var out := {"path": display, "ok": false, "errors": [], "warnings": [], "godot_only": []}
	var parsed = null
	var strict := {"errors": [], "warnings": []}
	if FileAccess.file_exists(path):
		var text := FileAccess.get_file_as_string(path)
		parsed = JSON.parse_string(text)
		if parsed != null:
			strict = strict_json(text)
	if parsed is Dictionary and _is_style(parsed, path):
		var s := Style.check(parsed, path)
		out.errors = _clean(strict.errors + s.errors, path)
		out.warnings = _clean(strict.warnings + s.warnings, path)
		out.ok = out.errors.is_empty()
		return out

	var result := Spec.load_file(path, options)
	var errors: Array = strict.errors + result.errors
	var warnings: Array = strict.warnings + result.warnings
	var ref := style_ref
	if ref == "" and result.spec.get("style") is String:
		ref = result.spec["style"]
	var style := {}
	if ref != "":
		var st := Style.load_style(ref, result.spec.get("_dir", path.get_base_dir()))
		errors.append_array(st.errors)
		warnings.append_array(st.warnings)
		style = st.style
	if errors.is_empty():
		var lints := Lint.lint(result.spec)
		if not style.is_empty():
			if float(Style.glow(result.spec, style)["intensity"]) <= 0.0:
				lints = lints.filter(func(w): return not str(w).begins_with(Lint.NO_BLOOM))
			lints.append_array(Lint.style_rules(result.spec, style))
		warnings.append_array(lints)
		out["roles"] = Style.roles_report(result.spec)
	out.errors = _clean(errors, path)
	out.warnings = _clean(warnings, path)
	out.godot_only = result.godot_only.duplicate()
	out.ok = out.errors.is_empty()
	return out


static func _is_style(d: Dictionary, path: String) -> bool:
	if path.ends_with(".vfx.json") or d.has("layers") or d.has("space") or d.has("duration"):
		return false
	for k in d:
		if Spec.catalog().get("style", {}).has(k):
			return true
	return false


static func strict_json(text: String) -> Dictionary:
	var errors := []
	var warnings := []
	var stack := []
	var line := 1
	var comma_line := -1
	var i := 0
	var n := text.length()
	while i < n:
		var c := text[i]
		if c == "\n":
			line += 1
		elif c == "\"":
			var j := i + 1
			while j < n and text[j] != "\"":
				j += 2 if text[j] == "\\" else 1
			var s := text.substr(i + 1, j - i - 1)
			if not stack.is_empty() and stack[-1].obj and stack[-1].expect_key:
				if stack[-1].keys.has(s):
					warnings.append("line %d: \"%s\" appears twice in the same object; the last one wins. Keep one." % [line, s])
				stack[-1].keys[s] = true
				stack[-1].expect_key = false
			line += s.count("\n")
			comma_line = -1
			i = j
		elif c == ",":
			comma_line = line
			if not stack.is_empty() and stack[-1].obj:
				stack[-1].expect_key = true
		elif c == "{" or c == "[":
			stack.append({"obj": c == "{", "keys": {}, "expect_key": c == "{"})
			comma_line = -1
		elif c == "}" or c == "]":
			if comma_line >= 0:
				errors.append("line %d: a comma before '%s' (a trailing comma). Godot reads it; other engines' JSON readers do not. Remove the comma." % [comma_line, c])
			comma_line = -1
			if not stack.is_empty():
				stack.pop_back()
		elif not (c in " \t\r:"):
			var j := i
			while j < n and not (text[j] in ",]}: \t\r\n"):
				j += 1
			var token := text.substr(i, j - i).trim_prefix("-")
			if token.length() > 1 and token[0] == "0" and token[1].is_valid_int():
				errors.append("line %d: the number %s has a leading zero, which is not JSON. Write it without the zero." % [line, text.substr(i, j - i)])
			comma_line = -1
			i = j - 1
		i += 1
	return {"errors": errors, "warnings": warnings}


static func _clean(messages: Array, path: String) -> Array:
	var out := []
	for m in messages:
		var s := str(m)
		if s.begins_with(path + ": "):
			s = s.substr(path.length() + 2)
		if not (s in out):
			out.append(s)
	return out
