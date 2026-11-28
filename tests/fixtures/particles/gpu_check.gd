extends SceneTree

const Vfx := preload("res://addons/maneki_vfx/maneki_vfx.gd")
const Port := preload("res://tests/lib/particle_port.gd")

const SIZE := Vector2i(480, 360)
const TOL := 1.5

var _vp: SubViewport
var _cam: Camera3D
var _worst := 0.0
var _failed := 0
var _checked := 0


func _initialize() -> void:
	_run.call_deferred()


func _draw_frames(n: int) -> void:
	for i in n:
		await process_frame
		RenderingServer.force_draw(false)


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Port.f32_hash = true
	_vp = SubViewport.new()
	_vp.size = SIZE
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.BLACK
	env.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_vp.add_child(env)
	_cam = Camera3D.new()
	_cam.fov = 50.0
	_vp.add_child(_cam)
	_cam.position = Vector3(1.5, 2.2, 7.0)
	_cam.look_at(Vector3(0, 1.0, 0), Vector3.UP)
	_cam.current = true

	var base := {"type": "burst", "id": "b", "count": 1, "shape": "dot", "size": [0.09, 0.09], "size_over_life": [[0, 1], [1, 1]],
		"alpha_over_life": [[0, 1], [1, 1]], "color": "#ffffff", "emission": 1.0, "lifetime": [3.0, 3.0], "seed": 4}
	var cases := [
		["flight with drag and gravity", {"speed": [3, 3], "direction": [0.4, 1, 0.2], "spread": 0.0, "drag": 1.5, "gravity": -9.8, "position": [-1, 0.5, 0]}, [0.1, 0.4, 0.9, 1.6]],
		["ground, die", {"speed": [2, 2], "direction": [1, 1, 0], "spread": 0.0, "gravity": -9.8, "position": [-1.5, 2.0, 0], "ground": 0}, [0.2, 0.5, 0.8, 1.5]],
		["ground, die, with drag (Newton)", {"speed": [4, 4], "direction": [0.3, 1, 0], "spread": 0.0, "drag": 2.0, "gravity": -9.8, "position": [-1, 1.5, 0], "ground": 0}, [0.3, 0.7, 1.0, 1.4]],
		["ground, bounce", {"speed": [2.5, 2.5], "direction": [0.5, 1, 0.1], "spread": 0.0, "gravity": -9.8, "position": [-1.5, 1.2, 0], "ground": 0, "on_ground": "bounce", "bounce": 0.6, "friction": 0.2}, [0.4, 0.75, 1.0, 1.3, 1.7, 2.5]],
		["orbit", {"speed": [0.6, 0.6], "direction": [1, 0, 0], "spread": 0.0, "emit_shape": "ring", "emit_size": [1.2, 0, 0], "position": [0, 1, 0], "orbit": [140, 140]}, [0.2, 0.9, 1.7]],
		["sway", {"speed": [0.4, 0.4], "direction": [0, -1, 0], "spread": 0.0, "position": [0, 2, 0], "sway": 0.6, "sway_rate": [0.7, 0.7]}, [0.3, 0.8, 1.4, 2.2]],
		["attract", {"speed": [2, 2], "direction": [1, 1, 0], "spread": 0.0, "position": [-1, 1, 0], "attract": 1.0, "attract_to": [2, 0.5, 0], "attract_power": 2.0}, [0.3, 1.2, 2.4, 2.95]],
		["turbulence", {"speed": [0.5, 0.5], "direction": [1, 0, 0], "spread": 0.0, "position": [-0.5, 1, 0], "turbulence": 0.4}, [0.4, 1.3, 2.1]],
		["camera volume, wrapped ahead of the camera", {"speed": [1.2, 1.2], "direction": [1, -0.3, 0], "spread": 0.0, "emit_shape": "volume", "emit_size": [1.5, 1.0, 1.5], "follow_camera": true, "volume_ahead": 6.0, "volume_fade": 0.05}, [0.3, 1.1, 1.9, 2.7]],
		["camera volume with a ground (sideways only)", {"speed": [1.0, 1.0], "direction": [0.6, -1, 0], "spread": 0.0, "emit_shape": "volume", "emit_size": [1.2, 0, 1.2], "position": [0, 2.5, 0], "ground": 0, "follow_camera": true, "volume_ahead": 6.5, "volume_fade": 0.05}, [0.2, 0.9, 1.6]],
	]
	await _draw_frames(3)
	for c in cases:
		var layer: Dictionary = base.duplicate(true)
		layer.merge(c[1], true)
		await _case(c[0], {"format": "maneki-vfx/0", "space": "3d", "duration": 3.5, "layers": [layer]}, c[2])
	var parent: Dictionary = base.duplicate(true)
	parent.merge({"speed": [2, 2], "direction": [1, 1, 0], "spread": 0.0, "gravity": -9.8, "position": [-1.5, 2.0, 0], "ground": 0, "size": [0.02, 0.02]}, true)
	var kid: Dictionary = base.duplicate(true)
	kid.merge({"id": "kid", "parent": "b", "speed": [1.5, 1.5], "direction": [0, 1, 0], "spread": 0.0, "gravity": -4.0, "lifetime": [1.5, 1.5]}, true)
	await _case("child born where its parent lands", {"format": "maneki-vfx/0", "space": "3d", "duration": 1.0, "layers": [parent, kid]}, [0.9, 1.2, 1.6], "kid")
	print("gpu_check: %d frames checked, worst %.2f px, %d failed (tolerance %.1f px)" % [_checked, _worst, _failed, TOL])
	quit(1 if _failed > 0 else 0)


func _case(name: String, raw: Dictionary, times: Array, layer_id: String = "b") -> void:
	var spec := Vfx.Spec.check(raw, "res://tests/fixtures/particles/gpu_check.vfx.json")
	if not spec.ok:
		print("FAIL %s: the spec does not validate: %s" % [name, spec.errors])
		_failed += 1
		return
	var player: Node = Vfx.Player3D.new()
	player.setup(spec.spec, Vfx.Style.defaults())
	_vp.add_child(player)
	await _draw_frames(2)
	for t in times:
		player.seek(t)
		await _draw_frames(2)
		var layer = null
		for l in player.core.layers:
			if l.def["id"] == layer_id:
				layer = l
		for l in player.core.layers:
			if l != layer and l != layer.parent_layer:
				l.node.visible = false
		await _draw_frames(2)
		var m: ShaderMaterial = layer.material
		var xf: Transform3D = (layer.node as Node3D).global_transform
		var cam_local: Vector3 = xf.affine_inverse() * _cam.global_position
		var fwd_local: Vector3 = (xf.basis.inverse() * -_cam.global_transform.basis.z).normalized()
		var u_t: float = m.get_shader_parameter("u_t")
		var p: Dictionary
		if layer.parent_layer != null:
			var pb := Port.from_material(m, "p_", cam_local, fwd_local)
			var link := {"per": m.get_shader_parameter("u_per"), "gens": m.get_shader_parameter("u_gens"), "spawn_on": m.get_shader_parameter("u_spawn_on"), "inherit": m.get_shader_parameter("u_inherit")}
			p = Port.child(Port.from_material(m, "u_", cam_local, fwd_local), pb, 0.0, u_t, link)
		else:
			var b := Port.from_material(m, "u_", cam_local, fwd_local)
			p = Port.particle(b, 0.0, u_t)
			p["pos"] = Port.wrap(b, p["pos"])[0]
		var pos: Vector3 = p["pos"]
		var g: Vector4 = m.get_shader_parameter("u_ground")
		if Vector3(g.x, g.y, g.z).length() > 0.5 and float(p["age"]) >= float(p["land"]):
			pos += Vector3(g.x, g.y, g.z) * 0.09 * 0.5
		var found := _centroid(_vp.get_texture().get_image())
		_checked += 1
		var alive: bool = float(p["alive"]) > 0.5
		if not alive:
			if found.x >= 0.0:
				print("FAIL %s at %.2f s: a dot shows at %s, but the port says the particle is not alive" % [name, t, found])
				_failed += 1
			else:
				print("ok   %s at %.2f s: not alive, nothing drawn" % [name, t])
			continue
		var want := _cam.unproject_position(xf * pos)
		if not Rect2(Vector2.ZERO, Vector2(SIZE)).grow(-6.0).has_point(want):
			print("ok   %s at %.2f s: out of the frame (port at %s)" % [name, t, want])
			continue
		if found.x < 0.0:
			print("FAIL %s at %.2f s: nothing drawn, the port puts it at %s" % [name, t, want])
			_failed += 1
			continue
		var err := found.distance_to(want)
		_worst = maxf(_worst, err)
		var ok := err <= TOL
		if not ok:
			_failed += 1
		print("%s %s at %.2f s: drawn at (%.1f, %.1f), port (%.1f, %.1f): %.2f px" % ["ok  " if ok else "FAIL", name, t, found.x, found.y, want.x, want.y, err])
	player.queue_free()
	await _draw_frames(2)


func _centroid(img: Image) -> Vector2:
	var sum := Vector2.ZERO
	var w := 0.0
	for y in img.get_height():
		for x in img.get_width():
			var v := img.get_pixel(x, y).r
			if v > 0.05:
				sum += Vector2(x + 0.5, y + 0.5) * v
				w += v
	return sum / w if w > 0.0 else Vector2(-1, -1)
