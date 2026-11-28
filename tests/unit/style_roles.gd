extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Passes := preload("../../addons/maneki_vfx/runtime/passes.gd")
const Compiler := preload("../../addons/maneki_vfx/runtime/shader_compiler.gd")
const Burst := preload("../../addons/maneki_vfx/runtime/burst.gd")
const LogCatcher := preload("../lib/log_catcher.gd")


static func _style(raw: Dictionary) -> Dictionary:
	var r := Style.check(raw, "res://addons/maneki_vfx/styles/inline.json")
	T.ok(r.ok, "the inline style checks: %s" % T.show(r.errors))
	return r.style


static func test_role_lists_agree() -> void:
	var cat := Spec.catalog()
	var roles: Array = cat["roles"].keys()
	T.eq(cat["layer_common"]["role"]["options"], roles, "layer_common.role options are the roles section's keys")
	T.eq(cat["style_rules"]["forbid_roles"]["options"], roles, "style_rules.forbid_roles options")
	T.eq(cat["style_rules"]["require_roles"]["options"], roles, "style_rules.require_roles options")
	for r in roles:
		T.eq(cat["roles"][r]["type"], "role_rule", "roles.%s is a role_rule" % r)


static func test_kit_and_shape_lists_agree() -> void:
	var cat := Spec.catalog()
	var kit := []
	for k in cat["kit"]:
		if cat["kit"][k]["type"] == "kit_texture":
			kit.append(k)
	T.eq(cat["role_rule"]["texture"]["options"], kit, "role_rule.texture options are the kit's names")
	var shapes: Array = cat["layers"]["burst"]["fields"]["shape"]["options"]
	T.eq(cat["role_rule"]["shape"]["options"], shapes, "role_rule.shape options are the burst shapes")
	T.eq(cat["style_rules"]["forbid_shapes"]["options"], shapes, "style_rules.forbid_shapes options are the burst shapes")


static func test_default_kit_is_on_disk_and_current() -> void:
	for k in Spec.catalog()["kit"]:
		if Spec.catalog()["kit"][k]["type"] == "kit_texture":
			T.ok(FileAccess.file_exists(Spec.KIT_DIR.path_join(k + ".png")), "the default kit has %s.png" % k)
	var out := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://addons/maneki_vfx/tools/make_kit.gd", "--", "--check"], out, true)
	T.eq(code, 0, "make_kit.gd --check (1 = a kit image differs from what the script makes: %s)" % "".join(out).right(300))


static func test_every_pass_has_code() -> void:
	for name in Spec.catalog()["passes"]:
		var p: Dictionary = Spec._fields({}, Spec.catalog()["passes"][name]["fields"], "p", {"errors": [], "warnings": [], "cat": Spec.catalog(), "space": "3d", "palette_names": {"dark": true}, "node_types": {}, "assets": {}})
		p["pass"] = name
		if p.has("color"):
			p["color"] = [0, 0, 0, 1]
		var c := Passes.code([p], "spatial")
		T.ok(c.post != "" or c.chroma != "" or c.vertex != "" or c.pre.count("\n") > 3, "pass %s writes some code" % name)
		for part in [c.pre, c.post, c.vertex]:
			for fn in RegEx.create_from_string("mvfx_[a-z0-9_]+\\(").search_all(part):
				T.ok(Compiler.library().contains(fn.get_string().trim_suffix("(") + "("), "pass %s calls %s, which the library defines" % [name, fn.get_string()])


static func test_infer_role() -> void:
	var cases := [
		[{"type": "mesh_shell", "material": {}}, "core"],
		[{"type": "mesh_shell", "material": {"blend": "mix"}}, "smoke"],
		[{"type": "sprite", "material": {}}, "glow"],
		[{"type": "sprite", "billboard": false, "plane": "xz", "material": {}}, "ground"],
		[{"type": "sprite", "material": {"blend": "mix"}}, "smoke"],
		[{"type": "burst", "shape": "spark"}, "sparks"],
		[{"type": "burst", "shape": "smoke"}, "smoke"],
		[{"type": "burst", "blend": "mix"}, "smoke"],
		[{"type": "trail", "material": {}}, "trail"],
		[{"type": "screen_flash"}, "flash"],
		[{"type": "distortion", "material": {}}, "distortion"],
		[{"type": "beam"}, "core"],
		[{"type": "beam", "material": {"blend": "mix"}}, "core"],
		[{"type": "light"}, "light"],
		[{"type": "decal", "material": {}}, "ground"],
		[{"type": "decal", "material": {"blend": "mix"}}, "ground"],
		[{"type": "screen", "material": {}}, "flash"],
	]
	for c in cases:
		T.eq(Style.infer_role(c[0], {}), c[1], "role of %s" % JSON.stringify(c[0]))
	T.eq(Style.infer_role({"type": "burst", "rate": 10}, {"loop": true}), "ambient", "a stream in a looping effect is ambient")
	T.eq(Style.infer_role({"type": "burst", "rate": 10}, {"loop": false}), "sparks", "a stream in a one-shot effect is sparks")
	T.eq(Style.infer_role({"type": "screen", "material": {}}, {"loop": true}), "ambient", "a screen layer in a looping effect is a bed: ambient")
	T.eq(Style.role_of({"type": "burst", "role": "debris"}, {}), "debris", "a role written in the spec wins")


static func test_role_field_validates() -> void:
	var r := Fx.check(Fx.spec("3d", [Fx.sprite({"role": "smoke"})]))
	T.no_errors(r, "role smoke")
	T.eq(r.spec.layers[0].get("role"), "smoke", "the role is kept")
	var bad := Fx.check(Fx.spec("3d", [Fx.sprite({"role": "smok"})]))
	T.ok(not bad.ok and str(bad.errors).contains("did you mean \\\"smoke\\\""), "an unknown role is an error with a suggestion: %s" % T.show(bad.errors))


static func test_roles_report_marks_inferred() -> void:
	var r := Fx.check(Fx.spec("3d", [Fx.sprite({"id": "a"}), Fx.sprite({"id": "b", "role": "core"})]))
	T.eq(Style.roles_report(r.spec), "a=glow (inferred), b=core", "roles report")


static func test_untouched_layers_are_the_same_object() -> void:
	var def := {"type": "sprite", "id": "x", "material": {}}
	T.ok(is_same(Style.resolve_layer(def, {}, Style.defaults(), {}), def), "no style: the layer itself")
	var anime: Dictionary = Style.load_style("anime").style
	T.ok(Style.touches_layers(anime), "anime has role rules")
	T.ok(not Style.touches_layers(_style({"name": "plain", "edge_hardness": 0.5})), "a style of only the base fields touches no layer")


static func test_resolve_layer_applies_the_rule() -> void:
	var style := _style({"name": "t", "roles": {
		"sparks": {"scale": 2, "opacity": 0.5, "count": 0.5, "stretch": 0, "size": 3, "shape": "diamond", "blend": "mix", "emission": 2, "frame_step": 8, "edge_hardness": 1},
		"smoke": {"enabled": false},
		"glow": {"texture": "puff", "passes": false},
	}, "passes": [{"pass": "pixelate", "size": 3}]})
	var spec: Dictionary = Fx.check(Fx.spec("3d", [
		{"type": "burst", "id": "sparks", "count": 40, "stretch": 0.05, "size": [0.1, 0.2], "opacity": {"curve": [[0, 1], [1, 0]]}},
		{"type": "burst", "id": "smoke", "shape": "smoke"},
		Fx.sprite({"id": "glow", "material": {"nodes": [{"id": "t", "op": "texture", "texture": "kit:noise"}]}}),
	])).spec
	var s := Style.resolve_layer(spec.layers[0], spec, style, {})
	T.eq(s["count"], 20, "count halves")
	T.eq(s["stretch"], 0.0, "stretch 0 removes motion blur")
	T.near(s["size"], [0.3, 0.6], "size triples")
	T.eq(s["shape"], "diamond", "shape swapped")
	T.eq(s["blend"], "mix", "blend replaced")
	T.near(s["scale"], 2.0, "scale doubles")
	T.near(s["opacity"], {"curve": [[0, 0.5], [1, 0.0]]}, "an opacity curve is scaled key by key")
	T.eq(s["_role"], "sparks", "the role is recorded")
	T.eq(s["_style"]["frame_step"], 8.0, "the role's own frame_step")
	T.eq(s["_style"]["edge_hardness"], 1.0, "the role's own edge hardness")
	T.near(s["_style"]["emission_scale"], 2.0, "emission times the style's")
	T.eq(Passes.names(s["_passes"]), PackedStringArray(["pixelate"]), "the burst carries the style's passes")
	T.eq(Style.resolve_layer(spec.layers[1], spec, style, {}), {}, "a dropped role builds nothing")
	var g := Style.resolve_layer(spec.layers[2], spec, style, {})
	T.eq(g["material"]["nodes"][0]["texture"], "kit:puff", "a material's kit texture swapped")
	T.eq(g["material"]["_passes"], [], "passes false keeps the role out of the passes")
	T.eq(spec.layers[0]["count"], 40, "the spec itself is not changed")


static func test_own_passes_and_colors() -> void:
	var style := _style({"name": "t", "palette": {"dark": "#000000"}, "passes": [{"pass": "outline", "color": "$dark"}], "roles": {"glow": {"own_passes": [{"pass": "halftone"}]}}})
	var spec: Dictionary = Fx.check(Fx.spec("3d", [Fx.sprite({"id": "glow"}), {"type": "mesh_shell", "id": "core", "mesh": "quad", "material": {}}])).spec
	var pal := Style.palette(spec, style)
	T.eq(Passes.names(Style.resolve_layer(spec.layers[0], spec, style, pal)["material"]["_passes"]), PackedStringArray(["halftone"]), "the glow role draws its own passes")
	var core := Style.resolve_layer(spec.layers[1], spec, style, pal)
	T.near(core["material"]["_passes"][0]["color"], [0, 0, 0, 1], "a pass color is looked up in the palette")


static func test_pass_switches_are_not_colors() -> void:
	var pixel: Dictionary = Style.load_style("pixel_art").style
	var passes := Style.resolved_passes(pixel["_passes"], Style.palette({}, pixel))
	T.eq(passes[1]["color"], false, "the alpha-only dither keeps color false")
	T.eq(passes[2]["alpha"], false, "the color quantize keeps alpha false")
	var code: String = Passes.code(passes, "canvas").post
	T.ok(code.contains("mvfx_pc = mvfx_dither(mvfx_pc, mvfx_frag, 2.000000, 4.000000, 1.000000, 1.0, 0.0);"), "the alpha dither is written with color off: %s" % code)
	T.ok(code.contains("mvfx_pc = mvfx_dither(mvfx_pc, mvfx_frag, 6.000000, 4.000000, 0.000000, 0.0, 1.0);"), "the color quantize is written with alpha off")
	var spec: Dictionary = Fx.check(Fx.spec("2d", [{"type": "burst", "id": "b", "role": "core"}])).spec
	var d := Style.resolve_layer(spec.layers[0], spec, pixel, Style.palette(spec, pixel))
	T.eq(d["_passes"][1]["color"], false, "through resolve_layer too")


static func test_alpha_steps_and_scanlines_become_the_first_passes() -> void:
	var toon: Dictionary = Style.load_style("toon").style
	T.eq(toon["_passes"][0], {"pass": "alpha_steps", "steps": 3}, "toon's alpha_steps is its first pass")
	var cyber: Dictionary = Style.load_style("cyberpunk").style
	T.eq(cyber["_passes"][0], {"pass": "scanlines", "amount": 0.85, "spacing": 4.0, "speed": 0.0}, "cyberpunk's scanlines at spacing 4")
	var own := Style.layer_style(toon, {})
	T.eq([own["alpha_steps"], own["scanlines"]], [0, 0.0], "the layer's style zeroes their uniforms, which the passes replace")
	T.eq(toon["alpha_steps"], 3, "the style keeps the field as written")


static func test_scan_pass_matches_the_scanlines_function() -> void:
	var lib := Compiler.library()
	T.ok(lib.contains("float mvfx_scan(float a, float y, float amount, float spacing, float offset)"), "mvfx_scan exists")
	T.ok(lib.contains("0.55 + 0.45 * step(0.5, fract((y + offset) / spacing))") and lib.contains("0.55 + 0.45 * step(0.5, fract(y_pixels * 0.25))"), "both are the same formula (spacing 4 = * 0.25)")


static func test_kit_names_validate() -> void:
	var r := Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"id": "s", "op": "texture", "texture": "kit:smoke", "channel": "a"}]}}), {"type": "burst", "shape": "texture", "texture": "kit:star"}]))
	T.no_errors(r, "kit textures need no assets entry")
	T.eq(r.spec["_assets"]["kit:smoke"]["path"], Spec.KIT_DIR.path_join("smoke.png"), "the default kit's file")
	var bad := Fx.check(Fx.spec("3d", [Fx.sprite()], {"assets": {"kit:mine": Fx.texture_path()}}))
	T.ok(not bad.ok and str(bad.errors).contains("kit textures"), "a spec asset named kit:... is refused: %s" % T.show(bad.errors))


static func test_style_kit_replaces_the_default() -> void:
	var pixel: Dictionary = Style.load_style("pixel_art").style
	T.eq(pixel["kit"]["spark"]["path"], "res://addons/maneki_vfx/styles/kit/pixel_art/spark.png", "kit.folder finds spark.png")
	T.eq(pixel["kit"]["spark"]["filter"], "nearest", "kit.filter reaches each texture")
	T.ok(not pixel["kit"].has("ramp"), "a name the folder lacks keeps the default")
	var spec: Dictionary = Fx.check(Fx.spec("3d", [Fx.sprite()])).spec
	var swapped := Style.apply_kit(spec, pixel)
	T.eq(swapped["_assets"]["kit:spark"]["path"], pixel["kit"]["spark"]["path"], "the effect's kit:spark is the style's")
	T.eq(swapped["_assets"]["kit:ramp"]["path"], Spec.KIT_DIR.path_join("ramp.png"), "kit:ramp stays the default's")
	T.eq(spec["_assets"]["kit:spark"]["path"], Spec.KIT_DIR.path_join("spark.png"), "the spec itself is not changed")
	var missing := Style.check({"name": "t", "kit": {"folder": "no_such_folder"}}, "res://addons/maneki_vfx/styles/t.json")
	T.ok(not missing.ok and str(missing.errors).contains("folder not found"), "a missing kit folder is an error")


static func test_nearest_filter_reaches_the_shader() -> void:
	var spec: Dictionary = Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"id": "s", "op": "texture", "texture": "kit:spark"}]}})])).spec
	var linear := Compiler.compile(spec.layers[0].material, spec)
	T.ok(linear.code.contains("filter_linear_mipmap"), "default kit: linear")
	var near := Compiler.compile(spec.layers[0].material, Style.apply_kit(spec, Style.load_style("pixel_art").style))
	T.ok(near.code.contains("filter_nearest") and not near.code.contains("filter_linear_mipmap"), "pixel_art's kit: nearest")


static func test_material_without_passes_has_no_pass_code() -> void:
	var spec: Dictionary = Fx.check(Fx.spec("3d", [Fx.sprite({"material": {"nodes": [{"id": "g", "op": "shape", "shape": "glow"}], "alpha": "g"}})])).spec
	var m: Dictionary = spec.layers[0].material
	var with_empty := m.duplicate()
	with_empty["_passes"] = []
	T.eq(Compiler.compile(with_empty, spec).code, Compiler.compile(m, spec).code, "an empty pass list changes nothing")
	T.ok(not Compiler.compile(m, spec).code.contains("mvfx_pc"), "no pass code without passes")


static func test_material_passes_are_written_in() -> void:
	for space in ["3d", "2d"]:
		var spec: Dictionary = Fx.check(Fx.spec(space, [Fx.sprite({"material": {"nodes": [{"id": "g", "op": "shape", "shape": "glow"}], "alpha": "g", "color": "$core"}})])).spec
		var m: Dictionary = spec.layers[0].material.duplicate(true)
		m["_passes"] = [{"pass": "pixelate", "size": 4}, {"pass": "chroma_split", "offset": 2, "angle": 0}, {"pass": "dither", "levels": 4}, {"pass": "vertex_snap", "size": 6}]
		var code: String = Compiler.compile(m, spec).code
		T.ok(code.contains("uv = mvfx_pixelate(uv, mvfx_dx * mvfx_gs, mvfx_dy * mvfx_gs, mvfx_frag, 4.000000);"), "%s: pixelate moves the uv first" % space)
		T.ok(code.contains("vec4 mvfx_cr = ") and code.contains("vec4 mvfx_cb = ") and code.contains("float nr_g = ") and code.contains("float nb_g = "), "%s: the split evaluates the nodes twice more, renamed" % space)
		T.ok(code.contains("mvfx_pc = mvfx_dither(") and code.contains("mvfx_pc = mvfx_chroma_split(mvfx_pc, mvfx_cr, mvfx_cb);"), "%s: post passes on the color" % space)
		T.ok(code.contains("void vertex()") and code.contains("mvfx_snap_"), "%s: the vertex snap" % space)
		T.ok(code.find("mvfx_pixelate") < code.find("float n_g ="), "%s: UV passes run before the nodes" % space)


static func test_pass_sizes_are_game_pixels_that_scale_with_the_render() -> void:
	var spatial: Dictionary = Passes.code([{"pass": "pixelate", "size": 4}], "spatial")
	var h := Passes.design_height()
	T.ok(spatial.pre.contains("float mvfx_gs = max(VIEWPORT_SIZE.y / %s, 0.0001);" % ("%.6f" % h)), "3D: the scale is the render's height over the project's window height: %s" % spatial.pre)
	T.ok(spatial.pre.contains("vec2 mvfx_frag = FRAGCOORD.xy / mvfx_gs;"), "every screen-space pass reads game pixels")
	T.eq(spatial.varying, "", "3D needs no varying")
	var canvas: Dictionary = Passes.code([{"pass": "pixelate", "size": 4}], "canvas")
	T.ok(canvas.varying.contains("varying float mvfx_gk;") and canvas.vertex.contains("mvfx_gk = length(CANVAS_MATRIX[0].xy) * abs(SCREEN_MATRIX[0][0]);"), "2D: the canvas's scale comes from the vertex stage")
	T.ok(canvas.pre.contains("float mvfx_gs = max(mvfx_gk * 0.5 / SCREEN_PIXEL_SIZE.x, 0.0001);"), "2D: screen pixels per canvas unit")
	var snap: Dictionary = Passes.code([{"pass": "vertex_snap", "size": 6}], "spatial")
	T.ok(snap.vertex.contains("6.000000 * VIEWPORT_SIZE.y / "), "3D vertex snap scales with the render too")
	for space in ["3d", "2d"]:
		var spec: Dictionary = Fx.check(Fx.spec(space, [Fx.sprite({"material": {"nodes": [{"id": "g", "op": "shape", "shape": "glow"}], "alpha": "g", "color": "$core"}})])).spec
		var m: Dictionary = spec.layers[0].material.duplicate(true)
		m["_passes"] = [{"pass": "pixelate", "size": 3}]
		var code: String = Compiler.compile(m, spec).code
		if space == "2d":
			T.ok(code.contains("varying float mvfx_gk;") and code.find("varying float mvfx_gk;") < code.find("void vertex() {") and code.find("void vertex() {") < code.find("void fragment() {"), "2D material: the varying, then vertex(), then fragment()")
		else:
			T.ok(not code.contains("mvfx_gk"), "3D material: no varying")


static func test_pixel_outline_reads_the_shape_around_each_pixel() -> void:
	var outline := {"pass": "outline", "pixels": 2, "threshold": 0.5, "color": [0.1, 0.2, 0.2, 1.0]}
	var c: Dictionary = Passes.code([outline], "spatial")
	T.eq(c.rings, [2.0], "one ring of 2 game pixels")
	T.ok(c.post.contains("mvfx_pc = mvfx_outline_px(mvfx_pc, mvfx_cov, mvfx_near0, 0.500000, vec4(0.100000, 0.200000, 0.200000, 1.000000), mvfx_fade, fwidth(mvfx_cov), fwidth(mvfx_near0));"), "the pixel outline call: %s" % c.post)
	T.ok(Passes.code([{"pass": "outline", "pixels": 0}], "spatial").rings.is_empty(), "pixels 0 keeps the alpha-band line")
	for space in ["3d", "2d"]:
		var spec: Dictionary = Fx.check(Fx.spec(space, [Fx.sprite({"material": {"nodes": [{"id": "g", "op": "shape", "shape": "circle"}], "alpha": "g", "color": "$core"}})])).spec
		var m: Dictionary = spec.layers[0].material.duplicate(true)
		m["_passes"] = [{"pass": "pixelate", "size": 2}, outline]
		var code: String = Compiler.compile(m, spec).code
		T.ok(code.contains("float mvfx_fade = u_opacity") and code.contains("float mvfx_cov = clamp("), "%s: the shape and its fade are read apart" % space)
		var copies := 0
		for j in 8:
			if code.contains("float no0_%d_g = " % j) and code.contains("float mvfx_cvo0_%d = " % j):
				copies += 1
		T.eq(copies, 8, "%s: the nodes are read again at eight points round the pixel" % space)
		T.ok(code.contains("float mvfx_near0 = max("), "%s: the largest of the eight is the shape nearby" % space)
		var burst := Passes.inject_burst(Burst.shader_code(space, "mix"), [outline], space, false)
		T.ok(burst.contains("float mvfx_fade = texture(u_ramp") and burst.contains("float mvfx_cov = clamp(c.a / max(mvfx_fade, 0.0001), 0.0, 1.0);"), "%s burst: the particle's fade is read apart from its shape" % space)
		T.eq(burst.count("mvfx_particle_color(mvfx_uv + (mvfx_dx"), 8, "%s burst: eight more reads of the particle" % space)


static func test_distortion_gets_no_passes() -> void:
	var spec: Dictionary = Fx.check(Fx.spec("3d", [{"type": "distortion", "material": {}}])).spec
	var m: Dictionary = spec.layers[0].material.duplicate(true)
	m["_passes"] = [{"pass": "pixelate", "size": 4}]
	T.ok(not Compiler.compile(m, spec, {"mode": "distortion"}).code.contains("uv = mvfx_pixelate("), "a distortion is left alone")


static func test_burst_passes_are_written_in() -> void:
	for space in ["3d", "2d"]:
		var src := Burst.shader_code(space, "add")
		T.ok(src.contains("\tvec4 c = mvfx_particle_color(UV, FRAGCOORD.xy);\n"), "%s: the burst shader has the line passes hook onto" % space)
		var code := Passes.inject_burst(src, [{"pass": "pixelate", "size": 4}, {"pass": "chroma_split", "offset": 1}, {"pass": "outline", "color": [0, 0, 0, 1]}, {"pass": "vertex_snap", "size": 4}], space, true)
		T.ok(code.contains("mvfx_particle_color(mvfx_uv, mvfx_frag)") and code.contains("mvfx_particle_color(mvfx_uv + mvfx_off, mvfx_frag)"), "%s: the color is read at the moved uv, and shifted for the split" % space)
		T.ok(code.contains("mvfx_pc = mvfx_outline(") and code.contains("c = mvfx_pc;"), "%s: post passes" % space)
		T.ok(code.contains("filter_nearest"), "%s: nearest texture" % space)
		var vstart := code.find("void vertex() {")
		T.ok(code.find("mvfx_snap_", vstart) > vstart and code.find("mvfx_snap_", vstart) < code.find("void fragment()"), "%s: the snap is in vertex()" % space)
	T.eq(Passes.inject_burst("shader_type spatial;", [{"pass": "pixelate"}], "3d", false), "", "no hook line: nothing")


static func test_role_frame_step_steps_that_role_only() -> void:
	var style := _style({"name": "t", "roles": {"smoke": {"frame_step": 4}}})
	var p := Fx.player_from_dict(Fx.spec("3d", [
		Fx.sprite({"id": "core", "material": {"color": "$core"}}),
		Fx.sprite({"id": "puff", "role": "smoke", "material": {"color": "$core"}}),
	]), style)
	if p == null:
		return
	p.seek(0.3)
	var core_t: float = Fx.layer_material(Fx.layer_by_id(p, "core")).get_shader_parameter("u_time")
	var puff_t: float = Fx.layer_material(Fx.layer_by_id(p, "puff")).get_shader_parameter("u_time")
	T.near(core_t, 0.3, "the core runs smooth")
	T.near(puff_t, 0.375, "the smoke shows the middle of its quarter-second drawing")
	p.free()


static func test_dropped_role_builds_no_layer() -> void:
	var style := _style({"name": "t", "roles": {"distortion": {"enabled": false}}})
	var p := Fx.player_from_dict(Fx.spec("3d", [Fx.sprite({"id": "a"}), {"type": "distortion", "id": "bend", "material": {}}]), style)
	if p == null:
		return
	T.eq(p.core.layers.size(), 1, "the distortion is dropped")
	T.ok(Fx.layer_by_id(p, "bend") == null, "no layer named bend")
	p.free()


static func test_every_style_builds_passes_into_bursts() -> void:
	for name in Style.builtin_names():
		var style: Dictionary = Style.load_style(name).style
		if style["_passes"].is_empty():
			continue
		var p := Fx.player_from_dict(Fx.spec("3d", [{"type": "burst", "id": "b", "role": "core"}]), style)
		if p == null:
			continue
		var code: String = Fx.layer_material(Fx.layer_by_id(p, "b")).shader.code
		T.ok(code.contains("mvfx_pc"), "%s: its passes reach a burst's shader" % name)
		p.free()


static func test_examples_carry_roles() -> void:
	var dirs := ["res://addons/maneki_vfx/examples"]
	for name in Style.builtin_names():
		dirs.append("res://addons/maneki_vfx/examples/styles/" + name)
	for d in dirs:
		var dir := DirAccess.open(d)
		if dir == null:
			continue
		for f in dir.get_files():
			if not f.ends_with(".vfx.json"):
				continue
			var raw = JSON.parse_string(FileAccess.get_file_as_string(d.path_join(f)))
			for l in raw.get("layers", []):
				T.ok(l.get("role") is String, "%s: layer \"%s\" names its role" % [f, l.get("id", "?")])


static func test_a_style_never_drops_every_layer() -> void:
	var spec := {"space": "3d", "layers": [
		{"type": "sprite", "role": "smoke", "material": {}},
		{"type": "sprite", "role": "smoke", "material": {}, "enabled": false},
	]}
	var style := Style.defaults()
	style["roles"] = {"smoke": {"enabled": false, "opacity": 0.5}}
	T.ok(Style.drops_everything(spec, style), "an effect that is all smoke, under a style with no smoke")
	T.eq(Style.resolve_layer(spec.layers[0], spec, style, {}), {}, "the rule alone still drops the layer")
	var kept := Style.resolve_layer(spec.layers[0], spec, style, {}, true)
	T.eq(kept.get("_role", ""), "smoke", "kept when dropping would leave nothing")
	spec.layers.append({"type": "sprite", "role": "core", "material": {}})
	T.ok(not Style.drops_everything(spec, style), "one layer of another role is enough to drop the smoke")
	T.ok(not Style.drops_everything(spec, Style.defaults()), "a style with no role rules drops nothing")


static func test_passes_with_nowhere_to_go_warn_and_leave_the_shader_as_it_was() -> void:
	var spec: Dictionary = Fx.check(Fx.spec("3d", [Fx.sprite()])).spec
	var c := Compiler.compile(spec.layers[0].material, spec)
	var passes := [{"pass": "outline", "width": 1.0, "color": [0.0, 0.0, 0.0, 1.0], "threshold": 0.1}]
	var log = LogCatcher.start()
	var plain := Compiler.with_passes(c.code, passes, "3d", c.body, c.color, c.alpha)
	var broken: String = c.code.replace("\tALPHA = a;\n", "\tALPHA = a * 1.0;\n")
	var unchanged := Compiler.with_passes(broken, passes, "3d", c.body, c.color, c.alpha)
	log.stop()
	T.ok(plain != c.code, "a shader with both hooks takes the passes")
	T.eq(unchanged, broken, "a shader missing a hook is left as it was")
	T.eq(log.warnings.size(), 1, "with one warning (%s)" % T.show(log.warnings))
	T.ok(log.warnings.size() == 1 and log.warnings[0].contains("ALBEDO = col.rgb * u_emission;"), "naming the line it looked for")
