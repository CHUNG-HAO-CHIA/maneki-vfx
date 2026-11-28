extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Port := preload("../lib/particle_port.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")
const BurstCheck := preload("../../addons/maneki_vfx/runtime/burst_check.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")

const NEVER := 1e9
const FIXTURE := "res://tests/fixtures/particles/ground_children_3d.vfx.json"


static func _parent(overrides: Dictionary = {}) -> Dictionary:
	var b := Port.burst({
		"count": 10.0, "seed": 3.0, "window": 0.3, "lifetime": Vector2(2.0, 2.5), "speed": Vector2(0.5, 3.0),
		"dir": Vector3(0.3, 1, 0), "spread": 0.45, "gravity": Vector3(0, -9.8, 0), "emit_shape": 3.0,
		"emit_size": Vector3(0.6, 0.2, 0.4), "origin": Vector3(0.2, 1.4, -0.3), "ground": Vector4(0, 1, 0, 0),
	})
	for k in overrides:
		b[k] = overrides[k]
	return b


static func _child_burst(overrides: Dictionary = {}) -> Dictionary:
	var b := Port.burst({
		"seed": 4.0, "lifetime": Vector2(0.3, 0.5), "speed": Vector2(0.8, 1.6), "dir": Vector3(0, 1, 0),
		"spread": 0.3, "gravity": Vector3(0, -9.8, 0), "origin": Vector3(0, 0.01, 0),
	})
	for k in overrides:
		b[k] = overrides[k]
	return b


static func _height(b: Dictionary, o: Vector3, v0: Vector3, age: float) -> float:
	var p: Vector3 = Port.flight(b, o, v0, age)[0]
	return float(b.ground.x) * p.x + float(b.ground.y) * p.y + float(b.ground.z) * p.z - float(b.ground.w)


static func _stepped_land(b: Dictionary, o: Vector3, v0: Vector3, horizon: float = 6.0, dt: float = 0.002) -> float:
	if _height(b, o, v0, 0.0) <= 0.0:
		return 0.0
	var a := 0.0
	while a < horizon:
		var nxt := a + dt
		if _height(b, o, v0, nxt) <= 0.0:
			var lo := a
			var hi := nxt
			for i in 60:
				var mid := 0.5 * (lo + hi)
				if _height(b, o, v0, mid) <= 0.0:
					hi = mid
				else:
					lo = mid
			return hi
		a = nxt
	return NEVER


static func _death_time(b: Dictionary, pid: int, born_t: float) -> float:
	var lo := born_t
	var hi: float = born_t + float(b.lifetime.y) + 0.01
	if Port.particle(b, pid, hi)["alive"] > 0.5:
		return NEVER
	for i in 64:
		var mid := 0.5 * (lo + hi)
		if Port.particle(b, pid, mid)["alive"] > 0.5:
			lo = mid
		else:
			hi = mid
	return hi


static func _parent_particle(pb: Dictionary, pid: int) -> Array:
	var bi := Port.birth(pb, pid, 0.0)
	var s := Port.life_seed(pb, pid, 0.0)
	return [bi[1], s, bi[2], Port.launch(pb, s, bi[2]), Port.life(pb, s)]


static func test_children_start_where_and_when_each_parent_particle_lands() -> void:
	var per := 3
	var link := {"per": float(per), "gens": 1.0, "spawn_on": 0.0, "inherit": 0.0}
	for drag in [0.0, 1.2]:
		var pb := _parent({"drag": drag})
		var cb := _child_burst()
		var landed := 0
		for pid in int(pb.count):
			var pp := _parent_particle(pb, pid)
			var o: Vector3 = pp[3][0]
			var v0: Vector3 = pp[3][1]
			var at := _stepped_land(pb, o, v0)
			var what := "drag %s, parent particle %d (born at %s, lands at age %s)" % [str(drag), pid, str(snappedf(pp[0], 0.0001)), str(snappedf(at, 0.0001))]
			if not T.ok(at < pp[4], what + ": lands inside its lifetime %s (the setup)" % str(pp[4])):
				continue
			landed += 1
			var spot: Vector3 = Port.flight(pb, o, v0, at)[0]
			spot.y = 0.0
			var when: float = pp[0] + at
			for j in per:
				var id := float(pid * per + j)
				var cw := "%s, child %d" % [what, int(id)]
				var c := Port.child(cb, pb, id, when + 0.01, link)
				T.eq(c["parent_id"], float(pid), cw + ": belongs to its parent particle")
				T.near(c["event_time"], when, cw + ": born when its parent particle lands", 2e-5)
				T.near(c["origin"], cb.origin + spot, cw + ": starts where it lands, plus the child's own offset", 2e-5)
				var ev: float = c["event_time"]
				var life := Port.life(c["burst"], c["s"])
				var at_ev := Port.child(cb, pb, id, ev, link)
				T.near(at_ev["pos"], c["origin"], cw + ": at age 0 it is at its start", 1e-6)
				T.eq(Port.child(cb, pb, id, ev - 1e-6, link)["alive"], 0.0, cw + ": not alive just before the landing")
				T.eq(at_ev["alive"], 1.0, cw + ": alive at the landing")
				T.eq(Port.child(cb, pb, id, ev + life - 1e-6, link)["alive"], 1.0, cw + ": alive until its lifetime %s ends" % str(life))
				T.eq(Port.child(cb, pb, id, ev + life + 1e-6, link)["alive"], 0.0, cw + ": gone once its lifetime ends")
		T.eq(landed, int(pb.count), "drag %s: every parent particle landed and was checked" % str(drag))


static func test_spawn_on_death_is_the_parent_particles_death() -> void:
	var per := 2
	var link := {"per": float(per), "gens": 1.0, "spawn_on": 1.0, "inherit": 0.0}
	var cases := [
		["die with a ground", {"on_ground": 0.0, "lifetime": Vector2(0.3, 1.2)}],
		["die with a ground and drag", {"on_ground": 0.0, "drag": 1.2, "lifetime": Vector2(0.3, 1.5)}],
		["stick", {"on_ground": 1.0, "lifetime": Vector2(0.3, 1.2)}],
		["bounce", {"on_ground": 2.0, "bounce": 0.5, "friction": 0.2, "lifetime": Vector2(0.3, 1.2)}],
		["no ground", {"ground": Vector4.ZERO, "lifetime": Vector2(0.3, 1.2)}],
	]
	for case in cases:
		var pb := _parent(case[1])
		var cb := _child_burst()
		var by_landing := 0
		var by_life := 0
		for pid in int(pb.count):
			var pp := _parent_particle(pb, pid)
			var at := _stepped_land(pb, pp[3][0], pp[3][1]) if Vector3(pb.ground.x, pb.ground.y, pb.ground.z).length() > 0.5 else NEVER
			var dies_on_landing: bool = pb.on_ground < 0.5 and at < pp[4]
			var want: float = pp[0] + (at if dies_on_landing else pp[4])
			if dies_on_landing:
				by_landing += 1
			else:
				by_life += 1
			var death := _death_time(pb, pid, pp[0])
			var what := "%s, parent particle %d (born %s, landing age %s, life %s)" % [case[0], pid, str(snappedf(pp[0], 0.0001)), str(snappedf(at, 0.0001)), str(snappedf(pp[4], 0.0001))]
			T.near(death, want, what + ": it dies at %s" % ("its landing" if dies_on_landing else "the end of its life"), 2e-5)
			var last: Vector3 = Port.particle(pb, pid, death - 1e-7)["pos"]
			for j in per:
				var id := float(pid * per + j)
				var c := Port.child(cb, pb, id, death + 0.001, link)
				T.near(c["event_time"], death, "%s, child %d: born when its parent particle dies" % [what, int(id)], 2e-5)
				T.near(c["origin"], cb.origin + last, "%s, child %d: starts where its parent particle was as it died" % [what, int(id)], 3e-5)
				T.eq(c["alive"], 1.0, "%s, child %d: alive just after" % [what, int(id)])
				T.eq(Port.child(cb, pb, id, death - 0.001, link)["alive"], 0.0, "%s, child %d: not alive just before" % [what, int(id)])
		if case[0] == "die with a ground":
			T.ok(by_landing > 0 and by_life > 0, "%s: some parent particles die landing (%d), some at the end of their life (%d)" % [case[0], by_landing, by_life])


static func test_a_parent_particle_that_dies_before_landing_spawns_nothing_on_land() -> void:
	var per := 2
	var link := {"per": float(per), "gens": 1.0, "spawn_on": 0.0, "inherit": 0.0}
	var pb := _parent({"lifetime": Vector2(0.3, 1.2)})
	var cb := _child_burst()
	var kinds := [0, 0]
	for pid in int(pb.count):
		var pp := _parent_particle(pb, pid)
		var at := _stepped_land(pb, pp[3][0], pp[3][1])
		var lands: bool = at < pp[4]
		kinds[1 if lands else 0] += 1
		var what := "parent particle %d (landing age %s, life %s)" % [pid, str(snappedf(at, 0.0001)), str(snappedf(pp[4], 0.0001))]
		T.eq(Port.event(pb, pid, 0.0, 0.0)[2], 1.0 if lands else 0.0, what + ": the event happens only if it lands in time")
		for j in per:
			var id := float(pid * per + j)
			var ever := false
			for k in 401:
				if Port.child(cb, pb, id, float(k) * 0.01, link)["alive"] > 0.5:
					ever = true
					break
			if lands:
				ever = ever or Port.child(cb, pb, id, pp[0] + at + 0.001, link)["alive"] > 0.5
			T.eq(ever, lands, "%s, child %d: %s" % [what, int(id), "alive after the landing" if lands else "never alive"])
	T.ok(kinds[0] > 0 and kinds[1] > 0, "both kinds occur: %d die in the air, %d land" % [kinds[0], kinds[1]])


static func _continuous_parent(overrides: Dictionary = {}) -> Dictionary:
	var b := Port.burst({
		"count": 5.0, "seed": 7.0, "continuous": 1.0, "prewarm": 1.0, "window": 1e9, "lifetime": Vector2(0.4, 0.7),
		"speed": Vector2(1, 3), "dir": Vector3(0, 1, 0), "spread": 0.5, "gravity": Vector3(0, -9.8, 0),
		"emit_shape": 3.0, "emit_size": Vector3(0.5, 0.1, 0.5), "origin": Vector3(0, 0.6, 0), "ground": Vector4(0, 1, 0, 0),
	})
	for k in overrides:
		b[k] = overrides[k]
	return b


static func test_continuous_parent_every_event_has_its_children_once() -> void:
	var per := 2
	for spawn_on in [0.0, 1.0]:
		var pb := _continuous_parent({"on_ground": 0.0 if spawn_on < 0.5 else 1.0})
		var cb := _child_burst({"lifetime": Vector2(0.5, 1.5)})
		var clmin: float = cb.lifetime.x
		var gens := int(ceil(float(cb.lifetime.y) / float(pb.lifetime.y))) + 1
		var link := {"per": float(per), "gens": float(gens), "spawn_on": spawn_on, "inherit": 0.0}
		var n_ids := int(pb.count) * per * gens
		var bad := []
		var full := 0
		var skipped := 0
		for step in 100:
			var t := -0.3 + float(step) * 0.0517
			var want := {}
			var young := []
			for pid in int(pb.count):
				var now := int(Port.cycle_at(pb, pid, t))
				for c in range(now - gens - 3, now + 1):
					var ev := Port.event(pb, pid, float(c), spawn_on)
					if ev[2] < 0.5:
						skipped += 1
						continue
					if ev[0] > t:
						continue
					var slot := pid * gens + posmod(c, gens)
					for j in per:
						var id := slot * per + j
						if t - ev[0] < Port.life(cb, Port.life_seed(cb, float(id), float(c))):
							if want.has(id):
								bad.append("t %s: child %d is needed by two events (cycles %d and %d of parent particle %d)" % [str(t), id, want[id][1], c, pid])
							want[id] = [pid, c]
					if t - ev[0] < clmin:
						young.append([pid, c])
			var claimed := {}
			for id in n_ids:
				var ch := Port.child(cb, pb, float(id), t, link)
				if ch["alive"] < 0.5:
					if want.has(id):
						bad.append("t %s: child %d of parent particle %d, cycle %d should be alive" % [str(t), id, want[id][0], want[id][1]])
					continue
				var key := "%d/%d" % [int(ch["parent_id"]), int(ch["parent_cycle"])]
				claimed[key] = int(claimed.get(key, 0)) + 1
				if not want.has(id):
					bad.append("t %s: child %d is alive for parent particle %s, cycle %s, which no event wants" % [str(t), id, str(ch["parent_id"]), str(ch["parent_cycle"])])
				elif int(ch["parent_id"]) != want[id][0] or int(ch["parent_cycle"]) != want[id][1]:
					bad.append("t %s: child %d shows parent particle %s cycle %s, expected %d cycle %d" % [str(t), id, str(ch["parent_id"]), str(ch["parent_cycle"]), want[id][0], want[id][1]])
			for key in claimed:
				if claimed[key] > per:
					bad.append("t %s: event %s has %d live children, more than %d" % [str(t), key, claimed[key], per])
			for e in young:
				full += 1
				var key := "%d/%d" % [e[0], e[1]]
				if int(claimed.get(key, 0)) != per:
					bad.append("t %s: parent particle %d, cycle %d spawned less than %s s ago and has %d live children, not %d" % [str(t), e[0], e[1], str(clmin), int(claimed.get(key, 0)), per])
		var what := "spawn_on %s, gens %d, %d child ids" % ["death" if spawn_on > 0.5 else "land", gens, n_ids]
		T.ok(bad.is_empty(), "%s: %d problems: %s" % [what, bad.size(), "; ".join(bad.slice(0, 5))])
		T.ok(full > 100, "%s: the sweep met many young events (%d)" % [what, full])
		if spawn_on < 0.5:
			T.ok(skipped > 0, "%s: some parent particles die in the air and spawn nothing (%d events skipped)" % [what, skipped])


static func test_inherit_velocity_adds_that_share_of_the_parents_velocity() -> void:
	var pb := _parent({"ground": Vector4.ZERO, "drag": 0.8, "lifetime": Vector2(0.4, 0.9)})
	var still := _child_burst({"speed": Vector2(0, 0), "gravity": Vector3.ZERO})
	var own := _child_burst({"gravity": Vector3.ZERO})
	for inherit in [0.0, 0.35, 1.0]:
		var link := {"per": 2.0, "gens": 1.0, "spawn_on": 1.0, "inherit": inherit}
		var plain := {"per": 2.0, "gens": 1.0, "spawn_on": 1.0, "inherit": 0.0}
		for pid in int(pb.count):
			var pp := _parent_particle(pb, pid)
			var h := 1e-4
			var vp: Vector3 = (Port.motion(pb, pp[1], pp[2], pp[4] + h)[0] - Port.motion(pb, pp[1], pp[2], pp[4] - h)[0]) / (2.0 * h)
			var t: float = pp[0] + pp[4] + 0.2
			for j in 2:
				var id := float(pid * 2 + j)
				var what := "inherit %s, parent particle %d (velocity %s at death), child %d" % [str(inherit), pid, str(vp), int(id)]
				var tol := 2e-3 * (1.0 + vp.length())
				var c := Port.child(still, pb, id, t, link)
				T.near(c["burst"]["launch"], vp * inherit, what + ": launch", tol)
				T.near(Port.motion(c["burst"], c["s"], 0.0, 0.0)[1], vp * inherit, what + ": its velocity at age 0", tol)
				T.near(c["pos"] - c["origin"], vp * inherit * float(c["age"]), what + ": flies straight at it", tol)
				var mine := Port.child(own, pb, id, t, link)
				var base := Port.child(own, pb, id, t, plain)
				T.near(Port.motion(mine["burst"], mine["s"], 0.0, 0.0)[1], Port.motion(base["burst"], base["s"], 0.0, 0.0)[1] + vp * inherit, what + ": with its own speed, the sum", tol)


static func test_inherit_velocity_on_landing_events() -> void:
	var cb := _child_burst({"speed": Vector2(0, 0), "gravity": Vector3.ZERO})
	var link := {"per": 1.0, "gens": 1.0, "spawn_on": 0.0, "inherit": 0.5}
	var bouncy := _parent({"on_ground": 2.0, "bounce": 0.6, "friction": 0.25})
	for pid in int(bouncy.count):
		var pp := _parent_particle(bouncy, pid)
		var at := _stepped_land(bouncy, pp[3][0], pp[3][1])
		var vl: Vector3 = Port.flight(bouncy, pp[3][0], pp[3][1], at)[1]
		var rebound := Vector3(vl.x * 0.75, -vl.y * 0.6, vl.z * 0.75)
		var c := Port.child(cb, bouncy, float(pid), pp[0] + at + 0.05, link)
		T.near(c["burst"]["launch"], rebound * 0.5, "bounce, parent particle %d (landing velocity %s): children inherit half its rebound" % [pid, str(vl)], 1e-4 * (1.0 + vl.length()))
	var dies := _parent({"on_ground": 0.0})
	for pid in int(dies.count):
		var pp := _parent_particle(dies, pid)
		var at := _stepped_land(dies, pp[3][0], pp[3][1])
		var vl: Vector3 = Port.flight(dies, pp[3][0], pp[3][1], at)[1]
		var c := Port.child(cb, dies, float(pid), pp[0] + at + 0.05, link)
		T.near(c["burst"]["launch"], vl * 0.5, "on_ground die, parent particle %d (landing velocity %s): children inherit half its impact velocity" % [pid, str(vl)], 1e-3 * (1.0 + vl.length()))
	var sticks := _parent({"on_ground": 1.0})
	for pid in int(sticks.count):
		var pp := _parent_particle(sticks, pid)
		var at := _stepped_land(sticks, pp[3][0], pp[3][1])
		var c := Port.child(cb, sticks, float(pid), pp[0] + at + 0.05, link)
		T.eq(c["burst"]["launch"], Vector3.ZERO, "on_ground stick, parent particle %d: inherit_velocity on a landing hands on nothing (it is at rest)" % pid)


static func _link_of(layer) -> Dictionary:
	var m: ShaderMaterial = layer.material
	return {"per": m.get_shader_parameter("u_per"), "gens": m.get_shader_parameter("u_gens"), "spawn_on": m.get_shader_parameter("u_spawn_on"), "inherit": m.get_shader_parameter("u_inherit")}


static func _check_link(player: Node, child_id: String, want: Dictionary, what: String) -> void:
	var child = Fx.layer_by_id(player, child_id)
	if not T.ok(child != null and child.parent_layer != null, "%s: %s is built as a child" % [what, child_id]):
		return
	var parent = child.parent_layer
	var cm: ShaderMaterial = child.material
	var pm: ShaderMaterial = parent.material
	for p in Burst.PARAMS:
		var u := Burst._uniform_name(p)
		var got = cm.get_shader_parameter("p_" + u)
		T.ok(got != null, "%s: %s has p_%s" % [what, child_id, u])
		T.eq(got, pm.get_shader_parameter("u_" + u), "%s: %s's p_%s is %s's u_%s" % [what, child_id, u, parent.def["id"], u])
	T.eq(_link_of(child), {"per": want["per"], "gens": want["gens"], "spawn_on": want["spawn_on"], "inherit": want["inherit"]}, "%s: %s's u_per, u_gens, u_spawn_on, u_inherit" % [what, child_id])
	T.eq(child.multimesh.instance_count, parent.count * int(want["per"]) * int(want["gens"]), "%s: %s draws parent particles x per x gens" % [what, child_id])
	T.eq(parent.count, BurstCheck.instances(parent.def), "%s: the parent keeps as many particles as the validator counts" % what)
	T.ok(child.node.get_parent() == parent.node, "%s: %s's node is under %s's node" % [what, child_id, parent.def["id"]])


static func _continuous_spec(loop: bool) -> Dictionary:
	return Fx.spec("3d", [
		{"id": "rain", "type": "burst", "rate": 20, "seed": 3, "position": [0.3, 1.2, 0], "rotation": [0, 0, 25],
			"speed": [0.5, 1], "direction": [0, -1, 0], "spread": 0.2, "gravity": -9.8, "lifetime": [0.5, 0.7], "ground": 0},
		{"id": "splash", "type": "burst", "parent": "rain", "spawn_on": "death", "count": 2, "seed": 4, "position": [0, 0.01, 0],
			"speed": [1, 2], "lifetime": [0.3, 1.2], "inherit_velocity": 0.4, "gravity": -9.8},
	], {"duration": 1.0, "loop": loop})


static func test_child_layers_read_their_parents_motion_on_players() -> void:
	var p := Fx.player_from_file(FIXTURE, {"seed": 3})
	if p != null:
		for t in [0.0, 0.35, 0.9, 1.6]:
			p.seek(t)
			_check_link(p, "splash", {"per": 5.0, "gens": 1.0, "spawn_on": 0.0, "inherit": 0.0}, "fixture at %s" % str(t))
			_check_link(p, "ripple", {"per": 1.0, "gens": 1.0, "spawn_on": 0.0, "inherit": 0.0}, "fixture at %s" % str(t))
		T.ok(float(Fx.layer_by_id(p, "drops").material.get_shader_parameter("u_instance_seed")) != 0.0, "fixture: seed 3 gives a non-zero instance seed, so p_instance_seed is checked on something")
		p.free()
	for loop in [false, true]:
		var q := Fx.player_from_dict(_continuous_spec(loop))
		if q == null:
			continue
		var gens := int(ceil(1.2 / 0.7)) + 1
		for t in [0.1, 0.55, 1.4, 3.7]:
			q.seek(t)
			_check_link(q, "splash", {"per": 2.0, "gens": float(gens), "spawn_on": 1.0, "inherit": 0.4}, "continuous parent%s at %s" % [" (loop)" if loop else "", str(t)])
		var rain = Fx.layer_by_id(q, "rain")
		T.ok(absf(float(rain.material.get_shader_parameter("u_gravity").x)) > 1.0, "the turned parent's gravity in its own space is not straight down (%s)" % str(rain.material.get_shader_parameter("u_gravity")))
		T.eq(rain.material.get_shader_parameter("u_window"), 1.0e9 if loop else 1.0, "the parent's window (%s)" % ("loop" if loop else "one-shot"))
		q.free()


static func _last_child(layer) -> Array:
	var m: ShaderMaterial = layer.material
	var cb := Port.from_material(m)
	var pb := Port.from_material(m, "p_")
	var link := _link_of(layer)
	var per := int(link["per"])
	var gens := int(link["gens"])
	var best := [-1.0, -1, 0.0]
	var cycles := [0.0]
	if pb.continuous > 0.5:
		cycles = []
		var lmax: float = pb.lifetime.y
		for c in range(-1, int(ceil(float(pb.window) / lmax)) + 2):
			cycles.append(float(c))
	for pid in int(pb.count):
		for c in cycles:
			var ev := Port.event(pb, pid, c, link["spawn_on"])
			if ev[2] < 0.5:
				continue
			var slot := pid * gens + (posmod(int(c), gens) if gens > 1 else 0)
			for j in per:
				var id := slot * per + j
				var ch := Port.child(cb, pb, float(id), ev[0] + 1e-6, link)
				var life := Port.life(ch["burst"], ch["s"])
				var end: float = ev[0] + (minf(life, ch["land"]) if cb.on_ground < 0.5 else life)
				if end > best[0]:
					best = [end, id, c]
	return best


static func test_the_player_keeps_a_parent_and_its_children_until_the_last_child_dies() -> void:
	var p := Fx.player_from_file(FIXTURE)
	if p != null:
		var drops = Fx.layer_by_id(p, "drops")
		T.near(drops.tail(), 1.5 + 0.5, "fixture: the parent's tail is its longest lifetime plus its longest child's", 1e-9)
		T.near(Fx.layer_by_id(p, "splash").tail(), 1.5 + 0.4, "fixture: splash's tail is its parent's longest lifetime plus its own", 1e-9)
		T.near(Fx.layer_by_id(p, "ripple").tail(), 1.5 + 0.5, "fixture: ripple's tail", 1e-9)
		T.near(Spec.effect_end(p.spec()), 0.4 + 1.5 + 0.5, "fixture: effect_end = life 0.4 + the parent's 1.5 + the longest child's 0.5", 1e-9)
		T.near(p.duration(), Spec.effect_end(p.spec()), "fixture: the player plays to effect_end (no holds)", 1e-9)
		_check_last_child(p, "splash", "fixture")
		_check_last_child(p, "ripple", "fixture")
		p.free()
	var q := Fx.player_from_dict(_continuous_spec(false))
	if q != null:
		T.near(Spec.effect_end(q.spec()), 1.0 + 0.7 + 1.2, "continuous parent: effect_end = its emission 1.0 + 0.7 + 1.2", 1e-9)
		_check_last_child(q, "splash", "continuous parent")
		q.free()


static func _check_last_child(p: Node, child_id: String, what: String) -> void:
	var child = Fx.layer_by_id(p, child_id)
	var parent = child.parent_layer
	var start := float(child.def["start"])
	var life := float(child.def["life"])
	T.ok(parent.tail() >= child.tail(), "%s: %s's tail %s covers %s's %s" % [what, parent.def["id"], str(parent.tail()), child_id, str(child.tail())])
	var last := _last_child(child)
	var end: float = start + float(last[0])
	if not T.ok(last[1] >= 0, "%s: %s has children" % [what, child_id]):
		return
	T.ok(end <= Spec.effect_end(p.spec()) + 1e-9, "%s: the last %s child ends at %s, effect_end is %s" % [what, child_id, str(end), str(Spec.effect_end(p.spec()))])
	T.ok(end <= p.duration() + 1e-9, "%s: and duration() %s reaches it" % [what, str(p.duration())])
	T.ok(end <= start + life + child.tail() + 1e-9, "%s: inside the layer's life + tail (%s)" % [what, str(start + life + child.tail())])
	p.seek(end - 0.003)
	T.ok(child.node.visible, "%s: %s is shown 3 ms before its last child ends (%s)" % [what, child_id, str(end)])
	var m: ShaderMaterial = child.material
	var c := Port.child(Port.from_material(m), Port.from_material(m, "p_"), float(last[1]), float(m.get_shader_parameter("u_t")), _link_of(child))
	T.eq(c["alive"], 1.0, "%s: the port on %s's material shows child %d alive then" % [what, child_id, last[1]])
	p.seek(end + 0.003)
	var alive := 0
	if child.node.visible:
		var cb := Port.from_material(m)
		var pb := Port.from_material(m, "p_")
		var link := _link_of(child)
		for id in child.multimesh.instance_count:
			alive += int(Port.child(cb, pb, float(id), float(m.get_shader_parameter("u_t")), link)["alive"])
	T.eq(alive, 0, "%s: 3 ms after the last %s child ends, none is alive" % [what, child_id])


static func _landings(b: Dictionary) -> Array:
	var out := []
	for pid in int(b.count):
		var ev := Port.event(b, pid, 0.0, 0.0)
		out.append([ev[0], Port.motion(b, Port.life_seed(b, pid, 0.0), ev[3], ev[1])[0], ev[2]])
	return out


static func test_a_childs_copy_of_its_parent_lands_where_the_parent_does() -> void:
	var rain := Fx.spec("3d", [
		{"id": "drops", "type": "burst", "count": 16, "seed": 3, "life": 0.3, "emit_shape": "volume", "emit_size": [3, 0, 3],
			"position": [0, 4, 0], "speed": [9, 11], "direction": [0, -1, 0], "spread": 0.01, "lifetime": [0.6, 0.6], "ground": 0,
			"size": [0.012, 0.018]},
		{"id": "ripple", "type": "burst", "parent": "drops", "count": 1, "seed": 5, "speed": 0, "lifetime": [0.45, 0.6],
			"orient": "flat", "shape": "ring", "size": [0.25, 0.4]},
	], {"duration": 1.0})
	var rain_2d := Fx.spec("2d", [
		{"id": "drops", "type": "burst", "count": 16, "seed": 3, "life": 0.3, "emit_shape": "volume", "speed": [500, 600],
			"direction": [0, 1, 0], "spread": 0.01, "lifetime": [2, 2], "ground": 300, "size": [2, 3]},
		{"id": "splash", "type": "burst", "parent": "drops", "count": 1, "seed": 5, "lifetime": [0.3, 0.4], "size": [4, 8]},
	], {"duration": 1.0})
	T.ok(Burst.shader_code("3d", "add", {"child": true}).contains(Port.BOX_LINE), "the port's box follows the builder's line \"%s\"" % Port.BOX_LINE.strip_edges())
	var view_half := Vector2(640, 360)
	for c in [["the fixture (a box emitter)", null, "drops", "splash"], ["3D rain volume, emit_size y 0", rain, "drops", "ripple"], ["2D volume on the viewport", rain_2d, "drops", "splash"]]:
		var p: Node = Fx.player_from_file(FIXTURE) if c[1] == null else Fx.player_from_dict(c[1])
		if p == null:
			continue
		p.seek(0.2)
		var parent = Fx.layer_by_id(p, c[2])
		var child = Fx.layer_by_id(p, c[3])
		var vh: Vector2 = view_half if p.spec()["space"] == "2d" else Vector2.ZERO
		var own := _landings(Port.from_material(parent.material, "u_", Vector3.ZERO, Vector3(0, 0, -1), vh))
		var copy := _landings(Port.from_material(child.material, "p_", Vector3.ZERO, Vector3(0, 0, -1), vh))
		var worst_t := 0.0
		var worst_p := 0.0
		var landed := 0
		for i in own.size():
			if own[i][2] < 0.5:
				continue
			landed += 1
			worst_t = maxf(worst_t, absf(float(copy[i][0]) - float(own[i][0])))
			worst_p = maxf(worst_p, (copy[i][1] - own[i][1]).length())
		var unit := 100.0 if p.spec()["space"] == "2d" else 1.0
		T.ok(landed > 8, "%s: parent particles land (%d)" % [c[0], landed])
		T.ok(worst_t <= 1e-5 and worst_p <= 1e-4 * unit, "%s: %s's copy of %s (size %s, its box %s) lands its particles up to %s s and %s away from where %s's own shader does (size %s, box %s)" % [c[0], c[3], c[2], str(child.material.get_shader_parameter("u_size")), str(Port.from_material(child.material, "p_", Vector3.ZERO, Vector3(0, 0, -1), vh)["box"]), str(snappedf(worst_t, 0.0001)), str(snappedf(worst_p, 0.0001)), c[2], str(parent.material.get_shader_parameter("u_size")), str(Port.from_material(parent.material, "u_", Vector3.ZERO, Vector3(0, 0, -1), vh)["box"])])
		p.free()


static func test_a_child_of_a_disabled_parent_does_not_crash() -> void:
	var raw := Fx.spec("3d", [
		{"id": "drops", "type": "burst", "enabled": false, "count": 6, "position": [0, 1.5, 0], "gravity": -9.8, "lifetime": [1, 1], "ground": 0},
		{"id": "splash", "type": "burst", "parent": "drops", "count": 3, "lifetime": [0.3, 0.4]},
	], {"duration": 0.5})
	var r := Fx.check(raw)
	T.ok(r.ok, "it validates")
	T.ok(r.warnings.any(func(w): return str(w).begins_with("layers[1].parent") and str(w).contains("disabled")), "with a warning on the child's parent: %s" % T.show(r.warnings))
	T.eq(r.spec.layers[1].get("enabled"), false, "the child is disabled with its parent")
	T.near(Spec.effect_end(r.spec), 0.5, "neither counts in the effect's length", 1e-9)
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	T.ok(Fx.layer_by_id(p, "drops") == null and Fx.layer_by_id(p, "splash") == null, "neither is built")
	p.free()
	var r2 := Fx.check(Fx.spec("3d", [
		{"id": "drops", "type": "burst", "count": 6, "position": [0, 1.5, 0], "gravity": -9.8, "lifetime": [1, 1], "ground": 0},
		{"id": "splash", "type": "burst", "parent": "drops", "count": 3, "lifetime": [0.3, 0.4]},
	], {"duration": 0.5}))
	if not T.no_errors(r2, "the spec with both"):
		return
	r2.spec.layers[0]["enabled"] = false
	var p2: Node = Fx.Player3D.new()
	p2.setup(r2.spec, Fx.Style.defaults())
	Fx.root().add_child(p2)
	var orphan = Fx.layer_by_id(p2, "splash")
	if T.ok(orphan != null, "the orphan is built"):
		T.ok(orphan.orphan and orphan.parent_layer == null, "as an orphan with no parent layer")
		for t in [0.0, 0.2, 0.7, 1.4]:
			p2.seek(t)
			T.eq(orphan.node.visible, false, "never shown (t %s)" % str(t))
	p2.free()
