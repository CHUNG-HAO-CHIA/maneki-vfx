extends RefCounted

static var _fails: PackedStringArray = []
static var _checks := 0
static var engine_errors_allowed := false
static var _skipped := ""


static func reset() -> void:
	_fails = PackedStringArray()
	_checks = 0
	engine_errors_allowed = false
	_skipped = ""


static func skip(reason: String) -> void:
	_skipped = reason


static func skipped() -> String:
	return _skipped


static func allow_engine_errors() -> void:
	engine_errors_allowed = true


static func failures() -> PackedStringArray:
	return _fails


static func checks() -> int:
	return _checks


static func fail(what: String) -> void:
	_checks += 1
	_fails.append(what)


static func ok(cond: bool, what: String) -> bool:
	_checks += 1
	if not cond:
		_fails.append(what)
	return cond


static func eq(got, want, what: String) -> bool:
	return near(got, want, what, 0.0)


static func near(got, want, what: String, tol: float = 1e-5) -> bool:
	_checks += 1
	var diff := differ(got, want, tol)
	if diff != "":
		_fails.append("%s: expected %s, got %s%s" % [what, show(want), show(got), "" if diff == "." else " (" + diff + ")"])
		return false
	return true


static func differ(a, b, tol: float = 0.0, path: String = "") -> String:
	if _is_num(a) and _is_num(b):
		var fa := float(a)
		var fb := float(b)
		if is_nan(fa) and is_nan(fb):
			return ""
		return "" if absf(fa - fb) <= tol else (path if path != "" else ".")
	if _is_vec(a) and _is_vec(b):
		return differ(_vec_arr(a), _vec_arr(b), tol, path)
	if _is_list(a) and _is_list(b):
		if a.size() != b.size():
			return "%s size %d vs %d" % [path if path != "" else "array", a.size(), b.size()]
		for i in a.size():
			var d := differ(a[i], b[i], tol, "%s[%d]" % [path, i])
			if d != "":
				return d
		return ""
	if a is Dictionary and b is Dictionary:
		for k in a:
			if not b.has(k):
				return "%s.%s only in got" % [path, str(k)]
		for k in b:
			if not a.has(k):
				return "%s.%s missing" % [path, str(k)]
			var d := differ(a[k], b[k], tol, "%s.%s" % [path, str(k)])
			if d != "":
				return d
		return ""
	if (a is String or a is StringName) and (b is String or b is StringName):
		return "" if str(a) == str(b) else (path if path != "" else ".")
	if typeof(a) != typeof(b):
		return path if path != "" else "."
	return "" if a == b else (path if path != "" else ".")


static func _is_num(x) -> bool:
	return x is float or x is int


static func _is_vec(x) -> bool:
	return x is Vector2 or x is Vector3 or x is Vector4 or x is Color or x is Vector2i or x is Vector3i


static func _vec_arr(x) -> Array:
	if x is Color:
		return [x.r, x.g, x.b, x.a]
	if x is Vector2 or x is Vector2i:
		return [x.x, x.y]
	if x is Vector3 or x is Vector3i:
		return [x.x, x.y, x.z]
	return [x.x, x.y, x.z, x.w]


static func _is_list(x) -> bool:
	return x is Array or x is PackedFloat32Array or x is PackedFloat64Array or x is PackedVector2Array or x is PackedVector3Array or x is PackedInt32Array or x is PackedColorArray or x is PackedStringArray


static func show(v) -> String:
	if v is float:
		return str(snappedf(v, 0.000001))
	if v is String:
		return "\"%s\"" % v
	if v is Dictionary or v is Array:
		var s := JSON.stringify(v)
		return s if s.length() < 300 else s.left(300) + "..."
	return str(v)


static func has_error(result: Dictionary, path: String, phrase: String, what: String = "") -> bool:
	_checks += 1
	var errors: Array = result.get("errors", [])
	for e in errors:
		var s := str(e)
		if (path == "" or s.begins_with(path + ":") or s.contains(" " + path + ":") or s.begins_with(path + ".")) and (phrase == "" or s.to_lower().contains(phrase.to_lower())):
			if result.get("ok", false):
				_fails.append("%s: the error is there but ok is true" % (what if what != "" else path))
				return false
			return true
	_fails.append("%sexpected an error at \"%s\" containing \"%s\"; errors were: %s" % [(what + ": ") if what != "" else "", path, phrase, show(errors)])
	return false


static func no_errors(result: Dictionary, what: String) -> bool:
	_checks += 1
	var errors: Array = result.get("errors", [])
	if not errors.is_empty() or not result.get("ok", false):
		_fails.append("%s: expected no errors, got %s" % [what, show(errors)])
		return false
	return true
