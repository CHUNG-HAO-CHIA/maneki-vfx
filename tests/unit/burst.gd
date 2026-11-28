extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")

const FORMULA := [
	"float x = k * age;",
	"float e = exp(-x);",
	"float f1 = x > 0.05 ? (1.0 - e) / k : age * (1.0 - x * 0.5 + x * x / 6.0);",
	"float f2 = x > 0.05 ? (age - f1) / k : age * age * (0.5 - x / 6.0 + x * x / 24.0);",
	"pos = o + v0 * f.y + b.gravity * f.z;",
	"vel = v0 * f.x + b.gravity * f.y;",
]

const RING := [
	"float a = ((b.emit_sweep > 0.5 ? born : r3) - 0.5) * radians(b.emit_angle);",
	"o = b.planar > 0.5 ? vec3(cos(a), sin(a), 0.0) * b.emit_size.x : vec3(sin(a), 0.0, -cos(a)) * b.emit_size.x;",
]

const DRAGS := [0.00001, 0.0001, 0.00011, 0.0005, 0.001, 0.003, 0.01, 0.03, 0.05, 0.08, 0.1, 0.2, 0.5, 1.0, 2.0, 4.0, 8.0, 12.0, 20.0]
const AGES := [0.05, 0.25, 0.6, 1.5]


static func exact_f1_f2(k: float, age: float) -> Array:
	var x := k * age
	if x >= 1.0:
		var e := exp(-x)
		var f1 := (1.0 - e) / k
		return [f1, (age - f1) / k]
	var s1 := 0.0
	var s2 := 0.0
	var term := 1.0
	for n in 30:
		s1 += term / float(n + 1)
		s2 += term / float((n + 1) * (n + 2))
		term *= -x / float(n + 1)
	return [age * s1, age * age * s2]


static func exact_pos(o: float, v0: float, g: float, k: float, age: float) -> float:
	var f := exact_f1_f2(k, age)
	return o + v0 * f[0] + g * f[1]


static func exact_vel(v0: float, g: float, k: float, age: float) -> float:
	return v0 * exp(-k * age) + g * exact_f1_f2(k, age)[0]


static func shader_pos(o: float, v0: float, g: float, k: float, age: float) -> float:
	var x := k * age
	var e := exp(-x)
	var f1 := (1.0 - e) / k if x > 0.05 else age * (1.0 - x * 0.5 + x * x / 6.0)
	var f2 := (age - f1) / k if x > 0.05 else age * age * (0.5 - x / 6.0 + x * x / 24.0)
	return o + v0 * f1 + g * f2


static func shader_vel(v0: float, g: float, k: float, age: float) -> float:
	var x := k * age
	var e := exp(-x)
	var f1 := (1.0 - e) / k if x > 0.05 else age * (1.0 - x * 0.5 + x * x / 6.0)
	return v0 * e + g * f1


static func shader_pos_f32(o: float, v0: float, g: float, k: float, age: float, exp_ulps: float = 0.0) -> float:
	k = _f32(k)
	age = _f32(age)
	var x := _f32(k * age)
	var e := _f32(exp(-x))
	e = _f32(e + exp_ulps * pow(2.0, floor(log(e) / log(2.0)) - 23.0))
	var f1 := 0.0
	var f2 := 0.0
	if x > _f32(0.05):
		f1 = _f32(_f32(1.0 - e) / k)
		f2 = _f32(_f32(age - f1) / k)
	else:
		f1 = _f32(age * _f32(_f32(1.0 - _f32(x * 0.5)) + _f32(_f32(x * x) / 6.0)))
		f2 = _f32(_f32(age * age) * _f32(_f32(0.5 - _f32(x / 6.0)) + _f32(_f32(x * x) / 24.0)))
	return _f32(_f32(_f32(o) + _f32(_f32(v0) * f1)) + _f32(_f32(g) * f2))


static func _f32(x: float) -> float:
	return PackedFloat32Array([x])[0]


static func integrate(o: float, v0: float, g: float, k: float, age: float, steps: int = 4000) -> Array:
	var x := o
	var v := v0
	var h := age / float(steps)
	for i in steps:
		var a1 := g - k * v
		var v2 := v + a1 * h * 0.5
		var a2 := g - k * v2
		var v3 := v + a2 * h * 0.5
		var a3 := g - k * v3
		var v4 := v + a3 * h
		var a4 := g - k * v4
		x += (v + 2.0 * v2 + 2.0 * v3 + v4) * h / 6.0
		v += (a1 + 2.0 * a2 + 2.0 * a3 + a4) * h / 6.0
	return [x, v]


static func test_the_shader_uses_the_ported_formula() -> void:
	var code := Burst.MOTION
	for line in FORMULA + RING:
		T.ok(code.contains(line), "burst.gd's MOTION no longer contains \"%s\": update the port in tests/unit/burst.gd" % line)


static func test_shader_formula_matches_integration() -> void:
	for k in [0.0, 0.001, 0.5, 2.0, 4.0, 8.0, 40.0]:
		for c in [[0.0, 3.0, -6.0], [0.5, -2.0, 0.0], [0.0, 8.0, -9.8], [10.0, 1200.0, 900.0]]:
			for age in [0.0, 0.05, 0.3, 0.6, 1.5]:
				var o: float = c[0]
				var v0: float = c[1]
				var g: float = c[2]
				var ref := integrate(o, v0, g, k, age)
				var scale: float = absf(v0) * age + 0.5 * absf(g) * age * age + 1e-9
				var what := "k=%s v0=%s g=%s age=%s" % [str(k), str(v0), str(g), str(age)]
				T.near(shader_pos(o, v0, g, k, age), ref[0], "position, " + what, scale * 1e-5 + 1e-9)
				T.near(shader_vel(v0, g, k, age), ref[1], "velocity, " + what, (absf(v0) + absf(g) * age) * 1e-5 + 1e-9)


static func test_shader_formula_matches_the_exact_solution() -> void:
	var bad := []
	for k in [0.0] + DRAGS:
		for age in AGES:
			for c in [[5.0, -9.8], [800.0, 900.0]]:
				var traveled: float = absf(c[0]) * age + 0.5 * absf(c[1]) * age * age
				var dp: float = absf(shader_pos(0.0, c[0], c[1], k, age) - exact_pos(0.0, c[0], c[1], k, age))
				var dv: float = absf(shader_vel(c[0], c[1], k, age) - exact_vel(c[0], c[1], k, age))
				if dp > 1e-5 * traveled or dv > 1e-5 * (absf(c[0]) + absf(c[1]) * age):
					bad.append("drag %s age %s v0 %s: position off by %s, velocity by %s" % [str(k), str(age), str(c[0]), str(dp), str(dv)])
	T.ok(bad.is_empty(), "the shader's formula strays from the exact solution: %s" % "; ".join(bad))


static func test_drag_settles_at_terminal_velocity() -> void:
	T.near(shader_vel(5.0, -10.0, 4.0, 20.0), -10.0 / 4.0, "with drag, speed tends to g / k", 1e-9)
	T.near(shader_vel(5.0, 0.0, 4.0, 3.0), 5.0 * exp(-12.0), "without gravity, launch speed dies as exp(-k t)", 1e-12)


static func test_closed_form_holds_in_32_bit_floats() -> void:
	var bad := []
	var worst := 0.0
	for k in DRAGS:
		for age in AGES:
			for c in [[5.0, -9.8], [800.0, 900.0]]:
				var exact: float = exact_pos(0.0, c[0], c[1], k, age)
				var traveled: float = absf(c[0]) * age + 0.5 * absf(c[1]) * age * age
				for ulps in [0.0, 3.0, -3.0]:
					var gpu: float = shader_pos_f32(0.0, c[0], c[1], k, age, ulps)
					worst = maxf(worst, absf(gpu - exact) / traveled)
					if absf(gpu - exact) > 0.001 * traveled + 1e-6:
						bad.append("drag %s age %s v0 %s exp%+d ulp: %s instead of %s" % [str(k), str(age), str(c[0]), int(ulps), str(snappedf(gpu, 0.0001)), str(snappedf(exact, 0.0001))])
	T.ok(bad.is_empty(), "in 32-bit floats the position is off by more than 0.1%% of the distance traveled: %s" % "; ".join(bad))
	T.ok(worst < 0.001, "worst error %s of the distance traveled" % str(worst))


static func test_no_jump_where_the_formula_switches() -> void:
	for age in [0.5, 1.0, 2.0]:
		var k_lo: float = 0.05 / age * (1.0 - 1e-6)
		var k_hi: float = 0.05 / age * (1.0 + 1e-6)
		var traveled: float = 5.0 * age + 4.9 * age * age
		T.near(shader_pos(0.0, 5.0, -9.8, k_lo, age), shader_pos(0.0, 5.0, -9.8, k_hi, age), "doubles, either side of x = 0.05 at age %s" % str(age), 1e-5 * traveled)
		T.near(shader_pos_f32(0.0, 5.0, -9.8, k_lo, age), shader_pos_f32(0.0, 5.0, -9.8, k_hi, age), "32-bit floats, either side of x = 0.05 at age %s" % str(age), 2e-4 * traveled)


static func test_burst_hands_its_shader_the_spec() -> void:
	var p := Fx.player_from_file(Fx.FIXTURE_2D)
	if p == null:
		return
	var sparks = Fx.layer_by_id(p, "sparks")
	var m: ShaderMaterial = sparks.material
	T.eq(m.get_shader_parameter("u_gravity"), Vector3(0, 900, 0), "a number gravity pulls along y (down the screen in 2D)")
	T.eq(m.get_shader_parameter("u_drag"), 4.0, "drag")
	T.eq(m.get_shader_parameter("u_speed"), Vector2(450, 1200), "speed range")
	T.eq(m.get_shader_parameter("u_flat"), 1.0, "a 2D burst is flat")
	T.eq(m.get_shader_parameter("u_count"), 60.0, "count")
	T.eq(m.get_shader_parameter("u_continuous"), 0.0, "a burst without rate is one-shot")
	T.eq(sparks.multimesh.instance_count, 60, "one instance per particle")
	var smoke = Fx.layer_by_id(p, "smoke")
	T.eq(smoke.material.get_shader_parameter("u_continuous"), 1.0, "a burst with a rate is continuous")
	T.eq(smoke.count, int(ceil(30.0 * 0.7)), "a continuous burst keeps rate x longest lifetime particles in flight")
	T.eq(smoke.material.get_shader_parameter("u_window"), 0.6, "it emits through its life")
	p.seek(0.3)
	T.near(m.get_shader_parameter("u_t"), 0.3 - 0.05 - 0.05, "u_t is the layer's own time (effect time 0.25 minus start 0.05)", 1e-9)
	p.free()
	var p3 := Fx.player_from_file(Fx.FIXTURE_3D)
	if p3 == null:
		return
	var s3: ShaderMaterial = Fx.layer_by_id(p3, "sparks").material
	T.eq(s3.get_shader_parameter("u_gravity"), Vector3(0, -6, 0), "3D gravity")
	T.eq(s3.get_shader_parameter("u_flat"), 0.0, "a 3D burst is not flat")
	p3.free()


static func ring_point(t: float, angle_deg: float, radius: float, flat: bool) -> Vector3:
	var a := (t - 0.5) * deg_to_rad(angle_deg)
	return Vector3(cos(a), sin(a), 0.0) * radius if flat else Vector3(sin(a), 0.0, -cos(a)) * radius


static func test_ring_emitter_follows_the_arc_mesh() -> void:
	var Meshes = preload("../../addons/maneki_vfx/runtime/meshes.gd")
	for space in ["3d", "2d"]:
		for angle in [120.0, 200.0, 360.0]:
			var segs := 8
			var mesh: ArrayMesh = Meshes.build({"shape": "arc", "angle": angle, "inner": 0.5, "outer": 1.5, "segments": segs, "taper": 0.0, "bow": 0.0}, space)
			var verts = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var row: int = Meshes.BAND_ROWS + 1
			for i in segs + 1:
				var u := float(i) / float(segs)
				var outer = verts[i * row + Meshes.BAND_ROWS]
				var want: Vector3 = Vector3(outer.x, outer.y, 0.0) if space == "2d" else outer
				T.near(ring_point(u, angle, 1.5, space == "2d"), want, "%s ring of %s degrees at u %s against the arc mesh's outer edge" % [space, str(angle), str(u)], 1e-5)


static func test_emit_angle_and_sweep_reach_the_shader() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [{"type": "burst", "id": "b", "emit_shape": "ring", "emit_size": [1.2, 0, 0], "emit_angle": 140, "emit_sweep": true, "rate": 50, "life": 0.3}]))
	if p == null:
		return
	var m: ShaderMaterial = Fx.layer_by_id(p, "b").material
	T.eq([m.get_shader_parameter("u_emit_shape"), m.get_shader_parameter("u_emit_angle"), m.get_shader_parameter("u_emit_sweep")], [2.0, 140.0, 1.0], "ring, 140 degrees, sweeping")
	T.eq(m.get_shader_parameter("u_window"), 0.3, "a sweep runs over the emission window")
	p.free()
	var d := Fx.layer0(Fx.spec("2d", [{"type": "burst"}]))
	T.eq([d.get("emit_angle"), d.get("emit_sweep")], [360.0, false], "defaults: the whole ring, random placement")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "emit_angle": 0}])), "layers[0].emit_angle", "below the minimum 1")


static func _world_gravity_case(space: String, layer_xform: Dictionary, host_xform: Dictionary) -> void:
	var g = -6.0 if space == "3d" else 900.0
	var layer := {"type": "burst", "id": "b", "gravity": g, "count": 4}
	layer.merge(layer_xform, true)
	var p := Fx.player_from_dict(Fx.spec(space, [layer]))
	if p == null:
		return
	for k in host_xform:
		p.set(k, host_xform[k])
	p.seek(0.1)
	var b = Fx.layer_by_id(p, "b")
	var local: Vector3 = b.material.get_shader_parameter("u_gravity")
	var age := 0.4
	var f2 := age * age * 0.5
	var what := "%s layer %s, effect %s" % [space, str(layer_xform), str(host_xform)]
	if space == "3d":
		var basis: Basis = (b.node as Node3D).global_transform.basis
		T.near(basis * local, Vector3(0, g, 0), what + ": gravity in the world", 1e-4)
		T.near(basis * (local * f2), Vector3(0, g * f2, 0), what + ": a particle at rest falls straight down", 1e-4)
	else:
		var xf: Transform2D = (b.node as Node2D).global_transform
		T.near(xf.basis_xform(Vector2(local.x, local.y)), Vector2(0, g), what + ": gravity in the world", 1e-3)
		T.near(xf.basis_xform(Vector2(local.x, local.y) * f2), Vector2(0, g * f2), what + ": a particle at rest falls straight down the screen", 1e-3)
	p.free()


static func test_gravity_is_world_space_when_turned() -> void:
	_world_gravity_case("3d", {"rotation": [0, 0, 90]}, {})
	_world_gravity_case("3d", {"rotation": [30, 45, 0]}, {"rotation_degrees": Vector3(0, 0, -60)})
	_world_gravity_case("2d", {"rotation": 90}, {})
	_world_gravity_case("2d", {"rotation": 30}, {"rotation_degrees": -75.0})


static func test_gravity_is_world_space_when_scaled() -> void:
	_world_gravity_case("3d", {"rotation": [0, 0, 90], "scale": 2}, {"scale": Vector3(0.5, 0.5, 0.5)})
	_world_gravity_case("2d", {"rotation": 90, "scale": 2}, {})
	_world_gravity_case("2d", {}, {"scale": Vector2(0.5, 0.5)})
