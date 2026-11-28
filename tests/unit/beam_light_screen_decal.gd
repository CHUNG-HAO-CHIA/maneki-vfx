extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Rand := preload("../../addons/maneki_vfx/runtime/rand.gd")

const FIXTURES := ["res://tests/fixtures/layers/beam_light_screen_decal_3d.vfx.json", "res://tests/fixtures/layers/beam_light_screen_decal_2d.vfx.json"]


static func _state(p: Node) -> Dictionary:
	var s := Fx.snapshot(p)
	for layer in p.core.layers:
		var n = layer.node
		if n is OmniLight3D and n.visible:
			s[layer.def["id"]]["light"] = [n.light_energy, n.light_color, n.omni_range]
		elif n is PointLight2D and n.visible:
			s[layer.def["id"]]["light"] = [n.energy, n.color, n.texture_scale]
	return s


static func test_fixtures_seek_purely() -> void:
	for path in FIXTURES:
		var p := Fx.player_from_file(path)
		var fresh := Fx.player_from_file(path)
		if p == null or fresh == null:
			continue
		T.eq(p.core.layers.size(), p.spec()["layers"].size(), "%s: every layer is built" % path.get_file())
		var total: float = p.duration()
		for t in [0.0, 0.07, 0.0667, 0.2, 0.33, 0.5, 0.71, total]:
			p.seek(t)
			var a := _state(p)
			p.seek(t)
			T.eq(_state(p), a, "%s: seek(%s) twice" % [path.get_file(), str(t)])
			for other in [0.9, 0.01, total]:
				p.seek(other)
				p.seek(t)
				T.eq(_state(p), a, "%s: seek(%s) then seek(%s)" % [path.get_file(), str(other), str(t)])
			fresh.seek(t)
			T.eq(_state(fresh).keys(), a.keys(), "%s: a fresh player at %s has the same layers" % [path.get_file(), str(t)])
			T.eq(Fx.snapshot(fresh, false), Fx.snapshot(p, false), "%s: a fresh player at %s matches one that was scrubbed" % [path.get_file(), str(t)])
		p.free()
		fresh.free()


static func _beam(extra: Dictionary, space: String = "3d") -> Node:
	var l := {"type": "beam", "id": "b", "material": {}}
	l.merge(extra, true)
	return Fx.player_from_dict(Fx.spec(space, [l]))


static func test_straight_and_sag_beams() -> void:
	var p := _beam({"from": [0, 0, 0], "to": [2, 0, 0], "segments": 4, "width": 0.2})
	if p == null:
		return
	var beam = Fx.layer_by_id(p, "b")
	var lines: Array = beam.shape_at(0.5, 0.0)
	T.eq(lines.size(), 1, "a straight beam is one line")
	T.near(lines[0]["pts"], [Vector3(0, 0, 0), Vector3(0.5, 0, 0), Vector3(1, 0, 0), Vector3(1.5, 0, 0), Vector3(2, 0, 0)], "straight: points evenly from from to to", 1e-6)
	p.seek(0.5)
	var arrays: Array = beam.mesh.surface_get_arrays(0)
	T.eq(arrays[Mesh.ARRAY_VERTEX].size(), 10, "two vertices per point")
	T.near(arrays[Mesh.ARRAY_TEX_UV][0], Vector2(0, 0), "u starts at 0 at from", 1e-6)
	T.near(arrays[Mesh.ARRAY_TEX_UV][9], Vector2(1, 1), "u ends at 1 at to, v runs across", 1e-6)
	T.near((arrays[Mesh.ARRAY_VERTEX][0] as Vector3).distance_to(arrays[Mesh.ARRAY_VERTEX][1]), 0.2, "the ribbon is width wide", 1e-5)
	p.free()
	var s := _beam({"shape": "sag", "from": [0, 0, 0], "to": [2, 0, 0], "segments": 4, "sag": 0.5})
	var mid: Vector3 = Fx.layer_by_id(s, "b").shape_at(0.5, 0.0)[0]["pts"][2]
	T.near(mid, Vector3(1, -0.5, 0), "sag: the middle droops by sag, down in world space", 1e-6)
	s.free()
	var s2 := _beam({"shape": "sag", "from": [0, 0], "to": [200, 0], "segments": 2, "sag": 30}, "2d")
	T.near(Fx.layer_by_id(s2, "b").shape_at(0.5, 0.0)[0]["pts"][1], Vector3(100, 30, 0), "2D sag droops down the screen (+y)", 1e-6)
	s2.free()


static func test_jagged_beam_reseeds_on_strikes() -> void:
	var p := _beam({"shape": "jagged", "from": [0, 0, 0], "to": [0, 4, 0], "detail": 4, "strike_rate": 10, "seed": 3})
	if p == null:
		return
	var beam = Fx.layer_by_id(p, "b")
	var a: Array = beam.shape_at(0.5, 0.01)[0]["pts"]
	T.eq(a.size(), 17, "2^detail segments: 17 points at detail 4")
	T.near(a[0], Vector3(0, 0, 0), "the ends stay put (from)", 1e-9)
	T.near(a[16], Vector3(0, 4, 0), "the ends stay put (to)", 1e-9)
	T.ok(a.any(func(v): return Vector2(v.x, v.z).length() > 0.05), "the middle points are pushed sideways")
	T.eq(beam.shape_at(0.5, 0.09)[0]["pts"], a, "one shape through a strike (0.01 and 0.09 s at 10 a second)")
	T.ok(T.differ(beam.shape_at(0.5, 0.11)[0]["pts"], a) != "", "a new shape on the next strike")
	T.eq(beam.shape_at(0.5, 0.01)[0]["pts"], a, "the same strike gives the same shape again")
	p.free()
	var still := _beam({"shape": "jagged", "from": [0, 0, 0], "to": [0, 4, 0], "strike_rate": 0})
	var sb = Fx.layer_by_id(still, "b")
	T.eq(sb.shape_at(0.5, 0.9)[0]["pts"], sb.shape_at(0.5, 0.0)[0]["pts"], "strike_rate 0 keeps one shape")
	still.free()
	var other := _beam({"shape": "jagged", "from": [0, 0, 0], "to": [0, 4, 0], "detail": 4, "strike_rate": 10, "seed": 4})
	T.ok(T.differ(Fx.layer_by_id(other, "b").shape_at(0.5, 0.01)[0]["pts"], a) != "", "another seed, another shape")
	other.free()
	var forked := _beam({"shape": "jagged", "from": [0, 0, 0], "to": [0, 4, 0], "branches": 3, "branch_length": 0.3})
	var lines: Array = Fx.layer_by_id(forked, "b").shape_at(0.5, 0.0)
	T.eq(lines.size(), 4, "three forks and the beam")
	for i in range(1, 4):
		T.ok(lines[0]["pts"].has(lines[i]["pts"][0]), "fork %d starts on a point of the beam" % i)
		T.ok(lines[i]["taper"] and float(lines[i]["scale"]) == 0.5, "fork %d is thinner and tapers" % i)
		T.ok(float(lines[i]["u0"]) > 0.0 and float(lines[i]["u0"]) < 1.0, "fork %d takes its u from where it leaves" % i)
	forked.free()
	var flat := _beam({"shape": "jagged", "from": [0, 0], "to": [300, 0], "branches": 2}, "2d")
	for line in Fx.layer_by_id(flat, "b").shape_at(0.5, 0.0):
		T.ok(line["pts"].all(func(v): return v.z == 0.0), "2D: every point stays in the screen plane")
	flat.free()


static func test_rand_is_stable() -> void:
	T.eq(Rand.rand01(1, 2, 3), Rand.rand01(1, 2, 3), "a pure function of its inputs")
	T.ok(Rand.rand01(1, 2, 3) != Rand.rand01(1, 2, 4), "a different input, a different number")
	var lo := 1.0
	var hi := 0.0
	for i in 2000:
		var r := Rand.rand01(7, -3, i)
		lo = minf(lo, r)
		hi = maxf(hi, r)
	T.ok(lo >= 0.0 and hi < 1.0 and lo < 0.01 and hi > 0.99, "spread over [0, 1): %s..%s" % [lo, hi])
	T.near(Rand.noise1(3.0, 5, 0), Rand.rand01(5, 3, 0), "noise1 is the hashed level at a whole number", 1e-9)


static func test_set_point_moves_a_beam_end() -> void:
	var p := _beam({"from": [0, 0, 0], "to": [0, 2, 0], "segments": 2})
	if p == null:
		return
	p.position = Vector3(10, 0, 0)
	var beam = Fx.layer_by_id(p, "b")
	p.seek(0.3)
	p.set_point("b", "to", Vector3(13, 1, 0))
	T.near(beam.end_point("to", 0.3), Vector3(3, 1, 0), "a world position, in the layer's space", 1e-5)
	var verts: PackedVector3Array = beam.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	T.near((verts[4] + verts[5]) * 0.5, Vector3(3, 1, 0), "set_point redraws the beam at once, even when stopped", 1e-5)
	p.seek(0.6)
	T.near(beam.end_point("to", 0.6), Vector3(3, 1, 0), "the point stays through seeks", 1e-5)
	T.near(beam.end_point("from", 0.6), Vector3.ZERO, "the other end keeps the spec's", 1e-6)
	p.set_point("b", "to", null)
	T.near(beam.end_point("to", 0.6), Vector3(0, 2, 0), "null hands the end back to the spec", 1e-6)
	p.free()
	var p2 := _beam({"from": [0, 0], "to": [100, 0]}, "2d")
	p2.position = Vector2(50, 50)
	p2.set_point("b", "from", Vector2(60, 70))
	T.near(Fx.layer_by_id(p2, "b").end_point("from", 0.0), Vector3(10, 20, 0), "2D: a Vector2 in world space", 1e-5)
	p2.free()


static func test_light_layer() -> void:
	var raw := Fx.spec("3d", [{"type": "light", "id": "l", "energy": {"curve": [[0, 4], [1, 0]]}, "range": 3, "color": [2, 1, 0.5], "opacity": 0.5}])
	var p := Fx.player_from_dict(raw)
	if p == null:
		return
	var l: OmniLight3D = Fx.layer_by_id(p, "l").node
	T.ok(l is OmniLight3D, "3D: an OmniLight3D")
	p.seek(0.25)
	T.near(l.light_energy, 3.0, "energy follows its curve, times opacity, times the color above 1", 1e-5)
	T.near(l.light_color, Color(1, 0.5, 0.25).linear_to_srgb(), "the color, at most 1, as sRGB", 1e-5)
	T.near(l.omni_range, 3.0, "range", 1e-6)
	p.free()
	var fl := Fx.player_from_dict(Fx.spec("3d", [{"type": "light", "id": "l", "energy": 2, "flicker": 0.5, "seed": 2}]))
	var layer = Fx.layer_by_id(fl, "l")
	var seen := {}
	for i in 60:
		var t := float(i) / 60.0
		fl.seek(t)
		var e: float = layer.node.light_energy
		T.ok(e >= 1.0 - 1e-6 and e <= 2.0 + 1e-6, "flicker keeps energy within 2 x (1 - 0.5)..2 (%s at %s)" % [e, t])
		seen[snappedf(e, 0.001)] = true
		fl.seek(0.9)
		fl.seek(t)
		T.near(layer.node.light_energy, e, "flicker at %s is the same after a seek elsewhere" % t, 1e-9)
	T.ok(seen.size() > 20, "flicker changes over time (%d levels)" % seen.size())
	T.ok(absf(layer.flicker_at(0.37) - Fx.layer_by_id(Fx.player_from_dict(Fx.spec("3d", [{"type": "light", "id": "l", "flicker": 0.5, "seed": 9}])), "l").flicker_at(0.37)) > 1e-4, "another seed flickers out of step")
	fl.free()
	var p2 := Fx.player_from_dict(Fx.spec("2d", [{"type": "light", "id": "l"}]))
	var l2: PointLight2D = Fx.layer_by_id(p2, "l").node
	p2.seek(0.5)
	T.ok(l2 is PointLight2D and l2.texture != null, "2D: a PointLight2D with a falloff texture")
	T.near(l2.texture_scale, 300.0 / 128.0, "2D: range in pixels (default 300) sets the texture's scale", 1e-6)
	T.eq(l2.range_z_min, RenderingServer.CANVAS_ITEM_Z_MIN, "2D: lights every z index")
	p2.free()
	T.has_error(Fx.check(Fx.spec("2d", [{"type": "light", "attenuation": 2}])), "layers[0].attenuation", "only valid in a 3d effect")
	var short := Fx.player_from_dict(Fx.spec("3d", [{"type": "light", "id": "l", "start": 0.2, "life": 0.3}]))
	short.seek(0.1)
	T.ok(not Fx.layer_by_id(short, "l").node.visible, "off before its start")
	short.seek(0.3)
	T.ok(Fx.layer_by_id(short, "l").node.visible, "on inside its life")
	short.free()


static func test_screen_layer() -> void:
	for space in ["3d", "2d"]:
		var p := Fx.player_from_dict(Fx.spec(space, [{"type": "screen", "id": "s", "origin": "effect", "square": true, "material": {"nodes": [{"op": "polar", "id": "p"}, {"op": "noise", "id": "n", "uv": "p"}], "alpha": "n"}}]))
		if p == null:
			continue
		var layer = Fx.layer_by_id(p, "s")
		T.ok(layer.node is CanvasLayer and layer.node.layer == 99, "%s: a canvas layer just under the screen flashes" % space)
		var code: String = layer.binding.material.shader.code
		T.ok(code.contains("shader_type canvas_item;"), "%s: a 2D material in either space" % space)
		T.ok(code.contains("vec2 uv = (UV - u_screen_origin) * vec2(u_screen_aspect, 1.0) + 0.5;"), "%s: screen UVs moved to the origin and stretched by the aspect" % space)
		p.seek(0.5)
		var size: Vector2 = p.core.viewport_size()
		T.near(layer.binding.material.get_shader_parameter("u_screen_aspect"), size.x / size.y, "%s: square stretches u by the aspect" % space, 1e-5)
		T.near(layer.binding.material.get_shader_parameter("u_screen_origin"), p.core.screen_center(), "%s: origin effect follows the effect on screen" % space, 1e-5)
		p.free()
	var r := Fx.check(Fx.spec("3d", [{"type": "screen", "material": {"nodes": [{"op": "depth_fade"}]}}]))
	T.has_error(r, "layers[0].material.nodes[0].op", "\"depth_fade\" works only in a 3d material (a screen layer's material is drawn in 2D)")


static func test_decal_layer() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [{"type": "decal", "id": "d", "size": [3, 1, 2], "scale": 2, "fade": 0.4, "material": {"nodes": [{"op": "shape", "id": "c"}]}}]))
	if p == null:
		return
	var layer = Fx.layer_by_id(p, "d")
	p.seek(0.5)
	T.near(layer.node.scale, Vector3(6, 2, 4), "the box is size x scale", 1e-6)
	var code: String = layer.binding.material.shader.code
	for part in ["cull_front", "depth_test_disabled", "hint_depth_texture", "mvfx_decal_mask(mvfx_local", "vec2 uv = mvfx_local.xz + 0.5;", "* mvfx_decal;"]:
		T.ok(code.contains(part), "the decal's shader has %s" % part)
	T.near(layer.binding.material.get_shader_parameter("u_decal_fade"), 0.4, "fade reaches the shader", 1e-6)
	p.free()
	T.has_error(Fx.check(Fx.spec("2d", [{"type": "decal", "material": {}}])), "layers[0].type", "a decal layer needs a 3d effect")


static func test_errors_name_the_field() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "beam", "shape": "zigzag", "material": {}}])), "layers[0].shape", "is not an option")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "beam", "to": 2, "material": {}}])), "layers[0].to", "write every axis")
	T.has_error(Fx.check(Fx.spec("2d", [{"type": "beam", "to": [1, 2, 3], "material": {}}])), "layers[0].to", "[x, y] in pixels")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "beam", "detail": 9, "material": {}}])), "layers[0].detail", "above the maximum 8")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "beam"}])), "layers[0].material", "required")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "light", "flicker": 2}])), "layers[0].flicker", "above the maximum 1")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "light", "energy": "bright"}])), "layers[0].energy", "expected a number")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "screen", "origin": "center", "material": {}}])), "layers[0].origin", "is not an option")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "decal", "size": [1, 2], "material": {}}])), "layers[0].size", "expected a number or [x, y, z]")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "decal", "normal_fade": -1, "material": {}}])), "layers[0].normal_fade", "below the minimum 0")


static func test_defaults() -> void:
	var b := Fx.layer0(Fx.spec("2d", [{"type": "beam", "material": {}}]))
	T.eq([b.get("to"), b.get("width"), b.get("sag"), b.get("shape")], [[200, 0], 14, 40, "straight"], "2D beam defaults are pixels")
	var b3 := Fx.layer0(Fx.spec("3d", [{"type": "beam", "material": {}}]))
	T.eq([b3.get("from"), b3.get("to"), b3.get("width")], [0, [0, 2, 0], 0.15], "3D beam defaults are meters")
	var l := Fx.layer0(Fx.spec("3d", [{"type": "light"}]))
	T.eq([l.get("color"), l.get("energy"), l.get("range"), l.get("flicker"), l.get("attenuation")], ["$primary", 2, 4, 0, 1], "light defaults")
	T.ok(not Fx.layer0(Fx.spec("2d", [{"type": "light"}])).has("attenuation"), "a 2D light has no attenuation")
	T.eq(Fx.layer0(Fx.spec("3d", [{"type": "decal", "material": {}}])).get("size"), [2, 1, 2], "decal size default")
	T.eq(Fx.layer0(Fx.spec("2d", [{"type": "screen", "material": {}}])).get("origin"), "screen", "screen origin default")
