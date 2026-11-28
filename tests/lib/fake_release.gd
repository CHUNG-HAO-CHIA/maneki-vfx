extends SceneTree

const Fixture := preload("compat_fixture.gd")

const USAGE := "usage: godot --headless --path <repo> --script res://tests/lib/fake_release.gd -- <out folder> <version>"
const ADDON := "res://addons/maneki_vfx"


func _initialize() -> void:
	quit(run(OS.get_cmdline_user_args()))


static func run(argv: PackedStringArray) -> int:
	if argv.size() != 2:
		printerr(USAGE)
		return 2
	var out := argv[0]
	var version := argv[1]
	var addon := out.path_join("addons/maneki_vfx")
	_copy_tree(ProjectSettings.globalize_path(ADDON), addon)
	var cat := Fixture.copy()
	Fixture.release_030(cat, version)
	_write(addon.path_join("catalog/catalog.json"), JSON.stringify(cat, "  ", false) + "\n")
	var script := FileAccess.get_file_as_string(addon.path_join("maneki_vfx.gd"))
	_write(addon.path_join("maneki_vfx.gd"), RegEx.create_from_string("const VERSION := \"[^\"]*\"").sub(script, "const VERSION := \"%s\"" % version))
	var cfg := FileAccess.get_file_as_string(addon.path_join("plugin.cfg"))
	_write(addon.path_join("plugin.cfg"), RegEx.create_from_string("version=\"[^\"]*\"").sub(cfg, "version=\"%s\"" % version))
	_copy_tree(ProjectSettings.globalize_path("res://skills/maneki-vfx"), out.path_join("skills/maneki-vfx"))
	var source := FileAccess.get_file_as_string(out.path_join("skills/maneki-vfx/SOURCE")).split("\n")
	_write(out.path_join("skills/maneki-vfx/SOURCE"), "%s\nv%s\n" % [source[0], version])
	var log := FileAccess.get_file_as_string("res://CHANGELOG.md")
	var section := "## [%s] - 2026-12-01\n\n### Breaking\n\n- The burst field `turbulence` is now `churn`. The old name works, with a warning, until the next minor release; `scripts/migrate.sh --write` renames it.\n- A `hit_stop` holds 0.08 s by default, not 0.06 s. `scripts/migrate.sh --write --from <your old release>` keeps 0.06 s in your files.\n\n" % version
	_write(out.path_join("CHANGELOG.md"), log.replace("## [Unreleased]\n\n", "## [Unreleased]\n\n" + section))
	print("fake_release: wrote maneki-vfx %s to %s" % [version, out])
	return 0


static func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


static func _copy_tree(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for f in DirAccess.get_files_at(from):
		if not f.ends_with(".import"):
			DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for d in DirAccess.get_directories_at(from):
		_copy_tree(from.path_join(d), to.path_join(d))
