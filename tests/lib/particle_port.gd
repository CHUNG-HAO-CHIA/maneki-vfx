extends RefCounted

const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")

const NEVER := 1e9

const LINES := [
	"return id + b.seed * 131.0 + b.instance_seed;",
	"return floor((t - phase) / lmax);",
	"float birth = (id + born) / max(b.count, 1.0) * lmax + cycle * lmax;",
	"return mvfx_key(b, id) + cycle * 17.0;",
	"return disc < 0.0 ? 1e9 : 2.0 * h0 / (sqrt(disc) - vn);",
	"return gn < 0.0 ? (vn + sqrt(max(disc, 0.0))) / (-gn) : 1e9;",
	"a = 1.0 / k + (h0 * k + max(vn, 0.0)) / (-gn);",
	"float aq = 2.0 * (vn + sqrt(max(vn * vn - 2.0 * gn * h0, 0.0))) / (-gn);",
	"for (int i = 0; i < 10; i++) {",
	"a = max(a - h / dh, 0.0);",
	"return abs(miss) < 0.001 * (1.0 + h0 + abs(vn) * a) ? a : 1e9;",
	"float kb = floor(log(q) / log(e)) + 1.0;",
	"float s = tau - d1 * (1.0 - pow(e, kb - 1.0)) / (1.0 - e);",
	"float slid = f * d1 * (1.0 - pow(fe, kb - 1.0)) / (1.0 - fe);",
	"pos = pl + vt * (slid + ft * s) + n * (u * s - 0.5 * g * s * s);",
	"pos += side * b.sway * (sin(w * age + ph) - sin(ph));",
	"vel += side * b.sway * w * cos(w * age + ph) * moving;",
	"mvfx_extras(b, s, min(age, land), mvfx_life(b, s), age < land ? 1.0 : 0.0, pos, vel);",
	"vec3 rr = r * c + cross(k, r) * sn + k * dot(k, r) * (1.0 - c);",
	"float w = b.attract * pow(u, b.attract_power);",
	"vec3 to = b.origin + b.attract_to - pos;",
	"vec3 q = mix(d, mod(d + h, 2.0 * h) - h, b.wrap);",
	"float when = spawn_on < 0.5 ? land : (pb.on_ground < 0.5 ? min(land, life) : life);",
	"cycle -= mod(cycle - gen, max(u_gens, 1.0));",
]


static func _fract(x: float) -> float:
	return x - floor(x)


static func _mod(x: float, y: float) -> float:
	return x - y * floor(x / y)


static func hash21(p: Vector2) -> float:
	if f32_hash:
		return _hash21_f32(p.x, p.y)
	var q := Vector2(_fract(p.x * 123.34), _fract(p.y * 456.21))
	var d := q.dot(q + Vector2(45.32, 45.32))
	q += Vector2(d, d)
	return _fract(q.x * q.y)


static func ph(id: float, channel: float) -> float:
	if f32_hash:
		return _hash21_f32(_f(_f(_f(id) * _f(0.1031)) + _f(_f(channel) * _f(7.77))), _f(_f(_f(channel) * _f(3.33)) + _f(_f(id) * _f(0.0973))))
	return hash21(Vector2(id * 0.1031 + channel * 7.77, channel * 3.33 + id * 0.0973))


static var f32_hash := false


static func _f(x: float) -> float:
	return PackedFloat32Array([x])[0]


static func _hash21_f32(x: float, y: float) -> float:
	var qx := _f(_f(x) * _f(123.34))
	var qy := _f(_f(y) * _f(456.21))
	qx = _f(qx - floorf(qx))
	qy = _f(qy - floorf(qy))
	var d := _f(_f(qx * _f(qx + _f(45.32))) + _f(qy * _f(qy + _f(45.32))))
	qx = _f(qx + d)
	qy = _f(qy + d)
	var r := _f(qx * qy)
	return _f(r - floorf(r))


static func burst(overrides: Dictionary = {}) -> Dictionary:
	var b := {
		"count": 1.0, "seed": 1.0, "instance_seed": 0.0, "continuous": 0.0, "prewarm": 0.0, "window": 0.0,
		"lifetime": Vector2(0.3, 0.6), "speed": Vector2(2, 5), "dir": Vector3(0, 1, 0), "spread": 1.0, "radial": 0.0,
		"gravity": Vector3.ZERO, "drag": 0.0, "emit_shape": 0.0, "emit_size": Vector3.ZERO, "emit_angle": 360.0,
		"emit_sweep": 0.0, "turbulence": 0.0, "planar": 0.0, "origin": Vector3.ZERO, "ground": Vector4.ZERO,
		"on_ground": 0.0, "bounce": 0.4, "friction": 0.3, "orbit": Vector2.ZERO, "orbit_axis": Vector3(0, 1, 0),
		"attract": 0.0, "attract_to": Vector3.ZERO, "attract_power": 2.0, "sway": 0.0, "sway_rate": Vector2(0.5, 1.2),
		"volume": 0.0, "wrap": Vector3.ZERO, "follow": 1.0, "ahead": 0.0, "fade": 0.15, "margin": 0.0,
		"box": Vector3.ZERO, "launch": Vector3.ZERO, "spot": Vector3.ZERO, "cam": Vector3.ZERO, "cam_fwd": Vector3(0, 0, -1),
	}
	for k in overrides:
		b[k] = overrides[k]
	return b


static func from_material(m: ShaderMaterial, prefix: String = "u_", cam: Vector3 = Vector3.ZERO, fwd: Vector3 = Vector3(0, 0, -1), view_half: Vector2 = Vector2.ZERO) -> Dictionary:
	var b := burst()
	for p in Burst.PARAMS:
		var v = m.get_shader_parameter(prefix + Burst._uniform_name(p))
		if v != null:
			b[p[0]] = v
	var margin: float = b["margin"]
	var es: Vector3 = b["emit_size"]
	var auto := Vector2(view_half.x * 1.04 + margin, view_half.y * 1.04 + margin) if view_half.x > 0.0 else Vector2.ZERO
	b["box"] = Vector3(es.x if es.x > 0.0 else auto.x, es.y if es.y > 0.0 else auto.y, es.z)
	b["cam"] = cam
	b["cam_fwd"] = fwd
	var mode = m.get_shader_parameter("u_anchor") if prefix == "u_" else null
	if mode != null and float(mode) > 0.5:
		var tex = m.get_shader_parameter("u_anchor_tex")
		var img = tex.get_meta("mvfx_image", null) if tex is Texture2D else null
		b["anchor"] = {
			"mode": float(mode), "along": m.get_shader_parameter("u_emit_along"), "grid": m.get_shader_parameter("u_anchor_grid"),
			"baked": m.get_shader_parameter("u_anchor_baked"), "live": m.get_shader_parameter("u_anchor_live"),
			"inherit": float(m.get_shader_parameter("u_inherit")), "image": (img as Image).duplicate() if img is Image else null,
		}
	return b


const BOX_LINE := "\tvec3 auto_box = view_half.x > 0.0 ? vec3(view_half * 1.04 + vec2(p_margin), 0.0) : vec3(0.0);\n"


static func key(b: Dictionary, id: float) -> float:
	return id + b.seed * 131.0 + b.instance_seed


static func cycle_at(b: Dictionary, id: float, t: float) -> float:
	if b.continuous < 0.5:
		return 0.0
	var lmax: float = max(b.lifetime.y, 0.0001)
	var phase: float = (id + ph(key(b, id), 1.0)) / max(b.count, 1.0) * lmax
	return floor((t - phase) / lmax)


static func birth(b: Dictionary, id: float, cycle: float) -> Array:
	var born := ph(key(b, id), 1.0)
	if b.continuous < 0.5:
		return [0.0, born * b.window, born, 1.0]
	var lmax: float = max(b.lifetime.y, 0.0001)
	var t: float = (id + born) / max(b.count, 1.0) * lmax + cycle * lmax
	var happened := 0.0 if ((b.prewarm < 0.5 and t < 0.0) or t > b.window) else 1.0
	return [cycle, t, clampf(t / max(b.window, 0.0001), 0.0, 1.0), happened]


static func life_seed(b: Dictionary, id: float, cycle: float) -> float:
	return key(b, id) + cycle * 17.0


static func life(b: Dictionary, s: float) -> float:
	return lerpf(b.lifetime.x, b.lifetime.y, ph(s, 2.0))


static func launch(b: Dictionary, s: float, born: float) -> Array:
	var r1 := ph(s, 4.0)
	var r2 := ph(s, 5.0)
	var r3 := ph(s, 6.0)
	var r4 := ph(s, 7.0)
	var r5 := ph(s, 8.0)
	var axis: Vector3 = (b.dir + Vector3(0, 0.00001, 0)).normalized()
	var d := Vector3.ZERO
	if b.planar > 0.5:
		var a: float = atan2(axis.y, axis.x) + (r1 * 2.0 - 1.0) * b.spread * PI
		d = Vector3(cos(a), sin(a), 0.0)
	else:
		var ct: float = lerpf(cos(b.spread * PI), 1.0, r1)
		var st := sqrt(max(1.0 - ct * ct, 0.0))
		var phi := r2 * TAU
		var up := Vector3(0, 1, 0) if absf(axis.y) < 0.99 else Vector3(1, 0, 0)
		var tx := up.cross(axis).normalized()
		var ty := axis.cross(tx)
		d = axis * ct + (tx * cos(phi) + ty * sin(phi)) * st
	var o := Vector3.ZERO
	if b.emit_shape > 3.5:
		o = (Vector3(r3, r4, r5) * 2.0 - Vector3.ONE) * b.box
	elif b.emit_shape > 2.5:
		o = (Vector3(r3, r4, r5) * 2.0 - Vector3.ONE) * b.emit_size
	elif b.emit_shape > 1.5:
		var a: float = ((born if b.emit_sweep > 0.5 else r3) - 0.5) * deg_to_rad(b.emit_angle)
		o = Vector3(cos(a), sin(a), 0.0) * b.emit_size.x if b.planar > 0.5 else Vector3(sin(a), 0.0, -cos(a)) * b.emit_size.x
	elif b.emit_shape > 0.5:
		if b.planar > 0.5:
			var a := r3 * TAU
			o = Vector3(cos(a), sin(a), 0.0) * sqrt(r4) * b.emit_size.x
		else:
			var z := r3 * 2.0 - 1.0
			var a := r4 * TAU
			var rr := sqrt(max(1.0 - z * z, 0.0))
			o = Vector3(rr * cos(a), z, rr * sin(a)) * pow(r5, 0.3333) * b.emit_size.x
	if b.planar > 0.5:
		o.z = 0.0
	if b.radial > 0.0 and o.length_squared() > 0.0000001:
		d = d.lerp(o.normalized(), b.radial).normalized()
	o += b.origin + b.get("spot", Vector3.ZERO)
	return [o, d * lerpf(b.speed.x, b.speed.y, ph(s, 9.0)) + b.launch]


static func anchor_point(a: Dictionary, k: float, r: float) -> Vector3:
	var grid: Vector4 = a.grid
	var col: float = min(_mod(k, grid.x), grid.x - 1.0)
	var c: Color = (a.image as Image).get_pixel(int(col), int(r))
	var m: Projection = a.live if c.a > 0.5 else a.baked
	var q: Vector4 = m * Vector4(c.r, c.g, c.b, 1.0)
	return Vector3(q.x, q.y, q.z)


static func anchor(b: Dictionary, s: float, tb: float) -> Dictionary:
	var a: Dictionary = b.get("anchor", {})
	if a.is_empty() or a.mode < 0.5 or a.image == null:
		return b
	var grid: Vector4 = a.grid
	var x: float = (tb + grid.z) * grid.y
	var k := floorf(x)
	var f := x - k
	var r0 := 0.0
	var r1 := 0.0
	var along := 0.0
	if a.mode > 2.5:
		r0 = minf(floorf(ph(s, 21.0) * grid.w), grid.w - 1.0)
		r1 = r0
	elif a.mode > 1.5:
		r1 = 1.0
		along = lerpf(a.along.x, a.along.y, ph(s, 21.0))
	var p0 := anchor_point(a, k, r0).lerp(anchor_point(a, k, r1), along)
	var p1 := anchor_point(a, k + 1.0, r0).lerp(anchor_point(a, k + 1.0, r1), along)
	var out := b.duplicate()
	out["spot"] = p0.lerp(p1, f)
	out["launch"] = (b.launch as Vector3) + (p1 - p0) * grid.y * float(a.inherit)
	return out


static func drag_terms(k: float, age: float) -> Array:
	var x := k * age
	var e := exp(-x)
	var f1 := (1.0 - e) / k if x > 0.05 else age * (1.0 - x * 0.5 + x * x / 6.0)
	var f2 := (age - f1) / k if x > 0.05 else age * age * (0.5 - x / 6.0 + x * x / 24.0)
	return [e, f1, f2]


static func flight(b: Dictionary, o: Vector3, v0: Vector3, age: float) -> Array:
	var f := drag_terms(b.drag, age)
	return [o + v0 * f[1] + b.gravity * f[2], v0 * f[0] + b.gravity * f[1]]


static func _n(b: Dictionary) -> Vector3:
	return Vector3(b.ground.x, b.ground.y, b.ground.z)


static func land(b: Dictionary, o: Vector3, v0: Vector3) -> float:
	var n := _n(b)
	if n.length_squared() < 0.5:
		return NEVER
	var h0: float = n.dot(o) - b.ground.w
	var vn := n.dot(v0)
	var gn: float = n.dot(b.gravity)
	if h0 <= 0.0:
		if h0 < -0.0001 or vn <= 0.0:
			return 0.0
		h0 = 0.0
	var k: float = b.drag
	if k < 0.0001:
		var disc := vn * vn - 2.0 * gn * h0
		if vn < 0.0:
			return NEVER if disc < 0.0 else 2.0 * h0 / (sqrt(disc) - vn)
		return (vn + sqrt(max(disc, 0.0))) / (-gn) if gn < 0.0 else NEVER
	var a := 0.0
	if gn - k * vn < 0.0:
		if gn >= 0.0:
			return NEVER
		a = 1.0 / k + (h0 * k + max(vn, 0.0)) / (-gn)
		var aq := 2.0 * (vn + sqrt(max(vn * vn - 2.0 * gn * h0, 0.0))) / (-gn)
		var fq := drag_terms(k, aq)
		if h0 + vn * fq[1] + gn * fq[2] < 0.0:
			a = min(a, aq)
	elif vn >= 0.0:
		return NEVER
	for i in 10:
		var f := drag_terms(k, a)
		var h: float = h0 + vn * f[1] + gn * f[2]
		var dh: float = vn * f[0] + gn * f[1]
		if dh >= 0.0:
			return NEVER
		a = max(a - h / dh, 0.0)
	var fl := drag_terms(k, a)
	var miss: float = h0 + vn * fl[1] + gn * fl[2]
	return a if absf(miss) < 0.001 * (1.0 + h0 + absf(vn) * a) else NEVER


static func bounce(b: Dictionary, o: Vector3, v0: Vector3, at_land: float, age: float) -> Array:
	var n := _n(b)
	var fl := flight(b, o, v0, at_land)
	var pl: Vector3 = fl[0]
	var vl: Vector3 = fl[1]
	pl -= n * (n.dot(pl) - b.ground.w)
	var un: float = max(-n.dot(vl), 0.0)
	var vt: Vector3 = vl - n * n.dot(vl)
	var g: float = max(-n.dot(b.gravity), 0.0001)
	var e: float = b.bounce
	var f: float = max(1.0 - b.friction, 0.0001)
	var d1 := 2.0 * e * un / g
	var tau := age - at_land
	if e < 0.001 or tau >= d1 / (1.0 - e):
		return [pl + vt * (0.0 if e < 0.001 else f * d1 / (1.0 - f * e)), Vector3.ZERO]
	var q := 1.0 - tau * (1.0 - e) / d1
	var kb := floorf(log(q) / log(e)) + 1.0
	var s := tau - d1 * (1.0 - pow(e, kb - 1.0)) / (1.0 - e)
	var u := un * pow(e, kb)
	var fe := f * e
	var slid := f * d1 * (1.0 - pow(fe, kb - 1.0)) / (1.0 - fe)
	var ft := pow(f, kb)
	return [pl + vt * (slid + ft * s) + n * (u * s - 0.5 * g * s * s), vt * ft + n * (u - g * s)]


static func wander(age: float, rnd: float) -> Vector3:
	return Vector3(sin(age * 3.1 + rnd * 40.0), sin(age * 2.3 + rnd * 71.0 + 1.7), sin(age * 2.7 + rnd * 13.0 + 4.1))


static func turn(v: Vector3, k: Vector3, angle: float) -> Vector3:
	var c := cos(angle)
	var sn := sin(angle)
	return v * c + k.cross(v) * sn + k * k.dot(v) * (1.0 - c)


static func extras(b: Dictionary, s: float, age: float, life_s: float, moving: float, pos: Vector3, vel: Vector3) -> Array:
	if b.turbulence > 0.0:
		var rnd := ph(s, 3.0)
		var w := wander(age, rnd) - wander(0.0, rnd)
		if b.planar > 0.5:
			w.z = 0.0
		pos += w * b.turbulence
	if b.sway > 0.0:
		var w: float = TAU * lerpf(b.sway_rate.x, b.sway_rate.y, ph(s, 14.0))
		var phase := TAU * ph(s, 13.0)
		var da := TAU * ph(s, 15.0)
		var side := Vector3(1, 0, 0) if b.planar > 0.5 else Vector3(cos(da), 0.0, sin(da))
		pos += side * b.sway * (sin(w * age + phase) - sin(phase))
		vel += side * b.sway * w * cos(w * age + phase) * moving
	if b.orbit.x != 0.0 or b.orbit.y != 0.0:
		var k: Vector3 = Vector3(0, 0, 1) if b.planar > 0.5 else (b.orbit_axis as Vector3).normalized()
		var w := deg_to_rad(lerpf(b.orbit.x, b.orbit.y, ph(s, 12.0)))
		var r: Vector3 = pos - b.origin
		var rr := turn(r, k, w * age)
		vel = turn(vel, k, w * age) + w * k.cross(rr) * moving
		pos = b.origin + rr
	if b.attract > 0.0:
		var u := clampf(age / max(life_s, 0.0001), 0.0, 1.0)
		var w: float = b.attract * pow(u, b.attract_power)
		var dw: float = b.attract * b.attract_power * pow(max(u, 0.000001), b.attract_power - 1.0) / max(life_s, 0.0001)
		var to: Vector3 = b.origin + b.attract_to - pos
		vel = vel * (1.0 - w) + to * dw * moving
		pos += to * w
	return [pos, vel]


static func motion(b: Dictionary, s: float, born: float, age: float) -> Array:
	var l := launch(b, s, born)
	var at_land := land(b, l[0], l[1])
	var pv: Array
	if age < at_land:
		pv = flight(b, l[0], l[1], age)
	elif b.on_ground > 1.5:
		pv = bounce(b, l[0], l[1], at_land, age)
	else:
		pv = flight(b, l[0], l[1], at_land)
		if b.on_ground > 0.5:
			pv[1] = Vector3.ZERO
	pv = extras(b, s, min(age, at_land), life(b, s), 1.0 if age < at_land else 0.0, pv[0], pv[1])
	var n := _n(b)
	if n.length_squared() > 0.5:
		var h: float = n.dot(pv[0]) - b.ground.w
		pv[0] -= n * min(h, 0.0)
	return [pv[0], pv[1], at_land]


static func wrap(b: Dictionary, p: Vector3) -> Array:
	return wrap_volume(b, p)


static func wrap_volume(b: Dictionary, p: Vector3) -> Array:
	if b.volume < 0.5:
		return [p, 1.0]
	var c: Vector3 = (b.origin as Vector3).lerp(b.cam + b.cam_fwd * b.ahead, b.follow)
	var h := Vector3(max(b.box.x, 0.0001), max(b.box.y, 0.0001), max(b.box.z, 0.0001))
	var d := p - c
	var q := Vector3.ZERO
	var edge := Vector3.ONE
	for i in 3:
		var wrapped := _mod(d[i] + h[i], 2.0 * h[i]) - h[i]
		q[i] = lerpf(d[i], wrapped, b.wrap[i])
		edge[i] = lerpf(1.0, (h[i] - absf(q[i])) / h[i], b.wrap[i])
	var e: float = min(edge.x, min(edge.y, edge.z))
	return [c + q, smoothstep(0.0, b.fade, e) if b.fade > 0.0 else 1.0]


static func particle(b: Dictionary, id: float, t: float) -> Dictionary:
	var bi := birth(b, id, cycle_at(b, id, t))
	var age: float = t - bi[1]
	var s := life_seed(b, id, bi[0])
	b = anchor(b, s, bi[1])
	var life_s := life(b, s)
	var m := motion(b, s, bi[2], max(age, 0.0))
	var alive: float = bi[3]
	if age < 0.0 or age >= life_s or (b.on_ground < 0.5 and age >= m[2]):
		alive = 0.0
	return {"pos": m[0], "vel": m[1], "age01": clampf(age / max(life_s, 0.0001), 0.0, 1.0), "rnd": ph(s, 3.0), "alive": alive, "age": age, "s": s, "born": bi[2], "land": m[2], "cycle": bi[0], "life": life_s, "birth": bi[1], "spot": b.get("spot", Vector3.ZERO), "burst": b}


static func event(pb: Dictionary, pid: float, cycle: float, spawn_on: float) -> Array:
	var bi := birth(pb, pid, cycle)
	var s := life_seed(pb, pid, bi[0])
	var life_s := life(pb, s)
	var l := launch(pb, s, bi[2])
	var at_land := land(pb, l[0], l[1])
	var when: float = at_land if spawn_on < 0.5 else (min(at_land, life_s) if pb.on_ground < 0.5 else life_s)
	var ok := 1.0 if (bi[3] > 0.5 and (spawn_on > 0.5 or at_land < life_s)) else 0.0
	return [bi[1] + when, when, ok, bi[2]]


static func child(b: Dictionary, pb: Dictionary, id: float, t: float, link: Dictionary) -> Dictionary:
	var per: float = max(link.get("per", 1.0), 1.0)
	var gens: float = max(link.get("gens", 1.0), 1.0)
	var spawn_on: float = link.get("spawn_on", 0.0)
	var slot := floorf(id / per)
	var pid := floorf(slot / gens)
	var gen := slot - pid * gens
	var cycle := cycle_at(pb, pid, t)
	cycle -= _mod(cycle - gen, gens)
	var ev := event(pb, pid, cycle, spawn_on)
	var pm := motion(pb, life_seed(pb, pid, cycle if pb.continuous > 0.5 else 0.0), ev[3], ev[1])
	var wr := wrap_volume(pb, pm[0])
	var cb := b.duplicate()
	cb["origin"] = b.origin + wr[0]
	cb["launch"] = link.get("inherit", 0.0) * pm[1]
	var age: float = t - ev[0]
	var s := life_seed(cb, id, cycle)
	var life_s := life(cb, s)
	var m := motion(cb, s, 0.0, max(age, 0.0))
	var alive: float = ev[2]
	if age < 0.0 or age >= life_s or (cb.on_ground < 0.5 and age >= m[2]):
		alive = 0.0
	return {"pos": m[0], "vel": m[1], "age01": clampf(age / max(life_s, 0.0001), 0.0, 1.0), "rnd": ph(s, 3.0), "alive": alive, "age": age, "s": s, "born": 0.0, "land": m[2], "fade": wr[1], "origin": cb.origin, "parent_id": pid, "parent_cycle": cycle, "event_time": ev[0], "burst": cb}
