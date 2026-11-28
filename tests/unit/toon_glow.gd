extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")


static func _stepped(a: float, steps: float) -> float:
	return a if steps < 1.5 else clampf(floor(a * steps + 0.5) / steps, 0.0, 1.0)


static func _glow(r: float, thickness: float) -> float:
	return pow(clampf(1.0 - r, 0.0, 1.0), 1.0 + thickness * 4.0)


static func test_a_toon_glow_never_reaches_the_full_step() -> void:
	var toon: Dictionary = Style.load_style("toon").style
	var steps := float(toon["alpha_steps"])
	var glow_rule := Style.role_rule(toon, "glow")
	var top := _stepped(1.0 * float(glow_rule.get("opacity", 1.0)), steps)
	T.ok(top < 1.0, "a glow at full opacity is drawn one step under full (got %s)" % top)
	T.near(top, (steps - 1.0) / steps, "the middle step", 0.0001)
	T.eq(_stepped(1.0 * float(Style.role_rule(toon, "core").get("opacity", 1.0)), steps), 1.0, "the core still reaches full")

	var o := float(glow_rule.get("opacity", 1.0))
	var full_radius := 0.0
	var mid_radius := 0.0
	for i in 1001:
		var r := float(i) / 1000.0
		var a := _stepped(_glow(r, 0.4) * o, steps)
		if a >= 1.0:
			full_radius = r
		if a >= (steps - 1.0) / steps - 0.0001:
			mid_radius = r
	T.eq(full_radius, 0.0, "no part of the glow is at full step (it was its peak, 7% of its radius)")
	T.ok(mid_radius > 0.12, "its brightest step is a disc of a sixth of its radius or so, not a speck (%s)" % mid_radius)


static func test_resolve_layer_scales_glow_opacity_under_toon() -> void:
	var toon: Dictionary = Style.load_style("toon").style
	var r := Fx.check(Fx.spec("2d", [
		{"type": "sprite", "id": "charge", "role": "glow", "life": 0.3, "material": {"nodes": [{"id": "g", "op": "shape", "shape": "glow"}], "alpha": "g"}},
		{"type": "sprite", "id": "core", "role": "core", "life": 0.3, "material": {}},
	], {"duration": 0.5}))
	if not T.no_errors(r, "toon glow spec"):
		return
	var pal := Style.palette(r.spec, toon)
	var glow := Style.resolve_layer(r.spec["layers"][0], r.spec, toon, pal)
	var core := Style.resolve_layer(r.spec["layers"][1], r.spec, toon, pal)
	T.near(float(glow.get("opacity", 1.0)), 0.8, "the glow's opacity times toon's 0.8", 0.0001)
	T.near(float(core.get("opacity", 1.0)), 1.0, "the core's is its own", 0.0001)
