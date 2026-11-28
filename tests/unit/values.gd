extends RefCounted

const T := preload("../lib/t.gd")
const Values := preload("../../addons/maneki_vfx/runtime/values.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")

const BACK_C := 1.70158


static func _srgb_to_linear(c: float) -> float:
	return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)


static func test_eases_at_0_half_1() -> void:
	var want := {
		"linear": [0.0, 0.5, 1.0],
		"in": [0.0, 0.25, 1.0],
		"out": [0.0, 0.75, 1.0],
		"in_out": [0.0, 0.5, 1.0],
		"expo_in": [0.0, pow(2.0, -5.0), 1.0],
		"expo_out": [0.0, 1.0 - pow(2.0, -5.0), 1.0],
		"back_out": [0.0, 1.0 + (BACK_C + 1.0) * -0.125 + BACK_C * 0.25, 1.0],
	}
	for e in want:
		var w: Array = want[e]
		T.near(Values.ease_fn(e, 0.0), w[0], "%s at 0" % e, 1e-9)
		T.near(Values.ease_fn(e, 0.5), w[1], "%s at 0.5" % e, 1e-9)
		T.near(Values.ease_fn(e, 1.0), w[2], "%s at 1" % e, 1e-9)
	T.eq(Values.ease_fn("hold", 0.0), 0.0, "hold at 0")
	T.eq(Values.ease_fn("hold", 0.5), 0.0, "hold at 0.5")
	T.ok(Values.ease_fn("back_out", 0.5) > 1.0, "back_out overshoots past 1 in the middle")
	T.eq(Values.ease_fn("no_such_ease", 0.3), 0.3, "an unknown ease name reads as linear")


static func test_every_ease_reaches_1_at_1() -> void:
	for e in Values.EASES:
		T.near(Values.ease_fn(e, 1.0), 1.0, "ease \"%s\" at x = 1 (a trail path with this ease must reach its end)" % e, 1e-9)


static func test_eases_match_the_catalog() -> void:
	T.eq(Values.EASES, Spec.catalog()["eases"], "Values.EASES and catalog.eases")


static func test_curve_before_between_after_keys() -> void:
	var c := {"curve": [[0.2, 1.0], [0.6, 3.0]]}
	T.eq(Values.eval(c, 0.0), 1.0, "before the first key")
	T.eq(Values.eval(c, 0.2), 1.0, "at the first key")
	T.near(Values.eval(c, 0.4), 2.0, "halfway between keys", 1e-9)
	T.eq(Values.eval(c, 0.6), 3.0, "at the last key")
	T.eq(Values.eval(c, 1.0), 3.0, "after the last key")
	T.near(Values.f(c, 0.3), 1.5, "Values.f between keys", 1e-9)


static func test_curve_ease_and_per_key_ease() -> void:
	T.near(Values.eval({"curve": [[0, 1.0], [1, 3.0]], "ease": "in"}, 0.5), 1.5, "curve ease in at 0.5", 1e-9)
	T.near(Values.eval({"curve": [[0, 0.0, "out"], [1, 1.0]], "ease": "in"}, 0.5), 0.75, "a key's own ease beats the curve's", 1e-9)
	var mixed := {"curve": [[0, 0.0, "out"], [0.5, 1.0], [1, 2.0]], "ease": "in"}
	T.near(Values.eval(mixed, 0.25), 0.75, "first segment uses its key's ease (out)", 1e-9)
	T.near(Values.eval(mixed, 0.75), 1.25, "second segment falls back to the curve's ease (in)", 1e-9)


static func test_curve_hold() -> void:
	var c := {"curve": [[0, 0.0, "hold"], [0.5, 1.0], [1, 2.0]]}
	T.eq(Values.eval(c, 0.25), 0.0, "hold keeps the key's value")
	T.eq(Values.eval(c, 0.4999), 0.0, "hold keeps the value until the next key")
	T.eq(Values.eval(c, 0.5), 1.0, "at the next key the value jumps")
	T.near(Values.eval(c, 0.75), 1.5, "after the held segment the next one is linear", 1e-9)
	var step := {"curve": [[0, 0.0], [0.5, 0.0], [0.5, 5.0], [1, 5.0]]}
	T.eq(Values.eval(step, 0.4999), 0.0, "two keys at one time: before it")
	T.eq(Values.eval(step, 0.5), 5.0, "two keys at one time: the later key wins at that time")


static func test_vector_curves() -> void:
	var c := {"curve": [[0, [0.0, 0.0, 0.0]], [1, [2.0, 4.0, 6.0]]]}
	T.near(Values.eval(c, 0.5), [1.0, 2.0, 3.0], "vector curve at 0.5")
	T.near(Values.v3(c, 0.5), Vector3(1, 2, 3), "v3 of a vector curve")
	T.near(Values.v2(c, 0.5), Vector2(1, 2), "v2 of a vector curve takes x and y")
	T.near(Values.f(c, 0.5), 1.0, "f of a vector takes its first number")


static func test_number_vector_mix() -> void:
	var c := {"curve": [[0, 1.0], [1, [3.0, 5.0]]]}
	T.near(Values.eval(c, 0.5), [2.0, 3.0], "a number key spreads over the vector's axes")
	var d := {"curve": [[0, [2.0, 4.0]], [1, 0.0]]}
	T.near(Values.eval(d, 0.5), [1.0, 2.0], "vector to number")


static func test_constants_and_shapes() -> void:
	T.eq(Values.eval(5.0, 0.3), 5.0, "a constant is itself")
	T.eq(Values.eval([1.0, 2.0], 0.3), [1.0, 2.0], "a constant vector is itself")
	T.eq(Values.v2(3.0, 0.0), Vector2(3, 3), "v2 of a number is that number on both axes")
	T.eq(Values.v3(2.0, 0.0), Vector3(2, 2, 2), "v3 of a number is that number on all axes")
	T.eq(Values.v3([1.0, 2.0], 0.0), Vector3(1, 2, 0), "v3 of [x, y] has z = 0")
	T.eq(Values.v3(2.0, 0.0, 0.0), Vector3(2, 0, 0), "v3 with a fill puts the number on x only")
	T.eq(Values.eval({"curve": [[0.5, 7.0]]}, 0.0), 7.0, "a one-key curve before its key")
	T.eq(Values.eval({"curve": [[0.5, 7.0]]}, 0.9), 7.0, "a one-key curve after its key")
	T.eq(Values.eval({"curve": []}, 0.5), 0.0, "an empty curve reads 0")
	T.eq(Values.peak({"curve": [[0, 1.0], [0.5, [2.0, 9.0]], [1, 3.0]]}), 9.0, "peak looks inside vectors")


static func test_parse_hex_is_srgb_to_linear() -> void:
	T.near(Values.parse_color("#fff"), Color(1, 1, 1, 1), "#fff")
	T.near(Values.parse_color("#f00"), Color(1, 0, 0, 1), "#f00")
	var a88 := float(0x88) / 255.0
	T.near(Values.parse_color("#f008"), Color(1, 0, 0, a88), "#f008: 4 digits are rgba, alpha stays as written")
	var g := _srgb_to_linear(128.0 / 255.0)
	T.near(Values.parse_color("#808080"), Color(g, g, g, 1), "#808080 is sRGB 0.5 -> linear 0.2159")
	T.near(Values.parse_color("#ff000080"), Color(1, 0, 0, 128.0 / 255.0), "#rrggbbaa keeps alpha linear")
	var c := Values.parse_color("#336699") as Color
	T.near(c, Color(_srgb_to_linear(0x33 / 255.0), _srgb_to_linear(0x66 / 255.0), _srgb_to_linear(0x99 / 255.0), 1), "#336699 through the sRGB curve", 1e-4)
	T.near(Values.parse_color("#ABCDEF"), Values.parse_color("#abcdef"), "hex is case-insensitive")


static func test_parse_arrays_are_linear_and_may_be_hdr() -> void:
	T.near(Values.parse_color([0.5, 0.25, 1.0]), Color(0.5, 0.25, 1.0, 1.0), "[r, g, b] is taken as linear")
	T.near(Values.parse_color([0.2, 0.4, 0.6, 0.8]), Color(0.2, 0.4, 0.6, 0.8), "[r, g, b, a]")
	T.near(Values.parse_color([4, 2, 0.5]), Color(4, 2, 0.5, 1), "HDR array keeps values above 1")
	T.near(Values.parse_color([1, 0, 0]), Color(1, 0, 0, 1), "integers work")


static func test_parse_rejects() -> void:
	for bad in ["#ff", "#fffff", "#fffffff", "#ggg", "red", "", "#", [1, 2], [1, 2, 3, 4, 5], ["a", 1, 1], null, 5, {"r": 1}]:
		T.ok(Values.parse_color(bad) == null, "parse_color(%s) should be null" % T.show(bad))


static func test_parse_rejects_signed_hex() -> void:
	T.allow_engine_errors()
	for bad in ["#+fff", "#-ff", "#+ffffff"]:
		T.ok(Values.parse_color(bad) == null, "parse_color(\"%s\") should be null (got %s)" % [bad, str(Values.parse_color(bad))])


static func test_resolve_color() -> void:
	var pal := {"core": Color(0.1, 0.2, 0.3, 1.0)}
	T.near(Values.resolve_color("$core", pal), Color(0.1, 0.2, 0.3, 1), "palette name")
	T.near(Values.resolve_color("$missing", pal), Color(1, 0, 1, 1), "an unknown name shows magenta")
	T.near(Values.resolve_color("#ff0000", pal), Color(1, 0, 0, 1), "hex")
	T.near(Values.resolve_color([2.0, 0.0, 0.0], pal), Color(2, 0, 0, 1), "HDR array")
	var curve := {"curve": [[0, "$core"], [1, "#ff0000", "out"]], "ease": "in"}
	var r = Values.resolve_color(curve, pal)
	T.ok(Values.is_curve(r), "a color curve stays a curve")
	T.near(r["curve"][0], [0, [0.1, 0.2, 0.3, 1.0]], "first key resolved to [r, g, b, a]")
	T.near(r["curve"][1].slice(0, 2), [1, [1.0, 0.0, 0.0, 1.0]], "second key resolved", 1e-6)
	T.eq(r["curve"][1].size(), 3, "a key's own ease is kept")
	T.eq(r["curve"][1][2], "out", "a key's own ease is kept as written")
	T.eq(r.get("ease", ""), "in", "the curve's ease is kept")
	T.near(Values.col(r, 0.5), Color(0.1 + 0.9 * 0.25, 0.2 - 0.2 * 0.25, 0.3 - 0.3 * 0.25, 1.0), "color curve at 0.5 with ease in")


static func test_bake_gradient() -> void:
	var img := Values.bake_gradient([[0, "#000000"], [1, "#ffffff"]], {}, 65)
	T.eq(img.get_width(), 65, "width")
	T.near(img.get_pixel(0, 0), Color(0, 0, 0, 1), "first pixel is the first stop")
	T.near(img.get_pixel(64, 0), Color(1, 1, 1, 1), "last pixel is the last stop")
	T.near(img.get_pixel(32, 0), Color(0.5, 0.5, 0.5, 1), "midpoint is the linear mean of the stops", 1e-4)
	var rev := Values.bake_gradient([[1, "#ffffff"], [0, "#000000"]], {}, 65)
	T.near(rev.get_pixel(16, 0), img.get_pixel(16, 0), "stops out of order are sorted", 1e-6)
	var hdr := Values.bake_gradient([[0, [4.0, 0.0, 0.0]], [1, [0.0, 0.0, 0.0]]], {}, 64)
	T.near(hdr.get_pixel(0, 0).r, 4.0, "HDR stops keep values above 1", 1e-4)
	var pal := {"core": Color(0.2, 0.4, 0.6, 1.0)}
	var named := Values.bake_gradient([[0, "$core"], [1, "$core"]], pal, 64)
	T.near(named.get_pixel(40, 0), Color(0.2, 0.4, 0.6, 1.0), "palette names are looked up", 1e-6)
	var inner := Values.bake_gradient([[0.25, [1.0, 0.0, 0.0]], [0.75, [0.0, 0.0, 1.0]]], {}, 65)
	T.near(inner.get_pixel(0, 0), Color(1, 0, 0, 1), "before the first stop holds its color", 1e-6)
	T.near(inner.get_pixel(64, 0), Color(0, 0, 1, 1), "after the last stop holds its color", 1e-6)
	T.near(Values.bake_gradient([[0, "#000000"], [1, "#ffffff"]], {}).get_width(), 64, "default width 64")


static func test_bake_gradient_hard_step() -> void:
	var img := Values.bake_gradient([[0, [0.0, 0.0, 0.0]], [0.5, [1.0, 0.0, 0.0]], [0.5, [0.0, 0.0, 1.0]], [1, [1.0, 1.0, 1.0]]], {}, 65)
	T.near(img.get_pixel(31, 0), Color(31.0 / 32.0, 0, 0, 1), "just below the step: toward the first stop at 0.5 (red)", 1e-5)
	T.near(img.get_pixel(33, 0), Color(1.0 / 32.0, 1.0 / 32.0, 1.0, 1), "just above the step: from the second stop at 0.5 (blue)", 1e-5)
	var flipped := Values.bake_gradient([[1, [1.0, 1.0, 1.0]], [0.5, [0.0, 0.0, 1.0]], [0.5, [1.0, 0.0, 0.0]], [0, [0.0, 0.0, 0.0]]], {}, 65)
	T.near(flipped.get_pixel(31, 0), Color(0, 0, 31.0 / 32.0, 1), "written the other way around, blue comes first", 1e-5)


static func test_bake_curve01() -> void:
	var img := Values.bake_curve01([[0, 1.0], [1, 0.0]], 65)
	T.near(img.get_pixel(0, 0).r, 1.0, "first pixel", 1e-6)
	T.near(img.get_pixel(32, 0).r, 0.5, "midpoint", 1e-6)
	T.near(img.get_pixel(64, 0).r, 0.0, "last pixel", 1e-6)
	var plateau := Values.bake_curve01([[0, 1.0], [0.7, 1.0], [1, 0.0]], 101)
	T.near(plateau.get_pixel(50, 0).r, 1.0, "flat part of a curve", 1e-6)
	T.near(plateau.get_pixel(85, 0).r, 0.5, "falling part of a curve", 1e-4)
	T.ok(img.get_format() == Image.FORMAT_RF, "one float channel")
