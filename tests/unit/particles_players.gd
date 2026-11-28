extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Port := preload("../lib/particle_port.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")
const Meshes := preload("../../addons/maneki_vfx/runtime/meshes.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")

const FIXTURES := ["res://tests/fixtures/particles/ground_children_3d.vfx.json", "res://tests/fixtures/particles/flipbook_2d.vfx.json"]
const DT := 1.0 / 60.0


static func _specs() -> Array:
	var one_3d := Fx.spec("3d", [
		{"id": "coins", "type": "burst", "count": 10, "seed": 2, "position": [0, 1, 0], "speed": [2, 3.5], "spread": 0.4,
			"gravity": -9.8, "lifetime": [1.2, 1.4], "ground": 0, "on_ground": "bounce", "bounce": 0.5, "friction": 0.2,
			"mesh": {"shape": "disc", "radius": 1, "segments": 12}, "orient": "tumble", "spin": [200, 400], "shade": 0.6,
			"size": [0.05, 0.07], "color_random": [[0, "#ffd447"], [1, "#ff8a00"]], "blend": "mix"},
		{"id": "drops", "type": "burst", "count": 8, "seed": 3, "life": 0.2, "position": [0, 1.5, 0], "emit_shape": "box",
			"emit_size": [0.6, 0.1, 0.6], "speed": [0, 0.5], "gravity": -9.8, "lifetime": [1, 1], "ground": 0,
			"orient": "velocity", "stretch": 0.03, "shape": "spark"},
		{"id": "splash", "type": "burst", "parent": "drops", "count": 3, "seed": 4, "speed": [1, 2], "spread": 0.3,
			"gravity": -9.8, "lifetime": [0.3, 0.4], "inherit_velocity": 0.3, "ground": 0},
		{"id": "puff", "type": "burst", "parent": "drops", "spawn_on": "death", "count": 2, "seed": 5, "speed": [0.2, 0.4],
			"lifetime": [0.4, 0.5], "orient": "flat", "shape": "ring", "position": [0, 0.01, 0]},
		{"id": "aura", "type": "burst", "count": 12, "seed": 6, "emit_shape": "ring", "emit_size": [0.6, 0, 0], "speed": [0.2, 0.4],
			"orbit": [90, 140], "ribbon": 0.3, "ribbon_segments": 6, "lifetime": [0.6, 0.8], "sway": 0.05},
		{"id": "charge", "type": "burst", "count": 10, "seed": 7, "emit_shape": "sphere", "emit_size": [1.2, 0, 0], "speed": 0,
			"attract": 1, "attract_power": 2.5, "orbit": [120, 120], "orbit_axis": [0.2, 1, 0], "lifetime": [0.5, 0.7], "stretch": 0.04},
		{"id": "leaves", "type": "burst", "count": 8, "seed": 8, "position": [0, 2, 0], "speed": [0.2, 0.5], "gravity": -2,
			"drag": 0.5, "lifetime": [1, 1.2], "orient": "tumble", "spin": [60, 200], "sway": 0.3, "sway_rate": [0.5, 0.9],
			"aspect": [1.5, 1.5], "shape": "diamond", "ground": 0, "on_ground": "stick"},
	], {"duration": 0.8, "events": [{"type": "hit_stop", "at": 0.1, "duration": 0.08}]})
	var loop_3d := Fx.spec("3d", [
		{"id": "rain", "type": "burst", "rate": 60, "prewarm": true, "seed": 3, "emit_shape": "volume", "emit_size": [3, 0, 3],
			"position": [0, 3, 0], "speed": [8, 10], "direction": [0, -1, 0], "spread": 0.01, "lifetime": [0.5, 0.5], "ground": 0,
			"orient": "velocity", "stretch": 0.02, "shape": "spark", "volume_ahead": 2},
		{"id": "ripple", "type": "burst", "parent": "rain", "count": 1, "seed": 5, "speed": 0, "lifetime": [0.4, 0.6],
			"orient": "flat", "shape": "ring"},
		{"id": "snow", "type": "burst", "rate": 30, "prewarm": true, "seed": 9, "emit_shape": "volume", "emit_size": [2, 2, 2],
			"speed": [0.3, 0.6], "direction": [0, -1, 0], "lifetime": [2, 3], "sway": 0.2, "orient": "tumble", "spin": [30, 90],
			"follow_camera": false},
	], {"duration": 1.5, "loop": true})
	var one_2d := Fx.spec("2d", [
		{"id": "balls", "type": "burst", "count": 8, "seed": 2, "speed": [150, 300], "direction": [0, -1, 0], "spread": 0.3,
			"gravity": 900, "lifetime": [1, 1.2], "ground": 120, "on_ground": "bounce", "bounce": 0.6},
		{"id": "dust", "type": "burst", "parent": "balls", "count": 2, "seed": 3, "speed": [40, 80], "direction": [0, -1, 0],
			"spread": 0.4, "lifetime": [0.2, 0.3], "inherit_velocity": 0.5},
		{"id": "leaves", "type": "burst", "count": 6, "seed": 4, "speed": [20, 60], "gravity": 200, "lifetime": [1, 1.4],
			"orient": "tumble", "spin": [90, 180], "sway": 20, "aspect": [1.5, 1.5], "ground": 100, "on_ground": "stick", "shade": 0.5},
		{"id": "comets", "type": "burst", "count": 6, "seed": 5, "speed": [200, 400], "drag": 2, "lifetime": [0.4, 0.6],
			"ribbon": 0.2, "ribbon_segments": 10, "orbit": [60, 120]},
		{"id": "squares", "type": "burst", "count": 5, "seed": 6, "speed": [50, 100], "lifetime": [0.5, 0.6],
			"mesh": {"shape": "quad", "size": [1, 1]}, "size": [10, 14], "attract": 0.8, "attract_to": [0, -60, 0]},
	], {"duration": 0.6, "events": [{"type": "hit_stop", "at": 0.05, "duration": 0.1}]})
	var loop_2d := Fx.spec("2d", [
		{"id": "motes", "type": "burst", "rate": 20, "prewarm": true, "seed": 3, "emit_shape": "volume", "speed": [10, 30],
			"lifetime": [1, 2], "sway": 15, "volume_fade": 0.2},
		{"id": "sparks", "type": "burst", "rate": 10, "seed": 4, "speed": [100, 200], "lifetime": [0.3, 0.5], "ground": 80},
		{"id": "pops", "type": "burst", "parent": "sparks", "count": 2, "seed": 5, "speed": [20, 40], "lifetime": [0.2, 0.4],
			"spawn_on": "death"},
	], {"duration": 1.2, "loop": true})
	return [
		["3D one-shot (hit_stop 0.1 for 0.08)", one_3d, [1, 5, 8, 13, 20, 33, 48, 70], [8, 13, 48]],
		["3D loop", loop_3d, [1, 20, 50, 89, 91, 140], [50, 140]],
		["2D one-shot (hit_stop 0.05 for 0.1)", one_2d, [1, 4, 6, 13, 25, 40, 60], [13, 40]],
		["2D loop", loop_2d, [1, 30, 71, 73, 130], [30, 130]],
	]


static func _port_state(layer, max_ids: int = 64) -> Array:
	var m: ShaderMaterial = layer.material
	var b := Port.from_material(m)
	var t := float(m.get_shader_parameter("u_t"))
	var out := []
	var n: int = mini(layer.multimesh.instance_count, max_ids)
	if layer.parent_layer != null:
		var pb := Port.from_material(m, "p_")
		var link := {"per": m.get_shader_parameter("u_per"), "gens": m.get_shader_parameter("u_gens"), "spawn_on": m.get_shader_parameter("u_spawn_on"), "inherit": m.get_shader_parameter("u_inherit")}
		for id in n:
			var c := Port.child(b, pb, float(id), t, link)
			out.append([c["alive"], c["pos"], c["age"]])
	else:
		for id in n:
			var p := Port.particle(b, float(id), t)
			out.append([p["alive"], p["pos"], p["age"]])
	return out


static func _seek_equals_play(make: Callable, label: String, frames: Array, port_frames: Array) -> int:
	var played: Node = make.call()
	if played == null:
		return 0
	played.play()
	var alive := 0
	var frame := 0
	var last: int = frames.max()
	while frame < last:
		played._process(DT)
		frame += 1
		if not (frame in frames):
			continue
		var t: float = played.time()
		var sought: Node = make.call()
		sought.seek(t)
		var what := "%s, frame %d (play time %s)" % [label, frame, str(t)]
		var a := Fx.snapshot(played, false)
		T.eq(Fx.snapshot(sought, false), a, what + ": seek equals play")
		if frame in port_frames:
			for layer in played.core.layers:
				if not (layer is Burst) or not layer.node.visible:
					continue
				var other = Fx.layer_by_id(sought, layer.def["id"])
				var once := _port_state(layer)
				T.eq(_port_state(layer), once, "%s, %s: the port's particles read twice" % [what, layer.def["id"]])
				T.eq(_port_state(other), once, "%s, %s: the port's particles, played and sought" % [what, layer.def["id"]])
				for e in once:
					alive += int(e[0])
		sought.free()
	T.ok(played.is_playing(), "%s: still playing at the last frame compared (one-shot effects stop at their end)" % label)
	played.free()
	return alive


static func test_seek_equals_play_on_particle_specs() -> void:
	for c in _specs():
		var raw: Dictionary = c[1]
		var alive := _seek_equals_play(func(): return Fx.player_from_dict(raw), c[0], c[2], c[3])
		T.ok(alive > 20, "%s: the port found particles alive to compare (%d)" % [c[0], alive])


static func test_seek_equals_play_on_the_particle_fixtures() -> void:
	for path in FIXTURES:
		var alive := _seek_equals_play(func(): return Fx.player_from_file(path), path.get_file(), [1, 9, 30, 61, 95], [30, 95])
		T.ok(alive > 10, "%s: the port found particles alive to compare (%d)" % [path.get_file(), alive])


static func _param(layer, name: String):
	return layer.material.get_shader_parameter(name)


static func _vertices(mesh: Mesh) -> Variant:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


static func test_look_fields_reach_the_material() -> void:
	for space in ["3d", "2d"]:
		var layers := [
			{"id": "m", "type": "burst", "count": 4, "orient": "tumble", "aspect": [1.5, 2.5], "mesh": {"shape": "disc", "radius": 1, "segments": 10},
				"shade": 0.6, "color_random": [[0, "#ff0000"], [1, "#00ff00"]]},
			{"id": "f", "type": "burst", "count": 4, "shape": "texture", "texture": "tex", "tiles": [4, 2], "frames": 6, "fps": 12,
				"random_frame": true, "orient": "velocity"},
			{"id": "r", "type": "burst", "count": 4, "ribbon": 0.25, "ribbon_segments": 5, "orient": "flat" if space == "3d" else "camera"},
			{"id": "d", "type": "burst", "count": 4},
		]
		var assets := {"tex": Fx.texture_path()}
		if space == "3d":
			assets["tri"] = Fx.glb_path()
			layers.append({"id": "g", "type": "burst", "count": 3, "mesh": "tri"})
		var p := Fx.player_from_dict(Fx.spec(space, layers, {"assets": assets}))
		if p == null:
			continue
		p.seek(0.1)
		var m = Fx.layer_by_id(p, "m")
		var f = Fx.layer_by_id(p, "f")
		var r = Fx.layer_by_id(p, "r")
		var d = Fx.layer_by_id(p, "d")
		var what := "%s: " % space
		T.eq(_param(m, "u_mesh"), 1.0, what + "mesh: u_mesh")
		T.eq(_param(m, "u_orient"), float(Burst.ORIENTS.find("tumble")), what + "orient tumble: u_orient")
		T.eq(_param(m, "u_aspect"), Vector2(1.5, 2.5), what + "aspect: u_aspect")
		T.eq(_param(m, "u_shade"), 0.6, what + "shade: u_shade")
		T.eq(_param(m, "u_color_random"), 1.0, what + "color_random: u_color_random")
		T.ok(_param(m, "u_color_pick") is Texture2D, what + "color_random: its ramp is baked into u_color_pick")
		T.eq(_param(f, "u_tiles"), Vector2(4, 2), what + "tiles: u_tiles")
		T.eq(_param(f, "u_frames"), 6.0, what + "frames: u_frames")
		T.eq(_param(f, "u_fps"), 12.0, what + "fps: u_fps")
		T.eq(_param(f, "u_random_frame"), 1.0, what + "random_frame: u_random_frame")
		T.eq(_param(f, "u_orient"), float(Burst.ORIENTS.find("velocity")), what + "orient velocity: u_orient")
		T.eq(_param(f, "u_mesh"), 0.0, what + "no mesh: u_mesh 0")
		T.eq(_param(r, "u_ribbon"), 0.25, what + "ribbon: u_ribbon")
		if space == "3d":
			T.eq(_param(r, "u_orient"), float(Burst.ORIENTS.find("flat")), what + "orient flat: u_orient")
		var defaults := {"u_mesh": 0.0, "u_orient": 0.0, "u_aspect": Vector2(1, 1), "u_shade": 0.0, "u_tiles": Vector2(1, 1), "u_frames": 0.0, "u_fps": 0.0, "u_random_frame": 0.0, "u_ribbon": 0.0}
		for k in defaults:
			T.eq(_param(d, k), defaults[k], what + "a burst without the look fields: " + k)
		var cr = _param(d, "u_color_random")
		T.ok(cr == null or float(cr) == 0.0, what + "without color_random, u_color_random is unset or 0 (%s)" % str(cr))
		var strip = _vertices(r.multimesh.mesh)
		if T.eq(strip.size(), (5 + 1) * 2, what + "a ribbon of 5 segments is a strip of (5 + 1) x 2 vertices"):
			for i in strip.size():
				var v = strip[i]
				T.near(Vector2(v.x, v.y), Vector2(float(i >> 1) / 5.0, -0.5 if i % 2 == 0 else 0.5), what + "ribbon vertex %d: x along 0..1, y across -0.5..0.5" % i, 1e-6)
		T.eq(r.multimesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size(), 5 * 6, what + "two triangles per ribbon segment")
		T.eq(_vertices(m.multimesh.mesh), _vertices(Meshes.build(m.def["mesh"], space)), what + "a mesh layer draws its mesh (a disc of 10 segments)")
		T.eq(_vertices(d.multimesh.mesh), _vertices(Meshes.quad(Vector2.ONE, space == "3d")), what + "a plain burst draws a unit quad")
		if space == "3d":
			var g = Fx.layer_by_id(p, "g")
			T.eq(_param(g, "u_mesh"), 1.0, what + "a mesh asset: u_mesh")
			var gv: PackedVector3Array = _vertices(g.multimesh.mesh)
			T.eq(gv.size(), Fx.GLB_VERTICES, what + "a .glb mesh asset: its vertices")
		p.free()


static func _instance_seeds(p: Node) -> Dictionary:
	var out := {}
	for layer in p.core.layers:
		if layer is Burst:
			out[layer.def["id"]] = layer.material.get_shader_parameter("u_instance_seed")
			if layer.parent_layer != null:
				out[layer.def["id"] + ".p"] = layer.material.get_shader_parameter("p_instance_seed")
	return out


static func test_the_instance_seed_reaches_the_shader_and_moves_the_particles() -> void:
	var path: String = FIXTURES[0]
	var p0 := Fx.player_from_file(path)
	var p5 := Fx.player_from_file(path, {"seed": 5})
	var p6 := Fx.player_from_file(path, {"seed": 6})
	if p0 == null or p5 == null or p6 == null:
		return
	for p in [p0, p5, p6]:
		p.seek(0.5)
	var s0 := _instance_seeds(p0)
	for k in s0:
		T.eq(s0[k], 0.0, "no seed: %s's instance seed is 0" % k)
	var s5 := _instance_seeds(p5)
	var s6 := _instance_seeds(p6)
	var v5: float = s5["drops"]
	var v6: float = s6["drops"]
	T.ok(v5 != 0.0 and v6 != 0.0 and v5 != v6, "seed 5 and 6 give different non-zero instance seeds (%s, %s)" % [str(v5), str(v6)])
	for k in s5:
		T.eq(s5[k], v5, "seed 5: %s has the player's one instance seed" % k)
		T.eq(s6[k], v6, "seed 6: %s has the player's one instance seed" % k)
	var b0 := Port.from_material(Fx.layer_by_id(p0, "bouncers").material)
	var b5 := Port.from_material(Fx.layer_by_id(p5, "bouncers").material)
	var moved := 0
	for id in 12:
		var a: Vector3 = Port.particle(b0, float(id), 0.3)["pos"]
		var b: Vector3 = Port.particle(b5, float(id), 0.3)["pos"]
		if (a - b).length() > 1e-3:
			moved += 1
	T.eq(moved, 12, "seed 5 moves every one of the 12 bouncers away from where seed 0 puts them at 0.3 s")
	var plain := Port.burst({"count": 8.0, "spread": 1.0, "speed": Vector2(1, 3), "lifetime": Vector2(1, 1)})
	for id in 8:
		var one := plain.duplicate()
		one["instance_seed"] = 8.75
		var two := plain.duplicate()
		two["instance_seed"] = 68.7
		var pa: Vector3 = Port.particle(one, float(id), 0.4)["pos"]
		var pb: Vector3 = Port.particle(two, float(id), 0.4)["pos"]
		T.ok((pa - pb).length() > 1e-3, "particle %d: instance seeds 8.75 and 68.7 put it at different places (%s, %s)" % [id, str(pa), str(pb)])
	for p in [p0, p5, p6]:
		p.free()
	var host := Node3D.new()
	Fx.root().add_child(host)
	var a := Vfx.spawn(path, host)
	var b := Vfx.spawn(path, host)
	if T.ok(a != null and b != null, "spawn() makes two players"):
		T.ok(a.get_meta("mvfx_seed", 0) != b.get_meta("mvfx_seed", 0), "two spawns get different seeds (%s, %s)" % [str(a.get_meta("mvfx_seed", 0)), str(b.get_meta("mvfx_seed", 0))])
		a.seek(0.4)
		b.seek(0.4)
		var ia: float = _instance_seeds(a)["drops"]
		var ib: float = _instance_seeds(b)["drops"]
		T.ok(ia != 0.0 and ib != 0.0 and ia != ib, "and different non-zero instance seeds in their shaders (%s, %s)" % [str(ia), str(ib)])
		var c := Vfx.spawn(path, host, null, {"seed": 0})
		if c != null:
			c.seek(0.4)
			T.eq(_instance_seeds(c)["drops"], 0.0, "spawn() with seed 0 shows the authored particles")
	host.free()
