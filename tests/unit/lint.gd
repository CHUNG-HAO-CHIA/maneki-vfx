extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Lint := preload("../../addons/maneki_vfx/runtime/lint.gd")


static func _clean() -> Dictionary:
	return Fx.spec("3d", [
		{"type": "sprite", "id": "core", "life": 0.3, "opacity": {"curve": [[0, 1], [1, 0]]}, "material": {"color": "$core", "emission": 3}},
		{"type": "burst", "id": "sparks", "start": 0.05},
	], {"duration": 0.5})


static func _lints(raw: Dictionary) -> Array:
	var r := Fx.check(raw)
	if not T.no_errors(r, "lint spec"):
		return []
	return Lint.lint(r.spec)


static func _only(raw: Dictionary, prefix: String, phrase: String, what: String) -> void:
	var out := _lints(raw)
	T.ok(out.size() == 1 and str(out[0]).begins_with(prefix) and str(out[0]).contains(phrase), "%s: expected one lint \"%s ...%s...\", got %s" % [what, prefix, phrase, T.show(out)])


static func test_clean_spec_has_no_lints() -> void:
	T.eq(_lints(_clean()), [], "the clean spec")


static func test_one_layer() -> void:
	var raw := _clean()
	raw["layers"] = [raw["layers"][0]]
	_only(raw, "Layering:", "the effect has one layer", "one layer")


static func test_nothing_blooms() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["emission"] = 0.5
	raw["layers"][1]["emission"] = 0.4
	_only(raw, "Color:", "nothing gets brighter than glow.threshold (1), so nothing blooms. The brightest, layers[0] (\"core\"), peaks at 0.5", "no glow")


static func test_nothing_dissipates() -> void:
	var raw := _clean()
	raw["layers"][0].erase("opacity")
	raw["layers"][1]["alpha_over_life"] = [[0, 1], [1, 1]]
	raw["layers"][1]["size_over_life"] = [[0, 1], [1, 1]]
	_only(raw, "Anatomy:", "nothing changes intensity over its life", "constant intensity")


static func test_a_fade_in_and_out_changes_intensity() -> void:
	var raw := _clean()
	raw["layers"][0].erase("opacity")
	raw["layers"][1]["alpha_over_life"] = [[0, 0], [0.5, 1], [1, 0]]
	raw["layers"][1]["size_over_life"] = [[0, 1], [1, 1]]
	T.eq(_lints(raw), [], "alpha 0 -> 1 -> 0 over life changes intensity")
	raw["layers"][1]["alpha_over_life"] = [[0, 1], [0.5, 1], [1, 1]]
	_only(raw, "Anatomy:", "nothing changes intensity over its life", "three keys of one value do not")


static func test_an_all_mix_effect_is_not_asked_to_bloom() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["emission"] = 0.5
	raw["layers"][0]["material"]["blend"] = "mix"
	raw["layers"][1]["emission"] = 0.4
	raw["layers"][1]["blend"] = "mix"
	T.eq(_lints(raw), [], "every layer blends mix")
	raw["layers"].append({"type": "distortion", "id": "haze", "start": 0.05, "material": {}})
	T.eq(_lints(raw), [], "a distortion gives off no light either")
	raw["layers"][1]["blend"] = "add"
	_only(raw, "Color:", "nothing gets brighter than glow.threshold (1), so nothing blooms. The brightest, layers[0] (\"core\"), peaks at 0.5", "one additive layer: it should bloom")
	raw["glow"] = {"intensity": 0}
	T.eq(_lints(raw), [], "the effect turned its glow off")


static func test_color_random_counts_in_a_bursts_brightness() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["emission"] = 0.5
	raw["layers"][1]["emission"] = 0.8
	raw["layers"][1]["color"] = "#ffffff"
	raw["layers"][1]["color_random"] = [[0, [3, 2.4, 1.6]], [1, "$core"]]
	T.eq(_lints(raw), [], "a white burst at emission 0.8 with an HDR pick of 3 peaks at 2.4")
	raw["layers"][1]["emission"] = 2
	raw["layers"][1]["color_random"] = [[0, "#404040"], [1, "#303030"]]
	_only(raw, "Color:", "The brightest, layers[0] (\"core\"), peaks at 0.5", "a dark pick keeps emission 2 under the threshold")


static func test_nothing_staggered() -> void:
	var raw := _clean()
	raw["layers"][0].erase("life")
	raw["layers"][1]["start"] = 0.0
	_only(raw, "Timing:", "every layer starts at 0 and runs to the end", "no stagger")


static func test_hex_only_colors() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["color"] = "#ffffff"
	raw["layers"][1]["color"] = "#ff8800"
	_only(raw, "Style:", "every color is a hex literal and none is a palette name", "hex only")


static func test_long_one_shot() -> void:
	var raw := _clean()
	raw["duration"] = 4.0
	_only(raw, "Timing:", "a one-shot effect of 4 s is long", "long one-shot")
	raw["loop"] = true
	T.eq(_lints(raw), [], "a loop of 4 s is not long")


static func test_long_because_particles_outlive_the_duration() -> void:
	var raw := _clean()
	raw["duration"] = 2.9
	raw["layers"][1]["start"] = 2.5
	raw["layers"][1]["lifetime"] = [0.5, 1.0]
	_only(raw, "Timing:", "this one-shot effect plays for 3.5 s (duration 2.9 s, then its last particles die at 3.5 s)", "particles past 3 s")


static func test_hit_stop_without_shake_or_flash() -> void:
	var raw := _clean()
	raw["events"] = [{"type": "hit_stop", "at": 0.1}]
	_only(raw, "Impact:", "events[0] is a hit_stop at 0.1 s with no shake event or screen_flash layer (other than a dim) within 0.1 s of it", "lone hit_stop")
	raw["layers"].append({"type": "screen_flash", "id": "dim", "mode": "dim", "start": 0.1, "life": 0.2})
	_only(raw, "Impact:", "events[0] is a hit_stop at 0.1 s", "a dim does not sell a hit")
	raw["events"].append({"type": "shake", "at": 0.15})
	T.eq(_lints(raw), [], "a shake within 0.1 s sells the hold")


static func test_impact_frame_without_hit_stop() -> void:
	var raw := _clean()
	raw["layers"].append({"type": "screen_flash", "id": "frame", "mode": "impact", "start": 0.1, "life": 0.03})
	_only(raw, "Impact:", "layers[2] (\"frame\") is an impact screen_flash at 0.1 s with no hit_stop within 0.1 s", "impact frame alone")
	raw["layers"][2]["mode"] = "invert"
	_only(raw, "Impact:", "is an invert screen_flash at 0.1 s with no hit_stop", "invert frame alone")
	raw["layers"][2]["mode"] = "flash"
	T.eq(_lints(raw), [], "a plain flash needs no hit_stop")
	raw["layers"][2]["mode"] = "impact"
	raw["events"] = [{"type": "hit_stop", "at": 0.135, "duration": 0.05}]
	T.eq(_lints(raw), [], "an impact frame that ends as a hold within 0.1 s begins is paired and not held")


static func test_following_the_impact_fix_leaves_no_lint() -> void:
	var raw := _clean()
	raw["layers"].append({"type": "screen_flash", "id": "frame", "mode": "impact", "start": 0.1, "life": 0.03})
	raw["events"] = [{"type": "hit_stop", "at": 0.1, "duration": 0.05}]
	T.eq(_lints(raw), [], "the impact frame with the hit_stop the impact lint asks for")


static func test_alpha_reads_a_color_node() -> void:
	var raw := _clean()
	raw["layers"][0]["material"]["nodes"] = [{"op": "noise", "id": "n"}, {"op": "gradient_map", "id": "g", "in": "n", "gradient": [[0, "$dark"], [1, "$core"]]}]
	raw["layers"][0]["material"]["alpha"] = "g"
	_only(raw, "Alpha:", "layers[0] (\"core\") has material.alpha \"g\", a node that outputs a color, so alpha reads its red channel. Point alpha at a node that outputs a number (for this gradient_map, the node in its \"in\": \"n\"), or name one channel such as \"g.a\".", "color node as alpha")
	raw["layers"][0]["material"]["alpha"] = "g.a"
	T.eq(_lints(raw), [], "one channel of it is fine")
	raw["layers"][0]["material"].erase("alpha")
	T.eq(_lints(raw), [], "the default alpha (the last number node) is fine")


static func test_flash_shorter_than_a_frame() -> void:
	var raw := _clean()
	raw["layers"].append({"type": "screen_flash", "id": "blink", "mode": "flash", "start": 0.2, "life": 0.01})
	_only(raw, "Impact:", "layers[2] (\"blink\") is a screen_flash that lasts 0.01 s, under one frame at 60 fps", "a flash under a frame")
	raw["layers"][2]["life"] = 0.017
	T.eq(_lints(raw), [], "one frame is enough")


static func test_flash_on_when_a_hold_begins() -> void:
	var raw := _clean()
	raw["layers"].append({"type": "screen_flash", "id": "flash", "mode": "flash", "start": 0.05, "life": 0.1})
	raw["events"] = [{"type": "hit_stop", "at": 0.1, "duration": 0.06}, {"type": "shake", "at": 0.1}]
	_only(raw, "Impact:", "layers[2] (\"flash\"), a flash screen_flash from 0.05 to 0.15 s, is on when events[0]'s hit_stop holds the effect at 0.1 s, so it stays on for the whole 0.06 s hold", "a flash across a hold")
	raw["layers"][2]["life"] = 0.05
	_only(raw, "Impact:", "from 0.05 to 0.1 s, is on when events[0]'s hit_stop holds", "a flash that ends as the hold begins, still on")
	raw["layers"][2]["amount"] = {"curve": [[0, 1], [1, 0]]}
	T.eq(_lints(raw), [], "a flash that has faded out when the hold begins")
	raw["layers"][2] = {"type": "screen_flash", "id": "dim", "mode": "dim", "start": 0.05, "life": 0.3}
	T.eq(_lints(raw), [], "a dim across a hold is not held on screen")


static func test_lint_fixtures_get_what_they_expect() -> void:
	var dir := DirAccess.open("res://tests/fixtures/lint")
	if not T.ok(dir != null, "tests/fixtures/lint exists"):
		return
	var files := Array(dir.get_files()).filter(func(f): return f.ends_with(".vfx.json"))
	files.sort()
	T.ok(files.size() >= 10, "found the lint fixtures (%d)" % files.size())
	for f in files:
		var path: String = "res://tests/fixtures/lint/" + f
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		var comment := str(parsed.get("comment", "")) if parsed is Dictionary else ""
		var at := comment.find("expect lint:")
		if not T.ok(at >= 0, "%s says what it expects (\"expect lint: ...\" in its comment)" % f):
			continue
		var want := comment.substr(at + "expect lint:".length()).strip_edges()
		var r := Fx.Spec.load_file(path)
		if not T.no_errors(r, f):
			continue
		var got: Array = r.warnings + Lint.lint(r.spec)
		if want == "none":
			T.eq(got, [], "%s expects no warning" % f)
		else:
			T.ok(got.size() == 1 and str(got[0]).begins_with(want), "%s expects one warning starting \"%s\", got %s" % [f, want, T.show(got)])


static func _loop() -> Dictionary:
	return Fx.spec("3d", [
		{"type": "sprite", "id": "glow", "opacity": {"curve": [[0, 0.4], [0.5, 1], [1, 0.4]]}, "material": {"color": "$core", "emission": 3}},
		{"type": "burst", "id": "motes", "rate": 20, "prewarm": true},
	], {"duration": 2.0, "loop": true})


static func test_loop_without_a_seam_has_no_lints() -> void:
	T.eq(_lints(_loop()), [], "the looping spec")


static func test_loop_seam() -> void:
	var raw := _loop()
	raw["layers"][0]["opacity"] = {"curve": [[0, 0], [1, 1]]}
	_only(raw, "Loops:", "layers[0] (\"glow\").opacity is 0 when the loop starts and 1 when it ends, so it jumps at every wrap (every 2 s). End the curve on the value it starts with (a last key [1, 0])", "opacity 0 -> 1")
	raw = _loop()
	raw["layers"][0]["material"]["emission"] = {"curve": [[0, 3], [0.5, 4], [1, 2]]}
	_only(raw, "Loops:", "layers[0] (\"glow\").material.emission is 3 when the loop starts and 2 when it ends", "emission")
	raw = _loop()
	raw["layers"][0]["scale"] = {"curve": [[0, [1, 1, 1]], [1, [1, 2, 1]]]}
	_only(raw, "Loops:", ".scale is [1, 1, 1] when the loop starts and [1, 2, 1] when it ends", "a vector")
	raw = _loop()
	raw["layers"][0]["material"]["color"] = {"curve": [[0, "$core"], [1, "$primary"]]}
	_only(raw, "Loops:", ".material.color is \"$core\" when the loop starts and \"$primary\" when it ends", "a color, as written")
	raw = _loop()
	raw["layers"][0]["material"]["nodes"] = [{"id": "m", "op": "mask", "start": {"curve": [[0, 0], [1, 0.5]]}}]
	raw["layers"][0]["material"]["alpha"] = "m"
	_only(raw, "Loops:", ".material.nodes[0].start is 0 when the loop starts and 0.5 when it ends", "a node's value")


static func test_loop_seam_only_where_it_jumps() -> void:
	var cases := {
		"a curve that ends where it starts": {"opacity": {"curve": [[0, 1], [0.5, 0.2], [1, 1]]}},
		"a turn of 360 degrees": {"rotation": {"curve": [[0, [0, 0, 0]], [1, [0, 360, 0]]]}},
		"a uv turn of two whole turns": {"material": {"color": "$core", "emission": 3, "nodes": [{"id": "t", "op": "uv_transform", "rotate": {"curve": [[0, 0], [1, -720]]}}]}},
		"one color written two ways": {"material": {"color": {"curve": [[0, "#ffffff"], [1, [1, 1, 1]]]}, "emission": 3}},
		"a layer that starts later": {"start": 0.5, "opacity": {"curve": [[0, 0], [1, 1]]}},
		"a layer that ends sooner": {"life": 1.5, "opacity": {"curve": [[0, 0], [1, 1]]}},
	}
	for what in cases:
		var raw := _loop()
		raw["layers"][0].merge(cases[what], true)
		T.eq(_lints(raw), [], what)
	var once := _loop()
	once.erase("loop")
	once["layers"][0]["opacity"] = {"curve": [[0, 0], [1, 1]]}
	once["layers"][1].erase("prewarm")
	T.eq(_lints(once).filter(func(w): return str(w).begins_with("Loops:")), [], "a one-shot effect has no wrap")


static func test_loop_seam_with_a_life_longer_than_the_loop() -> void:
	var raw := _loop()
	raw["layers"][0]["life"] = 4.0
	raw["layers"][0]["opacity"] = {"curve": [[0, 0.2], [0.5, 1], [1, 0.2]]}
	_only(raw, "Loops:", ".opacity is 0.2 when the loop starts and 1 when it ends, so it jumps at every wrap (every 2 s). Its life (4 s) is longer than the loop, which ends 0.5 of the way along the curve", "life 4 s in a 2 s loop")
