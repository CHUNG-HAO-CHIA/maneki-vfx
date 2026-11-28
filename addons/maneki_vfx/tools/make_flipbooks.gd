extends SceneTree

const OUT := "res://addons/maneki_vfx/textures/flipbooks"
const TILE := 64
const GRID := 8


func _initialize() -> void:
	var out := OUT
	var argv := OS.get_cmdline_user_args()
	for i in argv.size():
		if argv[i] == "--out" and i + 1 < argv.size():
			out = argv[i + 1]
	var dir := ProjectSettings.globalize_path(out) if out.begins_with("res://") else out
	DirAccess.make_dir_recursive_absolute(dir)
	_save(_atlas(_fire), dir.path_join("fire_loop_8x8.png"))
	_save(_atlas(_smoke), dir.path_join("smoke_puff_8x8.png"))
	quit(0)


func _save(img: Image, path: String) -> void:
	if img.save_png(path) == OK:
		print("wrote ", path)
	else:
		printerr("make_flipbooks: cannot write ", path)


static func _noise(seed: int, frequency: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = frequency
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	return n


func _atlas(frame: Callable) -> Image:
	var img := Image.create(TILE * GRID, TILE * GRID, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for k in GRID * GRID:
		frame.call(img, (k % GRID) * TILE, (k / GRID) * TILE, k)
	return img


static var _fire_noise: FastNoiseLite
static var _fire_warp: FastNoiseLite


func _fire(img: Image, x0: int, y0: int, k: int) -> void:
	if _fire_noise == null:
		_fire_noise = _noise(11, 1.0, 4)
		_fire_warp = _noise(29, 0.7, 2)
	var t := float(k) / float(GRID * GRID)
	var rise := 1.6
	for py in TILE:
		for px in TILE:
			var x := (float(px) + 0.5) / TILE * 2.0 - 1.0
			var y := 1.0 - (float(py) + 0.5) / TILE
			var a := _loop(_fire_noise, x * 2.4, y * 3.0 - t * rise * 3.0, rise * 3.0, t)
			var w := _loop(_fire_warp, x * 1.6 + 3.1, y * 2.0 - t * rise * 1.4, rise * 1.4, t)
			var xs := x + (w - 0.5) * 0.45 * y
			var width := 0.66 * pow(clampf(1.0 - y, 0.0, 1.0), 0.7) + 0.04
			var body := clampf(1.0 - absf(xs) / width, 0.0, 1.0) * smoothstep(0.0, 0.14, y)
			var heat := body * 1.3 * (0.4 + 1.2 * a) - y * 0.62 - (1.0 - a) * 0.3
			var v := clampf(heat, 0.0, 1.0)
			v = v * v * (3.0 - 2.0 * v)
			img.set_pixel(x0 + px, y0 + py, Color(v, v, v, v))


static func _loop(n: FastNoiseLite, x: float, y: float, period: float, t: float) -> float:
	var a := n.get_noise_2d(x, y) * 0.5 + 0.5
	var b := n.get_noise_2d(x, y + period) * 0.5 + 0.5
	return lerpf(a, b, t)


static var _smoke_noise: FastNoiseLite


func _smoke(img: Image, x0: int, y0: int, k: int) -> void:
	if _smoke_noise == null:
		_smoke_noise = _noise(5, 1.1, 4)
	var age := float(k) / float(GRID * GRID - 1)
	var radius := lerpf(0.38, 0.9, 1.0 - pow(1.0 - age, 2.0))
	var erode := age * 0.75
	for py in TILE:
		for px in TILE:
			var x := (float(px) + 0.5) / TILE * 2.0 - 1.0
			var y := (float(py) + 0.5) / TILE * 2.0 - 1.0
			var roll := age * 1.3
			var n := _smoke_noise.get_noise_2d((x * cos(roll) - y * sin(roll)) * 2.0 + 40.0, (x * sin(roll) + y * cos(roll)) * 2.0 - age * 1.2) * 0.5 + 0.5
			var r := Vector2(x, y).length() / radius
			var body := pow(clampf(1.0 - r, 0.0, 1.0), 0.8)
			var density := smoothstep(erode, erode + 0.4, n * 0.8 + body * 0.35) * pow(body, 0.6) * (1.0 - age * 0.4)
			density *= 1.0 - smoothstep(0.86, 1.0, Vector2(x, y).length())
			var light := clampf(0.62 + 0.38 * (-x - y) * 0.7 + (n - 0.5) * 0.3, 0.0, 1.0)
			var g := density * light
			img.set_pixel(x0 + px, y0 + py, Color(g, g, g, density))
