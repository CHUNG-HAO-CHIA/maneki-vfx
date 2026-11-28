extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Motion := preload("../../addons/maneki_vfx/runtime/motion.gd")
const Model := preload("../../addons/maneki_vfx/tools/model.gd")
const Bake := preload("../../addons/maneki_vfx/tools/bake_motion.gd")
const MakeRig := preload("../fixtures/follow/make_rig.gd")

const DIR := "res://tests/fixtures/follow"
const RIG := DIR + "/swing_rig.glb"
const IDLE := DIR + "/motions/swing_idle_body.motion.json"


static func _rig(path: String = RIG):
	var scene := Model.load_scene(path)
	if not T.ok(scene != null, "%s loads as a model" % path):
		return null
	Fx.root().add_child(scene)
	return Model.Rig.new(scene)


static func _body(rig) -> MeshInstance3D:
	for m in Model.find_all(rig.scene, "MeshInstance3D"):
		if str(m.name) == "Body":
			return m
	T.fail("the rig has a Body mesh")
	return null


static func test_scatter_is_seeded_and_area_weighted() -> void:
	var rig = _rig()
	if rig == null:
		return
	var mi := _body(rig)
	if mi == null:
		return
	var a := Bake.scatter(mi, rig.skeleton, 40, 1)
	var b := Bake.scatter(mi, rig.skeleton, 40, 1)
	var c := Bake.scatter(mi, rig.skeleton, 40, 2)
	T.eq(a.size(), 40, "40 points")
	T.eq(a.map(func(s): return [s["bary"], s["bone"], s["offset"]]), b.map(func(s): return [s["bary"], s["bone"], s["offset"]]), "the same seed scatters the same points")
	T.ok(a.map(func(s): return s["offset"]) != c.map(func(s): return s["offset"]), "another seed scatters others")
	T.ok(a.all(func(s): return absf((s["bary"] as Vector3).x + s["bary"].y + s["bary"].z - 1.0) < 1e-6 and s["bary"].x >= 0.0 and s["bary"].y >= 0.0 and s["bary"].z >= 0.0), "every point lies inside its triangle")
	var many := Bake.scatter(mi, rig.skeleton, 2000, 5)
	var count := {}
	for s in many:
		count[s["bone"]] = count.get(s["bone"], 0) + 1
	var ratio := float(count.get("chest", 0)) / maxf(float(count.get("hand_r", 0)), 1.0)
	T.ok(ratio > 6.0 and ratio < 16.0, "the chest gets about ten times a hand's points (%d against %d)" % [count.get("chest", 0), count.get("hand_r", 0)])


static func test_surface_points_follow_the_skin() -> void:
	var rig = _rig()
	if rig == null:
		return
	var mi := _body(rig)
	if mi == null:
		return
	var samples := Bake.scatter(mi, rig.skeleton, 64, 3)
	var worst := 0.0
	for t in [0.0, 0.3, 0.41, 0.7]:
		rig.pose("slash", t)
		var pts := Bake.skin_points(rig, mi, samples)
		for i in samples.size():
			var bone: int = rig.skeleton.find_bone(samples[i]["bone"])
			worst = maxf(worst, pts[i].distance_to(rig.point(bone, samples[i]["offset"])))
	T.ok(worst < 1e-4, "hand-skinned points ride their bones through the slash (largest gap %.6f m)" % worst)
	rig.pose("slash", 0.0)
	var rest := Bake.skin_points(rig, mi, samples)
	T.ok(rest.size() == 64 and Array(rest).all(func(p): return p.y > -0.05 and p.y < 2.1 and absf(p.x) < 1.2), "the points lie on the body")


static func test_the_fixture_surface_motion_is_a_fresh_bake() -> void:
	var path := Fx.TEMP_DIR + "/swing_rig_surface.glb"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Fx.TEMP_DIR))
	T.eq(MakeRig.write(path), OK, "make_rig.gd writes the rig")
	var rig = _rig(path)
	if rig == null:
		return
	var mi := _body(rig)
	if mi == null:
		return
	var file := Motion.load_file(IDLE)
	if not T.no_errors(file, IDLE):
		return
	var m: Dictionary = file.motion
	var group: Array = m["groups"]["body"]
	T.eq(group.size(), 96, "the fixture's group holds 96 points")
	var tracks := Bake.bake_surface(rig, mi, "idle", Bake.scatter(mi, rig.skeleton, 96, 1), "body", 0.0, 1.0, 60.0)
	T.eq(tracks.keys(), group, "the same track names, in the group's order")
	var worst := 0.0
	var same_bones := true
	for name in group:
		var want: Dictionary = m["tracks"][name]
		var got: Dictionary = tracks[name]
		same_bones = same_bones and got["bone"] == want["bone"] and (got["offset"] as Vector3).distance_to(want["offset"]) < 2e-4
		for i in mini((got["pos"] as Array).size(), (want["pos"] as PackedVector3Array).size()):
			worst = maxf(worst, (got["pos"][i] as Vector3).distance_to(want["pos"][i]))
	T.ok(same_bones, "each point names the same bone and offset")
	T.ok(worst < 2e-4, "the committed samples are a fresh bake (largest gap %.6f m)" % worst)


static func test_a_baked_file_with_a_group_reads_back() -> void:
	var tracks := {
		"s.0": {"bone": "chest", "offset": Vector3(0, 0.1, 0.12), "pos": [Vector3(0, 1, 0), Vector3(0, 1.1, 0)], "rot": []},
		"s.1": {"bone": "head", "offset": Vector3(0.1, 0, 0), "pos": [Vector3(0, 2, 0), Vector3(0, 2.1, 0)], "rot": []},
	}
	var text := Bake.to_json("hero.glb", "idle", 0.0, 0.05, 20.0, true, tracks, {}, false, {"s": ["s.0", "s.1"]})
	var r := Motion.parse(JSON.parse_string(text), "baked")
	T.no_errors(r, "the baked text with a group")
	T.eq(r.motion["groups"], {"s": ["s.0", "s.1"]}, "the group reads back")
	T.eq(r.motion["tracks"]["s.1"]["bone"], "head", "and each point's bone")


static func test_a_live_skeleton_follows_the_surface_points() -> void:
	var rig = _rig()
	var p := Fx.player_from_file(DIR + "/body_aura_3d.vfx.json")
	if rig == null or p == null:
		return
	p.bind_skeleton(rig.skeleton)
	var anchors = p.core.anchors
	T.ok(anchors.is_live("body.0") and anchors.is_live("body.95"), "every surface point is live")
	var worst := 0.0
	for t in [0.1, 0.45, 0.8]:
		rig.pose("idle", t)
		p.seek(t)
		anchors._on_skeleton_updated()
		for name in ["body.0", "body.17", "body.50", "body.95"]:
			var baked := Motion.sample(anchors.motion, anchors.motion["tracks"][name], t)
			worst = maxf(worst, anchors.point(name, t).distance_to(baked))
	T.ok(worst < 1e-3, "live surface points lie on the baked ones (largest gap %.6f m)" % worst)
