extends Node

const Vfx := preload("../maneki_vfx.gd")
const Stage := preload("stage.gd")
const Spec := preload("../runtime/spec.gd")
const Style := preload("../runtime/style.gd")
const Render := preload("render.gd")

const FPS := 60.0
const SPEEDS := [1.0, 0.5, 0.25, 0.1]
const SPEED_LABELS := ["1x", "0.5x", "0.25x", "0.1x"]
const EXAMPLES_DIR := Spec.ADDON_DIR + "/examples"
const POLL_SECONDS := 0.3
const LOOP_GAP := 0.3
const UI_LAYER := 120
const MAX_MESSAGE_LINES := 14
const KEYS_TEXT := "Keys: Space play/pause  ·  Left/Right frame step  ·  R restart  ·  L loop  ·  1-4 speed"

var spec_path := ""
var style_ref := ""
var manifest := ""
var player: Node = null
var stage = null
var spec: Dictionary = {}
var loop_on := true
var anchors_on := false
var live_on := false
var speed_index := 0
var reloads := 0
var errors: Array = []
var warnings: Array = []

var _args := {}
var _log = null
var _watch := {}
var _poll_left := POLL_SECONDS
var _replay_left := -1.0
var _event_left := 0.0
var _scrubbing := false
var _scrub_resume := false
var _orbiting := false

var _ui: CanvasLayer
var _info: Label
var _keys: Label
var _event: Label
var _msg_panel: PanelContainer
var _msg: Label
var _bar: PanelContainer
var _slider: HSlider
var _time: Label
var _play_btn: Button
var _loop_btn: Button
var _anchors_btn: Button
var _live_btn: Button
var _speed_btns: Array[Button] = []
var _style_pick: OptionButton
var _picker: PanelContainer
var _picker_list: ItemList


func _ready() -> void:
	_args = Render.parse_args(OS.get_cmdline_user_args())
	if ClassDB.class_exists("Logger"):
		var script = load("res://addons/maneki_vfx/tools/error_log.gd")
		if script != null:
			_log = script.new()
			OS.call("add_logger", _log)
	var win := get_window()
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	win.min_size = Vector2i(800, 450)
	win.title = "maneki-vfx preview"
	DisplayServer.set_icon(_icon())
	get_viewport().size_changed.connect(_on_resized)
	style_ref = str(_args.get("style", ""))
	manifest = str(_args.get("manifest", ""))
	anchors_on = _args.has("anchors")
	live_on = _args.has("live")
	_build_ui()
	var path := str(_args.get("spec", ""))
	if path == "" or path == "true":
		_show_picker()
	else:
		open.call_deferred(path)


func open(path: String) -> void:
	spec_path = path
	_picker.visible = false
	_bar.visible = true
	_keys.visible = true
	get_window().title = "maneki-vfx preview: " + path
	_load(false)


func _load(keep: bool, from_disk: bool = false) -> bool:
	var options := {"cache": false}
	if style_ref != "":
		options["style"] = style_ref
	if manifest != "":
		options["manifest"] = manifest
	var loaded := Vfx.load_effect(spec_path, options)
	_update_watch(loaded.spec)
	errors = loaded.errors
	warnings = loaded.warnings
	for e in errors:
		print("ERROR: ", e)
	for w in warnings:
		print("WARNING: ", w)
	if not loaded.ok:
		_show_messages()
		_update_info()
		return false
	var t := 0.0
	var resume := true
	var view: Array = []
	var was_3d := true
	if keep and player != null and is_instance_valid(player):
		t = player.time()
		resume = _is_playing()
		view = [stage.yaw, stage.pitch, stage.zoom]
		was_3d = stage.is_3d
	_free_stage()
	player = loaded.player
	spec = loaded.spec
	if player.spec().has("sustain"):
		player.set_loops(int(player.spec()["preview"].get("loops", 2)))
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_4X
	vp.msaa_2d = Viewport.MSAA_4X
	if spec["space"] == "3d":
		vp.use_hdr_2d = false
	if not keep and spec.get("preview", {}).get("live", false):
		live_on = true
	stage = Stage.new()
	stage.build(vp, player, {"anchors": anchors_on, "live": live_on})
	if stage.model != null:
		for w in stage.model.warnings:
			print("WARNING: ", w)
		warnings.append_array(stage.model.warnings)
	var follows: bool = spec.has("motion")
	_anchors_btn.visible = follows
	_live_btn.visible = follows
	_anchors_btn.set_pressed_no_signal(anchors_on)
	_live_btn.set_pressed_no_signal(live_on)
	_keys.text = KEYS_TEXT + ("  ·  A anchors  ·  V live" if follows else "")
	player.speed = SPEEDS[speed_index]
	player.finished.connect(_on_finished)
	player.hit_stop.connect(func(d: float): _show_event("hit_stop %.3f s" % d))
	player.shake.connect(func(a: float, d: float): _show_event("shake %.2f for %.2f s" % [a, d]))
	player.cue.connect(func(n: String): _show_event("cue \"%s\"" % n))
	if not view.is_empty() and was_3d == stage.is_3d:
		if stage.is_3d:
			stage.set_view(view[0], view[1], view[2])
		else:
			stage.frame_2d(view[2])
	var total: float = player.duration()
	if not spec.get("loop", false):
		t = clampf(t, 0.0, total)
	_replay_left = -1.0
	if resume:
		player.play(t)
	else:
		player.seek(t)
	_slider.max_value = total
	if from_disk:
		reloads += 1
	_show_messages()
	_update_info()
	return true


func _free_stage() -> void:
	if stage != null:
		stage.free_stage()
	stage = null
	player = null


func _update_watch(loaded_spec: Dictionary) -> void:
	var paths: Array[String] = [spec_path]
	var dir := spec_path.get_base_dir()
	var m := manifest
	if m == "":
		m = Spec.find_manifest(dir)
		if m == "":
			m = dir.path_join("assets.json")
	paths.append(m)
	var ref := style_ref
	if ref == "":
		ref = str(loaded_spec.get("style", ""))
	if ref == "" and loaded_spec.is_empty():
		for p in _watch:
			if p.ends_with(".json") and p != spec_path and p != m:
				paths.append(p)
	elif ref != "":
		paths.append(Spec.STYLES_DIR.path_join(ref + ".json") if not ref.ends_with(".json") else Spec.resolve_path(ref, dir))
	var assets: Dictionary = loaded_spec.get("_assets", {})
	for name in [loaded_spec.get("motion", {}).get("asset", ""), loaded_spec.get("preview", {}).get("model", "")]:
		if name != "" and assets.has(name):
			paths.append(str(assets[name].get("path", "")))
	if loaded_spec.is_empty():
		for p in _watch:
			if (p.ends_with(".motion.json") or p.get_extension().to_lower() in ["glb", "gltf"]) and not (p in paths):
				paths.append(p)
	var next := {}
	for p in paths:
		next[p] = _md5(p)
	_watch = next


static func _md5(path: String) -> String:
	return FileAccess.get_md5(path) if FileAccess.file_exists(path) else ""


func _files_changed() -> bool:
	for p in _watch:
		if _md5(p) != _watch[p]:
			return true
	return false


func _process(delta: float) -> void:
	if spec_path != "":
		_poll_left -= delta
		if _poll_left <= 0.0:
			_poll_left = POLL_SECONDS
			if _files_changed():
				_load(true, true)
	if _event_left > 0.0:
		_event_left -= delta
		if _event_left <= 0.0:
			_event.text = ""
	if player == null or not is_instance_valid(player):
		return
	if _replay_left >= 0.0:
		_replay_left -= delta
		if _replay_left < 0.0:
			player.play(0.0)
	var total: float = player.duration()
	if spec.get("loop", false) and not loop_on and player.is_playing() and player.time() >= total:
		player.stop()
		player.seek(total)
	_update_controls()


func _is_playing() -> bool:
	return player != null and (player.is_playing() or _replay_left >= 0.0)


func _shown_time() -> float:
	var t: float = player.time()
	var total: float = player.duration()
	if spec.get("loop", false) and t > total and total > 0.0:
		t = fposmod(t, total)
	return minf(t, total)


func _on_finished() -> void:
	if loop_on:
		_replay_left = LOOP_GAP


func toggle_play() -> void:
	if player == null:
		return
	if _is_playing():
		player.stop()
		_replay_left = -1.0
	else:
		var t: float = player.time()
		if not spec.get("loop", false) and t >= player.duration() - 0.000001:
			t = 0.0
		player.play(t)
	_update_controls()


func restart() -> void:
	if player == null:
		return
	_replay_left = -1.0
	player.play(0.0)
	_update_controls()


func step(n: int) -> void:
	if player == null:
		return
	player.stop()
	_replay_left = -1.0
	var f: float = round(player.time() * FPS) + float(n)
	var t: float = maxf(f / FPS, 0.0)
	if not spec.get("loop", false):
		t = minf(t, player.duration())
	player.seek(t)
	_update_controls()


func seek(t: float) -> void:
	if player == null:
		return
	_replay_left = -1.0
	if player.is_playing():
		player.play(t)
	else:
		player.seek(t)
	_update_controls()


func set_loop(on: bool) -> void:
	loop_on = on
	if not on:
		_replay_left = -1.0
		if player != null and spec.get("loop", false) and player.is_playing():
			player.play(_shown_time())
	_loop_btn.set_pressed_no_signal(on)


func set_speed(index: int) -> void:
	speed_index = clampi(index, 0, SPEEDS.size() - 1)
	if player != null:
		player.speed = SPEEDS[speed_index]
	for i in _speed_btns.size():
		_speed_btns[i].set_pressed_no_signal(i == speed_index)


func set_anchors(on: bool) -> void:
	anchors_on = on
	if spec_path != "":
		_load(true)


func set_live(on: bool) -> void:
	live_on = on
	if spec_path != "":
		_load(true)


func set_style(ref: String) -> void:
	style_ref = ref
	_select_style_item()
	if spec_path != "":
		_load(true)


func _unhandled_input(event: InputEvent) -> void:
	if _picker.visible or player == null:
		return
	if event is InputEventKey and event.pressed:
		var handled := true
		match event.keycode:
			KEY_SPACE:
				if not event.echo:
					toggle_play()
			KEY_LEFT:
				step(-1)
			KEY_RIGHT:
				step(1)
			KEY_R:
				restart()
			KEY_L:
				if not event.echo:
					set_loop(not loop_on)
			KEY_1, KEY_2, KEY_3, KEY_4:
				set_speed(event.keycode - KEY_1)
			KEY_A:
				if not event.echo and spec.has("motion"):
					set_anchors(not anchors_on)
			KEY_V:
				if not event.echo and spec.has("motion"):
					set_live(not live_on)
			_:
				handled = false
		if handled:
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom(0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom(1.0 / 0.9)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_orbiting = event.pressed and stage != null and stage.is_3d
	elif event is InputEventMouseMotion and _orbiting:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_orbiting = false
			return
		var rel: Vector2 = event.relative
		stage.set_view(stage.yaw - rel.x * 0.4, clampf(stage.pitch + rel.y * 0.3, -85.0, 85.0), stage.zoom)


func _zoom(factor: float) -> void:
	if stage == null:
		return
	var z: float = clampf(stage.zoom * factor, 0.15, 6.0)
	if stage.is_3d:
		stage.set_view(stage.yaw, stage.pitch, z)
	else:
		stage.frame_2d(z)


func _on_resized() -> void:
	if stage == null:
		return
	if stage.is_3d:
		stage.set_view(stage.yaw, stage.pitch, stage.zoom)
	else:
		stage.frame_2d(stage.zoom)


func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = UI_LAYER
	add_child(_ui)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(root)

	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 10
	top.offset_right = -10
	top.offset_top = 6
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(row)
	_info = _label(row, "")
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info.clip_text = true
	_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_event = _label(row, "")
	_event.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	_keys = _label(top, KEYS_TEXT)
	_keys.add_theme_color_override("font_color", Color(0.7, 0.72, 0.78))
	_keys.visible = false
	_msg_panel = PanelContainer.new()
	_msg_panel.visible = false
	top.add_child(_msg_panel)
	_msg = Label.new()
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg_panel.add_child(_msg)

	_bar = PanelContainer.new()
	_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bar.offset_left = 10
	_bar.offset_right = -10
	_bar.offset_top = -10
	_bar.offset_bottom = -10
	_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bar.visible = false
	root.add_child(_bar)
	var col := VBoxContainer.new()
	_bar.add_child(col)
	var r1 := HBoxContainer.new()
	col.add_child(r1)
	_slider = HSlider.new()
	_slider.step = 0.0
	_slider.focus_mode = Control.FOCUS_NONE
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.value_changed.connect(_on_slider)
	_slider.drag_started.connect(_on_scrub_start)
	_slider.drag_ended.connect(_on_scrub_end)
	r1.add_child(_slider)
	_time = Label.new()
	_time.custom_minimum_size = Vector2(250, 0)
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	r1.add_child(_time)

	var r2 := HBoxContainer.new()
	col.add_child(r2)
	_play_btn = _button(r2, "Pause", "Play or pause (Space)")
	_play_btn.custom_minimum_size = Vector2(64, 0)
	_play_btn.pressed.connect(toggle_play)
	_button(r2, "Restart", "Play from the start (R)").pressed.connect(restart)
	_button(r2, "-1f", "Previous frame, 1/60 s (Left)").pressed.connect(step.bind(-1))
	_button(r2, "+1f", "Next frame, 1/60 s (Right)").pressed.connect(step.bind(1))
	r2.add_child(VSeparator.new())
	_loop_btn = _button(r2, "Loop", "Replay when the effect ends (L)")
	_loop_btn.toggle_mode = true
	_loop_btn.set_pressed_no_signal(loop_on)
	_loop_btn.toggled.connect(set_loop)
	r2.add_child(VSeparator.new())
	_label(r2, "Speed")
	var group := ButtonGroup.new()
	for i in SPEEDS.size():
		var b := _button(r2, SPEED_LABELS[i], "Play at %s speed (%d)" % [SPEED_LABELS[i], i + 1])
		b.toggle_mode = true
		b.button_group = group
		b.set_pressed_no_signal(i == speed_index)
		b.pressed.connect(set_speed.bind(i))
		_speed_btns.append(b)
	r2.add_child(VSeparator.new())
	_label(r2, "Style")
	_style_pick = OptionButton.new()
	_style_pick.focus_mode = Control.FOCUS_NONE
	_style_pick.tooltip_text = "Play with a built-in style instead of the spec's own"
	_style_pick.add_item("spec's own")
	_style_pick.set_item_metadata(0, "")
	for n in Style.builtin_names():
		_style_pick.add_item(n)
		_style_pick.set_item_metadata(_style_pick.item_count - 1, n)
	_style_pick.item_selected.connect(func(i: int): set_style(str(_style_pick.get_item_metadata(i))))
	r2.add_child(_style_pick)
	_select_style_item()
	r2.add_child(VSeparator.new())
	_anchors_btn = _button(r2, "Anchors", "Draw the motion's tracks, a tick every 1/30 s (A)")
	_anchors_btn.toggle_mode = true
	_anchors_btn.toggled.connect(set_anchors)
	_anchors_btn.visible = false
	_live_btn = _button(r2, "Live", "Replay the motion through the live path, as a game bound to a skeleton records it at 60 fps (V)")
	_live_btn.toggle_mode = true
	_live_btn.toggled.connect(set_live)
	_live_btn.visible = false
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r2.add_child(spacer)
	var hint := _label(r2, "")
	hint.name = "ViewHint"
	hint.add_theme_color_override("font_color", Color(0.7, 0.72, 0.78))

	_picker = PanelContainer.new()
	_picker.set_anchors_preset(Control.PRESET_CENTER)
	_picker.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_picker.grow_vertical = Control.GROW_DIRECTION_BOTH
	_picker.custom_minimum_size = Vector2(460, 320)
	_picker.visible = false
	root.add_child(_picker)
	var pcol := VBoxContainer.new()
	_picker.add_child(pcol)
	_label(pcol, "Pick an example effect (or run with -- --spec <file>)")
	_picker_list = ItemList.new()
	_picker_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_picker_list.item_activated.connect(func(_i: int): _open_selected())
	pcol.add_child(_picker_list)
	var open_btn := Button.new()
	open_btn.text = "Open"
	open_btn.pressed.connect(_open_selected)
	pcol.add_child(open_btn)


func _open_selected() -> void:
	var sel := _picker_list.get_selected_items()
	if not sel.is_empty() and _picker_list.get_item_metadata(sel[0]) is String:
		open(_picker_list.get_item_metadata(sel[0]))


func _label(parent: Node, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	parent.add_child(l)
	return l


func _button(parent: Node, text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	parent.add_child(b)
	return b


func _select_style_item() -> void:
	for i in _style_pick.item_count:
		if str(_style_pick.get_item_metadata(i)) == style_ref:
			_style_pick.select(i)
			return
	_style_pick.add_item("file: " + style_ref.get_file())
	_style_pick.set_item_metadata(_style_pick.item_count - 1, style_ref)
	_style_pick.select(_style_pick.item_count - 1)


static func list_examples(folder: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_list_into(folder, "", out)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.group != b.group:
			return a.group == "" or (b.group != "" and a.group < b.group)
		return a.name < b.name)
	return out


static func _list_into(folder: String, group: String, out: Array[Dictionary]) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".vfx.json"):
			out.append({"group": group, "name": f.trim_suffix(".vfx.json"), "path": folder.path_join(f)})
	for sub in dir.get_directories():
		_list_into(folder.path_join(sub), sub if group == "" else group.path_join(sub), out)


func _show_picker() -> void:
	_picker_list.clear()
	var group := ""
	for e in list_examples(EXAMPLES_DIR):
		if e.group != group:
			group = e.group
			var header := _picker_list.add_item(group + "/")
			_picker_list.set_item_disabled(header, true)
			_picker_list.set_item_selectable(header, false)
		var i := _picker_list.add_item(("    " if group != "" else "") + e.name)
		_picker_list.set_item_metadata(i, e.path)
	if _picker_list.item_count == 0:
		_picker_list.add_item("(no examples in %s)" % EXAMPLES_DIR)
		_picker_list.set_item_disabled(0, true)
	else:
		_picker_list.select(1 if _picker_list.is_item_disabled(0) else 0)
	_bar.visible = false
	_keys.visible = false
	_picker.visible = true
	_info.text = "maneki-vfx preview"


func _on_slider(value: float) -> void:
	seek(value)


func _on_scrub_start() -> void:
	_scrubbing = true
	_scrub_resume = _is_playing()
	if player != null:
		player.stop()
		_replay_left = -1.0


func _on_scrub_end(_changed: bool) -> void:
	_scrubbing = false
	if _scrub_resume and player != null:
		player.play(_slider.value)


func _update_controls() -> void:
	if player == null:
		return
	var t := _shown_time()
	var total: float = player.duration()
	if not _scrubbing:
		_slider.set_value_no_signal(t)
	_time.text = "%.3f s / %.3f s   frame %d / %d" % [t, total, int(round(t * FPS)), int(round(total * FPS))]
	_play_btn.text = "Pause" if _is_playing() else "Play"


func _update_info() -> void:
	if spec.is_empty():
		_info.text = spec_path
		return
	var own := str(spec.get("style", ""))
	var style_name: String = style_ref.get_file() if style_ref != "" else (own + " (spec's own)" if own != "" else "none")
	var parts := PackedStringArray([str(spec.get("name", spec_path.get_file())), str(spec["space"]), "%.2f s%s" % [
		player.duration(), ", loops" if spec.get("loop", false) else "",
	], "style: " + style_name])
	if spec.has("motion"):
		parts.append("follows %s%s" % [str(spec.get("_motion", {}).get("clip", "a motion")), " (live)" if live_on else ""])
	if reloads > 0:
		parts.append("reloaded %d×" % reloads)
	_info.text = "  ·  ".join(parts)
	var hint: Label = _bar.find_child("ViewHint", true, false)
	hint.text = "drag: orbit  ·  wheel: zoom" if spec["space"] == "3d" else "wheel: zoom"


func _show_messages() -> void:
	var lines := PackedStringArray()
	if not errors.is_empty():
		lines.append("The spec has errors. %s" % ("Still showing the last good version." if player != null else "Nothing to show until they are fixed."))
		for e in errors:
			lines.append(str(e))
	if not warnings.is_empty():
		lines.append("Warnings:")
		for w in warnings:
			lines.append(str(w))
	if lines.size() > MAX_MESSAGE_LINES:
		var more := lines.size() - MAX_MESSAGE_LINES
		lines = lines.slice(0, MAX_MESSAGE_LINES)
		lines.append("(%d more lines: every message is also printed to the terminal)" % more)
	_msg.text = "\n".join(lines)
	_msg.add_theme_color_override("font_color", Color(1.0, 0.55, 0.5) if not errors.is_empty() else Color(1.0, 0.85, 0.45))
	_msg_panel.visible = not lines.is_empty()


func _show_event(text: String) -> void:
	_event.text = text + "    "
	_event_left = 0.8


static func _icon() -> Image:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x + 0.5 - 32.0, y + 0.5 - 32.0).length()
			var ring := clampf(1.0 - absf(d - 22.0) / 6.0, 0.0, 1.0)
			var disc := 1.0 if d < 30.0 else 0.0
			img.set_pixel(x, y, Color(0.05, 0.06, 0.09, disc).lerp(Color(0.5, 0.85, 1.0, 1.0), ring * disc))
	return img
