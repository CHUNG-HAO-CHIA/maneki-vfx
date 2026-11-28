extends Logger

var shader_errors: PackedStringArray = []
var script_errors: PackedStringArray = []
var _mutex := Mutex.new()


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array) -> void:
	var text := rationale if rationale != "" else code
	_mutex.lock()
	if error_type == ERROR_TYPE_SHADER:
		shader_errors.append(text.strip_edges().left(600))
	elif error_type == ERROR_TYPE_SCRIPT or (error_type == ERROR_TYPE_ERROR and file.ends_with(".gd")):
		script_errors.append("%s:%d in %s: %s" % [file, line, function, text.left(300)])
	_mutex.unlock()
