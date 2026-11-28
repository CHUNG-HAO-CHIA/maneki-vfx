extends SceneTree

const OUT := "res://tests/fixtures/particles/textures/flip_4x4.png"
const TILE := 64
const GRID := 4


func _initialize() -> void:
	var img := Image.create(TILE * GRID, TILE * GRID, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for f in GRID * GRID:
		var ox := (f % GRID) * TILE
		var oy := (f / GRID) * TILE
		var radius := lerpf(8.0, 28.0, float(f) / float(GRID * GRID - 1))
		var notch := float(f) / float(GRID * GRID) * TAU
		for y in TILE:
			for x in TILE:
				var p := Vector2(x + 0.5 - TILE * 0.5, y + 0.5 - TILE * 0.5)
				var ring := 1.0 - clampf(absf(p.length() - radius) - 1.5, 0.0, 1.0)
				var ang := absf(angle_difference(atan2(p.y, p.x), notch))
				var cut := 0.0 if ang < 0.35 else 1.0
				var dot := 1.0 - clampf(p.distance_to(Vector2(cos(notch), sin(notch)) * radius * 0.5) - 3.0, 0.0, 1.0)
				var a := maxf(ring * cut, dot)
				if a > 0.0:
					img.set_pixel(ox + x, oy + y, Color(1, 1, 1, a))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT).get_base_dir())
	var err := img.save_png(ProjectSettings.globalize_path(OUT))
	print("wrote %s (%s)" % [OUT, error_string(err)])
	quit(0 if err == OK else 1)
