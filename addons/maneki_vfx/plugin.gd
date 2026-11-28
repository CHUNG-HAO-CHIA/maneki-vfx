@tool
extends EditorPlugin

const AUTOLOAD := "ManekiVfx"
const AUTOLOAD_PATH := "res://addons/maneki_vfx/maneki_vfx.gd"
const PREVIEW_SCENE := "res://addons/maneki_vfx/tools/preview.tscn"
const MENU_ITEM := "Preview VFX effect..."

var _dialog: EditorFileDialog


func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD, AUTOLOAD_PATH)


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD)


func _enter_tree() -> void:
	add_tool_menu_item(MENU_ITEM, _pick_effect)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU_ITEM)
	if _dialog != null:
		_dialog.queue_free()
		_dialog = null


func _pick_effect() -> void:
	if _dialog == null:
		_dialog = EditorFileDialog.new()
		_dialog.title = "Preview a VFX effect"
		_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		_dialog.access = EditorFileDialog.ACCESS_RESOURCES
		_dialog.add_filter("*.vfx.json", "VFX effect specs")
		_dialog.file_selected.connect(preview)
		EditorInterface.get_base_control().add_child(_dialog)
	_dialog.popup_file_dialog()


func preview(path: String) -> int:
	var args := preview_args(ProjectSettings.globalize_path("res://"), path)
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid <= 0:
		push_error("maneki-vfx: could not start the previewer: %s %s" % [OS.get_executable_path(), " ".join(args)])
		return -1
	return pid


static func preview_args(project_dir: String, spec_path: String) -> PackedStringArray:
	return PackedStringArray(["--path", project_dir, PREVIEW_SCENE, "--", "--spec", spec_path])
