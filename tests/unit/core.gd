extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")

const FIXTURES := [Fx.FIXTURE_3D, Fx.FIXTURE_2D]


static func _times(total: float) -> Array:
	return [0.0, 0.01, 0.049, 0.05, 0.051, 0.0999, 0.1, 0.12, 0.15, 0.1501, 0.2, 0.3, 0.33, 0.45, 0.6, 0.7, total - 0.001, total, total + 0.3]


static func test_seek_twice_gives_the_same_state() -> void:
	for path in FIXTURES:
		var p := Fx.player_from_file(path)
		if p == null:
			continue
		T.ok(p.core.built and p.core.layers.size() == p.spec()["layers"].size(), "%s: every layer is built (%d of %d)" % [path.get_file(), p.core.layers.size(), p.spec()["layers"].size()])
		for t in _times(p.duration()):
			p.seek(t)
			var a := Fx.snapshot(p)
			p.seek(t)
			T.eq(Fx.snapshot(p), a, "%s: seek(%s) twice" % [path.get_file(), str(t)])
		p.free()


static func test_seek_a_then_b_equals_seek_b() -> void:
	for path in FIXTURES:
		var p := Fx.player_from_file(path)
		var fresh := Fx.player_from_file(path)
		if p == null or fresh == null:
			continue
		var total: float = p.duration()
		for b in [0.0, 0.12, 0.3, 0.62, total]:
			p.seek(b)
			var direct := Fx.snapshot(p)
			for a in [0.0, 0.11, 0.5, total, total + 0.5, 0.02]:
				p.seek(a)
				p.seek(b)
				T.eq(Fx.snapshot(p), direct, "%s: seek(%s) then seek(%s)" % [path.get_file(), str(a), str(b)])
			fresh.seek(b)
			T.eq(Fx.snapshot(fresh, false), Fx.snapshot(p, false), "%s: a fresh player at %s matches one that was scrubbed" % [path.get_file(), str(b)])
		p.free()
		fresh.free()


static func _play_time(spec: Dictionary, t_eff: float) -> float:
	var p := t_eff
	for e in spec.get("events", []):
		if e["type"] == "hit_stop" and float(e["at"]) < t_eff:
			p += float(e.get("duration", 0.0))
	return p


static func test_layers_show_only_inside_their_life() -> void:
	for path in FIXTURES:
		var p := Fx.player_from_file(path)
		if p == null:
			continue
		var spec: Dictionary = p.spec()
		for layer in p.core.layers:
			var d: Dictionary = layer.def
			var start := float(d["start"])
			var tail := float(d["lifetime"][1]) if d["type"] == "burst" else 0.0
			var end := start + float(d["life"]) + tail
			var cases := [[start + 0.01, true], [end - 0.01, true], [end + 0.01, false]]
			if start >= 0.01:
				cases.append([start - 0.01, false])
			for c in cases:
				var pt := _play_time(spec, c[0])
				p.seek(pt)
				T.eq(layer.node.visible, c[1], "%s %s (start %s, life %s, tail %s) at effect time %s = play %s: visible" % [path.get_file(), d["id"], str(start), str(d["life"]), str(tail), str(snappedf(c[0], 0.0001)), str(snappedf(pt, 0.0001))])
		p.free()


static func test_hit_stop_holds_the_effect_clock() -> void:
	for path in FIXTURES:
		var p := Fx.player_from_file(path)
		if p == null:
			continue
		p.seek(0.1)
		var held := Fx.snapshot(p)
		for t in [0.11, 0.125, 0.14, 0.1499, 0.15]:
			p.seek(t)
			T.eq(Fx.snapshot(p), held, "%s: play %s is inside the hold and shows the frame at 0.1" % [path.get_file(), str(t)])
		p.seek(0.16)
		T.ok(T.differ(Fx.snapshot(p), held) != "", "%s: after the hold the effect moves on" % path.get_file())
		p.seek(0.1)
		var shake_a: Vector2 = p.core.shake_offset
		p.seek(0.16)
		T.ok(p.core.shake_offset != shake_a or shake_a == Vector2.ZERO, "%s: the shake is on play time" % path.get_file())
		p.free()


static func test_playing_emits_each_event_and_finished_once() -> void:
	for path in FIXTURES:
		var p := Fx.player_from_file(path)
		if p == null:
			continue
		var log := Fx.play_through(p)
		T.eq(log["hit_stop"].size(), 1, "%s: hit_stop signals" % path.get_file())
		T.eq(log["shake"].size(), 1, "%s: shake signals" % path.get_file())
		T.eq(log["cue"].size(), 1, "%s: cue signals" % path.get_file())
		T.eq(log["cue_names"], ["hit"], "%s: cue name" % path.get_file())
		T.eq(log["finished"].size(), 1, "%s: finished signals" % path.get_file())
		if not log["hit_stop"].is_empty():
			T.ok(log["hit_stop"][0] >= 0.1 and log["hit_stop"][0] < 0.1 + 1.0 / 60.0 + 1e-9, "%s: hit_stop comes on the frame that crosses 0.1 (came at %s)" % [path.get_file(), str(log["hit_stop"][0])])
		if not log["finished"].is_empty():
			T.near(log["finished"][0], p.duration(), "%s: finished at the end of play" % path.get_file(), 1e-9)
		T.ok(not p.is_playing(), "%s: stopped after finishing" % path.get_file())
		var again := Fx.play_through(p)
		T.eq([again["cue"].size(), again["finished"].size()], [1, 1], "%s: playing again emits again, once" % path.get_file())
		p.free()


static func test_event_at_zero_fires_once() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [Fx.sprite()], {"duration": 0.5, "events": [{"type": "cue", "at": 0.0, "name": "go"}, {"type": "hit_stop", "at": 0.0, "duration": 0.1}]}))
	if p == null:
		return
	var log := Fx.play_through(p)
	T.eq(log["cue"].size(), 1, "a cue at 0 fires once")
	T.eq(log["hit_stop"].size(), 1, "a hit_stop at 0 fires once")
	T.ok(not log["cue"].is_empty() and log["cue"][0] <= 1.0 / 60.0 + 1e-9, "on the first frame")
	p.free()


static func test_looping_fires_events_every_loop() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [Fx.sprite()], {"duration": 0.5, "loop": true, "events": [{"type": "cue", "at": 0.0, "name": "a"}, {"type": "cue", "at": 0.3, "name": "b"}]}))
	if p == null:
		return
	var names := []
	var finished := [0]
	p.cue.connect(func(n): names.append(n))
	p.finished.connect(func(): finished[0] += 1)
	p.play()
	for i in 156:
		p._process(1.0 / 60.0)
	T.eq(names.count("a"), 6, "the cue at 0 fires once per loop (%s)" % str(names))
	T.eq(names.count("b"), 5, "the cue at 0.3 fires once per loop")
	T.eq(finished[0], 0, "a looping effect never finishes")
	T.ok(p.is_playing(), "and keeps playing")
	p.free()


static func test_looping_event_fires_once_when_a_frame_lands_on_it() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [Fx.sprite()], {"duration": 0.5, "loop": true, "events": [{"type": "cue", "at": 0.25, "name": "b"}]}))
	if p == null:
		return
	var at := []
	p.cue.connect(func(_n): at.append(p.time()))
	p.play()
	for i in 4:
		p._process(0.125)
	T.eq(at.size(), 1, "a cue at 0.25 s in the first half-second loop, frames of 0.125 s (fired at %s)" % str(at))
	p.free()


static func test_looping_curves_wrap_and_clocks_keep_counting() -> void:
	var raw := Fx.spec("3d", [Fx.sprite({"id": "s", "opacity": {"curve": [[0, 0.0], [1, 1.0]]}, "material": {"nodes": [{"op": "noise", "speed": [1, 0]}]}})], {"duration": 1.0, "loop": true})
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	var mat := Fx.layer_material(Fx.layer_by_id(p, "s"))
	p.seek(0.3)
	var a := [mat.get_shader_parameter("u_opacity"), mat.get_shader_parameter("u_life"), mat.get_shader_parameter("u_time")]
	p.seek(1.3)
	var b := [mat.get_shader_parameter("u_opacity"), mat.get_shader_parameter("u_life"), mat.get_shader_parameter("u_time")]
	T.near(b.slice(0, 2), a.slice(0, 2), "one loop later the curves read the same", 1e-6)
	T.near(b[2] - a[2], 1.0, "the material clock keeps counting across the wrap", 1e-6)
	p.seek(0.999)
	var before: float = mat.get_shader_parameter("u_time")
	p.seek(1.001)
	T.near(mat.get_shader_parameter("u_time") - before, 0.002, "no jump in the material clock at the wrap", 1e-6)
	p.free()


static func test_event_at_the_end_fires_when_a_frame_lands_on_it() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [Fx.sprite()], {"duration": 0.5, "events": [{"type": "cue", "at": 0.5, "name": "done"}]}))
	if p == null:
		return
	var log := Fx.play_through(p, 0.25)
	T.eq(log["cue"].size(), 1, "a cue at the end (0.5 s) with 0.25 s frames")
	T.eq(log["finished"].size(), 1, "finished")
	p.free()


static func test_event_order_in_the_file_does_not_move_it() -> void:
	var stop := {"type": "hit_stop", "at": 0.2, "duration": 0.1}
	var cue := {"type": "cue", "at": 0.2, "name": "hit"}
	var shake := {"type": "shake", "at": 0.2}
	var times := []
	for events in [[stop, cue, shake], [cue, shake, stop]]:
		var p := Fx.player_from_dict(Fx.spec("3d", [Fx.sprite()], {"duration": 0.5, "events": events}))
		if p == null:
			return
		var log := Fx.play_through(p, 1.0 / 120.0)
		times.append([log["cue"], log["shake"]])
		p.free()
	T.near(times[0], times[1], "cue and shake play times with the hit_stop listed first vs last", 1e-9)


static func test_events_play_after_every_hold_that_began_before_them() -> void:
	var events := [
		{"type": "cue", "at": 0.25, "name": "after"},
		{"type": "hit_stop", "at": 0.2, "duration": 0.1},
		{"type": "cue", "at": 0.2, "name": "with"},
		{"type": "hit_stop", "at": 0.2, "duration": 0.05},
		{"type": "shake", "at": 0.2},
	]
	var p := Fx.player_from_dict(Fx.spec("3d", [Fx.sprite()], {"duration": 0.5, "events": events}))
	if p == null:
		return
	var play_at := {}
	for entry in p.core._events:
		play_at["%s %s" % [entry.event["type"], entry.event.get("name", str(entry.event["at"]))]] = entry.play_at
	T.near(play_at.get("cue with", -1.0), 0.2, "a cue at the moment of the holds plays as they begin", 1e-9)
	T.near(play_at.get("cue after", -1.0), 0.25 + 0.15, "a cue after both holds plays 0.15 s later", 1e-9)
	T.near(play_at.get("shake 0.2", -1.0), 0.2, "the shake at the holds' moment", 1e-9)
	var by_name := {}
	p.cue.connect(func(n): by_name[n] = p.time())
	var dt := 1.0 / 64.0
	var log := Fx.play_through(p, dt)
	for name in ["with", "after"]:
		var want: float = play_at.get("cue " + name, -1.0)
		var got: float = by_name.get(name, -9.0)
		T.ok(got >= want - 1e-9 and got < want + dt - 1e-9, "cue \"%s\" fires on the frame that reaches %s (fired at %s)" % [name, str(want), str(got)])
	T.eq(log["hit_stop"].size(), 2, "both hit_stops fire")
	T.ok(log["hit_stop"].all(func(t): return t >= 0.2 and t < 0.2 + dt), "both hit_stops fire on the frame that reaches 0.2: %s" % str(log["hit_stop"]))
	T.near(log["finished"], [0.65], "finished after the effect and both holds", 1e-9)
	p.free()


static func test_burst_outliving_the_duration_extends_the_effect() -> void:
	var r := Fx.check(Fx.spec("3d", [{"type": "burst", "start": 0.4, "lifetime": [0.3, 0.3]}], {"duration": 0.5, "events": [{"type": "hit_stop", "at": 0.1, "duration": 0.05}]}))
	if not T.no_errors(r, "a burst that outlives the duration"):
		return
	T.eq(r.warnings, [], "no warning")
	T.near(Spec.effect_end(r.spec), 0.7, "effect_end: born at 0.4, living 0.3", 1e-9)
	T.near(Spec.play_duration(r.spec), 0.75, "play_duration adds the hold", 1e-9)


static func test_finished_comes_after_the_last_particle() -> void:
	var raw := Fx.spec("3d", [
		Fx.sprite({"life": 0.3}),
		{"type": "burst", "id": "oneshot", "start": 0.4, "count": 10, "lifetime": [0.2, 0.3]},
		{"type": "burst", "id": "stream", "rate": 20, "lifetime": [0.2, 0.4]},
	], {"duration": 0.5, "events": [{"type": "hit_stop", "at": 0.2, "duration": 0.1}]})
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	T.near(Spec.effect_end(p.spec()), 0.9, "effect_end: the stream emits until 0.5 and its longest life is 0.4", 1e-9)
	var at_finish := {}
	p.finished.connect(func():
		for id in ["oneshot", "stream"]:
			var b = Fx.layer_by_id(p, id)
			var m: ShaderMaterial = b.material
			at_finish[id] = [b.node.visible, m.get_shader_parameter("u_t"), m.get_shader_parameter("u_window"), m.get_shader_parameter("u_lifetime").y]
	)
	var log := Fx.play_through(p)
	T.near(log["finished"], [1.0], "finished at effect_end (0.9) + the hold (0.1)", 1e-9)
	for id in at_finish:
		var a: Array = at_finish[id]
		T.ok(not a[0] or a[1] >= a[2] + a[3] - 1e-6, "%s at finished: visible %s, layer time %s, window %s, longest life %s: a particle is still in flight" % [id, str(a[0]), str(a[1]), str(a[2]), str(a[3])])
	p.seek(p.duration() + 0.01)
	for id in ["oneshot", "stream"]:
		T.ok(not Fx.layer_by_id(p, id).node.visible, "%s is hidden after the end" % id)
	p.free()


static func test_no_particle_is_born_after_the_effect_ends() -> void:
	for layer in [{"type": "burst", "id": "b", "rate": 20, "life": 2.0, "lifetime": [0.2, 0.3]}, {"type": "burst", "id": "b", "count": 30, "start": 0.3, "life": 1.0, "lifetime": [0.2, 0.3]}]:
		var p := Fx.player_from_dict(Fx.spec("3d", [layer], {"duration": 0.5}))
		if p == null:
			return
		var b = Fx.layer_by_id(p, "b")
		var window: float = b.material.get_shader_parameter("u_window")
		var last_birth: float = float(layer.get("start", 0.0)) + window
		var finish_eff: float = Spec.effect_end(p.spec())
		T.ok(last_birth <= 0.5 + 1e-9, "%s: births run until %s s on the effect's clock, past its end (0.5 s); effect_end stops at %s s, so particles born after %s s are cut" % ["rate" if layer.has("rate") else "one-shot window", str(last_birth), str(finish_eff), str(finish_eff - 0.3)])
		p.free()


static func test_screen_flash_stays_on_the_smooth_clock_when_frames_step() -> void:
	var style := Fx.Style.defaults()
	style["frame_step"] = 12.0
	var raw := Fx.spec("3d", [Fx.sprite({"id": "s", "start": 0.2}), {"type": "screen_flash", "id": "f", "start": 0.2, "life": 0.03}], {"duration": 1.0})
	var p := Fx.player_from_dict(raw, style)
	if p == null:
		return
	var flash = Fx.layer_by_id(p, "f")
	for c in [[0.19, false], [0.205, true], [0.225, true], [0.24, false]]:
		p.seek(c[0])
		T.eq(flash.node.visible, c[1], "a 0.03 s flash from 0.2 s under frame_step 12, at %s s: visible" % str(c[0]))
	p.seek(0.21)
	T.near(Fx.layer_material(Fx.layer_by_id(p, "s")).get_shader_parameter("u_life"), (2.5 / 12.0 - 0.2) / 0.8, "other layers read the stepped clock (the middle of the step)", 1e-6)
	p.free()


static func test_manifest_asset_missing_is_an_error_only_when_used() -> void:
	var manifest := Fx.temp_file("stale_manifest.json", JSON.stringify({"assets": {"gone": "no_such_file.png", "here": Fx.texture_path().get_file()}}))
	T.no_errors(Fx.check(Fx.spec("3d", [Fx.sprite()]), {"manifest": manifest}), "a stale manifest line does not fail a spec that does not use it")
	var uses := Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "texture", "texture": "gone"}]}})]), {"manifest": manifest})
	T.has_error(uses, "", "file not found", "a spec that uses the missing asset")
	var shadow := Fx.check(Fx.spec("3d", [Fx.sprite()], {"assets": {"here": Fx.texture_path()}}), {"manifest": manifest})
	T.ok(shadow.ok and str(shadow.warnings).contains("assets.here"), "a spec asset that replaces a manifest entry is warned about: %s" % T.show(shadow.warnings))


static func test_glb_mesh_asset_loads() -> void:
	var raw := Fx.spec("3d", [{"type": "mesh_shell", "id": "m", "mesh": "tri", "material": {}}], {"assets": {"tri": Fx.glb_path()}})
	var r := Fx.check(raw)
	if not T.no_errors(r, "a .glb mesh asset"):
		return
	T.eq(r.spec["_assets"]["tri"]["kind"], "mesh", "a .glb is a mesh asset")
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	var mesh: Mesh = Fx.layer_by_id(p, "m").node.mesh
	T.eq(mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size(), Fx.GLB_VERTICES, "the layer draws the file's mesh, not the 4-vertex fallback quad")
	p.free()


static func test_unimported_obj_is_rejected() -> void:
	var obj := "v -1 -1 -1\nv 1 -1 -1\nv 1 1 -1\nv -1 1 -1\nf 1 2 3\nf 1 3 4\n"
	var path := Fx.temp_file("cube.obj", obj)
	var r := Fx.check(Fx.spec("3d", [{"type": "mesh_shell", "mesh": "cube", "material": {}}], {"assets": {"cube": path}}))
	T.has_error(r, "layers[0].mesh.asset", "\"cube\" (%s) cannot be loaded as it is: a .obj mesh must be imported by the Godot editor first. A .glb or .gltf file loads directly." % path)


static func test_setup_again_rebuilds() -> void:
	var p := Fx.player_from_file(Fx.FIXTURE_3D)
	if p == null:
		return
	var r := Fx.check(Fx.spec("3d", [Fx.sprite({"id": "only", "opacity": {"curve": [[0, 1], [1, 0]]}})]))
	p.setup(r.spec, p.core.style)
	T.eq(p.core.layers.size(), 1, "layers after setup() with a one-layer spec (the fixture had 16)")
	T.ok(p.core.layers.size() > 0 and p.core.layers[0].def["id"] == "only", "the layer is the new spec's")
	T.eq(p.get_children().map(func(c): return str(c.name)), ["only"], "the old layers' nodes left the tree")
	p.seek(0.5)
	T.near(Fx.layer_material(p.core.layers[0]).get_shader_parameter("u_opacity"), 0.5, "the new layer plays", 1e-6)
	var log := Fx.play_through(p)
	T.eq(log["finished"].size(), 1, "and finishes once")
	p.free()


static func test_dim_is_a_world_node_and_the_rest_canvas_layers() -> void:
	for space in ["3d", "2d"]:
		var layers := []
		for mode in ["flash", "invert", "impact", "chroma", "dim"]:
			layers.append({"type": "screen_flash", "id": mode, "mode": mode, "start": 0.1, "life": 0.05, "color_dark": "#808080"})
		var p := Fx.player_from_dict(Fx.spec(space, [Fx.sprite({"id": "s"})] + layers, {"duration": 0.5}))
		if p == null:
			return
		for mode in ["flash", "invert", "impact", "chroma"]:
			var n: Node = Fx.layer_by_id(p, mode).node
			T.ok(n is CanvasLayer and (n as CanvasLayer).layer == 100, "%s %s is a CanvasLayer over everything (got %s)" % [space, mode, n.get_class()])
		var dim = Fx.layer_by_id(p, "dim")
		var want_class := "MeshInstance3D" if space == "3d" else "MeshInstance2D"
		T.eq(dim.node.get_class(), want_class, "%s dim is a world node" % space)
		T.ok(dim.node.get_parent() == p, "%s dim sits in the effect's tree, among its layers" % space)
		if space == "3d":
			T.ok(dim.material.render_priority < Fx.layer_material(Fx.layer_by_id(p, "s")).render_priority, "3D dim draws before the effect's sprite, though listed after it")
			T.ok(dim.material.shader.code.contains("depth_test_disabled") and dim.material.shader.code.contains("POSITION = vec4(VERTEX.xy, 0.5, 1.0)"), "3D dim covers the screen, ignoring depth")
		p.seek(0.12)
		T.ok(dim.node.visible, "%s dim shows in its life" % space)
		T.near(dim.material.get_shader_parameter("u_amount"), 1.0, "%s dim amount" % space, 1e-6)
		var lin := Color(128.0 / 255.0, 128.0 / 255.0, 128.0 / 255.0).srgb_to_linear()
		T.near(dim.material.get_shader_parameter("u_color"), Vector4(lin.r, lin.g, lin.b, 1.0), "%s dim color is color_dark, linear (the test viewport renders 2D in HDR)" % space, 1e-5)
		p.seek(0.3)
		T.ok(not dim.node.visible, "%s dim is hidden after its life" % space)
		p.free()
