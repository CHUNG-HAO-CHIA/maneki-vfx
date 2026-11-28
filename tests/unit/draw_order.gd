extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Layers := preload("../../addons/maneki_vfx/runtime/layers.gd")


static func _drawables() -> Array:
	return [
		{"type": "sprite", "id": "sprite", "material": {}},
		{"type": "mesh_shell", "id": "shell", "mesh": {"shape": "sphere"}, "material": {}},
		{"type": "beam", "id": "beam", "material": {}},
		{"type": "trail", "id": "trail", "path": {"type": "arc"}, "material": {}},
		{"type": "burst", "id": "burst"},
	]


static func _priorities(p: Node, ids: Array) -> Array:
	var out := []
	for id in ids:
		var m := Fx.layer_material(Fx.layer_by_id(p, id))
		out.append(m.render_priority if m != null else null)
	return out


static func test_drawable_layers_follow_the_list() -> void:
	var forward := _drawables()
	var backward := _drawables()
	backward.reverse()
	for layers in [forward, backward]:
		var p := Fx.player_from_dict(Fx.spec("3d", layers))
		if p == null:
			return
		var ids: Array = layers.map(func(l): return l["id"])
		var got: Array = _priorities(p, ids)
		T.eq(got, [0, 1, 2, 3, 4], "render priorities of %s, in list order" % ", ".join(ids))
		p.free()


static func test_band_after_sphere_draws_over_it() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [
		{"type": "mesh_shell", "id": "solid", "mesh": {"shape": "sphere", "radius": 1.0}, "material": {"blend": "mix"}},
		{"type": "mesh_shell", "id": "band", "mesh": {"shape": "sphere", "radius": 1.01}, "material": {}},
	]))
	if p == null:
		return
	var got: Array = _priorities(p, ["solid", "band"])
	T.ok(got[1] > got[0], "the band (listed second) has the higher priority: %s" % str(got))
	p.free()


static func test_distortion_dim_and_decal_stay_under() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [
		{"type": "sprite", "id": "s", "material": {}},
		{"type": "decal", "id": "mark2", "material": {}},
		{"type": "screen_flash", "id": "dim", "mode": "dim", "life": 0.2},
		{"type": "decal", "id": "mark3", "material": {}},
		{"type": "distortion", "id": "haze", "material": {}},
	]))
	if p == null:
		return
	var got: Array = _priorities(p, ["haze", "dim", "mark2", "mark3", "s"])
	for i in got.size() - 1:
		T.ok(got[i] < got[i + 1], "%s draws under %s: %s" % [["haze", "dim", "mark2", "mark3", "s"][i], ["haze", "dim", "mark2", "mark3", "s"][i + 1], str(got)])
	T.eq(got[4], 0, "the sprite keeps its own index")
	p.free()


static func test_index_is_the_spec_list() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [
		{"type": "sprite", "id": "a", "material": {}},
		{"type": "sprite", "id": "off", "enabled": false, "material": {}},
		{"type": "sprite", "id": "b", "material": {}},
	]))
	if p == null:
		return
	T.eq(_priorities(p, ["a", "b"]), [0, 2], "priorities skip the disabled layer's index")
	p.free()


static func test_priority_stays_in_godots_range() -> void:
	for type in ["sprite", "burst", "distortion", "decal"]:
		for i in [0, 31, 32, 127, 128, 500]:
			var pr := Layers.Base.draw_priority(type, "", i)
			T.ok(pr >= -128 and pr <= 127, "%s at index %d: priority %d is in -128..127" % [type, i, pr])
	T.ok(Layers.Base.draw_priority("decal", "", 500) < Layers.Base.draw_priority("sprite", "", 0), "a decal at index 500 still draws under the first sprite")
	T.ok(Layers.Base.draw_priority("screen_flash", "dim", 500) < Layers.Base.draw_priority("decal", "", 0), "a dim at index 500 draws under the first decal")
	T.ok(Layers.Base.draw_priority("distortion", "", 500) < Layers.Base.draw_priority("screen_flash", "dim", 0), "a distortion at index 500 draws under the first dim")
	T.eq(Layers.Base.draw_priority("screen_flash", "flash", 4), 4, "a flash is a canvas layer; its number is unused but plain")
