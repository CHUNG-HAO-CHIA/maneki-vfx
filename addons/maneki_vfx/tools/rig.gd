extends SceneTree

const Model := preload("model.gd")

const USAGE := "usage: godot --headless --path <project> --script res://addons/maneki_vfx/tools/rig.gd -- <model.glb> [--clip <name> --bone <name> [--offset x,y,z]] [--json]"


func _initialize() -> void:
	_main.call_deferred()


func _main() -> void:
	await process_frame
	quit(run(OS.get_cmdline_user_args()))


static func _v(v: Vector3) -> String:
	return "%s,%s,%s" % [_n(v.x), _n(v.y), _n(v.z)]


static func _n(x: float) -> String:
	var s := "%.3f" % x
	s = s.rstrip("0").rstrip(".")
	return "0" if s == "-0" or s == "" else s


func run(argv: PackedStringArray) -> int:
	var path := ""
	var clip := ""
	var bone := ""
	var offset := Vector3.ZERO
	var as_json := false
	var i := 0
	while i < argv.size():
		var a := argv[i]
		var v := argv[i + 1] if i + 1 < argv.size() else ""
		match a:
			"-h", "--help":
				print(USAGE)
				return 0
			"--clip":
				clip = v
				i += 1
			"--bone":
				bone = v
				i += 1
			"--offset":
				var nums := v.split(",")
				if nums.size() != 3:
					printerr("rig: --offset takes x,y,z")
					return 2
				offset = Vector3(nums[0].to_float(), nums[1].to_float(), nums[2].to_float())
				i += 1
			"--json":
				as_json = true
			_:
				if a.begins_with("--") or path != "":
					printerr("rig: unknown argument %s\n%s" % [a, USAGE])
					return 2
				path = a
		i += 1
	if path == "":
		printerr(USAGE)
		return 2
	var scene := Model.load_scene(path)
	if scene == null:
		printerr("rig: could not load %s as a model" % path)
		return 1
	root.add_child(scene)
	var rig := Model.Rig.new(scene)
	var report := {"model": path, "bones": [], "clips": [], "attachments": []}
	if rig.skeleton == null:
		printerr("rig: %s has no Skeleton3D: nothing to follow" % path)
		scene.queue_free()
		return 1
	report["bones"] = rig.bones()
	var below := {}
	for b in report["bones"]:
		var p: int = b["parent"]
		while p >= 0:
			below[p] = below.get(p, 0) + 1
			p = rig.skeleton.get_bone_parent(p)
	var top: Array = report["bones"].filter(func(b): return b["depth"] == 0)
	for r in top.duplicate():
		var body := {}
		for b in report["bones"]:
			if b["parent"] == r["index"] and (body.is_empty() or below.get(b["index"], 0) > below.get(body["index"], 0)):
				body = b
		if not body.is_empty():
			top.append(body)
	for c in rig.clips():
		var length := rig.clip_length(c)
		rig.pose(c, 0.0)
		var start := {}
		for b in top:
			start[b["index"]] = rig.bone_xform(b["index"]).origin
		rig.pose(c, length)
		var moved := 0.0
		var moved_bone := ""
		var rise := 0.0
		for b in top:
			var d: Vector3 = rig.bone_xform(b["index"]).origin - start[b["index"]]
			var flat := Vector2(d.x, d.z).length()
			if flat > moved:
				moved = flat
				moved_bone = b["name"]
				rise = d.y
		report["clips"].append({"name": c, "length": length, "loop": rig.clip_loops(c), "root_motion": moved, "root_motion_bone": moved_bone, "root_rise": rise})
	for e in rig.attachments():
		report["attachments"].append({"bone": e["bone"], "mesh": e["mesh"], "near": e["near"], "far": e["far"], "length": e["length"]})
	if clip != "" or bone != "":
		var measured := _measure(rig, clip, bone, offset)
		if measured.has("error"):
			printerr("rig: ", measured["error"])
			scene.queue_free()
			return 1
		report["measure"] = measured
	scene.queue_free()
	if as_json:
		print(JSON.stringify(_plain(report), "  "))
	else:
		_print(report)
	return 0


func _measure(rig, clip: String, bone: String, offset: Vector3) -> Dictionary:
	if clip == "" or bone == "":
		return {"error": "--clip and --bone go together"}
	if not rig.has_clip(clip):
		return {"error": "no clip \"%s\". Clips: %s" % [clip, ", ".join(rig.clips())]}
	var bi: int = rig.skeleton.find_bone(bone)
	if bi < 0:
		return {"error": "no bone \"%s\"" % bone}
	var length: float = rig.clip_length(clip)
	var p: Dictionary = rig.path(clip, bi, offset, 0.0, length)
	var a := Model.analyze(p["times"], p["pts"])
	var out := {"clip": clip, "bone": bone, "offset": offset, "length": length, "peak_speed": a["peak_speed"], "peak": a["peak"], "distance": a["distance"], "windows": a["windows"]}
	if not a["windows"].is_empty():
		var best: Dictionary = a["windows"][0]
		for w in a["windows"]:
			if w["peak_speed"] > best["peak_speed"]:
				best = w
		out["suggested_offset"] = maxf(float(best["from"]) - 3.0 / 60.0, 0.0)
		out["suggested_life"] = float(best["stop"]) - float(out["suggested_offset"])
	return out


static func _plain(v):
	if v is Vector3:
		return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]
	if v is float:
		return snappedf(v, 0.0001)
	if v is Array:
		return v.map(func(e): return _plain(e))
	if v is Dictionary:
		var o := {}
		for k in v:
			o[k] = _plain(v[k])
		return o
	return v


func _print(r: Dictionary) -> void:
	print("model: %s" % r["model"])
	print("")
	print("bones (%d), as a tree:" % r["bones"].size())
	for b in r["bones"]:
		print("  %s%s  (%d)" % ["  ".repeat(b["depth"]), b["name"], b["index"]])
	print("")
	print("clips (%d): length, once or loops as the file marks it (a .glb often marks none: a looping clip can show once), root motion (how far the root and the body under it move, first to last frame):" % r["clips"].size())
	for c in r["clips"]:
		var rm := "in place" if c["root_motion"] < 0.01 else "root moves %s m (%s)" % [_n(c["root_motion"]), c["root_motion_bone"]]
		print("  %s  %s s  %s  %s" % [c["name"], _n(c["length"]), "loops" if c["loop"] else "once", rm])
	print("")
	if r["attachments"].is_empty():
		print("meshes that move with one bone: none (no BoneAttachment3D mesh, no mesh skinned to a single bone)")
	else:
		print("meshes that move with one bone (ends of the longest axis, in the bone's frame, meters):")
		for e in r["attachments"]:
			var near: Vector3 = e["near"]
			var far: Vector3 = e["far"]
			var base := near.lerp(far, 0.3)
			print("  %s on %s: %s m long, hand end %s, far end %s" % [e["mesh"], e["bone"], _n(e["length"]), _v(near), _v(far)])
			print("    bake: --point blade_base=%s+%s --point blade_tip=%s+%s" % [e["bone"], _v(base), e["bone"], _v(far)])
	if r.has("measure"):
		var m: Dictionary = r["measure"]
		print("")
		print("%s+%s through %s (%s s): peak %s m/s at %s s, travels %s m" % [m["bone"], _v(m["offset"]), m["clip"], _n(m["length"]), _n(m["peak_speed"]), _n(m["peak"]), _n(m["distance"])])
		for w in m["windows"]:
			print("  fast %s to %s s (half the peak or more), fastest at %s s (%s m/s), slows under a quarter of the peak at %s s" % [
				_n(w["from"]), _n(w["to"]), _n(w["peak"]), _n(w["peak_speed"]), _n(w["stop"]),
			])
		if m.has("suggested_offset"):
			print("  suggested: \"motion\": {\"offset\": %s}, and a trail that starts at 0 with a life of about %s s" % [_n(m["suggested_offset"]), _n(m["suggested_life"])])
