extends RefCounted

const T := preload("../lib/t.gd")
const Port := preload("../lib/particle_port.gd")

const BOX := Vector3(4, 3, 5)


static func _volume(overrides: Dictionary = {}) -> Dictionary:
	var b := Port.burst({"volume": 1.0, "box": BOX, "emit_size": BOX, "wrap": Vector3(1, 1, 1), "follow": 1.0, "ahead": 0.0, "fade": 0.15, "origin": Vector3(0.5, 0.0, -1.0)})
	for k in overrides:
		b[k] = overrides[k]
	return b


static func _wrap_into(p: Vector3, c: Vector3, h: Vector3, axes: Vector3) -> Vector3:
	var q := p
	for i in 3:
		if axes[i] < 0.5:
			continue
		while q[i] >= c[i] + h[i]:
			q[i] -= 2.0 * h[i]
		while q[i] < c[i] - h[i]:
			q[i] += 2.0 * h[i]
	return q


static func _cam(t: float) -> Vector3:
	return Vector3(2.3 * t + 0.7 * sin(1.3 * t), 0.4 * sin(t), -7.1 * t)


static func _raw(t: float, i: int) -> Vector3:
	var fi := float(i)
	return Vector3(-1.5 + 0.37 * fi, 0.8 - 0.21 * fi, 0.9 * fi - 2.0) + Vector3(0.6 - 0.1 * fi, -2.5, 0.35 * fi) * t + Vector3(0, -0.3, 0) * t * t


static func test_wrap_once_equals_wrapping_every_step() -> void:
	for case in [[Vector3(1, 1, 1), 0.0], [Vector3(1, 0, 1), 2.5]]:
		var axes: Vector3 = case[0]
		var ahead: float = case[1]
		var fwd := Vector3(0.3, -0.1, -1.0).normalized()
		var b := _volume({"wrap": axes, "ahead": ahead, "cam_fwd": fwd})
		var bad := []
		for i in 6:
			var c0: Vector3 = _cam(0.0) + fwd * ahead
			var stepped := _wrap_into(_raw(0.0, i), c0, BOX, axes)
			for f in range(1, 241):
				var t := float(f) / 60.0
				stepped = _wrap_into(stepped + (_raw(t, i) - _raw(t - 1.0 / 60.0, i)), _cam(t) + fwd * ahead, BOX, axes)
				var bt := b.duplicate()
				bt["cam"] = _cam(t)
				var wrapped: Array = Port.wrap(bt, _raw(t, i))
				var once: Vector3 = wrapped[0]
				var diff := once - stepped
				for ax in 3:
					if wrapped[1] < 1e-4 and absf(absf(diff[ax]) - 2.0 * BOX[ax]) < 2e-4:
						diff[ax] = 0.0
				if diff.length() > 2e-4:
					bad.append("particle %d at %s s: wrapped once %s, stepped %s" % [i, str(t), str(once), str(stepped)])
					break
		T.ok(bad.is_empty(), "wrap axes %s, ahead %s: %s" % [str(axes), str(ahead), "; ".join(bad)])


static func test_wrapped_positions_stay_in_the_box() -> void:
	var fwd := Vector3(0, 0, -1)
	var b := _volume({"wrap": Vector3(1, 0, 1), "ahead": 3.0, "cam_fwd": fwd})
	var bad := []
	for f in 120:
		var t := float(f) * 0.05
		var bt := b.duplicate()
		bt["cam"] = _cam(t)
		var c: Vector3 = _cam(t) + fwd * 3.0
		for i in 8:
			var raw := _raw(t, i) * 3.0
			var q: Vector3 = Port.wrap(bt, raw)[0]
			for ax in [0, 2]:
				if q[ax] < c[ax] - BOX[ax] - 1e-4 or q[ax] > c[ax] + BOX[ax] + 1e-4:
					bad.append("t %s particle %d: axis %d at %s, box %s..%s" % [str(t), i, ax, str(q[ax]), str(c[ax] - BOX[ax]), str(c[ax] + BOX[ax])])
			if absf(q.y - raw.y) > 1e-5 * (1.0 + absf(raw.y)):
				bad.append("t %s particle %d: y moved from %s to %s though it does not wrap" % [str(t), i, str(raw.y), str(q.y)])
	T.ok(bad.is_empty(), "wrapped particles outside the box: %s" % "; ".join(bad.slice(0, 6)))


static func test_fade_near_the_faces() -> void:
	var cam := Vector3(10, 1, -20)
	var b := _volume({"wrap": Vector3(1, 0, 1), "cam": cam, "fade": 0.2})
	var fade := func(local: Vector3) -> float: return Port.wrap(b, cam + local)[1]
	T.near(fade.call(Vector3(-BOX.x, 0, 0)), 0.0, "at the -x face", 1e-6)
	T.near(fade.call(Vector3(BOX.x * 0.999999, 0, 0)), 0.0, "at the +x face", 1e-4)
	T.near(fade.call(Vector3(0, 0, -BOX.z)), 0.0, "at the -z face", 1e-6)
	T.near(fade.call(Vector3(BOX.x * 0.9, 0, 0)), 0.5, "a tenth of the way in, with volume_fade 0.2: halfway (smoothstep)", 1e-4)
	T.near(fade.call(Vector3(BOX.x * 0.8, 0, 0)), 1.0, "volume_fade of the way in: 1", 1e-6)
	T.near(fade.call(Vector3(0.3, 0, -1.1)), 1.0, "deep inside: 1", 1e-6)
	T.near(fade.call(Vector3(0.3, 50.0, -1.1)), 1.0, "far along y, which does not wrap: no fade", 1e-6)
	T.near(fade.call(Vector3(BOX.x * 0.9, 0, BOX.z * 0.95)), Port.wrap(b, cam + Vector3(0, 0, BOX.z * 0.95))[1], "near two faces: the nearer one decides", 1e-6)
	var none := _volume({"wrap": Vector3(1, 0, 1), "cam": cam, "fade": 0.0})
	T.eq(Port.wrap(none, cam + Vector3(-BOX.x, 0, 0))[1], 1.0, "volume_fade 0: never fades")
	var off := Port.burst({"origin": Vector3(1, 2, 3)})
	T.eq(Port.wrap(off, Vector3(100, -50, 7)), [Vector3(100, -50, 7), 1.0], "no volume: the position as it is, fully shown")


static func test_follow_zero_keeps_the_box_at_the_emitter() -> void:
	var origin := Vector3(0.5, 0.0, -1.0)
	var b := _volume({"follow": 0.0, "origin": origin})
	for cam in [Vector3.ZERO, Vector3(40, 3, -90), Vector3(-7, 0, 13)]:
		var bt := b.duplicate()
		bt["cam"] = cam
		for i in 6:
			var raw := _raw(1.7, i) * 4.0
			var q: Vector3 = Port.wrap(bt, raw)[0]
			T.near(q, _wrap_into(raw, origin, BOX, Vector3.ONE), "follow 0, camera at %s, particle %d: wrapped into the box around the emitter" % [str(cam), i], 2e-4)


static func test_wrapped_volume_stays_evenly_filled() -> void:
	var b := Port.burst({
		"count": 1200.0, "continuous": 1.0, "prewarm": 1.0, "window": 1e9, "lifetime": Vector2(1.5, 3.0),
		"speed": Vector2(0.5, 1.5), "dir": Vector3(0, -1, 0), "spread": 0.25, "gravity": Vector3(0, -1, 0),
		"emit_shape": 4.0, "emit_size": BOX, "box": BOX, "volume": 1.0, "wrap": Vector3(1, 1, 1), "follow": 1.0,
	})
	var parts := []
	for c in [[2.0, Vector3.ZERO], [5.3, Vector3(13.7, -2.2, -40.1)], [9.1, Vector3(-3.3, 8.0, 21.9)], [17.0, Vector3(101.0, 0.5, -0.25)]]:
		var t: float = c[0]
		var cam: Vector3 = c[1]
		var bt := b.duplicate()
		bt["cam"] = cam
		var bins := [[0, 0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0, 0]]
		var octants := [0, 0, 0, 0, 0, 0, 0, 0]
		var n := 0
		for id in 1200:
			var p := Port.particle(bt, float(id), t)
			if p["alive"] < 0.5:
				continue
			var q: Vector3 = Port.wrap(bt, p["pos"])[0] - cam
			n += 1
			var oct := 0
			for ax in 3:
				var u: float = (q[ax] + BOX[ax]) / (2.0 * BOX[ax])
				bins[ax][clampi(int(u * 8.0), 0, 7)] += 1
				if u >= 0.5:
					oct += 1 << ax
			octants[oct] += 1
		var what := "t %s, camera %s, %d alive" % [str(t), str(cam), n]
		T.ok(n > 800, what + ": most particles alive")
		for ax in 3:
			var chi := _chi2(bins[ax], n)
			T.ok(chi < 24.3, "%s: axis %d slices %s, chi-squared %s" % [what, ax, str(bins[ax]), str(snappedf(chi, 0.01))])
			parts.append(chi)
		var chio := _chi2(octants, n)
		T.ok(chio < 24.3, "%s: octants %s, chi-squared %s" % [what, str(octants), str(snappedf(chio, 0.01))])


static func _chi2(counts: Array, n: int) -> float:
	var want := float(n) / float(counts.size())
	var chi := 0.0
	for c in counts:
		chi += (float(c) - want) * (float(c) - want) / want
	return chi
