extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")
const Port := preload("../lib/particle_port.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")
const Light := preload("../../addons/maneki_vfx/runtime/light.gd")

const DT := 1.0 / 60.0


static func _raw() -> Dictionary:
	return Fx.spec("3d", [
		Fx.sprite({"id": "core", "life": 0.6, "opacity": {"curve": [[0, 1], [1, 0]]}, "material": {"emission": 3}}),
		{"type": "burst", "id": "sparks", "start": 0.05, "speed": [4, 6], "lifetime": [0.4, 0.5], "gravity": -9},
		{"type": "screen_flash", "id": "flash", "start": 0.05, "life": 0.05},
	], {"duration": 0.6, "events": [{"type": "cue", "at": 0.3, "name": "mid"}]})


static func _camera(at: Vector3, look: Vector3) -> Camera3D:
	var cam := Camera3D.new()
	Fx.root().add_child(cam)
	cam.position = at
	cam.look_at(look)
	cam.current = true
	return cam


static func _time_param(p: Node):
	return Fx.layer_by_id(p, "core").binding.material.get_shader_parameter("u_time")


static func test_a_hidden_effect_skips_its_layers_and_catches_up_when_shown() -> void:
	var p := Fx.player_from_dict(_raw())
	var fresh := Fx.player_from_dict(_raw())
	if p == null or fresh == null:
		return
	p.seek(0.1)
	var before = _time_param(p)
	p.visible = false
	p.seek(0.4)
	T.eq(_time_param(p), before, "hidden: its layers are not updated")
	T.ok(not Fx.layer_by_id(p, "flash").node.visible, "but its screen flash is hidden")
	p.visible = true
	p.seek(0.4)
	fresh.seek(0.4)
	T.eq(Fx.snapshot(p, false), Fx.snapshot(fresh, false), "shown again, it draws exactly what a fresh player draws at that time")


static func test_an_effect_behind_the_camera_still_plays_out_and_finishes() -> void:
	var cam := _camera(Vector3(0, 0, -10), Vector3(0, 0, -20))
	var p := Fx.player_from_dict(_raw())
	if p == null:
		return
	T.ok(p.core.cull_radius > 0.0, "a plain effect can be culled (reach %s)" % str(p.core.cull_radius))
	T.ok(p.core.cull_radius >= 6.0 * 0.5, "its reach covers how far its sparks fly")
	p.seek(0.1)
	var before = _time_param(p)
	var log := Fx.play_through(p)
	T.ok(p.core.off_screen(), "it is off screen")
	T.eq(_time_param(p), before, "so its layers were not updated")
	T.eq(log.cue_names, ["mid"], "its events still fire")
	T.eq(log.finished.size(), 1, "and it still finishes on time")
	p.cull = false
	p.seek(0.2)
	T.ok(_time_param(p) != before, "cull false updates it anyway")
	cam.queue_free()


static func test_points_keep_an_effect_on_screen() -> void:
	var cam := _camera(Vector3(0, 0, 10), Vector3(0, 0, 0))
	var raw := Fx.spec("3d", [{"type": "beam", "id": "beam", "from": "from", "to": "to", "material": {}}], {"points": {"from": [0, 0, 0], "to": [1, 0, 0]}})
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	(p as Node3D).position = Vector3(60, 0, 0)
	p.seek(0.2)
	T.ok(p.core.off_screen(), "far to the side, it is off screen")
	p.set_point("to", Vector3(0, 0, 0))
	T.ok(not p.core.off_screen(), "a point moved into view brings it back")
	cam.queue_free()


static func test_a_layer_hidden_from_outside_comes_back_on_the_next_frame() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [{"type": "light", "id": "glow", "energy": 2}, Fx.sprite({"id": "core"})]))
	if p == null:
		return
	p.seek(0.2)
	for id in ["glow", "core"]:
		Fx.layer_by_id(p, id).node.visible = false
	p.seek(0.3)
	for id in ["glow", "core"]:
		T.ok(Fx.layer_by_id(p, id).node.visible, "%s hidden by someone else is shown again by the next frame" % id)


static func _raw_2d() -> Dictionary:
	return Fx.spec("2d", [
		Fx.sprite({"id": "core", "life": 0.6, "size": 40, "opacity": {"curve": [[0, 1], [1, 0]]}, "material": {"emission": 3}}),
		{"type": "screen_flash", "id": "flash", "mode": "impact", "start": 0.0, "life": 0.6},
	], {"duration": 0.6})


static func _player_under(parent: Node, raw: Dictionary) -> Node:
	var r := Fx.check(raw)
	if not T.ok(r.ok, "the spec validates: %s" % T.show(r.get("errors", []))):
		return null
	var p: Node = Fx.Player3D.new() if r.spec["space"] == "3d" else Fx.Player2D.new()
	p.setup(r.spec, Fx.Style.defaults())
	parent.add_child(p)
	return p


static func test_a_2d_effect_in_a_canvas_layer_plays_wherever_the_world_camera_is() -> void:
	var root := Fx.root()
	var keep := root.canvas_transform
	root.canvas_transform = Transform2D(0.0, Vector2(-5000, 0))
	var hud := CanvasLayer.new()
	hud.layer = 5
	root.add_child(hud)
	var in_hud := _player_under(hud, _raw_2d())
	var in_world := _player_under(root, _raw_2d())
	if in_hud == null or in_world == null:
		root.canvas_transform = keep
		hud.free()
		return
	(in_hud as Node2D).position = Vector2(200, 200)
	(in_world as Node2D).position = Vector2(200, 200)
	in_hud.seek(0.1)
	in_world.seek(0.1)
	T.ok(in_world.core.off_screen(), "in the world, 5000 px behind the camera, it is off screen")
	T.ok(not in_hud.core.off_screen(), "in a HUD canvas layer at (200, 200), it is on screen")
	var before = _time_param(in_hud)
	in_hud.seek(0.3)
	T.ok(_time_param(in_hud) != before, "so its layers keep updating")
	var size: Vector2 = in_hud.core.viewport_size()
	T.near(Fx.layer_by_id(in_hud, "flash").material.get_shader_parameter("u_center"), Vector2(200, 200) / size, "its screen flash is centered where it is on screen", 1e-5)
	hud.offset = Vector2(100, 50)
	in_hud.seek(0.35)
	T.near(Fx.layer_by_id(in_hud, "flash").material.get_shader_parameter("u_center"), Vector2(300, 250) / size, "and moves with the canvas layer", 1e-5)
	root.canvas_transform = keep
	in_world.free()
	hud.free()


static func test_one_beam_aimed_into_view_keeps_the_effect_on_screen() -> void:
	var cam := _camera(Vector3(0, 0, 10), Vector3(0, 0, 0))
	for space in ["3d", "2d"]:
		var raw := Fx.spec(space, [{"type": "beam", "id": "core", "from": 0, "to": [1, 0, 0] if space == "3d" else [40, 0], "material": {}}])
		var p := Fx.player_from_dict(raw)
		if p == null:
			continue
		var far = Vector3(60, 0, 0) if space == "3d" else Vector2(6000, 0)
		var near = Vector3.ZERO if space == "3d" else Vector2(20, 20)
		p.position = far
		p.seek(0.2)
		T.ok(p.core.off_screen(), "%s: far to the side, it is off screen" % space)
		p.set_point("core", "to", near)
		T.ok(not p.core.off_screen(), "%s: one beam's end moved into view with set_point(layer, \"to\", at) brings it back" % space)
		var before = Fx.layer_by_id(p, "core").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		p.set_point("core", "to", near + (Vector3(0, 1, 0) if space == "3d" else Vector2(0, 30)))
		p.seek(0.3)
		T.ok(Fx.layer_by_id(p, "core").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] != before, "%s: and the beam on screen follows its end" % space)
		p.set_point("core", "to", null)
		p.seek(0.35)
		T.ok(p.core.off_screen(), "%s: handed back to the spec, it is off screen again" % space)
		p.free()
	cam.queue_free()


static func _light_values(p: Node, id: String) -> Array:
	var n: Node = Fx.layer_by_id(p, id).node
	if n is OmniLight3D:
		var l := n as OmniLight3D
		return [l.visible, l.light_energy, l.omni_range, l.light_color]
	var l2 := n as PointLight2D
	return [l2.visible, l2.energy, l2.texture_scale, l2.color]


static func test_an_effect_built_off_screen_sets_up_every_layer_first() -> void:
	var cam := _camera(Vector3(0, 0, 10), Vector3(0, 0, 0))
	var raw := Fx.spec("3d", [
		{"type": "light", "id": "glow", "color": "#ff8a2a", "energy": 2.6, "range": 3.0},
		{"type": "light", "id": "late", "start": 0.5, "life": 0.2, "energy": 4, "range": 2},
		Fx.sprite({"id": "core", "life": 0.6, "material": {"emission": 3}}),
	], {"duration": 1.0})
	var seen := Fx.player_from_dict(raw)
	var r := Fx.check(raw)
	var hidden: Node = Fx.Player3D.new()
	hidden.position = Vector3(0, 0, 40)
	hidden.setup(r.spec, Fx.Style.defaults())
	Fx.root().add_child(hidden)
	if seen == null:
		return
	T.ok(hidden.core.off_screen(), "behind the camera, it is off screen")
	T.eq(_light_values(hidden, "glow"), _light_values(seen, "glow"), "its light holds the effect's values, not Godot's defaults")
	T.ok(not Fx.layer_by_id(hidden, "late").node.visible, "a light that starts later is hidden until then")
	T.eq(Fx.snapshot(hidden, false), Fx.snapshot(seen, false), "every layer holds what a player in view holds")
	hidden.free()
	seen.free()
	for path in ["res://addons/maneki_vfx/examples/environment/torch_3d.vfx.json", "res://addons/maneki_vfx/examples/energy/chain_lightning_3d.vfx.json"]:
		var lit := Vfx.spawn(path, Fx.root(), Vector3.ZERO)
		var behind := Vfx.spawn(path, Fx.root(), Vector3(0, 0, 40), {"seed": int(lit.get_meta("mvfx_seed"))})
		for layer in lit.core.layers:
			if layer.node is OmniLight3D:
				T.eq(_light_values(behind, layer.def["id"]), _light_values(lit, layer.def["id"]), "%s, %s spawned behind the camera" % [path.get_file(), layer.def["id"]])
		lit.free()
		behind.free()
	cam.queue_free()


static func test_a_dim_keeps_updating_while_its_effect_is_off_screen() -> void:
	var cam := _camera(Vector3(0, 0, 10), Vector3(0, 0, 0))
	for space in ["3d", "2d"]:
		var raw := Fx.spec(space, [
			Fx.sprite({"id": "core", "life": 0.6, "material": {}}),
			{"type": "screen_flash", "id": "dim", "mode": "dim", "life": 1.0, "amount": {"curve": [[0, 0.8], [1, 0]]}},
		])
		var p := Fx.player_from_dict(raw)
		if p == null:
			continue
		p.seek(0.1)
		p.position = Vector3(0, 0, 40) if space == "3d" else Vector2(9000, 0)
		p.seek(0.6)
		T.ok(p.core.off_screen(), "%s: it is off screen" % space)
		T.near(Fx.layer_by_id(p, "dim").material.get_shader_parameter("u_amount"), 0.8 * 0.4, "%s: the dim, which covers the screen, still fades" % space, 1e-4)
		p.free()
	cam.queue_free()


static func _drawn_reach(p: Node) -> Array:
	var far := 0.0
	var by := ""
	for layer in p.core.layers:
		var node: Node = layer.node
		if node == null or not node.get("visible") or layer.covers_screen():
			continue
		var here := 0.0
		if layer is Burst:
			here = _particles_reach(layer)
		elif node is OmniLight3D:
			here = (node as Node3D).position.length() + (node as OmniLight3D).omni_range
		elif node is PointLight2D:
			here = (node as Node2D).position.length() + (node as PointLight2D).texture_scale * Light.FALLOFF_SIZE * 0.5
		elif node.get("mesh") is Mesh:
			here = _mesh_reach(node, layer.get("billboard") == true)
		if here > far:
			far = here
			by = layer.def["id"]
	return [far, by]


static func _vertices(mesh: Mesh) -> Array:
	var out := []
	for i in mesh.get_surface_count():
		for v in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			out.append(v if v is Vector3 else Vector3(v.x, v.y, 0.0))
	return out


static func _mesh_reach(node: Node, billboard: bool) -> float:
	var far := 0.0
	var verts := _vertices(node.get("mesh"))
	if billboard:
		var s: Vector3 = (node as Node3D).scale
		for v in verts:
			far = maxf(far, v.length())
		return (node as Node3D).position.length() + far * maxf(s.x, maxf(s.y, s.z))
	for v in verts:
		var w: float = ((node as Node3D).transform * v).length() if node is Node3D else ((node as Node2D).transform * Vector2(v.x, v.y)).length()
		far = maxf(far, w)
	return far


static func _particles_reach(layer) -> float:
	var m: ShaderMaterial = layer.material
	var b := Port.from_material(m)
	var t := float(m.get_shader_parameter("u_t"))
	var d: Dictionary = layer.def
	var across := Fx.Values.peak(d.get("size", 0)) * maxf(Fx.Values.peak({"curve": d.get("size_over_life", [[0, 1]])}), 1.0)
	var aspect := maxf(Fx.Values.peak(d.get("aspect", 1)), 1.0)
	var corner := 0.5 * across * sqrt(aspect * aspect + 1.0)
	if d.get("mesh") != null:
		var top := 0.0
		for v in _vertices(layer.multimesh.mesh):
			top = maxf(top, v.length())
		corner = top * across * aspect
	var far := 0.0
	for id in mini(layer.count, 48):
		var q: Dictionary
		if layer.parent_layer != null:
			var link := {"per": m.get_shader_parameter("u_per"), "gens": m.get_shader_parameter("u_gens"), "spawn_on": m.get_shader_parameter("u_spawn_on"), "inherit": m.get_shader_parameter("u_inherit")}
			q = Port.child(b, Port.from_material(m, "p_"), float(id), t, link)
		else:
			q = Port.particle(b, float(id), t)
		if q["alive"] < 0.5:
			continue
		var pos: Vector3 = q["pos"]
		var at: float = ((layer.node as Node3D).transform * pos).length() if layer.node is Node3D else ((layer.node as Node2D).transform * Vector2(pos.x, pos.y)).length()
		far = maxf(far, at + corner + float(d.get("stretch", 0.0)) * (q["vel"] as Vector3).length())
	return far


static func _sphere(p: Node) -> float:
	return p.core.cull_radius + p.core._point_reach() * p.core._point_gain


static func _holds(p: Node, label: String, samples: int = 24) -> void:
	var length: float = p.duration()
	if length == INF:
		p.set_loops(2)
		length = p.duration()
	var worst := [0.0, "", 0.0]
	for i in samples + 1:
		var t := length * float(i) / float(samples)
		p.seek(t)
		var d := _drawn_reach(p)
		if d[0] > worst[0]:
			worst = [d[0], d[1], t]
	T.ok(worst[0] <= _sphere(p) * 1.00001 + 0.0001, "%s: the cull sphere (%.3f) holds what it draws (%s reaches %.3f at t=%.2f)" % [label, _sphere(p), worst[1], worst[0], worst[2]])


static func test_the_cull_sphere_holds_what_every_example_and_fixture_draws() -> void:
	var paths := []
	for root in ["res://addons/maneki_vfx/examples", "res://tests/fixtures"]:
		_walk(root, paths)
	var held := 0
	for path in paths:
		var r := Vfx.load_effect(path, {"cache": false})
		if not r.ok:
			T.fail("%s does not load: %s" % [path, T.show(r.errors)])
			continue
		var p: Node = r.player
		Fx.root().add_child(p)
		if p.core.cull_radius >= 0.0:
			p.cull = false
			_holds(p, path.trim_prefix("res://"))
			held += 1
		p.free()
	T.ok(held > 60, "most examples can be culled, so the check covers them (%d)" % held)


static func _walk(dir: String, out: Array) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".vfx.json"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if d != "lint":
			_walk(dir.path_join(d), out)


static func test_the_cull_sphere_holds_big_parts_on_a_small_preview() -> void:
	var quad := {"curve": [[0, 1], [1, 3]]}
	var cases := [
		["a mesh with a big radius", Fx.spec("3d", [{"type": "mesh_shell", "id": "m", "mesh": {"shape": "ring", "inner": 4, "outer": 6}, "material": {}}])],
		["a sprite with a big size and scale", Fx.spec("3d", [Fx.sprite({"id": "s", "size": [6, 2], "scale": 3})])],
		["a trail on a wide arc", Fx.spec("3d", [{"type": "trail", "id": "t", "path": {"type": "arc", "radius": 7, "center": [0, 1, 0]}, "width": 1, "material": {}}])],
		["a trail through far points", Fx.spec("3d", [{"type": "trail", "id": "t", "path": {"type": "points", "points": [[0, [0, 0, 0]], [0.5, [6, 2, 0]], [1, [-6, 4, 0]]]}, "material": {}}])],
		["big particles", Fx.spec("3d", [{"type": "burst", "id": "b", "count": 16, "speed": [1, 1], "lifetime": [1, 1], "size": [3, 3], "size_over_life": [[0, 1], [1, 2]], "aspect": [2, 2]}])],
		["children of fast particles", Fx.spec("3d", [{"type": "burst", "id": "b", "count": 8, "speed": [6, 6], "lifetime": [0.5, 0.5]}, {"type": "burst", "id": "c", "parent": "b", "spawn_on": "death", "count": 2, "speed": [5, 5], "lifetime": [0.4, 0.4]}], {"duration": 1.2})],
		["a decal with a big box", Fx.spec("3d", [{"type": "decal", "id": "d", "size": [8, 1, 3], "scale": quad, "material": {}}])],
		["a jagged beam between far points", Fx.spec("3d", [{"type": "beam", "id": "z", "from": "a", "to": "b", "shape": "jagged", "jitter": 0.4, "branches": 2, "material": {}}], {"points": {"a": [-5, 0, 0], "b": [5, 0, 0]}})],
		["a sprite stretched along far points", Fx.spec("3d", [Fx.sprite({"id": "s", "size": [3, 1], "billboard": false, "span": {"from": "a", "to": "b", "at": 0.5, "stretch": true}})], {"points": {"a": [-4, 0, 0], "b": [4, 1, 0]}})],
		["a 2D mesh with a big scale", Fx.spec("2d", [{"type": "mesh_shell", "id": "m", "mesh": "arc_200", "scale": 60, "material": {}}])],
	]
	for c in cases:
		var raw: Dictionary = c[1]
		raw["preview"] = {"extent": 0.5 if raw["space"] == "3d" else 40}
		var p := Fx.player_from_dict(raw)
		if p == null:
			continue
		T.ok(p.core.cull_radius >= 0.0, "%s can be culled" % c[0])
		_holds(p, c[0])
		p.free()


static func test_a_stopped_effect_catches_up_when_it_comes_into_view() -> void:
	var cam := _camera(Vector3(0, 0, -10), Vector3(0, 0, -20))
	var p := Fx.player_from_dict(_raw())
	var fresh := Fx.player_from_dict(_raw())
	if p == null or fresh == null:
		return
	p.play()
	for i in 20:
		p._process(DT)
	T.ok(p.core.off_screen(), "behind the camera, it is off screen")
	Fx.play_through(p)
	T.ok(not p.is_playing(), "it ran to its end and stopped")
	cam.look_at(Vector3.ZERO)
	p._process(DT)
	fresh.seek(p.time())
	T.ok(not p.core.off_screen(), "the camera turned to it")
	T.eq(Fx.snapshot(p, false), Fx.snapshot(fresh, false), "stopped, it still shows its last frame once seen, not the one it skipped from")
	cam.queue_free()


static func test_a_camera_moved_later_in_the_frame_sees_the_right_frame() -> void:
	var cam := _camera(Vector3(0, 0, -10), Vector3(0, 0, -20))
	var p := Fx.player_from_dict(_raw())
	var fresh := Fx.player_from_dict(_raw())
	if p == null or fresh == null:
		return
	p.play()
	for i in 12:
		p._process(DT)
	T.ok(p.core._late_queued, "a frame that skipped asks for one more look at the end of the frame")
	cam.look_at(Vector3.ZERO)
	p.core._late_check()
	fresh.seek(p.time())
	T.eq(Fx.snapshot(p, false), Fx.snapshot(fresh, false), "the camera turned after the effect's update, and the end-of-frame look draws the frame it would have shown")
	p.visible = false
	p._process(DT)
	p.visible = true
	p.core._late_check()
	fresh.seek(p.time())
	T.eq(Fx.snapshot(p, false), Fx.snapshot(fresh, false), "shown again after its update in the same frame, it draws that frame too")
	cam.queue_free()
