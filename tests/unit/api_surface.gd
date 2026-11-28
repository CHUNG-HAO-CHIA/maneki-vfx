extends RefCounted

const T := preload("../lib/t.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")
const Player3D := preload("../../addons/maneki_vfx/runtime/player_3d.gd")
const Player2D := preload("../../addons/maneki_vfx/runtime/player_2d.gd")

const GAME_API := {"check": 2, "load_effect": 2, "create": 2, "spawn": 4, "warm_up": 3, "apply_glow": 2, "clear_cache": 1}
const GAME_SETTINGS := ["flash_scale", "shake_scale"]
const GAME_OPTIONS := ["style", "seed", "cache"]
const GAME_CONSTANTS := ["VERSION"]
const LOADED_KEYS := ["ok", "errors", "warnings", "godot_only", "player"]
const PLAYER_METHODS := {
	"play": 1, "stop": 0, "seek": 1, "is_playing": 0, "time": 0, "duration": 0, "spec": 0, "bind_skeleton": 1,
	"bind_anchor": 3, "unbind": 0, "set_point": 3, "bind_point": 3, "release": 0, "set_loops": 1, "hold_for": 1,
	"is_held": 0,
}
const PLAYER_PROPERTIES := ["speed", "autofree", "drive_camera", "cull"]
const PLAYER_SIGNALS := {"finished": 0, "hit_stop": 1, "shake": 2, "cue": 1, "sustain_started": 0, "released": 0}
const PLAYER_OPTIONS := ["loops", "hold"]
const SCRIPTS := {
	"validate.sh": ["--style", "--manifest", "--project"],
	"render.sh": ["--out", "--style", "--frame", "--size", "--cols", "--tile", "--strip-at", "--frames-dir", "--manifest", "--anchors", "--live", "--project", "--reference", "--reference-crop", "--reference-hit", "--reference-shot", "--reference-start", "--reference-duration", "--reference-frames"],
	"movie.sh": ["--out", "--style", "--manifest", "--project"],
	"gallery.sh": ["--styles", "--out", "--only", "--force", "--project"],
	"read-clip.sh": ["--out", "--strip", "--crop", "--hit", "--shot", "--start", "--duration", "--project"],
	"read-picture.sh": ["--out", "--crop", "--zoom", "--frame", "--name", "--style", "--project"],
	"check.sh": ["--project"],
	"install-addon.sh": ["--project", "--from", "--update", "--force", "--allow-downgrade", "--pin", "--unpin", "--hdr-2d"],
	"migrate.sh": ["--check", "--write", "--from", "--project"],
	"godot.sh": ["--project"],
	"project.sh": ["--project"],
}
const SOURCED := ["lib.sh"]
const COMMANDS := ["vfx-new", "vfx-restyle"]
const SCRIPTS_DIR := "res://skills/maneki-vfx/scripts/"
const PROMISE := "res://docs/versioning.md"
const HELD := "res://addons/maneki_vfx/examples/energy/held_beam_3d.vfx.json"
const PLAIN := "res://addons/maneki_vfx/examples/slash_3d.vfx.json"


static func _methods(script) -> Dictionary:
	var out := {}
	for m in script.get_script_method_list():
		out[m["name"]] = m["args"].size()
	return out


static func test_the_game_api_of_0_2_0_is_all_there() -> void:
	var script: Script = load("res://addons/maneki_vfx/maneki_vfx.gd")
	var have := _methods(script)
	for name in GAME_API:
		T.ok(have.has(name), "ManekiVfx.%s exists (docs/versioning.md covers it)" % name)
		if have.has(name):
			T.ok(have[name] >= GAME_API[name], "ManekiVfx.%s still takes %d arguments" % [name, GAME_API[name]])
	for name in GAME_CONSTANTS:
		T.ok(script.get_script_constant_map().has(name), "ManekiVfx.%s exists" % name)
	for name in GAME_SETTINGS:
		var was = script.get(name)
		if not T.ok(was is float, "ManekiVfx.%s is a setting (got %s)" % [name, str(was)]):
			continue
		script.set(name, 0.5)
		T.near(script.get(name), 0.5, "ManekiVfx.%s takes a value" % name)
		script.set(name, was)
	var r := Vfx.load_effect(PLAIN)
	for key in LOADED_KEYS:
		T.ok(r.has(key), "load_effect's result has \"%s\"" % key)
	if r.get("player") != null:
		r.player.free()


static func test_every_spawn_option_of_0_2_0_still_works() -> void:
	var plain := Vfx.load_effect(PLAIN)
	var styled := Vfx.load_effect(PLAIN, {"style": "pixel_art"})
	var seeded := Vfx.load_effect(PLAIN, {"seed": 7})
	var fresh := Vfx.load_effect(PLAIN, {"cache": false})
	var looped := Vfx.load_effect(HELD, {"loops": 2})
	var held := Vfx.load_effect(HELD, {"hold": 1.0})
	var all := [plain, styled, seeded, fresh, looped, held]
	for r in all:
		if not T.ok(r.ok, "the probes load: %s" % T.show(r.errors)):
			return
	T.ok(styled.player.core.style != plain.player.core.style, "style: another style")
	T.eq(seeded.player.get_meta("mvfx_seed", 0), 7, "seed: the particle seed")
	T.ok(not is_same(fresh.spec, plain.spec), "cache false: the file is read again")
	T.ok(not looped.player.is_held() and looped.player.duration() < INF, "loops: a planned end")
	T.ok(not held.player.is_held() and held.player.duration() < INF, "hold: a planned release")
	for r in all:
		r.player.free()
	T.eq(GAME_OPTIONS + PLAYER_OPTIONS, ["style", "seed", "cache", "loops", "hold"], "every promised option is probed above")


static func test_the_player_api_of_0_2_0_is_all_there() -> void:
	for script in [Player3D, Player2D]:
		var methods := _methods(script)
		var props := {}
		for p in script.get_script_property_list():
			props[p["name"]] = true
		var signals := {}
		for s in script.get_script_signal_list():
			signals[s["name"]] = s["args"].size()
		var which: String = script.resource_path.get_file()
		for m in PLAYER_METHODS:
			if T.ok(methods.has(m), "%s has %s()" % [which, m]):
				T.ok(methods[m] >= PLAYER_METHODS[m], "%s's %s() still takes %d arguments" % [which, m, PLAYER_METHODS[m]])
		for p in PLAYER_PROPERTIES:
			T.ok(props.has(p), "%s has the property %s" % [which, p])
		for s in PLAYER_SIGNALS:
			if T.ok(signals.has(s), "%s has the signal %s" % [which, s]):
				T.eq(signals[s], PLAYER_SIGNALS[s], "%s's signal %s still passes %d arguments" % [which, s, PLAYER_SIGNALS[s]])


static func _usage_flags(text: String) -> Array:
	var usage := text.substr(0, text.find("about=")) if text.contains("about=") else text.left(600)
	var re := RegEx.create_from_string("--[a-z0-9][a-z0-9-]*")
	var out := []
	for m in re.search_all(usage):
		if not (m.get_string() in out):
			out.append(m.get_string())
	out.sort()
	return out


static func test_every_script_and_flag_of_0_2_0_is_all_there() -> void:
	for name in SCRIPTS:
		var text := FileAccess.get_file_as_string(SCRIPTS_DIR + name)
		if not T.ok(text != "", "skills/maneki-vfx/scripts/%s exists" % name):
			continue
		var flags := _usage_flags(text)
		for flag in SCRIPTS[name]:
			T.ok(flag in flags, "%s's usage still lists %s" % [name, flag])


static func test_the_list_is_every_script_and_flag_there_is() -> void:
	var found := []
	for f in DirAccess.get_files_at(SCRIPTS_DIR):
		if f.ends_with(".sh") and not (f in SOURCED):
			found.append(f)
	found.sort()
	var listed: Array = SCRIPTS.keys()
	listed.sort()
	T.eq(listed, found, "every script in skills/maneki-vfx/scripts/ is in the promised list, and nothing else (add a new one to SCRIPTS)")
	for name in SCRIPTS:
		var want: Array = SCRIPTS[name].duplicate()
		want.sort()
		T.eq(_usage_flags(FileAccess.get_file_as_string(SCRIPTS_DIR + name)), want, "%s: the promised flags are the ones its usage lists (add a new flag to SCRIPTS)" % name)


static func _promise_section() -> String:
	var text := FileAccess.get_file_as_string(PROMISE)
	var start := text.find("## What the promise covers")
	var end := text.find("\nNot covered", start)
	if start < 0 or end < 0:
		return ""
	return text.substr(start, end - start)


static func _bullet(section: String, lead: String) -> String:
	var start := section.find("- " + lead)
	if start < 0:
		return ""
	var end := section.find("\n- ", start + 2)
	return section.substr(start, (end if end >= 0 else section.length()) - start)


static func _ticked(text: String) -> Array:
	var re := RegEx.create_from_string("`([^`]+)`")
	var out := []
	for m in re.search_all(text):
		var name := m.get_string(1).trim_prefix("ManekiVfx.")
		if not (name in out):
			out.append(name)
	out.sort()
	return out


static func test_the_list_is_what_docs_versioning_md_promises() -> void:
	var section := _promise_section()
	if not T.ok(section != "", "docs/versioning.md has \"What the promise covers\" and \"Not covered\""):
		return
	var listed: Array = GAME_API.keys() + GAME_SETTINGS + GAME_OPTIONS + GAME_CONSTANTS + LOADED_KEYS + PLAYER_METHODS.keys() + PLAYER_PROPERTIES + PLAYER_SIGNALS.keys() + PLAYER_OPTIONS
	listed.sort()
	T.eq(_ticked(_bullet(section, "The game API:")), listed, "the game and player API in docs/versioning.md and the list in tests/unit/api_surface.gd agree")
	var commands := []
	for name in _ticked(_bullet(section, "The plugin's name")):
		if name.begins_with("/maneki-vfx:"):
			commands.append(name.trim_prefix("/maneki-vfx:"))
	T.eq(commands, COMMANDS, "the commands docs/versioning.md promises are the ones listed")
	T.ok(_bullet(section, "The scripts in `skills/maneki-vfx/scripts/`").contains("the flags their `-h` lists"), "docs/versioning.md still promises every script's flags, which the list holds")
	var on_disk := []
	for f in DirAccess.get_files_at("res://commands"):
		if f.ends_with(".md"):
			on_disk.append(f.get_basename())
	on_disk.sort()
	T.eq(on_disk, COMMANDS, "every command in commands/ is listed")


static func test_the_plugin_and_its_commands_keep_their_names() -> void:
	var plugin = JSON.parse_string(FileAccess.get_file_as_string("res://.claude-plugin/plugin.json"))
	T.eq(plugin.get("name") if plugin is Dictionary else null, "maneki-vfx", "the plugin is still called maneki-vfx")
	for c in COMMANDS:
		T.ok(FileAccess.file_exists("res://commands/%s.md" % c), "the command /maneki-vfx:%s exists" % c)
