extends RefCounted

const T := preload("../lib/t.gd")
const Port := preload("../lib/particle_port.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")


static func test_port_lines_are_in_the_shader() -> void:
	for line in Port.LINES:
		T.ok(Burst.MOTION.contains(line), "burst.gd's MOTION no longer contains \"%s\": update tests/lib/particle_port.gd to follow it" % line)
	for fn in ["float mvfx_key(", "float mvfx_cycle_at(", "vec4 mvfx_birth(", "float mvfx_life_seed(", "float mvfx_life(", "void mvfx_launch(", "vec3 mvfx_drag(", "void mvfx_flight(", "float mvfx_land(", "void mvfx_bounce(", "void mvfx_extras(", "void mvfx_motion(", "vec4 mvfx_wrap(", "void mvfx_particle(", "vec4 mvfx_event(", "void mvfx_child("]:
		T.ok(Burst.MOTION.contains(fn), "MOTION defines %s...), which the port follows" % fn)


static func _declares_params(code: String, prefix: String, what: String) -> void:
	for p in Burst.PARAMS:
		var u := "uniform %s %s%s = %s;" % [p[1], prefix, Burst._uniform_name(p), p[2]]
		T.ok(code.contains(u), "%s declares %s" % [what, u])


static func test_plain_and_child_shaders_declare_what_the_motion_reads() -> void:
	for space in ["3d", "2d"]:
		for blend in ["add", "mix"]:
			var plain := Burst.shader_code(space, blend)
			var what := "the plain %s %s shader" % [space, blend]
			T.ok(plain.contains("shader_type spatial;" if space == "3d" else "shader_type canvas_item;"), what + ": its shader type")
			_declares_params(plain, "u_", what)
			T.ok(plain.contains("struct MvfxBurst {"), what + " declares struct MvfxBurst")
			for p in Burst.PARAMS:
				T.ok(plain.contains("\t%s %s;\n" % [p[1], p[0]]), "%s: MvfxBurst has the field %s %s" % [what, p[1], p[0]])
				T.ok(plain.contains("\tb.%s = u_%s;\n" % [p[0], Burst._uniform_name(p)]), "%s: mvfx_self sets b.%s from u_%s" % [what, p[0], Burst._uniform_name(p)])
			for extra in ["vec3 box;", "vec3 launch;", "vec3 cam;", "vec3 cam_fwd;"]:
				T.ok(plain.contains(extra), "%s: MvfxBurst has %s" % [what, extra])
			T.ok(plain.contains("MvfxBurst mvfx_self("), what + " builds the struct (mvfx_self)")
			T.ok(plain.contains("mvfx_particle(b, id, u_t,"), what + " places each particle with mvfx_particle")
			T.ok(not plain.contains("mvfx_child"), what + " leaves mvfx_child out")
			T.ok(not plain.contains("mvfx_event"), what + " leaves mvfx_event out")
			T.ok(not plain.contains("uniform float p_"), what + " has no parent uniforms")
			T.ok(not plain.contains("mvfx_parent("), what + " has no parent builder")
			T.ok(plain.contains("vec3 mvfx_turn("), what + " keeps what comes after the child's part (mvfx_turn)")
			var child := Burst.shader_code(space, blend, {"child": true})
			var cw := "the child %s %s shader" % [space, blend]
			_declares_params(child, "u_", cw)
			_declares_params(child, "p_", cw)
			T.ok(child.contains("MvfxBurst mvfx_parent("), cw + " builds the parent's struct (mvfx_parent)")
			for p in Burst.PARAMS:
				T.ok(child.contains("\tb.%s = p_%s;\n" % [p[0], Burst._uniform_name(p)]), "%s: mvfx_parent sets b.%s from p_%s" % [cw, p[0], Burst._uniform_name(p)])
			T.ok(child.contains("vec4 mvfx_event("), cw + " has mvfx_event")
			T.ok(child.contains("void mvfx_child("), cw + " has mvfx_child")
			T.ok(child.contains("mvfx_child(b, pb, id, u_t,"), cw + " places each particle with mvfx_child")
			T.ok(not child.contains("mvfx_particle(b, id, u_t,"), cw + " does not place its particles as plain ones")


static func _thrown(overrides: Dictionary = {}) -> Dictionary:
	var b := Port.burst({
		"count": 1.0, "window": 0.0, "lifetime": Vector2(3, 3), "speed": Vector2(3, 3), "dir": Vector3(1, 1, 0.3),
		"spread": 0.0, "gravity": Vector3(0, -9.8, 0), "origin": Vector3(0.2, 1.5, -0.4), "ground": Vector4(0, 1, 0, 0),
	})
	for k in overrides:
		b[k] = overrides[k]
	return b


static func test_stick_keeps_where_it_landed() -> void:
	for drag in [0.0, 1.5]:
		var b := _thrown({"on_ground": 1.0, "drag": drag})
		var at: float = Port.particle(b, 0.0, 0.0)["land"]
		var what := "stick, drag %s" % str(drag)
		if not T.ok(at > 0.1 and at < 2.0, "%s: the particle lands within its life (at %s)" % [what, str(at)]):
			continue
		var p0 := Port.particle(b, 0.0, at)
		var l := Port.launch(b, p0["s"], p0["born"])
		T.near(p0["pos"], Port.flight(b, l[0], l[1], at)[0] * Vector3(1, 0, 1), what + ": at its landing it is where its flight meets the ground", 1e-5)
		var before: float = Port.particle(b, 0.0, at - 0.01)["pos"].y
		T.ok(before > 0.0 and before < 0.15, "%s: a hundredth of a second before, it is just above the ground (%s)" % [what, str(before)])
		for t in [at, at + 0.001, at + 0.5, 2.99]:
			var p := Port.particle(b, 0.0, t)
			T.eq(p["pos"], p0["pos"], "%s at %s: still where it landed" % [what, str(t)])
			T.eq(p["vel"], Vector3.ZERO, "%s at %s: no velocity" % [what, str(t)])
			T.eq(p["alive"], 1.0, "%s at %s: alive until its lifetime ends" % [what, str(t)])
		T.eq(Port.particle(b, 0.0, 3.0)["alive"], 0.0, what + ": gone when its lifetime ends")


static func test_die_ends_it_where_it_lands() -> void:
	for drag in [0.0, 1.5]:
		var b := _thrown({"on_ground": 0.0, "drag": drag})
		var at: float = Port.particle(b, 0.0, 0.0)["land"]
		var what := "die, drag %s" % str(drag)
		T.eq(Port.particle(b, 0.0, at - 0.001)["alive"], 1.0, what + ": alive just before it lands")
		for t in [at, at + 0.001, at + 1.0, 2.99]:
			T.eq(Port.particle(b, 0.0, t)["alive"], 0.0, "%s at %s: gone once it has landed" % [what, str(t)])
	var free := _thrown({"ground": Vector4.ZERO})
	T.eq(Port.particle(free, 0.0, 2.9)["alive"], 1.0, "without a ground it lives out its lifetime")
	T.ok(Port.particle(free, 0.0, 2.9)["pos"].y < -10.0, "and falls through where the ground would be")


static func _velocity_integrates(b: Dictionary, s: float, age: float, what: String, tol: float = 2e-5, from: float = 0.0) -> void:
	var n := 200
	var h := (age - from) / float(n)
	var sx := 0.0
	var sy := 0.0
	var sz := 0.0
	for i in n + 1:
		var v: Vector3 = Port.motion(b, s, 0.3, from + h * float(i))[1]
		var wgt := 1.0 if (i == 0 or i == n) else (4.0 if i % 2 == 1 else 2.0)
		sx += wgt * v.x
		sy += wgt * v.y
		sz += wgt * v.z
	var moved: Vector3 = Port.motion(b, s, 0.3, age)[0] - Port.motion(b, s, 0.3, from)[0]
	var integral := Vector3(sx, sy, sz) * (h / 3.0)
	T.near(moved, integral, "%s: the velocity integrates to the motion over %s..%s" % [what, str(from), str(age)], tol * (1.0 + moved.length()))


static func _seeds(b: Dictionary) -> Array:
	var out := []
	for id in [0.0, 1.0, 5.0, 11.0]:
		out.append(Port.life_seed(b, id, 0.0))
	return out


static func test_sway_velocity_matches_its_position() -> void:
	for planar in [0.0, 1.0]:
		var b := Port.burst({"sway": 0.4, "sway_rate": Vector2(0.8, 1.6), "speed": Vector2(1, 2), "gravity": Vector3(0, -2, 0), "planar": planar, "lifetime": Vector2(2, 3)})
		for s in _seeds(b):
			_velocity_integrates(b, s, 2.0, "sway (%s), seed %s" % ["2D" if planar > 0.5 else "3D", str(s)])
		var still := Port.burst({"sway": 0.4, "sway_rate": Vector2(1, 1), "speed": Vector2(0, 0), "planar": planar})
		var s0: float = _seeds(still)[1]
		T.near(Port.motion(still, s0, 0.0, 0.0)[0], Vector3.ZERO, "sway starts where the particle is born", 1e-6)
		for age in [0.2, 0.7, 1.3]:
			var p: Vector3 = Port.motion(still, s0, 0.0, age)[0]
			T.near(p.y, 0.0, "sway is horizontal (age %s)" % str(age), 1e-6)
			T.ok(p.length() <= 2.0 * 0.4 + 1e-5, "sway stays within twice its amplitude (age %s: %s)" % [str(age), str(p.length())])
			if planar > 0.5:
				T.near(Vector2(p.y, p.z), Vector2.ZERO, "in 2D sway is along x", 1e-6)
		T.near(Port.motion(still, s0, 0.0, 1.0)[0], Port.motion(still, s0, 0.0, 0.0)[0], "at a rate of one swing a second it is back after 1 s", 1e-5)


static func _rotate_sim(r: Vector3, k: Vector3, w: float, age: float, steps: int = 400) -> Vector3:
	var x := [float(r.x), float(r.y), float(r.z)]
	var kk := [float(k.x), float(k.y), float(k.z)]
	var h := age / float(steps)
	for i in steps:
		var k1 := _wx(kk, x, w)
		var k2 := _wx(kk, _add(x, k1, 0.5 * h), w)
		var k3 := _wx(kk, _add(x, k2, 0.5 * h), w)
		var k4 := _wx(kk, _add(x, k3, h), w)
		for j in 3:
			x[j] += h / 6.0 * (k1[j] + 2.0 * k2[j] + 2.0 * k3[j] + k4[j])
	return Vector3(x[0], x[1], x[2])


static func _wx(k: Array, r: Array, w: float) -> Array:
	return [w * (k[1] * r[2] - k[2] * r[1]), w * (k[2] * r[0] - k[0] * r[2]), w * (k[0] * r[1] - k[1] * r[0])]


static func _add(a: Array, b: Array, s: float) -> Array:
	return [a[0] + b[0] * s, a[1] + b[1] * s, a[2] + b[2] * s]


static func test_orbit_turns_at_its_rate_around_its_axis() -> void:
	var axis := Vector3(1, 2, 0.5).normalized()
	var origin := Vector3(0.3, -0.2, 0.5)
	var b := Port.burst({"speed": Vector2(0, 0), "emit_shape": 1.0, "emit_size": Vector3(1.2, 0, 0), "orbit": Vector2(90, 90), "orbit_axis": axis, "origin": origin})
	var w := deg_to_rad(90.0)
	for s in _seeds(b):
		var r0: Vector3 = Port.motion(b, s, 0.0, 0.0)[0] - origin
		var r0p := r0 - axis * r0.dot(axis)
		for age in [0.3, 1.0, 2.5]:
			var r: Vector3 = Port.motion(b, s, 0.0, age)[0] - origin
			var what := "orbit, seed %s, age %s" % [str(s), str(age)]
			T.near(r, _rotate_sim(r0, axis, w, age), what + ": against the simulated rotation", 2e-5)
			var rp := r - axis * r.dot(axis)
			T.near(rp.length(), r0p.length(), what + ": distance from the axis kept", 1e-5)
			T.near(r.dot(axis), r0.dot(axis), what + ": height along the axis kept", 1e-5)
			var turned := atan2(axis.dot(r0p.cross(rp)), r0p.dot(rp))
			T.near(Vector2(cos(turned), sin(turned)), Vector2(cos(w * age), sin(w * age)), what + ": turned by 90 degrees a second", 1e-5)
	var moving := Port.burst({"speed": Vector2(1, 3), "gravity": Vector3(0, -3, 0), "drag": 0.7, "orbit": Vector2(-120, 200), "orbit_axis": axis, "origin": origin, "emit_shape": 1.0, "emit_size": Vector3(0.5, 0, 0)})
	for s in _seeds(moving):
		_velocity_integrates(moving, s, 1.5, "orbit with a flight, seed %s" % str(s))


static func test_orbit_in_2d_is_clockwise_on_screen() -> void:
	var b := Port.burst({"planar": 1.0, "speed": Vector2(0, 0), "emit_shape": 1.0, "emit_size": Vector3(50, 0, 0), "orbit": Vector2(90, 90), "origin": Vector3(10, 20, 0)})
	for s in _seeds(b):
		var r0: Vector3 = Port.motion(b, s, 0.0, 0.0)[0] - Vector3(10, 20, 0)
		var r1: Vector3 = Port.motion(b, s, 0.0, 1.0)[0] - Vector3(10, 20, 0)
		T.near(r1, Vector3(-r0.y, r0.x, 0.0), "2D orbit of 90 degrees a second after 1 s, seed %s" % str(s), 1e-3)


static func test_attract_arrives_by_the_end_of_life() -> void:
	var origin := Vector3(0.5, 0.0, -0.3)
	var to := Vector3(1.0, 2.0, -1.0)
	for power in [1.0, 2.0, 0.5]:
		var base := {"speed": Vector2(1, 3), "gravity": Vector3(0, -4, 0), "drag": 0.5, "lifetime": Vector2(0.8, 1.6), "origin": origin, "attract_to": to, "attract_power": power, "emit_shape": 1.0, "emit_size": Vector3(0.4, 0, 0)}
		var plain := Port.burst(base)
		var full := Port.burst(base.merged({"attract": 1.0}))
		var half := Port.burst(base.merged({"attract": 0.5}))
		for s in _seeds(plain):
			var life := Port.life(plain, s)
			var what := "attract power %s, seed %s" % [str(power), str(s)]
			T.near(Port.motion(full, s, 0.0, life)[0], origin + to, what + ": attract 1 is at attract_to (from the emitter's center) when its life ends", 1e-5)
			var p_plain: Vector3 = Port.motion(plain, s, 0.0, life)[0]
			T.near(Port.motion(half, s, 0.0, life)[0], (p_plain + origin + to) * 0.5, what + ": attract 0.5 is halfway there", 1e-5)
			var mid: Vector3 = Port.motion(plain, s, 0.0, life * 0.5)[0]
			T.near(Port.motion(full, s, 0.0, life * 0.5)[0], mid.lerp(origin + to, pow(0.5, power)), what + ": halfway through its life the pull is 0.5^power", 1e-5)
			T.near(Port.motion(full, s, 0.0, 0.0)[0], Port.motion(plain, s, 0.0, 0.0)[0], what + ": no pull at birth", 1e-6)
			_velocity_integrates(full, s, life, what, 2e-5, life * 0.05)


static func _landing(overrides: Dictionary) -> Dictionary:
	var b := Port.burst({
		"speed": Vector2(2, 3), "dir": Vector3(0, 1, 0), "spread": 0.3, "gravity": Vector3(0, -9.8, 0),
		"origin": Vector3(0.0, 1.2, 0.0), "ground": Vector4(0, 1, 0, 0), "lifetime": Vector2(4, 4),
		"bounce": 0.55, "friction": 0.2,
	})
	for k in overrides:
		b[k] = overrides[k]
	return b


const EXTRAS := {"sway": 0.3, "sway_rate": Vector2(0.7, 1.1), "turbulence": 0.15, "orbit": Vector2(40, 70)}


static func test_extras_stop_at_the_landing_age_with_stick() -> void:
	var b := _landing(EXTRAS.merged({"on_ground": 1.0}))
	for s in _seeds(b):
		var at: float = Port.motion(b, s, 0.0, 0.0)[2]
		var p_land: Vector3 = Port.motion(b, s, 0.0, at)[0]
		for age in [at + 0.01, at + 0.4, 3.9]:
			var m := Port.motion(b, s, 0.0, age)
			T.eq(m[0], p_land, "stick with extras, seed %s, age %s: where it landed" % [str(s), str(age)])
			T.eq(m[1], Vector3.ZERO, "stick with extras, seed %s, age %s: still" % [str(s), str(age)])


static func test_extras_freeze_at_the_landing_age_with_bounce() -> void:
	var plain := _landing({"on_ground": 2.0})
	var b := _landing({"on_ground": 2.0, "sway": 0.3, "sway_rate": Vector2(0.7, 1.1), "orbit": Vector2(40, 70)})
	for s in _seeds(b):
		var at: float = Port.motion(b, s, 0.0, 0.0)[2]
		T.eq(at, Port.motion(plain, s, 0.0, 0.0)[2], "the extras do not change where it lands (seed %s)" % str(s))
		var w := deg_to_rad(lerpf(40.0, 70.0, Port.ph(s, 12.0)))
		var turn := Basis(Vector3.UP, w * at)
		var e0: Vector3 = Port.motion(b, s, 0.0, at)[0]
		var p0: Vector3 = Port.motion(plain, s, 0.0, at)[0]
		for age in [at + 0.05, at + 0.3, at + 0.9, 3.9]:
			var moved: Vector3 = Port.motion(b, s, 0.0, age)[0] - e0
			var plain_moved: Vector3 = Port.motion(plain, s, 0.0, age)[0] - p0
			T.near(moved, turn * plain_moved, "bounce with extras, seed %s, age %s: the bounce alone, turned by the frozen orbit" % [str(s), str(age)], 2e-5)
	var swaying := _landing({"on_ground": 2.0, "sway": 0.3, "turbulence": 0.15})
	for s in _seeds(swaying):
		var at: float = Port.motion(swaying, s, 0.0, 0.0)[2]
		for age in [at + 0.05, at + 0.5]:
			T.near(Port.motion(swaying, s, 0.0, age)[1], Port.motion(plain, s, 0.0, age)[1], "bounce with sway, seed %s, age %s: the bounce's velocity" % [str(s), str(age)], 1e-5)


static func test_velocity_after_landing_turns_with_the_frozen_orbit() -> void:
	var plain := _landing({"on_ground": 2.0})
	var b := _landing({"on_ground": 2.0, "orbit": Vector2(60, 60)})
	for s in _seeds(b):
		var at: float = Port.motion(b, s, 0.0, 0.0)[2]
		var turn := Basis(Vector3.UP, deg_to_rad(60.0) * at)
		var age := at + 0.1
		T.near(Port.motion(b, s, 0.0, age)[1], turn * Port.motion(plain, s, 0.0, age)[1], "after landing, a bouncing particle's velocity is turned by the frozen orbit (seed %s, landed at %s, age %s)" % [str(s), str(snappedf(at, 0.001)), str(snappedf(age, 0.001))], 1e-4)
