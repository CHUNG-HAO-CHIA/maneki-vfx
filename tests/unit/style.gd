extends RefCounted

const T := preload("../lib/t.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Values := preload("../../addons/maneki_vfx/runtime/values.gd")
const Fx := preload("../lib/fx.gd")


static func test_defaults() -> void:
	var d := Style.defaults()
	var cat := Spec.catalog()
	for key in cat["style"]:
		if cat["style"][key].has("default"):
			T.eq(d.get(key), cat["style"][key]["default"], "style default %s" % key)
	for key in cat["grade"]:
		T.eq(d.get("grade", {}).get(key), cat["grade"][key]["default"], "grade default %s" % key)
	T.eq(d.get("palette"), {}, "no palette by default")
	T.eq(d.get("glow"), {}, "no glow multipliers by default")
	T.eq([d.get("edge_hardness"), d.get("frame_step"), d.get("exaggeration")], [0.0, 0.0, 1.0], "a default style changes nothing")
	var loaded := Style.load_style("")
	T.ok(loaded.ok, "no style is fine")
	T.eq(loaded.style, d, "no style is the default style")


static func test_grade_identity() -> void:
	for c in [Color(0.8, 0.2, 0.1), Color(0.05, 0.5, 0.9, 0.5), Color(1, 1, 1)]:
		T.near(Style.grade_color(c, Style.defaults()["grade"]), c, "the default grade leaves %s as it is" % str(c), 1e-4)


static func test_grade_saturation_0_is_gray() -> void:
	var g := Style.grade_color(Color(0.8, 0.2, 0.1), {"saturation": 0.0})
	T.near(g.r, g.g, "r = g after saturation 0", 1e-6)
	T.near(g.g, g.b, "g = b after saturation 0", 1e-6)
	var v := Color(0.8, 0.2, 0.1).linear_to_srgb().v
	T.near(g.linear_to_srgb().r, v, "the gray keeps the color's value (HSV v in sRGB)", 1e-4)


static func test_grade_value_scales() -> void:
	var half := Style.grade_color(Color(1, 1, 1), {"value": 0.5})
	T.near(half.linear_to_srgb(), Color(0.5, 0.5, 0.5), "value 0.5 halves the sRGB value of white", 1e-4)
	var c := Color(0.6, 0.3, 0.1)
	var dim := Style.grade_color(c, {"value": 0.5})
	T.near(dim.linear_to_srgb().v, c.linear_to_srgb().v * 0.5, "value 0.5 on a color", 1e-4)
	T.near(dim.linear_to_srgb().h, c.linear_to_srgb().h, "value keeps the hue", 1e-3)


static func test_grade_value_above_1_brightens() -> void:
	T.near(Style.grade_color(Color(1, 1, 1), {"value": 2.0}), Color(2, 2, 2), "white at value 2 is twice as bright", 1e-4)
	var c := Color(0.6, 0.3, 0.1, 0.7)
	var srgb := c.linear_to_srgb()
	var wanted := srgb.v * 3.0
	var full := Color.from_hsv(srgb.h, srgb.s, 1.0).srgb_to_linear()
	var g := Style.grade_color(c, {"value": 3.0})
	T.near(g, Color(full.r * wanted, full.g * wanted, full.b * wanted, 0.7), "value 3: full value, then times the rest (%s)" % str(wanted), 1e-4)
	T.ok(g.r > 1.0 and g.r > c.r and g.g > c.g, "brighter than the color, above 1: %s" % str(g))
	T.near(Color(g.r / wanted, g.g / wanted, g.b / wanted).linear_to_srgb().h, srgb.h, "the hue stays", 1e-3)
	var hdr := Color(2.0, 1.0, 0.5)
	T.near(Style.grade_color(hdr, {"value": 2.0}), Color(4.0, 2.0, 1.0), "an HDR color at value 2 doubles", 1e-3)
	var just := Style.grade_color(Color(0.5, 0.5, 0.5), {"value": 1.2})
	var v := Color(0.5, 0.5, 0.5).linear_to_srgb().v * 1.2
	T.near(just.linear_to_srgb(), Color(v, v, v), "a value that stays under full is the plain HSV value", 1e-4)


static func test_grade_hue_shift() -> void:
	T.near(Style.grade_color(Color(1, 0, 0), {"hue_shift": 120.0}), Color(0, 1, 0), "red + 120 degrees is green", 1e-4)
	T.near(Style.grade_color(Color(1, 0, 0), {"hue_shift": -120.0}), Color(0, 0, 1), "red - 120 degrees is blue", 1e-4)
	T.near(Style.grade_color(Color(0, 0, 1), {"hue_shift": 180.0}), Color(1, 1, 0), "blue + 180 is yellow", 1e-4)


static func test_grade_keeps_hdr_brightness() -> void:
	T.near(Style.grade_color(Color(4, 0, 0), {"hue_shift": 120.0}), Color(0, 4, 0), "an HDR red shifted to green keeps 4x brightness", 1e-3)
	var hot := Color(3.0, 1.5, 0.6)
	T.near(Style.grade_color(hot, {}), hot, "the identity grade keeps an HDR color", 1e-3)
	var g := Style.grade_color(hot, {"saturation": 0.0})
	T.ok(g.r > 1.0, "a desaturated HDR color stays above 1 (got %s)" % str(g))


static func test_grade_tint_and_alpha() -> void:
	var t := Style.grade_color(Color(1, 1, 1, 0.25), {"tint": "#808080"})
	var lin := Color(0.5019608, 0.5019608, 0.5019608).srgb_to_linear()
	T.near(t, Color(lin.r, lin.g, lin.b, 0.25), "tint multiplies (hex tint read as sRGB) and alpha is kept", 1e-4)
	T.near(Style.grade_color(Color(1, 0.5, 0.2), {"tint": [1.0, 0.0, 1.0]}), Color(1, 0, 0.2), "array tint is linear", 1e-4)


static func test_palette_resolution_order() -> void:
	var spec := {"palette": {"primary": "#00ff00", "glow": "#ff0000"}}
	var style := {"grade": {"hue_shift": 120.0}, "palette": {"core": "#0000ff"}}
	var pal := Style.palette(spec, style)
	var cat_dark = Values.parse_color(Spec.catalog()["builtin_palette"]["dark"])
	T.near(pal["dark"], Style.grade_color(cat_dark, style["grade"]), "a name only the catalog has: the catalog color, graded", 1e-6)
	T.near(pal["primary"], Color(0, 0, 1), "the effect's color beats the catalog's, and is graded (green + 120 = blue)", 1e-4)
	T.near(pal["glow"], Color(0, 1, 0), "a name only the effect has is graded too (red + 120 = green)", 1e-4)
	T.near(pal["core"], Values.parse_color("#0000ff"), "the style's color beats both and is not graded", 1e-6)
	var plain := Style.palette({}, Style.defaults())
	for name in Spec.catalog()["builtin_palette"]:
		T.near(plain[name], Values.parse_color(Spec.catalog()["builtin_palette"][name]), "with no style the catalog color %s is used as written" % name, 1e-4)


static func test_warp() -> void:
	var grid := []
	for i in 101:
		grid.append(i / 100.0)
	var same := true
	for u in grid:
		same = same and Style.warp(u, {"exaggeration": 1.0}) == u
	T.ok(same, "exaggeration 1 is the identity")
	for ex in [0.25, 0.5, 2.0, 4.0]:
		var s := {"exaggeration": ex}
		T.near(Style.warp(0.0, s), 0.0, "exaggeration %s keeps 0 at 0" % str(ex), 1e-12)
		T.near(Style.warp(1.0, s), 1.0, "exaggeration %s keeps 1 at 1" % str(ex), 1e-12)
		var prev := -1.0
		var mono := true
		for u in grid:
			var w := Style.warp(u, s)
			mono = mono and w >= prev
			prev = w
		T.ok(mono, "exaggeration %s never runs backwards" % str(ex))
	T.ok(Style.warp(0.5, {"exaggeration": 2.0}) > 0.5, "above 1 the curve races through its start")
	T.ok(Style.warp(0.5, {"exaggeration": 0.5}) < 0.5, "below 1 it eases in")


static func test_step_time() -> void:
	T.eq(Style.step_time(0.123, {"frame_step": 0.0}), 0.123, "frame_step 0 is smooth")
	var s12 := {"frame_step": 12.0}
	T.near(Style.step_time(0.1, s12), 1.5 / 12.0, "0.1 s on twos (12 fps) is in the step from 1/12 s and shows its middle", 1e-9)
	T.near(Style.step_time(0.0, s12), 0.5 / 12.0, "the first step shows its middle", 1e-9)
	T.near(Style.step_time(1.0 / 12.0, s12), 1.5 / 12.0, "a time on a step boundary belongs to the step it starts", 1e-9)
	T.eq(Style.step_time(0.0834, s12), Style.step_time(0.1666, s12), "every time inside one step shows the same drawing")
	var ok := true
	for i in 200:
		var t := i * 0.0071
		var st := Style.step_time(t, s12)
		var k := st * 12.0 - 0.5
		ok = ok and absf(st - t) <= 0.5 / 12.0 + 1e-4 and absf(k - roundf(k)) < 1e-6
	T.ok(ok, "a stepped time is the middle of a step and within half a step of the clock")


static func test_glow_multipliers() -> void:
	var g := Style.glow({"glow": {"intensity": 2.0}}, {"glow": {"intensity": 0.5, "bloom": 2.0}})
	T.near(g["intensity"], 1.0, "intensity times the style's multiplier", 1e-9)
	T.near(g["bloom"], Spec.catalog()["glow"]["bloom"]["default"] * 2.0, "a glow field the effect leaves out uses the catalog default", 1e-9)
	T.near(g["strength"], 1.0, "no multiplier means 1", 1e-9)


static func test_style_check_errors() -> void:
	T.has_error(Style.check({"edge_hardnes": 1}), "style.edge_hardnes", "did you mean \"edge_hardness\"")
	T.has_error(Style.check({"edge_hardness": 2}), "style.edge_hardness", "above the maximum 1")
	T.has_error(Style.check({"grade": {"hue_shift": 400}}), "style.grade.hue_shift", "above the maximum")
	T.has_error(Style.check({"glow": {"blom": 2}}), "style.glow.blom", "expected a number")
	T.has_error(Style.check({"palette": {"core": "nope"}}), "style.palette.core", "color literal")
	var missing := Style.load_style("no_such_style")
	T.ok(not missing.ok and str(missing.errors).contains("Built-in styles"), "an unknown style name lists the built-ins: %s" % T.show(missing.errors))


static func test_project_palette_sits_between_catalog_and_effect() -> void:
	var spec := {"_project_palette": {"primary": "#ff0000", "brand": "#00ff00", "accent": "#00ff00"}, "palette": {"brand": "#0000ff", "accent": "#0000ff"}}
	var pal := Style.palette(spec, Style.defaults())
	T.near(pal["primary"], Color(1, 0, 0), "the project's color beats the catalog's", 1e-4)
	T.near(pal["brand"], Color(0, 0, 1), "the effect's color beats the project's", 1e-4)
	var graded := Style.palette(spec, {"grade": {"hue_shift": 120.0}, "palette": {"accent": "#ff0000"}})
	T.near(graded["primary"], Color(0, 1, 0), "the project's color is graded (red + 120 = green)", 1e-4)
	T.near(graded["brand"], Color(1, 0, 0), "the effect's color is graded (blue + 120 = red)", 1e-4)
	T.near(graded["accent"], Color(1, 0, 0), "the style's color beats all three and is not graded", 1e-6)
	T.near(graded["dark"], Style.grade_color(Values.parse_color(Spec.catalog()["builtin_palette"]["dark"]), {"hue_shift": 120.0}), "a name only the catalog has is graded", 1e-6)
	var mf := Fx.temp_file("order_manifest.json", JSON.stringify({"palette": {"primary": "#ff0000", "brand": "#00ff00"}}))
	var through := Fx.check(Fx.spec("3d", [Fx.sprite()], {"palette": {"brand": "#0000ff"}}), {"manifest": mf})
	if T.no_errors(through, "a spec with a manifest palette"):
		T.eq(through.spec["_project_palette"], {"primary": "#ff0000", "brand": "#00ff00"}, "the manifest palette reaches the spec")
		var pp := Style.palette(through.spec, Style.defaults())
		T.near([pp["primary"], pp["brand"]], [Color(1, 0, 0), Color(0, 0, 1)], "through the validator: project over catalog, effect over project", 1e-4)
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()]), {"manifest": Fx.temp_file("bad_palette_manifest.json", JSON.stringify({"palette": {"brand": "nope"}}))}), "", "palette.brand: expected a color literal", "a manifest color that is not a literal")
	var manifest := Fx.temp_file("palette_manifest.json", JSON.stringify({"palette": {"brand": "#00ff00"}}))
	var r := Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"color": "$brand"}})]), {"manifest": manifest})
	T.no_errors(r, "a palette name from the project's manifest is known to specs")
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()]), {"manifest": Fx.temp_file("bad_manifest.json", JSON.stringify({"palete": {}}))}), "", "unknown field \"palete\"", "a manifest with an unknown top-level field")
