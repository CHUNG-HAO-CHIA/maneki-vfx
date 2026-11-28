extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Lint := preload("../../addons/maneki_vfx/runtime/lint.gd")


static func _style(raw: Dictionary) -> Dictionary:
	var r := Style.check(raw, "res://addons/maneki_vfx/styles/t.json")
	T.ok(r.ok, "the inline style checks: %s" % T.show(r.errors))
	return r.style


static func _spec(blend: String = "mix") -> Dictionary:
	var r := Fx.check(Fx.spec("2d", [
		{"type": "sprite", "id": "petal", "role": "core", "life": 0.4, "material": {"blend": blend, "color": "$primary", "nodes": [{"id": "d", "op": "shape", "shape": "circle", "softness": 0.2}], "alpha": "d"}},
		{"type": "burst", "id": "sparks", "role": "sparks", "count": 8, "blend": blend},
	], {"duration": 0.5}))
	T.no_errors(r, "outline spec")
	return r.spec


static func _outline_lines(spec: Dictionary, style: Dictionary) -> Array:
	return Lint.style_rules(spec, style).filter(func(w): return str(w).contains("outline pass"))


static func test_a_band_outline_on_hard_edges_is_reported() -> void:
	var style := _style({"name": "t", "edge_hardness": 1.0, "blend": "mix", "passes": [{"pass": "outline", "width": 0.2, "color": "$dark"}]})
	var lines := _outline_lines(_spec(), style)
	T.eq(lines.size(), 2, "both layers: %s" % T.show(lines))
	T.ok(" ".join(lines).contains("edge_hardness 1") and " ".join(lines).contains("\"pixels\""), "it names the hardness and the fix: %s" % T.show(lines))
	var soft := _style({"name": "t", "edge_hardness": 0.4, "blend": "mix", "passes": [{"pass": "outline", "width": 0.2, "color": "$dark"}]})
	T.eq(_outline_lines(_spec(), soft).size(), 0, "a soft edge draws the band: no warning")
	var pixel := _style({"name": "t", "edge_hardness": 1.0, "blend": "mix", "passes": [{"pass": "outline", "pixels": 2, "color": "$dark"}]})
	T.eq(_outline_lines(_spec(), pixel).size(), 0, "a pixel outline works on hard edges: no warning")
	var role_soft := _style({"name": "t", "edge_hardness": 1.0, "blend": "mix", "roles": {"sparks": {"edge_hardness": 0.3}}, "passes": [{"pass": "outline", "width": 0.2, "color": "$dark"}]})
	T.eq(_outline_lines(_spec(), role_soft).size(), 1, "a role's own hardness counts: only the core is reported")
	var off := _style({"name": "t", "edge_hardness": 1.0, "blend": "mix", "roles": {"core": {"passes": false}, "sparks": {"passes": false}}, "passes": [{"pass": "outline", "width": 0.2, "color": "$dark"}]})
	T.eq(_outline_lines(_spec(), off).size(), 0, "roles left out of the passes are not reported")


static func test_a_dark_outline_drawn_with_add_is_reported() -> void:
	var style := _style({"name": "t", "passes": [{"pass": "outline", "pixels": 2, "color": "#102020"}]})
	var lines := _outline_lines(_spec("add"), style)
	T.eq(lines.size(), 2, "two add layers: %s" % T.show(lines))
	T.ok(" ".join(lines).contains("\"mix\""), "it says to use mix")
	T.eq(_outline_lines(_spec("mix"), style).size(), 0, "mix layers show the line")
	var light := _style({"name": "t", "passes": [{"pass": "outline", "pixels": 2, "color": "#ffffff"}]})
	T.eq(_outline_lines(_spec("add"), light).size(), 0, "a light line shows with add")


static func test_the_built_in_outline_styles_stay_quiet() -> void:
	for name in ["ink", "storybook"]:
		var loaded := Style.load_style(name)
		T.ok(loaded.ok, "%s loads" % name)
		var r := Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"blend": "mix", "color": "$core", "nodes": [{"id": "d", "op": "shape", "shape": "circle", "softness": 0.2}], "alpha": "d"}})]))
		T.eq(_outline_lines(r.spec, loaded.style).size(), 0, "%s draws its band outline on soft edges with mix" % name)
