extends RefCounted

const T := preload("../lib/t.gd")
const Sheet := preload("../../addons/maneki_vfx/tools/reference_sheet.gd")
const PixelFont := preload("../../addons/maneki_vfx/tools/pixel_font.gd")
const Reader := preload("../../addons/maneki_vfx/tools/clip_reader.gd")


static func test_spread_frames_run_from_the_window_start_to_its_end_through_the_hit() -> void:
	var f := Sheet.choose_frames(10, 54, 24, 8, "spread", 0, 71)
	T.eq(f.size(), 8, "eight tiles")
	T.eq(f[0], 10, "the first is the window's first frame")
	T.eq(f[-1], 54, "the last is its last frame")
	T.ok(f.has(24), "the hit is one of them")
	var sorted := f.duplicate()
	sorted.sort()
	T.eq(f, sorted, "in order")
	var before := f.filter(func(i): return i < 24).size()
	T.eq(before, 2, "split by length: 14 frames before the hit, 30 after, so 2 tiles before and 5 after")
	var at_start := Sheet.choose_frames(10, 54, 10, 6, "spread", 0, 71)
	T.eq(at_start[0], 10, "a hit on the first frame starts the row")
	T.eq(at_start.size(), 6, "and the rest come after it")


static func test_a_short_window_shows_the_empty_frames_around_it() -> void:
	var f := Sheet.choose_frames(20, 23, 21, 8, "spread", 0, 40)
	T.eq(f, [18, 19, 20, 21, 22, 23, 24, 25], "four window frames, padded to eight from the frames around, after first")
	var tight := Sheet.choose_frames(1, 3, 2, 8, "spread", 0, 4)
	T.eq(tight, [0, 1, 2, 3, 4], "no more frames than the shot has")


static func test_consecutive_frames_start_two_before_the_hit() -> void:
	T.eq(Sheet.choose_frames(10, 54, 24, 6, "consecutive", 0, 71), [22, 23, 24, 25, 26, 27], "from two before the hit")
	T.eq(Sheet.choose_frames(1, 54, 1, 4, "consecutive", 0, 71), [0, 1, 2, 3], "not before the shot")
	T.eq(Sheet.choose_frames(10, 70, 70, 4, "consecutive", 0, 71), [68, 69, 70, 71], "not past it")


static func test_fit_box_pads_and_takes_the_tile_shape() -> void:
	var b := Sheet.fit_box(Rect2(100, 100, 40, 100), 4.0 / 3.0)
	T.near(b.size.x / b.size.y, 4.0 / 3.0, "the tile's aspect", 0.001)
	T.ok(b.encloses(Rect2(100, 100, 40, 100)), "it holds the box")
	T.near(b.get_center(), Vector2(120, 150), "around the box's center", 0.001)
	T.near(b.size.y, 140.0, "padded 20% on each side", 0.001)


static func test_crop_to_scales_and_fills_outside_with_the_background() -> void:
	var img := Image.create(100, 50, false, Image.FORMAT_RGB8)
	img.fill(Color(1, 0, 0))
	var bg := Color(0, 0, 1)
	var out := Sheet.crop_to(img, Rect2(50, -25, 100, 100), Vector2i(64, 64), bg)
	T.eq(out.get_size(), Vector2i(64, 64), "the tile's size")
	T.ok(out.get_pixel(8, 32).r > 0.9, "inside the image: the image")
	T.ok(out.get_pixel(56, 32).b > 0.9, "past its right edge: the background")
	T.ok(out.get_pixel(8, 4).b > 0.9, "above its top: the background")


static func test_a_stills_background_and_effect_box() -> void:
	var img := Image.create(200, 100, false, Image.FORMAT_RGB8)
	img.fill(Color(0.1, 0.12, 0.15))
	img.fill_rect(Rect2i(120, 30, 40, 30), Color(1.0, 0.8, 0.3))
	img.set_pixel(5, 5, Color(1, 1, 1))
	var bg := Sheet.border_color(img)
	T.near(bg, Color(0.1, 0.12, 0.15), "the border's color", 0.01)
	var found := Sheet.still_box(img, bg)
	T.ok(not found["busy"], "a plain background is not busy")
	var box: Rect2 = found["box"]
	T.ok(box.encloses(Rect2(122, 32, 36, 26)) and box.size.x < 60 and box.size.y < 50, "the box is the shape, not the speck (%s)" % str(box))
	var noise := Image.create(64, 64, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for y in 64:
		for x in 64:
			noise.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf()))
	var busy := Sheet.still_box(noise, Sheet.border_color(noise))
	T.ok(busy["busy"], "noise everywhere is busy")
	T.eq(busy["box"], Rect2(0, 0, 64, 64), "and the whole still is kept")
	var half := Image.create(10, 10, false, Image.FORMAT_RGB8)
	half.fill(Color(0.2, 0.2, 0.2))
	half.fill_rect(Rect2i(0, 0, 10, 4), Color(0.8, 0.8, 0.8))
	T.near(Sheet.median_color(half), Color(0.2, 0.2, 0.2), "the median color is the most of it", 0.01)


static func _gray_frame(w: int, h: int, value: int) -> PackedByteArray:
	var f := PackedByteArray()
	f.resize(w * h)
	f.fill(value)
	return f


static func _square(f: PackedByteArray, w: int, at: Rect2i, value: int) -> void:
	for y in range(at.position.y, at.end.y):
		for x in range(at.position.x, at.end.x):
			f[y * w + x] = value


static func test_diff_box_finds_what_changed() -> void:
	var w := 80
	var h := 60
	var bg := _gray_frame(w, h, 20)
	var a := bg.duplicate()
	_square(a, w, Rect2i(10, 5, 20, 20), 240)
	a[59 * w + 79] = 255
	var r := Sheet.diff_box(a, bg, w, h, 10)
	T.ok(r["found"], "a square on a plain frame is found")
	T.eq(r["box"], Rect2(10, 5, 20, 20), "its box, not the speck's corner")
	var faint := bg.duplicate()
	_square(faint, w, Rect2i(10, 5, 20, 20), 26)
	T.ok(not Sheet.diff_box(faint, bg, w, h, 10)["found"], "a change under the threshold is nothing")
	var few := bg.duplicate()
	_square(few, w, Rect2i(40, 40, 2, 2), 200)
	T.ok(not Sheet.diff_box(few, bg, w, h, 10)["found"], "four pixels are nothing")
	T.ok(not Sheet.diff_box(_gray_frame(w, h, 250), bg, w, h, 10)["found"], "a frame that is all changed (a flash) says nothing")
	T.eq(Sheet.union_boxes([Rect2(0, 0, 10, 10), Rect2(), null, Rect2(20, 5, 5, 8)]), Rect2(0, 0, 25, 13), "the union leaves empty boxes out")
	T.eq(Sheet.union_boxes([]), Rect2(), "no boxes: an empty one")


static func test_a_traveling_effect_is_cropped_to_the_union_of_its_tiles() -> void:
	var w := 64
	var h := 48
	var bg := _gray_frame(w, h, 10)
	var frames := PackedByteArray()
	var count := 6
	for i in Sheet.LEAD:
		frames.append_array(bg)
	for k in count:
		var f := bg.duplicate()
		_square(f, w, Rect2i(4 + k * 9, 20, 6 + k, 6 + k), 230)
		frames.append_array(f)
	var m := {"w": w, "h": h, "count": count, "frames": frames, "empty_gray": bg}
	T.eq(Sheet.measured_box(m, 0), Rect2(4, 20, 6, 6), "frame 0 alone")
	T.eq(Sheet.measured_box(m, 99), Rect2(49, 20, 11, 11), "past the end: the last frame")
	var largest := Sheet.measured_box(m, count - 1)
	var shown: Array = []
	for k in [0, 2, 5]:
		shown.append(Sheet.measured_box(m, k))
	var union := Sheet.union_boxes(shown)
	T.eq(union, Rect2(4, 20, 56, 11), "from the first tile's left to the last tile's right")
	T.ok(not largest.encloses(shown[0]), "the largest frame's box alone would cut off the first tile (the old crop)")
	T.ok(Sheet.fit_box(union, 4.0 / 3.0).encloses(shown[0]) and Sheet.fit_box(union, 4.0 / 3.0).encloses(largest), "the union's crop holds every tile")

	var back := Image.create(160, 120, false, Image.FORMAT_RGB8)
	back.fill(Color(0.1, 0.1, 0.12))
	var images: Array = []
	for k in 4:
		var img: Image = back.duplicate()
		img.fill_rect(Rect2i(10 + k * 30, 50, 20, 20), Color(1.0, 0.9, 0.6))
		images.append(img)
	var flash: Image = back.duplicate()
	flash.fill(Color(1, 1, 1))
	images.append(flash)
	var outside: Image = back.duplicate()
	outside.fill_rect(Rect2i(0, 0, 20, 20), Color(1, 1, 1))
	images.append(outside)
	var ref := {"window": {"first": 10, "last": 14}, "flashes": [14], "inverted": []}
	var box := Sheet.reference_union(images, [10, 11, 12, 13, 14, 15], back, ref)
	T.near(box, Rect2(10, 50, 110, 20), "from the first square to the last; not the flash, not frame 15 past the window", 0.6)
	T.eq(Sheet.reference_union([back.duplicate()], [10], back, ref), Rect2(), "no frame shows it: an empty box (the reader's box is used)")


static func test_the_effects_hit_is_found_like_the_clips() -> void:
	var flash := {"events": [{"type": "cue", "at": 0.0}, {"type": "hit_stop", "at": 0.066, "duration": 0.08}], "layers": [{"type": "screen_flash", "start": 0.02, "mode": "invert"}]}
	T.eq(Sheet.effect_hit(flash), {"time": 0.02, "from": "first screen_flash (invert)"}, "a full-screen flash first; a cue is not a hit")
	var dim := {"events": [{"type": "shake", "at": 0.3}, {"type": "hit_stop", "at": 0.2, "duration": 0.05}], "layers": [{"type": "screen_flash", "start": 0.0, "mode": "dim"}]}
	T.eq(Sheet.effect_hit(dim), {"time": 0.2, "from": "first hit_stop"}, "a dim is not a flash; then the first hit_stop, before a shake")
	T.eq(Sheet.effect_hit({"events": [{"type": "cue", "at": 0.1}], "layers": []}), {}, "no hit at all")
	var held := {"events": [{"type": "hit_stop", "at": 0.1, "duration": 0.05}], "layers": [{"type": "screen_flash", "start": 0.3, "mode": "flash"}]}
	T.near(Sheet.effect_hit(held)["time"], 0.35, "a flash after a hold plays later by the hold")
	T.near(Sheet.play_time(held, 0.1), 0.1, "a hold's own start does not move")


static func test_wrap_text_and_the_pixel_font() -> void:
	var lines := Sheet.wrap_text("one two three four five six", 10)
	T.eq(lines, ["one two", "    three", "    four", "    five", "    six"], "wrapped at spaces, later lines indented")
	T.eq(PixelFont.width("AB", 2), 14, "two glyphs at scale 2")
	var img := Image.create(40, 12, false, Image.FORMAT_RGB8)
	PixelFont.draw(img, "1+", Vector2i(1, 1), Color(1, 1, 1), 2)
	var lit := 0
	for y in 12:
		for x in 40:
			if img.get_pixel(x, y).r > 0.5:
				lit += 1
	T.eq(lit, (8 + 5) * 4, "the glyphs' pixels, each 2x2 (8 in a 1, 5 in a +)")


static func test_a_report_read_from_json_has_whole_frame_numbers() -> void:
	var raw = JSON.parse_string(JSON.stringify({"flashes": [14, 15], "inverted": [20], "shot_frames": [0, 51], "window": {"first": 5, "last": 26, "frames": 22}, "hit": {"frame": 14}, "peak": {"largest": 17}, "crop": [1, 2, 30, 40], "fps": 60.0}))
	T.ok(raw["flashes"][0] is float and not (raw["flashes"] as Array).has(14), "JSON gives floats, which an int lookup misses")
	var r := Reader.normalize(raw)
	T.ok((r["flashes"] as Array).has(14) and (r["inverted"] as Array).has(20), "after normalize the lookups work")
	T.ok(r["window"]["first"] is int and r["hit"]["frame"] is int and r["peak"]["largest"] is int and r["shot_frames"][1] is int, "every frame number is an int")
	T.ok(r["fps"] is float, "a rate stays a float")
	T.ok(Sheet._beat({"flashes": [14.0]}, 14), "the sheet's own check takes floats too")


static func test_unpremultiply_recovers_color_and_alpha_from_black_and_white() -> void:
	var black := Image.create(3, 1, false, Image.FORMAT_RGB8)
	var white := Image.create(3, 1, false, Image.FORMAT_RGB8)
	black.set_pixel(0, 0, Color(0, 0, 0))
	white.set_pixel(0, 0, Color(1, 1, 1))
	var red := Color(1.0, 0.1, 0.1)
	black.set_pixel(1, 0, red)
	white.set_pixel(1, 0, red)
	var half := Color(0.2, 0.6, 1.0).srgb_to_linear()
	black.set_pixel(2, 0, Color(half.r * 0.5, half.g * 0.5, half.b * 0.5).linear_to_srgb())
	white.set_pixel(2, 0, Color(half.r * 0.5 + 0.5, half.g * 0.5 + 0.5, half.b * 0.5 + 0.5).linear_to_srgb())
	var out := Sheet.unpremultiply(black, white)
	T.near(out.get_pixel(0, 0).a, 0.0, "nothing drawn: transparent", 0.01)
	T.near(out.get_pixel(1, 0).a, 1.0, "the same on both: opaque", 0.01)
	T.near(out.get_pixel(1, 0), red, "and its own color", 0.02)
	T.near(out.get_pixel(2, 0).a, 0.5, "half covered: half alpha", 0.03)
	T.near(out.get_pixel(2, 0), Color(0.2, 0.6, 1.0, 0.5), "and the color under it, not the backdrop's", 0.04)


static func test_the_reference_and_the_effect_are_cropped_to_one_scale() -> void:
	var sc := Sheet.same_scale(Rect2(100, 50, 60, 45), 0.75, Rect2(400, 300, 40, 40), 4.0 / 3.0)
	T.near(sc["game"], Vector2(80, 60), "the region in game pixels", 0.01)
	T.near(sc["reference"].size, Vector2(60, 45), "the reference crop is the region", 0.01)
	T.near(sc["effect"].size, Vector2(80, 60), "the effect crop is as many game pixels", 0.01)
	T.near(sc["effect"].get_center(), Vector2(420, 320), "round the effect", 0.01)
	T.ok(not sc["effect_overflows"], "a 40-pixel effect fits")
	var big := Sheet.same_scale(Rect2(100, 50, 60, 45), 0.75, Rect2(0, 0, 400, 300), 4.0 / 3.0)
	T.ok(big["effect_overflows"], "a bigger effect is said to overflow")
	T.near(big["effect_in_reference"].size, Vector2(300, 225), "and its size in the reference's pixels", 0.01)
	var reading := {"palette": {"accents": [{"color": "#bfeeff", "box": [40, 30, 10, 8]}]}}
	var roi := Sheet.auto_roi(reading, Vector2i(200, 100))
	T.ok(roi.encloses(Rect2(40, 30, 10, 8)) and roi.size.x < 40, "the region is round the leading color's largest piece: %s" % str(roi))
	T.eq(Sheet.auto_roi({"palette": {"accents": []}}, Vector2i(200, 100)), Rect2(), "no accent: no region")
	var ctx := Sheet.context_tile(Image.create(200, 100, false, Image.FORMAT_RGB8), Rect2(40, 30, 20, 20), Vector2i(400, 300), Rect2(0, 0, 100, 50))
	T.eq(ctx.get_size(), Vector2i(400, 300), "the whole still fits its tile")
	T.ok(ctx.get_pixel(80, 110).r > 0.9 and ctx.get_pixel(80, 110).b < 0.5, "the region is outlined in yellow")


static func test_only_comparable_numbers_are_compared() -> void:
	var ref := {"pixel_grid": {"found": true, "art_width": 362.0}, "outline": {"found": true, "color": "#2a3c28", "width": 1, "unit": "art pixels", "share_of_shapes": 0.45}, "edges": {"measured": true, "hardness": 0.94}, "glow": {"found": true, "with_halo": 17, "shapes": 40}, "colors": {"per_shape": 5, "main": 37}}
	var fx := {"pixel_grid": {"found": false}, "outline": {"found": false}, "edges": {"measured": false}, "glow": {"found": false}, "colors": {"main": 4}}
	var lines := Sheet.comparison_lines(ref, fx, {"_passes": [{"pass": "pixelate", "size": 2.65}]}, "")
	var text := "\n".join(lines)
	T.ok(text.contains("1/362") and text.contains("pixelate 2.65"), "the grid on both sides: %s" % text)
	T.ok(text.contains("edge_hardness: not compared"), "edges are not compared when one side has none to measure")
	T.ok(text.contains("#2a3c28") and text.contains("none found"), "outline: the reference's line, none on the effect")
