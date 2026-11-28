extends RefCounted

const T := preload("../lib/t.gd")
const Port := preload("../lib/particle_port.gd")

const NEVER := 1e9
const UP := Vector3(0, 1, 0)

const DRAGS := [0.0001, 0.0003, 0.001, 0.003, 0.01, 0.03, 0.1, 0.3, 1.0, 3.0, 10.0, 40.0]
const DRAG_HEIGHTS := [0.01, 0.5, 10.0]
const DRAG_LAUNCHES := [12.0, 2.0, 0.0, -1.0, -15.0]
const G := -9.8


static func sim_land(h0: float, vn: float, gn: float, k: float, horizon: float, dt: float) -> float:
	if h0 < 0.0 or (h0 == 0.0 and vn <= 0.0):
		return 0.0
	var h := h0
	var v := vn
	var steps := int(ceil(horizon / dt))
	for i in steps:
		if gn >= 0.0 and (v >= 0.0 or (k > 0.0 and h > -v / k)):
			return NEVER
		var a1 := gn - k * v
		var v2 := v + 0.5 * dt * a1
		var a2 := gn - k * v2
		var v3 := v + 0.5 * dt * a2
		var a3 := gn - k * v3
		var v4 := v + dt * a3
		var hn := h + dt * (v + 2.0 * v2 + 2.0 * v3 + v4) / 6.0
		if hn <= 0.0:
			var lo := 0.0
			var hi := dt
			for j in 60:
				var mid := 0.5 * (lo + hi)
				if _rk4(h, v, gn, k, mid)[0] <= 0.0:
					hi = mid
				else:
					lo = mid
			return float(i) * dt + 0.5 * (lo + hi)
		v = v + dt * (a1 + 2.0 * a2 + 2.0 * a3 + gn - k * v4) / 6.0
		h = hn
	return NEVER


static func _rk4(h: float, v: float, gn: float, k: float, dt: float) -> Array:
	var a1 := gn - k * v
	var v2 := v + 0.5 * dt * a1
	var a2 := gn - k * v2
	var v3 := v + 0.5 * dt * a2
	var a3 := gn - k * v3
	var v4 := v + dt * a3
	var a4 := gn - k * v4
	return [h + dt * (v + 2.0 * v2 + 2.0 * v3 + v4) / 6.0, v + dt * (a1 + 2.0 * a2 + 2.0 * a3 + a4) / 6.0]


static func _dot(a: Vector3, b: Vector3) -> float:
	return float(a.x) * float(b.x) + float(a.y) * float(b.y) + float(a.z) * float(b.z)


static func _ground_burst(n: Vector3, w: float, g: Vector3, k: float) -> Dictionary:
	return Port.burst({"ground": Vector4(n.x, n.y, n.z, w), "gravity": g, "drag": k})


static func _tangents(n: Vector3) -> Array:
	var t1 := (Vector3(1, 0, 0) if absf(n.x) < 0.9 else Vector3(0, 0, 1)).cross(n).normalized()
	return [t1, n.cross(t1)]


static func _no_drag_grounds() -> Array:
	var tilt := Vector3(0.3, 0.9, 0.1).normalized()
	var t := _tangents(tilt)
	return [
		[UP, 0.0, Vector3(0, -9.8, 0), "level, gravity -9.8 (a number)", 1.0],
		[UP, 0.0, Vector3(2.0, -9.0, 1.0), "level, gravity [2, -9, 1]", 1.0],
		[UP, 0.0, Vector3(0, -1.5, 0), "level, weak gravity", 1.0],
		[tilt, 0.2, tilt * -9.8, "tilted, gravity along -n", 1.0],
		[tilt, 0.2, tilt * -6.0 + t[0] * 3.0, "tilted, gravity with a pull along it", 1.0],
		[Vector3(0, -1, 0), -400.0, Vector3(0, 900, 0), "2D (pixels, y down)", 100.0],
	]


static func _no_drag_cases() -> Array:
	var out := []
	for gr in _no_drag_grounds():
		var n: Vector3 = gr[0]
		var w: float = gr[1]
		var g: Vector3 = gr[2]
		var unit: float = gr[4]
		var t := _tangents(n)
		var b := _ground_burst(n, w, g, 0.0)
		var i := 0
		for h in [0.01, 0.3, 1.0, 5.0]:
			for s in [8.0, 1.5, 0.0, -1.5, -8.0]:
				var side := 3.0 if i % 2 == 1 else 0.0
				i += 1
				var o: Vector3 = n * (w + h * unit) + (t[0] * 1.3 - t[1] * 0.7) * unit
				var v0: Vector3 = (n * s + t[0] * side) * unit
				out.append([b, o, v0, "%s: height %s, speed along the normal %s, along the ground %s" % [gr[3], str(h * unit), str(s * unit), str(side * unit)]])
	return out


static func _sim_case(b: Dictionary, o: Vector3, v0: Vector3, horizon: float, dt: float) -> float:
	var n := Vector3(b.ground.x, b.ground.y, b.ground.z)
	return sim_land(_dot(n, o) - float(b.ground.w), _dot(n, v0), _dot(n, b.gravity), b.drag, horizon, dt)


static func _height(b: Dictionary, p: Vector3) -> float:
	return _dot(Vector3(b.ground.x, b.ground.y, b.ground.z), p) - float(b.ground.w)


static func test_land_without_drag_matches_step_simulation() -> void:
	var bad := []
	var worst := 0.0
	for c in _no_drag_cases():
		var b: Dictionary = c[0]
		var o: Vector3 = c[1]
		var v0: Vector3 = c[2]
		var want := _sim_case(b, o, v0, 30.0, 0.004)
		var got: float = Port.land(b, o, v0)
		if (want >= NEVER) != (got >= NEVER):
			bad.append("%s: simulation %s, land() %s" % [c[3], str(want), str(got)])
			continue
		if want >= NEVER:
			continue
		worst = maxf(worst, absf(got - want) / (1.0 + want))
		if absf(got - want) > 1e-5 * (1.0 + want):
			bad.append("%s: lands at %s, land() says %s" % [c[3], str(want), str(got)])
		var scale: float = 1.0 + o.length() + v0.length() * got
		var h := _height(b, Port.flight(b, o, v0, got)[0])
		if absf(h) > 2e-6 * scale:
			bad.append("%s: at land() the flight is %s off the ground" % [c[3], str(h)])
	T.ok(bad.is_empty(), "land() without drag against the step simulation: %s" % "; ".join(bad))
	T.ok(worst < 1e-5, "worst landing-age error %s (relative to 1 + age)" % str(worst))


static func test_land_without_drag_edges() -> void:
	var tilt := Vector3(0.3, 0.9, 0.1).normalized()
	for gr in [[UP, 0.0], [tilt, 0.2]]:
		var n: Vector3 = gr[0]
		var w: float = gr[1]
		var t := _tangents(n)
		var b := _ground_burst(n, w, n * -9.8, 0.0)
		var on: Vector3 = n * w + t[0] * 0.8
		var what := "normal %s" % str(n)
		T.near(Port.land(b, on, n * 4.0 + t[1]), 2.0 * 4.0 / 9.8, what + ": born on the ground and launched up lands after 2 v / g", 1e-5)
		T.near(_sim_case(b, on, n * 4.0, 5.0, 0.004), 2.0 * 4.0 / 9.8, what + ": and so does the simulation", 1e-6)
		T.near(Port.land(b, on, n * -2.0), 0.0, what + ": born on the ground and launched into it lands at once", 1e-4)
		T.near(Port.land(b, on, t[0] * 3.0), 0.0, what + ": born on the ground and launched along it lands at once", 1e-4)
		T.eq(Port.land(b, on - n * 0.5, n * 6.0), 0.0, what + ": born under the ground and launched up lands at 0")
		T.eq(Port.land(b, on - n * 0.5, n * -6.0), 0.0, what + ": born under the ground and launched down lands at 0")
		var up := _ground_burst(n, w, n * 5.0, 0.0)
		T.eq(Port.land(up, on + n, n * 2.0), NEVER, what + ": gravity away from the ground, launched away: never")
		T.eq(Port.land(up, on + n, n * -2.0), NEVER, what + ": gravity away from the ground turns it back before it reaches it: never")
		T.eq(_sim_case(up, on + n, n * -2.0, 10.0, 0.004), NEVER, what + ": and the simulation agrees")
		T.near(Port.land(up, on + n, n * -4.0), _sim_case(up, on + n, n * -4.0, 10.0, 0.004), what + ": launched hard enough against the pull, it reaches the ground", 1e-6)
		var none := _ground_burst(n, w, Vector3.ZERO, 0.0)
		T.eq(Port.land(none, on + n, n * 2.0), NEVER, what + ": no gravity, launched away: never")
		T.near(Port.land(none, on + n, n * -2.0), 0.5, what + ": no gravity, launched at it from 1 at 2: lands at 0.5", 1e-6)
	var flat := Port.burst({"gravity": Vector3(0, -9.8, 0)})
	T.eq(Port.land(flat, Vector3(0, 1, 0), Vector3(0, -3, 0)), NEVER, "no ground: never")


static func _drag_dt(k: float) -> float:
	return minf(0.002, 0.02 / k)


static func _drag_cases() -> Array:
	var out := []
	for k in DRAGS:
		var b := _ground_burst(UP, 0.0, Vector3(0, G, 0), k)
		for h in DRAG_HEIGHTS:
			for vn in DRAG_LAUNCHES:
				var o := Vector3(0.4, h, -0.2)
				var v0 := Vector3(1.1, vn, 0.3)
				out.append([float(o.y), float(v0.y), float(b.gravity.y), k, o, v0, b])
		for c in [[1.0, 1.0, 2.0], [1.0, -1.0, 2.0], [2.0 / k + 0.5, -2.0, 0.0]]:
			var bp := _ground_burst(UP, 0.0, Vector3(0, c[2], 0), k)
			var o2 := Vector3(0.0, c[0], 0.0)
			var v2 := Vector3(0.5, c[1], 0.0)
			if float(o2.y) < 50.0:
				out.append([float(o2.y), float(v2.y), float(bp.gravity.y), k, o2, v2, bp])
	return out


static func _what(c: Array) -> String:
	return "drag %s, height %s, speed along the normal %s, gravity %s" % [str(c[3]), str(c[0]), str(c[1]), str(c[2])]


static var _ref_cache: Array = []


static func _references() -> Array:
	if _ref_cache.is_empty():
		for c in _drag_cases():
			var horizon := 60.0
			_ref_cache.append(sim_land(c[0], c[1], c[2], c[3], horizon, _drag_dt(c[3])))
	return _ref_cache


const DRAG_TOL := 1e-6


static func _measure_drag() -> Dictionary:
	var cases := _drag_cases()
	var refs := _references()
	var out := {"worst": 0.0, "worst_case": "", "worst_h": 0.0, "bad": [], "good": [], "missed": 0, "strayed": 0}
	var per_drag := {}
	for i in cases.size():
		var c: Array = cases[i]
		var want: float = refs[i]
		var got: float = Port.land(c[6], c[4], c[5])
		var problem := ""
		if want >= NEVER or got >= NEVER:
			if want < NEVER:
				problem = "lands at %s, land() never (1e9)" % str(snappedf(want, 0.0001))
				out["missed"] += 1
			elif got < NEVER:
				problem = "never lands, land() says %s" % str(got)
				out["strayed"] += 1
		else:
			var err := absf(got - want) / (1.0 + want)
			var h := _height(c[6], Port.flight(c[6], c[4], c[5], got)[0])
			if err > DRAG_TOL:
				problem = "lands at %s, land() says %s (%s off the ground then)" % [str(snappedf(want, 0.0001)), str(snappedf(got, 0.0001)), str(snappedf(h, 0.000001))]
				out["strayed"] += 1
			else:
				out["worst_h"] = maxf(out["worst_h"], absf(h) / (1.0 + absf(c[0]) + absf(c[1]) * got))
				if err > out["worst"]:
					out["worst"] = err
					out["worst_case"] = "%s: %s vs %s" % [_what(c), str(got), str(want)]
		if problem == "":
			out["good"].append(i)
			continue
		var key := str(c[3])
		if not per_drag.has(key):
			per_drag[key] = []
		per_drag[key].append("height %s speed %s gravity %s: %s" % [str(snappedf(c[0], 0.001)), str(c[1]), str(snappedf(c[2], 0.01)), problem])
	for key in per_drag:
		var list: Array = per_drag[key]
		out["bad"].append("drag %s, %d case%s (%s%s)" % [key, list.size(), "" if list.size() == 1 else "s", "; ".join(list.slice(0, 2)), "; ..." if list.size() > 2 else ""])
	return out


static func test_land_with_drag_matches_rk4() -> void:
	var m := _measure_drag()
	var bad: Array = m["bad"]
	T.ok(bad.is_empty(), "mvfx_land with drag: %d of %d cases never land though the RK4 flight does, %d stray beyond %s of 1 + age: %s" % [m["missed"], _drag_cases().size(), m["strayed"], str(DRAG_TOL), " | ".join(bad)])
	T.ok(m["worst"] <= DRAG_TOL, "worst landing-age error where land() agrees: %s (%s)" % [str(m["worst"]), m["worst_case"]])
	T.ok(m["worst_h"] <= 2e-6, "where land() agrees the flight is on the ground then: worst %s off (of 1 + height + speed x age; positions are 32-bit vectors)" % str(m["worst_h"]))


static func land_f32(h0: float, vn: float, gn: float, k: float, exp_ulps: float = 0.0) -> float:
	h0 = _f32(h0)
	vn = _f32(vn)
	gn = _f32(gn)
	k = _f32(k)
	if h0 <= 0.0:
		if h0 < -0.0001 or vn <= 0.0:
			return 0.0
		h0 = 0.0
	var a := 0.0
	if _f32(gn - _f32(k * vn)) < 0.0:
		if gn >= 0.0:
			return NEVER
		a = _f32(_f32(1.0 / k) + _f32(_f32(_f32(h0 * k) + maxf(vn, 0.0)) / -gn))
		var aq := _f32(_f32(2.0 * _f32(vn + _f32(sqrt(maxf(_f32(_f32(vn * vn) - _f32(_f32(2.0 * gn) * h0)), 0.0))))) / -gn)
		var fq := _drag_f32(k, aq, exp_ulps)
		if _f32(_f32(h0 + _f32(vn * fq[1])) + _f32(gn * fq[2])) < 0.0:
			a = minf(a, aq)
	elif vn >= 0.0:
		return NEVER
	for i in 10:
		var f := _drag_f32(k, a, exp_ulps)
		var h := _f32(_f32(h0 + _f32(vn * f[1])) + _f32(gn * f[2]))
		var dh := _f32(_f32(vn * f[0]) + _f32(gn * f[1]))
		if dh >= 0.0:
			return NEVER
		a = maxf(_f32(a - _f32(h / dh)), 0.0)
	var fl := _drag_f32(k, a, exp_ulps)
	var miss := _f32(_f32(h0 + _f32(vn * fl[1])) + _f32(gn * fl[2]))
	return a if absf(miss) < _f32(0.001 * _f32(_f32(1.0 + h0) + _f32(absf(vn) * a))) else NEVER


static func _drag_f32(k: float, age: float, exp_ulps: float) -> Array:
	var x := _f32(k * age)
	var e := _f32(exp(-x))
	if e > 0.0:
		e = _f32(e + exp_ulps * pow(2.0, floorf(log(e) / log(2.0)) - 23.0))
	var f1 := 0.0
	var f2 := 0.0
	if x > _f32(0.05):
		f1 = _f32(_f32(1.0 - e) / k)
		f2 = _f32(_f32(age - f1) / k)
	else:
		f1 = _f32(age * _f32(_f32(1.0 - _f32(x * 0.5)) + _f32(_f32(x * x) / 6.0)))
		f2 = _f32(_f32(age * age) * _f32(_f32(0.5 - _f32(x / 6.0)) + _f32(_f32(x * x) / 24.0)))
	return [e, f1, f2]


static func _f32(x: float) -> float:
	return PackedFloat32Array([x])[0]


const DRAG_TOL_F32 := 1e-4


static func test_land_with_drag_in_32_bit_floats() -> void:
	var cases := _drag_cases()
	var refs := _references()
	var m := _measure_drag()
	var worst := 0.0
	var worst_case := ""
	var bad := []
	for i in m["good"]:
		var c: Array = cases[i]
		var want: float = refs[i]
		for ulps in [0.0, 3.0, -3.0]:
			var got := land_f32(c[0], c[1], c[2], c[3], ulps)
			if (want >= NEVER) != (got >= NEVER):
				bad.append("%s, exp%+d ulp: simulation %s, 32-bit land %s" % [_what(c), int(ulps), str(want), str(got)])
				continue
			if want >= NEVER:
				continue
			var err := absf(got - want) / (1.0 + want)
			if err > worst:
				worst = err
				worst_case = "%s, exp%+d ulp: %s vs %s" % [_what(c), int(ulps), str(got), str(want)]
			if err > DRAG_TOL_F32:
				bad.append("%s, exp%+d ulp: lands at %s, 32-bit land %s" % [_what(c), int(ulps), str(want), str(got)])
	T.ok(bad.is_empty(), "mvfx_land in 32-bit floats strays from the RK4 landing: %s" % "; ".join(bad))
	T.ok(worst <= DRAG_TOL_F32, "worst 32-bit landing-age error %s (%s)" % [str(worst), worst_case])


static func sim_bounce(n: Vector3, w: float, g: float, o: Vector3, v0: Vector3, e: float, friction: float, min_rise: float, dt: float = 0.001) -> Dictionary:
	var nn := [float(n.x), float(n.y), float(n.z)]
	var p := [float(o.x), float(o.y), float(o.z)]
	var v := [float(v0.x), float(v0.y), float(v0.z)]
	var acc := [-g * nn[0], -g * nn[1], -g * nn[2]]
	var contacts := []
	var age := 0.0
	var sim := {"n": nn, "w": w, "acc": acc, "o": p.duplicate(), "v0": v.duplicate(), "contacts": contacts, "rest": NEVER}
	var steps := 0
	while steps < 400000:
		steps += 1
		var q := _ballistic(p, v, acc, dt)
		if _h(nn, w, q[0]) > 0.0:
			p = q[0]
			v = q[1]
			age += dt
			continue
		var lo := 0.0
		var hi := dt
		for i in 64:
			var mid := 0.5 * (lo + hi)
			if _h(nn, w, _ballistic(p, v, acc, mid)[0]) <= 0.0:
				hi = mid
			else:
				lo = mid
		var at := _ballistic(p, v, acc, hi)
		p = at[0]
		v = at[1]
		age += hi
		var vn: float = v[0] * nn[0] + v[1] * nn[1] + v[2] * nn[2]
		var out := [0.0, 0.0, 0.0]
		for i in 3:
			out[i] = (v[i] - vn * nn[i]) * (1.0 - friction) - e * vn * nn[i]
		v = out
		var hp: float = _h(nn, w, p)
		for i in 3:
			p[i] -= hp * nn[i]
		contacts.append([age, p.duplicate(), v.duplicate()])
		var up: float = -e * vn
		if up * up / (2.0 * g) < min_rise:
			sim["rest"] = age
			break
	return sim


static func _h(nn: Array, w: float, p: Array) -> float:
	return nn[0] * p[0] + nn[1] * p[1] + nn[2] * p[2] - w


static func _ballistic(p: Array, v: Array, acc: Array, t: float) -> Array:
	var q := [0.0, 0.0, 0.0]
	var u := [0.0, 0.0, 0.0]
	for i in 3:
		q[i] = p[i] + v[i] * t + 0.5 * acc[i] * t * t
		u[i] = v[i] + acc[i] * t
	return [q, u]


static func state_at(sim: Dictionary, age: float) -> Array:
	var p: Array = sim["o"]
	var v: Array = sim["v0"]
	var since := 0.0
	for c in sim["contacts"]:
		if c[0] > age:
			break
		since = c[0]
		p = c[1]
		v = c[2]
	var q := _ballistic(p, v, sim["acc"], age - since)
	return [Vector3(q[0][0], q[0][1], q[0][2]), Vector3(q[1][0], q[1][1], q[1][2])]


static func port_bounce(b: Dictionary, o: Vector3, v0: Vector3, age: float) -> Array:
	var at := Port.land(b, o, v0)
	return Port.flight(b, o, v0, age) if age < at else Port.bounce(b, o, v0, at, age)


static func _bounce_cases() -> Array:
	var tilt := Vector3(0.2, 0.95, -0.15).normalized()
	var t := _tangents(tilt)
	return [
		[UP, 0.0, 9.8, Vector3(0, 1.2, 0), Vector3(1.5, 2.5, -0.5), 0.55, 0.2, "level, the fixture's bounce", 1.0],
		[tilt, 0.3, 9.8, tilt * 1.3 + t[0], tilt * 1.0 + t[0] * 2.0 + t[1] * 0.5, 0.8, 0.05, "tilted, lively", 1.0],
		[UP, 0.0, 9.8, Vector3(0.3, 2.0, 0), Vector3(0.0, -6.0, 3.0), 0.3, 0.6, "level, thrown down, dull", 1.0],
		[UP, 0.0, 9.8, Vector3(0.5, 0.0, 0.5), Vector3(1.0, 3.0, 0.0), 0.5, 0.3, "born on the ground, launched up", 1.0],
		[UP, 0.0, 9.8, Vector3(0, 0.6, 0), Vector3(0.7, 1.0, 0.2), 0.9, 0.1, "level, bounce 0.9", 1.0],
		[Vector3(0, -1, 0), -300.0, 900.0, Vector3(0, 0, 0), Vector3(200, -400, 0), 0.6, 0.3, "2D (pixels)", 100.0],
	]


static func test_bounce_matches_step_simulation() -> void:
	var bad := []
	var worst_p := 0.0
	var worst_v := 0.0
	for c in _bounce_cases():
		var n: Vector3 = c[0]
		var unit: float = c[8]
		var b := Port.burst({"ground": Vector4(n.x, n.y, n.z, c[1]), "gravity": n * -float(c[2]), "on_ground": 2.0, "bounce": c[5], "friction": c[6]})
		var sim := sim_bounce(n, c[1], c[2], c[3], c[4], c[5], c[6], 1e-5 * unit)
		var stop: float = sim["rest"]
		if not T.ok(stop < NEVER, "%s: the simulation comes to rest" % c[7]):
			continue
		var ages := []
		for i in 200:
			ages.append(stop * float(i) / 200.0)
		var contacts: Array = sim["contacts"]
		for i in contacts.size():
			var d: float = contacts[i][0]
			var before: float = d - (contacts[i - 1][0] if i > 0 else 0.0)
			var after: float = (contacts[i + 1][0] if i + 1 < contacts.size() else stop) - d
			var off := maxf(1e-3 * minf(before, after), 2e-6)
			ages.append(d - off)
			ages.append(d + off)
		var scale_p: float = unit * 2e-5
		var scale_v: float = unit * 1e-4
		for age in ages:
			if age >= stop or age < 0.0:
				continue
			var want := state_at(sim, age)
			var got := port_bounce(b, c[3], c[4], age)
			var dp: float = (got[0] - want[0]).length()
			var dv: float = (got[1] - want[1]).length()
			worst_p = maxf(worst_p, dp / unit)
			worst_v = maxf(worst_v, dv / unit)
			if dp > scale_p or dv > scale_v:
				bad.append("%s at age %s: position %s vs %s, velocity %s vs %s" % [c[7], str(age), str(got[0]), str(want[0]), str(got[1]), str(want[1])])
				break
	T.ok(bad.is_empty(), "bounce() strays from the stepped ball: %s" % "; ".join(bad))
	T.ok(worst_p <= 2e-5 and worst_v <= 1e-4, "worst bounce error (per unit of the case's scale): position %s, velocity %s" % [str(worst_p), str(worst_v)])


static func test_bounce_rests_at_the_series_sum() -> void:
	for c in _bounce_cases():
		var n: Vector3 = c[0]
		var unit: float = c[8]
		var g: float = c[2]
		var e: float = c[5]
		var f: float = 1.0 - float(c[6])
		var b := Port.burst({"ground": Vector4(n.x, n.y, n.z, c[1]), "gravity": n * -g, "on_ground": 2.0, "bounce": e, "friction": c[6]})
		var at: float = Port.land(b, c[3], c[4])
		var fl := Port.flight(b, c[3], c[4], at)
		var vl: Vector3 = fl[1]
		var pl: Vector3 = fl[0] - n * _height(b, fl[0])
		var un := -_dot(n, vl)
		var vt: Vector3 = vl + n * un
		var d1 := 2.0 * e * un / g
		var slide := 0.0
		for j in range(1, 2000):
			slide += pow(f, j) * d1 * pow(e, j - 1)
		var rest_age := at + d1 / (1.0 - e)
		for age in [rest_age + 1e-6, rest_age + 0.5, rest_age + 10.0]:
			var got := port_bounce(b, c[3], c[4], age)
			T.near(got[0], pl + vt * slide, "%s: at rest (age %s) at the landing point plus the series of slides" % [c[7], str(age)], 2e-5 * unit)
			T.eq(got[1], Vector3.ZERO, "%s: at rest, no velocity" % c[7])
		var sim := sim_bounce(n, c[1], g, c[3], c[4], e, c[6], 1e-7 * unit)
		var last: Array = sim["contacts"][-1]
		var p_last := Vector3(last[1][0], last[1][1], last[1][2])
		var k_done: int = (sim["contacts"] as Array).size()
		var tail := 0.0
		for j in range(k_done, 2000):
			tail += pow(f, j) * d1 * pow(e, j - 1)
		T.ok(((pl + vt * slide) - p_last).length() <= vt.length() * tail + 2e-5 * unit, "%s: the stepped ball's last contact is within the series' tail (%s) of the rest point: %s vs %s" % [c[7], str(vt.length() * tail), str(p_last), str(pl + vt * slide)])


static func test_bounce_zero_rests_where_it_lands() -> void:
	var b := Port.burst({"ground": Vector4(0, 1, 0, 0), "gravity": Vector3(0, -9.8, 0), "on_ground": 2.0, "bounce": 0.0, "friction": 0.3})
	var o := Vector3(0, 1, 0)
	var v0 := Vector3(2, 1, 0)
	var at := Port.land(b, o, v0)
	var pl: Vector3 = Port.flight(b, o, v0, at)[0]
	pl.y = 0.0
	for age in [at, at + 0.01, at + 3.0]:
		var got := port_bounce(b, o, v0, age)
		T.near(got[0], pl, "bounce 0 at age %s: where it landed" % str(age), 1e-5)
		T.eq(got[1], Vector3.ZERO, "bounce 0 at age %s: still" % str(age))
