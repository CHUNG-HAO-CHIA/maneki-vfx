extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Port := preload("../lib/particle_port.gd")
const Motion := preload("../../addons/maneki_vfx/runtime/motion.gd")
const AnchorPath := preload("../../addons/maneki_vfx/runtime/anchor_path.gd")
const Model := preload("../../addons/maneki_vfx/tools/model.gd")

const DIR := "res://tests/fixtures/follow"
const RIG := DIR + "/swing_rig.glb"
const OFFSET := 0.28
const START := 0.04
const ALONG := [0.4, 1.0]


static func _spec(layers: Array, extra: Dictionary = {}) -> Dictionary:
	var s := Fx.spec("3d", layers, {
		"duration": 0.42,
		"assets": {"slash": "follow/motions/swing_slash.motion.json", "idle": "follow/motions/swing_idle_body.motion.json"},
		"motion": {"asset": "slash", "offset": OFFSET},
		"anchors": {"blade": ["blade_base", "blade_tip"]},
	})
	s.merge(extra, true)
	return s


static func _burst(extra: Dictionary = {}) -> Dictionary:
	var l := {"type": "burst", "id": "s", "start": START, "life": 0.17, "rate": 300, "seed": 7, "emit_shape": "anchor",
		"emit_anchor": "blade", "emit_along": ALONG, "inherit_velocity": 0.5, "speed": 0, "lifetime": [0.3, 0.5]}
	l.merge(extra, true)
	return l


static func _burst_without(key: String, extra: Dictionary = {}) -> Dictionary:
	var l := _burst(extra)
	l.erase(key)
	return l


static func _layer(p, id: String = "s"):
	return Fx.layer_by_id(p, id)


static func _struct(p, id: String = "s") -> Dictionary:
	return Port.from_material(_layer(p, id).material)


static func _curve(m: Dictionary, track: String, t: float) -> Vector3:
	return Motion.sample(m, m["tracks"][track], OFFSET + t)


static func _blade(m: Dictionary, along: float, t: float) -> Vector3:
	return _curve(m, "blade_base", t).lerp(_curve(m, "blade_tip", t), along)


static func _rig():
	var scene := Model.load_scene(RIG)
	if not T.ok(scene != null, "%s loads as a model" % RIG):
		return null
	Fx.root().add_child(scene)
	return Model.Rig.new(scene)


static func _has_warning(r: Dictionary, path: String, phrase: String, what: String) -> bool:
	for w in r.get("warnings", []):
		if str(w).begins_with(path) and str(w).contains(phrase):
			return T.ok(true, what)
	return T.ok(false, "%s: expected a warning at %s containing \"%s\"; warnings were: %s" % [what, path, phrase, T.show(r.get("warnings", []))])


static func test_the_path_texture_holds_the_motion_curve() -> void:
	var p := Fx.player_from_dict(_spec([_burst()]))
	if p == null:
		return
	var m: Dictionary = p.spec()["_motion"]
	var path = _layer(p).anchor_path
	T.ok(path != null and path.rows == 2 and path.rate == AnchorPath.RATE, "a two-point anchor: two rows at %d samples a second" % int(AnchorPath.RATE))
	for t in [0.06, 0.15, 0.3, 0.55]:
		p.seek(t)
		var local: float = t - START
		var lo: float = maxf(local - 0.5, 0.0)
		var hi: float = minf(local, 0.17)
		var worst := 0.0
		var missing := []
		var spaces := {}
		for k in range(floori((START + lo) * path.rate), floori((START + hi) * path.rate) + 2):
			if not path.holds(k):
				missing.append(k)
				continue
			for r in 2:
				var tx: Vector4 = path.texel(k, r)
				spaces[tx.w] = true
				worst = maxf(worst, Vector3(tx.x, tx.y, tx.z).distance_to(_curve(m, ["blade_base", "blade_tip"][r], float(k) / path.rate)))
		T.ok(missing.is_empty(), "at %.2f s every birth time of a living particle has its columns (missing %s)" % [t, T.show(missing)])
		T.ok(worst < 1e-5, "at %.2f s every stored point is the motion's curve at its time (largest gap %.8f m)" % [t, worst])
		T.eq(spaces.keys(), [0.0], "at %.2f s baked points are marked as the effect's space" % t)


static func test_a_large_path_stays_within_its_budget() -> void:
	var path := AnchorPath.new()
	path.setup(range(400).map(func(i): return "p.%d" % i), 2.0)
	T.ok(path.columns * path.rows <= AnchorPath.BUDGET, "400 rows x %d columns fit %d texels" % [path.columns, AnchorPath.BUDGET])
	T.ok(path.rate < AnchorPath.RATE and float(path.columns - 3) / path.rate >= 2.0, "and still span 2 s (%.1f samples a second)" % path.rate)
	var small := AnchorPath.new()
	small.setup(["a", "b"], 0.5)
	T.eq([small.rate, small.columns], [AnchorPath.RATE, int(ceil(0.5 * AnchorPath.RATE)) + 4], "a blade over 0.5 s: full rate")


static func test_a_particle_is_born_on_the_anchor_and_launched_along_it() -> void:
	var offset := Vector3(0.2, -0.1, 0.05)
	var p := Fx.player_from_dict(_spec([_burst({"position": [offset.x, offset.y, offset.z], "rotation": [0, 30, 0], "scale": 1.5})]))
	if p == null:
		return
	var m: Dictionary = p.spec()["_motion"]
	var layer = _layer(p)
	var rate: float = layer.anchor_path.rate
	var counted := 0
	var worst_grid := 0.0
	var worst_vel_grid := 0.0
	var worst_curve := 0.0
	var worst_vel_curve := 0.0
	for t in [0.12, 0.2]:
		p.seek(t)
		var b := _struct(p)
		var xf: Transform3D = (layer.node as Node3D).transform
		for id in layer.count:
			var q := Port.particle(b, float(id), t - START)
			if q["alive"] < 0.5:
				continue
			counted += 1
			var ta: float = START + float(q["birth"])
			var along: float = lerpf(ALONG[0], ALONG[1], Port.ph(q["s"], 21.0))
			var born: Vector3 = xf * (q["spot"] as Vector3) - offset
			var launch: Vector3 = xf.basis * (q["burst"]["launch"] as Vector3)
			var k := floorf(ta * rate)
			var f := ta * rate - k
			var g0 := _blade(m, along, k / rate)
			var g1 := _blade(m, along, (k + 1.0) / rate)
			worst_grid = maxf(worst_grid, born.distance_to(g0.lerp(g1, f)))
			var chord := (g1 - g0) * rate * 0.5
			worst_vel_grid = maxf(worst_vel_grid, launch.distance_to(chord) / maxf(chord.length(), 1.0))
			var h := 1.0 / rate
			var tangent := (_blade(m, along, ta + h) - _blade(m, along, ta - h)) / (2.0 * h) * 0.5
			worst_curve = maxf(worst_curve, born.distance_to(_blade(m, along, ta)))
			worst_vel_curve = maxf(worst_vel_curve, launch.distance_to(tangent) / maxf(tangent.length(), 1.0))
	T.ok(counted > 40, "particles alive to check (%d)" % counted)
	T.ok(worst_grid < 1e-4, "the birth point is the line between the two samples around the birth (largest gap %.6f m)" % worst_grid)
	T.ok(worst_vel_grid < 1e-3, "the launch is inherit_velocity x their difference (largest error %.5f of the speed)" % worst_vel_grid)
	T.ok(worst_curve < 0.004, "and within 4 mm of the curve at the birth time (largest gap %.4f m)" % worst_curve)
	T.ok(worst_vel_curve < 0.15, "and within 15%% of the curve's velocity there (largest error %.3f of the speed)" % worst_vel_curve)
	print("   anchor births: %.6f m from the curve, launch %.4f of the speed off its velocity" % [worst_curve, worst_vel_curve])


static func test_a_particle_stays_where_it_was_born() -> void:
	var p := Fx.player_from_dict(_spec([_burst({"inherit_velocity": 0.0})]))
	if p == null:
		return
	var m: Dictionary = p.spec()["_motion"]
	p.seek(0.12)
	var b1 := _struct(p)
	p.seek(0.2)
	var b2 := _struct(p)
	var same := 0
	var worst := 0.0
	for id in _layer(p).count:
		var q1 := Port.particle(b1, float(id), 0.12 - START)
		var q2 := Port.particle(b2, float(id), 0.2 - START)
		if q1["alive"] < 0.5 or q2["alive"] < 0.5 or q1["cycle"] != q2["cycle"]:
			continue
		same += 1
		worst = maxf(worst, maxf((q1["pos"] as Vector3).distance_to(q2["pos"]), (q2["pos"] as Vector3).distance_to(q2["spot"])))
	T.ok(same > 10, "particles alive at both moments (%d)" % same)
	T.ok(worst < 1e-5, "each is where it was born at both moments (largest gap %.7f m)" % worst)
	T.ok(_curve(m, "blade_tip", 0.12).distance_to(_curve(m, "blade_tip", 0.2)) > 0.5, "while the blade's tip moved on by more than half a meter")


static func test_seek_equals_play_on_an_anchor() -> void:
	var raw := _spec([_burst({"speed": [0.3, 1.2], "drag": 4, "gravity": -6})])
	var played := Fx.player_from_dict(raw)
	var seeked := Fx.player_from_dict(raw)
	if played == null or seeked == null:
		return
	played.play()
	var t := 0.0
	for k in 21:
		played._process(1.0 / 60.0)
		t += 1.0 / 60.0
	seeked.seek(played.time())
	T.eq(Fx.snapshot(played, false), Fx.snapshot(seeked, false), "the same state after playing to %.3f s and seeking there" % played.time())
	var a := _struct(played)
	var b := _struct(seeked)
	var local: float = played.time() - START
	var alive := 0
	var worst := 0.0
	for id in _layer(played).count:
		var qa := Port.particle(a, float(id), local)
		var qb := Port.particle(b, float(id), local)
		if qa["alive"] != qb["alive"]:
			worst = INF
		if qa["alive"] < 0.5:
			continue
		alive += 1
		worst = maxf(worst, (qa["pos"] as Vector3).distance_to(qb["pos"]))
	T.ok(alive > 10, "particles alive (%d)" % alive)
	T.eq(worst, 0.0, "every particle is in the same place")
	seeked.seek(0.05)
	seeked.seek(0.3)
	seeked.seek(played.time())
	var c := _struct(seeked)
	var worst2 := 0.0
	for id in _layer(seeked).count:
		var qc := Port.particle(c, float(id), local)
		if qc["alive"] > 0.5:
			worst2 = maxf(worst2, (qc["pos"] as Vector3).distance_to(Port.particle(a, float(id), local)["pos"]))
	T.eq(worst2, 0.0, "after seeking away and back, the same particles")


static func test_baked_and_live_births_agree() -> void:
	var rig = _rig()
	var raw := _spec([_burst()])
	var baked := Fx.player_from_dict(raw)
	var live := Fx.player_from_dict(raw)
	if rig == null or baked == null or live == null:
		return
	live.bind_skeleton(rig.skeleton)
	var tol := 0.1 * Motion.max_step(baked.spec()["_motion"])
	for fps in [60.0, 144.0]:
		var worst := 0.0
		var counted := 0
		live.seek(0.0)
		for k in int(0.32 * fps) + 1:
			var t: float = float(k) / fps
			rig.pose("slash", OFFSET + t)
			live.seek(t)
			live.core.anchors._on_skeleton_updated()
			if t < START + 0.02:
				continue
			baked.seek(t)
			var bb := _struct(baked)
			var bl := _struct(live)
			for id in _layer(baked).count:
				var qb := Port.particle(bb, float(id), t - START)
				if qb["alive"] < 0.5:
					continue
				counted += 1
				worst = maxf(worst, (qb["spot"] as Vector3).distance_to(Port.particle(bl, float(id), t - START)["spot"]))
		T.ok(counted > 100, "at %d fps: births compared (%d)" % [int(fps), counted])
		T.ok(worst <= tol, "at %d fps the live births lie within %.4f m of the baked ones (largest gap %.4f m)" % [int(fps), tol, worst])
		print("   live births at %d fps: largest gap %.4f m (allowed %.4f m)" % [int(fps), worst, tol])
	var spaces := {}
	var path = _layer(live).anchor_path
	for k in range(path.columns):
		spaces[snappedf(path.image.get_pixel(k, 0).a, 1.0)] = true
	T.ok(spaces.has(1.0), "live points are marked as world points")
	var t_now: float = 0.2
	rig.pose("slash", OFFSET + t_now)
	live.seek(t_now)
	live.core.anchors._on_skeleton_updated()
	var before := _struct(live)
	var world_before := {}
	var layer = _layer(live)
	for id in layer.count:
		var q := Port.particle(before, float(id), t_now - START)
		if q["alive"] > 0.5:
			world_before[id] = (layer.node as Node3D).global_transform * (q["spot"] as Vector3)
	(live as Node3D).position = Vector3(0.5, 0, -1)
	live.seek(t_now)
	var after := _struct(live)
	var drift := 0.0
	for id in world_before:
		var q := Port.particle(after, float(id), t_now - START)
		drift = maxf(drift, ((layer.node as Node3D).global_transform * (q["spot"] as Vector3)).distance_to(world_before[id]))
	T.ok(not world_before.is_empty() and drift < 1e-4, "moved in the world, live births stay where they were recorded (largest drift %.6f m)" % drift)
	live.unbind()


static func test_a_group_emits_from_its_points() -> void:
	var raw := Fx.spec("3d", [{"type": "burst", "id": "s", "rate": 400, "seed": 3, "emit_shape": "anchor", "emit_anchor": "body", "speed": 0, "lifetime": [0.4, 0.6]}], {
		"duration": 1.0, "loop": true, "assets": {"idle": "follow/motions/swing_idle_body.motion.json"}, "motion": {"asset": "idle"},
	})
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	var m: Dictionary = p.spec()["_motion"]
	var tracks: Array = m["groups"]["body"]
	T.eq(_layer(p).anchor_path.rows, tracks.size(), "a row for each of the group's %d points" % tracks.size())
	p.seek(1.7)
	var b := _struct(p)
	var used := {}
	var worst := 0.0
	var counted := 0
	for id in _layer(p).count:
		var q := Port.particle(b, float(id), 1.7)
		if q["alive"] < 0.5:
			continue
		counted += 1
		var row: int = mini(int(floor(Port.ph(q["s"], 21.0) * tracks.size())), tracks.size() - 1)
		used[row] = true
		worst = maxf(worst, (q["spot"] as Vector3).distance_to(Motion.sample(m, m["tracks"][tracks[row]], float(q["birth"]))))
	T.ok(counted > 100, "particles alive (%d)" % counted)
	T.ok(worst < 0.003, "each sits on its point of the surface as it was at its birth (largest gap %.4f m)" % worst)
	T.ok(used.size() > tracks.size() / 2, "the stream is spread over %d of the %d points" % [used.size(), tracks.size()])


static func test_a_2d_burst_on_a_bound_node() -> void:
	var raw := Fx.spec("2d", [{"type": "burst", "id": "s", "rate": 120, "seed": 2, "emit_shape": "anchor", "emit_anchor": "hand", "speed": 0, "lifetime": [0.5, 0.5]}], {"duration": 1.0})
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	var hand := Node2D.new()
	hand.position = Vector2(0.0, 50.0)
	Fx.root().add_child(hand)
	p.bind_anchor("hand", hand, Vector2.ZERO)
	p.play()
	for k in 30:
		hand.position = Vector2(float(k + 1) * 10.0, 50.0)
		p._process(1.0 / 60.0)
	var b := _struct(p)
	var t: float = p.time()
	var counted := 0
	var worst := 0.0
	for id in _layer(p).count:
		var q := Port.particle(b, float(id), t)
		if q["alive"] < 0.5:
			continue
		counted += 1
		var spot: Vector3 = q["spot"]
		worst = maxf(worst, spot.distance_to(Vector3(600.0 * float(q["birth"]), 50.0, 0.0)))
	T.ok(counted > 10, "particles alive (%d)" % counted)
	T.ok(worst < 0.01, "every 2D particle is born where the node was at its birth (largest gap %.5f px)" % worst)
	var path = _layer(p).anchor_path
	T.eq(path.texel(floori(0.25 * path.rate), 0).w, 1.0, "a bound node's points are world points")


static func test_the_fixtures_validate_with_no_warnings() -> void:
	for f in ["blade_sparks_3d", "body_aura_3d", "tether_beam_3d"]:
		var r := Fx.Spec.load_file("%s/%s.vfx.json" % [DIR, f])
		T.no_errors(r, f)
		T.eq(r.warnings, [], "%s: no warnings" % f)
		for l in r.spec.get("layers", []):
			T.ok(l.has("role"), "%s %s: an explicit role" % [f, l["id"]])


static func test_anchor_fields_get_their_defaults() -> void:
	var l := Fx.layer0(_spec([_burst_without("emit_along")]))
	T.eq(l.get("emit_along"), [0, 1], "emit_along defaults to the whole blade")
	T.eq(l.get("emit_shape"), "anchor", "emit_shape anchor as written")
	T.eq(Motion.Anchors.history_needed(_spec([_burst({"lifetime": [0.3, 1.5]})])), 1.5 + 0.05 + 0.1, "a live ring keeps the longest lifetime of a burst on an anchor, and a margin")
	T.eq(Motion.Anchors.history_needed(_spec([_burst({"lifetime": [1, 20]})])), Motion.MAX_KEEP, "at most MAX_KEEP")


static func test_anchor_mistakes_name_the_field() -> void:
	T.has_error(Fx.check(_spec([{"type": "burst", "emit_shape": "anchor"}])), "layers[0].emit_anchor", "required")
	T.has_error(Fx.check(_spec([_burst({"emit_anchor": "blad"})])), "layers[0].emit_anchor", "did you mean \"blade\"")
	T.has_error(Fx.check(_spec([_burst({"emit_anchor": 4})])), "layers[0].emit_anchor", "expected an anchor name")
	T.has_error(Fx.check(_spec([_burst({"emit_along": [0.2, 1.4]})])), "layers[0].emit_along", "above the maximum")
	T.has_error(Fx.check(_spec([_burst({"emit_along": [0.8, 0.2]})])), "layers[0].emit_along", "write [min, max]")
	T.has_error(Fx.check(_spec([_burst({"emit_shape": "anchr"})])), "layers[0].emit_shape", "did you mean \"anchor\"")
	T.has_error(Fx.check(_spec([_burst({"follow": "blade_tip"})])), "layers[0].follow", "already puts each particle")
	T.has_error(Fx.check(_spec([_burst(), {"type": "burst", "parent": "s", "spawn_on": "death"}])), "layers[1].parent", "born on an anchor")
	T.has_error(Fx.check(_spec([{"type": "burst", "id": "p", "ground": 0}, {"type": "burst", "parent": "p", "emit_shape": "anchor", "emit_anchor": "blade"}])), "layers[1].emit_shape", "cannot also be born on an anchor")
	T.has_error(Fx.check(_spec([_burst({"inherit_velocity": 1.5})])), "layers[0].inherit_velocity", "above the maximum")


static func test_what_does_nothing_on_an_anchor_is_a_warning() -> void:
	_has_warning(Fx.check(_spec([{"type": "burst", "emit_anchor": "blade"}])), "layers[0].emit_anchor", "only used with \"emit_shape\": \"anchor\"", "emit_anchor without an anchor emitter")
	_has_warning(Fx.check(_spec([{"type": "burst", "emit_along": [0, 1]}])), "layers[0].emit_along", "only used with \"emit_shape\": \"anchor\"", "emit_along without an anchor emitter")
	_has_warning(Fx.check(_spec([_burst({"emit_anchor": "blade_tip"})])), "layers[0].emit_along", "does nothing", "emit_along on a one-point anchor")
	_has_warning(Fx.check(_spec([_burst({"lifetime": [1, 9]})])), "layers[0].lifetime", "a live binding keeps", "a lifetime past a live ring's history")
	var clean := Fx.check(_spec([_burst()]))
	T.no_errors(clean, "a burst on an anchor with inherit_velocity")
	T.ok(not clean.warnings.any(func(w): return str(w).contains("inherit_velocity")), "inherit_velocity is used on an anchor: no warning (%s)" % T.show(clean.warnings))
	_has_warning(Fx.check(_spec([{"type": "burst", "inherit_velocity": 0.5}])), "layers[0].inherit_velocity", "only used with \"parent\"", "inherit_velocity on a plain burst")


static func test_groups_only_feed_bursts() -> void:
	var idle := {"motion": {"asset": "idle"}, "duration": 1.0, "anchors": {"skin": "body"}}
	T.no_errors(Fx.check(_spec([_burst_without("emit_along", {"emit_anchor": "body"})], idle)), "a burst on a group, and an anchors entry naming the group")
	T.no_errors(Fx.check(_spec([_burst_without("emit_along", {"emit_anchor": "skin"})], idle)), "a burst on an anchor that names a group")
	T.has_error(Fx.check(_spec([Fx.sprite({"follow": "body"})], idle)), "layers[0].follow", "is a group of 96 points")
	T.has_error(Fx.check(_spec([{"type": "trail", "path": {"type": "anchor", "anchor": "skin"}, "material": {}}], idle)), "layers[0].path.anchor", "is a group of 96 points")
	T.has_error(Fx.check(_spec([{"type": "beam", "from": "body", "material": {}}], idle)), "layers[0].from", "is a group of 96 points")
	T.has_error(Fx.check(_spec([_burst({"emit_anchor": "boddy"})], idle)), "layers[0].emit_anchor", "did you mean \"body\"")


static func test_only_an_anchor_burst_reads_the_anchor() -> void:
	const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")
	for space in ["3d", "2d"]:
		var on := Burst.shader_code(space, "add", {"anchor": true})
		var plain := Burst.shader_code(space, "add")
		T.ok(on.contains(Burst.ANCHOR_ONLY.keys()[0]) and on.contains("o += b.origin + b.spot;"), "%s: an anchor burst places each particle on its anchor" % space)
		T.ok(not plain.contains("mvfx_anchor(b, s,") and plain.contains("\to += b.origin;\n") and plain.contains("void mvfx_particle(MvfxBurst b,"), "%s: a plain burst's motion is as before" % space)
	var p := Fx.player_from_dict(_spec([_burst(), {"type": "burst", "id": "plain"}]))
	if p == null:
		return
	T.ok(_layer(p).material.shader.code.contains("mvfx_anchor(b, s, birth.y);"), "the anchor burst's material reads its anchor")
	T.ok(_layer(p, "plain").anchor_path == null and not _layer(p, "plain").material.shader.code.contains("mvfx_anchor(b, s, birth.y);"), "the plain one does not")


static func test_motion_groups_say_which_field() -> void:
	var good := {"format": "maneki-motion/0", "length": 0.1, "rate": 20, "groups": {"g": ["a", "b"]},
		"tracks": {"a": {"bone": "x", "pos": [0, 0, 0, 1, 0, 0, 2, 0, 0]}, "b": {"bone": "x", "pos": [0, 1, 0, 1, 1, 0, 2, 1, 0]}}}
	var r := Motion.parse(good, "m")
	T.no_errors(r, "a motion with a group")
	T.eq(r.motion["groups"], {"g": ["a", "b"]}, "the group as written")
	T.eq(Motion.parse({"format": "maneki-motion/0", "length": 0.1, "rate": 20, "tracks": good["tracks"]}, "m").motion["groups"], {}, "no groups: an empty map")
	var cases := [
		[{"groups": ["a"]}, "m: groups: expected"],
		[{"groups": {"g": "a"}}, "m: groups.g: expected a list"],
		[{"groups": {"g": []}}, "m: groups.g: expected a list"],
		[{"groups": {"g": ["a", "c"]}}, "m: groups.g: no track named \"c\""],
		[{"groups": {"a": ["b"]}}, "m: groups.a: a track has that name"],
	]
	for c in cases:
		var bad := good.duplicate(true)
		bad.merge(c[0], true)
		var rb := Motion.parse(bad, "m")
		T.ok(not rb.ok and rb.errors.any(func(e): return str(e).begins_with(c[1])), "%s: an error starting \"%s\", got %s" % [JSON.stringify(c[0]), c[1], T.show(rb.errors)])
