extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Lint := preload("../../addons/maneki_vfx/runtime/lint.gd")
const Validate := preload("../../addons/maneki_vfx/tools/validate.gd")

const EXAMPLE_STYLES := ["pixel_art", "ink", "painterly", "flipbook_drawn", "hologram", "retro_3d", "storybook"]


static func _style(rules: Dictionary, extra: Dictionary = {}) -> Dictionary:
	var raw := {"name": "t", "rules": rules}
	raw.merge(extra, true)
	var r := Style.check(raw, "res://addons/maneki_vfx/styles/t.json")
	T.ok(r.ok, "the inline style checks: %s" % T.show(r.errors))
	return r.style


static func _clean() -> Dictionary:
	return Fx.spec("3d", [
		{"type": "sprite", "id": "core", "role": "core", "life": 0.3, "material": {"blend": "mix", "color": "$core", "emission": 1, "nodes": [{"id": "d", "op": "shape", "shape": "circle", "softness": 0.02}], "alpha": "d"}},
		{"type": "burst", "id": "sparks", "role": "sparks", "start": 0.05, "count": 10, "gravity": -9, "blend": "mix", "emission": 1},
		{"type": "burst", "id": "dust", "start": 0.05, "count": 6, "shape": "smoke", "blend": "mix", "emission": 1},
		{"type": "screen_flash", "id": "frame", "start": 0.05, "life": 0.05, "mode": "impact"},
	], {"duration": 0.5, "events": [{"type": "hit_stop", "at": 0.05, "duration": 0.08}, {"type": "shake", "at": 0.05}]})


const ALL_RULES := {
	"max_softness": 0.03, "hit_stop_flash": true, "min_hit_stop": 0.05, "max_stretch": 0, "max_colors": 4,
	"max_gradient_stops": 3, "max_emission": 1.5, "spark_gravity": true, "no_hold_ease": true, "no_add": true,
	"max_layers": 6, "max_particles": 40, "forbid_roles": ["debris"], "require_roles": ["sparks", "smoke"],
	"forbid_shapes": ["ring"],
}


static func _rules(raw: Dictionary, style: Dictionary) -> Array:
	var r := Fx.check(raw)
	if not T.no_errors(r, "rules spec"):
		return []
	return Lint.style_rules(r.spec, style)


static func _only(raw: Dictionary, phrases: Array, what: String) -> void:
	var out := _rules(raw, _style(ALL_RULES))
	var ok: bool = out.size() == 1 and str(out[0]).begins_with("Style rule (t): ")
	for ph in phrases:
		ok = ok and str(out[0] if not out.is_empty() else "").contains(ph)
	T.ok(ok, "%s: expected one rule warning with %s, got %s" % [what, T.show(phrases), T.show(out)])


static func test_clean_spec_keeps_every_rule() -> void:
	T.eq(_rules(_clean(), _style(ALL_RULES)), [], "the clean spec")


static func test_no_rules_no_warnings() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["nodes"][0]["softness"] = 0.5
	T.eq(_rules(raw, Style.defaults()), [], "a style without rules checks nothing")


static func test_max_softness() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["nodes"][0]["softness"] = 0.2
	_only(raw, ["layers[0] (\"core\")", "nodes[0].softness 0.2", "Lower each to 0.03"], "softness")
	var hard := _style(ALL_RULES, {"edge_hardness": 0.9})
	T.eq(_rules(raw, hard), [], "softness drawn under the limit after the style's edge hardness")


static func test_hit_stop_flash() -> void:
	var raw := _clean()
	raw["layers"][3]["start"] = 0.3
	_only(raw, ["events[0] is a hit_stop at 0.05 s with no impact frame", "\"mode\": \"impact\""], "hit without a frame")


static func test_min_hit_stop() -> void:
	var raw := _clean()
	raw["events"][0]["duration"] = 0.02
	_only(raw, ["events[0] holds 0.02 s", "at least 0.05"], "short hold")


static func test_max_stretch() -> void:
	var raw := _clean()
	raw["layers"][1]["stretch"] = 0.04
	_only(raw, ["layers[1] (\"sparks\").stretch is 0.04", "Set stretch to 0"], "stretch")
	T.eq(_rules(raw, _style(ALL_RULES, {"roles": {"sparks": {"stretch": 0}}})), [], "a role stretch of 0 keeps the rule")


static func test_max_colors() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["color"] = {"curve": [[0, "#ff0000"], [0.5, "#00ff00"], [1, "#0000ff"]]}
	raw["layers"][1]["color"] = [[0, "#ffff00"], [1, "#00ffff"]]
	_only(raw, ["uses 9 colors", "#00ffff", "keeps to 4"], "colors")


static func test_max_colors_reads_a_flash_by_its_mode() -> void:
	var raw := _clean()
	var style := _style({"max_colors": 1})
	for mode in ["flash", "impact", "dim", "invert"]:
		raw["layers"][3]["mode"] = mode
		var r := Fx.check(raw)
		if not T.no_errors(r, "the spec in mode %s" % mode):
			continue
		T.eq(r.spec.layers[3].get("color_dark"), "#000000", "%s: color_dark holds its default" % mode)
		var out := Lint.style_rules(r.spec, style).filter(func(w): return str(w).contains("colors ("))
		var listed := str(out[0]) if out.size() == 1 else ""
		T.eq(listed.contains("#000000"), mode in ["impact", "dim"], "%s: #000000 counted only where the mode draws color_dark: %s" % [mode, listed])


static func test_max_gradient_stops() -> void:
	var raw := _clean()
	raw["layers"][1]["color"] = [[0, "$core"], [0.3, "$primary"], [0.6, "$secondary"], [1, "$accent"]]
	var out := _rules(raw, _style({"max_gradient_stops": 3}))
	T.ok(out.size() == 1 and str(out[0]).contains("layers[1] (\"sparks\").color has 4 values (4 stops); this style keeps 3 or fewer"), "four values: %s" % T.show(out))


static func test_max_gradient_stops_counts_values() -> void:
	var raw := _clean()
	var style := _style({"max_gradient_stops": 3})
	raw["layers"][1]["color"] = [[0, "$core"], [0.3, "$core"], [0.3, "$primary"], [1, "$primary"]]
	T.eq(_rules(raw, style), [], "a hard step of two values keeps a 3-value rule")
	raw["layers"][1]["color"] = [[0, "$core"], [0.3, "$primary"], [0.6, "$secondary"], [1, "$secondary"]]
	T.eq(_rules(raw, style), [], "three values with the last held to the end")
	raw["layers"][1]["color"] = [[0, "#ffffff"], [0.2, [1, 1, 1]], [0.4, "$primary"], [0.7, "$secondary"], [1, "$accent"]]
	var out := _rules(raw, style)
	T.ok(out.size() == 1 and str(out[0]).contains("has 4 values (5 stops)"), "a hex and a linear array of one color are one value: %s" % T.show(out))


static func test_max_emission() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["emission"] = 3
	_only(raw, ["material.emission peaks at 3;", "draws emission at 1.5 at most", "Set material.emission to 1.5 or less."], "emission")


static func test_max_emission_names_both_scales() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["emission"] = 5
	var out := _rules(raw, _style({"max_emission": 1.6}, {"emission_scale": 0.4}))
	T.ok(out.size() == 1 and str(out[0]).contains("material.emission peaks at 5, which this style draws at 2 (x0.4); this style draws emission at 1.6 at most") and str(out[0]).contains("Set material.emission to 4 or less (drawn at 1.6)."), "the scaled message: %s" % T.show(out))


static func test_spark_gravity() -> void:
	var raw := _clean()
	raw["layers"][1]["gravity"] = 0
	_only(raw, ["layers[1] (\"sparks\") is a burst of sparks with no gravity"], "floating sparks")


static func test_no_hold_ease() -> void:
	var raw := _clean()
	raw["layers"][0]["opacity"] = {"curve": [[0, 1], [0.5, 0.5, "hold"], [1, 0]]}
	_only(raw, ["layers[0] (\"core\").opacity uses the hold ease"], "hold ease")


static func test_no_hold_ease_names_every_field() -> void:
	var raw := _clean()
	raw["layers"][0]["opacity"] = {"curve": [[0, 1], [0.5, 0.5, "hold"], [1, 0]]}
	raw["layers"][0]["scale"] = {"curve": [[0, 1], [1, 2]], "ease": "hold"}
	raw["layers"][0]["material"]["nodes"][0]["radius"] = {"curve": [[0, 0.2, "hold"], [1, 0.8]]}
	_only(raw, ["layers[0] (\"core\") uses the hold ease in 3 fields: ", "opacity", "scale", "material.nodes[0].radius", "in each"], "three held fields")


static func test_no_add() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["blend"] = "add"
	_only(raw, ["layers[0] (\"core\") draws with the add blend", "material.blend"], "add blend")
	T.eq(_rules(raw, _style(ALL_RULES, {"blend": "mix"})), [], "the style's own blend keeps the rule")


static func test_max_layers() -> void:
	var raw := _clean()
	for i in 3:
		raw["layers"].append({"type": "sprite", "id": "extra%d" % i, "role": "core", "material": {"blend": "mix", "emission": 1}})
	_only(raw, ["draws 7 layers", "keeps to 6"], "layers")


static func test_max_particles() -> void:
	var raw := _clean()
	raw["layers"][1]["count"] = 60
	_only(raw, ["launch 66 particles", "keeps to 40"], "particles")


static func test_forbid_roles() -> void:
	var raw := _clean()
	raw["layers"][1]["role"] = "debris"
	raw["layers"].append({"type": "burst", "id": "more_sparks", "role": "sparks", "start": 0.05, "count": 4, "gravity": -9, "blend": "mix", "emission": 1})
	var out := _rules(raw, _style(ALL_RULES))
	T.ok(out.any(func(w): return str(w).contains("has the role debris")), "a forbidden role is named: %s" % T.show(out))
	T.eq(_rules(raw, _style(ALL_RULES, {"roles": {"debris": {"enabled": false}}})).filter(func(w): return str(w).contains("debris")), [], "a dropped role is not reported")


static func test_require_roles() -> void:
	var raw := _clean()
	raw["layers"].remove_at(2)
	_only(raw, ["no layer with the role smoke"], "missing smoke")


static func test_forbid_shapes() -> void:
	var raw := _clean()
	raw["layers"][1]["shape"] = "ring"
	_only(raw, ["draws shape \"ring\""], "shape")


static func test_layer_shorter_than_a_drawing() -> void:
	var raw := _clean()
	raw["layers"][0]["life"] = 0.05
	var out := _rules(raw, _style({}, {"frame_step": 12}))
	T.ok(out.size() == 1 and str(out[0]).begins_with("Style: layers[0]") and str(out[0]).contains("under one drawing"), "short layer under frame_step 12: %s" % T.show(out))
	T.ok(str(out[0] if not out.is_empty() else "").contains("or make it a screen_flash"), "a sprite may be a screen_flash instead")


static func test_short_light_is_not_told_to_be_a_flash() -> void:
	var raw := _clean()
	raw["layers"].append({"type": "light", "id": "lamp", "role": "light", "start": 0.05, "life": 0.05})
	var out := _rules(raw, _style({}, {"frame_step": 12})).filter(func(w): return str(w).contains("lamp"))
	T.ok(out.size() == 1 and str(out[0]).contains("its energy, color and range are read at one or two drawings") and str(out[0]).contains("Give it a life of at least 0.083 s."), "the light's message: %s" % T.show(out))
	T.ok(not str(out[0] if not out.is_empty() else "screen_flash").contains("screen_flash"), "no screen_flash advice for a light")


static func test_max_softness_leaves_a_distortion_alone() -> void:
	var raw := _clean()
	raw["layers"].append({"type": "distortion", "id": "bend", "role": "distortion", "start": 0.05, "life": 0.2, "material": {"nodes": [{"id": "r", "op": "shape", "shape": "ring", "softness": 0.4}], "alpha": "r"}})
	var out := _rules(raw, _style(ALL_RULES)).filter(func(w): return str(w).contains("bend"))
	T.eq(out, [], "no softness warning on the distortion")


static func test_validator_runs_the_rules() -> void:
	var raw := _clean()
	raw["layers"][3]["start"] = 0.3
	var path := Fx.temp_file("rules_hit.vfx.json", JSON.stringify(raw))
	var r := Validate.check_file(path, "anime", {})
	T.ok(r.ok, "rule warnings do not fail a spec")
	T.ok(r.warnings.any(func(w): return str(w).begins_with("Style rule (anime):") and str(w).contains("no impact frame")), "anime's impact-frame rule: %s" % T.show(r.warnings))
	T.ok(str(r.get("roles", "")).contains("sparks=sparks, dust=smoke (inferred)"), "the roles line: %s" % r.get("roles", ""))
	var plain := Validate.check_file(path, "", {})
	T.ok(not plain.warnings.any(func(w): return str(w).begins_with("Style rule")), "no style, no rules")
	var dull := "res://tests/fixtures/lint/no_glow.vfx.json"
	var bloom := func(w): return str(w).begins_with(Lint.NO_BLOOM)
	T.ok(Validate.check_file(dull, "", {}).warnings.any(bloom), "without a style the bloom lint fires")
	T.ok(not Validate.check_file(dull, "painterly", {}).warnings.any(bloom), "painterly has no glow, so the bloom lint is dropped")


static func test_every_builtin_style_has_a_direction() -> void:
	for name in Style.builtin_names():
		var s: Dictionary = Style.load_style(name).style
		for k in ["shapes", "values", "edges", "timing", "palette", "layers", "wrong", "examples"]:
			T.ok(str(s["direction"].get(k, "")).length() > 10, "%s: direction.%s is written" % [name, k])
		T.ok(not s["rules"].is_empty(), "%s has rules" % name)
		var brief := Style.brief(s)
		T.ok(brief.contains("Direction") and brief.contains("Rules the validator checks"), "%s: the brief has its direction and rules" % name)


static func test_direction_examples_exist() -> void:
	for name in Style.builtin_names():
		var s: Dictionary = Style.load_style(name).style
		for ex in str(s["direction"].get("examples", "")).split(",", false):
			var p := Spec.ADDON_DIR.path_join(ex.strip_edges())
			T.ok(FileAccess.file_exists(p), "%s: direction.examples names %s, which exists" % [name, p])


static func test_each_style_example_keeps_its_style_rules() -> void:
	for name in EXAMPLE_STYLES:
		for effect in ["slash", "impact"]:
			var path := "%s/examples/styles/%s/%s.vfx.json" % [Spec.ADDON_DIR, name, effect]
			if not T.ok(FileAccess.file_exists(path), "%s has its own %s" % [name, effect]):
				continue
			var r := Spec.load_file(path)
			if not T.no_errors(r, path):
				continue
			T.eq(r.spec.get("style"), name, "%s names its style" % path.get_file())
			var style: Dictionary = Style.load_style(name).style
			var broken := Lint.style_rules(r.spec, style).filter(func(w): return str(w).begins_with("Style rule"))
			T.eq(broken, [], "%s/%s keeps %s's rules" % [name, effect, name])
