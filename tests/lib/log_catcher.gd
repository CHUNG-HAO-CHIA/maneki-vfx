extends Logger

var errors: PackedStringArray = []
var warnings: PackedStringArray = []


static func start():
	var c = load("res://tests/lib/log_catcher.gd").new()
	OS.add_logger(c)
	return c


func stop() -> void:
	OS.remove_logger(self)


func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _notify: bool, error_type: int, _backtraces: Array) -> void:
	var text := rationale if rationale != "" else code
	if error_type == ERROR_TYPE_WARNING:
		warnings.append(text)
	else:
		errors.append(text)
