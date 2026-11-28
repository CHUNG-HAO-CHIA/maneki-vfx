extends RefCounted

const T := preload("../lib/t.gd")
const Corpus := preload("../lib/corpus.gd")
const Fixture := preload("../lib/compat_fixture.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Compat := preload("../../addons/maneki_vfx/runtime/compat.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")

const REGENERATE := "godot --headless --path . --script res://tools/compat_corpus.gd -- <version> (only before the version is tagged)"


static func _each() -> Array:
	var out := []
	for v in Corpus.versions():
		var index = Corpus.read_json(Corpus.folder(v).path_join("corpus.json"))
		var snap = Corpus.read_json(Corpus.folder(v).path_join("catalog.json"))
		var look = Corpus.read_json(Corpus.folder(v).path_join("look.json"))
		if T.ok(index is Dictionary and snap is Dictionary and look is Dictionary, "tests/compat/%s has corpus.json, catalog.json and look.json" % v):
			out.append({"version": v, "index": index, "catalog": snap, "look": look, "dir": Corpus.folder(v)})
	return out


static func _on_disk(dir: String, rel: String, out: Array) -> void:
	for f in DirAccess.get_files_at(dir.path_join(rel)):
		if not f.ends_with(".import"):
			out.append(rel.path_join(f) if rel != "" else f)
	for d in DirAccess.get_directories_at(dir.path_join(rel)):
		_on_disk(dir, rel.path_join(d) if rel != "" else d, out)


static func _sources(c: Dictionary) -> Array:
	var out := []
	for f in c.index.files:
		out.append({"path": c.dir.path_join(f.path), "kind": f.kind, "rel": f.path, "with": f.get("with", "")})
	return out


static func test_there_is_a_corpus_for_the_current_release_line() -> void:
	var versions := Corpus.versions()
	if not T.ok(not versions.is_empty(), "tests/compat holds at least one release's corpus"):
		return
	var newest: String = versions[-1]
	T.ok(Compat.compare(newest, Vfx.VERSION) <= 0, "no corpus is newer than VERSION (%s vs %s)" % [newest, Vfx.VERSION])
	var v := Compat.parse_version(Vfx.VERSION)
	var line := versions.filter(func(x): return Compat.parse_version(x).slice(0, 2) == v.slice(0, 2))
	T.ok(not line.is_empty() or v[2] == 0, "the %d.%d line has its corpus" % [v[0], v[1]])


static func test_frozen_files_are_never_edited() -> void:
	for c in _each():
		var listed := {}
		for f in c.index.files:
			listed[f.path] = true
			var path: String = c.dir.path_join(f.path)
			if not T.ok(FileAccess.file_exists(path), "%s: %s is missing" % [c.version, f.path]):
				continue
			T.eq(FileAccess.get_sha256(path), f.sha256, "%s: %s is as frozen (files under tests/compat/<version>/ are never edited; %s)" % [c.version, f.path, REGENERATE])
		var found := []
		_on_disk(c.dir, "", found)
		for rel in found:
			T.ok(listed.has(rel) or rel in Corpus.META, "%s: %s is not in corpus.json" % [c.version, rel])


static func test_each_corpus_covers_its_release() -> void:
	for c in _each():
		var want := Corpus.entries(c.catalog)
		var have := Corpus.coverage(_sources(c), c.catalog)
		var missing := []
		for e in want:
			if not have.has(e):
				missing.append(e)
		T.ok(missing.is_empty(), "%s: the corpus uses every entry of its catalog; it misses %s" % [c.version, ", ".join(missing.slice(0, 12))])


static func test_the_catalog_keeps_every_name_and_default_of_each_release() -> void:
	for c in _each():
		var problems := Corpus.catalog_problems(c.catalog, Spec.catalog(), c.version)
		T.ok(problems.is_empty(), "%s: %s" % [c.version, "; ".join(problems)])


static func test_an_unrecorded_rename_or_default_change_is_caught() -> void:
	var versions := Corpus.versions()
	if not T.ok(not versions.is_empty(), "a corpus to test against"):
		return
	var v: String = versions[0]
	var snap = Corpus.read_json(Corpus.folder(v).path_join("catalog.json"))
	var bare := Fixture.copy()
	Fixture.rename_field(bare, "layers.burst", "turbulence", "churn")
	Fixture.change_hit_stop(bare)
	var problems := Corpus.catalog_problems(snap, bare, v)
	T.ok(problems.any(func(p): return p.contains("layers.burst.turbulence") and p.contains("compat.renames")), "a rename with no record is caught: %s" % T.show(problems))
	T.ok(problems.any(func(p): return p.contains("events.hit_stop.duration") and p.contains("compat.defaults")), "a changed default with no record is caught")
	var recorded := Fixture.copy()
	Fixture.release_030(recorded, Fixture.next_minor(v))
	T.eq(Corpus.catalog_problems(snap, recorded, v), [], "with both records, nothing is left to report")
	var chain := Fixture.copy()
	Fixture.rename_field(chain, "layers.burst", "drag", "slowdown")
	Fixture.add_rename(chain, {"in": "layers.burst", "old": "drag", "new": "damping", "since": "0.3.0"})
	Fixture.add_rename(chain, {"in": "layers.burst", "old": "damping", "new": "slowdown", "since": "0.4.0"})
	chain["layers"].erase("distortion")
	Fixture.add_rename(chain, {"in": "layers", "old": "distortion", "note": "a sprite with a distort node", "since": "0.3.0"})
	T.eq(Corpus.catalog_problems(snap, chain, v), [], "a rename chain, drag to damping to slowdown, and a removed layer type are records the corpus understands")
	var c: Dictionary = _each()[0]
	var with_hit := []
	for f in _sources(c):
		if f.kind == "effect" and Corpus.read_json(f.path).get("events", []).any(func(e): return e.get("type") == "hit_stop" and not e.has("duration")):
			with_hit.append(f)
	if not T.ok(not with_hit.is_empty(), "the corpus has an effect that leans on the hit_stop default"):
		return
	var f: Dictionary = with_hit[0]
	var was: float = c.look.durations[f.rel]
	Fixture.use(bare)
	var moved := Corpus.load_effect(f.path, Fixture.next_minor(v), v)
	Fixture.restore()
	Fixture.use(recorded)
	var kept := Corpus.load_effect(f.path, Fixture.next_minor(v), v)
	Fixture.restore()
	var p1 := Corpus.player(moved)
	var p2 := Corpus.player(kept)
	T.ok(Corpus.diff(Corpus.round_num(p1.duration()), was) != "", "without the record, %s plays longer (%s s, was %s s): the corpus catches it" % [f.rel.get_file(), str(p1.duration()), str(was)])
	T.ok(Corpus.diff(Corpus.round_num(p2.duration()), was) == "", "with it, migrating from %s keeps the old timing (%s s)" % [v, str(p2.duration())])
	p1.free()
	p2.free()


static func _only_rename_errors(errors: Array) -> bool:
	for e in errors:
		if not (str(e).contains(" was renamed ") or str(e).contains(" was removed ")):
			return false
	return true


static func _key(rel: String) -> String:
	return rel


static func test_every_corpus_file_loads_and_builds() -> void:
	for c in _each():
		var durations: Dictionary = c.look.get("durations", {})
		for f in _sources(c):
			match f.kind:
				"effect":
					var direct := Spec.load_file(f.path)
					T.ok(direct.ok or _only_rename_errors(direct.errors), "%s: %s loads as it is, or fails only on names past their grace period: %s" % [c.version, f.rel, T.show(direct.errors)])
					var loaded := Corpus.load_effect(f.path, Vfx.VERSION, c.version)
					if not T.ok(loaded.ok, "%s: %s loads through migration: %s" % [c.version, f.rel, T.show(loaded.errors)]):
						continue
					var p := Corpus.player(loaded)
					var total: float = Corpus.play_length(p)
					for i in 5:
						p.seek(total * i / 4.0)
					T.ok(p.core.layers.size() > 0 or loaded.spec.layers.all(func(l): return not l.get("enabled", true)), "%s: %s builds its layers" % [c.version, f.rel])
					if durations.has(f.rel) and Corpus.is_declared(c.version, f.rel).is_empty():
						T.ok(Corpus.diff(Corpus.round_num(total), durations[f.rel]) == "", "%s: %s plays for %s s, as it did (%s s); a change must be declared in tests/compat/look-changes.json" % [c.version, f.rel, str(Corpus.round_num(total)), str(durations[f.rel])])
					p.free()
				"style":
					var raw = Corpus.read_json(f.path)
					var st := Corpus.style_from(raw, f.path, Vfx.VERSION, c.version)
					T.ok(st.ok, "%s: %s loads: %s" % [c.version, f.rel, T.show(st.errors)])
				"manifest":
					if not T.ok(f.with != "", "%s: %s names an effect to check it with" % [c.version, f.rel]):
						continue
					var with_path: String = c.dir.path_join(f.with)
					var r := Spec.check(Corpus.read_json(with_path), with_path, {"manifest": f.path})
					T.ok(r.ok, "%s: %s loads: %s" % [c.version, f.rel, T.show(r.errors)])


static func test_each_release_builds_what_it_built() -> void:
	for c in _each():
		var effects: Dictionary = c.look.get("effects", {})
		var styles: Dictionary = c.look.get("styles", {})
		T.ok(not effects.is_empty(), "%s: look.json has effects to compare" % c.version)
		for rel in effects:
			if not Corpus.is_declared(c.version, rel).is_empty():
				continue
			var loaded := Corpus.load_effect(c.dir.path_join(rel), Vfx.VERSION, c.version)
			if not T.ok(loaded.ok, "%s: %s loads" % [c.version, rel]):
				continue
			var p := Corpus.player(loaded)
			var got := Corpus.look(p, c.look.get("times", Corpus.TIMES))
			p.free()
			var d := Corpus.diff(got, effects[rel])
			T.ok(d == "", "%s: %s builds differently: %s. If the change is meant, declare it in tests/compat/look-changes.json and name it in the changelog" % [c.version, rel, d])
		for rel in styles:
			if not Corpus.is_declared(c.version, rel).is_empty():
				continue
			var frozen: Dictionary = styles[rel]
			var copies := {"the copy %s" % rel: Corpus.style_from(Corpus.read_json(c.dir.path_join(rel)), c.dir.path_join(rel), Vfx.VERSION, c.version)}
			var name := Corpus.builtin_style(rel)
			if name != "":
				copies["the built-in style \"%s\"" % name] = Style.load_style(name)
			for which in copies:
				var st: Dictionary = copies[which]
				if not T.ok(st.ok, "%s: %s loads: %s" % [c.version, which, T.show(st.errors)]):
					continue
				var d := Corpus.diff(Corpus.style_values(st.style), frozen.get("values", {}))
				T.ok(d == "", "%s: %s holds other values: %s. If the change is meant, declare it in tests/compat/look-changes.json and name it in the changelog" % [c.version, which, d])
				for probe in frozen.get("probes", {}):
					var loaded := Corpus.load_effect(c.dir.path_join(probe), Vfx.VERSION, c.version, st)
					if not T.ok(loaded.ok, "%s: the probe %s loads" % [c.version, probe]):
						continue
					var p := Corpus.player(loaded)
					var got := Corpus.look(p, c.look.get("style_times", Corpus.STYLE_TIMES))
					p.free()
					d = Corpus.diff(got, frozen["probes"][probe])
					T.ok(d == "", "%s: %s builds %s differently: %s. If the change is meant, declare it in tests/compat/look-changes.json and name it in the changelog" % [c.version, which, probe, d])


static func test_declared_look_changes_are_complete() -> void:
	var data = Corpus.read_json(Corpus.CHANGES)
	if not T.ok(data is Dictionary and data.get("changes") is Array, "tests/compat/look-changes.json holds {\"changes\": [...]}"):
		return
	var versions := Corpus.versions()
	for ch in data["changes"]:
		var where := JSON.stringify(ch)
		if not T.ok(ch is Dictionary and ch.get("corpus") in versions, "%s names a corpus that exists" % where):
			continue
		var look = Corpus.read_json(Corpus.folder(ch["corpus"]).path_join("look.json"))
		var file: String = str(ch.get("file", ""))
		T.ok(look is Dictionary and (look.get("effects", {}).has(file) or look.get("styles", {}).has(file) or look.get("durations", {}).has(file)), "%s names a file in that corpus's look.json" % where)
		T.ok(Compat.compare(str(ch.get("since", "0.0.0")), ch["corpus"]) > 0, "%s: since is a release after the corpus" % where)
		T.ok(str(ch.get("why", "")).length() >= 10, "%s says why" % where)


static func test_the_look_set_covers_every_kind_of_layer_and_feature() -> void:
	var Tool = load("res://tools/compat_corpus.gd")
	var must := ["3d sustain", "3d backing", "3d keep_hue", "2d backing", "2d keep_hue", "3d leave_behind", "3d light", "3d decal", "3d screen", "3d screen_flash", "2d screen_flash", "3d trail", "2d trail", "3d span", "3d points", "event shake", "event hit_stop", "event cue"]
	for c in _each():
		var all := {}
		var looked := {}
		for f in c.index.files:
			if f.kind != "effect":
				continue
			var loaded := Corpus.load_effect(c.dir.path_join(f.path), Vfx.VERSION, c.version)
			if not loaded.ok:
				continue
			for k in Tool.look_keys(loaded.spec):
				all[k] = true
				if c.look.get("effects", {}).has(f.path):
					looked[k] = true
		var missing := []
		for k in all:
			if not looked.has(k):
				missing.append(k)
		T.eq(missing, [], "%s: every kind of layer, flash mode, event and feature in the corpus is in the look set" % c.version)
		for k in must:
			T.ok(looked.has(k), "%s: the look set has a %s" % [c.version, k])
		for rel in c.look.get("styles", {}):
			var probes: Dictionary = c.look.styles[rel].get("probes", {})
			T.ok(probes.size() >= 2 and not c.look.styles[rel].get("values", {}).is_empty(), "%s: %s keeps its values and two probes" % [c.version, rel])
			for probe in probes:
				var first: Dictionary = probes[probe]["samples"][0]
				T.ok(Vector2(first["shake"][0], first["shake"][1]).length() > 0.0, "%s: %s on %s samples a shake" % [c.version, rel, probe])
				T.ok(float(first["layers"].get("flash", {}).get("params", {}).get("u_amount", 0.0)) > 0.0, "%s: %s on %s samples a screen flash" % [c.version, rel, probe])
