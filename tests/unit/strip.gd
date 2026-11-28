extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Meshes := preload("../../addons/maneki_vfx/runtime/meshes.gd")


static func _mesh(raw: Dictionary, space: String = "3d") -> Dictionary:
	var layer := Fx.layer0(Fx.spec(space, [{"type": "mesh_shell", "mesh": raw, "material": {}}]))
	return layer.get("mesh", {})


static func test_a_level_strip_lies_flat() -> void:
	var m := _mesh({"shape": "strip", "width": 2, "segments": 4, "path": {"type": "points", "points": [[0, [0, 0, 0]], [1, [0, 0, -4]]]}})
	var arrays: Array = Meshes.build(m, "3d").surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	T.eq(verts.size(), 10, "two vertices per point, segments + 1 points")
	T.eq(arrays[Mesh.ARRAY_INDEX].size(), 4 * 6, "two triangles per segment")
	T.near(verts[0], Vector3(-1, 0, 0), "the first edge, v 0, on the left of the flow", 1e-5)
	T.near(verts[1], Vector3(1, 0, 0), "the second edge, v 1", 1e-5)
	T.near(verts[9], Vector3(1, 0, -4), "the end", 1e-5)
	T.ok(Array(verts).all(func(v): return absf(v.y) < 1e-6), "a level path with normal [0, 1, 0] lies flat")
	T.near([uvs[0], uvs[1], uvs[4], uvs[9]], [Vector2(0, 0), Vector2(0, 1), Vector2(0.5, 0), Vector2(1, 1)], "u along the path, v across", 1e-6)
	T.near(arrays[Mesh.ARRAY_NORMAL][4], Vector3.UP, "the normal of a level strip points up", 1e-4)


static func test_a_falling_strip_keeps_its_width_level() -> void:
	var m := _mesh({"shape": "strip", "width": 1, "segments": 16, "path": {"type": "points", "points": [[0, [0, 2, -1]], [0.3, [0, 2, 0]], [0.45, [0, 1.5, 0.2]], [1, [0, -1, 0.3]]]}})
	var verts: PackedVector3Array = Meshes.build(m, "3d").surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for i in range(0, verts.size(), 2):
		var across := verts[i + 1] - verts[i]
		T.near(across.length(), 1.0, "width at point %d" % (i / 2), 1e-4)
		T.ok(absf(across.y) < 1e-4, "the width stays level at point %d (%s)" % [i / 2, across])


static func test_width_along_and_tile() -> void:
	var m := _mesh({"shape": "strip", "width": 2, "segments": 2, "tile": 0.5, "width_along": [[0, 1], [1, 0]], "path": {"type": "points", "points": [[0, [0, 0, 0]], [1, [3, 0, 0]]]}})
	var arrays: Array = Meshes.build(m, "3d").surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	T.near((verts[2] - verts[3]).length(), 1.0, "width_along halves it in the middle", 1e-5)
	T.near((verts[4] - verts[5]).length(), 0.0, "and closes it at the end", 1e-5)
	T.near(arrays[Mesh.ARRAY_TEX_UV][4].x, 6.0, "tile 0.5: u is the distance over 0.5 m (3 m makes 6)", 1e-5)


static func test_strip_on_an_arc_and_in_2d() -> void:
	var m := _mesh({"shape": "strip", "width": 20, "segments": 8, "path": {"type": "arc", "radius": 100, "from": 0, "to": 90, "ease": "out"}}, "2d")
	var verts: PackedVector2Array = Meshes.build(m, "2d").surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	T.eq(verts.size(), 18, "2D: two vertices per point")
	T.near(((verts[8] + verts[9]) * 0.5).length(), 100.0, "the center line is on the arc", 1e-3)
	T.near((verts[8] - verts[9]).length(), 20.0, "2D width in pixels", 1e-3)
	T.near(((verts[8] + verts[9]) * 0.5).angle(), deg_to_rad(45.0), "the path's ease is not used: the middle point is at the middle angle", 1e-4)
	var d := _mesh({"shape": "strip", "path": {"type": "arc"}}, "2d")
	T.eq(d.get("width"), 100, "2D width default is pixels")
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "mesh_shell", "mesh": {"shape": "strip"}, "material": {}}])), "layers[0].mesh.path", "required")
	T.has_error(Fx.check(Fx.spec("2d", [{"type": "mesh_shell", "mesh": {"shape": "strip", "path": {"type": "arc"}, "normal": [0, 0, 1]}, "material": {}}])), "layers[0].mesh.normal", "only valid in a 3d effect")
