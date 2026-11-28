extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")
const BurstCheck := preload("../../addons/maneki_vfx/runtime/burst_check.gd")


static func _burst(extra: Dictionary = {}) -> Dictionary:
	var l := {"type": "burst"}
	l.merge(extra, true)
	return l


static func test_burst_fields_get_their_catalog_defaults() -> void:
	var defs: Dictionary = Spec.catalog()["layers"]["burst"]["fields"]
	var fields: Array = defs.keys()
	T.ok(fields.size() >= 40 and "orient" in fields and "ribbon_segments" in fields, "the catalog's burst fields (%d)" % fields.size())
	for space in ["3d", "2d"]:
		var layer := Fx.layer0(Fx.spec(space, [_burst()]))
		for k in fields:
			var def: Dictionary = defs[k]
			var what := "%s burst: %s" % [space, k]
			if def.has("space") and def["space"] != space:
				T.ok(not layer.has(k), what + " is %s-only and stays out" % def["space"])
			elif not def.has("default"):
				T.ok(not layer.has(k), what + " has no default and stays out")
			else:
				var want = def["default_2d"] if (space == "2d" and def.has("default_2d")) else def["default"]
				if T.ok(layer.has(k), what + ": its default %s is filled in" % T.show(want)):
					T.eq(layer[k], want, what + " default")


static func test_3d_only_fields_are_errors_in_2d() -> void:
	T.has_error(Fx.check(Fx.spec("2d", [_burst({"orbit_axis": [0, 0, 1]})])), "layers[0].orbit_axis", "only valid in a 3d effect")
	T.has_error(Fx.check(Fx.spec("2d", [_burst({"emit_shape": "volume", "volume_ahead": 2})])), "layers[0].volume_ahead", "only valid in a 3d effect")
	T.no_errors(Fx.check(Fx.spec("3d", [_burst({"orbit_axis": [0, 0, 1], "emit_shape": "volume", "emit_size": [2, 2, 2], "volume_ahead": 2})])), "3D takes orbit_axis and volume_ahead")


static func test_emit_shape_volume_is_accepted() -> void:
	var l3 := Fx.layer0(Fx.spec("3d", [_burst({"emit_shape": "volume", "emit_size": [4, 2, 4]})]))
	T.eq(l3.get("emit_shape"), "volume", "3D: emit_shape volume")
	var l3g := Fx.layer0(Fx.spec("3d", [_burst({"emit_shape": "volume", "emit_size": [4, 0, 4], "ground": 0})]))
	T.eq(l3g.get("emit_size"), [4, 0, 4], "3D with a ground: emit_size y may be 0")
	var l2 := Fx.layer0(Fx.spec("2d", [_burst({"emit_shape": "volume"})]))
	T.eq(l2.get("emit_shape"), "volume", "2D: emit_shape volume with emit_size left at 0 (the viewport)")


static func test_runtime_option_lists_match_the_catalog() -> void:
	var defs: Dictionary = Spec.catalog()["layers"]["burst"]["fields"]
	T.eq(Burst.EMIT_SHAPES, defs["emit_shape"]["options"], "burst.gd EMIT_SHAPES are the catalog's emit_shape options, in order")
	T.eq(Burst.ORIENTS, defs["orient"]["options"], "burst.gd ORIENTS are the catalog's orient options, in order")
	T.eq(Burst.ON_GROUND, defs["on_ground"]["options"], "burst.gd ON_GROUND are the catalog's on_ground options, in order")
	T.eq(Burst.SHAPES, defs["shape"]["options"], "burst.gd SHAPES are the catalog's shape options, in order")
	T.eq(defs["spawn_on"]["options"], ["land", "death"], "spawn_on: land or death (burst.gd tests for \"death\")")
	T.eq(BurstCheck.MAX_CHILD_INSTANCES, Burst.MAX_CHILD_INSTANCES, "the validator's child cap is the runtime's")


const PARENT := {"id": "p", "type": "burst", "ground": 0}


static func _error_cases() -> Array:
	var tex := {"shape": "texture", "texture": "tex"}
	return [
		["orient flat in 2D", "2d", [_burst({"orient": "flat"})], "layers[0].orient", "a 2D effect has no ground plane"],
		["tiles 0", "3d", [_burst(tex.merged({"tiles": [0, 2]}))], "layers[0].tiles", "whole numbers from 1 to 64"],
		["tiles not whole", "3d", [_burst(tex.merged({"tiles": [2.5, 2]}))], "layers[0].tiles", "whole numbers from 1 to 64"],
		["tiles over 64", "3d", [_burst(tex.merged({"tiles": [4, 65]}))], "layers[0].tiles", "whole numbers from 1 to 64"],
		["tiles without shape texture", "3d", [_burst({"tiles": [2, 2]})], "layers[0].tiles", "a flipbook plays a texture"],
		["frames without shape texture", "3d", [_burst({"frames": 4})], "layers[0].frames", "a flipbook plays a texture"],
		["fps without shape texture", "2d", [_burst({"fps": 8})], "layers[0].fps", "a flipbook plays a texture"],
		["random_frame without shape texture", "3d", [_burst({"random_frame": true, "shape": "spark"})], "layers[0].random_frame", "a flipbook plays a texture"],
		["mesh with ribbon", "3d", [_burst({"mesh": "disc", "ribbon": 0.2})], "layers[0].ribbon", "a ribbon is a strip"],
		["bounce with drag", "3d", [_burst({"ground": 0, "on_ground": "bounce", "drag": 0.5})], "layers[0].on_ground", "closed formula only without drag"],
		["3D volume, no ground, y 0", "3d", [_burst({"emit_shape": "volume", "emit_size": [2, 0, 2]})], "layers[0].emit_size", "above 0 on y"],
		["3D volume, no ground, all 0", "3d", [_burst({"emit_shape": "volume"})], "layers[0].emit_size", "above 0 on x and y and z"],
		["3D volume with a ground, x 0", "3d", [_burst({"emit_shape": "volume", "emit_size": [0, 0, 2], "ground": 0})], "layers[0].emit_size", "above 0 on x (it wraps"],
		["orbit_axis [0, 0, 0]", "3d", [_burst({"orbit_axis": [0, 0, 0]})], "layers[0].orbit_axis", "is no axis"],
		["parent missing", "3d", [PARENT, _burst({"parent": "q"})], "layers[1].parent", "\"q\" is no layer's id"],
		["parent misspelled", "3d", [{"id": "drops", "type": "burst", "ground": 0}, _burst({"parent": "drop"})], "layers[1].parent", "did you mean \"drops\""],
		["parent not a burst", "3d", [Fx.sprite({"id": "s"}), _burst({"parent": "s"})], "layers[1].parent", "\"s\" is not a burst"],
		["parent listed after", "3d", [_burst({"parent": "p"}), PARENT], "layers[0].parent", "comes after this layer: list the parent first"],
		["parent is a child", "3d", [PARENT, _burst({"id": "c", "parent": "p"}), _burst({"parent": "c"})], "layers[2].parent", "\"c\" is a child burst itself"],
		["child with rate", "3d", [PARENT, _burst({"parent": "p", "rate": 10})], "layers[1].rate", "has no rate of its own"],
		["child with prewarm", "3d", [PARENT, _burst({"parent": "p", "prewarm": true})], "layers[1].prewarm", "has no prewarm of its own"],
		["child with start", "3d", [PARENT, _burst({"parent": "p", "start": 0.1})], "layers[1].start", "starts and emits with its parent \"p\""],
		["child with life", "3d", [PARENT, _burst({"parent": "p", "life": 0.5})], "layers[1].life", "starts and emits with its parent \"p\""],
		["child with a volume", "3d", [PARENT, _burst({"parent": "p", "emit_shape": "volume", "emit_size": [1, 1, 1]})], "layers[1].emit_shape", "a camera volume cannot be its emitter"],
		["spawn_on land, parent without a ground", "3d", [{"id": "p", "type": "burst"}, _burst({"parent": "p"})], "layers[1].spawn_on", "needs the parent \"p\" to have a ground"],
		["child cap, continuous parent", "3d", [{"id": "p", "type": "burst", "rate": 400, "lifetime": [1, 1], "ground": 0}, _burst({"parent": "p", "count": 41})], "layers[1].count", "41 per parent particle makes 32800 particles (400 parent particles x 41 x 2 cycles a child outlives), above the limit of 16000"],
		["child cap, one-shot parent", "2d", [{"id": "p", "type": "burst", "count": 101, "ground": 0}, _burst({"parent": "p", "count": 160})], "layers[1].count", "makes 16160 particles (101 parent particles x 160), above the limit of 16000"],
	]


static func test_every_burst_error_fires_with_its_path() -> void:
	for c in _error_cases():
		var r := Fx.check(Fx.spec(c[1], c[2], {"assets": {"tex": Fx.texture_path()}}))
		T.has_error(r, c[3], c[4], c[0])


static func test_the_errors_put_right_validate() -> void:
	var tex := {"shape": "texture", "texture": "tex"}
	var good := [
		["orient flat in 3D", "3d", [_burst({"orient": "flat"})]],
		["a flipbook on a texture", "2d", [_burst(tex.merged({"tiles": [4, 64], "frames": 12, "fps": 8, "random_frame": true}))]],
		["a ribbon", "3d", [_burst({"ribbon": 0.2, "ribbon_segments": 32})]],
		["bounce without drag", "3d", [_burst({"ground": 0, "on_ground": "bounce"})]],
		["stick with drag", "3d", [_burst({"ground": 0, "on_ground": "stick", "drag": 3})]],
		["a 3D volume", "3d", [_burst({"emit_shape": "volume", "emit_size": [2, 1, 2]})]],
		["a child", "3d", [PARENT, _burst({"parent": "p", "inherit_velocity": 0.5})]],
		["a child on death of a parent without a ground", "3d", [{"id": "p", "type": "burst"}, _burst({"parent": "p", "spawn_on": "death"})]],
		["a child at the cap", "3d", [{"id": "p", "type": "burst", "count": 100, "ground": 0}, _burst({"parent": "p", "count": 160})]],
		["two children of one parent", "2d", [PARENT, _burst({"parent": "p"}), _burst({"parent": "p", "spawn_on": "death"})]],
	]
	for c in good:
		T.no_errors(Fx.check(Fx.spec(c[1], c[2], {"assets": {"tex": Fx.texture_path()}})), c[0])


static func _warning(result: Dictionary, path: String, phrase: String) -> String:
	for w in result.get("warnings", []):
		var s := str(w)
		if s.begins_with(path + ":") and s.to_lower().contains(phrase.to_lower()):
			return s
	return ""


static func _warning_cases() -> Array:
	var vol := {"emit_shape": "volume", "emit_size": [1, 1, 1]}
	return [
		["stretch with a ribbon", "3d", {"ribbon": 0.2, "stretch": 0.05}, {"ribbon": 0.2}, "stretch", "a ribbon already draws the particle's path"],
		["shade on a camera quad", "3d", {"shade": 0.5}, {"shade": 0.5, "orient": "tumble"}, "shade", "a camera-facing quad always faces you"],
		["shade on a camera quad (mesh quiets it)", "2d", {"shade": 0.5, "orient": "velocity"}, {"shade": 0.5, "mesh": "disc"}, "shade", "a camera-facing quad"],
		["on_ground without a ground", "3d", {"on_ground": "stick"}, {"on_ground": "stick", "ground": 0}, "on_ground", "does nothing without a ground"],
		["bounce without a ground", "2d", {"bounce": 0.5}, {"bounce": 0.5, "ground": 0, "on_ground": "bounce"}, "bounce", "does nothing without a ground"],
		["friction without a ground", "3d", {"friction": 0.5}, {"friction": 0.5, "ground": 0, "on_ground": "bounce"}, "friction", "does nothing without a ground"],
		["bounce without on_ground bounce", "3d", {"ground": 0, "bounce": 0.5}, {"ground": 0, "on_ground": "bounce", "bounce": 0.5}, "bounce", "only used with \"on_ground\": \"bounce\""],
		["friction without on_ground bounce", "2d", {"ground": 0, "on_ground": "stick", "friction": 0.5}, {"ground": 0, "on_ground": "bounce", "friction": 0.5}, "friction", "only used with \"on_ground\": \"bounce\""],
		["attract with a ground", "3d", {"ground": 0, "attract": 0.5}, {"attract": 0.5}, "attract", "carry it through the ground"],
		["follow_camera without a volume", "3d", {"follow_camera": false}, vol.merged({"follow_camera": false}), "follow_camera", "only used with \"emit_shape\": \"volume\""],
		["volume_ahead without a volume", "3d", {"volume_ahead": 2}, vol.merged({"volume_ahead": 2}), "volume_ahead", "only used with \"emit_shape\": \"volume\""],
		["volume_fade without a volume", "2d", {"volume_fade": 0.3}, {"emit_shape": "volume", "volume_fade": 0.3}, "volume_fade", "only used with \"emit_shape\": \"volume\""],
		["a rotated volume", "3d", vol.merged({"rotation": [0, 20, 0]}), vol.merged({"position": [0, 1, 0]}), "rotation", "a volume's box lies along the layer's axes"],
		["a rotated volume in 2D", "2d", {"emit_shape": "volume", "rotation": 15}, {"emit_shape": "volume"}, "rotation", "a volume's box lies along the layer's axes"],
		["attract_to with attract 0", "3d", {"attract_to": [0, 1, 0]}, {"attract_to": [0, 1, 0], "attract": 0.5}, "attract_to", "does nothing while attract is 0"],
		["attract_power with attract 0", "2d", {"attract_power": 3}, {"attract_power": 3, "attract": 1}, "attract_power", "does nothing while attract is 0"],
		["sway_rate with sway 0", "3d", {"sway_rate": [1, 2]}, {"sway_rate": [1, 2], "sway": 0.1}, "sway_rate", "does nothing while sway is 0"],
		["spawn_on without a parent", "3d", {"spawn_on": "death"}, {"parent": "p", "spawn_on": "death"}, "spawn_on", "only used with \"parent\""],
		["inherit_velocity without a parent", "2d", {"inherit_velocity": 0.5}, {"parent": "p", "inherit_velocity": 0.5}, "inherit_velocity", "only used with \"parent\""],
	]


static func test_every_burst_warning_is_given_when_it_should_be() -> void:
	for c in _warning_cases():
		var path := "layers[1].%s" % c[4]
		var warn := Fx.check(Fx.spec(c[1], [PARENT, _burst(c[2])]))
		T.no_errors(warn, "%s: valid" % c[0])
		T.ok(_warning(warn, path, c[5]) != "", "%s: expected a warning at \"%s\" containing \"%s\"; warnings were: %s" % [c[0], path, c[5], T.show(warn.warnings)])
		var quiet := Fx.check(Fx.spec(c[1], [PARENT, _burst(c[3])]))
		T.no_errors(quiet, "%s, put right: valid" % c[0])
		T.eq(_warning(quiet, path, c[5]), "", "%s, put right: no warning" % c[0])


static func test_a_child_takes_its_parents_timing() -> void:
	var cases := [
		["a parent with a rate", {"id": "p", "type": "burst", "start": 0.2, "life": 0.5, "rate": 10, "lifetime": [0.4, 0.9], "ground": 0}, 0.2, 0.5],
		["a one-shot parent", {"id": "p", "type": "burst", "start": 0.3, "count": 6, "lifetime": [0.4, 0.9], "ground": 0}, 0.3, 0.0],
	]
	for c in cases:
		var r := Fx.check(Fx.spec("3d", [c[1], _burst({"id": "c", "parent": "p", "lifetime": [0.2, 0.7]}), _burst({"id": "plain", "lifetime": [0.1, 0.2]})], {"duration": 1.0}))
		if not T.no_errors(r, c[0]):
			continue
		var child: Dictionary = r.spec.layers[1]
		T.eq(child["start"], c[2], "%s: the child's start is the parent's" % c[0])
		T.eq(child["life"], c[3], "%s: the child's life is the parent's" % c[0])
		T.eq(child["_parent_life"], 0.9, "%s: the child knows its parent's longest lifetime" % c[0])
		T.ok(not r.spec.layers[0].has("_parent_life") and not r.spec.layers[2].has("_parent_life"), "%s: only the child has _parent_life" % c[0])
		T.near(Spec.effect_end(r.spec), float(c[2]) + float(c[3]) + 0.9 + 0.7, "%s: effect_end = start + life + 0.9 + 0.7" % c[0], 1e-9)
