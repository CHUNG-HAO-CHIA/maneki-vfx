extends SceneTree

const Spec := preload("res://addons/maneki_vfx/runtime/spec.gd")
const Compat := preload("res://addons/maneki_vfx/runtime/compat.gd")
const Corpus := preload("res://tests/lib/corpus.gd")

const USAGE := "usage: godot --headless --path <repo> --script res://tools/release_records.gd -- <version>   prints one 'record <kind> <name> <what>' line per change the catalog's compat section and tests/compat/look-changes.json record for that release"


func _initialize() -> void:
	quit(run(OS.get_cmdline_user_args()))


static func run(argv: PackedStringArray) -> int:
	if argv.size() != 1:
		printerr(USAGE)
		return 2
	var version := argv[0].trim_prefix("v")
	var cat := Spec.catalog()
	for r in Compat.renames(cat):
		if Compat.compare(str(r.get("since", "")), version) != 0:
			continue
		var at := "%s.%s" % [r["in"], r["field"]] if r.has("field") else str(r["in"])
		if r.get("new") is String:
			print("record rename %s %s: \"%s\" is now \"%s\"" % [r["old"], at, r["old"], r["new"]])
		else:
			print("record removal %s %s: \"%s\" was removed" % [r["old"], at, r["old"]])
	for d in Compat.defaults_changed(cat):
		if Compat.compare(d["since"], version) == 0:
			print("record default %s %s.%s: the default was %s" % [d["field"], d["in"], d["field"], JSON.stringify(d["was"])])
	for ch in Corpus.declared():
		if ch is Dictionary and Compat.compare(str(ch.get("since", "")), version) == 0:
			var stem := str(ch.get("file", "")).get_file().trim_suffix(".json").trim_suffix(".vfx")
			print("record look %s %s in the %s corpus builds differently: %s" % [stem, ch.get("file", ""), ch.get("corpus", ""), ch.get("why", "")])
	return 0
