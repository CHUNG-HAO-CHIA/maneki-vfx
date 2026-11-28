extends RefCounted

const T := preload("../lib/t.gd")

const DIR := "user://mvfx_tests/install_project"
const ADDON := "res://addons/maneki_vfx"
const PROJECT := """; Engine configuration file.
; It's best edited using the editor UI and not directly,
; since the parameters that go here are not all obvious.

config_version=5

[application]

config/name="install scratch"
"""


static func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for f in DirAccess.get_files_at(from):
		if f.ends_with(".gd") or f.ends_with(".cfg") or f.ends_with(".gdshaderinc") or f.ends_with(".gdshader"):
			DirAccess.copy_absolute(ProjectSettings.globalize_path(from.path_join(f)), to.path_join(f))


static func _remove_tree(path: String) -> void:
	for sub in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(sub))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


static func _fresh_project(text: String) -> String:
	var dir := ProjectSettings.globalize_path(DIR)
	if DirAccess.dir_exists_absolute(dir):
		_remove_tree(dir)
	var addon := dir.path_join("addons/maneki_vfx")
	_copy(ADDON, addon)
	_copy(ADDON.path_join("runtime"), addon.path_join("runtime"))
	_copy(ADDON.path_join("runtime/shaders"), addon.path_join("runtime/shaders"))
	DirAccess.make_dir_recursive_absolute(addon.path_join("tools"))
	DirAccess.copy_absolute(ProjectSettings.globalize_path(ADDON.path_join("tools/install.gd")), addon.path_join("tools/install.gd"))
	var f := FileAccess.open(dir.path_join("project.godot"), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return dir


static func _install(dir: String, flags: Array = []) -> Dictionary:
	var args := ["--headless", "--path", dir, "--script", "res://addons/maneki_vfx/tools/install.gd"]
	if not flags.is_empty():
		args.append("--")
		args.append_array(flags)
	var out := []
	var code := OS.execute(OS.get_executable_path(), args, out, true)
	return {"code": code, "out": "\n".join(out), "project": FileAccess.get_file_as_string(dir.path_join("project.godot"))}


static func test_install_on_a_scratch_project() -> void:
	var dir := _fresh_project(PROJECT)
	var first := _install(dir)
	T.eq(first.code, 0, "install exits 0 (%s)" % first.out)
	var text: String = first.project
	T.ok(text.begins_with(PROJECT.strip_edges(false, true)), "every line it had stays as it was")
	T.ok(text.contains("[editor_plugins]\n\nenabled=PackedStringArray(\"res://addons/maneki_vfx/plugin.cfg\")"), "the plugin is enabled: %s" % text)
	T.ok(text.contains("[autoload]\n\nManekiVfx=\"*res://addons/maneki_vfx/maneki_vfx.gd\""), "the autoload is registered")
	T.eq(FileAccess.get_file_as_string(dir.path_join("project.godot.maneki-vfx.bak")), PROJECT, "the file as it was is kept beside it")
	T.ok(first.out.contains("backup: ") and first.out.contains("changed: [editor_plugins]") and first.out.contains("changed: [autoload]"), "and each change is printed")
	var again := _install(dir)
	T.eq(again.code, 0, "a second run exits 0")
	T.eq(again.project, text, "and changes nothing")
	T.ok(again.out.contains("nothing to change") and not again.out.contains("backup: "), "says so, and writes no backup")


static func test_install_refuses_an_option_it_does_not_know() -> void:
	var dir := _fresh_project(PROJECT)
	var r := _install(dir, ["--hdr2d"])
	T.eq(r.code, 2, "an unknown option exits 2")
	T.ok(r.out.contains("unknown option --hdr2d") and r.out.contains("usage:"), "naming it, with the usage: %s" % r.out)
	T.eq(r.project, PROJECT, "and project.godot is not touched")
	T.ok(not FileAccess.file_exists(dir.path_join("project.godot.maneki-vfx.bak")), "nor backed up")
	var hdr := _install(dir, ["--hdr-2d"])
	T.eq(hdr.code, 0, "--hdr-2d is known")
	T.ok(hdr.project.contains("[rendering]\n\nviewport/hdr_2d=true"), "and turns 2D HDR on: %s" % hdr.project)


static func test_install_keeps_windows_line_ends() -> void:
	var dir := _fresh_project(PROJECT.replace("\n", "\r\n"))
	var r := _install(dir)
	T.eq(r.code, 0, "install exits 0")
	var lines: PackedStringArray = r.project.split("\n")
	var bare := Array(lines.slice(0, lines.size() - 1)).filter(func(l: String) -> bool: return not l.ends_with("\r"))
	T.eq(bare, [], "every line it writes ends in \\r\\n, as the file's own do")
	T.ok(r.project.contains("ManekiVfx=\"*res://addons/maneki_vfx/maneki_vfx.gd\"\r\n"), "the autoload line too")
