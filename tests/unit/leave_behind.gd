extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")

const PATH := {"curve": [[0, [-2, 0.6, 0]], [0.5, [0, 1.1, 0.4]], [1, [2, 0.6, 0]]], "ease": "in_out"}


static func _stream(extra: Dictionary = {}) -> Dictionary:
	var l := {"type": "burst", "id": "wake", "life": 0.6, "rate": 100, "position": PATH, "leave_behind": true, "speed": 0}
	l.merge(extra, true)
	return l


static func _behind_world(layer, born: float) -> Vector3:
	var img: Image = layer.material.get_shader_parameter("u_behind").get_image()
	var x := born * float(img.get_width() - 1)
	var i := mini(int(floor(x)), img.get_width() - 2)
	var c0 := img.get_pixel(i, 0)
	var c1 := img.get_pixel(i + 1, 0)
	var f := x - float(i)
	var at := Vector3(c0.r, c0.g, c0.b).lerp(Vector3(c1.r, c1.g, c1.b), f)
	var inv: Basis = layer.material.get_shader_parameter("u_behind_inv")
	var now: Vector3 = layer.material.get_shader_parameter("u_behind_now")
	return (layer.node as Node3D).transform * (inv * (at - now))


static func test_a_particle_stays_where_the_emitter_was_at_its_birth() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [_stream({"rotation": [0, 30, 0], "scale": 1.5})]))
	if p == null:
		return
	var layer = Fx.layer_by_id(p, "wake")
	T.ok(layer.material.shader.code.contains("vec3 behind = u_behind_inv *") and layer.material.shader.code.contains("pk += shift + behind;"), "its shader offsets each particle and each ribbon point to its birth place")
	for born in [0.1, 0.5]:
		var places := []
		for t in [0.35, 0.55]:
			p.seek(t)
			places.append(_behind_world(layer, born))
		T.near(places[0], places[1], "a particle born at %s of the window stays put while the emitter moves on" % str(born), 1e-3)
		p.seek(born * 0.6)
		var emitter_then := (layer.node as Node3D).position
		T.near(places[0], emitter_then, "and that place is where the emitter was at its birth", 2e-2)


static func test_without_it_nothing_changes() -> void:
	var plain := Fx.player_from_dict(Fx.spec("3d", [_stream({"leave_behind": false})]))
	if plain == null:
		return
	var code: String = Fx.layer_by_id(plain, "wake").material.shader.code
	T.eq(code, Burst.shader_code("3d", "add"), "a burst without leave_behind has the plain shader")


static func test_the_validator_says_when_it_does_nothing() -> void:
	var still := Fx.check(Fx.spec("3d", [_stream({"position": [0, 1, 0]})]))
	T.ok(still.warnings.any(func(w): return str(w).begins_with("layers[0].leave_behind: does nothing here: the layer's position is not a curve")), "a fixed position (%s)" % T.show(still.warnings))
	var looped := Fx.check(Fx.spec("3d", [_stream()], {"loop": true}))
	T.ok(looped.warnings.any(func(w): return str(w).begins_with("layers[0].leave_behind: does nothing in a looping or held effect")), "a loop (%s)" % T.show(looped.warnings))
	T.no_errors(Fx.check(Fx.spec("3d", [_stream()])), "a moving one-shot stream")
	T.eq(Fx.check(Fx.spec("3d", [_stream()])).warnings.filter(func(w): return str(w).contains("leave_behind")), [], "with no warning")
