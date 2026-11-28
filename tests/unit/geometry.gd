extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Meshes := preload("../../addons/maneki_vfx/runtime/meshes.gd")


static func test_plane_xz_lays_the_quad_flat() -> void:
	for type in ["sprite", "distortion"]:
		for plane in ["xy", "xz"]:
			var layer := {"type": type, "id": "q", "billboard": false, "plane": plane, "size": [2, 3], "material": {}}
			var p := Fx.player_from_dict(Fx.spec("3d", [layer]))
			if p == null:
				return
			p.seek(0.2)
			var node: MeshInstance3D = Fx.layer_by_id(p, "q").node
			var verts = node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var flat_axis := 1 if plane == "xz" else 2
			T.ok(Array(verts).all(func(v): return absf(v[flat_axis]) < 1e-6), "%s plane %s: the quad lies in %s" % [type, plane, plane])
			T.near(node.scale, Vector3(2, 1, 3) if plane == "xz" else Vector3(2, 3, 1), "%s plane %s: size goes on its two axes" % [type, plane], 1e-6)
			p.free()
	T.eq(Fx.layer0(Fx.spec("3d", [Fx.sprite()])).get("plane"), "xy", "plane defaults to xy")
	T.has_error(Fx.check(Fx.spec("2d", [Fx.sprite({"plane": "xz"})])), "layers[0].plane", "only valid in a 3d effect")


static func test_band_meshes_have_rows_across() -> void:
	T.eq(Meshes.BAND_ROWS, 4, "four rows")
	for space in ["3d", "2d"]:
		for m in [{"shape": "arc", "angle": 90, "inner": 0.5, "outer": 1.0, "segments": 8, "taper": 0.5}, {"shape": "ring", "inner": 0.5, "outer": 1.0, "segments": 8}, {"shape": "disc", "radius": 1.0, "segments": 8}]:
			var arrays: Array = Meshes.build(m, space).surface_get_arrays(0)
			T.eq(arrays[Mesh.ARRAY_VERTEX].size(), 9 * 5, "%s %s: (segments + 1) x (rows + 1) vertices" % [space, m["shape"]])
			T.eq(arrays[Mesh.ARRAY_INDEX].size(), 8 * 4 * 6, "%s %s: two triangles per quad" % [space, m["shape"]])
			var vs := []
			for j in 5:
				vs.append(arrays[Mesh.ARRAY_TEX_UV][j].y)
			T.near(vs, [0.0, 0.25, 0.5, 0.75, 1.0], "%s %s: v across the first column" % [space, m["shape"]], 1e-6)
