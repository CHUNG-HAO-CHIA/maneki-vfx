extends SceneTree

const SIZE := 256
const OUT_DIR := "res://tests/fixtures/user_project/vfx/textures"


func _init() -> void:
	var out_dir := OUT_DIR
	var argv := OS.get_cmdline_user_args()
	for i in argv.size():
		if argv[i] == "--out" and i + 1 < argv.size():
			out_dir = argv[i + 1]
	var target := ProjectSettings.globalize_path(out_dir) if out_dir.begins_with("res://") else out_dir
	DirAccess.make_dir_recursive_absolute(target)
	var ok := true
	ok = _save(streaks(), target.path_join("user_streak.png")) and ok
	ok = _save(clouds(), target.path_join("user_noise.png")) and ok
	quit(0 if ok else 1)


func _save(values: PackedFloat32Array, path: String) -> bool:
	var bytes := PackedByteArray()
	bytes.resize(SIZE * SIZE)
	for i in values.size():
		bytes[i] = int(round(clampf(values[i], 0.0, 1.0) * 255.0))
	var img := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_L8, bytes)
	var err := img.save_png(path)
	if err != OK:
		printerr("could not write %s (error %d)" % [path, err])
		return false
	print("wrote %s (%d bytes)" % [path, FileAccess.get_file_as_bytes(path).size()])
	return true


static func hash01(a: int, b: int, c: int) -> float:
	var h: int = a * 374761393 + b * 668265263 + c * 1442695041
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0


static func streaks() -> PackedFloat32Array:
	var px := PackedFloat32Array()
	px.resize(SIZE * SIZE)
	var count := 16
	for i in count:
		var y0 := (float(i) + 0.2 + hash01(i, 1, 7) * 0.6) * SIZE / count
		var half_width := 1.5 + hash01(i, 2, 7) * 3.0
		var length := 70.0 + hash01(i, 3, 7) * 170.0
		var head := hash01(i, 4, 7) * SIZE
		var bright := 0.55 + hash01(i, 5, 7) * 0.45
		var reach := int(ceil(half_width * 3.0))
		for dy in range(-reach, reach + 1):
			var row := posmod(int(floor(y0)) + dy, SIZE)
			var d := (float(row) + 0.5 - y0)
			d = d - SIZE * round(d / SIZE)
			var across := exp(-(d * d) / (half_width * half_width))
			if across < 0.004:
				continue
			for x in SIZE:
				var behind := fposmod(head - (float(x) + 0.5), float(SIZE))
				var along := 0.0
				if behind < length:
					along = pow(1.0 - behind / length, 1.6)
				elif behind > SIZE - 1.5:
					along = (SIZE - behind) / 1.5
				var v := bright * across * along
				var k := row * SIZE + x
				if v > px[k]:
					px[k] = v
	return px


static func value_noise(x: float, y: float, cell: int, seed: int) -> float:
	var period := SIZE / cell
	var gx := x / cell
	var gy := y / cell
	var ix := int(floor(gx))
	var iy := int(floor(gy))
	var fx := gx - ix
	var fy := gy - iy
	fx = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)
	fy = fy * fy * fy * (fy * (fy * 6.0 - 15.0) + 10.0)
	var a := hash01(posmod(ix, period), posmod(iy, period), seed)
	var b := hash01(posmod(ix + 1, period), posmod(iy, period), seed)
	var c := hash01(posmod(ix, period), posmod(iy + 1, period), seed)
	var d := hash01(posmod(ix + 1, period), posmod(iy + 1, period), seed)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


static func clouds() -> PackedFloat32Array:
	var px := PackedFloat32Array()
	px.resize(SIZE * SIZE)
	var lo := INF
	var hi := -INF
	for y in SIZE:
		for x in SIZE:
			var v := 0.0
			var amp := 0.55
			for cell in [64, 32, 16]:
				v += amp * value_noise(x + 0.5, y + 0.5, cell, cell * 31)
				amp *= 0.45
			px[y * SIZE + x] = v
			lo = min(lo, v)
			hi = max(hi, v)
	for i in px.size():
		px[i] = (px[i] - lo) / max(hi - lo, 0.0001)
	return px
