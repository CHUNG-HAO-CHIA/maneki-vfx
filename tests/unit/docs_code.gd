extends RefCounted

const T := preload("../lib/t.gd")

const VFX := "const Vfx = preload(\"res://addons/maneki_vfx/maneki_vfx.gd\")"
const STUBS := [
	["Vfx", VFX],
	["ManekiVfx", "const ManekiVfx = preload(\"res://addons/maneki_vfx/maneki_vfx.gd\")"],
	["fx", "var fx: Vfx.Player3D"],
	["hand", "var hand: Node3D"],
	["target", "var target: Node3D"],
	["enemy", "var enemy: Node3D"],
	["hit_position", "var hit_position: Vector3"],
	["environment", "var environment: Environment"],
	["_freeze_gameplay", "func _freeze_gameplay(_duration: float) -> void:\n\tpass"],
	["_shake_camera", "func _shake_camera(_amplitude: float, _duration: float) -> void:\n\tpass"],
	["_on_vfx_cue", "func _on_vfx_cue(_cue_name: String) -> void:\n\tpass"],
	["_start_damage", "func _start_damage() -> void:\n\tpass"],
	["_deal_damage", "func _deal_damage() -> void:\n\tpass"],
]
const TOP := ["func ", "var ", "const ", "@onready", "@export", "signal ", "class_name ", "extends ", "static func "]


static func doc_files() -> Array:
	var out := []
	for f in ["res://README.md", "res://INSTALL_PROMPT.md", "res://CONTRIBUTING.md"]:
		if FileAccess.file_exists(f):
			out.append(f)
	for dir in ["res://docs", "res://skills/maneki-vfx", "res://skills/maneki-vfx/references", "res://commands"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".md"):
				out.append(dir.path_join(f))
	return out


static func blocks(text: String) -> Array:
	var out := []
	var lines := text.split("\n")
	var i := 0
	while i < lines.size():
		var fence := lines[i].strip_edges()
		if fence == "```gdscript":
			var indent := lines[i].length() - lines[i].lstrip(" \t").length()
			var body := []
			var at := i + 1
			i += 1
			while i < lines.size() and lines[i].strip_edges() != "```":
				body.append(lines[i].substr(mini(indent, lines[i].length() - lines[i].lstrip(" ").length())) if lines[i].begins_with(" ") else lines[i])
				i += 1
			out.append({"line": at, "code": "\n".join(body)})
		i += 1
	return out


static func script_for(code: String) -> String:
	var as_body := true
	for line in code.split("\n"):
		for top in TOP:
			if line.begins_with(top) and not line.begins_with("var ") and not line.begins_with("const "):
				as_body = false
	var declared := {}
	var re := RegEx.create_from_string("(?m)^\\s*(?:var|const|func|static func)\\s+([A-Za-z_][A-Za-z0-9_]*)")
	for m in re.search_all(code):
		declared[m.get_string(1)] = true
	var words := RegEx.create_from_string("[A-Za-z_][A-Za-z0-9_]*")
	var used := {}
	for m in words.search_all(code):
		used[m.get_string()] = true
	var lines := PackedStringArray(["extends Node3D", ""])
	for stub in STUBS:
		if (used.has(stub[0]) or (stub[0] == "Vfx" and used.has("fx"))) and not declared.has(stub[0]):
			lines.append(stub[1])
	lines.append("")
	if as_body:
		lines.append("func _snippet() -> void:")
		for line in code.split("\n"):
			lines.append("\t" + line)
	else:
		lines.append(code)
	return "\n".join(lines) + "\n"


static func test_every_gdscript_block_in_the_docs_parses() -> void:
	var count := 0
	for path in doc_files():
		for b in blocks(FileAccess.get_file_as_string(path)):
			count += 1
			var s := GDScript.new()
			s.source_code = script_for(b.code)
			var err := s.reload()
			T.ok(err == OK, "%s, the gdscript block at line %d, compiles in a script that extends Node3D (error %d):\n%s" % [path.trim_prefix("res://"), b.line, err, s.source_code])
	T.ok(count >= 8, "the docs' code blocks were found (%d)" % count)


static func test_the_pasted_install_prompt_keeps_short_lines() -> void:
	var text := FileAccess.get_file_as_string("res://INSTALL_PROMPT.md")
	var start := text.find("## Any agent: paste this prompt")
	var open := text.find("```text", start)
	var close := text.find("\n```", open + 7)
	if not T.ok(start >= 0 and open > start and close > open, "INSTALL_PROMPT.md has the pasted prompt in a text block"):
		return
	var block := text.substr(open + 8, close - open - 8)
	var n := 0
	for line in block.split("\n"):
		n += 1
		T.ok(line.length() <= 112, "line %d of the pasted prompt is %d characters, over 112: %s" % [n, line.length(), line])
	T.ok(FileAccess.get_file_as_string("res://docs/index.html").contains(block.split("\n")[n - 2]), "and docs/index.html carries the same prompt")


static func test_code_in_the_docs_carries_no_comments() -> void:
	var line_comment := RegEx.create_from_string("(^|\\s)#\\s")
	var slashes := RegEx.create_from_string("(^|\\s)//")
	var found := []
	for path in doc_files():
		var lang := ""
		var n := 0
		for line in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			var fence := line.strip_edges()
			if fence.begins_with("```"):
				lang = "" if lang != "" else (fence.trim_prefix("```") if fence != "```" else "plain")
				continue
			if lang in ["sh", "gdscript"] and line_comment.search(line) != null:
				found.append("%s:%d" % [path.trim_prefix("res://"), n])
			elif lang in ["glsl", "gdshader"] and slashes.search(line) != null:
				found.append("%s:%d" % [path.trim_prefix("res://"), n])
	T.eq(found, [], "no comment in a gdscript, sh or shader block of the docs: say it in the text around the block")
