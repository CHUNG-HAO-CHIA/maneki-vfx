extends RefCounted

const MEASURE_RATE := 120.0


static func load_scene(path: String) -> Node3D:
	var ext := path.get_extension().to_lower()
	var imported := path.begins_with("res://") and FileAccess.file_exists(path + ".import") and ResourceLoader.exists(path)
	if ext in ["glb", "gltf"] and not imported:
		var global := ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") else path
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(global, state) != OK:
			return null
		var node := doc.generate_scene(state)
		if node is Node3D:
			return node
		if node != null:
			node.free()
		return null
	if ResourceLoader.exists(path):
		var res = load(path)
		if res is PackedScene:
			var inst = res.instantiate()
			if inst is Node3D:
				return inst
			if inst != null:
				inst.free()
	return null


static func find_first(node: Node, cls: String) -> Node:
	if node.is_class(cls):
		return node
	for c in node.get_children():
		var f := find_first(c, cls)
		if f != null:
			return f
	return null


static func find_all(node: Node, cls: String, out: Array = []) -> Array:
	if node.is_class(cls):
		out.append(node)
	for c in node.get_children():
		find_all(c, cls, out)
	return out


class Rig extends RefCounted:
	var scene: Node3D
	var skeleton: Skeleton3D
	var player: AnimationPlayer
	var _clip := ""

	func _init(node: Node3D) -> void:
		scene = node
		skeleton = Model.find_first(node, "Skeleton3D") as Skeleton3D
		player = Model.find_first(node, "AnimationPlayer") as AnimationPlayer
		if player != null:
			player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL

	func clips() -> PackedStringArray:
		return player.get_animation_list() if player != null else PackedStringArray()

	func has_clip(clip: String) -> bool:
		return player != null and player.has_animation(clip)

	func clip_length(clip: String) -> float:
		return player.get_animation(clip).length if has_clip(clip) else 0.0

	func clip_loops(clip: String) -> bool:
		return has_clip(clip) and player.get_animation(clip).loop_mode != Animation.LOOP_NONE

	func pose(clip: String, t: float) -> void:
		if not has_clip(clip):
			return
		if _clip != clip or not player.is_playing():
			player.play(clip)
			_clip = clip
		player.seek(t, true)

	func bone_xform(bone: int) -> Transform3D:
		return scene.global_transform.affine_inverse() * skeleton.global_transform * skeleton.get_bone_global_pose(bone)

	func point(bone: int, offset: Vector3) -> Vector3:
		return bone_xform(bone) * offset

	func bones() -> Array:
		var out := []
		if skeleton == null:
			return out
		for i in skeleton.get_bone_count():
			var depth := 0
			var p := skeleton.get_bone_parent(i)
			while p >= 0:
				depth += 1
				p = skeleton.get_bone_parent(p)
			out.append({"index": i, "name": skeleton.get_bone_name(i), "parent": skeleton.get_bone_parent(i), "depth": depth})
		return out

	func attachments() -> Array:
		var out := []
		if skeleton == null:
			return out
		for a in Model.find_all(scene, "BoneAttachment3D"):
			var att := a as BoneAttachment3D
			for m in Model.find_all(att, "MeshInstance3D"):
				var mi := m as MeshInstance3D
				if mi.mesh == null:
					continue
				var xf := Transform3D.IDENTITY
				var n: Node = mi
				while n != null and n != att:
					if n is Node3D:
						xf = (n as Node3D).transform * xf
					n = n.get_parent()
				var e := _ends_of(mi.mesh.get_aabb(), xf)
				e["bone"] = att.bone_name
				e["mesh"] = str(mi.name)
				out.append(e)
		for m in Model.find_all(scene, "MeshInstance3D"):
			var mi := m as MeshInstance3D
			if mi.skin == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
				continue
			var one := _single_bone(mi)
			if one.is_empty():
				continue
			out.append(one)
		return out

	func _ends_of(box: AABB, xf: Transform3D) -> Dictionary:
		var ax := 0
		for k in 3:
			if box.size[k] > box.size[ax]:
				ax = k
		var lo := box.get_center()
		var hi := box.get_center()
		lo[ax] = box.position[ax]
		hi[ax] = box.end[ax]
		var a := xf * lo
		var b := xf * hi
		if a.length() > b.length():
			var s := a
			a = b
			b = s
		return {"near": a, "far": b, "length": a.distance_to(b)}

	func _single_bone(mi: MeshInstance3D) -> Dictionary:
		var bind := -1
		var box := AABB()
		var first := true
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bones = arr[Mesh.ARRAY_BONES]
			var weights = arr[Mesh.ARRAY_WEIGHTS]
			if not (bones is PackedInt32Array) or not (weights is PackedFloat32Array) or verts.is_empty():
				return {}
			var per: int = bones.size() / verts.size()
			for vi in verts.size():
				var best := -1
				var best_w := 0.0
				for k in per:
					if weights[vi * per + k] > best_w:
						best_w = weights[vi * per + k]
						best = bones[vi * per + k]
				if best_w < 0.99 or (bind >= 0 and best != bind):
					return {}
				bind = best
		if bind < 0 or bind >= mi.skin.get_bind_count():
			return {}
		var to_bone := mi.skin.get_bind_pose(bind)
		for s in mi.mesh.get_surface_count():
			for v in (mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p := to_bone * v
				if first:
					box = AABB(p, Vector3.ZERO)
					first = false
				else:
					box = box.expand(p)
		var bone_index := mi.skin.get_bind_bone(bind)
		var bone_name := skeleton.get_bone_name(bone_index) if bone_index >= 0 else str(mi.skin.get_bind_name(bind))
		var e := _ends_of(box, Transform3D.IDENTITY)
		e["bone"] = bone_name
		e["mesh"] = str(mi.name) + " (skinned)"
		return e

	func path(clip: String, bone: int, offset: Vector3, from: float, to: float, rate: float = MEASURE_RATE) -> Dictionary:
		var times := PackedFloat64Array()
		var pts := PackedVector3Array()
		var n := maxi(int(ceil((to - from) * rate - 0.0001)), 1)
		for i in n + 1:
			var t := from + float(i) / rate
			pose(clip, t)
			times.append(t)
			pts.append(point(bone, offset))
		return {"times": times, "pts": pts}


static func analyze(times: PackedFloat64Array, pts: PackedVector3Array) -> Dictionary:
	var n := pts.size()
	var speed := PackedFloat64Array()
	speed.resize(n)
	for i in n:
		var a := maxi(i - 1, 0)
		var b := mini(i + 1, n - 1)
		var dt := times[b] - times[a]
		speed[i] = pts[a].distance_to(pts[b]) / dt if dt > 0.0 else 0.0
	var peak := 0.0
	var peak_i := 0
	for i in n:
		if speed[i] > peak:
			peak = speed[i]
			peak_i = i
	var windows := []
	var i := 0
	while i < n and peak > 0.0:
		if speed[i] < peak * 0.5:
			i += 1
			continue
		var w := {"from": times[i], "peak": times[i], "peak_speed": speed[i], "to": times[i], "stop": times[n - 1]}
		while i < n and speed[i] >= peak * 0.5:
			if speed[i] > w["peak_speed"]:
				w["peak_speed"] = speed[i]
				w["peak"] = times[i]
			w["to"] = times[i]
			i += 1
		for k in range(i, n):
			if speed[k] < peak * 0.25:
				w["stop"] = times[k]
				break
		windows.append(w)
	var distance := 0.0
	for k in range(1, n):
		distance += pts[k - 1].distance_to(pts[k])
	return {"peak_speed": peak, "peak": times[peak_i] if n > 0 else 0.0, "windows": windows, "distance": distance, "speed": speed}


const Model := preload("model.gd")
