extends RefCounted

const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Compat := preload("../../addons/maneki_vfx/runtime/compat.gd")


static func copy() -> Dictionary:
	return Spec.catalog().duplicate(true)


static func use(cat: Dictionary) -> void:
	Spec._catalog_cache = cat


static func restore() -> void:
	Spec._catalog_cache = {}
	Spec.catalog()


static func rename_key(d: Dictionary, old: String, new: String) -> Dictionary:
	var out := {}
	for k in d:
		out[new if k == old else k] = d[k]
	return out


static func rename_field(cat: Dictionary, group: String, old: String, new: String) -> void:
	var dot := group.find(".")
	if dot < 0:
		cat[group] = rename_key(cat[group], old, new)
		return
	var holder: Dictionary = cat[group.substr(0, dot)]
	var kind: Dictionary = holder[group.substr(dot + 1)]
	for key in ["params", "fields"]:
		if kind.get(key) is Dictionary:
			kind[key] = rename_key(kind[key], old, new)
			return
	holder[group.substr(dot + 1)] = rename_key(kind, old, new)


static func add_rename(cat: Dictionary, entry: Dictionary) -> void:
	if not cat.has("compat"):
		cat["compat"] = {}
	if not cat["compat"].has("renames"):
		cat["compat"]["renames"] = []
	cat["compat"]["renames"].append(entry)


static func old_style_rule(cat: Dictionary, since: String, error_from: String = "") -> void:
	var r := {"in": "style_rules", "old": "color_cap", "new": "max_colors", "since": since}
	if error_from != "":
		r["error_from"] = error_from
	add_rename(cat, r)


static func next_minor(version: String) -> String:
	var v := Compat.parse_version(version)
	return "%d.%d.0" % [v[0], v[1] + 1]


static func release_030(cat: Dictionary, version: String = "0.3.0") -> void:
	rename_field(cat, "layers.burst", "turbulence", "churn")
	add_rename(cat, {"in": "layers.burst", "old": "turbulence", "new": "churn", "since": version})
	change_hit_stop(cat)
	cat["compat"]["defaults"].append({"in": "events.hit_stop", "field": "duration", "was": 0.06, "since": version})


static func change_hit_stop(cat: Dictionary) -> void:
	cat["events"]["hit_stop"]["fields"]["duration"]["default"] = 0.08
	var kept := []
	for d in cat["compat"].get("defaults", []):
		if not (d.get("in") == "events.hit_stop" and d.get("field") == "duration"):
			kept.append(d)
	cat["compat"]["defaults"] = kept


static func two_formats(cat: Dictionary, renames: Array) -> void:
	cat["format"] = "maneki-vfx/1"
	cat["effect"]["format"]["doc"] = "\"maneki-vfx/1\"."
	cat["compat"]["formats"] = [
		{"format": "maneki-vfx/0", "since": "0.2.0"},
		{"format": "maneki-vfx/1", "since": "1.0.0", "renames": renames},
	]
