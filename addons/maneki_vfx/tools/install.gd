extends SceneTree

const Vfx := preload("../maneki_vfx.gd")

const USAGE := "usage: godot --headless --path <project> --script res://addons/maneki_vfx/tools/install.gd [-- --hdr-2d]"
const PLUGIN_CFG := "res://addons/maneki_vfx/plugin.cfg"
const BACKUP_SUFFIX := ".maneki-vfx.bak"
const AUTOLOAD_KEY := "ManekiVfx"
const AUTOLOAD_VALUE := "\"*res://addons/maneki_vfx/maneki_vfx.gd\""

var _lines: PackedStringArray = []
var _eol := ""
var _changes: Array[String] = []
var _notes: Array[String] = []


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if "-h" in args or "--help" in args:
		print(USAGE)
		quit(0)
		return
	var unknown := Array(args).filter(func(a: String) -> bool: return a != "--hdr-2d")
	if not unknown.is_empty():
		print("error: unknown option %s\n%s" % [", ".join(PackedStringArray(unknown)), USAGE])
		quit(2)
		return
	quit(_run("--hdr-2d" in args))


func _run(want_hdr: bool) -> int:
	var path := ProjectSettings.globalize_path("res://project.godot")
	print("maneki-vfx %s install: %s" % [Vfx.VERSION, path])
	if not FileAccess.file_exists(path):
		print("error: no project.godot here; pass the project with --path <project>")
		return 1
	if not FileAccess.file_exists(PLUGIN_CFG):
		print("error: %s is missing: copy the addons/maneki_vfx folder into the project first" % PLUGIN_CFG)
		return 1
	var text := FileAccess.get_file_as_string(path)
	_eol = "\r" if text.contains("\r\n") else ""
	_lines = text.split("\n")

	if not _enable_plugin():
		return 1
	_register_autoload()
	_hdr_2d(want_hdr)
	var method := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
	if method != "forward_plus":
		_notes.append("the project renders with %s; maneki-vfx targets Forward+ (rendering/renderer/rendering_method), and nothing here changes that" % method)

	if not _changes.is_empty():
		var backup := FileAccess.open(path + BACKUP_SUFFIX, FileAccess.WRITE)
		if backup == null:
			print("error: cannot write the backup %s (error %d); project.godot is unchanged" % [path + BACKUP_SUFFIX, FileAccess.get_open_error()])
			return 1
		backup.store_string(text)
		backup.close()
		print("backup: ", path + BACKUP_SUFFIX)
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			print("error: cannot write %s (error %d)" % [path, FileAccess.get_open_error()])
			return 1
		f.store_string("\n".join(_lines))
		f.close()
	for c in _changes:
		print("changed: ", c)
	for n in _notes:
		print("note: ", n)
	print("project.godot: %s" % ("%d change(s) written" % _changes.size() if not _changes.is_empty() else "nothing to change"))
	return 0


func _enable_plugin() -> bool:
	var entry := "\"%s\"" % PLUGIN_CFG
	var i := _find_key("editor_plugins", "enabled")
	if i < 0:
		_insert("editor_plugins", "enabled=PackedStringArray(%s)" % entry)
		_changes.append("[editor_plugins] enabled=PackedStringArray(%s): the plugin is on" % entry)
		return true
	var line := _lines[i].trim_suffix("\r")
	if line.contains(entry):
		_notes.append("the plugin is already enabled ([editor_plugins] enabled lists %s)" % entry)
		return true
	var close := line.rfind(")")
	var open := line.find("(")
	if open < 0 or close < open:
		print("error: cannot read the line \"%s\" in [editor_plugins]; add %s to it by hand" % [line, entry])
		return false
	var inner := line.substr(open + 1, close - open - 1).strip_edges()
	var updated := line.substr(0, open + 1) + (entry if inner == "" else inner + ", " + entry) + line.substr(close)
	_lines[i] = updated + _eol
	_changes.append("[editor_plugins] %s -> %s: the plugin is on" % [line, updated])
	return true


func _register_autoload() -> void:
	var wanted := "%s=%s" % [AUTOLOAD_KEY, AUTOLOAD_VALUE]
	var i := _find_key("autoload", AUTOLOAD_KEY)
	if i < 0:
		_insert("autoload", wanted)
		_changes.append("[autoload] %s: the ManekiVfx singleton is registered" % wanted)
		return
	var line := _lines[i].trim_suffix("\r")
	if line.strip_edges() == wanted or _is_our_uid(line):
		_notes.append("the ManekiVfx autoload is already registered ([autoload] %s)" % line.strip_edges())
		return
	_lines[i] = wanted + _eol
	_changes.append("[autoload] %s -> %s: the ManekiVfx singleton now points at the addon" % [line, wanted])


func _is_our_uid(line: String) -> bool:
	var value := line.strip_edges().trim_prefix(AUTOLOAD_KEY).strip_edges().trim_prefix("=").strip_edges()
	value = value.trim_prefix("\"").trim_suffix("\"").trim_prefix("*")
	if not value.begins_with("uid://"):
		return false
	var script_path := AUTOLOAD_VALUE.trim_prefix("\"*").trim_suffix("\"")
	if FileAccess.file_exists(script_path + ".uid") and FileAccess.get_file_as_string(script_path + ".uid").strip_edges() == value:
		return true
	var id := ResourceUID.text_to_id(value)
	return id != ResourceUID.INVALID_ID and ResourceUID.has_id(id) and ResourceUID.get_id_path(id) == script_path


func _hdr_2d(want_on: bool) -> void:
	var i := _find_key("rendering", "viewport/hdr_2d")
	var on := i >= 0 and _lines[i].strip_edges().trim_prefix("viewport/hdr_2d=").strip_edges() == "true"
	if on:
		_notes.append("rendering/viewport/hdr_2d is on: 2D effects can glow")
		return
	if not want_on:
		_notes.append("rendering/viewport/hdr_2d is off: 2D effects will not glow. Run again with -- --hdr-2d to turn it on (it makes 2D blend in linear color, which shifts how semi-transparent 2D art looks)")
		return
	if i >= 0:
		var old := _lines[i].trim_suffix("\r")
		_lines[i] = "viewport/hdr_2d=true" + _eol
		_changes.append("[rendering] %s -> viewport/hdr_2d=true: 2D effects can glow" % old)
	else:
		_insert("rendering", "viewport/hdr_2d=true")
		_changes.append("[rendering] viewport/hdr_2d=true: 2D effects can glow")


func _section(name: String) -> Vector2i:
	var start := -1
	for i in _lines.size():
		var s := _lines[i].strip_edges()
		if start < 0:
			if s == "[%s]" % name:
				start = i
		elif s.begins_with("["):
			return Vector2i(start, i)
	return Vector2i(start, _lines.size())


func _find_key(section: String, key: String) -> int:
	var r := _section(section)
	if r.x < 0:
		return -1
	for i in range(r.x + 1, r.y):
		var s := _lines[i].strip_edges()
		if s.begins_with(key + "=") or s.begins_with(key + " ="):
			return i
	return -1


func _insert(section: String, line: String) -> void:
	var r := _section(section)
	if r.x >= 0:
		var pos := r.x + 1
		for i in range(r.x + 1, r.y):
			if _lines[i].strip_edges() != "":
				pos = i + 1
		if pos == r.x + 1 and pos < r.y and _lines[pos].strip_edges() == "":
			pos += 1
		_lines.insert(pos, line + _eol)
		return
	while _lines.size() > 0 and _lines[_lines.size() - 1].strip_edges() == "":
		_lines.remove_at(_lines.size() - 1)
	for l in ["", "[%s]" % section, "", line]:
		_lines.append(l + _eol if l != "" else _eol)
	_lines.append("")
