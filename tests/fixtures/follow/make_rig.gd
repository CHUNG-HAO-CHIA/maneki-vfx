extends SceneTree

const OUT := "res://tests/fixtures/follow/swing_rig.glb"
const KEY_RATE := 30.0

const BONES := [
	["root", "", Vector3(0, 0, 0)],
	["hips", "root", Vector3(0, 0.95, 0)],
	["spine", "hips", Vector3(0, 0.22, 0)],
	["chest", "spine", Vector3(0, 0.25, 0)],
	["head", "chest", Vector3(0, 0.3, 0)],
	["upperarm_r", "chest", Vector3(-0.24, 0.2, 0)],
	["lowerarm_r", "upperarm_r", Vector3(0, -0.3, 0)],
	["hand_r", "lowerarm_r", Vector3(0, -0.27, 0)],
	["upperarm_l", "chest", Vector3(0.24, 0.2, 0)],
	["lowerarm_l", "upperarm_l", Vector3(0, -0.3, 0)],
	["hand_l", "lowerarm_l", Vector3(0, -0.27, 0)],
	["upperleg_r", "hips", Vector3(-0.12, -0.05, 0)],
	["lowerleg_r", "upperleg_r", Vector3(0, -0.44, 0)],
	["foot_r", "lowerleg_r", Vector3(0, -0.42, 0)],
	["upperleg_l", "hips", Vector3(0.12, -0.05, 0)],
	["lowerleg_l", "upperleg_l", Vector3(0, -0.44, 0)],
	["foot_l", "lowerleg_l", Vector3(0, -0.42, 0)],
]

const BOXES := [
	["hips", Vector3(0, 0.05, 0), Vector3(0.34, 0.2, 0.2)],
	["spine", Vector3(0, 0.12, 0), Vector3(0.3, 0.24, 0.18)],
	["chest", Vector3(0, 0.12, 0), Vector3(0.44, 0.28, 0.24)],
	["head", Vector3(0, 0.14, 0), Vector3(0.24, 0.28, 0.26)],
	["upperarm_r", Vector3(0, -0.15, 0), Vector3(0.1, 0.3, 0.1)],
	["lowerarm_r", Vector3(0, -0.13, 0), Vector3(0.09, 0.27, 0.09)],
	["hand_r", Vector3(0, -0.04, 0), Vector3(0.09, 0.1, 0.1)],
	["upperarm_l", Vector3(0, -0.15, 0), Vector3(0.1, 0.3, 0.1)],
	["lowerarm_l", Vector3(0, -0.13, 0), Vector3(0.09, 0.27, 0.09)],
	["hand_l", Vector3(0, -0.04, 0), Vector3(0.09, 0.1, 0.1)],
	["upperleg_r", Vector3(0, -0.22, 0), Vector3(0.13, 0.44, 0.13)],
	["lowerleg_r", Vector3(0, -0.21, 0), Vector3(0.11, 0.42, 0.11)],
	["foot_r", Vector3(0, -0.03, 0.06), Vector3(0.11, 0.06, 0.24)],
	["upperleg_l", Vector3(0, -0.22, 0), Vector3(0.13, 0.44, 0.13)],
	["lowerleg_l", Vector3(0, -0.21, 0), Vector3(0.11, 0.42, 0.11)],
	["foot_l", Vector3(0, -0.03, 0.06), Vector3(0.11, 0.06, 0.24)],
]


func _initialize() -> void:
	var out := OUT
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size():
			out = args[i + 1]
	quit(0 if write(out) == OK else 1)


static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)


static func _arm(t: float) -> Vector2:
	var wind := _smooth(t / 0.22)
	var swing := _smooth((t - 0.22) / 0.34)
	var settle := _smooth((t - 0.56) / 0.24)
	var yaw := lerpf(-45.0, -62.0, wind)
	var tilt := lerpf(-115.0, -128.0, wind)
	yaw = lerpf(yaw, 125.0, swing)
	tilt = lerpf(tilt, -52.0, swing)
	yaw = lerpf(yaw, 100.0, settle)
	tilt = lerpf(tilt, -38.0, settle)
	return Vector2(yaw, tilt)


static func _arm_q(t: float) -> Quaternion:
	var a := _arm(t)
	return Quaternion(Vector3.UP, deg_to_rad(a.x)) * Quaternion(Vector3.BACK, deg_to_rad(a.y))


static func write(path: String) -> int:
	var scene := Node3D.new()
	scene.name = "SwingRig"
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	scene.add_child(skel)
	skel.owner = scene
	for b in BONES:
		var i := skel.add_bone(b[0])
		if b[1] != "":
			skel.set_bone_parent(i, skel.find_bone(b[1]))
		skel.set_bone_rest(i, Transform3D(Basis(), b[2]))
		skel.set_bone_pose(i, skel.get_bone_rest(i))

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.46, 0.48, 0.55)
	body_mat.roughness = 0.7
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var skin := Skin.new()
	for i in skel.get_bone_count():
		skin.add_bind(i, skel.get_bone_global_rest(i).affine_inverse())
	for box in BOXES:
		var bi := skel.find_bone(box[0])
		var g := skel.get_bone_global_rest(bi)
		var mesh := BoxMesh.new()
		mesh.size = box[2]
		var arr := mesh.get_mesh_arrays()
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for k in (arr[Mesh.ARRAY_INDEX] as PackedInt32Array):
			st.set_normal(g.basis * ns[k])
			st.set_bones(PackedInt32Array([bi, 0, 0, 0]))
			st.set_weights(PackedFloat32Array([1, 0, 0, 0]))
			st.add_vertex(g * (vs[k] + box[1]))
	st.set_material(body_mat)
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = st.commit()
	body.skin = skin
	skel.add_child(body)
	body.owner = scene
	body.skeleton = NodePath("..")

	var att := BoneAttachment3D.new()
	att.name = "HandSlot"
	att.bone_name = "hand_r"
	skel.add_child(att)
	att.owner = scene
	var sword_st := SurfaceTool.new()
	sword_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part in [[Vector3(0, -0.6, 0), Vector3(0.025, 0.7, 0.07)], [Vector3(0, -0.25, 0), Vector3(0.18, 0.04, 0.05)], [Vector3(0, -0.1, 0), Vector3(0.04, 0.28, 0.04)]]:
		var m := BoxMesh.new()
		m.size = part[1]
		var arr := m.get_mesh_arrays()
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for k in (arr[Mesh.ARRAY_INDEX] as PackedInt32Array):
			sword_st.set_normal(ns[k])
			sword_st.add_vertex(vs[k] + part[0])
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.82, 0.84, 0.88)
	steel.metallic = 0.6
	steel.roughness = 0.35
	sword_st.set_material(steel)
	var sword := MeshInstance3D.new()
	sword.name = "Sword"
	sword.mesh = sword_st.commit()
	sword.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-20.0)), Vector3(0, -0.04, 0))
	att.add_child(sword)
	sword.owner = scene

	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	scene.add_child(ap)
	ap.owner = scene
	var lib := AnimationLibrary.new()
	lib.add_animation("slash", _slash())
	lib.add_animation("idle", _idle())
	lib.add_animation("lunge", _lunge())
	ap.add_animation_library("", lib)

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(scene, state)
	if err == OK:
		var target := ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") else path
		err = doc.write_to_filesystem(state, target)
		if err == OK:
			print("wrote ", target)
	scene.free()
	return err


static func _rot_track(anim: Animation, bone: String, length: float, f: Callable) -> void:
	var tr := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(tr, NodePath("Skeleton3D:" + bone))
	var n := int(round(length * KEY_RATE))
	for k in n + 1:
		var t := float(k) / KEY_RATE
		anim.rotation_track_insert_key(tr, t, f.call(t))


static func _slash() -> Animation:
	var anim := Animation.new()
	anim.length = 0.8
	_rot_track(anim, "upperarm_r", anim.length, func(t): return _arm_q(t))
	_rot_track(anim, "spine", anim.length, func(t):
		var twist := lerpf(-18.0, 26.0, _smooth((t - 0.2) / 0.4))
		return Quaternion(Vector3.UP, deg_to_rad(twist)))
	_rot_track(anim, "lowerarm_r", anim.length, func(t):
		var bend := lerpf(-35.0, -5.0, _smooth((t - 0.2) / 0.25))
		return Quaternion(Vector3.RIGHT, deg_to_rad(bend)))
	return anim


static func _idle() -> Animation:
	var anim := Animation.new()
	anim.length = 1.0
	anim.loop_mode = Animation.LOOP_LINEAR
	_rot_track(anim, "chest", anim.length, func(t): return Quaternion(Vector3.RIGHT, deg_to_rad(3.0 * sin(t * TAU))))
	_rot_track(anim, "upperarm_r", anim.length, func(t): return Quaternion(Vector3.BACK, deg_to_rad(-12.0 - 4.0 * sin(t * TAU))))
	return anim


static func _lunge() -> Animation:
	var anim := Animation.new()
	anim.length = 0.6
	var tr := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(tr, NodePath("Skeleton3D:hips"))
	var n := int(round(anim.length * KEY_RATE))
	for k in n + 1:
		var t := float(k) / KEY_RATE
		anim.position_track_insert_key(tr, t, Vector3(0, 0.95 - 0.08 * sin(PI * t / anim.length), 0.6 * _smooth(t / anim.length)))
	return anim
