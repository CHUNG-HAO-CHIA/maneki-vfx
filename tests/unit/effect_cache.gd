extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Files := preload("files.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Cache := preload("../../addons/maneki_vfx/runtime/effect_cache.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")
const Player3D := preload("../../addons/maneki_vfx/runtime/player_3d.gd")
const Player2D := preload("../../addons/maneki_vfx/runtime/player_2d.gd")


static func _uncached(path: String) -> Node:
	var r := Spec.load_file(path)
	var style := Style.load_style(r.spec.get("style", ""), r.spec.get("_dir", ""))
	var p: Node = Player3D.new() if r.spec["space"] == "3d" else Player2D.new()
	p.setup(r.spec, style.style)
	Fx.root().add_child(p)
	return p


static func _view(player: Node) -> Dictionary:
	var out := Fx.snapshot(player, false)
	for layer in player.core.layers:
		var mat := Fx.layer_material(layer)
		if mat == null:
			continue
		var entry: Dictionary = out[layer.def["id"]]
		entry["code"] = mat.shader.code
		var images := {}
		for u in mat.shader.get_shader_uniform_list():
			var v = mat.get_shader_parameter(u["name"])
			if v is Texture2D and v.get_image() != null:
				images[u["name"]] = v.get_image().get_data()
		entry["images"] = images
		var mm = layer.get("multimesh")
		if mm is MultiMesh:
			entry["instances"] = mm.instance_count
			entry["particle_mesh"] = mm.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		elif layer.node is MeshInstance3D or layer.node is MeshInstance2D:
			var mesh: Mesh = layer.node.mesh
			if mesh != null and mesh.get_surface_count() > 0:
				entry["mesh"] = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return out


static func test_a_second_load_shares_the_checked_spec_and_the_build() -> void:
	Cache.clear()
	var path := "res://addons/maneki_vfx/examples/slash_3d.vfx.json"
	var a := Vfx.load_effect(path)
	var b := Vfx.load_effect(path)
	if not T.ok(a.ok and b.ok, "the example loads twice"):
		return
	T.ok(is_same(a.spec, b.spec), "the second load is the checked spec of the first")
	Fx.root().add_child(a.player)
	Fx.root().add_child(b.player)
	var la = a.player.core.layers[0]
	var lb = b.player.core.layers[0]
	T.ok(is_same(la.binding.compiled, lb.binding.compiled), "and its compiled material")
	T.ok(not is_same(la.binding.material, lb.binding.material), "with a material of each copy's own")
	T.ok(not is_same(a.player.core.layers[1].node, b.player.core.layers[1].node), "and nodes of its own")
	var other := Vfx.load_effect(path, {"style": "ink"})
	T.ok(other.ok and not is_same(other.spec, a.spec), "another style is another entry")
	a.player.free()
	b.player.free()
	if other.player != null:
		other.player.free()


static func test_a_cached_copy_is_what_a_fresh_build_makes() -> void:
	Cache.clear()
	for path in Files.spec_files():
		if path.contains("/lint/"):
			continue
		var fresh := _uncached(path)
		var first := Vfx.create(path)
		var second := Vfx.create(path)
		if not T.ok(first != null and second != null, "%s loads" % path.get_file()):
			continue
		Fx.root().add_child(first)
		Fx.root().add_child(second)
		var total: float = fresh.duration()
		for t in [0.0, total * 0.37, total]:
			fresh.seek(t)
			second.seek(t)
			var d := T.differ(_view(second), _view(fresh))
			T.ok(d == "", "%s at %.3f s: the cached copy draws what a fresh build draws (first difference at %s)" % [path.trim_prefix("res://"), t, d])
		for p in [fresh, first, second]:
			p.free()


static func test_playing_a_copy_leaves_the_cached_spec_as_it_was() -> void:
	Cache.clear()
	for path in ["res://addons/maneki_vfx/examples/combat/explosion_3d.vfx.json", "res://addons/maneki_vfx/examples/styles/pixel_art/impact.vfx.json", Fx.FIXTURE_2D]:
		var r := Vfx.load_effect(path)
		if not T.ok(r.ok, "%s loads" % path.get_file()):
			continue
		var before := var_to_str(r.spec)
		var style_before := var_to_str(r.player.core.style)
		Fx.root().add_child(r.player)
		Fx.play_through(r.player)
		r.player.seek(0.1)
		T.eq(var_to_str(r.spec), before, "%s: building and playing a copy does not change the cached spec" % path.get_file())
		T.eq(var_to_str(r.player.core.style), style_before, "or its style")
		r.player.free()


static func _early_in_a_second() -> void:
	while fmod(Time.get_unix_time_from_system(), 1.0) > 0.5:
		OS.delay_msec(10)


static func _loaded_spec(path: String, options: Dictionary = {}) -> Dictionary:
	var r := Vfx.load_effect(path, options)
	if r.player != null:
		r.player.free()
	return r.spec


static func test_an_edited_file_is_read_again() -> void:
	Cache.clear()
	var text := "{\"format\": \"maneki-vfx/0\", \"space\": \"3d\", \"duration\": %s, \"layers\": [{\"type\": \"sprite\", \"material\": {}}]}"
	_early_in_a_second()
	var path := Fx.temp_file("cache_edit.vfx.json", text % "1.0")
	_loaded_spec(path)
	T.ok(Cache.lookup(path, {}) == null, "a file written this second is not kept: a second write could keep its time")
	var written := FileAccess.get_modified_time(path)
	while int(Time.get_unix_time_from_system()) <= written:
		OS.delay_msec(20)
	_loaded_spec(path)
	T.ok(Cache.lookup(path, {}) != null, "once its second is over it is kept")
	Fx.temp_file("cache_edit.vfx.json", text % "2.0")
	T.ok(Cache.lookup(path, {}) == null, "a write since then drops it")
	T.near(_loaded_spec(path)["duration"], 2.0, "and the next load reads the new file")
	var dir := Fx.TEMP_DIR + "/cache_manifest"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/assets.json"))
	var spec_path := Fx.temp_file("cache_manifest/fx.vfx.json", text % "1.0")
	while int(Time.get_unix_time_from_system()) <= FileAccess.get_modified_time(spec_path):
		OS.delay_msec(20)
	_loaded_spec(spec_path)
	T.ok(Cache.lookup(spec_path, {}) != null, "an effect with no asset manifest is kept")
	Fx.temp_file("cache_manifest/assets.json", "{\"palette\": {\"primary\": \"#ff0000\"}}")
	T.ok(Cache.lookup(spec_path, {}) == null, "a new assets.json beside it drops it")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/assets.json"))
	var cached := _loaded_spec(path)
	T.ok(is_same(_loaded_spec(path), cached), "a kept effect is served from the cache")
	T.ok(not is_same(_loaded_spec(path, {"cache": false}), cached), "cache false reads the files again")


static func test_warm_up_builds_a_copy_off_screen_for_one_frame() -> void:
	Cache.clear()
	var host := Node.new()
	Fx.root().add_child(host)
	var path := "res://addons/maneki_vfx/examples/combat/explosion_3d.vfx.json"
	for p in [path, "res://addons/maneki_vfx/examples/hit_spark_2d.vfx.json"]:
		var name: String = p.get_file()
		T.ok(Vfx.warm_up(p, host), "%s: warm_up loads the effect" % name)
		T.ok(Cache.lookup(p, {}) != null, "%s: into the cache, so its first spawn only builds" % name)
		var view = host.get_child(host.get_child_count() - 1)
		if T.ok(view is SubViewport, "%s: under the parent, in a viewport of its own" % name):
			T.ok(view.own_world_3d, "%s: with a world of its own, so the game never sees it" % name)
			var player: Node = view.get_children().filter(func(n: Node) -> bool: return n.has_method("spec"))[0]
			T.ok(player.core.layers.all(func(l) -> bool: return l.node.get("visible") or l.get("orphan")), "%s: with every layer shown" % name)
			T.ok(view.get_tree().process_frame.is_connected(view.queue_free), "%s: and frees itself on the next frame" % name)
	T.allow_engine_errors()
	T.ok(not Vfx.warm_up("res://no/such.vfx.json", host), "an effect that does not load returns false")
	T.ok(not Vfx.warm_up(path, null), "and so does a null parent")
	host.free()


static func test_particle_instances_start_as_identity_transforms() -> void:
	var three := Burst._identities(3, true)
	T.eq(three.size(), 36, "12 floats per 3D instance")
	T.eq(Array(three.slice(24, 36)), [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0], "each the identity, rows of basis and origin")
	var two := Burst._identities(5, false)
	T.eq(two.size(), 40, "8 floats per 2D instance")
	T.eq(Array(two.slice(32, 40)), [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0], "each the identity")
	T.ok(is_same(Burst._identities(3, true), three) or Burst._identities(3, true) == three, "made once per count")


static func test_a_game_can_clear_one_effect_or_all() -> void:
	Cache.clear()
	var a := "res://addons/maneki_vfx/examples/impact_3d.vfx.json"
	var b := "res://addons/maneki_vfx/examples/slash_3d.vfx.json"
	for path in [a, b]:
		var n: Node = Vfx.create(path)
		n.free()
		var styled: Node = Vfx.create(path, {"style": "toon"})
		styled.free()
	T.eq(Cache.size(), 4, "two effects, each with and without a style, are cached")
	Vfx.clear_cache(a)
	T.eq(Cache.lookup(a, {}), null, "clear_cache(path) drops that effect")
	T.eq(Cache.lookup(a, {"style": "toon"}), null, "under every style")
	T.ok(Cache.lookup(b, {}) != null, "and keeps the others")
	Vfx.clear_cache()
	T.eq(Cache.size(), 0, "clear_cache() drops everything")
	var again: Node = Vfx.create(a)
	T.ok(again != null, "a cleared effect loads again on its next spawn")
	again.free()


static func test_a_missing_file_is_named_once() -> void:
	T.allow_engine_errors()
	var path := "res://tests/fixtures/no_such_effect.vfx.json"
	var log = preload("../lib/log_catcher.gd").start()
	var n: Node = Vfx.create(path)
	log.stop()
	T.eq(n, null, "nothing to create")
	var lines := Array(log.errors).filter(func(e): return str(e).contains("no_such_effect"))
	T.eq(lines, ["maneki-vfx: %s: file not found" % path], "the error names the file once")
