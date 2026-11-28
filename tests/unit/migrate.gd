extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Fixture := preload("../lib/compat_fixture.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Migrate := preload("../../addons/maneki_vfx/tools/migrate.gd")
const Compat := preload("../../addons/maneki_vfx/runtime/compat.gd")

const OLD := """{
    "format": "maneki-vfx/0",
    "space": "3d", "duration": 1.2,
    "layers": [
        { "type": "burst", "id": "sparks", "turbulence": 4,
          "count": 12 },
        {
            "comment": "keep  this   spacing",
            "type": "burst",
            "turbulence": 2.50
        }
    ],
    "events": [ { "type": "hit_stop", "at": 0.1 } ]
}
"""

const NEW := """{
    "format": "maneki-vfx/0",
    "space": "3d", "duration": 1.2,
    "layers": [
        { "type": "burst", "id": "sparks", "churn": 4,
          "count": 12 },
        {
            "comment": "keep  this   spacing",
            "type": "burst",
            "churn": 2.50
        }
    ],
    "events": [ { "type": "hit_stop", "at": 0.1, "duration": 0.06 } ]
}
"""


static func _cat_030() -> Dictionary:
	var cat := Fixture.copy()
	Fixture.release_030(cat)
	return cat


static func test_it_renames_and_pins_defaults_and_keeps_everything_else() -> void:
	var r := Migrate.migrate_text(OLD, "effect", _cat_030(), "0.3.0", "0.2.0")
	T.ok(r.errors.is_empty(), "no errors: %s" % T.show(r.errors))
	T.eq(r.text, NEW, "only the old names change, plus the pinned default; spacing, number spelling and key order stay")
	T.eq(r.edits, 3, "three edits")
	var again := Migrate.migrate_text(r.text, "effect", _cat_030(), "0.3.0", "0.2.0")
	T.eq(again.text, r.text, "a second run changes nothing")
	T.eq(again.edits, 0, "and finds nothing to do")


static func test_windows_line_ends_survive() -> void:
	var crlf := OLD.replace("\n", "\r\n")
	var r := Migrate.migrate_text(crlf, "effect", _cat_030(), "0.3.0", "0.2.0")
	T.eq(r.text, NEW.replace("\n", "\r\n"), "CRLF stays CRLF")


static func test_a_format_bump_moves_or_writes_the_tag() -> void:
	var cat := Fixture.copy()
	Fixture.rename_field(cat, "layers.burst", "turbulence", "churn")
	Fixture.two_formats(cat, [{"in": "layers.burst", "old": "turbulence", "new": "churn"}])
	var tagged := Migrate.migrate_text("{\n  \"format\": \"maneki-vfx/0\",\n  \"space\": \"3d\", \"duration\": 1,\n  \"layers\": [{\"type\": \"burst\", \"turbulence\": 1}]\n}\n", "effect", cat, "1.0.0")
	T.eq(tagged.text, "{\n  \"format\": \"maneki-vfx/1\",\n  \"space\": \"3d\", \"duration\": 1,\n  \"layers\": [{\"type\": \"burst\", \"churn\": 1}]\n}\n", "the tag moves forward with the format's renames")
	var bare := Migrate.migrate_text("{\n\t\"space\": \"2d\",\n\t\"duration\": 1,\n\t\"layers\": [{\"type\": \"burst\"}]\n}", "effect", cat, "1.0.0")
	T.eq(bare.text, "{\n\t\"format\": \"maneki-vfx/1\",\n\t\"space\": \"2d\",\n\t\"duration\": 1,\n\t\"layers\": [{\"type\": \"burst\"}]\n}", "a file with no tag gets one, indented like its first key")
	var style := Migrate.migrate_text("{ \"name\": \"house\" }", "style", cat, "1.0.0")
	T.eq(style.text, "{ \"format\": \"maneki-vfx/1\", \"name\": \"house\" }", "style files take the tag too")
	var newer := Migrate.migrate_text("{\"format\": \"maneki-vfx/2\"}", "effect", cat, "1.0.0")
	T.ok(not newer.errors.is_empty() and newer.errors[0].contains("needs maneki-vfx 2.0"), "a newer file is refused, not rewritten: %s" % T.show(newer.errors))


static func test_removals_take_their_comma_with_them() -> void:
	var cat := Fixture.copy()
	cat["preview"].erase("live")
	Fixture.add_rename(cat, {"in": "preview", "old": "live", "since": "0.3.0"})
	var cases := {
		"{\"space\": \"3d\", \"duration\": 1, \"layers\": [], \"preview\": {\"live\": true, \"extent\": 2}}": "{\"space\": \"3d\", \"duration\": 1, \"layers\": [], \"preview\": {\"extent\": 2}}",
		"{\"space\": \"3d\", \"duration\": 1, \"layers\": [], \"preview\": {\"extent\": 2, \"live\": true}}": "{\"space\": \"3d\", \"duration\": 1, \"layers\": [], \"preview\": {\"extent\": 2}}",
		"{\"space\": \"3d\", \"duration\": 1, \"layers\": [], \"preview\": {\n  \"live\": true\n}}": "{\"space\": \"3d\", \"duration\": 1, \"layers\": [], \"preview\": {\n  \n}}",
	}
	for before in cases:
		var r := Migrate.migrate_text(before, "effect", cat, "0.3.0")
		T.eq(r.text, cases[before], "removing a member keeps valid JSON: %s" % before)


static func _cat_rule() -> Dictionary:
	var cat := Fixture.copy()
	Fixture.old_style_rule(cat, "0.2.0", "0.2.0")
	return cat


static func test_a_conflict_is_left_for_a_hand_edit() -> void:
	var r := Migrate.migrate_text("{\"name\": \"x\", \"rules\": {\"color_cap\": 3, \"max_colors\": 4}}", "style", _cat_rule())
	T.eq(r.conflicts, 1, "both names: a conflict")
	T.eq(r.text, "{\"name\": \"x\", \"rules\": {\"color_cap\": 3, \"max_colors\": 4}}", "and the file is left as it is")


static func test_folders_skip_the_addon_hidden_and_ignored_folders() -> void:
	var root := ProjectSettings.globalize_path(Fx.TEMP_DIR).path_join("migrate_walk")
	for d in ["vfx/styles", ".maneki-vfx/backup/x", "addons/maneki_vfx/catalog", "ignored", "vfx/old"]:
		DirAccess.make_dir_recursive_absolute(root.path_join(d))
	for f in ["vfx/a.vfx.json", "vfx/styles/house.json", "vfx/assets.json", ".maneki-vfx/backup/x/b.vfx.json", "addons/maneki_vfx/c.vfx.json", "ignored/d.vfx.json", "vfx/old/e.vfx.json"]:
		var h := FileAccess.open(root.path_join(f), FileAccess.WRITE)
		h.store_string("{}")
		h.close()
	for f in ["addons/maneki_vfx/maneki_vfx.gd", "addons/maneki_vfx/catalog/catalog.json", "ignored/.gdignore"]:
		FileAccess.open(root.path_join(f), FileAccess.WRITE).close()
	var found := []
	Migrate._collect(root, found, true)
	var names := found.map(func(p): return p.trim_prefix(root + "/"))
	T.eq(names, ["vfx/a.vfx.json", "vfx/assets.json", "vfx/old/e.vfx.json", "vfx/styles/house.json"], "the project's own files, in a stable order")


static func test_what_kind_of_file_it_is() -> void:
	var dir := ProjectSettings.globalize_path(Fx.TEMP_DIR)
	var cases := {
		"k1.vfx.json": ["{}", "effect"], "assets.json": ["{\"assets\": {}}", "manifest"],
		"house.json": ["{\"name\": \"h\", \"rules\": {\"max_colors\": 2}}", "style"],
		"k2.motion.json": ["{}", ""], "package.json": ["{\"name\": \"x\", \"version\": \"1\"}", ""],
		"catalog.json": [FileAccess.get_file_as_string(Spec.CATALOG_PATH), ""],
	}
	for name in cases:
		var p := dir.path_join(name)
		var h := FileAccess.open(p, FileAccess.WRITE)
		h.store_string(cases[name][0])
		h.close()
		T.eq(Migrate.kind_of(p, Spec.catalog()), cases[name][1], "%s is read as %s" % [name, cases[name][1] if cases[name][1] != "" else "not ours"])


static func _run(args: Array) -> Dictionary:
	var out := []
	var all := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://addons/maneki_vfx/tools/migrate.gd", "--"]
	all.append_array(args)
	var code := OS.execute(OS.get_executable_path(), all, out, true)
	return {"code": code, "out": "\n".join(out)}


static func _said_all() -> String:
	return "\n".join(Migrate.said.map(func(l): return str(l)))


static func test_the_command_line() -> void:
	var path := ProjectSettings.globalize_path(Fx.temp_file("migrate_cli_style.json", "{\n  \"name\": \"house\",\n  \"rules\": { \"color_cap\": 4 }\n}\n"))
	Fixture.use(_cat_rule())
	Migrate.said.clear()
	T.eq(Migrate.run(PackedStringArray([path])), 0, "a dry run exits 0 (%s)" % _said_all())
	T.ok(_said_all().contains("rules.color_cap: renamed \"color_cap\" to \"max_colors\"") and _said_all().contains("nothing written"), "and prints the change: %s" % _said_all())
	T.ok(FileAccess.get_file_as_string(path).contains("color_cap"), "without writing it")
	T.eq(Migrate.run(PackedStringArray([path, "--check"])), 1, "--check exits 1 when a file would change")
	Migrate.said.clear()
	T.eq(Migrate.run(PackedStringArray([path, "--write"])), 0, "--write exits 0 (%s)" % _said_all())
	T.eq(FileAccess.get_file_as_string(path), "{\n  \"name\": \"house\",\n  \"rules\": { \"max_colors\": 4 }\n}\n", "and rewrites only the name")
	T.eq(Migrate.run(PackedStringArray([path, "--check"])), 0, "then --check passes")
	Fixture.restore()
	var after := _run([path, "--check"])
	T.eq(after.code, 0, "run by Godot from the command line, --check passes on a current file (%s)" % after.out)
	T.ok(after.out.contains("nothing to change"), "and says so")
	var both := _run([path, "--check", "--write"])
	T.eq(both.code, 2, "--check with --write is refused")
	var bad := _run([path, "--from", "soon"])
	T.eq(bad.code, 2, "--from needs a version")


static func _project_with(record: String) -> String:
	var dir := ProjectSettings.globalize_path(Fx.TEMP_DIR).path_join("migrate_record")
	DirAccess.make_dir_recursive_absolute(dir.path_join("vfx"))
	DirAccess.make_dir_recursive_absolute(dir.path_join("addons"))
	var h := FileAccess.open(dir.path_join("vfx/old.vfx.json"), FileAccess.WRITE)
	h.store_string(OLD)
	h.close()
	var rec := dir.path_join("addons/maneki_vfx.updated-from")
	if record == "":
		DirAccess.remove_absolute(rec)
	else:
		h = FileAccess.open(rec, FileAccess.WRITE)
		h.store_string(record + "\n")
		h.close()
	Compat.updated_from_path = rec
	Migrate.project_root = dir
	Migrate.said.clear()
	return dir


static func _done_with_project() -> void:
	Compat.updated_from_path = Compat.UPDATED_FROM
	Migrate.project_root = "res://"
	Fixture.restore()


static func _said(phrase: String) -> bool:
	for line in Migrate.said:
		if str(line).contains(phrase):
			return true
	return false


static func test_write_without_from_is_refused_when_a_default_changed() -> void:
	Fixture.use(_cat_030())
	var dir := _project_with("")
	T.eq(Migrate.run(PackedStringArray([dir, "--write"])), 2, "--write with no --from and no record is refused")
	T.ok(_said("events.hit_stop.duration (since 0.3.0)") and _said("Pass --from <version>"), "naming the changed default and asking for --from: %s" % T.show(Migrate.said))
	T.eq(FileAccess.get_file_as_string(dir.path_join("vfx/old.vfx.json")), OLD, "and writing nothing")
	Migrate.said.clear()
	T.eq(Migrate.run(PackedStringArray([dir, "--check"])), 1, "--check still runs, and finds the rename")
	T.ok(_said("without --from this check cannot see the files that rely on the old values"), "with a note about the defaults: %s" % T.show(Migrate.said))
	Migrate.said.clear()
	T.eq(Migrate.run(PackedStringArray([dir, "--write", "--from", "0.3.0"])), 0, "--from the new release writes only the renames")
	T.ok(not FileAccess.get_file_as_string(dir.path_join("vfx/old.vfx.json")).contains("0.06"), "and no old default")
	_done_with_project()


static func test_the_recorded_release_is_the_default_from_until_the_whole_project_is_migrated() -> void:
	Fixture.use(_cat_030())
	var dir := _project_with("0.2.0")
	var file := dir.path_join("vfx/old.vfx.json")
	T.eq(Migrate.run(PackedStringArray([file, "--write"])), 0, "one file, --write with no --from")
	T.ok(_said("--from 0.2.0, the release this project's addon was updated from"), "takes --from from the record: %s" % T.show(Migrate.said))
	T.eq(FileAccess.get_file_as_string(file), NEW, "and writes the old default, as the installer's own command does")
	T.ok(FileAccess.file_exists(Compat.updated_from_path) and _said("stays until migrate.sh --write runs on the whole project"), "one file is not the whole project, so the record stays")
	T.ok(Compat.fix_advice(Spec.catalog()).contains("it takes --from 0.2.0"), "and the validator's advice names it: %s" % Compat.fix_advice(Spec.catalog()))
	Migrate.said.clear()
	T.eq(Migrate.run(PackedStringArray([dir, "--write"])), 0, "the whole project, --write with no --from")
	T.ok(not FileAccess.file_exists(Compat.updated_from_path), "removes the record")
	T.ok(_said("removed addons/maneki_vfx.updated-from"), "and says so: %s" % T.show(Migrate.said))
	T.ok(Compat.fix_advice(Spec.catalog()).contains("--from <the release the file was written for>"), "then the advice asks for the release: %s" % Compat.fix_advice(Spec.catalog()))
	_done_with_project()
	T.eq(Compat.fix_advice(Spec.catalog()), Compat.FIX, "a catalog with no changed default needs no --from")


static func test_a_byte_order_mark_is_kept() -> void:
	var path := ProjectSettings.globalize_path(Fx.TEMP_DIR).path_join("bom_style.json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(PackedByteArray([0xEF, 0xBB, 0xBF]))
	f.store_string("{\r\n  \"name\": \"house\",\r\n  \"rules\": { \"color_cap\": 4 }\r\n}\r\n")
	f.close()
	Fixture.use(_cat_rule())
	Migrate.said.clear()
	T.eq(Migrate.run(PackedStringArray([path, "--write"])), 0, "--write exits 0 (%s)" % _said_all())
	var bytes := FileAccess.get_file_as_bytes(path)
	T.eq(bytes.slice(0, 3), PackedByteArray([0xEF, 0xBB, 0xBF]), "the byte order mark is still first")
	T.eq(bytes.slice(3).get_string_from_utf8(), "{\r\n  \"name\": \"house\",\r\n  \"rules\": { \"max_colors\": 4 }\r\n}\r\n", "and only the name changed, line ends kept")
	T.eq(Migrate.run(PackedStringArray([path, "--check"])), 0, "a second look finds nothing")
	Fixture.restore()
