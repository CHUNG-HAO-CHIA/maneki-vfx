extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Picture := preload("../../addons/maneki_vfx/tools/picture_reader.gd")
const Draft := preload("../../addons/maneki_vfx/tools/style_draft.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const ReadPicture := preload("../../addons/maneki_vfx/tools/read_picture.gd")

const GROUND := Color("#6abf45")
const GROUND_DARK := Color("#58a83a")
const GROUND_LIGHT := Color("#7fd358")
const SPIRIT := Color("#bfeeff")
const PETAL := Color("#ff8fc0")
const INK := Color("#1d4d50")
const ART := Vector2i(160, 90)


static func scene(pixel: int = 3, outline: int = 1, bloom: bool = false, smooth: bool = false) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var art := Image.create(ART.x, ART.y, false, Image.FORMAT_RGBA8)
	for y in ART.y:
		for x in ART.x:
			var r := rng.randf()
			art.set_pixel(x, y, GROUND_DARK if r < 0.25 else (GROUND_LIGHT if r < 0.38 else GROUND))
	var spirits: Array = []
	var flowers: Array = []
	for k in 10:
		spirits.append(Vector2(12 + (k % 5) * 32, 20 + (k / 5) * 48))
	for k in 12:
		flowers.append(Vector2(28 + (k % 6) * 22, 10 + (k / 6) * 70 + (k % 2) * 6))
	for c in spirits:
		_disc(art, c, 3.0, float(outline), SPIRIT, Color.WHITE)
	for c in flowers:
		_disc(art, c, 2.5, float(outline), PETAL, Color("#ffe26b"))
	var img: Image = art.duplicate()
	if smooth:
		img = _smooth(spirits, flowers, pixel)
	else:
		img.resize(ART.x * pixel, ART.y * pixel, Image.INTERPOLATE_NEAREST)
	if bloom:
		_bloom(img, spirits, pixel)
	return {"image": img, "spirits": spirits, "flowers": flowers}


static func _disc(img: Image, c: Vector2, r: float, ink: float, fill: Color, center: Color) -> void:
	for y in range(int(c.y - r - ink - 1), int(c.y + r + ink + 2)):
		for x in range(int(c.x - r - ink - 1), int(c.x + r + ink + 2)):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c + Vector2(0.5, 0.5))
			if d <= 1.3:
				img.set_pixel(x, y, center)
			elif d <= r:
				img.set_pixel(x, y, fill)
			elif d <= r + ink:
				img.set_pixel(x, y, INK)


static func _smooth(spirits: Array, flowers: Array, pixel: int) -> Image:
	var w := ART.x * pixel
	var h := ART.y * pixel
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var t := 0.5 + 0.5 * sin(float(x) * 0.013 + float(y) * 0.021)
			img.set_pixel(x, y, GROUND.lerp(GROUND_LIGHT, t * 0.6))
	for group in [[spirits, SPIRIT, 3.0], [flowers, PETAL, 2.5]]:
		for c in group[0]:
			var p: Vector2 = (c + Vector2(0.5, 0.5)) * float(pixel)
			var r: float = group[2] * float(pixel)
			for y in range(int(p.y - r * 2.0), int(p.y + r * 2.0)):
				for x in range(int(p.x - r * 2.0), int(p.x + r * 2.0)):
					if x < 0 or y < 0 or x >= w or y >= h:
						continue
					var d := Vector2(x, y).distance_to(p)
					var a := clampf(1.0 - (d - r * 0.6) / (r * 0.8), 0.0, 1.0)
					if a > 0.0:
						img.set_pixel(x, y, img.get_pixel(x, y).lerp(group[1], a))
	return img


static func _bloom(img: Image, spirits: Array, pixel: int) -> void:
	var reach := 7.0 * float(pixel)
	for c in spirits:
		var p: Vector2 = (c + Vector2(0.5, 0.5)) * float(pixel)
		var r0 := 4.0 * float(pixel)
		for y in range(int(p.y - r0 - reach), int(p.y + r0 + reach)):
			for x in range(int(p.x - r0 - reach), int(p.x + r0 + reach)):
				if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
					continue
				var d := Vector2(x, y).distance_to(p)
				if d <= r0 or d >= r0 + reach:
					continue
				var a := 0.55 * (1.0 - (d - r0) / reach)
				img.set_pixel(x, y, img.get_pixel(x, y).lerp(Color(0.92, 0.98, 1.0), a))


static func _near(a: String, b: Color) -> float:
	return Picture.oklab(Color(a)).distance_to(Picture.oklab(b))


static func test_pixel_art_reading_finds_the_accents_the_grid_and_the_outline() -> void:
	var s := scene(3, 1, false)
	var r := Picture.read(s["image"])
	T.ok(r.ok, "it reads")
	var g: Dictionary = r["pixel_grid"]
	T.ok(g["found"], "a pixel grid is found (confidence %s)" % str(g["confidence"]))
	T.near(float(g["pixel"]), 3.0, "one art pixel is 3 screen pixels", 0.15)
	T.near(float(g["art_width"]), float(ART.x), "the frame is 160 art pixels wide", 8.0)
	var roles: Dictionary = r["roles"]
	T.ok(_near(roles["background"]["color"], GROUND) < 0.06, "the ground is the background: %s" % roles["background"]["color"])
	var leads := [roles.get("primary", {}).get("color", "#000000"), roles.get("secondary", {}).get("color", "#000000")]
	var has_spirit := _near(leads[0], SPIRIT) < 0.08 or _near(leads[1], SPIRIT) < 0.08
	var has_petal := _near(leads[0], PETAL) < 0.08 or _near(leads[1], PETAL) < 0.08
	T.ok(has_spirit and has_petal, "primary and secondary are the spirits' blue and the petals' pink, at about 2%% of the pixels each: %s" % str(leads))
	for c in leads:
		T.ok(_near(c, GROUND) > 0.1 and _near(c, GROUND_DARK) > 0.1 and _near(c, GROUND_LIGHT) > 0.1, "no green leads: %s" % c)
	var o: Dictionary = r["outline"]
	T.ok(o["found"], "the outline is found (round %s of the shapes)" % str(o["share_of_shapes"]))
	T.ok(_near(o["color"], INK) < 0.08, "its color is the ink's: %s" % o["color"])
	T.eq(int(o["width"]), 1, "one art pixel wide")
	T.ok(r["edges"]["measured"] and float(r["edges"]["hardness"]) >= 0.75, "hard edges: %s" % str(r["edges"]))
	T.ok(not r["glow"]["found"], "no glow without bloom: %s" % str(r["glow"]))
	T.ok(int(r["colors"]["per_shape"]) >= 3 and int(r["colors"]["per_shape"]) <= 4, "a small shape uses 3 or 4 colors: %s" % str(r["colors"]))
	T.ok(r["summary"].size() >= 8 and str(r["summary"]).contains("Pixel art"), "a plain summary to quote")


static func test_a_wider_outline_and_another_grid() -> void:
	var r := Picture.read(scene(4, 2, false)["image"])
	T.near(float(r["pixel_grid"]["pixel"]), 4.0, "4 screen pixels to an art pixel", 0.2)
	T.ok(r["outline"]["found"] and int(r["outline"]["width"]) == 2, "an outline two art pixels wide: %s" % str(r["outline"]))


static func test_bloom_is_found_round_the_bright_shapes() -> void:
	var r := Picture.read(scene(3, 1, true)["image"])
	T.ok(r["glow"]["found"], "the halos are found: %s" % str(r["glow"]))
	T.ok(int(r["glow"]["with_halo"]) >= 5, "round most of the ten spirits: %s" % str(r["glow"]))
	var core := Color(r["roles"]["core"]["color"])
	T.ok(core.get_luminance() > 0.85, "the core comes from the glowing shapes and is near white: %s" % r["roles"]["core"]["color"])
	T.ok(_near(r["roles"]["primary"]["color"], SPIRIT) < 0.1, "the glowing color leads: %s" % r["roles"]["primary"]["color"])


static func test_smooth_art_has_no_grid_and_no_outline() -> void:
	var r := Picture.read(scene(3, 1, false, true)["image"])
	T.ok(not r["pixel_grid"]["found"], "no pixel grid (confidence %s)" % str(r["pixel_grid"]["confidence"]))
	T.ok(not r["outline"]["found"], "no outline: %s" % str(r["outline"]))
	T.ok(float(r["edges"]["hardness"]) < 0.75, "softer edges: %s" % str(r["edges"]))


static func test_a_region_is_read_against_the_whole_pictures_background() -> void:
	var s := scene(3, 1, false)
	var whole := Picture.read(s["image"])
	var bg: Array = []
	for e in whole["palette"]["background"]:
		bg.append(Color(e["color"]))
	var c: Vector2 = s["spirits"][0]
	var box := Rect2i(Vector2i((c - Vector2(6, 6)) * 3.0), Vector2i(39, 39))
	var r := Picture.read(s["image"], {"crop": box, "background_colors": bg, "grid": whole["pixel_grid"]})
	T.eq(r["crop"], [box.position.x, box.position.y, box.size.x, box.size.y], "the region is reported")
	T.ok(_near(r["palette"]["accents"][0]["color"], SPIRIT) < 0.08, "the spirit's blue leads the region: %s" % r["palette"]["accents"][0]["color"])
	var piece: Array = r["palette"]["accents"][0]["box"]
	T.ok(Rect2i(piece[0], piece[1], piece[2], piece[3]).intersects(box), "its box is in the whole picture's pixels: %s" % str(piece))
	T.ok(r["pixel_grid"]["found"] and r["outline"]["found"] and int(r["outline"]["width"]) == 1, "a region too small for its own grid takes the whole picture's, so the outline is one art pixel: %s" % str(r["outline"]))
	T.ok(not Picture.read(s["image"], {"crop": Rect2i(5000, 0, 10, 10)}).ok, "a region outside the picture is an error")


static func test_the_draft_style_says_what_was_measured_and_what_was_guessed() -> void:
	var r := Picture.read(scene(3, 1, false)["image"])
	var style := Draft.draft(r, "house", "scene.png", Vector2i(960, 540))
	var checked := Style.check(style, "res://vfx/styles/house.json")
	T.ok(checked.ok, "the draft validates: %s" % T.show(checked.errors))
	T.ok(_near(style["palette"]["dark"], INK) < 0.08, "dark is the outline's color")
	for k in ["core", "primary", "secondary", "accent", "dark"]:
		T.ok(style["_palette"].has(k), "palette.%s has a note" % k)
	T.ok(str(style["_palette"]["primary"]).begins_with("measured"), "the primary is measured")
	T.ok(str(style["_frame_step"]).begins_with("guessed"), "frame_step is a guess from a still")
	var passes: Array = style["passes"]
	T.eq(passes[0]["pass"], "pixelate", "a pixelate pass")
	T.near(float(passes[0]["size"]), 960.0 / 160.0, "sized to the art pixel at the project's width", 0.4)
	T.ok(str(passes[0]["comment"]).begins_with("measured"), "and says so")
	T.eq(passes[1]["pass"], "outline", "an outline pass")
	T.near(float(passes[1]["pixels"]), float(passes[0]["size"]), "one art pixel wide", 0.01)
	T.ok(str(passes[2]["comment"]).begins_with("guessed"), "the alpha dither is a guess")
	T.eq(style["blend"], "mix", "mix, so the dark line shows")
	T.ok(style["glow"]["intensity"] == 0.0 and str(style["_glow"]).begins_with("measured"), "no halos: glow off, measured")
	T.ok(style["rules"].has("max_colors"), "a color count rule")
	var empty := Draft.draft({}, "empty", "nothing")
	T.ok(Style.check(empty, "res://e.json").ok and str(empty["_palette"]["primary"]).begins_with("guessed"), "an empty reading still gives a style, every color a guess")


static func test_the_zoom_keeps_pixels_square() -> void:
	var img := Image.create(40, 30, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0))
	img.set_pixel(10, 10, Color(1, 1, 1))
	var z := ReadPicture.zoomed(img)
	T.eq(z.get_size(), Vector2i(960, 720), "magnified 24 times")
	T.ok(z.get_pixel(240, 240).r > 0.9 and z.get_pixel(263, 263).r > 0.9 and z.get_pixel(264, 240).r < 0.1, "one pixel is a 24-pixel square")


static func test_names_and_hex() -> void:
	T.eq(Picture.color_name(Color("#89d14f")), "lime", "grass is lime")
	T.eq(Picture.color_name(Color("#d8f2f8")), "pale cyan", "a pale cyan")
	T.eq(Picture.color_name(Color("#f6c2c9")), "pale pink", "a pale pink")
	T.eq(Picture.color_name(Color("#ffffff")), "white", "white")
	T.eq(Picture.hex(Color(1.2, -0.1, 0.5)), "#ff0080", "hex clamps")
	T.eq(Picture.parse_rect("1,2,30,40"), Rect2i(1, 2, 30, 40), "a rect")
	T.eq(Picture.parse_rect("1,2,3"), Rect2i(), "a bad rect is empty")


static func effect_frame() -> Image:
	var w := 240
	var h := 160
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var glow := Color(0.85, 0.97, 1.0)
	for y in h:
		for x in w:
			var d := Vector2(x, y).distance_to(Vector2(120, 80))
			if d < 70.0:
				img.set_pixel(x, y, Color(glow.r, glow.g, glow.b, 0.35 * (1.0 - d / 70.0)))
	for c in [Vector2(70, 60), Vector2(120, 80), Vector2(170, 100), Vector2(95, 120)]:
		for y in range(int(c.y) - 16, int(c.y) + 17):
			for x in range(int(c.x) - 16, int(c.x) + 17):
				var d := Vector2(x, y).distance_to(c)
				if d <= 10.0:
					img.set_pixel(x, y, PETAL)
				elif d <= 13.0:
					img.set_pixel(x, y, INK)
	return img


static func _over(img: Image, back: Color) -> Image:
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGB8)
	var b := back.srgb_to_linear()
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var l := Color(c.r, c.g, c.b).srgb_to_linear()
			out.set_pixel(x, y, Color(l.r * c.a + b.r * (1.0 - c.a), l.g * c.a + b.g * (1.0 - c.a), l.b * c.a + b.b * (1.0 - c.a)).linear_to_srgb())
	return out


static func test_an_effect_over_black_and_white_is_read_as_its_own_shapes() -> void:
	var Sheet = load("res://addons/maneki_vfx/tools/reference_sheet.gd")
	var frame := effect_frame()
	var straight: Image = Sheet.unpremultiply(_over(frame, Color.BLACK), _over(frame, Color.WHITE))
	var r := Picture.read(straight, {"alpha": true, "frame_size": Vector2i(960, 540)})
	T.ok(r.ok, "it reads")
	T.ok(r["palette"]["background"].is_empty(), "an effect has no background: every visible pixel is the effect")
	T.ok(_near(r["roles"]["primary"]["color"], PETAL) < 0.08, "the petals' pink leads: %s" % r["roles"]["primary"]["color"])
	var o: Dictionary = r["outline"]
	T.ok(o["found"] and _near(o["color"], INK) < 0.08, "the dark line round the petals is found, not the glow's fading rim: %s" % str(o))
	T.near(float(o["width"]), 3.0, "three pixels wide", 1.0)
	T.ok(not r["pixel_grid"]["found"], "no pixel grid in smooth shapes")


static func ramp(w: int, h: int, colored: bool) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for x in w:
		var t := float(x) / float(w - 1)
		img.fill_rect(Rect2i(x, 0, 1, h), Color(t, 0.25, 1.0 - t) if colored else Color(t, t, t))
	return img


static func sky(w: int, h: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var t := float(y) / float(h - 1)
		img.fill_rect(Rect2i(0, y, w, 1), Color8(int(40 + t * 80), int(90 + t * 100), int(200 - t * 40)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for k in 30:
		var c := Vector2(rng.randf_range(40, w - 40), rng.randf_range(40, h - 40))
		var r := rng.randf_range(4, 16)
		var col: Color = [Color8(250, 220, 90), Color8(240, 80, 120), Color8(250, 250, 240)][k % 3]
		for y in range(int(c.y - r - 2), int(c.y + r + 3)):
			for x in range(int(c.x - r - 2), int(c.x + r + 3)):
				var a := 0.0
				for sy in 4:
					for sx in 4:
						if Vector2(x + (sx + 0.5) / 4.0, y + (sy + 0.5) / 4.0).distance_to(c) <= r:
							a += 1.0 / 16.0
				if a > 0.0:
					img.set_pixel(x, y, img.get_pixel(x, y).lerp(col, a))
	return img


static func jpeg(img: Image, quality: float) -> Image:
	var out := Image.new()
	out.load_jpg_from_buffer(img.save_jpg_to_buffer(quality))
	out.convert(Image.FORMAT_RGBA8)
	return out


static func scaled_art(w: int, h: int, outline: int) -> Image:
	var img: Image = scene(1, outline)["image"]
	img.resize(w, h, Image.INTERPOLATE_NEAREST)
	return img


static func flat_art(w: int, h: int, outline: int) -> Image:
	var art := Image.create(160, 90, false, Image.FORMAT_RGBA8)
	art.fill(Color8(60, 120, 60))
	for k in 18:
		var at := Vector2i(10 + (k % 6) * 24, 12 + (k / 6) * 26)
		if outline > 0:
			art.fill_rect(Rect2i(at - Vector2i(outline, outline), Vector2i(4 + 2 * outline, 4 + 2 * outline)), Color8(20, 20, 40))
		art.fill_rect(Rect2i(at, Vector2i(4, 4)), Color8(230, 60, 200))
	art.resize(w, h, Image.INTERPOLATE_NEAREST)
	return art


static func test_a_smooth_gradient_its_bands_and_jpeg_blocks_are_not_a_pixel_grid() -> void:
	var smooth := {
		"a gray ramp 640 wide": ramp(640, 360, false), "a color ramp": ramp(640, 360, true), "a sky with soft discs": sky(640, 360),
		"the sky as a JPEG at 40": jpeg(sky(640, 360), 0.4), "the sky as a JPEG at 92": jpeg(sky(640, 360), 0.92),
		"the ramp as a JPEG at 60": jpeg(ramp(640, 360, false), 0.6), "smooth art": scene(3, 1, false, true)["image"],
	}
	for what in smooth:
		var g := Picture.pixel_grid(smooth[what])
		T.ok(not g["found"], "%s has no pixel grid (read %s px at confidence %s)" % [what, str(g["pixel"]), str(g["confidence"])])
		T.ok(float(g["confidence"]) <= Draft.PIXEL_STYLE - 0.1, "%s reads well under the draft's pixel-art threshold (%s)" % [what, str(g["confidence"])])
	var r := Picture.read(smooth["a gray ramp 640 wide"])
	var style := Draft.draft(r, "house", "ramp.png", Vector2i(960, 540))
	T.eq(style["passes"].map(func(p): return p["pass"]), [], "the draft from a ramp has no pixelate and no dither")
	T.eq(style["frame_step"], 0, "and no pixel-art frame step")


static func test_pixel_art_reads_its_own_pixel_at_any_scale() -> void:
	var cases := [
		["at 2.5x", scaled_art(400, 225, 1), 2.5], ["at 4x with no outline", scaled_art(640, 360, 0), 4.0],
		["at 3x as a JPEG at 80", jpeg(scene(3)["image"], 0.8), 3.0], ["at 3x", scene(3)["image"], 3.0], ["at 4x", scene(4, 2)["image"], 4.0],
		["of squares on a flat ground at 4x", flat_art(640, 360, 1), 4.0], ["of squares on a flat ground at 2.5x", flat_art(400, 225, 1), 2.5],
	]
	for c in cases:
		var g := Picture.pixel_grid(c[1])
		T.ok(g["found"], "pixel art %s has a grid (confidence %s)" % [c[0], str(g["confidence"])])
		T.near(float(g["pixel"]), c[2], "pixel art %s: one art pixel is %s screen pixels" % [c[0], str(c[2])], 0.1)
		T.ok(float(g["confidence"]) >= Draft.PIXEL_STYLE, "pixel art %s reads at or above the draft's pixel-art threshold (%s)" % [c[0], str(g["confidence"])])
	var style := Draft.draft(Picture.read(scaled_art(640, 360, 0)), "house", "art.png", Vector2i(960, 540))
	T.ok("pixelate" in style["passes"].map(func(p): return p["pass"]), "the draft from pixel art pixelates")
	var bare := Picture.pixel_grid(flat_art(640, 360, 0))
	T.ok(bare["found"] and absf(float(bare["pixel"]) - 4.0) < 0.1, "squares 16 pixels wide on a flat ground, with no outline, read as a 4-pixel grid: %s" % str(bare))
	T.ok(float(bare["confidence"]) < Draft.PIXEL_STYLE, "but doubtfully, since 4, 8 and 16 fit them alike (%s), so a draft would leave pixelate out" % str(bare["confidence"]))


static func test_a_doubtful_grid_leaves_pixelate_out_of_the_draft() -> void:
	var r := Picture.read(scene(3)["image"])
	r["pixel_grid"]["confidence"] = Draft.PIXEL_STYLE - 0.05
	var style := Draft.draft(r, "house", "scene.png", Vector2i(960, 540))
	var kinds: Array = style["passes"].map(func(p): return p["pass"])
	T.ok(not ("pixelate" in kinds) and not ("dither" in kinds), "under the threshold, no pixelate or dither: %s" % T.show(kinds))
	T.ok(str(style.get("_pixel_grid", "")).contains("If the zoom shows square art pixels, add"), "and the draft says what to add if the zoom shows pixels: %s" % str(style.get("_pixel_grid", "")))


static func test_a_picture_godot_cannot_read_says_why() -> void:
	var gif := Fx.temp_file("anim.gif", "GIF89a\u0001\u0000\u0001\u0000")
	T.ok(Picture.load_image(gif) == null, "a GIF does not load")
	T.ok(Picture.load_problem(gif).contains("GIF, which Godot does not read"), "and the reason names it: %s" % Picture.load_problem(gif))
	T.ok(Picture.load_problem("user://no/such.png").contains("no such file"), "a missing file says so")


static func test_small_bright_squares_on_a_dark_ground_have_no_outline() -> void:
	var img := Image.create(480, 480, false, Image.FORMAT_RGBA8)
	img.fill(Color8(40, 60, 90))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 150:
		var at := Vector2i(rng.randi_range(2, 470), rng.randi_range(2, 470))
		img.fill_rect(Rect2i(at, Vector2i(4, 4)), Color8(214, 176, 65))
		img.fill_rect(Rect2i(at + Vector2i(1, 1), Vector2i(2, 2)), Color8(250, 200, 60))
	img.fill_rect(Rect2i(200, 200, 7, 7), Color8(250, 200, 60))
	img.fill_rect(Rect2i(203, 200, 1, 7), Color8(200, 160, 60))
	var r := Picture.read(img)
	T.ok(not r["outline"]["found"], "bright squares with soft edges on a dark ground have no dark line round them, though one has a darker seam (read %s)" % str(r["outline"]))
