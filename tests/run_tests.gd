extends SceneTree

const T := preload("lib/t.gd")
const Catcher := preload("lib/error_catcher.gd")
const UNIT_DIR := "res://tests/unit"

var _started := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	var code := _run_all()
	quit(code)
	return false


func _run_all() -> int:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--filter" and i + 1 < args.size():
			filter = args[i + 1]
		elif args[i].begins_with("--filter="):
			filter = args[i].substr(9)
	var catcher := Catcher.new()
	OS.add_logger(catcher)

	var files := PackedStringArray()
	var dir := DirAccess.open(UNIT_DIR)
	if dir == null:
		print("FAIL runner: cannot open %s" % UNIT_DIR)
		return 1
	for f in dir.get_files():
		if f.ends_with(".gd"):
			files.append(f)
	files.sort()

	var passed := 0
	var skipped := 0
	var failed := PackedStringArray()
	var ran := 0
	var t0 := Time.get_ticks_msec()
	for f in files:
		var base := f.get_basename()
		var script = load(UNIT_DIR.path_join(f))
		if script == null or not (script is GDScript) or not script.can_instantiate():
			var name := "%s.(load)" % base
			if filter == "" or name.contains(filter):
				print("FAIL %s: the test file does not parse" % name)
				failed.append(name)
				ran += 1
			continue
		for m in script.get_script_method_list():
			var fn: String = m["name"]
			if not fn.begins_with("test_"):
				continue
			var name := "%s.%s" % [base, fn]
			if filter != "" and not name.contains(filter):
				continue
			ran += 1
			var before := root.get_children()
			catcher.take()
			T.reset()
			script.call(fn)
			var logged := catcher.take()
			var problems := T.failures().duplicate()
			if T.checks() == 0:
				problems.append("the test made no checks")
			for e in logged["script"]:
				problems.append("script error: " + e)
			if not T.engine_errors_allowed:
				for e in logged["engine"]:
					problems.append("engine error: " + e)
			for child in root.get_children():
				if not (child in before) and is_instance_valid(child):
					child.free()
			if problems.is_empty() and T.skipped() != "":
				skipped += 1
				print("skip %s: %s" % [name, T.skipped()])
			elif problems.is_empty():
				passed += 1
				print("ok %s" % name)
			else:
				failed.append(name)
				print("FAIL %s: %s" % [name, problems[0]])
				for i in range(1, mini(problems.size(), 6)):
					print("     %s" % problems[i])
				if problems.size() > 6:
					print("     ... and %d more" % (problems.size() - 6))
	var ms := Time.get_ticks_msec() - t0
	if ran == 0:
		print("no tests match \"%s\"" % filter)
		return 1
	print("")
	var skips := ", %d skipped" % skipped if skipped > 0 else ""
	print("%d passed%s, %d failed, %d total (%.1f s)" % [passed, skips, failed.size(), ran, ms / 1000.0])
	if not failed.is_empty():
		print("failed: %s" % ", ".join(failed))
	return 0 if failed.is_empty() else 1
