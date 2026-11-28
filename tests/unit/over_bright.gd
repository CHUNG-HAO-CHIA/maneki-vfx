extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Lint := preload("../../addons/maneki_vfx/runtime/lint.gd")
const Compiler := preload("../../addons/maneki_vfx/runtime/shader_compiler.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")


static func _code(space: String, material: Dictionary, options: Dictionary = {}) -> String:
	var raw := Fx.spec(space, [Fx.sprite({"material": material})])
	var r := Fx.check(raw)
	T.no_errors(r, "the material")
	return Compiler.compile(r.spec.layers[0].material, r.spec, options).code


static func test_without_the_fields_the_shaders_are_unchanged() -> void:
	for space in ["3d", "2d"]:
		var plain := _code(space, {"color": "$primary", "emission": 2})
		var zero := _code(space, {"color": "$primary", "emission": 2, "backing": 0, "keep_hue": false})
		T.eq(zero, plain, "%s: backing 0 and keep_hue false write the same shader" % space)
		T.ok(plain.contains("blend_add") and not plain.contains("premul") and not plain.contains("max(1.0, max("), "%s: plain add" % space)
	T.eq(Burst.shader_code("3d", "add", {"backing": 0.0, "keep_hue": false}), Burst.shader_code("3d", "add"), "a burst's shader too")


static func test_backing_premultiplies_and_darkens_by_alpha() -> void:
	var code := _code("3d", {"color": "$primary", "emission": 2, "backing": 0.8})
	T.ok(code.contains("blend_premul_alpha") and not code.contains("blend_add"), "3D: premultiplied alpha")
	T.ok(code.contains("\tALBEDO = col.rgb * u_emission;\n\tALPHA = a;\n\tALBEDO *= ALPHA;\n\tALPHA *= 0.800000;\n"), "3D: the light is premultiplied, and the background is kept by 1 - 0.8 x alpha")
	var code2 := _code("2d", {"color": "$primary", "emission": 2, "backing": 1})
	T.ok(code2.contains("blend_premul_alpha") and code2.contains("COLOR = vec4(rgb * a, a * 1.000000);"), "2D too")
	var mixed := _code("3d", {"color": "$primary", "blend": "mix", "backing": 1})
	T.ok(mixed.contains("blend_mix") and not mixed.contains("premul"), "mix already covers what is behind: backing does nothing there")
	var r := Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"color": "$primary", "backing": 1}})]))
	var m: Dictionary = r.spec.layers[0].material.duplicate(true)
	m["_passes"] = [{"pass": "grain"}, {"pass": "chroma_split"}]
	var styled: String = Compiler.compile(m, r.spec).code
	T.ok(styled.contains("mvfx_pc") and styled.contains("\tALBEDO = mvfx_pc.rgb;\n\tALPHA = mvfx_pc.a;\n\tALBEDO *= ALPHA;\n"), "a style's passes still apply under it")


static func test_keep_hue_limits_the_brightest_channel() -> void:
	var code := _code("3d", {"color": [3, 1.2, 0.3], "blend": "mix", "keep_hue": true})
	T.ok(code.contains("\tALBEDO /= max(1.0, max(ALBEDO.r, max(ALBEDO.g, ALBEDO.b)));\n"), "3D: divided by its brightest channel above 1")
	var code2 := _code("2d", {"color": [3, 1.2, 0.3], "keep_hue": true})
	T.ok(code2.find("rgb /= max(1.0,") < code2.find("u_to_srgb);"), "2D: before the sRGB conversion, in linear")
	var c := Color(3, 1.2, 0.3)
	var m: float = maxf(1.0, maxf(c.r, maxf(c.g, c.b)))
	T.near(Color(c.r / m, c.g / m, c.b / m), Color(1, 0.4, 0.1), "[3, 1.2, 0.3] draws as [1, 0.4, 0.1], its own orange")


static func test_bursts_take_both() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [{"type": "burst", "id": "b", "backing": 0.7, "keep_hue": true}]))
	if p == null:
		return
	var code: String = Fx.layer_by_id(p, "b").material.shader.code
	T.ok(code.contains("blend_premul_alpha"), "a burst with backing premultiplies")
	T.ok(code.contains("\tALBEDO = c.rgb;\n\tALPHA = c.a;\n\tALBEDO /= max(1.0,") and code.contains("\tALPHA *= 0.700000;\n"), "and keeps its hue")
	var code2 := Burst.shader_code("2d", "add", {"backing": 0.5, "keep_hue": true})
	T.ok(code2.contains("c.rgb /= max(1.0,") and code2.contains("COLOR = vec4(rgb * c.a, c.a * 0.500000);"), "2D bursts too")


static func test_the_lint_predicts_a_wash_out() -> void:
	var stack := [
		{"type": "beam", "id": "outer", "from": [-1, 0, 0], "to": [1, 0, 0], "opacity": {"curve": [[0, 1], [1, 0]]}, "material": {"color": "$secondary", "emission": 1.8}},
		{"type": "beam", "id": "glow", "from": [-1, 0, 0], "to": [1, 0, 0], "material": {"color": "$primary", "emission": 2.6}},
		{"type": "beam", "id": "core", "from": [-1, 0, 0], "to": [1, 0, 0], "material": {"color": "$core", "emission": 4}},
	]
	var dark := Fx.check(Fx.spec("3d", stack.duplicate(true)))
	T.eq(Lint.lint(dark.spec).filter(func(w): return str(w).begins_with("Color: the effect is drawn over a bright")), [], "on the dark stage, no warning")
	var bright := Fx.check(Fx.spec("3d", stack.duplicate(true), {"preview": {"background": "#c8d8ee"}}))
	var w := Lint.lint(bright.spec).filter(func(x): return str(x).begins_with("Color: the effect is drawn over a bright"))
	T.eq(w.size(), 1, "over a bright sky, one warning (%s)" % T.show(Lint.lint(bright.spec)))
	if w.size() == 1:
		T.ok(str(w[0]).contains("layers[0] (\"outer\"), layers[1] (\"glow\") add light with no backing") and not str(w[0]).contains("\"core\""), "it names the colored layers, not the white core: %s" % w[0])
		T.ok(str(w[0]).contains("\"backing\" 0.6 to 1") and str(w[0]).contains("\"keep_hue\": true"), "and says what to do")
	var fixed := stack.duplicate(true)
	for i in 2:
		fixed[i]["material"]["backing"] = 1
	var ok := Fx.check(Fx.spec("3d", fixed, {"preview": {"background": "#c8d8ee"}}))
	T.eq(Lint.lint(ok.spec).filter(func(x): return str(x).begins_with("Color: the effect is drawn over a bright")), [], "with backing, none")
	var heavy := []
	for i in 6:
		heavy.append({"type": "beam", "id": "b%d" % i, "from": "a", "to": "b", "material": {"color": "$primary", "emission": 2}})
	var many := Fx.check(Fx.spec("3d", heavy, {"points": {"a": [0, 0, 0], "b": [2, 0, 0]}}))
	var h := Lint.lint(many.spec).filter(func(x): return str(x).begins_with("Color: 6 beams add their light on the same ends at once"))
	T.eq(h.size(), 1, "six stacked beams warn even on the dark stage (%s)" % T.show(Lint.lint(many.spec)))
