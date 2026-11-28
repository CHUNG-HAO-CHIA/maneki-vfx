extends SceneTree

const Reader := preload("clip_reader.gd")
const PixelFont := preload("pixel_font.gd")

const TILE_W := 120
const PER_ROW := 16
const BAR_H := 6
const PAD := 4
const LABEL_H := 24

const MARKS := [
	["hit", Color(1.0, 0.25, 0.25)],
	["flash", Color(1.0, 1.0, 1.0)],
	["inverted", Color(0.9, 0.3, 0.9)],
	["new drawing", Color(0.25, 0.85, 1.0)],
	["held", Color(0.32, 0.34, 0.4)],
	["outside the effect", Color(0.1, 0.1, 0.12)],
]


func _init() -> void:
	var args := _parse(OS.get_cmdline_user_args())
	if not args.has("clip"):
		_done({"ok": false, "errors": ["--clip <file> is required"], "warnings": []}, 2)
		return
	var opts := {}
	for k in ["crop", "hit", "shot", "start", "duration", "ffmpeg", "ffprobe", "width"]:
		if args.has(k):
			opts[k] = args[k]
	var report := Reader.read(args["clip"], opts)
	var code := 0
	if not report.ok:
		code = 2 if (report.get("missing_tools", false) or not report.has("shots")) else 1
	if report.ok:
		for line in Reader.summary_lines(report):
			print(line)
		if args.has("strip"):
			var strip := draw_strip(report, args["clip"], opts)
			if strip == null:
				report.warnings.append("the strip could not be drawn (ffmpeg could not extract the frames)")
			else:
				var path := Reader.os_path(args["strip"])
				DirAccess.make_dir_recursive_absolute(path.get_base_dir())
				if strip.save_png(path) == OK:
					report["strip"] = path
					print("wrote ", path)
				else:
					report.errors.append("could not write %s" % path)
					code = 2
	if args.has("out"):
		var path := Reader.os_path(args["out"])
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			report.errors.append("could not write %s" % path)
			code = 2
		else:
			f.store_string(JSON.stringify(report, "  ", false) + "\n")
			f.close()
			print("wrote ", path)
	_done(report, code)


func _done(report: Dictionary, code: int) -> void:
	for e in report.get("errors", []):
		print("ERROR: ", e)
	for w in report.get("warnings", []):
		print("WARNING: ", w)
	print("MVFX_CLIP ", JSON.stringify(report, "", false))
	quit(code)


static func _parse(argv: PackedStringArray) -> Dictionary:
	var out := {}
	var i := 0
	while i < argv.size():
		var a := argv[i]
		if a.begins_with("--"):
			if i + 1 < argv.size() and not argv[i + 1].begins_with("--"):
				out[a.substr(2)] = argv[i + 1]
				i += 1
			else:
				out[a.substr(2)] = "true"
		i += 1
	return out


static func draw_strip(report: Dictionary, clip: String, opts: Dictionary) -> Image:
	report = Reader.normalize(report.duplicate(true))
	var shot: Array = report["shot_frames"]
	var win: Dictionary = report["window"]
	var a: int = maxi(int(shot[0]), int(win["first"]) - 2)
	var b: int = mini(int(shot[1]), int(win["last"]) + 2)
	var indices: Array = []
	for i in range(a, b + 1):
		indices.append(i)
	var frames := Reader.extract_frames(clip, indices, opts, TILE_W)
	if frames.size() != indices.size():
		return null
	var tile: Vector2i = (frames[0] as Image).get_size()
	var cols: int = mini(PER_ROW, indices.size())
	var rows: int = int(ceil(float(indices.size()) / float(cols)))
	var head := 2 * (5 * 2 + 6) + 8
	var cell := Vector2i(tile.x + PAD, BAR_H + tile.y + LABEL_H)
	var img := Image.create(PAD + cols * cell.x, head + rows * cell.y + PAD, false, Image.FORMAT_RGB8)
	img.fill(Color(0.05, 0.05, 0.06))
	var title := "%s  %s FPS  EFFECT %d-%d  STEP %d  HIT %s" % [
		clip.get_file(), Reader._num(report["fps"]), win["first"], win["last"], report.get("frame_step", 0),
		(str(report["hit"]["frame"]) + " (" + str(report["hit"]["from"]) + ")") if report.get("hit") is Dictionary else "UNSOLVED",
	]
	PixelFont.draw(img, title, Vector2i(PAD, PAD), Color(0.86, 0.86, 0.9), 2)
	var x := PAD
	for m in MARKS:
		img.fill_rect(Rect2i(x, PAD + 16, 12, 10), m[1])
		PixelFont.draw(img, m[0], Vector2i(x + 16, PAD + 16), Color(0.62, 0.64, 0.7), 2)
		x += 16 + PixelFont.width(m[0], 2) + 14
	var starts: Array = report.get("drawing_starts", [])
	var hit_frame: int = int(report["hit"]["frame"]) if report.get("hit") is Dictionary else -1
	for k in indices.size():
		var i: int = indices[k]
		var origin := Vector2i(PAD + (k % cols) * cell.x, head + (k / cols) * cell.y)
		var mark: Color = MARKS[5][1]
		if i == hit_frame:
			mark = MARKS[0][1]
		elif report.get("flashes", []).has(i):
			mark = MARKS[1][1]
		elif report.get("inverted", []).has(i):
			mark = MARKS[2][1]
		elif i >= int(win["first"]) and i <= int(win["last"]):
			mark = MARKS[3][1] if starts.has(i) else MARKS[4][1]
		img.fill_rect(Rect2i(origin.x, origin.y, tile.x, BAR_H - 2), mark)
		var fr: Image = frames[k]
		if fr.get_format() != Image.FORMAT_RGB8:
			fr.convert(Image.FORMAT_RGB8)
		img.blit_rect(fr, Rect2i(Vector2i.ZERO, tile), Vector2i(origin.x, origin.y + BAR_H))
		var y := origin.y + BAR_H + tile.y + 3
		PixelFont.draw(img, str(i), Vector2i(origin.x, y), Color(0.86, 0.86, 0.9), 2)
		PixelFont.draw(img, "%+dMS" % Reader.ms(report, i), Vector2i(origin.x, y + 12), Color(0.62, 0.64, 0.7), 2)
	return img
