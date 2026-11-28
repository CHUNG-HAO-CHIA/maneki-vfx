extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")


static func _flashy(space: String) -> Dictionary:
	var shot: Array = [0, 0, 0] if space == "3d" else [0, 0]
	return Fx.spec(space, [
		{"type": "screen_flash", "id": "flash", "start": 0.1, "life": 0.2, "mode": "flash", "amount": 0.8},
		{"type": "screen_flash", "id": "dim", "start": 0.1, "life": 0.2, "mode": "dim", "amount": 0.5},
		{"type": "screen", "id": "lines", "start": 0.1, "life": 0.2, "material": {}},
		Fx.sprite({"id": "spark", "position": shot}),
	], {"events": [{"type": "shake", "at": 0.1, "amplitude": 0.4, "duration": 0.3}]})


static func test_screen_layers_follow_the_players_visibility() -> void:
	for space in ["3d", "2d"]:
		var p := Fx.player_from_dict(_flashy(space))
		if p == null:
			return
		p.seek(0.15)
		for id in ["flash", "lines"]:
			T.ok(Fx.layer_by_id(p, id).node.visible, "%s: %s shows while the player is visible" % [space, id])
		p.visible = false
		p.seek(0.15)
		for id in ["flash", "lines"]:
			T.ok(not Fx.layer_by_id(p, id).node.visible, "%s: a hidden player hides its %s (a CanvasLayer does not inherit visibility)" % [space, id])
		p.visible = true
		var parent: Node = Node3D.new() if space == "3d" else Node2D.new()
		Fx.root().add_child(parent)
		p.reparent(parent)
		parent.visible = false
		p.seek(0.16)
		T.ok(not Fx.layer_by_id(p, "flash").node.visible, "%s: a hidden parent hides it too" % space)
		parent.visible = true
		p.seek(0.16)
		T.ok(Fx.layer_by_id(p, "flash").node.visible, "%s: and it comes back with it" % space)
		parent.queue_free()


static func test_global_flash_and_shake_scales() -> void:
	var p := Fx.player_from_dict(_flashy("3d"))
	if p == null:
		return
	p.seek(0.15)
	var full := float(Fx.layer_by_id(p, "flash").material.get_shader_parameter("u_amount"))
	Vfx.flash_scale = 0.25
	p.seek(0.15)
	T.near(Fx.layer_by_id(p, "flash").material.get_shader_parameter("u_amount"), full * 0.25, "flash_scale 0.25 quarters every flash")
	Vfx.flash_scale = 0.0
	p.seek(0.15)
	T.near(Fx.layer_by_id(p, "flash").material.get_shader_parameter("u_amount"), 0.0, "0 turns flashes off")
	Vfx.flash_scale = 4.0
	T.near(Vfx.flash_scale, 1.0, "it never raises a flash past what was written")
	var amplitudes := []
	p.shake.connect(func(a, _d): amplitudes.append(a))
	Vfx.shake_scale = 0.5
	p.play(0.0)
	for i in 12:
		p._process(1.0 / 60.0)
	T.eq(amplitudes.size(), 1, "one shake signal")
	if amplitudes.size() == 1:
		T.near(amplitudes[0], 0.2, "shake_scale halves the amplitude a game hears")
	p.seek(0.15)
	var half := Vector2(p.core.shake_offset)
	Vfx.shake_scale = 1.0
	p.seek(0.15)
	T.near(half * 2.0, p.core.shake_offset, "and the camera offset drive_camera applies")
	Vfx.flash_scale = 1.0
