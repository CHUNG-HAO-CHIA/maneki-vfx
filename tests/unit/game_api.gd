extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")
const Preview := preload("../../addons/maneki_vfx/tools/preview.gd")
const LogCatcher := preload("../lib/log_catcher.gd")

const EXAMPLES_DIR := "res://addons/maneki_vfx/examples"


static func test_spawn_with_no_parent_returns_null_and_leaves_no_node() -> void:
	T.allow_engine_errors()
	var before := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var log = LogCatcher.start()
	var p := Vfx.spawn(Fx.FIXTURE_3D, null)
	log.stop()
	T.ok(p == null, "spawn() under a null parent returns null")
	T.eq(Performance.get_monitor(Performance.OBJECT_NODE_COUNT), before, "and builds no node that would leak")
	T.ok(Array(log.errors).any(func(e: String) -> bool: return e.contains("parent is null")), "and says why (%s)" % T.show(log.errors))


static func test_spawn_places_the_player_at_each_kind_of_at() -> void:
	var host3 := Node3D.new()
	var host2 := Node2D.new()
	Fx.root().add_child(host3)
	Fx.root().add_child(host2)
	var p := Vfx.spawn(Fx.FIXTURE_3D, host3, Vector3(1, 2, 3))
	T.eq(p.position, Vector3(1, 2, 3), "a Vector3 places a 3D effect")
	var xf := Transform3D(Basis(Vector3.UP, 0.5), Vector3(4, 0, 0))
	p = Vfx.spawn(Fx.FIXTURE_3D, host3, xf)
	T.ok(p.transform.is_equal_approx(xf), "a Transform3D places and turns a 3D effect")
	p = Vfx.spawn(Fx.FIXTURE_2D, host2, Vector2(10, 20))
	T.eq(p.position, Vector2(10, 20), "a Vector2 places a 2D effect")
	var xf2 := Transform2D(0.25, Vector2(5, 6))
	p = Vfx.spawn(Fx.FIXTURE_2D, host2, xf2)
	T.ok(p.transform.is_equal_approx(xf2), "a Transform2D places and turns a 2D effect")
	T.ok(p.autofree, "a one-shot effect frees itself when it ends")
	host3.free()
	host2.free()


static func test_spawn_warns_when_at_does_not_fit_the_effect() -> void:
	var host := Node3D.new()
	Fx.root().add_child(host)
	var log = LogCatcher.start()
	var p := Vfx.spawn(Fx.FIXTURE_3D, host, Vector2(1, 2))
	var q := Vfx.spawn(Fx.FIXTURE_3D, host, "here")
	log.stop()
	T.ok(p != null and q != null, "the effect still plays")
	T.eq(p.position, Vector3.ZERO, "at the parent's origin")
	T.eq(log.warnings.size(), 2, "with a warning for each wrong at (%s)" % T.show(log.warnings))
	T.ok(log.warnings.size() > 0 and log.warnings[0].contains("Vector3 or Transform3D"), "naming what a 3D effect takes")
	host.free()


static func test_create_returns_null_for_a_spec_with_errors() -> void:
	T.allow_engine_errors()
	var path := Fx.temp_file("api_bad.vfx.json", "{\"format\": \"maneki-vfx/0\", \"space\": \"3d\", \"duration\": 1, \"layers\": [{\"type\": \"nope\"}]}")
	var log = LogCatcher.start()
	var p := Vfx.create(path)
	log.stop()
	T.ok(p == null, "create() returns null")
	T.ok(log.errors.size() > 0 and log.errors[0].contains(path), "and pushes the errors, each naming the file (%s)" % T.show(log.errors))


static func test_the_picker_lists_every_example_in_every_folder() -> void:
	var listed := Preview.list_examples(EXAMPLES_DIR)
	var on_disk := []
	var dirs := [EXAMPLES_DIR]
	while not dirs.is_empty():
		var d: String = dirs.pop_back()
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".vfx.json"):
				on_disk.append(d.path_join(f))
		for sub in DirAccess.get_directories_at(d):
			dirs.append(d.path_join(sub))
	var paths := listed.map(func(e: Dictionary) -> String: return e.path)
	on_disk.sort()
	paths.sort()
	T.eq(paths, on_disk, "every example on disk is listed once")
	T.ok(listed.size() > 6, "subfolders included (%d)" % listed.size())
	var groups := []
	for e in listed:
		if groups.is_empty() or groups[-1] != e.group:
			groups.append(e.group)
	T.eq(groups[0], "", "the top folder's own examples come first")
	var sorted := groups.slice(1)
	sorted.sort()
	T.eq(groups.slice(1), sorted, "then each folder, in order, each once")
	T.ok("styles/ink" in groups and "combat" in groups, "a folder inside a folder is a group of its own (%s)" % T.show(groups))


static func test_check_builds_no_node() -> void:
	var path := "res://addons/maneki_vfx/examples/impact_3d.vfx.json"
	var before := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i in 200:
		var r := Vfx.check(path)
		if i == 0:
			T.ok(r.ok and r.errors.is_empty() and r.spec.get("space") == "3d", "check returns the checked spec")
			T.ok(not r.has("player"), "and no player")
	T.eq(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), before, "200 checks leave no node behind")
	var bad := Vfx.check("res://tests/fixtures/no_such_effect.vfx.json")
	T.ok(not bad.ok and not bad.errors.is_empty() and not bad.has("player"), "a missing file: errors, no player")


static func test_a_loaded_player_is_the_callers_to_free() -> void:
	var path := "res://addons/maneki_vfx/examples/impact_3d.vfx.json"
	var before := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i in 20:
		var r := Vfx.load_effect(path)
		r.player.free()
	T.eq(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), before, "load_effect then free leaves nothing")
