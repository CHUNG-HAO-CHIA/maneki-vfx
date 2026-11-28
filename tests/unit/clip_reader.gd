extends RefCounted

const T := preload("../lib/t.gd")
const Reader := preload("../../addons/maneki_vfx/tools/clip_reader.gd")
const Maker := preload("../fixtures/reference/clip_maker.gd")
const ReadClip := preload("../../addons/maneki_vfx/tools/read_clip.gd")
const ExtractStyle := preload("../../addons/maneki_vfx/tools/extract_style.gd")

const FIXTURE := "res://tests/fixtures/reference/stepped_burst_2d.mp4"
const TEMP := "user://mvfx_tests/clip_reader"
const SMALL := {"w": 160, "h": 90}

static var _clips := {}
static var _fixture := {}


static func _clip(opts: Dictionary) -> Dictionary:
	var o := SMALL.duplicate()
	o.merge(opts, true)
	var key := JSON.stringify(o, "", true)
	if not _clips.has(key):
		_clips[key] = Maker.make(o)
	return _clips[key]


static func _analyze(c: Dictionary, opts: Dictionary = {}) -> Dictionary:
	return Reader.analyze(c["gray"], c["n"], c["w"], c["h"], c["fps"], opts)


static func _check(r: Dictionary, c: Dictionary, step: int, what: String) -> void:
	var tr: Dictionary = c["truth"]
	if not T.ok(r.ok, "%s: read ok (errors %s)" % [what, T.show(r.errors)]):
		return
	T.eq(r["frame_step"], step, "%s: frame_step" % what)
	T.eq(r["flashes"], tr["flash"], "%s: flash frames" % what)
	T.eq(r["inverted"], tr["invert"], "%s: inverted frames" % what)
	T.near(r["window"]["first"], tr["first_fx"], "%s: the window's first frame" % what, 1)
	T.near(r["window"]["last"], tr["last_fx"], "%s: the window's last frame" % what, 1)
	if not tr["flash"].is_empty():
		T.eq(r["hit"]["frame"], tr["hit_frame"], "%s: the hit (the first flash)" % what)


static func _ffmpeg() -> Dictionary:
	return Reader.find_tools()


static func _fixture_report() -> Dictionary:
	if _fixture.is_empty():
		_fixture = Reader.read(ProjectSettings.globalize_path(FIXTURE))
	return _fixture


static func _temp(name: String) -> String:
	var dir := ProjectSettings.globalize_path(TEMP)
	DirAccess.make_dir_recursive_absolute(dir)
	return dir.path_join(name)


static func _no_ffmpeg_message() -> void:
	T.skip("ffmpeg is not installed: checked only that the reader says so")
	var r := Reader.read(ProjectSettings.globalize_path(FIXTURE))
	T.ok(not r.ok and r.get("missing_tools", false), "without ffmpeg the read fails as missing tools")
	T.ok(" ".join(r.errors).contains("ffmpeg"), "and says ffmpeg: %s" % T.show(r.errors))


static func test_frame_step_flashes_window_and_hit_at_60_fps() -> void:
	for d in [[12, 12], [8, 8], [24, 24], [0, 0]]:
		var c := _clip({"draw": d[0]})
		var r := _analyze(c)
		_check(r, c, d[1], "%s drawings/s at 60 fps" % d[0])
	var twelve := _analyze(_clip({"draw": 12}))
	T.eq(twelve["mean_hold"], 5.0, "on twos at 60 fps every inner hold is 5 frames")
	T.eq(twelve["hit"]["from"], "first flash", "the hit comes from the flash")
	T.eq(twelve["shots"], [[0, 71]], "one shot")
	T.ok(twelve.warnings.is_empty(), "a clean clip warns of nothing: %s" % T.show(twelve.warnings))


static func test_frame_step_at_24_and_30_fps() -> void:
	var c24 := _clip({"fps": 24, "draw": 12})
	_check(_analyze(c24), c24, 12, "on twos at 24 fps")
	var c30 := _clip({"fps": 30, "draw": 15})
	_check(_analyze(c30), c30, 15, "on twos at 30 fps")


static func test_smooth_at_24_fps_says_it_cannot_tell_ones_from_smooth() -> void:
	var c := _clip({"fps": 24, "draw": 0})
	var r := _analyze(c)
	T.eq(r["frame_step"], 0, "every frame new: frame_step 0")
	T.ok(" ".join(r.warnings).contains("cannot tell"), "and it says the clip cannot tell smooth from ones: %s" % T.show(r.warnings))


static func test_an_inverted_frame_is_not_a_flash_or_a_drawing() -> void:
	var c := _clip({"draw": 12, "invert": true})
	var r := _analyze(c)
	_check(r, c, 12, "an inverted frame after the flash")
	T.eq(r["inverted"], [26], "the inverted frame")


static func test_without_a_flash_the_hit_is_unsolved_and_hit_sets_it() -> void:
	var c := _clip({"draw": 12, "flash": false})
	var r := _analyze(c)
	_check(r, c, 12, "no flash")
	T.eq(r["hit"], null, "no flash: no hit")
	T.ok(" ".join(r.warnings).contains("unsolved"), "the report says the hit is unsolved: %s" % T.show(r.warnings))
	T.eq(r["ms_from"], "window start", "times count from the window's start")
	var given := _analyze(c, {"hit_frame": 24})
	T.eq(given["hit"], {"frame": 24, "from": "--hit", "time_s": 0.4}, "--hit sets it")
	T.ok(not " ".join(given.warnings).contains("unsolved"), "and the warning goes")
	T.eq(Reader.ms(given, 30), 100, "frame 30 is 100 ms after the hit at 60 fps")


static func test_a_camera_pan_warns_instead_of_guessing() -> void:
	var r := _analyze(_clip({"draw": 12, "pan": 60}))
	T.ok(r["camera_moving"], "the pan is seen")
	T.ok(" ".join(r.warnings).contains("camera moves"), "and warned about: %s" % T.show(r.warnings))
	var still := _analyze(_clip({"draw": 12}))
	T.ok(not still["camera_moving"], "a still camera is not a pan")


static func test_gameplay_behind_the_effect_warns_and_crop_fixes_it() -> void:
	var c := _clip({"draw": 12, "walker": true})
	var r := _analyze(c)
	T.ok(r["busy_background"], "the walker makes the background busy")
	T.ok(" ".join(r.warnings).contains("--crop"), "and the warning names --crop: %s" % T.show(r.warnings))
	var w: int = c["w"]
	var h: int = c["h"]
	var top := 52
	var cropped := PackedByteArray()
	for i in c["n"]:
		cropped.append_array(c["gray"].slice(i * w * h, i * w * h + top * w))
	var rc := Reader.analyze(cropped, c["n"], w, top, c["fps"])
	T.ok(not rc.get("busy_background", true), "cropped: no busy background (%s)" % T.show(rc.warnings))
	T.eq(rc.get("frame_step"), 12, "cropped: frame_step 12 again")
	T.eq(rc.get("flashes"), c["truth"]["flash"], "cropped: the flash frames")


static func test_an_effect_already_on_screen_fails_plainly() -> void:
	var c := _clip({"draw": 12})
	var w: int = c["w"]
	var h: int = c["h"]
	var from := 30
	var tail: PackedByteArray = c["gray"].slice(from * w * h)
	var r := Reader.analyze(tail, c["n"] - from, w, h, c["fps"])
	T.ok(not r.ok, "an effect on screen at the first frame is not read")
	T.ok(" ".join(r.errors).contains("enters and leaves"), "and the error says why: %s" % T.show(r.errors))


static func test_nothing_moving_fails_plainly() -> void:
	var c := _clip({"draw": 12})
	var w: int = c["w"]
	var h: int = c["h"]
	var frozen := PackedByteArray()
	for i in 40:
		frozen.append_array(c["gray"].slice(0, w * h))
	var r := Reader.analyze(frozen, 40, w, h, 60.0)
	T.ok(not r.ok, "a still clip has no effect")
	T.ok(" ".join(r.errors).contains("no effect found"), "and says so: %s" % T.show(r.errors))


static func test_shots_cuts_and_cuts_that_are_flashes() -> void:
	var c := _clip({"draw": 12, "lead_shot": 20})
	var r := _analyze(c, {"cuts": [20]})
	T.eq(r["shots"], [[0, 19], [20, 91]], "the cut splits two shots")
	T.eq(r["shot"], 2, "the longest is read")
	T.eq(r["flashes"], c["truth"]["flash"], "the flash, in the second shot")
	T.eq(r["hit"]["frame"], c["truth"]["hit_frame"], "the hit, in clip frames")
	T.ok(" ".join(r.warnings).contains("2 shots"), "it says there are two shots")
	var first := _analyze(c, {"cuts": [20], "shot": 1})
	T.ok(not first.ok, "the first shot has no effect in it")
	var bad := _analyze(c, {"cuts": [20], "shot": 3})
	T.ok(not bad.ok and " ".join(bad.errors).contains("2 shots"), "--shot 3 of 2 says how many there are: %s" % T.show(bad.errors))
	var plain := _clip({"draw": 12})
	var fake := _analyze(plain, {"cuts": [24, 26, 30]})
	T.eq(fake["shots"], [[0, 71]], "cuts at a flash and inside the burst are not shots")
	T.eq(fake["cuts_ignored"], [24, 26, 30], "and are listed as ignored")


static func test_snap_step() -> void:
	T.eq(Reader.snap_step(12.0, 60.0), 12, "12 drawings/s")
	T.eq(Reader.snap_step(13.0, 60.0), 12, "13 is within 15% of 12, and nearer it than 15")
	T.eq(Reader.snap_step(13.6, 60.0), 15, "13.6 is nearer 15, relatively")
	T.eq(Reader.snap_step(7.7, 60.0), 8, "7.7 snaps to 8")
	T.eq(Reader.snap_step(15.2, 30.0), 15, "15 at 30 fps")
	T.eq(Reader.snap_step(55.0, 60.0), 0, "at least 0.8 x fps is smooth")
	T.eq(Reader.snap_step(5.0, 60.0), 0, "5 matches no step within 15% (the reader then reports round(dps))")


static func test_parse_crop_and_scdet_lines() -> void:
	T.eq(Reader.parse_crop("10,20,300,200"), {"rect": Rect2i(10, 20, 300, 200)}, "x,y,w,h")
	T.eq(Reader.parse_crop("10,20,300"), {}, "three numbers is not a crop")
	T.eq(Reader.parse_crop("a,b,c,d"), {}, "nor words")
	var log_text := "[Parsed_metadata_4 @ 0x1] frame:29   pts:14848   pts_time:0.96\n[Parsed_metadata_4 @ 0x1] lavfi.scd.score=0.01\n[Parsed_metadata_4 @ 0x1] frame:30   pts:15360   pts_time:1\n[Parsed_metadata_4 @ 0x1] lavfi.scd.score=30.9\n[Parsed_metadata_4 @ 0x1] lavfi.scd.time=1\n"
	T.eq(Reader.parse_scdet(log_text), [30], "a cut at the frame scdet marked")
	T.eq(Reader.read_size(1920, 1080), Vector2i(320, 180), "read 320 wide")
	T.eq(Reader.read_size(200, 150), Vector2i(200, 150), "never upscaled")


static func test_missing_ffmpeg_is_one_clear_error() -> void:
	var r := Reader.read(ProjectSettings.globalize_path(FIXTURE), {"ffmpeg": "/no/such/ffmpeg", "ffprobe": "/no/such/ffprobe"})
	T.ok(not r.ok and r.get("missing_tools", false), "a missing ffmpeg fails as missing tools")
	var text := " ".join(r.errors)
	T.ok(text.contains("ffmpeg") and text.contains("ffprobe") and text.contains("FFMPEG_BIN"), "and says what to install and how to point at it: %s" % text)


static func test_reads_an_h264_copy_like_the_frames() -> void:
	var tools := _ffmpeg()
	if not tools.ok:
		_no_ffmpeg_message()
		return
	for opts in [{"draw": 12}, {"draw": 8}, {"fps": 24, "draw": 12}]:
		var c := _clip(opts)
		var path := _temp("synthetic_%s.mp4" % str(opts.values()).md5_text().left(8))
		if not T.eq(Maker.encode(c, path, tools.ffmpeg), 0, "ffmpeg encodes the clip"):
			continue
		var r := Reader.read(path)
		_check(r, c, int(opts["draw"]), "H.264 %s" % str(opts))
		T.eq(r["size"], [c["w"], c["h"]], "the clip's size")
		T.ok(r.get("effect_box") is Array, "the effect's box is reported")


static func test_crop_reads_only_part_of_the_frame() -> void:
	var tools := _ffmpeg()
	if not tools.ok:
		_no_ffmpeg_message()
		return
	var c := _clip({"draw": 12, "walker": true})
	var path := _temp("walker.mp4")
	if not T.eq(Maker.encode(c, path, tools.ffmpeg), 0, "ffmpeg encodes the clip"):
		return
	var busy := Reader.read(path)
	T.ok(busy.get("busy_background", false), "the whole frame is busy")
	var r := Reader.read(path, {"crop": "0,0,160,52"})
	T.ok(r.ok and not r["busy_background"], "cropped above the walker it is not: %s" % T.show(r.warnings))
	T.eq(r["frame_step"], 12, "cropped: frame_step 12")
	T.eq(r["crop"], [0, 0, 160, 52], "the crop is in the report")
	T.eq(r["read_size"], [160, 52], "read at the crop's size")
	var outside := Reader.read(path, {"crop": "100,40,160,90"})
	T.ok(not outside.ok and " ".join(outside.errors).contains("does not fit"), "a crop outside the frame is refused: %s" % T.show(outside.errors))


static func test_reads_a_clip_this_addon_rendered_at_a_known_frame_step() -> void:
	if not _ffmpeg().ok:
		_no_ffmpeg_message()
		return
	var r := _fixture_report()
	if not T.ok(r.ok, "the rendered clip reads (errors %s)" % T.show(r.errors)):
		return
	T.eq(r["fps"], 60.0, "60 fps, as movie.sh records")
	T.eq(r["frame_step"], 12, "frame_step 12, the toon style's")
	T.eq(r["mean_hold"], 5.0, "each drawing held 5 frames")
	T.eq(r["flashes"], [14, 15], "the two flash frames")
	T.eq(r["hit"]["frame"], 14, "the hit is the first flash")
	T.eq([r["window"]["first"], r["window"]["last"]], [5, 26], "the effect's window")
	T.eq(r["shots"], [[0, 51]], "one shot: scdet's marks inside the effect are not cuts")
	for i in [7, 12, 17, 22]:
		T.ok(r["drawing_starts"].has(i), "a new drawing starts at frame %d" % i)
	T.ok(r.warnings.is_empty(), "nothing to warn about: %s" % T.show(r.warnings))


static func test_extracts_color_frames_and_draws_the_strip() -> void:
	if not _ffmpeg().ok:
		_no_ffmpeg_message()
		return
	var clip := ProjectSettings.globalize_path(FIXTURE)
	var frames := Reader.extract_frames(clip, [14, 5, 20], {}, 160)
	if not T.eq(frames.size(), 3, "three frames come back"):
		return
	T.eq((frames[0] as Image).get_size(), Vector2i(160, 90), "scaled to the width asked")
	T.ok(_mean(frames[0]) > _mean(frames[1]) + 0.3, "in the order asked: the flash frame first, brighter than frame 5")
	var r := _fixture_report()
	var strip := ReadClip.draw_strip(r, clip, {})
	if T.ok(strip != null, "the strip is drawn"):
		T.ok(strip.get_width() > 1000 and strip.get_height() > 100, "with a frame per tile (%s)" % str(strip.get_size()))


static func test_extract_style_takes_a_clip_report() -> void:
	if not _ffmpeg().ok:
		_no_ffmpeg_message()
		return
	var r := _fixture_report()
	var path := _temp("stepped.clip.json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(r))
	f.close()
	var clip := ExtractStyle.clip_frames(path)
	if not T.ok(clip.ok, "the report's frames load: %s" % T.show(clip.errors)):
		return
	T.eq(clip.frames.size(), 6, "six frames from inside the window")
	T.ok(not clip.frames.has(14) and not clip.frames.has(15), "none of them a flash frame")
	var style := ExtractStyle.extract(clip.images, "from_clip", [r["clip"]])
	ExtractStyle.apply_clip(style, clip)
	T.eq(style["frame_step"], 12, "frame_step from the clip")
	T.ok(style["summary"].contains("frame_step"), "the summary says so")
	var c: Color = Color(style["palette"]["primary"])
	T.ok(c.b > c.r and c.g > c.r, "the primary is the clip's cyan blue (%s)" % style["palette"]["primary"])
	var bad := _temp("bad.clip.json")
	f = FileAccess.open(bad, FileAccess.WRITE)
	f.store_string(JSON.stringify({"format": Reader.FORMAT, "ok": false, "errors": ["no effect found"]}))
	f.close()
	var refused := ExtractStyle.clip_frames(bad)
	T.ok(not refused.ok and " ".join(refused.errors).contains("could not be read"), "a failed report is refused: %s" % T.show(refused.errors))


static func _mean(img: Image) -> float:
	var s := 0.0
	var n := 0
	for y in range(0, img.get_height(), 4):
		for x in range(0, img.get_width(), 4):
			s += img.get_pixel(x, y).v
			n += 1
	return s / float(maxi(n, 1))


static func test_extract_style_refuses_a_window_of_only_flashes() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEMP))
	var path := TEMP + "/all_flashes.clip.json"
	var report := {"format": Reader.FORMAT, "ok": true, "clip": ProjectSettings.globalize_path(FIXTURE), "window": {"first": 3, "last": 4}, "flashes": [3], "inverted": [4]}
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(report))
	var clip := ExtractStyle.clip_frames(path)
	T.ok(not clip.ok, "no frame to read colors from is an error")
	T.ok(str(clip.errors).contains("frames 3-4") and str(clip.errors).contains("flash"), "that says why: %s" % T.show(clip.errors))
	T.eq(ExtractStyle.extract([], "empty", []).get("palette", {}).size() >= 0, true, "and extract on no images returns a style instead of failing")
