extends SceneTree

const Spec := preload("../runtime/spec.gd")
const Style := preload("../runtime/style.gd")

const FORMAT := "maneki-vfx-gallery/0"
const USAGE := "usage: gallery.gd -- plan --dir <folder> --out <dir> [--styles own|all|<name or style.json>,...] [--only <substring>] [--force]\n       gallery.gd -- index --out <dir>   (with a window)"
const RENDER_OPTIONS := "render.sh defaults: cols 6, tile 256x192"
const FINGERPRINT_PATHS := [
	"runtime", "catalog/catalog.json", "styles", "maneki_vfx.gd", "tools/render.gd", "tools/render.tscn",
	"tools/stage.gd", "tools/stage_model.gd", "tools/model.gd", "tools/reference_sheet.gd",
]
const MAX_DEPTH := 16

const FLASH_COVERAGE := 0.9
const THUMB := Vector2i(192, 144)
const MAX_PAGE_H := 15000

const PAD := 12
const NAME_W := 248
const CELL_GAP := 8
const TITLE_H := 46
const GROUP_H := 40
const ROW_PAD := 6
const ROW_H := 144 + 2 * 6
const BATCH := 16

const BG := Color(0.063, 0.067, 0.078)
const HEAD_BG := Color(0.105, 0.11, 0.13)
const LINE := Color(0.16, 0.17, 0.2)
const TEXT := Color(0.88, 0.89, 0.92)
const DIM := Color(0.56, 0.58, 0.64)
const OK_C := Color(0.5, 0.8, 0.55)
const WARN_C := Color(0.92, 0.76, 0.4)
const BAD_C := Color(1.0, 0.52, 0.52)
const FAIL_BG := Color(0.2, 0.06, 0.07)

var _mode := ""
var _done := false
var _log = null
var _bold: FontVariation


func _initialize() -> void:
	if ClassDB.class_exists("Logger"):
		var script = load("res://addons/maneki_vfx/tools/error_log.gd")
		if script != null:
			_log = script.new()
			OS.call("add_logger", _log)
	var argv := OS.get_cmdline_user_args()
	var cmd: String = argv[0] if argv.size() > 0 else ""
	if cmd == "-h" or cmd == "--help":
		print(USAGE)
		_end(0)
		return
	_mode = cmd
	if cmd == "plan":
		_end(run_plan(argv.slice(1)))
	elif cmd == "index":
		_index.call_deferred(argv.slice(1))
	else:
		printerr("gallery: %s\n%s" % ["no command given" if cmd == "" else "unknown command " + cmd, USAGE])
		_end(2)


func _process(_delta: float) -> bool:
	if _done:
		return false
	if _mode != "index" or (_log != null and not _log.script_errors.is_empty()):
		printerr("gallery: stopped on an internal error (see the lines above)")
		_end(2)
	return false


func _end(code: int) -> void:
	_done = true
	quit(code)


static func parse_args(argv: PackedStringArray) -> Dictionary:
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


static func abs_path(p: String) -> String:
	var out := p
	if p.begins_with("res://") or p.begins_with("user://"):
		out = ProjectSettings.globalize_path(p)
	elif not p.is_absolute_path():
		out = ProjectSettings.globalize_path("res://").path_join(p)
	out = out.simplify_path()
	if out.length() > 1:
		out = out.trim_suffix("/")
	return out


static func parse_json(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return parse_json(FileAccess.get_file_as_string(path))


static func _bytes(path: String) -> PackedByteArray:
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)


static func _write_text(path: String, text: String) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


static func _feed(ctx: HashingContext, label: String, data: PackedByteArray) -> void:
	ctx.update(("%s:%d\n" % [label, data.size()]).to_utf8_buffer())
	if not data.is_empty():
		ctx.update(data)


static func _add(list: Array, item: String) -> void:
	if item != "" and not (item in list):
		list.append(item)


static func find_specs(root: String, skip: Array = []) -> PackedStringArray:
	var out := PackedStringArray()
	_walk(root, skip, out, 0)
	out.sort()
	return out


static func _walk(dir_path: String, skip: Array, out: PackedStringArray, depth: int) -> void:
	if depth > MAX_DEPTH or not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".vfx.json"):
			out.append(dir_path.path_join(f))
	for sub in dir.get_directories():
		var p := dir_path.path_join(sub)
		if sub.begins_with(".") or p in skip:
			continue
		_walk(p, skip, out, depth + 1)


static func group_of(root: String, spec_path: String) -> String:
	var d := spec_path.trim_prefix(root.path_join("")).get_base_dir()
	return "." if d == "" else d


static func name_of(spec_path: String) -> String:
	return spec_path.get_file().trim_suffix(".json").trim_suffix(".vfx")


static func expand_styles(arg: String) -> Dictionary:
	var styles: Array = []
	var errors: Array = []
	var seen := {}
	var labels := {}
	var builtin := Style.builtin_names()
	for raw in arg.split(","):
		var word := raw.strip_edges()
		if word == "":
			continue
		var refs: Array = [word]
		if word == "all":
			refs = ["own"]
			refs.append_array(Array(builtin))
		for r in refs:
			var ref: String = r
			var label := ref
			if ref.ends_with(".json"):
				ref = abs_path(ref)
				if not FileAccess.file_exists(ref):
					errors.append("style file not found: %s" % ref)
					continue
				label = ref.get_file().get_basename()
			elif ref != "own" and not (ref in builtin):
				errors.append("no built-in style named \"%s\" (built-in: %s; or give a style file ending in .json)" % [ref, ", ".join(builtin)])
				continue
			if seen.has(ref):
				continue
			seen[ref] = true
			var base := label
			var k := 2
			while labels.has(label):
				label = "%s-%d" % [base, k]
				k += 1
			labels[label] = true
			styles.append({"label": label, "ref": ref})
	if styles.is_empty() and errors.is_empty():
		errors.append("no styles given")
	return {"ok": errors.is_empty(), "errors": errors, "styles": styles}


static func style_file(spec_path: String, style_ref: String) -> String:
	var ref := style_ref
	if ref == "own":
		var raw = read_json(spec_path)
		ref = raw["style"] if raw is Dictionary and raw.get("style") is String else ""
		if ref.ends_with(".json"):
			return Spec.resolve_path(ref, spec_path.get_base_dir())
	if ref == "":
		return ""
	if ref.ends_with(".json"):
		return ref
	return Spec.STYLES_DIR.path_join(ref + ".json")


static func asset_files(spec_path: String, manifest: String) -> PackedStringArray:
	var out := PackedStringArray()
	if manifest != "":
		var m = read_json(manifest)
		if m is Dictionary:
			var mdir := manifest.get_base_dir()
			if m.get("assets") is Dictionary:
				for name in m["assets"]:
					_add_asset(out, m["assets"][name], "path", mdir)
			if m.get("nodes") is Dictionary:
				for name in m["nodes"]:
					_add_asset(out, m["nodes"][name], "include", mdir)
	var raw = read_json(spec_path)
	if raw is Dictionary and raw.get("assets") is Dictionary:
		for name in raw["assets"]:
			_add_asset(out, raw["assets"][name], "path", spec_path.get_base_dir())
	out.sort()
	return out


static func _add_asset(out: PackedStringArray, entry, field: String, base_dir: String) -> void:
	var p = entry
	if entry is Dictionary:
		p = entry.get(field)
	if p is String and p != "":
		var resolved := Spec.resolve_path(p, base_dir)
		if not out.has(resolved):
			out.append(resolved)


static func addon_fingerprint(addon_dir: String = Spec.ADDON_DIR) -> String:
	var files := PackedStringArray()
	for rel in FINGERPRINT_PATHS:
		var p := addon_dir.path_join(rel)
		if DirAccess.dir_exists_absolute(p):
			_all_files(p, files, 0)
		elif FileAccess.file_exists(p):
			files.append(p)
	files.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for f in files:
		_feed(ctx, f.trim_prefix(addon_dir), _bytes(f))
	return ctx.finish().hex_encode()


static func _all_files(dir_path: String, out: PackedStringArray, depth: int) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null or depth > MAX_DEPTH:
		return
	for f in dir.get_files():
		out.append(dir_path.path_join(f))
	for sub in dir.get_directories():
		_all_files(dir_path.path_join(sub), out, depth + 1)


static func style_kit_files(style_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	var raw = read_json(style_path) if style_path != "" else null
	if not (raw is Dictionary):
		return out
	var kit = Style.check(raw, style_path).style.get("kit", {})
	if kit is Dictionary:
		for name in kit:
			if kit[name] is Dictionary and kit[name].get("path") is String and not out.has(kit[name]["path"]):
				out.append(kit[name]["path"])
	out.sort()
	return out


static func file_stamp(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "missing"
	return FileAccess.get_sha256(path)


static func job_key(spec_path: String, style_ref: String, fingerprint: String, options: String = RENDER_OPTIONS) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	_feed(ctx, "format", FORMAT.to_utf8_buffer())
	_feed(ctx, "addon", fingerprint.to_utf8_buffer())
	_feed(ctx, "options", options.to_utf8_buffer())
	_feed(ctx, "spec", _bytes(spec_path))
	_feed(ctx, "style-ref", style_ref.to_utf8_buffer())
	var sf := style_file(spec_path, style_ref)
	if sf == "":
		_feed(ctx, "style", "none".to_utf8_buffer())
	elif FileAccess.file_exists(sf):
		_feed(ctx, "style", _bytes(sf))
		for f in style_kit_files(sf):
			_feed(ctx, "kit " + f, file_stamp(f).to_utf8_buffer())
	else:
		_feed(ctx, "style", ("missing " + sf).to_utf8_buffer())
	var manifest := Spec.find_manifest(spec_path.get_base_dir())
	_feed(ctx, "manifest-path", manifest.to_utf8_buffer())
	if manifest != "":
		_feed(ctx, "manifest", _bytes(manifest))
	for f in asset_files(spec_path, manifest):
		_feed(ctx, "asset " + f, file_stamp(f).to_utf8_buffer())
	return ctx.finish().hex_encode()


static func is_fresh(sheet: String, log_path: String, key: String) -> bool:
	if not (FileAccess.file_exists(sheet) and FileAccess.file_exists(log_path) and FileAccess.file_exists(sheet + ".key")):
		return false
	return FileAccess.get_file_as_string(sheet + ".key").strip_edges() == key


static func job_file(top: String, group: String, name: String, label: String, ext: String) -> String:
	var dir := top if group == "." else top.path_join(group)
	return dir.path_join("%s@%s.%s" % [name, label, ext])


static func plan(root_in: String, styles_arg: String, out_in: String, only: String = "", force: bool = false, fingerprint: String = "") -> Dictionary:
	var result := {"ok": false, "errors": [], "gallery": {}}
	var root := abs_path(root_in)
	var out := abs_path(out_in)
	if not DirAccess.dir_exists_absolute(root):
		result.errors.append("no such folder: %s" % root)
		return result
	var st := expand_styles(styles_arg)
	if not st.ok:
		result.errors.append_array(st.errors)
		return result
	var specs := PackedStringArray()
	for s in find_specs(root, [out]):
		if only == "" or s.trim_prefix(root.path_join("")).contains(only):
			specs.append(s)
	if specs.is_empty():
		result.errors.append("no *.vfx.json under %s%s" % [root, (" whose path contains \"%s\"" % only) if only != "" else ""])
		return result
	var fp := fingerprint if fingerprint != "" else addon_fingerprint()
	var entries: Array = []
	for s in specs:
		entries.append({"spec": s, "group": group_of(root, s), "name": name_of(s)})
	entries.sort_custom(_entry_before)
	var jobs: Array = []
	for e in entries:
		var raw = read_json(e.spec)
		var own_style: String = raw["style"] if raw is Dictionary and raw.get("style") is String else ""
		for style in st.styles:
			var key := job_key(e.spec, style.ref, fp)
			var job := {
				"spec": e.spec, "rel": e.spec.trim_prefix(root.path_join("")), "group": e.group, "name": e.name,
				"style": style.label, "style_ref": style.ref, "own_style": own_style,
				"sheet": job_file("sheets", e.group, e.name, style.label, "png"),
				"log": job_file("sheets", e.group, e.name, style.label, "log"),
				"thumb": job_file("thumbs", e.group, e.name, style.label, "png"),
				"key": key,
			}
			job["fresh"] = not force and is_fresh(out.path_join(job.sheet), out.path_join(job.log), key)
			jobs.append(job)
	result.gallery = {"format": FORMAT, "root": root, "out": out, "only": only, "styles": st.styles, "fingerprint": fp, "jobs": jobs}
	result.ok = true
	return result


static func prune(root_in: String, out_in: String) -> Array:
	var removed: Array = []
	var root := abs_path(root_in)
	var out := abs_path(out_in)
	var previous = read_json(out.path_join("gallery.json"))
	if not (previous is Dictionary) or previous.get("format") != FORMAT or str(previous.get("root", "")) != root:
		return removed
	var names := {}
	for s in find_specs(root, [out]):
		var g := group_of(root, s)
		if not names.has(g):
			names[g] = {}
		names[g][name_of(s)] = true
	for top in ["sheets", "thumbs"]:
		_prune_dir(out.path_join(top), ".", names, out, removed)
	removed.sort()
	return removed


static func _prune_dir(dir_path: String, group: String, names: Dictionary, out: String, removed: Array) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	var here: Dictionary = names.get(group, {})
	for f in dir.get_files():
		if not (f.ends_with(".png") or f.ends_with(".log") or f.ends_with(".png.key")) or not f.contains("@"):
			continue
		var kept := false
		for n in here:
			kept = kept or f.begins_with(str(n) + "@")
		if not kept and dir.remove(f) == OK:
			removed.append(dir_path.path_join(f).trim_prefix(out.path_join("")))
	for sub in dir.get_directories():
		if sub.begins_with("."):
			continue
		var p := dir_path.path_join(sub)
		_prune_dir(p, sub if group == "." else group.path_join(sub), names, out, removed)
		var left := DirAccess.open(p)
		if left != null and left.get_files().is_empty() and left.get_directories().is_empty():
			DirAccess.remove_absolute(p)


static func _entry_before(a: Dictionary, b: Dictionary) -> bool:
	if (a.group == ".") != (b.group == "."):
		return a.group == "."
	if a.group != b.group:
		return a.group < b.group
	return a.name < b.name


static func run_plan(argv: PackedStringArray) -> int:
	var args := parse_args(argv)
	if not args.has("dir") or not args.has("out"):
		printerr("gallery: plan needs --dir and --out\n%s" % USAGE)
		return 2
	var r := plan(args["dir"], args.get("styles", "own"), args["out"], args.get("only", ""), args.has("force"))
	if not r.ok:
		for e in r.errors:
			printerr("gallery: ", e)
		return 2
	var g: Dictionary = r.gallery
	var out: String = g.out
	var pruned := prune(g.root, out)
	for f in pruned:
		print("MVFX_PRUNED\t", f)
	if not _write_text(out.path_join("gallery.json"), JSON.stringify(g, "\t") + "\n"):
		printerr("gallery: cannot write %s" % out.path_join("gallery.json"))
		return 2
	var stale := 0
	for job in g.jobs:
		var fields := [out.path_join(job.sheet), out.path_join(job.log), job.key, "%s @ %s" % [job.rel, job.style]]
		print("\t".join(PackedStringArray(["MVFX_FRESH" if job.fresh else "MVFX_JOB", job.spec, job.style_ref] + fields)))
		if not job.fresh:
			stale += 1
	var labels: Array = g.styles.map(func(s): return s.label)
	var spec_count: int = effects_by_group(g).reduce(func(n, grp): return n + grp.effects.size(), 0)
	print("MVFX_PLAN ", JSON.stringify({
		"gallery": out.path_join("gallery.json"), "jobs": g.jobs.size(), "stale": stale, "pruned": pruned.size(),
		"specs": spec_count, "styles": labels,
	}))
	return 0


static func parse_log(text: String) -> Dictionary:
	var r := {"warnings": [], "errors": [], "godot_only": [], "messages": [], "report": {}}
	var prefixed := RegEx.create_from_string("^(.+?): (ERROR|WARNING|godot-only): (.*)$")
	for raw in text.split("\n"):
		var line := raw.strip_edges(false, true)
		if line.begins_with("MVFX_REPORT "):
			var rep = parse_json(line.substr(12))
			if rep is Dictionary:
				r.report = rep
		elif line.begins_with("ERROR: "):
			_add(r.errors, line.substr(7))
		elif line.begins_with("WARNING: "):
			_add(r.warnings, line.substr(9))
		elif line.begins_with("render.sh: "):
			_add(r.messages, line.substr(11))
		else:
			var m := prefixed.search(line)
			if m != null:
				var kind := m.get_string(2)
				var what := m.get_string(3)
				_add(r.errors if kind == "ERROR" else (r.warnings if kind == "WARNING" else r.godot_only), what)
	var rep: Dictionary = r.report
	for k in ["errors", "warnings", "godot_only"]:
		if rep.get(k) is Array:
			for item in rep[k]:
				_add(r[k], str(item))
	return r


static func job_result(job: Dictionary, out: String) -> Dictionary:
	var sheet := out.path_join(job.sheet)
	var log_path := out.path_join(job.log)
	var r := {"status": "missing", "warnings": [], "errors": [], "godot_only": [], "messages": [], "report": {}}
	if FileAccess.file_exists(log_path):
		r.merge(parse_log(FileAccess.get_file_as_string(log_path)), true)
		r.status = "failed"
	if FileAccess.file_exists(sheet) and FileAccess.file_exists(sheet + ".key") and FileAccess.get_file_as_string(sheet + ".key").strip_edges() == job.key:
		r.status = "ok"
	elif r.status == "failed" and r.errors.is_empty():
		for m in r.messages:
			_add(r.errors, m)
		if r.errors.is_empty():
			r.errors.append("the render did not finish; see its log")
	elif r.status == "missing":
		r.errors.append("not rendered (no log): run gallery.sh again")
	return r


static func pick_frame(coverage: Array) -> int:
	var best := -1
	var best_c := -1.0
	for i in coverage.size():
		var c := float(coverage[i])
		if c < FLASH_COVERAGE and c > best_c:
			best = i
			best_c = c
	if best == -1 and not coverage.is_empty():
		best = 0
		for i in coverage.size():
			if float(coverage[i]) < float(coverage[best]):
				best = i
	return best


static func thumb_rect(report: Dictionary) -> Rect2i:
	var cov = report.get("coverage", [])
	var layout = report.get("layout", [])
	if not (cov is Array) or not (layout is Array):
		return Rect2i()
	var i := pick_frame(cov)
	if i < 0 or i >= layout.size() or not (layout[i] is Array) or layout[i].size() != 4:
		return Rect2i()
	var r: Array = layout[i]
	return Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))


static func make_thumb(sheet: Image, rect: Rect2i) -> Image:
	var bounds := Rect2i(Vector2i.ZERO, sheet.get_size())
	var area := rect.intersection(bounds) if rect.has_area() else bounds
	if not area.has_area():
		area = bounds
	var img := sheet.get_region(area)
	img.convert(Image.FORMAT_RGBA8)
	var s := minf(float(THUMB.x) / img.get_width(), float(THUMB.y) / img.get_height())
	var size := Vector2i(maxi(int(round(img.get_width() * s)), 1), maxi(int(round(img.get_height() * s)), 1))
	img.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	if size == THUMB:
		return img
	var out := Image.create(THUMB.x, THUMB.y, false, Image.FORMAT_RGBA8)
	out.fill(Color.BLACK)
	out.blit_rect(img, Rect2i(Vector2i.ZERO, size), (THUMB - size) / 2)
	return out


static func effects_by_group(gallery: Dictionary) -> Array:
	var groups: Array = []
	var by_group := {}
	var by_spec := {}
	var jobs: Array = gallery.get("jobs", [])
	for i in jobs.size():
		var job: Dictionary = jobs[i]
		if not by_group.has(job.group):
			by_group[job.group] = {"group": job.group, "effects": []}
			groups.append(by_group[job.group])
		if not by_spec.has(job.spec):
			by_spec[job.spec] = {"rel": job.rel, "name": job.name, "spec": job.spec, "own_style": job.get("own_style", ""), "jobs": []}
			by_group[job.group].effects.append(by_spec[job.spec])
		by_spec[job.spec].jobs.append(i)
	return groups


static func group_title(gallery: Dictionary, group: String) -> String:
	var top := str(gallery.get("root", "")).get_file()
	if top == "":
		top = "."
	return top if group == "." else top.path_join(group)


static func effect_summary(effect: Dictionary, results: Array) -> Dictionary:
	var out := {"space": "", "duration": -1.0, "warnings": [], "failed": 0}
	for i in effect.jobs:
		var r: Dictionary = results[i]
		var rep: Dictionary = r.report
		if out.space == "" and rep.has("space"):
			out.space = str(rep.space)
		if out.duration < 0.0 and (rep.get("duration") is float or rep.get("duration") is int):
			out.duration = float(rep.duration)
		for w in r.warnings:
			_add(out.warnings, w)
		if r.status != "ok":
			out.failed += 1
	return out


static func count(n: int, word: String) -> String:
	return "%d %s%s" % [n, word, "" if n == 1 else "s"]


static func html_escape(s: String) -> String:
	return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&#39;")


static func url(rel: String) -> String:
	var parts := PackedStringArray()
	for p in rel.split("/"):
		parts.append(p.uri_encode())
	return html_escape("/".join(parts))


static func _style_caption(job: Dictionary) -> String:
	if job.style_ref == "own":
		return "own (%s)" % job.own_style if job.get("own_style", "") != "" else "own (no style)"
	return job.style


const CSS := """
:root { color-scheme: dark; }
* { box-sizing: border-box; }
body { margin: 0; padding: 20px 16px 48px; background: #101114; color: #dcdde2; font: 14px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; }
main { max-width: 1600px; margin: 0 auto; }
h1 { font-size: 21px; margin: 0 0 4px; }
.sub, .meta, figcaption { color: #8f929c; }
.sub { margin: 0 0 6px; }
nav { margin: 10px 0 0; display: flex; flex-wrap: wrap; gap: 6px 14px; }
a { color: #8fb8ff; text-decoration: none; }
a:hover { text-decoration: underline; }
h2 { font-size: 17px; margin: 30px 0 10px; padding-bottom: 6px; border-bottom: 1px solid #2a2c33; }
.fx { margin: 0 0 14px; padding: 12px 14px; background: #16171b; border: 1px solid #22242a; border-radius: 6px; }
.fx h3 { font-size: 15px; margin: 0; }
.meta { font-size: 12px; margin: 2px 0 0; overflow-wrap: anywhere; }
.tag { font-size: 12px; font-weight: 600; margin-left: 8px; }
.okc { color: #7fcc8c; } .warnc { color: #e8c266; } .badc { color: #ff8585; }
.cells { display: flex; flex-wrap: wrap; gap: 10px; margin: 10px 0 4px; }
figure { margin: 0; width: 192px; }
figure img { display: block; width: 192px; height: 144px; background: #000; border-radius: 3px; }
figcaption { font-size: 12px; margin-top: 3px; overflow-wrap: anywhere; }
.fail { width: 192px; height: 144px; padding: 10px; background: #331014; border: 1px solid #5a1f26; border-radius: 3px; color: #ffb3b3; font-size: 12px; overflow: hidden; overflow-wrap: anywhere; }
.fail b { display: block; font-size: 15px; color: #ff8585; margin-bottom: 4px; }
.notes { font-size: 13px; margin-top: 6px; }
.notes p { margin: 8px 0 2px; color: #b4b7c0; font-weight: 600; }
.notes ul { margin: 0; padding-left: 20px; }
.notes li { margin: 1px 0; overflow-wrap: anywhere; }
li.err { color: #ff9a9a; } li.warn { color: #e8c266; } li.note { color: #9aa0ad; }
"""


static func build_html(gallery: Dictionary, results: Array, pages: Array) -> String:
	var groups := effects_by_group(gallery)
	var jobs: Array = gallery.get("jobs", [])
	var styles: Array = gallery.get("styles", [])
	var n_ok := 0
	for r in results:
		if r.status == "ok":
			n_ok += 1
	var n_fx := 0
	for g in groups:
		n_fx += g.effects.size()
	var title := "maneki-vfx gallery: " + group_title(gallery, ".")
	var h := PackedStringArray()
	h.append("<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">")
	h.append("<title>%s</title>\n<style>%s</style>\n</head>\n<body>\n<main>" % [html_escape(title), CSS])
	h.append("<h1>%s</h1>" % html_escape(title))
	var labels: Array = styles.map(func(s): return str(s.label))
	h.append("<p class=\"sub\">%s &middot; %s (%s) &middot; %s: %d ok, %d failed%s</p>" % [
		count(n_fx, "effect"), count(styles.size(), "style"),
		html_escape(", ".join(PackedStringArray(labels))), count(jobs.size(), "sheet"), n_ok,
		jobs.size() - n_ok,
		(" &middot; only paths containing &quot;%s&quot;" % html_escape(str(gallery.only))) if str(gallery.get("only", "")) != "" else "",
	])
	var links := PackedStringArray()
	for p in pages:
		links.append("<a href=\"%s\">%s</a>" % [url(p), html_escape(p)])
	h.append("<p class=\"sub\">Overview: %s. Click a frame for its whole contact sheet.</p>" % ", ".join(links))
	h.append("<nav>")
	for gi in groups.size():
		h.append("<a href=\"#g%d\">%s</a>" % [gi + 1, html_escape(group_title(gallery, groups[gi].group))])
	h.append("</nav>")
	for gi in groups.size():
		var g: Dictionary = groups[gi]
		h.append("<h2 id=\"g%d\">%s</h2>" % [gi + 1, html_escape(group_title(gallery, g.group))])
		for fx in g.effects:
			h.append(_effect_html(gallery, fx, jobs, results))
	h.append("</main>\n</body>\n</html>\n")
	return "\n".join(h)


static func _effect_html(gallery: Dictionary, fx: Dictionary, jobs: Array, results: Array) -> String:
	var sm := effect_summary(fx, results)
	var h := PackedStringArray()
	h.append("<section class=\"fx\">")
	var tag := ""
	if sm.failed > 0:
		tag = "<span class=\"tag badc\">%s</span>" % ("FAILED" if sm.failed == fx.jobs.size() else "%d of %d FAILED" % [sm.failed, fx.jobs.size()])
	if not sm.warnings.is_empty():
		tag += "<span class=\"tag warnc\">%d warning%s</span>" % [sm.warnings.size(), "" if sm.warnings.size() == 1 else "s"]
	elif sm.failed == 0:
		tag += "<span class=\"tag okc\">ok</span>"
	h.append("<h3>%s%s</h3>" % [html_escape(fx.name), tag])
	var meta := PackedStringArray([html_escape(group_title(gallery, ".").path_join(fx.rel))])
	if sm.space != "":
		meta.append(html_escape(sm.space))
	if sm.duration >= 0.0:
		meta.append("%.2f s" % sm.duration)
	if fx.own_style != "":
		meta.append("its own style: " + html_escape(fx.own_style))
	h.append("<p class=\"meta\">%s</p>" % " &middot; ".join(meta))
	h.append("<div class=\"cells\">")
	for i in fx.jobs:
		var job: Dictionary = jobs[i]
		var r: Dictionary = results[i]
		var cap := html_escape(_style_caption(job))
		var log_link := " &middot; <a href=\"%s\">log</a>" % url(job.log)
		if r.status == "ok":
			var n: int = r.warnings.size()
			var w := (" &middot; <span class=\"warnc\">%d warning%s</span>" % [n, "" if n == 1 else "s"]) if n > 0 else ""
			h.append("<figure><a href=\"%s\"><img src=\"%s\" width=\"192\" height=\"144\" alt=\"%s\" loading=\"lazy\"></a><figcaption>%s%s%s</figcaption></figure>" % [url(job.sheet), url(job.thumb), html_escape("%s, %s" % [fx.name, job.style]), cap, w, log_link])
		else:
			var first: String = r.errors[0] if not r.errors.is_empty() else "failed"
			var word := "NOT RENDERED" if r.status == "missing" else "FAILED"
			h.append("<figure><div class=\"fail\"><b>%s</b>%s</div><figcaption>%s%s</figcaption></figure>" % [word, html_escape(first.left(400)), cap, log_link if r.status != "missing" else ""])
	h.append("</div>")
	var common_errors: Array = []
	var common: Array = []
	if fx.jobs.size() > 1:
		var first_r: Dictionary = results[fx.jobs[0]]
		for e in first_r.errors:
			if fx.jobs.all(func(i): return e in results[i].errors):
				common_errors.append(e)
		for w in sm.warnings:
			if fx.jobs.all(func(i): return w in results[i].warnings or results[i].status != "ok"):
				common.append(w)
	var notes := PackedStringArray()
	if not common_errors.is_empty() or not common.is_empty():
		notes.append("<p>Every style</p><ul>")
		for e in common_errors:
			notes.append("<li class=\"err\">ERROR: %s</li>" % html_escape(e))
		for w in common:
			notes.append("<li class=\"warn\">%s</li>" % html_escape(w))
		notes.append("</ul>")
	for i in fx.jobs:
		var r: Dictionary = results[i]
		var items := PackedStringArray()
		for e in r.errors:
			if not (e in common_errors):
				items.append("<li class=\"err\">ERROR: %s</li>" % html_escape(e))
		for w in r.warnings:
			if not (w in common):
				items.append("<li class=\"warn\">%s</li>" % html_escape(w))
		if not items.is_empty():
			notes.append("<p>%s</p><ul>%s</ul>" % [html_escape(_style_caption(jobs[i])), "".join(items)])
	var godot_only: Array = []
	for i in fx.jobs:
		for g in results[i].godot_only:
			_add(godot_only, g)
	if not godot_only.is_empty():
		notes.append("<p>Godot only</p><ul>")
		for g in godot_only:
			notes.append("<li class=\"note\">%s</li>" % html_escape(g))
		notes.append("</ul>")
	if not notes.is_empty():
		h.append("<div class=\"notes\">%s</div>" % "".join(notes))
	h.append("</section>")
	return "\n".join(h)


func _index(argv: PackedStringArray) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	var args := parse_args(argv)
	if not args.has("out"):
		printerr("gallery: index needs --out\n%s" % USAGE)
		_end(2)
		return
	var out := abs_path(args["out"])
	var gallery = read_json(out.path_join("gallery.json"))
	if not (gallery is Dictionary) or gallery.get("format") != FORMAT or not (gallery.get("jobs") is Array):
		printerr("gallery: %s is missing or not a gallery file: run the plan step first" % out.path_join("gallery.json"))
		_end(2)
		return
	var jobs: Array = gallery.jobs
	var results: Array = []
	var thumbs := {}
	for i in jobs.size():
		var r := job_result(jobs[i], out)
		if r.status == "ok":
			var img := _thumb_for(jobs[i], r, out)
			if img != null:
				thumbs[i] = img
			else:
				r.status = "failed"
				r.errors.append("the sheet could not be read: %s" % out.path_join(jobs[i].sheet))
		results.append(r)
	var pages: Array = await _overview(gallery, results, thumbs, out)
	var html := build_html(gallery, results, pages)
	var index_path := out.path_join("index.html")
	if not _write_text(index_path, html):
		printerr("gallery: cannot write %s" % index_path)
		_end(2)
		return
	var counts := {"ok": 0, "failed": 0, "missing": 0}
	for r in results:
		counts[r.status] += 1
	for p in pages:
		print("overview: ", out.path_join(p))
	print("index: ", index_path)
	print("MVFX_COUNTS\t%d\t%d\t%d\t%d" % [counts.ok, counts.failed, counts.missing, jobs.size()])
	print("MVFX_INDEX ", JSON.stringify({
		"index": index_path, "overview": pages.map(func(p): return out.path_join(p)), "jobs": jobs.size(),
		"ok": counts.ok, "failed": counts.failed + counts.missing, "missing": counts.missing,
	}))
	_end(0)


func _thumb_for(job: Dictionary, r: Dictionary, out: String) -> Image:
	var sheet := out.path_join(job.sheet)
	var thumb := out.path_join(job.thumb)
	if FileAccess.file_exists(thumb) and FileAccess.get_modified_time(thumb) > FileAccess.get_modified_time(sheet):
		var cached := Image.load_from_file(thumb)
		if cached != null and cached.get_size() == THUMB:
			cached.convert(Image.FORMAT_RGBA8)
			return cached
	var img := Image.load_from_file(sheet)
	if img == null or img.is_empty():
		return null
	var t := make_thumb(img, thumb_rect(r.report))
	DirAccess.make_dir_recursive_absolute(thumb.get_base_dir())
	if t.save_png(thumb) != OK:
		print("gallery: could not write the thumbnail %s" % thumb)
	return t


static func remove_old_pages(out: String) -> PackedStringArray:
	var removed := PackedStringArray()
	var ours = read_json(out.path_join("gallery.json"))
	var dir := DirAccess.open(out)
	if dir == null or not (ours is Dictionary) or ours.get("format") != FORMAT:
		return removed
	var page := RegEx.create_from_string("^overview(-[0-9]+)?\\.png$")
	for f in dir.get_files():
		if page.search(f) != null and dir.remove(f) == OK:
			removed.append(f)
	return removed


func _overview(gallery: Dictionary, results: Array, thumbs: Dictionary, out: String) -> Array:
	var styles: Array = gallery.styles
	var width: int = PAD * 2 + NAME_W + styles.size() * (THUMB.x + CELL_GAP) - CELL_GAP
	var groups := effects_by_group(gallery)
	var pages: Array = []
	var page: Array = []
	var page_h := TITLE_H
	var next_id := 0
	for g in groups:
		var head := {"kind": "group", "h": GROUP_H, "group": g.group, "id": next_id}
		next_id += 1
		var fresh_group := true
		for fx in g.effects:
			var need := ROW_H + (GROUP_H if fresh_group else 0)
			if page_h + need > MAX_PAGE_H and not page.is_empty():
				pages.append(page)
				page = []
				page_h = TITLE_H
				if not fresh_group:
					page.append(head)
					page_h += GROUP_H
			if fresh_group:
				page.append(head)
				page_h += GROUP_H
				fresh_group = false
			page.append({"kind": "effect", "h": ROW_H, "fx": fx, "id": next_id})
			next_id += 1
			page_h += ROW_H
	pages.append(page)
	var n_ok := 0
	for r in results:
		if r.status == "ok":
			n_ok += 1
	var n_fx := 0
	for g in groups:
		n_fx += g.effects.size()
	var subtitle := "%s  ·  %s  ·  %s: %d ok, %d failed" % [count(n_fx, "effect"), count(styles.size(), "style"), count(gallery.jobs.size(), "sheet"), n_ok, gallery.jobs.size() - n_ok]
	var blocks: Array = []
	var drawn := {}
	for pi in pages.size():
		var t := "maneki-vfx gallery: %s" % group_title(gallery, ".")
		if pages.size() > 1:
			t += "  (page %d of %d)" % [pi + 1, pages.size()]
		pages[pi].push_front({"kind": "title", "h": TITLE_H, "text": t, "sub": subtitle, "id": next_id})
		next_id += 1
		for b in pages[pi]:
			if not drawn.has(b.id):
				drawn[b.id] = null
				blocks.append(b)
	for start in range(0, blocks.size(), BATCH):
		var batch: Array = blocks.slice(start, start + BATCH)
		var vps: Array = []
		for b in batch:
			var vp := SubViewport.new()
			vp.size = Vector2i(width, b.h)
			vp.transparent_bg = false
			vp.disable_3d = true
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			_draw_block(vp, b, gallery, results, thumbs, width)
			root.add_child(vp)
			vps.append(vp)
		for i in 3:
			await process_frame
			RenderingServer.force_draw(false)
		for k in vps.size():
			var img: Image = vps[k].get_texture().get_image()
			img.convert(Image.FORMAT_RGBA8)
			drawn[batch[k].id] = img
			vps[k].queue_free()
	remove_old_pages(out)
	var names: Array = []
	for pi in pages.size():
		var h := 0
		for b in pages[pi]:
			h += b.h
		var img := Image.create(width, h, false, Image.FORMAT_RGBA8)
		img.fill(BG)
		var y := 0
		for b in pages[pi]:
			var src: Image = drawn[b.id]
			img.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i(0, y))
			y += b.h
		var name := "overview.png" if pages.size() == 1 else "overview-%d.png" % (pi + 1)
		if img.save_png(out.path_join(name)) != OK:
			print("gallery: could not write %s" % out.path_join(name))
		names.append(name)
	return names


func _bold_font() -> Font:
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = ThemeDB.fallback_font
		_bold.variation_embolden = 0.7
	return _bold


func _label(parent: Node, text: String, pos: Vector2, size: Vector2, font_size: int, color: Color, bold: bool = false, lines: int = 1) -> Label:
	var l := Label.new()
	l.text = text
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if lines > 1:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.max_lines_visible = lines
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", _bold_font())
	l.position = pos
	l.size = size
	parent.add_child(l)
	return l


func _rect(parent: Node, color: Color, pos: Vector2, size: Vector2) -> void:
	var c := ColorRect.new()
	c.color = color
	c.position = pos
	c.size = size
	parent.add_child(c)


func _draw_block(vp: SubViewport, b: Dictionary, gallery: Dictionary, results: Array, thumbs: Dictionary, width: int) -> void:
	var styles: Array = gallery.styles
	var jobs: Array = gallery.jobs
	var h: int = b.h
	if b.kind == "title":
		_rect(vp, BG, Vector2.ZERO, Vector2(width, h))
		_label(vp, b.text, Vector2(PAD, 6), Vector2(width - 2 * PAD, 22), 17, TEXT, true)
		_label(vp, b.sub, Vector2(PAD, 26), Vector2(width - 2 * PAD, 18), 12, DIM)
		return
	if b.kind == "group":
		_rect(vp, HEAD_BG, Vector2.ZERO, Vector2(width, h))
		_label(vp, group_title(gallery, b.group), Vector2(PAD, 9), Vector2(NAME_W - 8, 22), 15, TEXT, true)
		for si in styles.size():
			var s: Dictionary = styles[si]
			var x := PAD + NAME_W + si * (THUMB.x + CELL_GAP)
			_label(vp, "own (as written)" if s.ref == "own" else str(s.label), Vector2(x, 11), Vector2(THUMB.x, 18), 13, TEXT)
		return
	var fx: Dictionary = b.fx
	var sm := effect_summary(fx, results)
	_rect(vp, BG, Vector2.ZERO, Vector2(width, h))
	_rect(vp, LINE, Vector2(0, h - 1), Vector2(width, 1))
	var y := ROW_PAD + 2
	_label(vp, fx.name, Vector2(PAD, y), Vector2(NAME_W - 12, 22), 15, TEXT, true)
	var meta := PackedStringArray()
	if sm.space != "":
		meta.append(sm.space)
	if sm.duration >= 0.0:
		meta.append("%.2f s" % sm.duration)
	if not meta.is_empty():
		_label(vp, "  ·  ".join(meta), Vector2(PAD, y + 24), Vector2(NAME_W - 12, 18), 12, DIM)
	var line_y := y + 46
	if sm.failed > 0:
		_label(vp, "FAILED" if sm.failed == fx.jobs.size() else "%d of %d FAILED" % [sm.failed, fx.jobs.size()], Vector2(PAD, line_y), Vector2(NAME_W - 12, 18), 13, BAD_C, true)
		line_y += 20
	var nw: int = sm.warnings.size()
	if nw > 0:
		_label(vp, "%d warning%s" % [nw, "" if nw == 1 else "s"], Vector2(PAD, line_y), Vector2(NAME_W - 12, 18), 13, WARN_C)
		line_y += 20
	elif sm.failed == 0:
		_label(vp, "ok", Vector2(PAD, line_y), Vector2(NAME_W - 12, 18), 13, OK_C)
		line_y += 20
	if fx.own_style != "":
		_label(vp, "own style: " + fx.own_style, Vector2(PAD, line_y), Vector2(NAME_W - 12, 18), 12, DIM)
	var row_jobs: Array = fx.jobs
	for si in row_jobs.size():
		var i: int = row_jobs[si]
		var x := PAD + NAME_W + si * (THUMB.x + CELL_GAP)
		if thumbs.has(i):
			var tr := TextureRect.new()
			tr.texture = ImageTexture.create_from_image(thumbs[i])
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.position = Vector2(x, ROW_PAD)
			tr.size = Vector2(THUMB)
			vp.add_child(tr)
		else:
			var r: Dictionary = results[i]
			_rect(vp, FAIL_BG, Vector2(x, ROW_PAD), Vector2(THUMB))
			_label(vp, "NOT RENDERED" if r.status == "missing" else "FAILED", Vector2(x + 10, ROW_PAD + 8), Vector2(THUMB.x - 20, 22), 15, BAD_C, true)
			var first: String = r.errors[0] if not r.errors.is_empty() else ""
			_label(vp, first, Vector2(x + 10, ROW_PAD + 34), Vector2(THUMB.x - 20, THUMB.y - 42), 11, Color(1.0, 0.75, 0.75), false, 7)
