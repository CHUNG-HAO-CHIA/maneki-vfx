extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Gallery := preload("../../addons/maneki_vfx/tools/gallery.gd")

const SPEC := '{"format": "maneki-vfx/0", "space": "2d", "duration": 0.5, "layers": [{"type": "sprite", "material": {}}]}'

const PASSING_LOG := """vfx/fx.vfx.json: WARNING: layers[1]: a soft edge <0.03> in an anime effect
vfx/fx.vfx.json: godot-only: layers[0].material.nodes.n1: a project shader node
vfx/fx.vfx.json: ok
wrote /tmp/out/sheets/fx@own.png
WARNING: the effect covers under 1% of the frame at its largest: lower preview.extent so it can be judged
MVFX_REPORT {"coverage":[1.0,0.3],"duration":0.567,"errors":[],"godot_only":["layers[0].material.nodes.n1: a project shader node"],"layout":[[4,26,256,192],[264,26,256,192]],"ok":true,"space":"2d","warnings":["layers[1]: a soft edge <0.03> in an anime effect","the effect covers under 1% of the frame at its largest: lower preview.extent so it can be judged"]}
/tmp/out/sheets/fx@own.png
"""

const FAILING_LOG := """/tmp/vfx/broken.vfx.json: ERROR: layers[0].type: unknown layer type "spritee" (did you mean "sprite"?). Layer types: mesh_shell, sprite, burst, trail, screen_flash, distortion
/tmp/vfx/broken.vfx.json: ERROR: layers[1].life: expected a number, got "long"
/tmp/vfx/broken.vfx.json: WARNING: duration: over 3 s
render.sh: not rendered; fix the errors above first.
"""


static func _dir(name: String) -> String:
	var d := Fx.TEMP_DIR.path_join("gallery").path_join(name)
	_rmtree(ProjectSettings.globalize_path(d))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
	return d


static func _rmtree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir := DirAccess.open(path)
	dir.include_hidden = true
	for f in dir.get_files():
		dir.remove(f)
	for sub in dir.get_directories():
		_rmtree(path.path_join(sub))
	DirAccess.remove_absolute(path)


static func _write(path: String, text: String) -> void:
	var p := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()


static func _labels(expanded: Dictionary) -> Array:
	return expanded.styles.map(func(s): return s.label)


static func test_plan_finds_specs_recursively_and_groups_them_by_folder() -> void:
	var root := _dir("plan")
	_write(root + "/a.vfx.json", SPEC)
	_write(root + "/sub/b.vfx.json", SPEC)
	_write(root + "/sub/deeper/c.vfx.json", SPEC)
	_write(root + "/.hidden/d.vfx.json", SPEC)
	_write(root + "/out/e.vfx.json", SPEC)
	_write(root + "/notes.json", "{}")
	var r := Gallery.plan(root, "own", root + "/out", "", false, "fp")
	if not T.ok(r.ok, "plan: %s" % T.show(r.errors)):
		return
	var jobs: Array = r.gallery.jobs
	T.eq(jobs.map(func(j): return j.rel), ["a.vfx.json", "sub/b.vfx.json", "sub/deeper/c.vfx.json"], "every spec under the root, not in a dot folder, not in the out folder")
	T.eq(jobs.map(func(j): return j.group), [".", "sub", "sub/deeper"], "each spec's folder relative to the root")
	T.eq(jobs.map(func(j): return j.fresh), [false, false, false], "nothing rendered yet")
	T.eq([jobs[1].sheet, jobs[1].log, jobs[1].thumb], ["sheets/sub/b@own.png", "sheets/sub/b@own.log", "thumbs/sub/b@own.png"], "a job's files mirror its folder")
	T.eq(jobs[0].spec, ProjectSettings.globalize_path(root + "/a.vfx.json"), "specs are absolute paths")
	var groups := Gallery.effects_by_group(r.gallery)
	T.eq(groups.map(func(g): return g.group), [".", "sub", "sub/deeper"], "one group per folder, the root first")
	T.eq(Gallery.group_title(r.gallery, "sub/deeper"), "plan/sub/deeper", "a group is named from the root folder's name")
	var only := Gallery.plan(root, "own", root + "/out", "deeper", false, "fp")
	T.eq(only.gallery.jobs.map(func(j): return j.name), ["c"], "--only keeps the specs whose path contains the text")
	var none := Gallery.plan(root, "own", root + "/out", "nothing-matches", false, "fp")
	T.ok(not none.ok and str(none.errors).contains("nothing-matches"), "no spec matching is an error: %s" % T.show(none.errors))
	var missing := Gallery.plan(root + "/nope", "own", root + "/out", "", false, "fp")
	T.ok(not missing.ok and str(missing.errors).contains("no such folder"), "a missing folder is an error")


static func test_styles_expand() -> void:
	var builtin := Style.builtin_names()
	if not T.ok(builtin.size() >= 2, "at least two built-in styles to test with"):
		return
	T.eq(_labels(Gallery.expand_styles("own")), ["own"], "own")
	var all: Array = ["own"]
	all.append_array(Array(builtin))
	T.eq(_labels(Gallery.expand_styles("all")), all, "all is own plus every built-in style, in order")
	T.eq(_labels(Gallery.expand_styles("all,%s" % builtin[0])), all, "a style named twice is rendered once")
	T.eq(_labels(Gallery.expand_styles(" %s , own,%s" % [builtin[1], builtin[1]])), [builtin[1], "own"], "a list keeps its order")
	var dir := _dir("styles")
	_write(dir + "/a/my_look.json", "{}")
	_write(dir + "/b/my_look.json", "{}")
	var files := Gallery.expand_styles("%s/a/my_look.json,%s/b/my_look.json" % [dir, dir])
	T.eq(_labels(files), ["my_look", "my_look-2"], "a style file is labeled by its name, made unique")
	T.eq(files.styles[0].ref, ProjectSettings.globalize_path(dir + "/a/my_look.json"), "a style file's ref is its absolute path")
	var bad := Gallery.expand_styles("own,no_such_style")
	T.ok(not bad.ok and str(bad.errors).contains("no_such_style") and str(bad.errors).contains(builtin[0]), "an unknown name is an error listing the built-in styles: %s" % T.show(bad.errors))
	var gone := Gallery.expand_styles(dir + "/missing.json")
	T.ok(not gone.ok and str(gone.errors).contains("not found"), "a missing style file is an error")


static func test_key_follows_the_spec_and_its_style() -> void:
	var dir := _dir("key")
	_write(dir + "/fx.vfx.json", SPEC.replace("\"space\"", "\"style\": \"look.json\", \"space\""))
	_write(dir + "/look.json", '{"name": "look"}')
	_write(dir + "/other.json", '{"name": "other"}')
	var spec := ProjectSettings.globalize_path(dir + "/fx.vfx.json")
	var other := ProjectSettings.globalize_path(dir + "/other.json")
	var own1 := Gallery.job_key(spec, "own", "fp")
	var other1 := Gallery.job_key(spec, other, "fp")
	T.eq(Gallery.job_key(spec, "own", "fp"), own1, "the same inputs give the same key")
	T.ok(own1 != other1, "another style, another key")
	T.ok(Gallery.job_key(spec, "own", "fp2") != own1, "the addon's fingerprint is in the key")
	T.ok(Gallery.job_key(spec, "own", "fp", "cols 8") != own1, "the render options are in the key")
	T.eq(Gallery.style_file(spec, "own"), ProjectSettings.globalize_path(dir + "/look.json"), "own renders with the spec's own style file")
	_write(dir + "/look.json", '{"name": "look", "edge_hardness": 1}')
	var own2 := Gallery.job_key(spec, "own", "fp")
	T.ok(own2 != own1, "the spec's own style file changed: its own-style key changes")
	T.eq(Gallery.job_key(spec, other, "fp"), other1, "a sheet under another style does not depend on the spec's own style file")
	_write(dir + "/other.json", '{"name": "other", "exaggeration": 2}')
	var other2 := Gallery.job_key(spec, other, "fp")
	T.ok(other2 != other1, "the chosen style file changed: its key changes")
	_write(dir + "/fx.vfx.json", SPEC.replace("0.5", "0.6").replace("\"space\"", "\"style\": \"look.json\", \"space\""))
	T.ok(Gallery.job_key(spec, "own", "fp") != own2 and Gallery.job_key(spec, other, "fp") != other2, "the spec changed: every style's key changes")

	var r := Gallery.plan(dir, "own", dir + "/out", "", false, "fp")
	var job: Dictionary = r.gallery.jobs[0]
	T.ok(not job.fresh, "not rendered yet")
	var out := ProjectSettings.globalize_path(dir + "/out")
	_write(out.path_join(job.sheet), "png")
	_write(out.path_join(job.log), PASSING_LOG)
	_write(out.path_join(job.sheet) + ".key", job.key + "\n")
	T.ok(Gallery.plan(dir, "own", dir + "/out", "", false, "fp").gallery.jobs[0].fresh, "sheet, log and key: fresh")
	T.ok(not Gallery.plan(dir, "own", dir + "/out", "", true, "fp").gallery.jobs[0].fresh, "--force: stale")
	T.ok(not Gallery.plan(dir, "own", dir + "/out", "", false, "other-addon").gallery.jobs[0].fresh, "the addon changed: stale")
	_write(dir + "/look.json", '{"name": "look", "edge_hardness": 0.5}')
	T.ok(not Gallery.plan(dir, "own", dir + "/out", "", false, "fp").gallery.jobs[0].fresh, "the style changed: stale")
	_write(dir + "/look.json", '{"name": "look", "edge_hardness": 1}')
	T.ok(Gallery.plan(dir, "own", dir + "/out", "", false, "fp").gallery.jobs[0].fresh, "changed back: fresh again")
	DirAccess.remove_absolute(out.path_join(job.log))
	T.ok(not Gallery.plan(dir, "own", dir + "/out", "", false, "fp").gallery.jobs[0].fresh, "no log: stale")


static func test_key_follows_the_assets() -> void:
	var dir := _dir("assets")
	_write(dir + "/fx.vfx.json", SPEC.replace("\"space\"", "\"assets\": {\"tex\": \"tex.png\"}, \"space\""))
	_write(dir + "/tex.png", "abc")
	var spec := ProjectSettings.globalize_path(dir + "/fx.vfx.json")
	var k1 := Gallery.job_key(spec, "own", "fp")
	_write(dir + "/tex.png", "abcdef")
	var k2 := Gallery.job_key(spec, "own", "fp")
	T.ok(k2 != k1, "an asset the spec names changed size: the key changes")
	_write(dir + "/assets.json", '{"assets": {"noise": "noise.png"}}')
	_write(dir + "/noise.png", "1")
	var k3 := Gallery.job_key(spec, "own", "fp")
	T.ok(k3 != k2, "an asset manifest beside the spec is in the key")
	_write(dir + "/noise.png", "12")
	T.ok(Gallery.job_key(spec, "own", "fp") != k3, "a file the manifest names changed: the key changes")
	T.eq(Array(Gallery.asset_files(spec, ProjectSettings.globalize_path(dir + "/assets.json"))), [ProjectSettings.globalize_path(dir + "/noise.png"), ProjectSettings.globalize_path(dir + "/tex.png")], "the files the manifest and the spec name")


static func test_key_follows_the_style_kit_and_texture_contents() -> void:
	var dir := _dir("kit")
	_write(dir + "/fx.vfx.json", SPEC.replace("\"space\"", "\"assets\": {\"tex\": \"tex.png\"}, \"space\""))
	_write(dir + "/tex.png", "abc")
	_write(dir + "/look/look.json", '{"name": "look", "kit": {"folder": "kit", "streak": "brush.png"}}')
	_write(dir + "/look/kit/spark.png", "spark-1")
	_write(dir + "/look/brush.png", "brush-1")
	var spec := ProjectSettings.globalize_path(dir + "/fx.vfx.json")
	var look := ProjectSettings.globalize_path(dir + "/look/look.json")
	T.eq(Array(Gallery.style_kit_files(look)), [ProjectSettings.globalize_path(dir + "/look/brush.png"), ProjectSettings.globalize_path(dir + "/look/kit/spark.png")], "the kit files: the one it names and its folder's")
	var k1 := Gallery.job_key(spec, look, "fp")
	_write(dir + "/look/kit/spark.png", "spark-2")
	var k2 := Gallery.job_key(spec, look, "fp")
	T.ok(k2 != k1, "an image in the style's kit folder changed: the key changes")
	_write(dir + "/look/brush.png", "brush-2")
	var k3 := Gallery.job_key(spec, look, "fp")
	T.ok(k3 != k2, "a kit image the style names changed: the key changes")
	_write(dir + "/look/kit/smoke.png", "new")
	var k4 := Gallery.job_key(spec, look, "fp")
	T.ok(k4 != k3, "a new image in the kit folder: the key changes")
	T.eq(Gallery.job_key(spec, "own", "fp"), Gallery.job_key(spec, "own", "fp"), "the same files, the same key")
	var own1 := Gallery.job_key(spec, "own", "fp")
	_write(dir + "/tex.png", "xyz")
	T.ok(Gallery.job_key(spec, "own", "fp") != own1, "an asset rewritten at the same size: the key changes")
	T.eq(Gallery.file_stamp(ProjectSettings.globalize_path(dir + "/nope.png")), "missing", "a missing file is stamped missing")


static func test_prune_removes_the_sheets_of_deleted_specs() -> void:
	var root := _dir("prune")
	_write(root + "/a.vfx.json", SPEC)
	_write(root + "/sub/b.vfx.json", SPEC)
	_write(root + "/sub/c.vfx.json", SPEC)
	var out := ProjectSettings.globalize_path(root + "/out")
	var r := Gallery.plan(root, "own", out, "", false, "fp")
	if not T.ok(r.ok, "plan: %s" % T.show(r.errors)):
		return
	T.eq(Gallery.prune(root, out), [], "a new out folder (no gallery.json yet) is left alone")
	_write(out.path_join("gallery.json"), JSON.stringify(r.gallery))
	for job in r.gallery.jobs:
		for f in [job.sheet, job.sheet + ".key", job.log, job.thumb, job.sheet.replace("@own", "@toon")]:
			_write(out.path_join(f), "x")
	_write(out.path_join("sheets/notes.txt"), "mine")
	_write(out.path_join("index.html"), "<html>")
	T.eq(Gallery.prune(root, out), [], "every spec is still there: nothing goes")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(root + "/sub/b.vfx.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(root + "/sub/c.vfx.json"))
	_write(root + "/sub/deeper/c.vfx.json", SPEC)
	var gone := Gallery.prune(root, out)
	T.eq(gone, ["sheets/sub/b@own.log", "sheets/sub/b@own.png", "sheets/sub/b@own.png.key", "sheets/sub/b@toon.png", "sheets/sub/c@own.log", "sheets/sub/c@own.png", "sheets/sub/c@own.png.key", "sheets/sub/c@toon.png", "thumbs/sub/b@own.png", "thumbs/sub/c@own.png"], "every file of b, and of c where it was, every style")
	T.ok(not DirAccess.dir_exists_absolute(out.path_join("sheets/sub")) and not DirAccess.dir_exists_absolute(out.path_join("thumbs/sub")), "the folders that left empty are gone")
	T.ok(FileAccess.file_exists(out.path_join("sheets/a@own.png")) and FileAccess.file_exists(out.path_join("sheets/a@toon.png")) and FileAccess.file_exists(out.path_join("thumbs/a@own.png")), "a's sheets stay, under any style")
	T.ok(FileAccess.file_exists(out.path_join("sheets/notes.txt")) and FileAccess.file_exists(out.path_join("index.html")), "files the gallery does not name are never touched")
	_write(out.path_join("sheets/a2@own.png"), "x")
	_write(out.path_join("gallery.json"), JSON.stringify({"format": Gallery.FORMAT, "root": "/somewhere/else", "jobs": []}))
	T.eq(Gallery.prune(root, out), [], "an out folder that was a gallery of another folder is left alone")


static func test_reads_a_passing_log() -> void:
	var r := Gallery.parse_log(PASSING_LOG)
	T.eq(r.warnings, ["layers[1]: a soft edge <0.03> in an anime effect", "the effect covers under 1% of the frame at its largest: lower preview.extent so it can be judged"], "warnings from the validator and the render, file prefix gone, no repeats")
	T.eq(r.errors, [], "no errors")
	T.eq(r.godot_only, ["layers[0].material.nodes.n1: a project shader node"], "godot-only notes")
	T.eq(r.report.get("space"), "2d", "the report is read")
	T.eq(r.report.get("coverage"), [1.0, 0.3], "with its coverage")


static func test_reads_a_failing_log() -> void:
	var r := Gallery.parse_log(FAILING_LOG)
	T.eq(r.errors, ["layers[0].type: unknown layer type \"spritee\" (did you mean \"sprite\"?). Layer types: mesh_shell, sprite, burst, trail, screen_flash, distortion", "layers[1].life: expected a number, got \"long\""], "the validator's errors, file prefix gone")
	T.eq(r.warnings, ["duration: over 3 s"], "and its warnings")
	T.eq(r.messages, ["not rendered; fix the errors above first."], "render.sh's own message")
	T.eq(r.report, {}, "no report: it never rendered")

	var out := ProjectSettings.globalize_path(_dir("status"))
	var job := {"sheet": "sheets/fx@own.png", "log": "sheets/fx@own.log", "key": "k1"}
	T.eq(Gallery.job_result(job, out).status, "missing", "no log: never rendered")
	_write(out.path_join(job.log), FAILING_LOG)
	var failed := Gallery.job_result(job, out)
	T.eq([failed.status, failed.errors[0]], ["failed", r.errors[0]], "a log and no sheet: failed, with the first error")
	_write(out.path_join(job.log), "render.sh: stopped Godot after 300 s without a result\n")
	T.eq(Gallery.job_result(job, out).errors, ["stopped Godot after 300 s without a result"], "a timeout has its message as the error")
	_write(out.path_join(job.log), PASSING_LOG)
	_write(out.path_join(job.sheet), "png")
	_write(out.path_join(job.sheet) + ".key", "an old key\n")
	T.eq(Gallery.job_result(job, out).status, "failed", "a sheet whose key is not the job's is not this job's sheet")
	_write(out.path_join(job.sheet) + ".key", "k1\n")
	var ok := Gallery.job_result(job, out)
	T.eq([ok.status, ok.errors, ok.warnings.size()], ["ok", [], 2], "sheet and key: ok, with the log's warnings")


static func test_thumbnail_skips_flash_frames() -> void:
	T.eq(Gallery.pick_frame([0.1, 1.0, 0.95, 0.3, 0.2]), 3, "the most covered frame that is not a flash")
	T.eq(Gallery.pick_frame([1.0, 1.0, 0.89]), 2, "0.89 is not a flash")
	T.eq(Gallery.pick_frame([1.0, 0.95, 1.0]), 1, "every frame a flash: the least covered")
	T.eq(Gallery.pick_frame([0.0, 0.0]), 0, "nothing shows: the first frame")
	T.eq(Gallery.pick_frame([]), -1, "no frames")
	var layout := [[4, 26, 256, 192], [264, 26, 256, 192], [524, 26, 256, 192]]
	T.eq(Gallery.thumb_rect({"coverage": [1.0, 0.4, 0.2], "layout": layout}), Rect2i(264, 26, 256, 192), "the chosen frame's tile")
	T.eq(Gallery.thumb_rect({"coverage": [0.4]}), Rect2i(), "no layout: no tile")
	var sheet := Image.create(800, 300, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 1))
	sheet.fill_rect(Rect2i(264, 26, 256, 192), Color(1, 0, 0))
	var thumb := Gallery.make_thumb(sheet, Rect2i(264, 26, 256, 192))
	T.eq(thumb.get_size(), Gallery.THUMB, "a thumbnail is THUMB in size")
	T.near(thumb.get_pixel(2, 2), Color(1, 0, 0), "cropped to the tile", 0.02)
	var whole := Gallery.make_thumb(sheet, Rect2i())
	T.eq(whole.get_size(), Gallery.THUMB, "the whole sheet, fitted")
	T.near(whole.get_pixel(int(Gallery.THUMB.x * 0.5), 0), Color(0, 0, 0), "letterboxed", 0.02)


static func test_index_page_shows_failures_escapes_and_links_relatively() -> void:
	var job := func(rel: String, group: String, name: String, style: String) -> Dictionary:
		var top := "" if group == "." else group + "/"
		return {"spec": "/x/vfx/" + rel, "rel": rel, "group": group, "name": name, "style": style, "style_ref": style, "own_style": "",
			"sheet": "sheets/%s%s@%s.png" % [top, name, style], "log": "sheets/%s%s@%s.log" % [top, name, style],
			"thumb": "thumbs/%s%s@%s.png" % [top, name, style], "key": "k", "fresh": false}
	var gallery := {"format": Gallery.FORMAT, "root": "/x/vfx", "out": "/x/out", "only": "", "styles": [{"label": "own", "ref": "own"}, {"label": "toon", "ref": "toon"}],
		"jobs": [job.call("fire.vfx.json", ".", "fire", "own"), job.call("fire.vfx.json", ".", "fire", "toon"),
			job.call("sub dir/bad.vfx.json", "sub dir", "bad", "own"), job.call("sub dir/bad.vfx.json", "sub dir", "bad", "toon")]}
	var ok := {"status": "ok", "warnings": ["glow <b>too</b> strong & bright"], "errors": [], "godot_only": [], "messages": [], "report": {"space": "3d", "duration": 0.8}}
	var bad := {"status": "failed", "warnings": [], "errors": ["layers[0].type: unknown layer type \"spritee\" <oops>"], "godot_only": [], "messages": [], "report": {}}
	var html := Gallery.build_html(gallery, [ok, ok.duplicate(true), bad, bad.duplicate(true)], ["overview.png"])
	T.ok(html.contains("FAILED"), "the failed effect says FAILED")
	T.ok(html.contains("unknown layer type &quot;spritee&quot; &lt;oops&gt;"), "with its error, escaped")
	T.ok(html.contains("glow &lt;b&gt;too&lt;/b&gt; strong &amp; bright"), "warnings are escaped")
	T.eq(html.count("<li class=\"err\">ERROR: layers[0].type"), 1, "an error every style shares is listed once")
	T.eq(html.count("<li class=\"warn\">glow"), 1, "and so is a shared warning")
	T.ok(not html.contains("<oops>") and not html.contains("<b>too"), "no raw markup from a message")
	T.ok(html.contains("vfx/sub dir</h2>") and html.contains("vfx</h2>"), "one header per folder")
	T.ok(html.contains("4 sheets: 2 ok, 2 failed"), "the counts")
	T.ok(html.contains("3d &middot; 0.80 s"), "space and duration from the report")
	T.ok(html.contains("<img src=\"thumbs/fire%40own.png\""), "a thumbnail per sheet")
	T.ok(html.contains("href=\"sheets/fire%40toon.png\""), "linking to the full sheet")
	T.ok(html.contains("href=\"sheets/sub%20dir/bad%40own.log\""), "a failed sheet links its log, the path encoded")
	T.ok(not html.contains("<script") and not html.contains("<link"), "self-contained: no scripts, no external stylesheets")
	T.ok(not html.contains("/x/"), "no absolute path anywhere on the page")
	var links := RegEx.create_from_string("(?:src|href)=\"([^\"]*)\"").search_all(html)
	T.ok(links.size() >= 8, "found the page's links (%d)" % links.size())
	for m in links:
		var u := m.get_string(1)
		T.ok(u != "" and not u.begins_with("/") and not u.contains("://") and not u.contains(".."), "a relative link: %s" % u)


static func test_old_overview_pages_go_only_from_a_gallery_folder() -> void:
	var dir := ProjectSettings.globalize_path("user://mvfx_tests/gallery_pages")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for f in ["overview.png", "overview-2.png", "overview_notes.png", "overview-old.png"]:
		FileAccess.open(dir.path_join(f), FileAccess.WRITE).store_string("x")
	T.eq(Gallery.remove_old_pages(dir), PackedStringArray(), "a folder with no gallery.json loses nothing")
	FileAccess.open(dir.path_join("gallery.json"), FileAccess.WRITE).store_string(JSON.stringify({"format": "something-else"}))
	T.eq(Gallery.remove_old_pages(dir), PackedStringArray(), "nor one whose gallery.json is not a gallery's")
	FileAccess.open(dir.path_join("gallery.json"), FileAccess.WRITE).store_string(JSON.stringify({"format": Gallery.FORMAT}))
	var gone := Gallery.remove_old_pages(dir)
	gone.sort()
	T.eq(gone, PackedStringArray(["overview-2.png", "overview.png"]), "a gallery's folder loses its pages")
	T.ok(FileAccess.file_exists(dir.path_join("overview_notes.png")) and FileAccess.file_exists(dir.path_join("overview-old.png")), "and keeps files that only start like one")
