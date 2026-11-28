extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Compiler := preload("../../addons/maneki_vfx/runtime/shader_compiler.gd")

const GLSL_PATH := "res://addons/maneki_vfx/runtime/shaders/nodes.gdshaderinc"
const HLSL_PATH := "res://experimental/hlsl/nodes.hlsl"
const GLSL_TO_HLSL := {"float": "float", "vec2": "float2", "vec3": "float3", "vec4": "float4", "int": "int", "bool": "bool", "void": "void"}


static func _functions(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var re := RegEx.create_from_string("(?m)^(\\w+)\\s+(\\w+)\\s*\\(([^)]*)\\)\\s*\\{")
	var out := {}
	for m in re.search_all(text):
		var args := []
		for a in m.get_string(3).split(",", false):
			var words := a.strip_edges().split(" ", false)
			if words.size() >= 2:
				args.append([" ".join(words.slice(0, words.size() - 1)), words[words.size() - 1]])
		out[m.get_string(2)] = {"ret": m.get_string(1), "args": args}
	return out


static func _hlsl_type(glsl: String) -> String:
	var words := glsl.split(" ")
	var mapped := []
	for w in words:
		mapped.append(GLSL_TO_HLSL.get(w, w))
	return " ".join(mapped)


static func test_every_glsl_function_has_an_hlsl_twin() -> void:
	var glsl := _functions(GLSL_PATH)
	var hlsl := _functions(HLSL_PATH)
	for fn in glsl:
		if not T.ok(hlsl.has(fn), "%s is in nodes.gdshaderinc but not in nodes.hlsl" % fn):
			continue
		var g: Dictionary = glsl[fn]
		var h: Dictionary = hlsl[fn]
		T.eq(h["ret"], _hlsl_type(g["ret"]), "%s: return type" % fn)
		if not T.eq(h["args"].size(), g["args"].size(), "%s: number of arguments" % fn):
			continue
		for i in g["args"].size():
			T.eq(h["args"][i][1], g["args"][i][1], "%s: argument %d's name" % [fn, i])
			T.eq(h["args"][i][0], _hlsl_type(g["args"][i][0]), "%s: argument %d (%s)'s type" % [fn, i, g["args"][i][1]])


static func test_catalog_functions_exist_in_both_libraries() -> void:
	var glsl := _functions(GLSL_PATH)
	var hlsl := _functions(HLSL_PATH)
	var nodes: Dictionary = Spec.catalog()["nodes"]
	for op in nodes:
		var fn := str(nodes[op].get("fn", ""))
		if not fn.begins_with("mvfx_"):
			continue
		T.ok(glsl.has(fn), "catalog node %s names %s, which nodes.gdshaderinc does not define" % [op, fn])
		T.ok(hlsl.has(fn), "catalog node %s names %s, which nodes.hlsl does not define" % [op, fn])


static func test_compiled_code_calls_only_library_functions() -> void:
	var glsl := _functions(GLSL_PATH)
	var call := RegEx.create_from_string("\\b(mvfx_\\w+)\\(")
	for path in [Fx.FIXTURE_3D, Fx.FIXTURE_2D]:
		var r := Spec.load_file(path)
		for layer in r.spec.get("layers", []):
			if not layer.has("material"):
				continue
			var c := Compiler.compile(layer["material"], r.spec)
			for m in call.search_all(c.body + c.color + c.alpha):
				T.ok(glsl.has(m.get_string(1)), "%s %s calls %s, which the library does not define" % [path.get_file(), layer["id"], m.get_string(1)])


static func test_players_differ_only_in_their_first_line() -> void:
	var p3 := FileAccess.get_file_as_string("res://addons/maneki_vfx/runtime/player_3d.gd").split("\n")
	var p2 := FileAccess.get_file_as_string("res://addons/maneki_vfx/runtime/player_2d.gd").split("\n")
	T.eq(p3[0], "extends Node3D", "player_3d.gd's first line")
	T.eq(p2[0], "extends Node2D", "player_2d.gd's first line")
	T.eq(p2.slice(1), p3.slice(1), "player_2d.gd and player_3d.gd after the first line")
