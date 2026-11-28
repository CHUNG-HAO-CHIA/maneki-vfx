extends RefCounted

const T := preload("../lib/t.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")
const GenReference := preload("../../addons/maneki_vfx/tools/gen_reference.gd")


static func _read(path: String) -> String:
	var text := FileAccess.get_file_as_string(path)
	T.ok(text != "", "%s reads" % path)
	return text


static func _first(pattern: String, text: String) -> String:
	var found := RegEx.create_from_string(pattern).search(text)
	return found.get_string(1) if found != null else "(none)"


static func test_plugin_version_matches_the_runtime() -> void:
	var cfg := ConfigFile.new()
	if not T.ok(cfg.load("res://addons/maneki_vfx/plugin.cfg") == OK, "plugin.cfg loads"):
		return
	T.eq(cfg.get_value("plugin", "version", "(none)"), Vfx.VERSION, "plugin.cfg's version vs maneki_vfx.gd VERSION")
	T.eq(cfg.get_value("plugin", "script", "(none)"), "plugin.gd", "plugin.cfg names its script")
	T.ok(FileAccess.file_exists("res://addons/maneki_vfx/plugin.gd"), "and the script exists")


static func test_every_copy_of_the_version_matches_the_runtime() -> void:
	var want := Vfx.VERSION
	var plugin = JSON.parse_string(_read("res://.claude-plugin/plugin.json"))
	var plugin_version = plugin.get("version", "(none)") if plugin is Dictionary else "(not JSON)"
	T.eq(plugin_version, want, ".claude-plugin/plugin.json's version vs VERSION")
	var source := _read("res://skills/maneki-vfx/SOURCE").split("\n")
	var tag := source[1].strip_edges() if source.size() > 1 else "(none)"
	T.eq(tag, "v" + want, "line 2 of skills/maneki-vfx/SOURCE vs v + VERSION")
	var page := _first("class=\"ver[^\"]*\">v([^<]+)<", _read("res://docs/index.html"))
	T.eq(page, want, "the version shown on docs/index.html vs VERSION")
	var changelog := _first("(?m)^## \\[(\\d+\\.\\d+\\.\\d+)\\]", _read("res://CHANGELOG.md"))
	T.eq(changelog, want, "the newest release in CHANGELOG.md vs VERSION")
	var front := _first("(?s)\\A---\\n(.*?)\\n---", _read("res://skills/maneki-vfx/SKILL.md"))
	var skill := _first("(?m)^\\s+version:\\s*\"?([^\"\\s]+)", front)
	if skill != "(none)":
		T.eq(skill, want, "metadata.version in SKILL.md vs VERSION")


static func test_the_addon_carries_the_license() -> void:
	var license := _read("res://LICENSE")
	T.ok(license == _read("res://addons/maneki_vfx/LICENSE"), "addons/maneki_vfx/LICENSE is a copy of LICENSE")


static func test_generated_reference_is_current() -> void:
	var code := GenReference.run(PackedStringArray(["--check"]))
	T.eq(code, 0, "gen_reference.gd --check (1 = a file is stale: run the generator; its lines above say which)")
