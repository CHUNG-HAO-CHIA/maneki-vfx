extends RefCounted

const Model := preload("model.gd")
const Motion := preload("../runtime/motion.gd")

const TRACK_COLORS := [Color(0.35, 0.9, 1.0), Color(1.0, 0.45, 0.8), Color(1.0, 0.85, 0.3), Color(0.55, 1.0, 0.45), Color(0.75, 0.6, 1.0)]
const TICK := 1.0 / 30.0
const TICKS_PER_LONG := 3

var rig = null
var scene: Node3D = null
var player: Node = null
var clip := ""
var warnings: Array = []
var nodes: Array[Node] = []

var _anchors = null
var _extent := 2.0
var _markers: MeshInstance3D = null
var _tracks: Array = []


func build(parent: Node, effect_player: Node, spec: Dictionary, show_anchors: bool, live: bool) -> void:
	player = effect_player
	_anchors = player.core.anchors
	_extent = float(spec.get("preview", {}).get("extent", 2.0))
	var motion: Dictionary = spec.get("_motion", {})
	clip = str(motion.get("clip", ""))
	var preview: Dictionary = spec.get("preview", {})
	var model_name := str(preview.get("model", ""))
	if model_name != "":
		var path: String = spec.get("_assets", {}).get(model_name, {}).get("path", "")
		scene = Model.load_scene(path)
		if scene == null:
			_warn("preview.model: %s did not load as a model; the effect is shown without it" % path)
		else:
			scene.name = "PreviewModel"
			parent.add_child(scene)
			nodes.append(scene)
			scene.transform = (player as Node3D).transform
			rig = Model.Rig.new(scene)
			for hide in preview.get("model_hide", []):
				var n := scene.find_child(str(hide), true, false)
				if n is Node3D:
					(n as Node3D).visible = false
				else:
					_warn("preview.model_hide: the model has no node named \"%s\"" % hide)
			if clip != "" and not rig.has_clip(clip):
				_warn("preview.model: the model has no clip \"%s\" (the motion's); it stands in its rest pose. Clips: %s" % [clip, ", ".join(rig.clips())])
				clip = ""
			var light := DirectionalLight3D.new()
			light.name = "PreviewModelLight"
			light.light_energy = 1.1
			light.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
			parent.add_child(light)
			nodes.append(light)
	if live:
		_anchors.set_replay(true)
	if show_anchors and not motion.is_empty():
		_draw_tracks(parent, spec, motion)
	_anchors.moved.connect(_on_moved)
	_on_moved(_anchors.now)


func has_model() -> bool:
	return scene != null and is_instance_valid(scene)


func _warn(text: String) -> void:
	warnings.append(text)
	push_warning("maneki-vfx: " + text)


func _on_moved(t: float) -> void:
	if rig != null and clip != "" and is_instance_valid(scene):
		rig.pose(clip, _anchors.clip_time(t))
	if _markers != null and is_instance_valid(_markers):
		var mesh := ImmediateMesh.new()
		mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for i in _tracks.size():
			var c: Color = TRACK_COLORS[i % TRACK_COLORS.size()].lightened(0.4)
			_cross(mesh, _anchors.point(_tracks[i], t), _extent * 0.07, c)
		mesh.surface_end()
		_markers.mesh = mesh


func _material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = true
	m.render_priority = 127
	return m


func _cross(mesh: ImmediateMesh, p: Vector3, s: float, c: Color) -> void:
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		mesh.surface_set_color(c)
		mesh.surface_add_vertex(p - axis * s)
		mesh.surface_set_color(c)
		mesh.surface_add_vertex(p + axis * s)


func _draw_tracks(parent: Node, spec: Dictionary, motion: Dictionary) -> void:
	_tracks = motion["tracks"].keys()
	var end := float(spec.get("duration", 1.0))
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in _tracks.size():
		var c: Color = TRACK_COLORS[i % TRACK_COLORS.size()]
		var tr: Dictionary = motion["tracks"][_tracks[i]]
		var off := float(spec.get("motion", {}).get("offset", 0.0))
		var steps := maxi(int(ceil(end * 240.0)), 2)
		var prev := Motion.sample(motion, tr, off)
		for k in range(1, steps + 1):
			var p := Motion.sample(motion, tr, off + end * float(k) / float(steps))
			mesh.surface_set_color(c)
			mesh.surface_add_vertex(prev)
			mesh.surface_set_color(c)
			mesh.surface_add_vertex(p)
			prev = p
		var n := int(floor(end / TICK + 0.0001))
		for k in n + 1:
			var t := float(k) * TICK
			var long := k % TICKS_PER_LONG == 0
			_cross(mesh, Motion.sample(motion, tr, off + t), _extent * (0.045 if long else 0.02), c)
	mesh.surface_end()
	var lines := MeshInstance3D.new()
	lines.name = "AnchorTracks"
	lines.mesh = mesh
	lines.material_override = _material()
	lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lines.extra_cull_margin = 100.0
	parent.add_child(lines)
	lines.transform = (player as Node3D).transform
	nodes.append(lines)
	_markers = MeshInstance3D.new()
	_markers.name = "AnchorMarkers"
	_markers.material_override = _material()
	_markers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_markers.extra_cull_margin = 100.0
	parent.add_child(_markers)
	_markers.transform = (player as Node3D).transform
	nodes.append(_markers)
