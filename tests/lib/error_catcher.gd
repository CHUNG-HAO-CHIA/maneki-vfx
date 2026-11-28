extends Logger

var script_errors: PackedStringArray = []
var engine_errors: PackedStringArray = []
var _mutex := Mutex.new()


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array) -> void:
	var text := rationale if rationale != "" else code
	_mutex.lock()
	if error_type == ERROR_TYPE_SCRIPT:
		script_errors.append("%s:%d in %s: %s" % [file.get_file(), line, function, text.left(300)])
	elif error_type == ERROR_TYPE_ERROR or error_type == ERROR_TYPE_SHADER:
		engine_errors.append("%s (%s:%d)" % [text.left(300), file.get_file(), line])
	_mutex.unlock()


func take() -> Dictionary:
	_mutex.lock()
	var out := {"script": script_errors, "engine": engine_errors}
	script_errors = PackedStringArray()
	engine_errors = PackedStringArray()
	_mutex.unlock()
	return out
