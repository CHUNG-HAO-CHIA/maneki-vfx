extends RefCounted

const Reader := preload("picture_reader.gd")

const NAMES := ["core", "primary", "secondary", "accent", "dark"]
const PIXEL_STYLE := 0.6


static func design_size() -> Vector2i:
	return Vector2i(
		int(ProjectSettings.get_setting("display/window/size/viewport_width", 1152)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 648)))


static func game_pixels(reading: Dictionary, design: Vector2i) -> float:
	var g: Dictionary = reading.get("pixel_grid", {})
	if not g.get("found", false):
		return 0.0
	return float(design.x) / float(g["art_width"])


static func pixel_style(grid: Dictionary) -> bool:
	return grid.get("found", false) and float(grid.get("confidence", 0.0)) >= PIXEL_STYLE


static func draft(reading: Dictionary, name: String, source: String, design: Vector2i = Vector2i.ZERO) -> Dictionary:
	if design == Vector2i.ZERO:
		design = design_size()
	var roles: Dictionary = reading.get("roles", {})
	var grid: Dictionary = reading.get("pixel_grid", {})
	var outline: Dictionary = reading.get("outline", {})
	var edges: Dictionary = reading.get("edges", {})
	var glow: Dictionary = reading.get("glow", {})
	var colors: Dictionary = reading.get("colors", {})
	var frame: Array = reading.get("frame_size", [design.x, design.y])
	var at_design := "at the project's %dx%d (display/window/size/viewport_width and _height)" % [design.x, design.y]
	var block := game_pixels(reading, design)
	var pixel := pixel_style(grid)

	var palette := {}
	var why := {}
	for k in ["core", "primary", "secondary", "accent"]:
		if roles.has(k):
			palette[k] = roles[k]["color"]
			why[k] = ("guessed: " if roles[k].get("guessed", false) else "measured: ") + "%s %s, %s" % [roles[k]["color"], roles[k].get("name", ""), str(roles[k]["from"]).trim_prefix("guessed: ")]
	if outline.get("found", false):
		palette["dark"] = outline["color"]
		why["dark"] = "measured: %s, the outline's color (the line round %d%% of the shapes)" % [outline["color"], int(round(float(outline["share_of_shapes"]) * 100.0))]
	elif roles.has("shadow"):
		palette["dark"] = roles["shadow"]["color"]
		why["dark"] = "measured: %s, the ground's shadow (%s); no outline was found" % [roles["shadow"]["color"], roles["shadow"]["from"]]
	_fill_missing(palette, why)

	var style := {"name": name}
	var traits: Array = []
	if pixel:
		traits.append("pixel art at 1/%d of the frame's width" % int(round(float(grid["art_width"]))))
	if outline.get("found", false):
		traits.append("a %s line round its shapes" % Reader.color_name(Color(outline["color"])))
	if edges.get("measured", false):
		traits.append("%s edges" % _edge_word(float(edges["hardness"])))
	if glow.get("found", false):
		traits.append("a soft glow round its brightest shapes")
	style["summary"] = "Drafted from %s: %s. Shapes and timing are not read from a still: set them by eye." % [source, ", ".join(traits) if not traits.is_empty() else "its colors"]
	style["_summary"] = "Every field below has a note beside it (a key starting with _, which the validator ignores): measured from the picture, or guessed."

	var bg_text := ""
	if roles.has("background"):
		bg_text = " over a %s ground (%s)" % [roles["background"].get("name", ""), roles["background"]["color"]]
	var pal_words: Array = []
	for k in ["primary", "secondary", "accent"]:
		if roles.has(k):
			pal_words.append("%s %s" % [roles[k].get("name", ""), roles[k]["color"]])
	style["direction"] = {
		"shapes": "Not read from the picture. Put the effect's key frame beside the reference on the comparison sheet (render.sh --reference) and match silhouettes first: round or pointed, how many lobes, how thick.",
		"values": "About %d colors to a small shape in the reference, outline included." % int(colors.get("per_shape", 0)) if int(colors.get("per_shape", 0)) > 0 else "Flat values; count them on the reference.",
		"edges": _edges_direction(edges, outline, pixel),
		"timing": "A still has no timing. Read a clip of the game with read-clip.sh for frame_step and holds.",
		"palette": "%s%s, as the reference's accents%s." % [", ".join(pal_words) if not pal_words.is_empty() else "the reference's accents", bg_text, (", a white core (%s)" % roles["core"]["color"]) if roles.has("core") else ""],
		"wrong": _wrong(roles, outline, edges, glow),
	}

	style["palette"] = palette
	style["_palette"] = why

	if edges.get("measured", false):
		style["edge_hardness"] = snappedf(float(edges["hardness"]), 0.01)
		style["_edge_hardness"] = "measured: edges on the reference's accents are %s pixels wide at a 640-pixel-wide frame (%d transitions)" % [str(edges["width"]), int(edges["transitions"])]
	else:
		style["edge_hardness"] = 0.0
		style["_edge_hardness"] = "guessed: too few edges to measure; 0 keeps every softness as written"

	if pixel:
		style["frame_step"] = 12
		style["_frame_step"] = "guessed: pixel art is often animated at 12 drawings a second; a still has no timing (read a clip of the game for it)"
	else:
		style["frame_step"] = 0
		style["_frame_step"] = "guessed: smooth; a still has no timing (read a clip of the game for it)"

	if glow.get("found", false):
		style["glow"] = {"intensity": 1.0, "bloom": 1.0}
		style["_glow"] = "measured: soft halos round %d of %d small bright shapes, reaching about %s %s; the amount is guessed (the effect's own glow, unchanged)" % [int(glow["with_halo"]), int(glow["shapes"]), Reader._num(glow["reach"]), _unit(glow["unit"], float(glow["reach"]))]
	else:
		style["glow"] = {"intensity": 0.0, "bloom": 0.0}
		style["_glow"] = "measured: no halos round the %d small bright shapes: glow off" % int(glow.get("shapes", 0))

	var passes: Array = []
	if grid.get("found", false) and not pixel:
		style["_pixel_grid"] = "measured: a pixel grid of %s pixels, read at confidence %s, under the %s a draft needs: pixelate, dither and frame_step 12 are left out. If the zoom shows square art pixels, add {\"pass\": \"pixelate\", \"size\": %s} to passes" % [Reader._num(grid["pixel"]), Reader._num(grid["confidence"]), Reader._num(PIXEL_STYLE), Reader._num(snappedf(block, 0.01))]
	if pixel:
		passes.append({"pass": "pixelate", "size": snappedf(block, 0.01), "comment": "measured: one art pixel is 1/%d of the frame's width, %s pixels of the picture; %s game pixels %s" % [int(round(float(grid["art_width"]))), Reader._num(grid["pixel"]), Reader._num(snappedf(block, 0.01)), at_design]})
	if outline.get("found", false):
		var px := 0.0
		if grid.get("found", false):
			px = float(outline["width"]) * block
		else:
			px = float(outline.get("width_screen_pixels", 1.0)) * float(design.x) / float(frame[0])
		passes.append({"pass": "outline", "pixels": snappedf(maxf(px, 1.0), 0.01), "threshold": 0.5, "color": "$dark", "comment": "measured: a %s line %s %s wide round %d%% of the reference's shapes; %s game pixels %s" % [outline["color"], Reader._num(outline["width"]), _unit(outline["unit"], float(outline["width"])), int(round(float(outline["share_of_shapes"]) * 100.0)), Reader._num(snappedf(maxf(px, 1.0), 0.01)), at_design]})
	if pixel:
		passes.append({"pass": "dither", "levels": 2, "size": snappedf(block, 0.01), "strength": 1, "alpha": true, "color": false, "comment": "guessed: pixel art draws alpha on or off, so fades become a dither on the art grid"})
	style["passes"] = passes

	if outline.get("found", false):
		style["blend"] = "mix"
		style["_blend"] = "guessed: a dark outline only shows with blend mix (add can only brighten)"
		if glow.get("found", false):
			var own: Array = []
			if pixel:
				own.append({"pass": "pixelate", "size": snappedf(block, 0.01)})
			style["roles"] = {"glow": {"blend": "add", "own_passes": own, "comment": "guessed: the reference's halos have no outline and brighten what is under them"}}

	var rules := {}
	var rule_why := {}
	if int(colors.get("per_shape", 0)) > 0:
		rules["max_colors"] = clampi(int(colors["per_shape"]) + 1, 3, 8)
		rule_why["max_colors"] = "measured: a small shape in the reference uses about %d colors (the middle of %d shapes); one more for the core" % [int(colors["per_shape"]), int(colors.get("small_shapes", 0))]
	if edges.get("measured", false) and float(edges["hardness"]) >= 0.8:
		rules["max_softness"] = 0.05
		rule_why["max_softness"] = "guessed: the reference's edges are hard, so the validator flags soft ones"
	if not rules.is_empty():
		style["rules"] = rules
		style["_rules"] = rule_why

	style["_extracted"] = {
		"from": source,
		"format": reading.get("format", ""),
		"size": reading.get("size", []),
		"frame_size": reading.get("frame_size", []),
		"crop": reading.get("crop", null),
		"design_size": [design.x, design.y],
		"roles": roles,
		"background": reading.get("palette", {}).get("background", []).slice(0, 4),
		"accents": reading.get("palette", {}).get("accents", []).slice(0, 6),
		"pixel_grid": grid,
		"outline": outline,
		"edges": edges,
		"glow": glow,
		"colors": colors,
		"summary": reading.get("summary", []),
	}
	return style


static func _unit(unit: String, n: float) -> String:
	return unit.trim_suffix("s") if is_equal_approx(n, 1.0) else unit


static func _fill_missing(palette: Dictionary, why: Dictionary) -> void:
	if not palette.has("primary"):
		var base := Color(palette.get("core", "#ffffff"))
		palette["primary"] = Reader.hex(base.darkened(0.3))
		why["primary"] = "guessed: no colored accent stands out; a darker core"
	var primary := Color(palette["primary"])
	if not palette.has("core"):
		palette["core"] = Reader.hex(primary.lerp(Color.WHITE, 0.6))
		why["core"] = "guessed: the primary mixed 60% toward white"
	if not palette.has("secondary"):
		palette["secondary"] = Reader.hex(primary.darkened(0.35))
		why["secondary"] = "guessed: a darker primary (one accent stands out)"
	if not palette.has("accent"):
		palette["accent"] = Reader.hex(primary.lerp(Color.WHITE, 0.35))
		why["accent"] = "guessed: a paler primary"
	if not palette.has("dark"):
		palette["dark"] = Reader.hex(primary.darkened(0.8))
		why["dark"] = "guessed: no outline or shadow found; the primary darkened"


static func _edge_word(h: float) -> String:
	if h >= 0.75:
		return "hard"
	if h <= 0.35:
		return "soft"
	return "medium"


static func _edges_direction(edges: Dictionary, outline: Dictionary, pixel: bool) -> String:
	var parts: Array = []
	if edges.get("measured", false):
		parts.append("%s (edge_hardness %s measured on the accents)" % [_edge_word(float(edges["hardness"])).capitalize(), str(edges["hardness"])])
	if pixel:
		parts.append("on the art grid: nothing thinner than one art pixel")
	if outline.get("found", false):
		parts.append("a %s line round every shape, which the style's outline pass draws" % outline["color"])
	return "; ".join(parts) + "." if not parts.is_empty() else "Not measured: judge by eye."


static func _wrong(roles: Dictionary, outline: Dictionary, edges: Dictionary, glow: Dictionary) -> String:
	var w: Array = []
	if roles.has("background"):
		w.append("the ground's %s as the effect's main color (effects are drawn over it)" % roles["background"].get("name", "color"))
	if edges.get("measured", false) and float(edges["hardness"]) >= 0.75:
		w.append("soft gradients and smooth falloffs")
	if outline.get("found", false):
		w.append("shapes without the dark line")
	if not glow.get("found", false):
		w.append("glows and bloom")
	if w.is_empty():
		return "Judge by eye against the reference."
	var text: String = "; ".join(w) + "."
	return text.left(1).to_upper() + text.substr(1)
