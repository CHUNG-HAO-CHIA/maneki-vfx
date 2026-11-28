extends RefCounted

const T := preload("../lib/t.gd")
const Render := preload("../../addons/maneki_vfx/tools/render.gd")


static func test_frame_time() -> void:
	T.near(Render.frame_time(2.017, 2.0, true), 2.017, "a loop renders a frame just past its duration")
	T.near(Render.frame_time(5.5, 2.0, true), 5.5, "and any later loop")
	T.near(Render.frame_time(2.017, 2.0, false), 2.0, "a one-shot effect stops at its end")
	T.near(Render.frame_time(-1.0, 2.0, true), 0.0, "no time before the start")
	T.near(Render.frame_time(-1.0, 2.0, false), 0.0, "no time before the start, one-shot")


static func _blank(color: Color = Color(0.05, 0.05, 0.07)) -> Image:
	var img := Image.create(300, 180, false, Image.FORMAT_RGB8)
	img.fill(color)
	return img


static func _dot(img: Image, at: Vector2i) -> void:
	img.fill_rect(Rect2i(at, Vector2i(4, 4)), Color(1, 0.8, 0.4))


static func test_spread() -> void:
	var bg := _blank()
	T.near(Render.spread(_blank(), bg), 0.0, "nothing differs: no reach")
	var small := _blank()
	_dot(small, Vector2i(150, 90))
	_dot(small, Vector2i(156, 93))
	T.ok(Render.spread(small, bg) < 0.1, "two dots side by side reach little: %s" % Render.spread(small, bg))
	var sparse := _blank()
	_dot(sparse, Vector2i(20, 30))
	_dot(sparse, Vector2i(270, 150))
	T.ok(Render.spread(sparse, bg) > 0.8, "two dots in opposite corners reach across the frame: %s" % Render.spread(sparse, bg))


static func test_small_advice() -> void:
	T.ok(Render.small_advice(0.004, 0.05).contains("lower preview.extent"), "small and gathered: lower the extent")
	T.eq(Render.small_advice(0.004, 0.7), "", "small but spread over the frame: sparse, no advice")
	T.eq(Render.small_advice(0.05, 0.05), "", "5% of the frame is not small")
