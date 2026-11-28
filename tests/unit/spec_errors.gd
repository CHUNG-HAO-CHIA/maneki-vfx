extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")


static func _mat(nodes: Array, extra: Dictionary = {}) -> Dictionary:
	var m := {"nodes": nodes}
	m.merge(extra, true)
	return Fx.spec("3d", [Fx.sprite({"material": m})])


static func test_unknown_field_with_did_you_mean() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "lifetme": [0.2, 0.4]}])), "layers[0].lifetme", "unknown field (did you mean \"lifetime\"?)")
	T.has_error(Fx.check({"space": "3d", "duraton": 1, "layers": [Fx.sprite()]}), "duraton", "did you mean \"duration\"")
	T.has_error(Fx.check(_mat([{"op": "noise", "scael": [2, 2]}])), "layers[0].material.nodes[0].scael", "did you mean \"scale\"")
	T.has_error(Fx.check(_mat([], {"emisson": 2})), "layers[0].material.emisson", "did you mean \"emission\"")


static func test_unknown_layer_type() -> void:
	var r := Fx.check(Fx.spec("3d", [{"type": "sprit", "material": {}}]))
	T.has_error(r, "layers[0].type", "unknown layer type \"sprit\" (did you mean \"sprite\"?)")


static func test_unknown_node_op() -> void:
	T.has_error(Fx.check(_mat([{"op": "noize"}])), "layers[0].material.nodes[0].op", "unknown node \"noize\" (did you mean \"noise\"?)")


static func test_bad_enum() -> void:
	T.has_error(Fx.check(_mat([], {"blend": "multiply"})), "layers[0].material.blend", "\"multiply\" is not an option")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "shape": "sparks"}])), "layers[0].shape", "did you mean \"spark\"")
	T.has_error(Fx.check({"space": "4d", "duration": 1, "layers": [Fx.sprite()]}), "space", "is not an option")


static func test_number_out_of_range() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "spread": 2}])), "layers[0].spread", "above the maximum 1")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "count": 0}])), "layers[0].count", "below the minimum 1")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()], {"glow": {"intensity": 9}})), "glow.intensity", "above the maximum 8")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curve": [[0, 1], [1, -1]]}})])), "layers[0].opacity", "below the minimum 0")
	T.has_error(Fx.check({"space": "3d", "duration": 0, "layers": [Fx.sprite()]}), "duration", "below the minimum")


static func test_number_field_given_a_curve() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "drag": {"curve": [[0, 1], [1, 2]]}}])), "layers[0].drag", "cannot be a curve")


static func test_curve_time_above_1() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curve": [[0, 1], [2, 0]]}})])), "layers[0].opacity.curve[1]", "not seconds")


static func test_curve_keys_out_of_order() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curve": [[0.5, 1], [0.2, 0]]}})])), "layers[0].opacity.curve[1]", "time order")


static func test_bad_curve_shapes() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curve": []}})])), "layers[0].opacity.curve", "at least one key")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curve": [[0.5]]}})])), "layers[0].opacity.curve[0]", "expected [t, v]")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curve": [[0, 1]], "eas": "in"}})])), "layers[0].opacity.eas", "a curve has only")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curv": [[0, 1]]}})])), "layers[0].opacity", "expected a number, or a curve")


static func test_bad_ease() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curve": [[0, 1], [1, 0]], "ease": "bounce"}})])), "layers[0].opacity.ease", "unknown ease \"bounce\"")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curve": [[0, 1, "outt"], [1, 0]]}})])), "layers[0].opacity.curve[0]", "did you mean \"out\"")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "trail", "path": {"type": "arc", "ease": "bounce"}, "material": {}}])), "layers[0].path.ease", "unknown ease")


static func test_tween_style_ease_names_suggest_the_right_ease() -> void:
	for pair in [["ease_out", "out"], ["ease_in", "in"], ["ease_in_out", "in_out"]]:
		var r := Fx.check(Fx.spec("3d", [Fx.sprite({"opacity": {"curve": [[0, 1], [1, 0]], "ease": pair[0]}})]))
		T.has_error(r, "layers[0].opacity.ease", "did you mean \"%s\"" % pair[1], "ease \"%s\"" % pair[0])


static func test_bad_color() -> void:
	T.has_error(Fx.check(_mat([], {"color": "#zzzzzz"})), "layers[0].material.color", "expected a color")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "screen_flash", "color": "blue"}])), "layers[0].color", "expected a color")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "screen_flash", "color": [1, 0]}])), "layers[0].color", "expected a color")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()], {"palette": {"core": "white"}})), "palette.core", "color literal")
	T.has_error(Fx.check(_mat([{"op": "noise", "id": "a"}, {"op": "gradient_map", "in": "a", "gradient": [[0, "#000"], [1.5, "#fff"]]}])), "layers[0].material.nodes[1].gradient[1]", "outside 0..1")
	T.has_error(Fx.check(_mat([], {"color": {"curve": [[0, "#fff"], [1, "nope"]]}})), "layers[0].material.color.curve[1]", "must be a color")


static func test_signed_hex_is_not_a_color() -> void:
	T.allow_engine_errors()
	T.has_error(Fx.check(_mat([], {"color": "#+fff"})), "layers[0].material.color", "expected a color")


static func test_unknown_palette_name() -> void:
	var r := Fx.check(_mat([], {"color": "$nope"}))
	T.has_error(r, "layers[0].material.color", "no color named \"$nope\"")
	T.ok(Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"color": "$glow"}})], {"palette": {"glow": "#ff0000"}})).ok, "a name the effect's palette adds is known")


static func test_unknown_asset() -> void:
	T.has_error(Fx.check(_mat([{"op": "texture", "texture": "missing"}])), "layers[0].material.nodes[0].texture", "no asset named \"missing\"")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "mesh_shell", "mesh": {"shape": "asset", "asset": "x"}, "material": {}}])), "layers[0].mesh.asset", "no asset named")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()], {"assets": {"tex": "no_such_file.png"}})), "assets.tex", "file not found")
	var tex_as_mesh := Fx.spec("3d", [{"type": "mesh_shell", "mesh": "tex", "material": {}}], {"assets": {"tex": Fx.texture_path()}})
	T.has_error(Fx.check(tex_as_mesh), "layers[0].mesh.asset", "not a mesh asset")


static func test_node_used_before_it_is_defined() -> void:
	T.has_error(Fx.check(_mat([{"op": "erode", "in": "later"}, {"op": "noise", "id": "later"}])), "layers[0].material.nodes[0].in", "node \"later\" is defined below this one; a node reads only nodes above it, so move \"later\" up")
	T.has_error(Fx.check(_mat([{"op": "noise", "uv": "warp"}, {"op": "polar", "id": "warp"}])), "layers[0].material.nodes[0].uv", "node \"warp\" is defined below this one")
	T.has_error(Fx.check(_mat([{"op": "noise", "id": "a"}], {"color": "ghost"})), "layers[0].material.color", "\"ghost\" is not a node above this one")
	T.has_error(Fx.check(_mat([{"op": "noise", "id": "a"}], {"color": "ghost"})), "layers[0].material.color", "A color is written \"#rrggbb\"")


static func test_node_reading_itself_is_not_told_to_move() -> void:
	var r := Fx.check(_mat([{"op": "erode", "id": "self", "in": "self"}]))
	T.has_error(r, "layers[0].material.nodes[0].in", "\"self\"")
	for e in r.errors:
		T.ok(not (str(e).contains("below") or str(e).contains("move")), "a node reading itself is told: %s" % e)


static func test_nodes_do_not_leak_between_materials() -> void:
	var raw := Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"op": "noise", "id": "a"}]}}), Fx.sprite({"material": {"nodes": [{"op": "erode", "in": "a"}]}})])
	T.has_error(Fx.check(raw), "layers[1].material.nodes[0].in", "is not a node above this one")


static func test_duplicate_node_id() -> void:
	T.has_error(Fx.check(_mat([{"op": "noise", "id": "a"}, {"op": "noise", "id": "a"}])), "layers[0].material.nodes[1].id", "already taken")
	T.has_error(Fx.check(_mat([{"op": "noise", "id": "uv"}])), "layers[0].material.nodes[0].id", "already taken")
	T.has_error(Fx.check(_mat([{"op": "noise", "id": "Bad-Id"}])), "layers[0].material.nodes[0].id", "lowercase letters")


static func test_uv_input_that_is_not_a_uv_node() -> void:
	T.has_error(Fx.check(_mat([{"op": "noise", "id": "a"}, {"op": "noise", "uv": "a"}])), "layers[0].material.nodes[1].uv", "outputs a number, not UVs")
	T.has_error(Fx.check(_mat([{"op": "noise", "id": "a"}, {"op": "gradient_map", "id": "g", "in": "a", "gradient": [[0, "$dark"], [1, "$core"]]}, {"op": "voronoi", "uv": "g"}])), "layers[0].material.nodes[2].uv", "outputs color, not UVs")
	T.has_error(Fx.check(_mat([{"op": "noise", "uv": "nowhere"}])), "layers[0].material.nodes[0].uv", "expected \"uv\" or the id of a node")


static func test_position_dimensions() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"position": [1, 2]})])), "layers[0].position", "[x, y, z] in meters")
	T.has_error(Fx.check(Fx.spec("2d", [Fx.sprite({"position": [1, 2, 3]})])), "layers[0].position", "[x, y] in pixels")
	T.has_error(Fx.check(Fx.spec("2d", [Fx.sprite({"rotation": [0, 0, 45]})])), "layers[0].rotation", "one number")
	T.has_error(Fx.check(Fx.spec("2d", [{"type": "trail", "path": {"type": "points", "points": [[0, [0, 0, 0]], [1, [1, 1, 1]]]}, "material": {}}])), "layers[0].path.points[0]", "expected [t, [x, y]]")


static func test_3d_only_mesh_in_2d() -> void:
	T.has_error(Fx.check(Fx.spec("2d", [{"type": "mesh_shell", "mesh": "sphere", "material": {}}])), "layers[0].mesh", "needs a 3d effect")
	T.has_error(Fx.check(Fx.spec("2d", [{"type": "mesh_shell", "mesh": "cone", "material": {}}])), "layers[0].mesh", "needs a 3d effect")


static func test_3d_only_field_in_2d() -> void:
	T.has_error(Fx.check(Fx.spec("2d", [Fx.sprite({"billboard": false})])), "layers[0].billboard", "only valid in a 3d effect")
	T.has_error(Fx.check(Fx.spec("2d", [Fx.sprite({"material": {"depth_test": false}})])), "layers[0].material.depth_test", "only valid in a 3d effect")
	T.has_error(Fx.check(Fx.spec("2d", [{"type": "mesh_shell", "mesh": {"shape": "arc", "bow": 0.2}, "material": {}}])), "layers[0].mesh.bow", "only valid in a 3d effect")


static func test_layer_start_after_duration() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"start": 2.0})])), "layers[0].start", "at or after the effect's end")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"start": 1.0})])), "layers[0].start", "at or after the effect's end")


static func test_layer_past_the_end_warns() -> void:
	var r := Fx.check(Fx.spec("3d", [Fx.sprite({"start": 0.5, "life": 1.0})]))
	T.ok(r.ok, "a layer running past the end is allowed")
	T.ok(r.warnings.size() == 1 and str(r.warnings[0]).begins_with("layers[0]:") and str(r.warnings[0]).contains("cut there"), "and warned about: %s" % T.show(r.warnings))


static func test_burst_with_rate_but_no_life() -> void:
	var r := Fx.check(Fx.spec("3d", [{"type": "burst", "rate": 20, "start": 0.25}], {"duration": 1.0}))
	if T.no_errors(r, "a burst with a rate and no life"):
		T.eq(r.spec.layers[0]["life"], 0.75, "its life runs from start to the effect's end")
	T.eq(Fx.layer0(Fx.spec("3d", [{"type": "burst", "start": 0.25}])).get("life"), 0.0, "a one-shot burst's life stays 0 (all at once)")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "rate": 20, "life": 0}])), "layers[0].life", "a burst with a rate needs a life")


static func test_other_layer_rules() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"life": 0})])), "layers[0].life", "must be above 0")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "shape": "texture"}])), "layers[0].texture", "required when shape is \"texture\"")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite({"id": "a"}), Fx.sprite({"id": "a"})])), "layers[1].id", "used by another layer")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "lifetime": [0.6, 0.3]}])), "layers[0].lifetime", "min 0.6 is above max 0.3: write [min, max]")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "mesh_shell", "material": {}}])), "layers[0].mesh", "required")


static func test_event_after_the_end() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()], {"events": [{"type": "cue", "at": 2.0, "name": "x"}]})), "events[0].at", "after the effect's end")
	T.ok(Fx.check(Fx.spec("3d", [Fx.sprite()], {"events": [{"type": "cue", "at": 1.0, "name": "x"}]})).ok, "an event exactly at the end is allowed")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()], {"events": [{"type": "explode", "at": 0.1}]})), "events[0].type", "unknown event")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()], {"events": [{"type": "cue", "at": 0.1}]})), "events[0].name", "required")


static func test_required_top_level_fields() -> void:
	T.has_error(Fx.check({"duration": 1, "layers": [Fx.sprite()]}), "space", "required")
	T.has_error(Fx.check({"space": "3d", "layers": [Fx.sprite()]}), "duration", "required")
	T.has_error(Fx.check({"space": "3d", "duration": 1}), "layers", "required")
	T.has_error(Fx.check({"space": "3d", "duration": 1, "layers": []}), "layers", "at least one layer")


static func test_invalid_json() -> void:
	var path := Fx.temp_file("broken.vfx.json", "{\n  \"space\": \"3d\",\n  \"duration\": 1,,\n}")
	var r := Spec.load_file(path)
	T.ok(not r.ok, "broken JSON is not ok")
	T.ok(r.errors.size() == 1 and str(r.errors[0]).begins_with(path) and str(r.errors[0]).contains("not valid JSON (line 3"), "the error names the file and the line (the bad \",,\" is on line 3, counting from 1): %s" % T.show(r.errors))
	var arr := Fx.temp_file("array.vfx.json", "[1, 2]")
	T.has_error(Spec.load_file(arr), arr, "the top level must be an object")


static func test_missing_file() -> void:
	T.has_error(Spec.load_file("res://tests/fixtures/no_such.vfx.json"), "res://tests/fixtures/no_such.vfx.json", "file not found")


static func test_wrong_format_string() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()], {"format": "maneki-vfx/9"})), "format", "a newer format than this addon reads (maneki-vfx/0")


static func test_error_index_after_a_skipped_layer() -> void:
	var r := Fx.check(Fx.spec("3d", [{"type": "nope"}, Fx.sprite({"start": 5.0})]))
	T.has_error(r, "layers[1].start", "at or after the effect's end", "the second layer's start error")
	var e := Fx.check(Fx.spec("3d", [Fx.sprite()], {"events": [{"type": "nope", "at": 0}, {"type": "cue", "at": 5.0, "name": "x"}]}))
	T.has_error(e, "events[1].at", "after the effect's end", "the second event's time error")


static func test_custom_node_arg_defaults_are_checked() -> void:
	var inc := Fx.temp_file("glowy.gdshaderinc", "float my_glow(vec2 uv, float k) { return k; }\n")
	var manifest := Fx.temp_file("custom_nodes_manifest.json", JSON.stringify({"nodes": {"my_glow": {"include": inc.get_file(), "fn": "my_glow", "args": [{"name": "uv", "type": "uv"}, {"name": "k", "type": "value", "default": {"curve": 3}}]}}}))
	var r := Fx.check(_mat([{"op": "my_glow"}]), {"manifest": manifest})
	T.ok(not r.ok, "a project node whose arg default is {\"curve\": 3} should not validate (errors: %s)" % T.show(r.errors))
