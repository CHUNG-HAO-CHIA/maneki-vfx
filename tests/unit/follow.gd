extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Motion := preload("../../addons/maneki_vfx/runtime/motion.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")
const Model := preload("../../addons/maneki_vfx/tools/model.gd")
const Bake := preload("../../addons/maneki_vfx/tools/bake_motion.gd")
const Stage := preload("../../addons/maneki_vfx/tools/stage.gd")
const MakeRig := preload("../fixtures/follow/make_rig.gd")

const DIR := "res://tests/fixtures/follow"
const FIX := DIR + "/blade_trail_3d.vfx.json"
const MOTION := DIR + "/motions/swing_slash.motion.json"
const RIG := DIR + "/swing_rig.glb"
const OFFSET := 0.28
const POINTS := [
	{"name": "hand", "bone": "hand_r", "offset": Vector3.ZERO},
	{"name": "blade_base", "bone": "hand_r", "offset": Vector3(0, -0.282, 0.088)},
	{"name": "blade_tip", "bone": "hand_r", "offset": Vector3(0, -0.933, 0.325)},
]


static func _motion() -> Dictionary:
	return Motion.load_file(MOTION).motion


static func _rig(path: String = RIG):
	var scene := Model.load_scene(path)
	if not T.ok(scene != null, "%s loads as a model" % path):
		return null
	Fx.root().add_child(scene)
	return Model.Rig.new(scene)


static func _follow(layers: Array, extra: Dictionary = {}) -> Dictionary:
	var s := Fx.spec("3d", layers, {
		"duration": 0.42,
		"assets": {"slash": "follow/motions/swing_slash.motion.json", "rig": "follow/swing_rig.glb"},
		"motion": {"asset": "slash", "offset": OFFSET},
		"anchors": {"blade": ["blade_base", "blade_tip"]},
	})
	s.merge(extra, true)
	return s


static func _trail(extra: Dictionary = {}) -> Dictionary:
	var l := {"type": "trail", "id": "t", "life": 0.34, "length": 0.09, "path": {"type": "anchor", "anchor": "blade"}, "material": {}}
	l.merge(extra, true)
	return l


static func _has_warning(r: Dictionary, phrase: String, what: String) -> bool:
	for w in r.get("warnings", []):
		if str(w).contains(phrase):
			return T.ok(true, what)
	return T.ok(false, "%s: expected a warning containing \"%s\"; warnings were: %s" % [what, phrase, T.show(r.get("warnings", []))])


static func _verts(player: Node, id: String) -> PackedVector3Array:
	var layer = Fx.layer_by_id(player, id)
	if layer == null or layer.mesh.get_surface_count() == 0:
		return PackedVector3Array()
	return layer.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


static func _gap(a: PackedVector3Array, b: PackedVector3Array) -> float:
	if a.size() != b.size() or a.is_empty():
		return INF
	var worst := 0.0
	for i in a.size():
		worst = maxf(worst, a[i].distance_to(b[i]))
	return worst


static func test_the_fixture_motion_reads() -> void:
	var r := Motion.load_file(MOTION)
	T.no_errors(r, "swing_slash.motion.json")
	var m: Dictionary = r.motion
	T.eq(m["tracks"].keys(), ["hand", "blade_base", "blade_tip"], "its tracks, in file order")
	T.eq((m["tracks"]["blade_tip"]["pos"] as PackedVector3Array).size(), 49, "0.8 s at 60 per second: 49 samples")
	T.eq([m["length"], m["rate"], m["start"], m["loop"], m["dims"], m["clip"]], [0.8, 60.0, 0.0, false, 3, "slash"], "length, rate, start, loop, dims, clip")
	T.near(m["tracks"]["blade_tip"]["offset"], Vector3(0, -0.933, 0.325), "a track keeps its offset", 1e-6)
	T.ok(m["marks"].has("fast_peak"), "the bake marked the tip's fast window")


static func test_a_bad_motion_file_says_which_field() -> void:
	var good := {"format": "maneki-motion/0", "length": 0.1, "rate": 20, "tracks": {"a": {"bone": "b", "pos": [0, 0, 0, 1, 0, 0, 2, 0, 0]}}}
	T.no_errors(Motion.parse(good, "m"), "the smallest good motion")
	var cases := [
		[{"format": "maneki-motion/1"}, "m: format"],
		[{"length": 0}, "m: length"],
		[{"rate": "60"}, "m: rate"],
		[{"start": -1}, "m: start"],
		[{"loop": "yes"}, "m: loop"],
		[{"dims": 4}, "m: dims"],
		[{"tracks": {}}, "m: tracks"],
		[{"tracks": {"a": {"bone": "b", "pos": [0, 0]}}}, "m: tracks.a.pos"],
		[{"tracks": {"a": {"bone": "b", "pos": [0, 0, 0, 1, 0, 0, 2, 0, 0]}, "c": {"bone": "b", "pos": [0, 0, 0]}}}, "m: tracks.c.pos"],
		[{"tracks": {"a": {"bone": "b", "offset": [1], "pos": [0, 0, 0, 1, 0, 0, 2, 0, 0]}}}, "m: tracks.a.offset"],
		[{"tracks": {"a": {"bone": "b", "pos": [0, 0, 0, 1, 0, 0, 2, 0, 0], "rot": [0, 0, 0]}}}, "m: tracks.a.rot"],
		[{"tracks": {"a": {"bone": "b", "pos": [0, 0, 0, 1, 0, 0]}}}, "m: tracks"],
		[{"marks": {"hit": "now"}}, "m: marks.hit"],
		[{"extra": 1}, "m: unknown field"],
	]
	for c in cases:
		var bad := good.duplicate(true)
		bad.merge(c[0], true)
		var r := Motion.parse(bad, "m")
		T.ok(not r.ok and r.errors.any(func(e): return str(e).begins_with(c[1])), "%s: an error starting \"%s\", got %s" % [JSON.stringify(c[0]), c[1], T.show(r.errors)])
	T.has_error(Motion.load_file("res://nothing.motion.json"), "res://nothing.motion.json", "file not found")


static func test_the_curve_passes_through_every_sample_and_holds_at_the_ends() -> void:
	var m := _motion()
	var tr: Dictionary = m["tracks"]["blade_tip"]
	var pts: PackedVector3Array = tr["pos"]
	for i in pts.size():
		T.near(Motion.sample(m, tr, float(i) / 60.0), pts[i], "sample %d" % i, 1e-5)
	T.near(Motion.sample(m, tr, -1.0), pts[0], "before the clip: the first sample", 1e-6)
	T.near(Motion.sample(m, tr, 5.0), pts[pts.size() - 1], "after a clip that does not loop: the last sample", 1e-6)
	var looped := m.duplicate()
	looped["loop"] = true
	T.near(Motion.sample(looped, tr, 0.8 + 0.25), Motion.sample(m, tr, 0.25), "a looping motion wraps", 1e-6)
	var windowed := m.duplicate()
	windowed["start"] = 0.3
	T.near(Motion.sample(windowed, tr, 0.3), pts[0], "a motion baked from 0.3 s starts there", 1e-6)
	var line := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(2, 0, 0), Vector3(3, 0, 0)])
	T.near(Motion.segment(line, 1, 0.25), Vector3(1.25, 0, 0), "on a line it is the line", 1e-6)


static func test_the_curve_does_not_loop_at_a_sharp_turn() -> void:
	var p := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1.05, 0, 0), Vector3(1.05, 1, 0)])
	var furthest := 0.0
	for k in 21:
		var q := Motion.segment(p, 1, float(k) / 20.0)
		furthest = maxf(furthest, q.x)
	T.ok(furthest <= 1.05 + 1e-4, "between (1, 0) and (1.05, 0), before a right angle, x stays at or under 1.05 (got %.4f)" % furthest)


static func test_a_ring_read_at_the_samples_times_is_the_baked_curve() -> void:
	var m := _motion()
	var tr: Dictionary = m["tracks"]["blade_tip"]
	var pts: PackedVector3Array = tr["pos"]
	var ring := Motion.Ring.new(128)
	for i in pts.size():
		ring.push(float(i) / 60.0, pts[i])
	var worst := 0.0
	for k in 200:
		var t := 0.8 * float(k) / 199.0
		worst = maxf(worst, ring.sample(t).distance_to(Motion.sample(m, tr, t)))
	T.ok(worst < 1e-5, "the ring and the file give the same point at 200 times (largest gap %.7f)" % worst)


static func test_a_ring_overwrites_its_oldest_and_restarts_when_time_goes_back() -> void:
	var ring := Motion.Ring.new(4)
	for i in 6:
		ring.push(float(i), Vector3(i, 0, 0))
	T.eq([ring.count, ring.time_at(0), ring.time_at(3)], [4, 2.0, 5.0], "full: the four newest, oldest first")
	ring.push(5.0, Vector3(9, 0, 0))
	T.eq([ring.count, ring.point_at(3)], [4, Vector3(9, 0, 0)], "the same moment again (a hit-stop) replaces the newest")
	T.near(ring.sample(0.0), Vector3(2, 0, 0), "before the oldest: the oldest", 1e-6)
	ring.push(1.0, Vector3(1, 1, 1))
	T.eq([ring.count, ring.point_at(0)], [1, Vector3(1, 1, 1)], "an earlier moment (a restart) starts over")


static func test_a_ring_keeps_its_span_at_any_frame_rate() -> void:
	var cap := int(ceil(0.19 * Motion.RING_FPS)) + 8
	var ring := Motion.Ring.new(cap)
	for i in 1001:
		ring.push(float(i) * 0.001, Vector3(float(i) * 0.001, 0, 0))
	var span := ring.time_at(ring.count - 1) - ring.time_at(0)
	T.ok(span >= 0.19, "at 1000 samples a second a %d-slot ring still spans %.3f s (at least 0.19)" % [cap, span])
	T.near(ring.point_at(ring.count - 1), Vector3(1, 0, 0), "and its newest is the last pushed", 1e-9)
	T.near(ring.sample(0.9), Vector3(0.9, 0, 0), "and reads true between merged samples", 1e-6)


static func test_the_fixture_validates_and_keeps_its_motion() -> void:
	var r := Spec.load_file(FIX)
	T.no_errors(r, "blade_trail_3d.vfx.json")
	T.eq(r.warnings, [], "and has no warnings")
	T.eq(r.spec["motion"], {"asset": "slash", "offset": OFFSET}, "motion as written")
	T.eq(r.spec["_assets"]["slash"]["kind"], "motion", "a .motion.json is a motion asset")
	T.eq(r.spec["_assets"]["rig"]["kind"], "mesh", "a .glb is a mesh asset")
	T.ok(r.spec.has("_motion") and r.spec["_motion"]["tracks"].has("blade_tip"), "the parsed motion rides along for the runtime")
	T.eq(r.spec["preview"]["model"], "rig", "preview.model")
	T.eq(r.spec["preview"]["live"], false, "preview.live defaults to false")


static func test_motion_offset_defaults_to_zero() -> void:
	var raw := _follow([_trail()])
	raw["motion"] = {"asset": "slash"}
	var r := Fx.check(raw)
	T.no_errors(r, "a motion without an offset")
	T.eq(r.spec["motion"]["offset"], 0.0, "offset defaults to 0")


static func test_spec_mistakes_name_the_field() -> void:
	T.has_error(Fx.check(_follow([_trail()], {"motion": {}})), "motion.asset", "required")
	T.has_error(Fx.check(_follow([_trail()], {"motion": {"asset": "slsh"}})), "motion.asset", "did you mean \"slash\"")
	T.has_error(Fx.check(_follow([_trail()], {"motion": {"asset": "rig"}})), "motion.asset", "not a motion file")
	T.has_error(Fx.check(_follow([_trail()], {"motion": {"asset": "slash", "offset": -0.1}})), "motion.offset", "below the minimum")
	T.has_error(Fx.check(_follow([_trail()], {"motion": {"asset": "slash", "speed": 2}})), "motion.speed", "unknown field")
	var broken := Fx.temp_file("broken.motion.json", "{\"format\": \"maneki-motion/0\", \"length\": 1, \"rate\": 60, \"tracks\": {\"a\": {\"bone\": \"b\", \"pos\": [0, 0]}}}")
	var raw := _follow([Fx.sprite({"follow": "a"})], {"anchors": {}})
	raw["assets"]["broken"] = broken
	raw["motion"] = {"asset": "broken"}
	var r := Fx.check(raw)
	T.has_error(r, "motion.asset", "3 per sample")
	T.eq(r.errors.size(), 1, "a broken motion is one error, not one more per anchor reference (%s)" % T.show(r.errors))
	T.has_error(Fx.check(_follow([_trail()], {"anchors": {"blade": ["blade_base", "blade_tp"]}})), "anchors.blade", "did you mean \"blade_tip\"")
	T.has_error(Fx.check(_follow([_trail()], {"anchors": {"blade": ["a", "b", "c"]}})), "anchors.blade", "expected a track name")
	T.has_error(Fx.check(_follow([_trail()], {"anchors": ["blade"]})), "anchors", "expected {name")
	T.has_error(Fx.check(_follow([_trail({"path": {"type": "anchor", "anchor": "sword"}})])), "layers[0].path.anchor", "no anchor or track named \"sword\"")
	T.has_error(Fx.check(_follow([_trail({"path": {"type": "anchor"}})])), "layers[0].path.anchor", "required")
	T.has_error(Fx.check(_follow([Fx.sprite({"follow": "hands"})])), "layers[0].follow", "did you mean \"hand\"")
	T.has_error(Fx.check(_follow([Fx.sprite({"follow": 3})])), "layers[0].follow", "expected an anchor name")
	T.has_error(Fx.check(_follow([_trail()], {"preview": {"model": "slash"}})), "preview.model", "is not a model")
	T.has_error(Fx.check(_follow([_trail()], {"preview": {"model": "rig", "model_hide": "Sword"}})), "preview.model_hide", "list of node names")
	var flat := Fx.spec("2d", [Fx.sprite()], {"assets": {"slash": "follow/motions/swing_slash.motion.json", "rig": "follow/swing_rig.glb"}, "motion": {"asset": "slash"}})
	T.has_error(Fx.check(flat), "motion.asset", "3D positions")
	flat.erase("motion")
	flat["preview"] = {"model": "rig"}
	T.has_error(Fx.check(flat), "preview.model", "only valid in a 3d effect")


static func test_what_does_nothing_is_a_warning() -> void:
	_has_warning(Fx.check(Fx.spec("3d", [Fx.sprite({"follow": "staff_tip"})])), "is not in anchors and the effect has no motion file", "an anchor with no motion")
	T.no_errors(Fx.check(Fx.spec("3d", [Fx.sprite({"follow": "staff_tip"})])), "and the spec still plays")
	_has_warning(Fx.check(_follow([_trail({"width": 0.3})])), "layers[0].width: does nothing on a two-point anchor", "width on a blade")
	_has_warning(Fx.check(_follow([_trail({"facing": "plane"})])), "layers[0].facing: does nothing", "facing on a blade")
	_has_warning(Fx.check(_follow([_trail({"position": [0, 1, 0]})])), "layers[0].position: does nothing on a trail with an anchor path", "position on an anchor trail")
	_has_warning(Fx.check(_follow([{"type": "screen_flash", "life": 0.05, "follow": "hand"}])), "follow does nothing", "follow on a screen_flash")
	_has_warning(Fx.check(_follow([_trail()], {"duration": 0.8})), "past its end", "reading the clip past its end")
	_has_warning(Fx.check(Fx.spec("3d", [Fx.sprite()], {"preview": {"live": true}})), "nothing live to preview", "preview.live with no motion")
	var one := Fx.check(_follow([_trail({"path": {"type": "anchor", "anchor": "blade_tip"}, "width": 0.05})]))
	T.ok(not one.warnings.any(func(w): return str(w).contains("width")), "a one-point anchor keeps its width, with no warning (%s)" % T.show(one.warnings))


static func test_a_trail_on_a_blade_runs_from_base_to_tip() -> void:
	var p := Fx.player_from_file(FIX)
	if p == null:
		return
	var segments := 32
	for t in [0.05, 0.1, 0.2]:
		p.seek(t)
		var v := _verts(p, "trail")
		if not T.eq(v.size(), (segments + 1) * 2, "two vertices per segment edge"):
			continue
		var reach: float = minf(0.09, t)
		for i in [0, 8, segments]:
			var tt: float = t - reach * float(i) / float(segments)
			T.near(v[i * 2], p.core.anchors.point("blade_base", tt), "at %.2f s vertex %d is the base at %.4f s" % [t, i * 2, tt], 1e-5)
			T.near(v[i * 2 + 1], p.core.anchors.point("blade_tip", tt), "at %.2f s vertex %d is the tip at %.4f s" % [t, i * 2 + 1, tt], 1e-5)
		T.near(v[1], Motion.sample(p.spec()["_motion"], p.spec()["_motion"]["tracks"]["blade_tip"], OFFSET + t), "the head is the baked tip at clip time offset + t", 1e-5)
	var uvs: PackedVector2Array = Fx.layer_by_id(p, "trail").mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	T.eq([uvs[0], uvs[1], uvs[uvs.size() - 1]], [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)], "u along time from the head, v from the first point to the second")


static func test_a_one_point_anchor_keeps_width() -> void:
	var p := Fx.player_from_dict(_follow([_trail({"path": {"type": "anchor", "anchor": "blade_tip"}, "width": 0.1, "facing": "plane"})]))
	if p == null:
		return
	p.seek(0.12)
	var v := _verts(p, "t")
	T.near(v[0].distance_to(v[1]), 0.1, "the head is width wide", 1e-4)
	T.near((v[0] + v[1]) * 0.5, p.core.anchors.point("blade_tip", 0.12), "around the point", 1e-4)


static func test_follow_puts_the_layer_on_the_anchor() -> void:
	var p := Fx.player_from_dict(_follow([Fx.sprite({"id": "s", "follow": "blade_tip", "position": [0, 0.1, 0]}), Fx.sprite({"id": "b", "follow": "blade", "billboard": false})]))
	if p == null:
		return
	for t in [0.0, 0.11, 0.3]:
		p.seek(t)
		var tip: Vector3 = p.core.anchors.point("blade_tip", t)
		T.near((Fx.layer_by_id(p, "s").node as Node3D).position, tip + Vector3(0, 0.1, 0), "at %.2f s the sprite sits on the tip, offset by position" % t, 1e-5)
		T.near((Fx.layer_by_id(p, "b").node as Node3D).position, p.core.anchors.point("blade_base", t), "a two-point anchor gives its first point", 1e-5)


static func test_an_anchor_with_no_motion_sits_at_the_origin() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [Fx.sprite({"id": "s", "follow": "hand", "position": [0, 1, 0]}), {"type": "trail", "id": "t", "path": {"type": "anchor", "anchor": "hand"}, "material": {}}]))
	if p == null:
		return
	p.seek(0.4)
	T.near((Fx.layer_by_id(p, "s").node as Node3D).position, Vector3(0, 1, 0), "the sprite stays at its position", 1e-6)
	var v := _verts(p, "t")
	T.ok(not v.is_empty() and Array(v).all(func(q): return q.length() < 0.2), "the trail is a collapsed ribbon at the origin")


static func test_seek_stays_pure_with_anchors() -> void:
	var p := Fx.player_from_file(FIX)
	var fresh := Fx.player_from_file(FIX)
	if p == null or fresh == null:
		return
	for b in [0.0, 0.07, 0.15, 0.3]:
		for a in [0.4, 0.0, 0.12]:
			p.seek(a)
			p.seek(b)
		fresh.seek(b)
		T.eq(Fx.snapshot(p, false), Fx.snapshot(fresh, false), "seek(%s) after other seeks equals a fresh seek" % str(b))


static func test_a_hit_stop_holds_the_anchors() -> void:
	var p := Fx.player_from_dict(_follow([_trail()], {"events": [{"type": "hit_stop", "at": 0.1, "duration": 0.1}]}))
	if p == null:
		return
	p.seek(0.12)
	var held := _verts(p, "t")
	var clock: float = p.core.anchors.now
	p.seek(0.19)
	T.eq(p.core.anchors.now, clock, "the anchor clock stands still in the hold")
	T.near(_verts(p, "t"), held, "and the trail with it", 1e-6)
	p.seek(0.25)
	T.near(p.core.anchors.now, 0.15, "after the hold the clock runs on, the hold taken out", 1e-6)


static func test_a_live_skeleton_draws_the_baked_trail() -> void:
	var rig = _rig()
	var baked := Fx.player_from_file(FIX)
	var live := Fx.player_from_file(FIX)
	if rig == null or baked == null or live == null:
		return
	live.bind_skeleton(rig.skeleton)
	T.ok(live.core.anchors.is_live("blade_tip") and live.core.anchors.is_live("blade_base"), "every track is live")
	var tol := 0.1 * Motion.max_step(baked.spec()["_motion"])
	for fps in [60.0, 50.0, 144.0]:
		var worst := 0.0
		var at := 0.0
		for k in int(0.4 * fps) + 1:
			var t: float = float(k) / fps
			rig.pose("slash", OFFSET + t)
			live.seek(t)
			live.core.anchors._on_skeleton_updated()
			baked.seek(t)
			var g := _gap(_verts(baked, "trail"), _verts(live, "trail"))
			if g > worst:
				worst = g
				at = t
		T.ok(worst <= tol, "at %d fps the live ribbon stays within %.4f m of the baked one (largest gap %.4f m at %.3f s)" % [int(fps), tol, worst, at])
		print("   live skeleton at %d fps: largest gap %.4f m at %.3f s (allowed %.4f m)" % [int(fps), worst, at, tol])
		live.seek(0.0)
	live.unbind()
	T.ok(not live.core.anchors.is_live("blade_tip"), "unbind goes back to the baked motion")


static func test_a_late_binding_starts_with_the_baked_history() -> void:
	var rig = _rig()
	var baked := Fx.player_from_file(FIX)
	var live := Fx.player_from_file(FIX)
	if rig == null or baked == null or live == null:
		return
	var t0 := 0.1
	rig.pose("slash", OFFSET + t0)
	live.play(t0)
	live.bind_skeleton(rig.skeleton)
	var ring = live.core.anchors._rings["blade_tip"]
	T.ok(ring.count > 1 and ring.time_at(0) < t0 - 0.05, "the ring holds samples before the binding (%d, from %.3f s)" % [ring.count, ring.time_at(0)])
	baked.seek(t0)
	live.seek(t0)
	var tol := 0.1 * Motion.max_step(baked.spec()["_motion"])
	var g := _gap(_verts(baked, "trail"), _verts(live, "trail"))
	T.ok(g <= tol, "at the binding the live trail is the baked one, tail included (largest gap %.4f m, allowed %.4f m)" % [g, tol])


static func test_a_live_history_stays_in_the_world() -> void:
	var p := Fx.player_from_dict(_follow([_trail()]))
	if p == null:
		return
	var marker := Node3D.new()
	Fx.root().add_child(marker)
	p.bind_anchor("blade_tip", marker, Vector3.ZERO)
	p.play()
	for k in 6:
		marker.position = Vector3(float(k + 1) * 0.1, 0, 0)
		p._process(1.0 / 60.0)
	var t: float = p.core.anchors.now
	T.near(p.core.anchors.point("blade_tip", t), Vector3(0.6, 0, 0), "a bound node is recorded each frame before the effect draws", 1e-5)
	(p as Node3D).position = Vector3(0, 0, 2)
	T.near(p.core.anchors.point("blade_tip", t), Vector3(0.6, 0, -2), "moving the effect leaves the recorded path where it was in the world", 1e-5)


static func test_the_previews_live_replay_draws_the_baked_trail() -> void:
	var baked := Fx.player_from_file(FIX)
	var live := Fx.player_from_file(FIX)
	if baked == null or live == null:
		return
	live.core.anchors.set_replay(true)
	var tol := 0.1 * Motion.max_step(baked.spec()["_motion"])
	var worst := 0.0
	for t in [0.02, 0.08, 0.13, 0.2, 0.33]:
		baked.seek(t)
		live.seek(t)
		worst = maxf(worst, _gap(_verts(baked, "trail"), _verts(live, "trail")))
	T.ok(worst <= tol, "replayed at 60 fps through the live path, the ribbon stays within %.4f m (largest gap %.4f m)" % [tol, worst])
	var scrubbed := Fx.player_from_file(FIX)
	scrubbed.core.anchors.set_replay(true)
	scrubbed.seek(0.3)
	scrubbed.seek(0.13)
	live.seek(0.13)
	T.eq(_verts(scrubbed, "trail"), _verts(live, "trail"), "a replay is a function of time: scrubbing back gives the same frame")


static func test_the_fixture_motion_is_a_fresh_bake_of_a_fresh_rig() -> void:
	var path := Fx.TEMP_DIR + "/swing_rig.glb"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Fx.TEMP_DIR))
	T.eq(MakeRig.write(path), OK, "make_rig.gd writes the rig")
	var rig = _rig(path)
	if rig == null:
		return
	var tracks := Bake.bake(rig, "slash", POINTS, 0.0, 0.8, 60.0)
	var file := _motion()
	for name in file["tracks"]:
		var want: PackedVector3Array = file["tracks"][name]["pos"]
		var got: Array = tracks[name]["pos"]
		T.eq(got.size(), want.size(), "%s: as many samples" % name)
		var worst := 0.0
		for i in mini(got.size(), want.size()):
			worst = maxf(worst, (got[i] as Vector3).distance_to(want[i]))
		T.ok(worst < 0.0002, "%s: the committed samples are a fresh bake (largest gap %.6f)" % [name, worst])


static func test_the_bake_keeps_root_motion_in_the_samples() -> void:
	var rig = _rig()
	if rig == null:
		return
	var tracks := Bake.bake(rig, "lunge", [{"name": "hips", "bone": "hips", "offset": Vector3.ZERO}], 0.0, 0.6, 60.0)
	var pos: Array = tracks["hips"]["pos"]
	T.near((pos[pos.size() - 1] as Vector3).z - (pos[0] as Vector3).z, 0.6, "the lunge's 0.6 m forward is in the hips track", 1e-3)


static func test_bake_point_arguments() -> void:
	T.eq(Bake.parse_point("blade_tip=hand.r+0,-0.5,0.25"), {"name": "blade_tip", "bone": "hand.r", "offset": Vector3(0, -0.5, 0.25)}, "name=bone+x,y,z")
	T.eq(Bake.parse_point("hand=hand_r"), {"name": "hand", "bone": "hand_r", "offset": Vector3.ZERO}, "name=bone")
	for bad in ["hand_r", "=hand_r", "a=hand_r+1,2", "a=+1,2,3", "a=b+x,y,z"]:
		T.eq(Bake.parse_point(bad), {}, "%s is refused" % bad)


static func test_the_baked_file_reads_back() -> void:
	var tracks := {"tip": {"bone": "hand_r", "offset": Vector3(0, 1, 0), "pos": [Vector3(0, 0, 0), Vector3(0.12345, -1, 2), Vector3(1, 1, 1)], "rot": []}}
	var text := Bake.to_json("res://x/hero.glb", "slash", 0.25, 0.04, 50.0, false, tracks, {"fast_peak": 0.3}, false)
	var r := Motion.parse(JSON.parse_string(text), "baked")
	T.no_errors(r, "the baked text")
	T.eq([r.motion["model"], r.motion["clip"], r.motion["start"], r.motion["length"], r.motion["rate"]], ["hero.glb", "slash", 0.25, 0.04, 50.0], "model, clip, start, length, rate")
	T.near(r.motion["tracks"]["tip"]["pos"][1], Vector3(0.1235, -1, 2), "positions to four decimals", 1e-6)


static func test_the_rig_finds_the_sword_and_the_swing() -> void:
	var rig = _rig()
	if rig == null:
		return
	T.eq(rig.clips(), PackedStringArray(["idle", "lunge", "slash"]), "the rig's clips")
	var att: Array = rig.attachments()
	T.eq(att.size(), 1, "one mesh moves with one bone")
	if att.size() == 1:
		T.eq([att[0]["mesh"], att[0]["bone"]], ["Sword", "hand_r"], "the sword, on the right hand")
		T.near(att[0]["far"], Vector3(0, -0.933, 0.325), "its far end, in the hand's frame", 2e-3)
		T.ok((att[0]["near"] as Vector3).length() < 0.05, "its near end at the grip")
	var bi: int = rig.skeleton.find_bone("hand_r")
	var p: Dictionary = rig.path("slash", bi, Vector3(0, -0.933, 0.325), 0.0, 0.8)
	var a := Model.analyze(p["times"], p["pts"])
	T.ok(a["peak"] > 0.36 and a["peak"] < 0.45, "the tip is fastest mid-swing (%.3f s)" % a["peak"])
	T.eq(a["windows"].size(), 1, "one fast window")
	if a["windows"].size() == 1:
		var w: Dictionary = a["windows"][0]
		T.ok(w["from"] < w["peak"] and w["peak"] <= w["to"] and w["to"] <= w["stop"], "from, peak, to and stop in order (%s)" % T.show(w))


static func test_speed_analysis_on_a_known_path() -> void:
	var times := PackedFloat64Array()
	var pts := PackedVector3Array()
	for i in 121:
		var t := float(i) / 120.0
		times.append(t)
		pts.append(Vector3(sin(PI * t) * 0.0 + (1.0 - cos(PI * t)) * 0.5, 0, 0))
	var a := Model.analyze(times, pts)
	T.near(a["peak"], 0.5, "x = (1 - cos(pi t)) / 2 is fastest at 0.5 s", 0.01)
	T.near(a["peak_speed"], PI * 0.5, "at pi / 2 per second", 0.01)
	T.near(a["windows"][0]["from"], 1.0 / 6.0, "at least half that fast from 1/6 s", 0.01)
	T.near(a["windows"][0]["to"], 5.0 / 6.0, "to 5/6 s", 0.01)
	T.near(a["distance"], 1.0, "it travels 1", 1e-3)


static func test_the_stage_poses_the_model_with_every_seek() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(64, 48)
	vp.own_world_3d = true
	Fx.root().add_child(vp)
	var r := Vfx.load_effect(FIX)
	if not T.no_errors(r, "the fixture loads"):
		return
	var stage := Stage.new()
	stage.build(vp, r.player, {"anchors": true, "live": false})
	T.ok(stage.has_model(), "the stage shows the preview model")
	T.eq(stage.model.warnings, [], "with no warnings")
	T.ok(stage.model.nodes.any(func(n): return n.name == "AnchorTracks"), "anchors on: the tracks are drawn")
	var rig = stage.model.rig
	var tip_bone: int = rig.skeleton.find_bone("hand_r")
	for t in [0.0, 0.12, 0.3]:
		r.player.seek(t)
		T.near(rig.player.current_animation_position, OFFSET + t, "seek(%.2f) poses the clip at %.2f s" % [t, OFFSET + t], 1e-5)
	r.player.seek(0.4 - OFFSET)
	T.near(rig.point(tip_bone, Vector3(0, -0.933, 0.325)), r.player.core.anchors.point("blade_tip", 0.4 - OFFSET), "the anchor is on the model's blade", 1e-3)
	var plain := Vfx.load_effect(Fx.FIXTURE_3D)
	var stage2 := Stage.new()
	var vp2 := SubViewport.new()
	vp2.own_world_3d = true
	Fx.root().add_child(vp2)
	stage2.build(vp2, plain.player)
	T.ok(stage2.model == null and not stage2.has_model(), "an effect with no model or motion gets no stage model")
