extends SceneTree

const PLUGIN := "res://.claude-plugin/plugin.json"
const COMMANDS := "res://commands"
const GEMINI := "res://gemini-extension.json"
const USAGE := """usage: godot --headless --path <repo> --script res://tools/gen_agents.gd [-- --check]

Writes the files other agents read from the ones Claude Code reads, so the two never drift:
  gemini-extension.json        from .claude-plugin/plugin.json (name, version, description)
  commands/<name>.toml         Gemini CLI commands, from each commands/<name>.md
--check writes nothing and exits 1 when a file on disk differs from what would be written."""

var _done := false


func _initialize() -> void:
	var code := run(OS.get_cmdline_user_args())
	_done = true
	quit(code)


func _process(_delta: float) -> bool:
	if not _done:
		_done = true
		printerr("gen_agents: stopped on an internal error (see the lines above)")
		quit(2)
	return false


static func run(argv: PackedStringArray) -> int:
	var check := false
	for a in argv:
		if a == "--check":
			check = true
		elif a == "-h" or a == "--help":
			print(USAGE)
			return 0
		else:
			printerr("gen_agents: unknown argument %s\n%s" % [a, USAGE])
			return 2
	var built := build()
	if built.has("error"):
		printerr("gen_agents: ", built["error"])
		return 2
	var files: Dictionary = built["files"]
	var stale := 0
	for path in files:
		var current := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
		if current == files[path]:
			print("up to date: ", path)
		elif check:
			print("stale: %s. Regenerate it: godot --headless --path <repo> --script res://tools/gen_agents.gd" % path)
			stale += 1
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f == null:
				printerr("gen_agents: cannot write %s" % path)
				return 2
			f.store_string(files[path])
			f.close()
			print("wrote ", path)
	for path in built["orphans"]:
		if check:
			print("stale: %s has no commands/*.md to come from. Delete it, or run the generator." % path)
			stale += 1
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			print("deleted ", path)
	return 1 if stale > 0 else 0


static func build() -> Dictionary:
	var plugin = JSON.parse_string(FileAccess.get_file_as_string(PLUGIN))
	if not (plugin is Dictionary) or not plugin.has("name") or not plugin.has("version") or not plugin.has("description"):
		return {"error": "%s needs name, version and description" % PLUGIN}
	var name: String = plugin["name"]
	if not RegEx.create_from_string("^[a-z0-9-]+$").search(name):
		return {"error": "the plugin name %s does not fit Gemini CLI's extension names (a-z, 0-9, -)" % name}
	var files := {}
	var gemini := {"name": name, "version": plugin["version"], "description": unscope(plugin["description"], name)}
	files[GEMINI] = JSON.stringify(gemini, "  ", false) + "\n"
	var made := {}
	var sources := Array(DirAccess.get_files_at(COMMANDS)).filter(func(f): return f.ends_with(".md"))
	sources.sort()
	if sources.is_empty():
		return {"error": "no commands in %s" % COMMANDS}
	for source in sources:
		var md_path: String = COMMANDS.path_join(source)
		var toml_path: String = COMMANDS.path_join(source.get_basename() + ".toml")
		var toml = gemini_command(FileAccess.get_file_as_string(md_path), name)
		if toml is String:
			files[toml_path] = toml
			made[toml_path] = true
		else:
			return {"error": "%s: %s" % [md_path, toml["error"]]}
	var orphans := []
	for f in DirAccess.get_files_at(COMMANDS):
		var p := COMMANDS.path_join(f)
		if f.ends_with(".toml") and not made.has(p):
			orphans.append(p)
	return {"files": files, "orphans": orphans}


static func unscope(text: String, name: String) -> String:
	return text.replace("/%s:" % name, "/")


static func gemini_command(md: String, name: String):
	var found := RegEx.create_from_string("(?s)\\A---\\n(.*?)\\n---\\n+(.*)\\z").search(md)
	if found == null:
		return {"error": "no frontmatter between --- lines"}
	var description := ""
	for line in found.get_string(1).split("\n"):
		if line.begins_with("description:"):
			description = line.trim_prefix("description:").strip_edges()
	if description == "":
		return {"error": "no description in the frontmatter"}
	var body := found.get_string(2).strip_edges()
	body = body.replace("$ARGUMENTS", "{{args}}")
	var root := "${CLAUDE_PLUGIN_ROOT}/skills/%s/" % name
	if body.contains(root):
		body = body.replace(root, "<skill>/")
		var at := body.find("\n\n")
		var note := "`<skill>` is the folder of the %s skill, the one its SKILL.md is in." % name
		body = body + "\n\n" + note if at < 0 else body.substr(0, at) + "\n\n" + note + body.substr(at)
	body = unscope(body, name)
	for leftover in ["CLAUDE_PLUGIN_ROOT", "$ARGUMENTS", "'''"]:
		if body.contains(leftover):
			return {"error": "the Gemini prompt would still contain %s" % leftover}
	return "description = %s\nprompt = '''\n%s\n'''\n" % [JSON.stringify(unscope(description, name)), body]
