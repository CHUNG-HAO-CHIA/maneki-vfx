extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Motion := preload("../../addons/maneki_vfx/runtime/motion.gd")
const Model := preload("../../addons/maneki_vfx/tools/model.gd")

const DIR := "res://tests/fixtures/follow"
const OFFSET := 0.15


static func _spec(layers: Array, extra: Dictionary = {}) -> Dictionary:
	var s := Fx.spec("3d", layers, {
		"duration": 0.6,
		"assets": {"slash": "follow/motions/swing_slash_hands.motion.json"},
		"motion": {"asset": "slash", "offset": OFFSET},
		"anchors": {"arms": ["hand_l", "blade_tip"]},
	})
	s.merge(extra, true)
	return s


static func _beam(extra: Dictionary = {}) -> Dictionary:
	var l := {"type": "beam", "id": "b", "from": "hand_l", "to": "blade_tip", "material": {}}
	l.merge(extra, true)
	return l


static func _end(p, which: String, u: float = 0.5) -> Vector3:
	var layer = Fx.layer_by_id(p, "b")
	return (layer.node as Node3D).transform * layer.end_point(which, u)


static func test_a_beam_runs_between_two_anchors() -> void:
	for shape in ["straight", "sag", "jagged"]:
		var p := Fx.player_from_dict(_spec([_beam({"shape": shape, "position": [0.3, 0.1, -0.2], "rotation": [0, 25, 10], "scale": 1.4})]))
		if p == null:
			return
		var layer = Fx.layer_by_id(p, "b")
		for t in [0.05, 0.25, 0.4]:
			p.seek(t)
			var from: Vector3 = p.core.anchors.point("hand_l", t)
			var to: Vector3 = p.core.anchors.point("blade_tip", t)
			T.near(_end(p, "from"), from, "%s at %.2f s: from is the left hand, wherever the layer is" % [shape, t], 1e-5)
			T.near(_end(p, "to"), to, "%s at %.2f s: to is the blade's tip" % [shape, t], 1e-5)
			var lines: Array = layer.shape_at(0.5, t)
			var pts: Array = lines[0]["pts"]
			var xf: Transform3D = (layer.node as Node3D).transform
			T.near(xf * (pts[0] as Vector3), from, "%s at %.2f s: the beam's line starts at the hand" % [shape, t], 1e-5)
			T.near(xf * (pts[pts.size() - 1] as Vector3), to, "%s at %.2f s: and ends at the tip" % [shape, t], 1e-5)
	var q := Fx.player_from_dict(_spec([_beam()]))
	q.seek(0.05)
	var early := _end(q, "to")
	q.seek(0.3)
	T.ok(_end(q, "to").distance_to(early) > 0.5, "the tip end moves with the slash")


static func test_a_two_point_anchor_gives_its_first_point_and_positions_still_work() -> void:
	var p := Fx.player_from_dict(_spec([_beam({"from": "arms", "to": [0, 2, 0]})]))
	if p == null:
		return
	p.seek(0.2)
	T.near(_end(p, "from"), p.core.anchors.point("hand_l", 0.2), "a two-point anchor: its first point", 1e-5)
	T.near(_end(p, "to"), Vector3(0, 2, 0), "a position end is the position, as before", 1e-5)


static func test_set_point_still_wins() -> void:
	var p := Fx.player_from_dict(_spec([_beam()]))
	if p == null:
		return
	p.seek(0.2)
	p.set_point("b", "to", Vector3(1, 1, 1))
	p.seek(0.2)
	T.near(_end(p, "to"), Vector3(1, 1, 1), "set_point wins over the anchor", 1e-5)
	p.set_point("b", "to", null)
	p.seek(0.2)
	T.near(_end(p, "to"), p.core.anchors.point("blade_tip", 0.2), "and null hands the end back to the anchor", 1e-5)


static func test_a_beam_end_follows_a_live_skeleton() -> void:
	var scene := Model.load_scene(DIR + "/swing_rig.glb")
	if not T.ok(scene != null, "the rig loads"):
		return
	Fx.root().add_child(scene)
	var rig := Model.Rig.new(scene)
	var p := Fx.player_from_dict(_spec([_beam()]))
	if p == null:
		return
	p.bind_skeleton(rig.skeleton)
	var tip_bone: int = rig.skeleton.find_bone("hand_r")
	var hand_bone: int = rig.skeleton.find_bone("hand_l")
	var worst := 0.0
	for t in [0.1, 0.25, 0.33]:
		rig.pose("slash", OFFSET + t)
		p.seek(t)
		p.core.anchors._on_skeleton_updated()
		worst = maxf(worst, _end(p, "to").distance_to(rig.point(tip_bone, Vector3(0, -0.933, 0.325))))
		worst = maxf(worst, _end(p, "from").distance_to(rig.point(hand_bone, Vector3(0, -0.05, 0))))
	T.ok(worst < 1e-4, "the live ends are on the posed bones (largest gap %.6f m)" % worst)


static func test_a_2d_beam_end_on_a_bound_node() -> void:
	var raw := Fx.spec("2d", [{"type": "beam", "id": "b", "from": "hand", "to": [200, 0], "material": {}}])
	var r := Fx.check(raw)
	T.no_errors(r, "a 2D beam on an anchor with no motion")
	T.ok(r.warnings.any(func(w): return str(w).begins_with("layers[0].from") and str(w).contains("bind_anchor(\"hand\"")), "it says the anchor stays at the origin until the game binds it (%s)" % T.show(r.warnings))
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	var hand := Node2D.new()
	hand.position = Vector2(40, -30)
	Fx.root().add_child(hand)
	p.bind_anchor("hand", hand, Vector2.ZERO)
	p.seek(0.3)
	var layer = Fx.layer_by_id(p, "b")
	var e: Vector3 = layer.end_point("from", 0.5)
	var at: Vector2 = (layer.node as Node2D).transform * Vector2(e.x, e.y)
	T.near(at, Vector2(40, -30), "the 2D end sits on the bound node", 1e-4)


static func test_beam_anchor_mistakes_name_the_field() -> void:
	T.no_errors(Fx.check(_spec([_beam()])), "a beam between two anchors")
	T.has_error(Fx.check(_spec([_beam({"from": "hand_r"})])), "layers[0].from", "no anchor or track named \"hand_r\"")
	T.has_error(Fx.check(_spec([_beam({"to": "blade_tp"})])), "layers[0].to", "did you mean \"blade_tip\"")
	T.has_error(Fx.check(_spec([_beam({"to": 2})])), "layers[0].to", "write every axis")
	T.has_error(Fx.check(_spec([_beam({"from": {"curve": "x"}})])), "layers[0].from", "")
