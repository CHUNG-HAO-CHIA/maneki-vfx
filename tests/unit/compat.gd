extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Fixture := preload("../lib/compat_fixture.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Compat := preload("../../addons/maneki_vfx/runtime/compat.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")
const Migrate := preload("../../addons/maneki_vfx/tools/migrate.gd")


static func _burst(extra: Dictionary = {}) -> Dictionary:
	var l := {"type": "burst", "count": 8}
	l.merge(extra, true)
	return l


static func _mentions(list: Array, words: Array) -> int:
	var n := 0
	for line in list:
		var hit := true
		for w in words:
			if not str(line).contains(w):
				hit = false
		if hit:
			n += 1
	return n


static func test_an_old_style_rule_past_its_grace_is_an_error_that_names_the_new_one() -> void:
	var cat := Fixture.copy()
	Fixture.old_style_rule(cat, Vfx.VERSION, Vfx.VERSION)
	Fixture.use(cat)
	var r := Style.check({"name": "house", "rules": {"color_cap": 4}})
	Fixture.restore()
	T.ok(not r.ok, "a style with the old name does not load once error_from is reached")
	T.eq(_mentions(r.errors, ["style.rules.color_cap", "\"max_colors\"", "migrate.sh --write"]), 1, "one error naming the new field and the fix: %s" % T.show(r.errors))
	T.eq(r.errors.size(), 1, "and no second unknown-field error for the same key")
	T.ok(r.style.rules.has("max_colors") and not r.style.rules.has("color_cap"), "the rule is read under its new name")


static func test_the_catalog_records_no_rename_yet() -> void:
	T.eq(Compat.renames(Spec.catalog()), [], "0.2.0 is the first release, so nothing has been renamed: a record is added only for a name a release had")


static func test_a_rename_in_its_grace_period_loads_with_one_warning() -> void:
	var cat := Fixture.copy()
	Fixture.release_030(cat, Vfx.VERSION)
	Fixture.use(cat)
	var r := Fx.check(Fx.spec("3d", [_burst({"turbulence": 4}), _burst({"id": "b", "turbulence": 2})]))
	Fixture.restore()
	T.no_errors(r, "a spec with the old name still loads")
	var hits: Array = r.warnings.filter(func(w): return str(w).contains("\"turbulence\" was renamed \"churn\""))
	T.eq(hits.size(), 1, "one warning for the rename, however many layers use it: %s" % T.show(r.warnings))
	if hits.size() == 1:
		T.ok(hits[0].contains("layers[0].turbulence") and hits[0].contains("layers[1].turbulence"), "it names every place: %s" % hits[0])
		T.ok(hits[0].contains("until %s" % Fixture.next_minor(Vfx.VERSION)) and hits[0].contains("migrate.sh --write"), "when it stops working and how to fix the file: %s" % hits[0])
	T.eq(r.spec.layers[0].get("churn"), 4.0, "the value is read under the new name")
	T.ok(not r.spec.layers[0].has("turbulence"), "and the old name is gone from the checked spec")


static func test_a_rename_past_its_grace_period_is_an_error_that_names_the_new_field() -> void:
	var cat := Fixture.copy()
	Fixture.rename_field(cat, "layers.burst", "turbulence", "churn")
	Fixture.add_rename(cat, {"in": "layers.burst", "old": "turbulence", "new": "churn", "since": "0.1.0"})
	Fixture.use(cat)
	var r := Fx.check(Fx.spec("3d", [_burst({"turbulence": 4})]))
	Fixture.restore()
	T.ok(not r.ok, "past the grace period the old name fails")
	T.eq(r.errors.size(), 1, "with one error: %s" % T.show(r.errors))
	T.has_error(r, "layers[0].turbulence", "Write \"churn\"", "the error names the new field")


static func test_grace_ends_at_error_from_or_the_next_minor() -> void:
	T.eq(Compat.error_from({"since": "0.3.0"}), "0.4.0", "before 1.0 a rename works until the next minor")
	T.eq(Compat.error_from({"since": "1.2.0"}), "2.0.0", "from 1.0 on, until the next major")
	T.eq(Compat.error_from({"since": "0.3.0", "error_from": "0.5.0"}), "0.5.0", "error_from overrides it")
	T.eq(Compat.level({"since": "0.3.0"}, "0.3.4"), "warning", "a patch of the same minor still warns")
	T.eq(Compat.level({"since": "0.3.0"}, "0.4.0"), "error", "the next minor errors")
	T.eq(Compat.level({"since": "0.2.0", "error_from": "0.2.0"}, "0.2.0"), "error", "a record whose error_from is its own release is an error from then on")


static func test_kinds_options_removals_and_conflicts() -> void:
	var cat := Fixture.copy()
	cat["layers"]["card"] = cat["layers"]["sprite"]
	cat["layers"].erase("sprite")
	cat["nodes"]["ripple"] = cat["nodes"]["noise"]
	cat["nodes"].erase("noise")
	var shapes: Array = cat["layers"]["burst"]["fields"]["emit_shape"]["options"]
	shapes[shapes.find("ring")] = "hoop"
	cat["preview"].erase("live")
	for r in [
		{"in": "layers", "old": "sprite", "new": "card", "since": Vfx.VERSION},
		{"in": "nodes", "old": "noise", "new": "ripple", "since": Vfx.VERSION},
		{"in": "layers.burst", "field": "emit_shape", "old": "ring", "new": "hoop", "since": Vfx.VERSION},
		{"in": "preview", "old": "live", "since": Vfx.VERSION, "note": "bind the skeleton in the previewer instead"},
	]:
		Fixture.add_rename(cat, r)
	Fixture.use(cat)
	var raw := Fx.spec("3d", [
		{"type": "sprite", "material": {"nodes": [{"op": "noise", "id": "n"}]}},
		_burst({"emit_shape": "ring"}),
	], {"preview": {"live": true}})
	var r := Fx.check(raw)
	Fixture.restore()
	T.no_errors(r, "old kind names, options and a removed field still load in their grace period")
	T.eq(r.spec.layers[0].type, "card", "the layer type is read under its new name")
	T.eq(r.spec.layers[0].material.nodes[0].op, "ripple", "so is the node op")
	T.eq(r.spec.layers[1].emit_shape, "hoop", "and the enum option")
	T.ok(not r.spec.preview.has("live"), "the removed field is dropped")
	T.eq(_mentions(r.warnings, ["\"sprite\" was renamed \"card\""]), 1, "a warning for the kind")
	T.eq(_mentions(r.warnings, ["\"noise\" was renamed \"ripple\""]), 1, "for the op")
	T.eq(_mentions(r.warnings, ["layers[1].emit_shape", "\"ring\" was renamed \"hoop\""]), 1, "for the option")
	T.eq(_mentions(r.warnings, ["preview.live", "was removed", "bind the skeleton"]), 1, "and for the removal, with its note")
	T.eq(raw.layers[0].type, "sprite", "the caller's own dictionary is left as it was")


static func test_old_and_new_name_together_keep_the_new_one() -> void:
	var cat := Fixture.copy()
	Fixture.release_030(cat, Vfx.VERSION)
	Fixture.use(cat)
	var r := Fx.check(Fx.spec("3d", [_burst({"turbulence": 4, "churn": 2})]))
	Fixture.restore()
	T.no_errors(r, "both names in grace: it loads")
	T.eq(r.spec.layers[0].churn, 2.0, "the new name wins")
	T.eq(_mentions(r.warnings, ["layers[0].turbulence", "both set", "by hand"]), 1, "and the warning says to delete the old one: %s" % T.show(r.warnings))


static func test_style_files_and_manifests_take_renames_and_a_format_tag() -> void:
	var cat := Fixture.copy()
	Fixture.rename_field(cat, "style_rules", "max_layers", "layer_limit")
	Fixture.rename_field(cat, "asset_manifest.asset", "tiles", "tiling")
	Fixture.add_rename(cat, {"in": "style_rules", "old": "max_layers", "new": "layer_limit", "since": Vfx.VERSION})
	Fixture.add_rename(cat, {"in": "asset_manifest.asset", "old": "tiles", "new": "tiling", "since": Vfx.VERSION})
	Fixture.use(cat)
	var st := Style.check({"format": "maneki-vfx/0", "name": "house", "rules": {"max_layers": 6}})
	var manifest := Fx.temp_file("compat_assets.json", JSON.stringify({"format": "maneki-vfx/0", "assets": {"white": {"path": "white.png", "tiles": "none"}}}))
	Fx.texture_path()
	var r := Spec.check(Fx.spec("3d", [Fx.sprite()]), Fx.TEMP_DIR + "/x.vfx.json", {"manifest": manifest})
	Fixture.restore()
	T.ok(st.ok, "a style with a format tag and an old name loads: %s" % T.show(st.errors))
	T.eq(st.style.rules.get("layer_limit"), 6, "under the new name")
	T.eq(_mentions(st.warnings, ["style.rules.max_layers", "\"layer_limit\""]), 1, "with a warning")
	T.no_errors(r, "a manifest with a format tag and an old name loads")
	T.eq(_mentions(r.warnings, ["assets.white.tiles", "\"tiling\""]), 1, "with a warning naming the manifest field: %s" % T.show(r.warnings))
	T.eq(r.spec._assets.white.get("tiling"), "none", "read under the new name")


static func test_an_older_format_is_upgraded_in_memory_with_a_note() -> void:
	var cat := Fixture.copy()
	Fixture.rename_field(cat, "layers.burst", "turbulence", "churn")
	Fixture.two_formats(cat, [{"in": "layers.burst", "old": "turbulence", "new": "churn"}])
	Fixture.use(cat)
	var tagged := Fx.check(Fx.spec("3d", [_burst({"turbulence": 3})]))
	var bare := Fx.spec("3d", [_burst({"turbulence": 3})])
	bare.erase("format")
	var untagged := Fx.check(bare)
	var current := Fx.check(Fx.spec("3d", [_burst({"churn": 3})], {"format": "maneki-vfx/1"}))
	var stale := Fx.check(Fx.spec("3d", [_burst({"turbulence": 3})], {"format": "maneki-vfx/1"}))
	Fixture.restore()
	T.no_errors(tagged, "a maneki-vfx/0 file loads in an addon that writes maneki-vfx/1")
	T.eq(tagged.spec.layers[0].get("churn"), 3.0, "upgraded in memory")
	T.eq(_mentions(tagged.warnings, ["format: the file is \"maneki-vfx/0\"", "\"maneki-vfx/1\"", "layers[0].turbulence", "migrate.sh --write"]), 1, "with one note that says how to convert it: %s" % T.show(tagged.warnings))
	T.no_errors(untagged, "a file with no tag is maneki-vfx/0, and is upgraded the same way")
	T.eq(_mentions(untagged.warnings, ["has no format tag"]), 1, "saying so")
	T.no_errors(current, "a maneki-vfx/1 file loads as it is")
	T.ok(current.warnings.filter(func(w): return str(w).contains("format")).is_empty(), "with no note")
	T.has_error(stale, "layers[0].turbulence", "unknown field", "a format's own renames apply only to files of the format before it")


static func test_a_newer_format_says_which_release_reads_it() -> void:
	var r := Fx.check(Fx.spec("3d", [Fx.sprite()], {"format": "maneki-vfx/1"}))
	T.ok(not r.ok, "this addon does not read maneki-vfx/1")
	T.eq(r.errors.size(), 1, "and stops at that one error: %s" % T.show(r.errors))
	T.has_error(r, "format", "needs maneki-vfx 1.0 or later", "it names the release that reads it")
	T.has_error(r, "format", "install-addon.sh --update", "and how to update")
	var cat := Fixture.copy()
	Fixture.two_formats(cat, [])
	Fixture.use(cat)
	var two := Fx.check(Fx.spec("3d", [Fx.sprite()], {"format": "maneki-vfx/2"}))
	Fixture.restore()
	T.has_error(two, "format", "needs maneki-vfx 2.0 or later", "format N needs maneki-vfx N.0")
	var other := Fx.check(Fx.spec("3d", [Fx.sprite()], {"format": "maneki-motion/0"}))
	T.has_error(other, "format", "not a maneki-vfx format", "another file's tag is named as such")


static func test_pinned_defaults_keep_an_old_file_building_as_it_did() -> void:
	var cat := Fixture.copy()
	Fixture.release_030(cat)
	var raw := Fx.spec("3d", [Fx.sprite()], {"events": [{"type": "hit_stop", "at": 0.1}, {"type": "hit_stop", "at": 0.5, "duration": 0.2}]})
	var p := Compat.plan(raw, "effect", cat, "0.3.0", "", "0.2.0")
	T.eq(p.data.events[0].get("duration"), 0.06, "a file written for 0.2.0 gets the old default written into it")
	T.eq(p.data.events[1].duration, 0.2, "a value the file sets is kept")
	var inserts: Array = p.changes.filter(func(c): return c.op == "insert")
	T.eq(inserts.size(), 1, "one change")
	if inserts.size() == 1:
		T.ok(Compat.describe(inserts[0]).contains("before maneki-vfx 0.3.0 (it is 0.08 now)"), "described with both values: %s" % Compat.describe(inserts[0]))
	var later := Compat.plan(raw, "effect", cat, "0.3.0", "", "0.3.0")
	T.ok(later.changes.is_empty(), "a file written for 0.3.0 needs nothing")
	T.ok(Compat.plan(raw, "effect", cat, "0.3.0").changes.is_empty(), "and without --from nothing is pinned")


static func test_current_files_are_left_alone() -> void:
	var files := preload("files.gd").spec_files()
	var touched := []
	for path in files:
		var raw = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not (raw is Dictionary):
			continue
		var p := Compat.plan(raw, "effect", Spec.catalog())
		if not p.changes.is_empty() or not p.errors.is_empty() or not p.warnings.is_empty():
			touched.append(path.get_file())
	T.ok(touched.is_empty(), "no example or fixture uses an old name or format: %s" % ", ".join(touched))
	var raw := Fx.spec("3d", [Fx.sprite()])
	var ctx := {"cat": Spec.catalog(), "errors": [], "warnings": []}
	T.ok(is_same(Compat.upgrade(raw, "effect", ctx), raw), "a current file is passed through untouched")


static func table_problems(cat: Dictionary) -> Array:
	var out := []
	var formats := Compat.formats(cat)
	if formats[-1]["format"] != cat["format"]:
		out.append("the last format listed is not the one the catalog writes")
	var seen := {}
	for f in formats:
		if Compat.format_number(f["format"]) < 0 or seen.has(f["format"]):
			out.append("format %s is not maneki-vfx/<n> listed once" % f["format"])
		seen[f["format"]] = true
	var list := Compat.renames(cat)
	for r in list:
		var where := "compat.renames %s" % JSON.stringify(r)
		if Compat.parse_version(str(r.get("since", ""))) == [0, 0, 0]:
			out.append("%s: since is not a version" % where)
		var end := Compat.follow(list, r)
		if end.is_empty():
			out.append("%s: the chain of renames comes back to the old name" % where)
			continue
		if Compat.KINDS.has(r["in"]) and not r.has("field"):
			if cat[r["in"]].has(r["old"]):
				out.append("%s: the old kind name is still in the catalog" % where)
			if end.has("new") and not cat[r["in"]].has(end["new"]):
				out.append("%s: the new kind \"%s\" is not in the catalog" % [where, end["new"]])
			continue
		var defs := Compat._group_defs(r["in"], cat)
		if defs.is_empty():
			out.append("%s: \"%s\" is not a group of fields in the catalog" % [where, r["in"]])
			continue
		if r.has("field"):
			var options: Array = defs.get(r["field"], {}).get("options", [])
			if r["old"] in options or (end.has("new") and not (end["new"] in options)):
				out.append("%s: the old option is still there, or the new one is not" % where)
		else:
			if defs.has(r["old"]):
				out.append("%s: the old name is still in %s" % [where, r["in"]])
			if end.has("new") and not defs.has(end["new"]):
				out.append("%s: the new name \"%s\" is not in %s" % [where, end["new"], r["in"]])
	for d in Compat.defaults_changed(cat):
		var defs := Compat._group_defs(d["in"], cat)
		if not (defs.get(d["field"]) is Dictionary and defs[d["field"]].has("default")):
			out.append("compat.defaults %s names no field with a default" % JSON.stringify(d))
	return out


static func test_the_compat_table_is_sound() -> void:
	var cat := Spec.catalog()
	T.eq(table_problems(cat), [], "the catalog's compat table")
	T.eq(Compat.current_format(cat), Spec.FORMAT, "the last format is the one spec.gd stamps")
	var broken := Fixture.copy()
	Fixture.add_rename(broken, {"in": "layers.burst", "old": "drag2", "new": "nowhere", "since": "0.3.0"})
	T.ok(table_problems(broken).any(func(p): return p.contains("the new name \"nowhere\" is not in layers.burst")), "a rename to a name that is not there is caught")
	T.ok(table_problems(_chain_catalog()).is_empty(), "a chain of renames, a to b to c, is sound: %s" % T.show(table_problems(_chain_catalog())))
	T.ok(table_problems(_removed_kind_catalog()).is_empty(), "a removed layer type is sound: %s" % T.show(table_problems(_removed_kind_catalog())))


static func _chain_catalog(first: String = "0.3.0", second: String = "0.4.0") -> Dictionary:
	var cat := Fixture.copy()
	Fixture.rename_field(cat, "layers.burst", "drag", "slowdown")
	Fixture.add_rename(cat, {"in": "layers.burst", "old": "drag", "new": "damping", "since": first})
	Fixture.add_rename(cat, {"in": "layers.burst", "old": "damping", "new": "slowdown", "since": second})
	return cat


static func _removed_kind_catalog(since: String = "0.3.0") -> Dictionary:
	var cat := Fixture.copy()
	cat["layers"].erase("distortion")
	Fixture.add_rename(cat, {"in": "layers", "old": "distortion", "note": "draw it with a sprite and a distort node", "since": since})
	return cat


static func test_a_rename_chain_goes_straight_to_the_newest_name() -> void:
	Fixture.use(_chain_catalog(Vfx.VERSION, Vfx.VERSION))
	var r := Fx.check(Fx.spec("3d", [_burst({"drag": 2}), _burst({"id": "b", "damping": 1})]))
	Fixture.restore()
	T.no_errors(r, "a file with either old name loads in one pass")
	T.eq([r.spec.layers[0].get("slowdown"), r.spec.layers[1].get("slowdown")], [2.0, 1.0], "both are read as the newest name")
	T.eq(_mentions(r.warnings, ["layers[0].drag", "\"drag\" was renamed \"damping\"", "then \"slowdown\""]), 1, "the warning names each step: %s" % T.show(r.warnings))
	T.eq(_mentions(r.warnings, ["layers[1].damping", "\"damping\" was renamed \"slowdown\""]), 1, "and the middle name goes to the newest too")
	var old := "{\"space\": \"3d\", \"layers\": [{\"type\": \"burst\", \"drag\": 2}]}"
	var m := Migrate.migrate_text(old, "effect", _chain_catalog(), "0.4.0")
	T.eq(m.text, "{\"space\": \"3d\", \"layers\": [{\"type\": \"burst\", \"slowdown\": 2}]}", "migrate.sh renames it in one run")
	T.eq(Migrate.migrate_text(m.text, "effect", _chain_catalog(), "0.4.0").edits, 0, "and a second run changes nothing")
	Fixture.use(_chain_catalog("0.1.0", "0.1.5"))
	var late := Fx.check(Fx.spec("3d", [_burst({"drag": 2})]))
	Fixture.restore()
	T.has_error(late, "layers[0].drag", "write \"slowdown\"", "past its grace, the error names the newest name")


static func test_a_removed_layer_type_is_left_out_with_its_note_then_fails() -> void:
	var raw := Fx.spec("3d", [Fx.sprite({"id": "core"}), {"type": "distortion", "id": "warp", "material": {}}, Fx.sprite({"id": "rim"})])
	Fixture.use(_removed_kind_catalog(Vfx.VERSION))
	var r := Fx.check(raw)
	Fixture.restore()
	T.no_errors(r, "during its grace the file loads")
	T.eq(r.spec.layers.map(func(l): return l["id"]), ["core", "rim"], "without the removed layer")
	T.eq(_mentions(r.warnings, ["layers[1]", "\"distortion\" was removed", "draw it with a sprite and a distort node", "it is left out until"]), 1, "with one warning that gives the note: %s" % T.show(r.warnings))
	Fixture.use(_removed_kind_catalog("0.1.0"))
	var late := Fx.check(raw)
	Fixture.restore()
	T.has_error(late, "layers[1]", "draw it with a sprite and a distort node", "past its grace it is an error that gives the note")
	var text := "{\n  \"space\": \"3d\",\n  \"layers\": [\n    {\"type\": \"sprite\", \"id\": \"core\", \"material\": {}},\n    {\"type\": \"distortion\", \"id\": \"warp\", \"material\": {}},\n    {\"type\": \"sprite\", \"id\": \"rim\", \"material\": {}}\n  ]\n}\n"
	var m := Migrate.migrate_text(text, "effect", _removed_kind_catalog(), "0.3.0")
	T.eq(m.text, "{\n  \"space\": \"3d\",\n  \"layers\": [\n    {\"type\": \"sprite\", \"id\": \"core\", \"material\": {}},\n    {\"type\": \"sprite\", \"id\": \"rim\", \"material\": {}}\n  ]\n}\n", "migrate.sh deletes the layer and keeps the rest as written")
	var last := Migrate.migrate_text(text.replace("\"rim\", \"material\": {}}", "\"rim\", \"material\": {}}").replace("    {\"type\": \"distortion\", \"id\": \"warp\", \"material\": {}},\n", "").replace("\"rim\", \"material\": {}}\n", "\"rim\", \"material\": {}},\n    {\"type\": \"distortion\", \"material\": {}}\n"), "effect", _removed_kind_catalog(), "0.3.0")
	T.ok(last.errors.is_empty() and not last.text.contains("distortion") and JSON.parse_string(last.text) is Dictionary, "the last layer too, with its comma: %s" % last.text)
	var shape := Fixture.copy()
	shape["meshes"].erase("strip")
	Fixture.add_rename(shape, {"in": "meshes", "old": "strip", "note": "use a quad", "since": Vfx.VERSION})
	Fixture.use(shape)
	var mesh := Fx.check(Fx.spec("3d", [{"type": "mesh_shell", "mesh": {"shape": "strip"}, "material": {}}]))
	Fixture.restore()
	T.has_error(mesh, "layers[0].mesh.shape", "use a quad", "a removed mesh shape cannot be left out, so it is an error that gives the note")
