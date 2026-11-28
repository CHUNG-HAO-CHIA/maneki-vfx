extends Node3D

const Vfx := preload("res://addons/maneki_vfx/maneki_vfx.gd")
const Spec := preload("res://addons/maneki_vfx/runtime/spec.gd")
const Motion := preload("res://addons/maneki_vfx/runtime/motion.gd")
const Model := preload("res://addons/maneki_vfx/tools/model.gd")
const Render := preload("res://addons/maneki_vfx/tools/render.gd")

const DEFAULT_SPEC := "res://tests/fixtures/follow/blade_trail_3d.vfx.json"
const SHOT_TIMES := [0.06, 0.1, 0.14, 0.2]

var spec_path := DEFAULT_SPEC
var spec: Dictionary = {}
var rig = null
var clip := ""
var offset := 0.0
var loops := 2
var shots_dir := ""
var check := false

var _loop := 0
var _live: Node = null
var _baked: Node = null
var _waiting := false
var _worst := 0.0
var _worst_at := ""
var _frames := 0
var _tol := 0.0
var _step := 0.0
var _last_clock := -1.0
var _shot_next := 0
var _problems: Array = []


func _ready() -> void:
	var args := Render.parse_args(OS.get_cmdline_user_args())
	spec_path = str(args.get("spec", DEFAULT_SPEC))
	loops = int(args.get("loops", "2"))
	shots_dir = str(args.get("shots", "")) if args.has("shots") else ""
	check = args.has("check")
	process_priority = 10
	var r := Spec.load_file(spec_path)
	if not r.ok:
		_fail("the spec does not load: %s" % "; ".join(PackedStringArray(r.errors)))
		return
	spec = r.spec
	var motion: Dictionary = spec.get("_motion", {})
	if motion.is_empty() or not spec.get("preview", {}).has("model"):
		_fail("the spec needs a motion and a preview.model")
		return
	clip = motion["clip"]
	offset = float(spec["motion"].get("offset", 0.0))
	_tol = 0.1 * Motion.max_step(motion)
	var scene := Model.load_scene(spec["_assets"][spec["preview"]["model"]]["path"])
	if scene == null:
		_fail("the model does not load")
		return
	add_child(scene)
	rig = Model.Rig.new(scene)
	for hide in spec["preview"].get("model_hide", []):
		var n := scene.find_child(str(hide), true, false)
		if n is Node3D:
			n.visible = false
	rig.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	_build_world()
	get_tree().create_timer(30.0).timeout.connect(func(): _fail("timed out"))
	_start_loop()


func _build_world() -> void:
	var preview: Dictionary = spec.get("preview", {})
	var extent := float(preview.get("extent", 2.0))
	var center: Vector3 = Vector3(preview.get("center", [0, 1, 0])[0], preview.get("center", [0, 1, 0])[1], preview.get("center", [0, 1, 0])[2]) if preview.get("center") is Array else Vector3(0, 1, 0)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.055, 0.075)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.5, 0.56)
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 30, 0)
	add_child(light)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12, 12)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.09, 0.1, 0.12)
	ground.material_override = gm
	add_child(ground)
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	cam.position = center + Vector3(sin(deg_to_rad(22.0)), 0.35, cos(deg_to_rad(22.0))).normalized() * extent * 3.6
	cam.look_at(center, Vector3.UP)
	cam.current = true


func _start_loop() -> void:
	rig.player.stop()
	rig.player.play(clip)
	_waiting = true
	_shot_next = 0


func _process(_delta: float) -> void:
	if rig == null:
		return
	var pos: float = rig.player.current_animation_position
	if _waiting and rig.player.is_playing() and pos >= offset:
		_waiting = false
		var at: Transform3D = rig.scene.global_transform
		_live = Vfx.spawn(spec_path, self, at)
		_baked = Vfx.spawn(spec_path, self, at)
		if _live == null or _baked == null:
			_fail("the effect did not spawn")
			return
		_live.play(pos - offset)
		_baked.play(pos - offset)
		_baked.visible = false
		_live.bind_skeleton(rig.skeleton)
		if rig.skeleton.skeleton_updated.is_connected(_measure):
			rig.skeleton.skeleton_updated.disconnect(_measure)
		rig.skeleton.skeleton_updated.connect(_measure)
		if not _live.core.anchors.is_live(spec["_motion"]["tracks"].keys()[0]):
			_problems.append("bind_skeleton did not make the tracks live")
	elif not _waiting and (not rig.player.is_playing() or pos >= rig.clip_length(clip) - 0.0001) and (_live == null or not is_instance_valid(_live)):
		_loop += 1
		if _loop >= loops:
			_finish()
		else:
			_start_loop()


func _measure() -> void:
	if _live == null or _baked == null or not is_instance_valid(_live) or not is_instance_valid(_baked) or not _live.is_playing():
		return
	for layer in _live.core.layers:
		if layer.def.get("type") != "trail" or layer.def.get("path", {}).get("type") != "anchor" or not layer.node.visible:
			continue
		var twin = null
		for other in _baked.core.layers:
			if other.def["id"] == layer.def["id"]:
				twin = other
		if twin == null or layer.mesh.get_surface_count() == 0 or twin.mesh.get_surface_count() == 0:
			continue
		var a: PackedVector3Array = layer.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var b: PackedVector3Array = twin.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var xa: Transform3D = (layer.node as Node3D).global_transform
		var xb: Transform3D = (twin.node as Node3D).global_transform
		for i in mini(a.size(), b.size()):
			var g := (xa * a[i]).distance_to(xb * b[i])
			if g > _worst:
				_worst = g
				_worst_at = "loop %d, effect time %.3f s, layer %s, vertex %d" % [_loop + 1, _live.core.anchor_clock_now(), layer.def["id"], i]
	_frames += 1
	var now: float = _live.core.anchor_clock_now()
	if _last_clock >= 0.0 and now > _last_clock:
		_step = maxf(_step, now - _last_clock)
	_last_clock = now
	if OS.get_environment("LIVE_TEST_TRACE") != "":
		var head_live: Vector3 = _live.core.anchors.point("blade_tip", _live.core.anchors.now)
		var head_baked: Vector3 = _baked.core.anchors.point("blade_tip", _baked.core.anchors.now)
		print("frame %d  effect %.4f/%.4f  clip-offset %.4f  head gap %.4f  ring newest %.4f" % [Engine.get_process_frames(), _live.core.anchors.now, _baked.core.anchors.now, rig.player.current_animation_position - offset, head_live.distance_to(head_baked), _live.core.anchors._rings["blade_tip"].time_at(_live.core.anchors._rings["blade_tip"].count - 1)])
	if shots_dir != "" and _loop == 0 and _shot_next < SHOT_TIMES.size() and _live.core.anchor_clock_now() >= SHOT_TIMES[_shot_next]:
		var name := "live_%.3f.png" % _live.core.anchor_clock_now()
		_shot_next += 1
		_shoot.call_deferred(name)


func _shoot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var dir := shots_dir if not shots_dir.begins_with("res://") else ProjectSettings.globalize_path(shots_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	get_viewport().get_texture().get_image().save_png(dir.path_join(name))
	print("wrote ", dir.path_join(name))


func _fail(why: String) -> void:
	_problems.append(why)
	_finish()


var _done := false


func _finish() -> void:
	if _done:
		return
	_done = true
	_tol *= maxf(1.0, _step * float(spec["_motion"]["rate"]))
	var ok := _problems.is_empty() and _frames > 0 and _worst <= _tol
	if _frames == 0 and _problems.is_empty():
		_problems.append("no frame was compared")
	var report := {"ok": ok, "spec": spec_path, "frames": _frames, "longest_frame": snappedf(_step, 0.0001), "loops": _loop, "largest_gap": snappedf(_worst, 0.0001), "where": _worst_at, "allowed": snappedf(_tol, 0.0001), "problems": _problems}
	print("live vs baked over %d frames (longest %.1f ms): largest gap %.4f m (%s); allowed %.4f m. %s" % [_frames, _step * 1000.0, _worst, _worst_at, _tol, "PASS" if ok else "FAIL " + "; ".join(PackedStringArray(_problems))])
	print("LIVE_TEST ", JSON.stringify(report))
	if check or shots_dir != "":
		await get_tree().process_frame
		get_tree().quit(0 if ok else 1)
