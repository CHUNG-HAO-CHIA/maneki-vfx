extends RefCounted

const T := preload("t.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Style := preload("../../addons/maneki_vfx/runtime/style.gd")
const Values := preload("../../addons/maneki_vfx/runtime/values.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")
const Player3D := preload("../../addons/maneki_vfx/runtime/player_3d.gd")
const Player2D := preload("../../addons/maneki_vfx/runtime/player_2d.gd")

const FIXTURE_3D := "res://tests/fixtures/all_layers_3d.vfx.json"
const FIXTURE_2D := "res://tests/fixtures/all_layers_2d.vfx.json"
const INLINE_PATH := "res://tests/fixtures/inline.vfx.json"
const TEMP_DIR := "user://mvfx_tests"


static func root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


static func spec(space: String, layers: Array, extra: Dictionary = {}) -> Dictionary:
	var s := {"format": "maneki-vfx/0", "space": space, "duration": 1.0, "layers": layers}
	s.merge(extra, true)
	return s


static func sprite(extra: Dictionary = {}) -> Dictionary:
	var l := {"type": "sprite", "material": {}}
	l.merge(extra, true)
	return l


static func check(raw: Dictionary, options: Dictionary = {}) -> Dictionary:
	return Spec.check(raw, INLINE_PATH, options)


static func layer0(raw: Dictionary) -> Dictionary:
	var r := check(raw)
	T.no_errors(r, "the spec should validate")
	if r.spec.get("layers") is Array and not r.spec.layers.is_empty():
		return r.spec.layers[0]
	return {}


static func minimal(type: String, space: String):
	match type:
		"mesh":
			return "quad"
		"material":
			return {}
		"path":
			return {"type": "arc"}
		"input":
			return "life"
		"color_input":
			return "#ffffff"
		"asset":
			return "tex"
		"gradient":
			return [[0, "#000000"], [1, "#ffffff"]]
		"path_points":
			return [[0, [0, 0]], [1, [1, 1]]] if space == "2d" else [[0, [0, 0, 0]], [1, [1, 1, 1]]]
		"string":
			return "x"
		"number":
			return 0.0
		"anchor":
			return "anchor"
	return null


static func smallest(defs: Dictionary, space: String, skip: Array = []) -> Dictionary:
	var out := {}
	for key in defs:
		if key in skip or not defs[key].get("required", false):
			continue
		var v = minimal(defs[key]["type"], space)
		if v == null:
			T.fail("no minimal value for a required field of type \"%s\" (%s): add one to Fx.minimal (tests/lib/fx.gd)" % [defs[key]["type"], key])
		out[key] = v
	return out


static func texture_path() -> String:
	var path := TEMP_DIR + "/white.png"
	if not FileAccess.file_exists(path):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEMP_DIR))
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		img.save_png(ProjectSettings.globalize_path(path))
	return path


const GLB_VERTICES := 9


static func glb_path() -> String:
	var path := TEMP_DIR + "/tri.glb"
	if FileAccess.file_exists(path):
		return path
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEMP_DIR))
	var scene := Node3D.new()
	var mi := MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)]:
		st.set_uv(Vector2(v.x, v.y))
		st.add_vertex(v)
	mi.mesh = st.commit()
	scene.add_child(mi)
	mi.owner = scene
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_scene(scene, state) == OK:
		doc.write_to_filesystem(state, ProjectSettings.globalize_path(path))
	scene.free()
	return path


static func temp_file(name: String, text: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEMP_DIR))
	var path := TEMP_DIR + "/" + name
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return path


static func player_from_file(path: String, options: Dictionary = {}) -> Node:
	var r := Vfx.load_effect(path, options)
	if not r.ok:
		T.fail("%s does not load: %s" % [path, T.show(r.errors)])
		return null
	root().add_child(r.player)
	return r.player


static func player_from_dict(raw: Dictionary, style: Dictionary = {}) -> Node:
	var r := check(raw)
	if not r.ok:
		T.fail("inline spec does not validate: %s" % T.show(r.errors))
		return null
	var p: Node = Player3D.new() if r.spec["space"] == "3d" else Player2D.new()
	p.setup(r.spec, style if not style.is_empty() else Style.defaults())
	root().add_child(p)
	return p


static func layer_material(layer) -> ShaderMaterial:
	var b = layer.get("binding")
	if b != null:
		return b.material
	var m = layer.get("material")
	return m if m is ShaderMaterial else null


static func layer_by_id(player: Node, id: String):
	for layer in player.core.layers:
		if layer.def["id"] == id:
			return layer
	return null


static func snapshot(player: Node, objects: bool = true) -> Dictionary:
	var out := {}
	for layer in player.core.layers:
		var node: Node = layer.node
		var entry := {"visible": node.get("visible")}
		if not entry["visible"]:
			out[layer.def["id"]] = entry
			continue
		if node is Node3D:
			entry["xform"] = (node as Node3D).transform
		elif node is Node2D:
			entry["xform"] = (node as Node2D).transform
		var mat := layer_material(layer)
		if mat != null:
			var params := {}
			for u in mat.shader.get_shader_uniform_list():
				var v = mat.get_shader_parameter(u["name"])
				if v is Object:
					v = (v.get_instance_id() if objects else v.get_class()) if v != null else null
				params[u["name"]] = v
			entry["params"] = params
		var mesh = layer.get("mesh")
		if mesh is ArrayMesh and mesh.get_surface_count() > 0:
			entry["mesh"] = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		out[layer.def["id"]] = entry
	return out


static func play_through(player: Node, delta: float = 1.0 / 60.0, max_frames: int = 3000) -> Dictionary:
	var log := {"hit_stop": [], "shake": [], "cue": [], "finished": [], "cue_names": [], "frames": 0}
	player.hit_stop.connect(func(_d): log["hit_stop"].append(player.time()))
	player.shake.connect(func(_a, _d): log["shake"].append(player.time()))
	player.cue.connect(func(n):
		log["cue"].append(player.time())
		log["cue_names"].append(n)
	)
	player.finished.connect(func(): log["finished"].append(player.time()))
	player.play()
	var frames := 0
	while player.is_playing() and frames < max_frames:
		player._process(delta)
		frames += 1
	for i in 10:
		player._process(delta)
	log["frames"] = frames
	return log
