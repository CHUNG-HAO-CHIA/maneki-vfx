extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Lint := preload("../../addons/maneki_vfx/runtime/lint.gd")
const LogCatcher := preload("../lib/log_catcher.gd")

const FROM := [-1.0, 0.5, 0.0]
const TO := [2.0, 0.5, 0.0]


static func _beam(id: String, extra: Dictionary = {}) -> Dictionary:
	var l := {"type": "beam", "id": id, "from": "from", "to": "to", "material": {}}
	l.merge(extra, true)
	return l


static func _spec(layers: Array, extra: Dictionary = {}) -> Dictionary:
	var s := Fx.spec("3d", layers, {"points": {"from": FROM, "to": TO}})
	s.merge(extra, true)
	return s


static func _end(p: Node, id: String, which: String) -> Vector3:
	var layer = Fx.layer_by_id(p, id)
	return (p as Node3D).global_transform * ((layer.node as Node3D).transform * layer.end_point(which, 0.5))


static func _origin(p: Node, id: String) -> Vector3:
	return ((Fx.layer_by_id(p, id).node) as Node3D).global_position


static func test_points_validate() -> void:
	var r := Fx.check(_spec([_beam("a"), Fx.sprite({"id": "hit", "follow": "to"})]))
	T.no_errors(r, "beams on points and a sprite that follows one")
	T.eq(r.warnings.filter(func(w): return str(w).contains("bind_anchor")), [], "a point name is not taken for an unbound anchor")
	T.eq(r.spec.points, {"from": FROM, "to": TO}, "the checked spec keeps the points")
	T.has_error(Fx.check(_spec([_beam("a")], {"points": {"to": 3}})), "points.to", "[x, y, z]", "a lone number")
	T.has_error(Fx.check(_spec([_beam("a")], {"points": {"from": FROM, "to": [1, 2]}})), "points.to", "[x, y, z]", "two numbers in 3D")
	T.has_error(Fx.check(_spec([_beam("a")], {"points": {"From": FROM}})), "points.From", "not a valid point name", "a capital letter")
	T.has_error(Fx.check(Fx.spec("2d", [{"type": "beam", "from": "a", "to": [1, 2, 3], "material": {}}], {"points": {"a": [1, 2, 3]}})), "points.a", "[x, y] in pixels", "three numbers in 2D")
	T.has_error(Fx.check(_spec([_beam("a")], {"anchors": {"to": "hand"}})), "points.to", "also an anchor", "a point and an anchor with one name")
	var unused := Fx.check(_spec([_beam("a")], {"points": {"from": FROM, "to": TO, "spare": [0, 0, 0]}}))
	T.ok(unused.warnings.any(func(w): return str(w).begins_with("points.spare: no layer uses it")), "an unused point is named (%s)" % T.show(unused.warnings))


static func test_every_layer_on_a_point_moves_with_it() -> void:
	var p := Fx.player_from_dict(_spec([_beam("glow"), _beam("core"), Fx.sprite({"id": "hit", "follow": "to", "position": [0, 0.1, 0]}), Fx.sprite({"id": "muzzle", "follow": "from"})]))
	if p == null:
		return
	p.seek(0.5)
	for id in ["glow", "core"]:
		T.near(_end(p, id, "from"), Vector3(-1, 0.5, 0), "%s starts on the from point" % id)
		T.near(_end(p, id, "to"), Vector3(2, 0.5, 0), "%s ends on the to point" % id)
	T.near(_origin(p, "hit"), Vector3(2, 0.6, 0), "the impact sits on to, offset by its position")
	p.set_point("to", Vector3(0.5, -1, 3))
	for id in ["glow", "core"]:
		T.near(_end(p, id, "to"), Vector3(0.5, -1, 3), "set_point(\"to\") moves %s's end" % id)
		T.near(_end(p, id, "from"), Vector3(-1, 0.5, 0), "and leaves %s's other end" % id)
	T.near(_origin(p, "hit"), Vector3(0.5, -0.9, 3), "and carries the impact")
	T.near(_origin(p, "muzzle"), Vector3(-1, 0.5, 0), "but not what sits on from")
	p.set_point("to", null)
	T.near(_end(p, "core", "to"), Vector3(2, 0.5, 0), "null hands the point back to the spec")


static func test_points_are_in_world_space_when_the_effect_moves() -> void:
	var p := Fx.player_from_dict(_spec([_beam("core")]))
	if p == null:
		return
	(p as Node3D).transform = Transform3D(Basis(Vector3.UP, deg_to_rad(90)), Vector3(5, 0, 0))
	p.seek(0.5)
	T.near(_end(p, "core", "to"), (p as Node3D).global_transform * Vector3(2, 0.5, 0), "a spec point is in the effect's space")
	p.set_point("to", Vector3(1, 1, 1))
	T.near(_end(p, "core", "to"), Vector3(1, 1, 1), "a set point is in world space")


static func test_one_layer_set_point_still_works_and_wins() -> void:
	var p := Fx.player_from_dict(_spec([_beam("glow"), _beam("core")]))
	if p == null:
		return
	p.seek(0.5)
	p.set_point("core", "to", Vector3(0, 3, 0))
	T.near(_end(p, "core", "to"), Vector3(0, 3, 0), "the three-argument call moves one beam")
	T.near(_end(p, "glow", "to"), Vector3(2, 0.5, 0), "and only that one")
	p.set_point("to", Vector3(1, 1, 1))
	T.near(_end(p, "core", "to"), Vector3(0, 3, 0), "a layer's own end wins over the named point")
	T.near(_end(p, "glow", "to"), Vector3(1, 1, 1), "the rest follow the point")
	p.set_point("core", "to", null)
	T.near(_end(p, "core", "to"), Vector3(1, 1, 1), "null on the layer hands it back to the point")


static func test_a_point_bound_to_a_node_tracks_it() -> void:
	var p := Fx.player_from_dict(_spec([_beam("core"), Fx.sprite({"id": "hit", "follow": "to"})]))
	if p == null:
		return
	var hand := Node3D.new()
	var target := Node3D.new()
	Fx.root().add_child(hand)
	Fx.root().add_child(target)
	hand.position = Vector3(0, 1.5, 0)
	target.position = Vector3(4, 0, 0)
	p.bind_point("from", hand, Vector3(0, 0, 0.2))
	p.bind_point("to", target)
	p.seek(0.5)
	T.near(_end(p, "core", "from"), Vector3(0, 1.5, 0.2), "from sits on the hand, offset in the hand's space")
	T.near(_end(p, "core", "to"), Vector3(4, 0, 0), "to sits on the target")
	target.position = Vector3(-3, 2, 1)
	p.play(0.5)
	p._process(1.0 / 60.0)
	T.near(_end(p, "core", "to"), Vector3(-3, 2, 1), "the next frame follows the moved target")
	T.near(_origin(p, "hit"), Vector3(-3, 2, 1), "and the impact on it")
	p.bind_point("to", null)
	p.seek(0.5)
	T.near(_end(p, "core", "to"), Vector3(2, 0.5, 0), "binding null hands it back")
	hand.queue_free()
	target.queue_free()


static func test_unknown_points_warn_and_change_nothing() -> void:
	var p := Fx.player_from_dict(_spec([_beam("core")]))
	if p == null:
		return
	p.seek(0.5)
	T.allow_engine_errors()
	p.set_point("too", Vector3(9, 9, 9))
	p.set_point("to", Vector2(1, 1))
	T.near(_end(p, "core", "to"), Vector3(2, 0.5, 0), "a misspelled point and a 2D value move nothing")


static func test_span_places_a_layer_along_the_segment() -> void:
	var raw := _spec([
		_beam("core"),
		Fx.sprite({"id": "mid", "span": {"from": "from", "to": "to", "at": 0.5}}),
		Fx.sprite({"id": "lifted", "span": {"from": "from", "to": "to", "at": 1}, "position": [0, 0.3, 0]}),
		{"type": "mesh_shell", "id": "sheath", "mesh": "quad", "span": {"from": "from", "to": "to", "stretch": true}, "position": [0.5, 0, 0], "material": {}},
		Fx.sprite({"id": "head", "span": {"from": "from", "to": "to", "at": {"curve": [[0, 0], [1, 1]]}}}),
		Fx.sprite({"id": "kept", "span": {"from": "from", "to": "to", "at": 0.5, "align": false}, "position": [0, 0.3, 0]}),
	], {"points": {"from": [0, 0, 0], "to": [0, 0, -4]}})
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	p.seek(0.5)
	T.near(_origin(p, "mid"), Vector3(0, 0, -2), "at 0.5 is halfway")
	var mid := (Fx.layer_by_id(p, "mid").node as Node3D).transform.basis
	T.near(mid.x.normalized(), Vector3(0, 0, -1), "aligned: its +x runs along the segment")
	T.near(mid.y.normalized(), Vector3(0, 1, 0), "and its +y stays up")
	T.near(_origin(p, "lifted"), Vector3(0, 0.3, -4), "position offsets it in the segment's frame")
	var sheath := (Fx.layer_by_id(p, "sheath").node as Node3D).transform
	T.near(sheath.basis.x.length(), 4.0, "stretch scales x by the length", 1e-4)
	T.near(sheath.origin, Vector3(0, 0, -2), "and x is measured in lengths: position [0.5, 0, 0] is halfway")
	T.near(_origin(p, "head"), Vector3(0, 0, -2), "a curve on at moves the layer along over its life")
	p.seek(0.0)
	T.near(_origin(p, "head"), Vector3(0, 0, 0), "it starts at from")
	p.seek(0.5)
	T.near(_origin(p, "kept"), Vector3(0, 0.3, -2), "align false keeps the layer's own axes")
	p.set_point("to", Vector3(0, 4, 0))
	T.near(_origin(p, "mid"), Vector3(0, 2, 0), "moving a point moves what spans it")
	var up := (Fx.layer_by_id(p, "mid").node as Node3D).transform.basis
	T.near(up.x.normalized(), Vector3(0, 1, 0), "a vertical segment still has a frame")
	T.near((Fx.layer_by_id(p, "sheath").node as Node3D).transform.basis.x.length(), 4.0, "and stretch follows the new length", 1e-4)


static func test_a_stretched_burst_stretches_its_emitter_not_its_particles() -> void:
	var raw := _spec([
		{"type": "burst", "id": "dust", "count": 8, "emit_shape": "box", "emit_size": [0.5, 0.1, 0.1], "span": {"from": "from", "to": "to", "at": 0.5, "stretch": true}},
	])
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	p.seek(0.1)
	var layer = Fx.layer_by_id(p, "dust")
	T.near((layer.node as Node3D).transform.basis.get_scale(), Vector3.ONE, "the burst's node keeps its scale", 1e-5)
	T.near(layer.material.get_shader_parameter("u_emit_size"), Vector3(1.5, 0.1, 0.1), "its box is half a segment of 3 long")
	T.near(_origin(p, "dust"), Vector3(0.5, 0.5, 0), "centered halfway")


static func test_span_in_2d() -> void:
	var raw := Fx.spec("2d", [
		{"type": "beam", "id": "core", "from": "a", "to": "b", "material": {}},
		Fx.sprite({"id": "mid", "span": {"from": "a", "to": "b", "at": 0.5}, "position": [0, -10]}),
	], {"points": {"a": [0, 0], "b": [0, 200]}})
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	p.seek(0.5)
	var n := Fx.layer_by_id(p, "mid").node as Node2D
	T.near(n.position, Vector2(10, 100), "halfway, lifted 10 px off the line in the turned frame")
	T.near(n.rotation, PI / 2.0, "turned to run down the screen")
	p.set_point("b", Vector2(300, 0))
	T.near(n.position, Vector2(150, -10), "the point moves it")


static func test_span_mistakes_name_the_field() -> void:
	T.has_error(Fx.check(_spec([_beam("a"), Fx.sprite({"span": {"from": "from"}})])), "layers[1].span.to", "required", "a span needs both ends")
	T.has_error(Fx.check(_spec([_beam("a"), Fx.sprite({"span": {"from": "from", "to": "to"}, "follow": "to"})])), "layers[1].span", "span or follow", "span and follow")
	T.has_error(Fx.check(_spec([_beam("a"), {"type": "screen_flash", "span": {"from": "from", "to": "to"}}])), "layers[1].span", "covers the screen", "span on a flash")
	T.has_error(Fx.check(_spec([_beam("a"), Fx.sprite({"span": {"from": "from", "to": "to", "at": 0.5, "turn": true}})])), "layers[1].span.turn", "unknown field", "a misspelled span field")
	var r := Fx.check(_spec([_beam("a"), Fx.sprite({"span": {"from": "from", "to": "to", "stretch": true}})]))
	T.ok(r.warnings.any(func(w): return str(w).begins_with("layers[1].span.stretch: a billboard")), "stretching a billboard is a warning (%s)" % T.show(r.warnings))


static func test_stacked_beams_on_numbers_get_a_lint() -> void:
	var raw := Fx.spec("3d", [
		{"type": "beam", "id": "glow", "from": [-1, 0.5, 0], "to": [2, 0.5, 0], "opacity": {"curve": [[0, 1], [1, 0]]}, "material": {"emission": 2}},
		{"type": "beam", "id": "core", "from": [-1, 0.5, 0], "to": [2, 0.5, 0], "material": {"emission": 3}},
		Fx.sprite({"id": "impact", "position": [2, 0.5, 0], "material": {"emission": 3}}),
		{"type": "burst", "id": "sparks", "start": 0.05},
	])
	var r := Fx.check(raw)
	T.no_errors(r, "the stacked spec")
	var lints := Lint.lint(r.spec).filter(func(w): return str(w).begins_with("Points:"))
	T.eq(lints.size(), 1, "one Points lint (%s)" % T.show(Lint.lint(r.spec)))
	if lints.size() == 1:
		var w := str(lints[0])
		T.ok(w.contains("layers[0] (\"glow\"), layers[1] (\"core\"), from [-1, 0.5, 0] to [2, 0.5, 0]"), "it names the stack and its ends: %s" % w)
		T.ok(w.contains("\"points\": {\"from\": [-1, 0.5, 0], \"to\": [2, 0.5, 0]}"), "it writes the fix: %s" % w)
		T.ok(w.contains("layers[2] (\"impact\")"), "and names the layer sitting on an end: %s" % w)
	var fixed := _spec([
		_beam("glow", {"opacity": {"curve": [[0, 1], [1, 0]]}, "material": {"emission": 2}}), _beam("core", {"material": {"emission": 3}}),
		Fx.sprite({"id": "impact", "follow": "to", "material": {"emission": 3}}), {"type": "burst", "id": "sparks", "start": 0.05},
	])
	var rf := Fx.check(fixed)
	T.no_errors(rf, "the fixed spec")
	T.eq(Lint.lint(rf.spec).filter(func(w): return str(w).begins_with("Points:")), [], "beams on points get no lint")
	var fan := Fx.spec("3d", [
		{"type": "beam", "from": [0, 0, 0], "to": [1, 0, 0], "material": {}},
		{"type": "beam", "from": [0, 0, 0], "to": [0, 1, 0], "material": {}},
	])
	T.eq(Lint.lint(Fx.check(fan).spec).filter(func(w): return str(w).begins_with("Points:")), [], "beams sharing one end only (a fan) are not a stack")


static func test_the_laser_aims_as_a_unit() -> void:
	var p := Fx.player_from_file("res://addons/maneki_vfx/examples/energy/laser_3d.vfx.json")
	if p == null:
		return
	var hero := Vector3(-3, 0, 2)
	(p as Node3D).position = hero
	var muzzle := hero + Vector3(0.3, 1.2, 0)
	for step in 3:
		var target := Vector3(4.0 - step, 0, -2.0 + step)
		p.set_point("from", muzzle)
		p.set_point("to", target)
		p.seek(0.6)
		for id in ["beam_outer", "beam_glow", "beam_core"]:
			T.near(_end(p, id, "from"), muzzle, "%s starts at the muzzle" % id, 1e-4)
			T.near(_end(p, id, "to"), target, "%s ends on the moving target (step %d)" % [id, step], 1e-4)
		T.near(_origin(p, "muzzle_flare"), muzzle, "the muzzle flare sits on the muzzle", 1e-4)
		T.near(_origin(p, "impact_flare"), target + Vector3(0, 0.08, 0), "the impact flare rides the target", 1e-4)
		T.near(_origin(p, "contact_sparks"), target + Vector3(0, 0.05, 0), "the sparks splash where it lands", 1e-4)
		T.near(_origin(p, "burn_scorch"), target, "the scorch lands under it", 1e-4)


static func test_anchors_with_no_motion_point_to_points() -> void:
	var raw := Fx.spec("3d", [{"type": "beam", "from": "muzzle", "to": "target", "material": {}}], {"anchors": {"muzzle": "muzzle", "target": "target"}})
	var r := Fx.check(raw)
	T.no_errors(r, "anchors with no motion still validate")
	T.ok(r.warnings.any(func(w): return str(w).begins_with("anchors: the effect has no motion file") and str(w).contains("\"points\": {\"muzzle\": [x, y, z], \"target\": [x, y, z]}")), "and say to use points (%s)" % T.show(r.warnings))


static func test_a_freed_node_leaves_its_point_where_it_was() -> void:
	var p := Fx.player_from_dict(_spec([_beam("core")]))
	if p == null:
		return
	var target := Node3D.new()
	Fx.root().add_child(target)
	target.position = Vector3(3, 1, 0)
	p.bind_point("to", target)
	p.seek(0.4)
	T.near(_end(p, "core", "to"), Vector3(3, 1, 0), "bound, the end sits on the node")
	target.free()
	p.seek(0.5)
	T.near(_end(p, "core", "to"), Vector3(3, 1, 0), "freed, the end stays where the node last was instead of jumping back to the spec")
	p.bind_point("to", null)
	p.seek(0.5)
	T.near(_end(p, "core", "to"), Vector3(2, 0.5, 0), "and a null node still hands it back")


static func test_the_one_beam_call_warns_on_a_wrong_layer_or_end() -> void:
	var p := Fx.player_from_dict(_spec([_beam("core")]))
	if p == null:
		return
	var log = LogCatcher.start()
	p.set_point("coer", "to", Vector3(5, 5, 5))
	p.set_point("core", "tip", Vector3(5, 5, 5))
	log.stop()
	T.eq(p.points.keys(), [], "neither is stored")
	T.ok(Array(log.warnings).any(func(w): return w.contains("no beam layer \"coer\"") and w.contains("its beams: core")), "a wrong layer id names the beams: %s" % T.show(log.warnings))
	T.ok(Array(log.warnings).any(func(w): return w.contains("\"tip\"") and w.contains("\"from\" and \"to\"")), "a wrong end names the two ends")
	p.set_point("core", "to", Vector3(5, 5, 5))
	T.eq(p.points.keys(), ["core.to"], "the right call is stored")
