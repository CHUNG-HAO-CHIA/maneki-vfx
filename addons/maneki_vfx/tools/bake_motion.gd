extends SceneTree

const Model := preload("model.gd")
const Motion := preload("../runtime/motion.gd")

const USAGE := "usage: godot --headless --path <project> --script res://addons/maneki_vfx/tools/bake_motion.gd -- --model <file.glb> --clip <name> [--point <name>=<bone>[+x,y,z] ...] [--surface <mesh> --count N [--seed 1] [--name surface]] --out <file.motion.json> [--rate 60] [--from s] [--to s] [--rot] [--loop|--once]"
const MAX_SURFACE := 1024


func _initialize() -> void:
	_main.call_deferred()


func _main() -> void:
	await process_frame
	quit(await run(OS.get_cmdline_user_args()))


func _fail(msg: String, code: int = 1) -> int:
	printerr("bake_motion: ", msg)
	return code


static func parse_point(text: String) -> Dictionary:
	var eq := text.find("=")
	if eq <= 0:
		return {}
	var name := text.substr(0, eq)
	var rest := text.substr(eq + 1)
	var bone := rest
	var offset := Vector3.ZERO
	var plus := rest.find("+")
	if plus >= 0:
		bone = rest.substr(0, plus)
		var nums := rest.substr(plus + 1).split(",")
		if nums.size() != 3 or not Array(nums).all(func(s): return s.strip_edges().is_valid_float()):
			return {}
		offset = Vector3(nums[0].to_float(), nums[1].to_float(), nums[2].to_float())
	if bone == "":
		return {}
	return {"name": name, "bone": bone, "offset": offset}


func run(argv: PackedStringArray) -> int:
	var model := ""
	var clip := ""
	var out := ""
	var rate := 60.0
	var from := -1.0
	var to := -1.0
	var rot := false
	var loop_flag := -1
	var points: Array = []
	var surface := ""
	var surface_count := 64
	var surface_seed := 1
	var surface_name := "surface"
	var i := 0
	while i < argv.size():
		var a := argv[i]
		var v := argv[i + 1] if i + 1 < argv.size() else ""
		match a:
			"-h", "--help":
				print(USAGE)
				return 0
			"--model":
				model = v
				i += 1
			"--clip":
				clip = v
				i += 1
			"--out":
				out = v
				i += 1
			"--rate":
				rate = v.to_float()
				i += 1
			"--from":
				from = v.to_float()
				i += 1
			"--to":
				to = v.to_float()
				i += 1
			"--rot":
				rot = true
			"--loop":
				loop_flag = 1
			"--once":
				loop_flag = 0
			"--point":
				var p := parse_point(v)
				if p.is_empty():
					return _fail("--point %s: write <name>=<bone> or <name>=<bone>+x,y,z\n%s" % [v, USAGE], 2)
				points.append(p)
				i += 1
			"--surface":
				surface = v
				i += 1
			"--count":
				surface_count = v.to_int()
				i += 1
			"--seed":
				surface_seed = v.to_int()
				i += 1
			"--name":
				surface_name = v
				i += 1
			_:
				return _fail("unknown argument %s\n%s" % [a, USAGE], 2)
		i += 1
	if model == "" or clip == "" or out == "" or (points.is_empty() and surface == ""):
		return _fail("--model, --clip, --out and at least one --point or a --surface are needed\n" + USAGE, 2)
	if rate <= 0.0:
		return _fail("--rate must be above 0", 2)
	if surface != "" and (surface_count < 1 or surface_count > MAX_SURFACE):
		return _fail("--count must be from 1 to %d" % MAX_SURFACE, 2)
	if surface != "" and (surface_name == "" or surface_name.contains(".")):
		return _fail("--name: a group name without dots (its tracks are <name>.0, <name>.1, ...)", 2)
	for p in points:
		if surface != "" and p["name"] == surface_name:
			return _fail("--point %s: the surface's group has that name; pick another --name" % p["name"], 2)
	var scene := Model.load_scene(model)
	if scene == null:
		return _fail("could not load %s as a model (a .glb or .gltf, or a scene)" % model)
	root.add_child(scene)
	var rig := Model.Rig.new(scene)
	if rig.skeleton == null or rig.player == null:
		scene.queue_free()
		return _fail("%s has %s" % [model, "no Skeleton3D" if rig.skeleton == null else "no AnimationPlayer"])
	if not rig.has_clip(clip):
		var names := rig.clips()
		scene.queue_free()
		return _fail("%s has no clip \"%s\". Clips: %s" % [model, clip, ", ".join(names)])
	var length := rig.clip_length(clip)
	var windowed := from >= 0.0 or to >= 0.0
	from = maxf(from, 0.0)
	to = length if to < 0.0 else minf(to, length)
	if to <= from:
		scene.queue_free()
		return _fail("--from %.3f must be before --to %.3f (the clip is %.3f s)" % [from, to, length], 2)
	for p in points:
		if rig.skeleton.find_bone(p["bone"]) < 0:
			var names := []
			for b in rig.bones():
				names.append(b["name"])
			scene.queue_free()
			return _fail("--point %s: no bone \"%s\". Bones: %s" % [p["name"], p["bone"], ", ".join(names)])
	var span := to - from
	var tracks := bake(rig, clip, points, from, to, rate, rot)
	var groups := {}
	if surface != "":
		var mi: MeshInstance3D = null
		for m in Model.find_all(scene, "MeshInstance3D"):
			if str(m.name) == surface:
				mi = m
				break
		if mi == null or mi.skin == null or mi.mesh == null:
			var names := []
			for m in Model.find_all(scene, "MeshInstance3D"):
				if (m as MeshInstance3D).skin != null:
					names.append(str(m.name))
			scene.queue_free()
			return _fail("--surface %s: no skinned mesh of that name. Skinned meshes: %s" % [surface, ", ".join(names) if not names.is_empty() else "(none)"])
		var samples := scatter(mi, rig.skeleton, surface_count, surface_seed)
		if samples.is_empty():
			scene.queue_free()
			return _fail("--surface %s: the mesh has no triangles with bone weights to scatter points on" % surface)
		var st := bake_surface(rig, mi, clip, samples, surface_name, from, to, rate)
		groups[surface_name] = st.keys()
		tracks.merge(st)
	var n: int = (tracks[tracks.keys()[0]]["pos"] as Array).size()
	var marks := {}
	if not points.is_empty():
		var last: Dictionary = tracks[points[points.size() - 1]["name"]]
		var measured := rig.path(clip, rig.skeleton.find_bone(last["bone"]), last["offset"], from, to)
		var speed := Model.analyze(measured["times"], measured["pts"])
		if not speed["windows"].is_empty():
			var best: Dictionary = speed["windows"][0]
			for w in speed["windows"]:
				if w["peak_speed"] > best["peak_speed"]:
					best = w
			marks = {"fast_from": best["from"], "fast_peak": best["peak"], "fast_to": best["to"], "stop": best["stop"], "_speed": best["peak_speed"]}
	var speed_peak: float = marks.get("_speed", 0.0)
	marks.erase("_speed")
	var text := to_json(model, clip, from, span, rate, (rig.clip_loops(clip) and not windowed) if loop_flag < 0 else loop_flag == 1, tracks, marks, rot, groups)
	scene.queue_free()
	var check := Motion.parse(JSON.parse_string(text), out)
	if not check.ok:
		return _fail("the baked file does not read back: %s" % "; ".join(PackedStringArray(check.errors)))
	var target := ProjectSettings.globalize_path(out) if out.begins_with("res://") or out.begins_with("user://") else out
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		return _fail("cannot write %s" % target)
	f.store_string(text)
	f.close()
	print("wrote %s: %d tracks x %d samples, %.3f s of \"%s\" at %s per second" % [target, tracks.size(), n, span, clip, str(rate)])
	if not marks.is_empty():
		print("fast window of \"%s\": %.3f to %.3f s, fastest at %.3f s (%.1f m/s), stops at %.3f s (clip time)" % [
			points[points.size() - 1]["name"], marks["fast_from"], marks["fast_to"], marks["fast_peak"],
			speed_peak, marks["stop"],
		])
	for g in groups:
		print("group \"%s\": %d points scattered over %s (seed %d); emit from it with \"emit_shape\": \"anchor\", \"emit_anchor\": \"%s\"" % [g, groups[g].size(), surface, surface_seed, g])
	return 0


static func scatter(mi: MeshInstance3D, skeleton: Skeleton3D, count: int, seed: int) -> Array:
	var tris := []
	var areas := PackedFloat64Array()
	var total := 0.0
	var surfaces := []
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if verts.is_empty() or not (arr[Mesh.ARRAY_BONES] is PackedInt32Array) or not (arr[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array):
			continue
		surfaces.append(arr)
		var idx = arr[Mesh.ARRAY_INDEX]
		var order := PackedInt32Array(idx) if idx is PackedInt32Array and not idx.is_empty() else PackedInt32Array(range(verts.size()))
		for t in range(0, order.size() - 2, 3):
			var a := verts[order[t]]
			var b := verts[order[t + 1]]
			var c := verts[order[t + 2]]
			var area := (b - a).cross(c - a).length() * 0.5
			if area <= 0.0:
				continue
			total += area
			areas.append(total)
			tris.append([surfaces.size() - 1, order[t], order[t + 1], order[t + 2]])
	if tris.is_empty():
		return []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out := []
	for k in count:
		var pick := areas.bsearch(rng.randf() * total)
		var tri: Array = tris[mini(pick, tris.size() - 1)]
		var arr: Array = surfaces[tri[0]]
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var binds: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var per: int = binds.size() / verts.size()
		var r1 := sqrt(rng.randf())
		var r2 := rng.randf()
		var bary := Vector3(1.0 - r1, r1 * (1.0 - r2), r1 * r2)
		var sample := {"verts": [], "bary": bary}
		var weight_of := {}
		var rest := Vector3.ZERO
		for j in 3:
			var vi: int = tri[j + 1]
			var v := {"pos": verts[vi], "binds": binds.slice(vi * per, vi * per + per), "weights": weights.slice(vi * per, vi * per + per)}
			sample["verts"].append(v)
			rest += verts[vi] * bary[j]
			for q in per:
				var bi: int = v["binds"][q]
				weight_of[bi] = weight_of.get(bi, 0.0) + float(v["weights"][q]) * bary[j]
		var heaviest := -1
		for bi in weight_of:
			if heaviest < 0 or weight_of[bi] > weight_of[heaviest]:
				heaviest = bi
		var bone := _bind_bone(mi.skin, skeleton, heaviest)
		sample["bone"] = skeleton.get_bone_name(bone) if bone >= 0 else ""
		sample["offset"] = mi.skin.get_bind_pose(heaviest) * rest
		out.append(sample)
	return out


static func _bind_bone(skin: Skin, skeleton: Skeleton3D, bind: int) -> int:
	var bone := skin.get_bind_bone(bind)
	return bone if bone >= 0 else skeleton.find_bone(skin.get_bind_name(bind))


static func skin_points(rig, mi: MeshInstance3D, samples: Array) -> PackedVector3Array:
	var skin := mi.skin
	var mats := []
	for b in skin.get_bind_count():
		var bone := _bind_bone(skin, rig.skeleton, b)
		mats.append(rig.skeleton.get_bone_global_pose(bone) * skin.get_bind_pose(b) if bone >= 0 else Transform3D.IDENTITY)
	var to_root: Transform3D = rig.scene.global_transform.affine_inverse() * mi.global_transform
	var out := PackedVector3Array()
	for sample in samples:
		var p := Vector3.ZERO
		for j in 3:
			var v: Dictionary = sample["verts"][j]
			var acc := Vector3.ZERO
			for q in (v["binds"] as PackedInt32Array).size():
				var w: float = v["weights"][q]
				if w > 0.0:
					acc += w * ((mats[v["binds"][q]] as Transform3D) * (v["pos"] as Vector3))
			p += acc * (sample["bary"] as Vector3)[j]
		out.append(to_root * p)
	return out


static func bake_surface(rig, mi: MeshInstance3D, clip: String, samples: Array, name: String, from: float, to: float, rate: float) -> Dictionary:
	var tracks := {}
	for i in samples.size():
		tracks["%s.%d" % [name, i]] = {"bone": samples[i]["bone"], "offset": samples[i]["offset"], "pos": [], "rot": []}
	var n := int(ceil((to - from) * rate - 0.0001)) + 1
	for k in n:
		rig.pose(clip, from + float(k) / rate)
		var pts := skin_points(rig, mi, samples)
		for i in samples.size():
			(tracks["%s.%d" % [name, i]]["pos"] as Array).append(pts[i])
	return tracks


static func bake(rig, clip: String, points: Array, from: float, to: float, rate: float, rot: bool = false) -> Dictionary:
	var tracks := {}
	for p in points:
		tracks[p["name"]] = {"bone": p["bone"], "index": rig.skeleton.find_bone(p["bone"]), "offset": p["offset"], "pos": [], "rot": []}
	var n := int(ceil((to - from) * rate - 0.0001)) + 1
	for k in n:
		rig.pose(clip, from + float(k) / rate)
		for name in tracks:
			var tr: Dictionary = tracks[name]
			var xf: Transform3D = rig.bone_xform(tr["index"])
			var pos: Array = tr["pos"]
			pos.append(xf * (tr["offset"] as Vector3))
			if rot:
				var q := xf.basis.get_rotation_quaternion()
				var rots: Array = tr["rot"]
				rots.append_array([q.x, q.y, q.z, q.w])
	return tracks


static func _n(x: float) -> String:
	var s := "%.4f" % x
	s = s.rstrip("0").rstrip(".")
	return "0" if s == "-0" or s == "" else s


static func _list(values: Array) -> String:
	return "[" + ", ".join(values.map(func(x): return _n(float(x)))) + "]"


static func to_json(model: String, clip: String, start: float, length: float, rate: float, loop: bool, tracks: Dictionary, marks: Dictionary, rot: bool, groups: Dictionary = {}) -> String:
	var lines := PackedStringArray()
	lines.append("{")
	lines.append("  \"format\": \"%s\"," % Motion.FORMAT)
	lines.append("  \"model\": %s," % JSON.stringify(model.get_file()))
	lines.append("  \"clip\": %s," % JSON.stringify(clip))
	lines.append("  \"start\": %s," % _n(start))
	lines.append("  \"length\": %s," % _n(length))
	lines.append("  \"rate\": %s," % _n(rate))
	lines.append("  \"loop\": %s," % ("true" if loop else "false"))
	lines.append("  \"space\": \"model_root\",")
	var mk := PackedStringArray()
	for k in marks:
		mk.append("%s: %s" % [JSON.stringify(k), _n(float(marks[k]))])
	lines.append("  \"marks\": {%s}," % ", ".join(mk))
	if not groups.is_empty():
		var gl := PackedStringArray()
		for g in groups:
			gl.append("%s: %s" % [JSON.stringify(g), JSON.stringify(groups[g])])
		lines.append("  \"groups\": {%s}," % ", ".join(gl))
	lines.append("  \"tracks\": {")
	var names := tracks.keys()
	for ti in names.size():
		var tr: Dictionary = tracks[names[ti]]
		var o: Vector3 = tr["offset"]
		var flat := []
		for p in tr["pos"]:
			flat.append_array([p.x, p.y, p.z])
		lines.append("    %s: {" % JSON.stringify(names[ti]))
		lines.append("      \"bone\": %s," % JSON.stringify(tr["bone"]))
		lines.append("      \"offset\": %s," % _list([o.x, o.y, o.z]))
		if rot:
			lines.append("      \"pos\": %s," % _list(flat))
			lines.append("      \"rot\": %s" % _list(Array(tr["rot"])))
		else:
			lines.append("      \"pos\": %s" % _list(flat))
		lines.append("    }%s" % ("," if ti < names.size() - 1 else ""))
	lines.append("  }")
	lines.append("}")
	return "\n".join(lines) + "\n"
