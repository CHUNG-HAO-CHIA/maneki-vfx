extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")

const SPEC_DIRS := ["res://addons/maneki_vfx/examples", "res://tests/fixtures"]
const STYLE_DIR := "res://addons/maneki_vfx/styles"


static func _files(dir_path: String, suffix: String, recursive: bool = false) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(suffix):
			out.append(dir_path.path_join(f))
	if recursive:
		for sub in dir.get_directories():
			out.append_array(_files(dir_path.path_join(sub), suffix, true))
	out.sort()
	return out


static func spec_files() -> PackedStringArray:
	var out := PackedStringArray()
	for d in SPEC_DIRS:
		out.append_array(_files(d, ".vfx.json", true))
	return out


static func test_every_spec_validates() -> void:
	var files := spec_files()
	T.ok(files.size() >= 2, "found the fixtures (%d spec files)" % files.size())
	for path in files:
		var r := Spec.load_file(path)
		T.ok(r.ok and r.errors.is_empty(), "%s: %s" % [path.get_file(), T.show(r.errors)])


static func test_every_style_checks() -> void:
	var files := _files(STYLE_DIR, ".json")
	for path in files:
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not T.ok(parsed is Dictionary, "%s is a JSON object" % path.get_file()):
			continue
		var r := Style.check(parsed, path)
		T.ok(r.ok, "%s: %s" % [path.get_file(), T.show(r.errors)])
		T.ok(Style.load_style(path.get_file().get_basename()).ok, "%s loads by its built-in name" % path.get_file())


static func test_documented_style_names_exist() -> void:
	var doc: String = Spec.catalog()["effect"]["style"]["doc"]
	var m := RegEx.create_from_string("built-in name \\(([^)]*)\\)").search(doc)
	if not T.ok(m != null, "catalog effect.style.doc lists the built-in names"):
		return
	var have := Style.builtin_names()
	for name in m.get_string(1).split(","):
		var n := name.strip_edges()
		T.ok(n in have, "the catalog names the built-in style \"%s\", but styles/%s.json does not exist (have: %s)" % [n, n, ", ".join(have)])


static func test_every_spec_plays_with_every_style() -> void:
	var styles: Array = [""]
	styles.append_array(Array(Style.builtin_names()))
	for path in spec_files():
		for s in styles:
			var opts := {} if s == "" else {"style": s}
			var p := Fx.player_from_file(path, opts)
			if p == null:
				continue
			var total: float = p.duration()
			for i in 9:
				p.seek(total * i / 8.0)
			T.ok(p.core.layers.size() > 0, "%s with style %s built its layers" % [path.get_file(), s if s != "" else "(none)"])
			p.free()


static func test_every_example_survives_being_copied_into_a_game() -> void:
	var dir := Fx.TEMP_DIR + "/copied/vfx"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var examples := _files("res://addons/maneki_vfx/examples", ".vfx.json", true)
	T.ok(examples.size() >= 60, "found the examples (%d)" % examples.size())
	for path in examples:
		var copy := dir.path_join(path.get_file())
		var f := FileAccess.open(copy, FileAccess.WRITE)
		f.store_string(FileAccess.get_file_as_string(path))
		f.close()
		var r := Spec.load_file(copy)
		T.ok(r.ok, "%s copied to %s: %s" % [path.trim_prefix("res://addons/maneki_vfx/examples/"), dir, T.show(r.errors)])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(copy))
