extends RefCounted

const T := preload("../lib/t.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")
const GenAgents := preload("../../tools/gen_agents.gd")


static func test_agent_files_are_current() -> void:
	var code := GenAgents.run(PackedStringArray(["--check"]))
	T.eq(code, 0, "tools/gen_agents.gd --check (1 = a file is stale: run the generator; its lines above say which)")


static func test_gemini_extension_matches_the_plugin() -> void:
	var gemini = JSON.parse_string(FileAccess.get_file_as_string("res://gemini-extension.json"))
	if not T.ok(gemini is Dictionary, "gemini-extension.json is a JSON object"):
		return
	T.eq(gemini.get("name", ""), "maneki-vfx", "the extension's name")
	T.eq(gemini.get("version", ""), Vfx.VERSION, "the extension's version vs VERSION")
	T.ok(FileAccess.file_exists("res://skills/maneki-vfx/SKILL.md"), "the extension's skills/ folder holds the skill")


static func test_each_command_has_a_gemini_twin() -> void:
	for f in DirAccess.get_files_at("res://commands"):
		if f.ends_with(".md"):
			var toml := "res://commands/%s.toml" % f.get_basename()
			T.ok(FileAccess.file_exists(toml), "%s exists for commands/%s" % [toml, f])
			var text := FileAccess.get_file_as_string(toml)
			T.ok(text.contains("{{args}}"), "%s passes the user's words with {{args}}" % toml)
			T.ok(not text.contains("CLAUDE_PLUGIN_ROOT") and not text.contains("/maneki-vfx:"), "%s has no Claude Code paths or names" % toml)
