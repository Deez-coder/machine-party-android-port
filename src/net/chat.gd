## PortChat - original code, GPL-3.0-or-later. From the Buckshot Roulette port's src/ui/chat.gd (same author),
## adapted to Machine Party's scenes, PortNet and our touch view.
##
## In-game chat for multiplayer: a CHAT button at the top right of the lobby and during an online match (only while
## in a lobby; multiplayer.ini chat = on, the default). It opens a small box with the last messages, a text field and
## SEND. Messages go to the host, which forwards them (PortNet.send_chat: 200 characters, plain text, 10 per 10 s).
## While the box is closed, a new message shows for a few seconds under the button and the button counts unread ones.
##
## Touch: our boxes are passed to the touch view (port.touch.TouchPad.setPassRects), so a finger that lands on them
## reaches the game instead of the pads; the game itself does not turn touches into mouse clicks, so taps on our boxes
## are handled here (a button is pressed, the text field gets the focus and the phone keyboard). Mouse and keyboard on
## the PC work as usual.
extends Node

const LOBBY_SCENE := "res://scenes/lobby/lobby_scene.tscn"
const MATCH_SCENE := "res://scenes/game.tscn"
const MAX_LINES := 100
const SEND_INTERVAL := 1.0
const POPUP_SECONDS := 4.0
const LAYER := 55
const PortTheme := preload("res://port/ui/port_theme.gd")

var enabled := true
var _net: Node
var _overlay: Array[Control] = []
var _layer: CanvasLayer
var _button: Button
var _panel: PanelContainer
var _log: Label
var _scroll: ScrollContainer
var _entry: LineEdit
var _popup: Label
var _lines: Array[String] = []
var _unread := 0
var _last_send := -10.0
var _popup_until := 0.0
var _scene_path := ""
var _drag_scroll := false
var _pad = null                    # JavaClass port.touch.TouchPad (Android)
var _pad_check := 0.0
var _pad_rects := PackedFloat32Array()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var settings := get_node_or_null(^"/root/PortSettings")
	if settings:
		enabled = settings.get_value("multiplayer", "chat").to_lower() != "off"
	_net = get_node_or_null(^"/root/PortNet")
	if _net:
		_net.chat_received.connect(_on_chat)
	if OS.get_name() == "Android" and ClassDB.class_exists("JavaClassWrapper"):
		_pad = JavaClassWrapper.wrap("port.touch.TouchPad")
	_build()


func register(c: Control) -> void:
	for i in range(_overlay.size() - 1, -1, -1):   # boxes of closed menus
		if not is_instance_valid(_overlay[i]):
			_overlay.remove_at(i)
	if not _overlay.has(c):
		_overlay.append(c)


## Boxes other scripts add (the voice chat's mic button) take part in touch routing too.
func overlay_rects() -> Array[Control]:
	return _overlay


func in_session() -> bool:
	return _net != null and _net.in_session()


## A control another script puts in the chat box's top row, left of CLOSE (the voice chat's microphone picker).
func add_header_control(c: Control) -> void:
	var close: Control = _panel.find_children("*", "Button", true, false).filter(
			func(b: Button) -> bool: return b.text == "CLOSE")[0]
	close.get_parent().add_child(c)
	close.get_parent().move_child(c, close.get_index())
	register(c)
	_style()


func is_open() -> bool:
	return _panel.visible


## The lowest edge of what the chat shows under its button (the open box or a message popup); the voice chat's
## "talking" line goes below it.
func boxes_bottom() -> float:
	if not _layer.visible:
		return 0.0
	if _panel.visible:
		return _panel.get_rect().end.y
	if _popup.visible:
		var text_h := _popup.get_line_count() * _popup.get_line_height() if _popup.text != "" else 0
		return _popup.position.y + text_h
	return 0.0


## A short line under the buttons (the voice chat's microphone messages).
func notice(text: String) -> void:
	_popup.text = text
	_popup_until = Time.get_ticks_msec() / 1000.0 + 6.0


func _input(event: InputEvent) -> void:
	# Taps work on every registered box that is on screen, also while the chat itself is hidden (the join menu).
	if event is InputEventScreenTouch:
		if event.pressed and consume_tap(event.position):
			get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenDrag and _drag_scroll:
		_scroll.scroll_vertical -= int(round(event.relative.y))
		get_viewport().set_input_as_handled()


## A finger that came through the touch view onto one of our boxes.
func consume_tap(pos: Vector2) -> bool:
	_drag_scroll = _panel.visible and _scroll.get_global_rect().has_point(pos)
	var hit_any := false
	for i in range(_overlay.size() - 1, -1, -1):
		var c := _overlay[i]
		if not is_instance_valid(c) or not c.is_visible_in_tree() or not c.get_global_rect().has_point(pos):
			continue
		hit_any = true
		if c is LineEdit:
			if c.has_focus():
				c.release_focus()       # focusing again brings the keyboard back after it was closed
			c.grab_focus()
			DisplayServer.virtual_keyboard_show(c.text, Rect2(), DisplayServer.KEYBOARD_TYPE_DEFAULT, MAX_LINES)
			return true
		if c is BaseButton and not c.disabled:
			c.pressed.emit()
			return true
	if hit_any:
		return true
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit and _overlay.has(focused):
		focused.release_focus()
		DisplayServer.virtual_keyboard_hide()
	return false


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = LAYER
	add_child(_layer)
	_button = Button.new()
	_button.text = "CHAT"
	_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button.focus_mode = Control.FOCUS_NONE
	_button.pressed.connect(_toggle)
	_layer.add_child(_button)
	PortTheme.apply(_button)                 # the game's fonts
	_popup = Label.new()
	_popup.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_popup.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_popup)
	PortTheme.apply(_popup)
	_panel = PanelContainer.new()
	_layer.add_child(_panel)
	PortTheme.apply(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 8)
	_panel.add_child(box)
	var top := HBoxContainer.new()
	var title := Label.new()
	title.text = "CHAT"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var close := Button.new()
	close.text = "CLOSE"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(_toggle)
	top.add_child(close)
	box.add_child(top)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(0, 190)
	box.add_child(_scroll)
	_log = Label.new()
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_scroll.add_child(_log)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	_entry = LineEdit.new()
	_entry.max_length = 200
	_entry.placeholder_text = "Message"
	_entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entry.text_submitted.connect(func(_t: String) -> void: _send())
	_entry.keep_editing_on_text_submit = true
	row.add_child(_entry)
	var send := Button.new()
	send.text = "SEND"
	send.focus_mode = Control.FOCUS_NONE
	send.pressed.connect(_send)
	row.add_child(send)
	box.add_child(row)
	for c: Control in [_button, _panel, close, _entry, send]:
		register(c)
	_style()
	_layer.visible = false
	_panel.visible = false


func _process(delta: float) -> void:
	var scene := get_tree().current_scene
	var path: String = scene.scene_file_path if scene else ""
	if path != _scene_path:
		_scene_path = path
		_place()
	var show := enabled and in_session() and (path == LOBBY_SCENE or path == MATCH_SCENE)
	if show != _layer.visible:
		_layer.visible = show
		if not show:
			_panel.visible = false
			_entry.release_focus()
	_popup.visible = show and not _panel.visible and Time.get_ticks_msec() / 1000.0 < _popup_until
	if _panel.visible:
		_lift_above_keyboard()
	_update_pad(delta)


## Top right corner, under the touch view's hide ring; the box opens below the button.
func _place() -> void:
	_set_rect(_button, -150, 16, -20, 60)
	_set_rect(_popup, -560, 66, -20, 130)
	_set_rect(_panel, -560, 66, -20, 66 + 320)


func keyboard_top() -> float:
	var base_h := get_viewport().get_visible_rect().size.y
	var kh := DisplayServer.virtual_keyboard_get_height()
	if kh <= 0:
		return base_h
	return base_h - kh * base_h / maxf(float(DisplayServer.window_get_size().y), 1.0)


## While typing on a phone the keyboard covers the lower half: the box moves up so the text field stays visible.
func _lift_above_keyboard() -> void:
	var top := 66.0
	var log_h := 190.0
	var kb := keyboard_top()
	if _entry.has_focus() and kb < top + 320 + 8:
		log_h = clampf(kb - 8 - 130 - 8, 30.0, 190.0)
		top = maxf(8.0, kb - 8 - (log_h + 130))
	if _scroll.custom_minimum_size.y != log_h:
		_scroll.custom_minimum_size.y = log_h
	_panel.offset_top = top
	_panel.offset_bottom = top + log_h + 130


static func _set_rect(c: Control, left: float, top: float, right: float, bottom: float) -> void:
	c.anchor_left = 1.0
	c.anchor_right = 1.0
	c.offset_left = left
	c.offset_top = top
	c.offset_right = right
	c.offset_bottom = bottom


func _toggle() -> void:
	_panel.visible = not _panel.visible
	if _panel.visible:
		_unread = 0
		_update_button()
		_refresh_log(true)
	else:
		_entry.release_focus()
		DisplayServer.virtual_keyboard_hide()


func _send() -> void:
	var text: String = _net.clean_chat(_entry.text) if _net else ""
	if text == "":
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_send < SEND_INTERVAL:
		return
	_last_send = now
	_entry.text = ""
	_net.send_chat(text)           # our own message comes back through chat_received


func _on_chat(sender: int, text: String) -> void:
	if not enabled or text == "":
		return
	var mine: bool = sender == _net.my_peer()
	var line := "%s: %s" % ["You" if mine else _net.member_name(sender), text]
	_lines.append(line)
	if _lines.size() > MAX_LINES:
		_lines.remove_at(0)
	print("[port] chat: %s" % line)
	if _panel.visible:
		_refresh_log()
	elif not mine:
		_unread += 1
		_update_button()
		_popup.text = line
		_popup_until = Time.get_ticks_msec() / 1000.0 + POPUP_SECONDS


func _refresh_log(to_end := false) -> void:
	var bar := _scroll.get_v_scroll_bar()
	var at_end := to_end or _scroll.scroll_vertical >= int(bar.max_value - bar.page) - 4
	_log.text = "\n".join(_lines)
	if at_end:
		_scroll_to_end.call_deferred()


func _scroll_to_end() -> void:
	await get_tree().process_frame
	_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func _update_button() -> void:
	_button.text = "CHAT (%d)" % _unread if _unread > 0 else "CHAT"


## Dark boxes with white text, readable over every scene.
func _style() -> void:
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.05, 0.06, 0.08, 0.9)
	frame.set_corner_radius_all(10)
	frame.set_content_margin_all(12)
	_panel.add_theme_stylebox_override(&"panel", frame)
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color(0.05, 0.06, 0.08, 0.75)
	btn.set_corner_radius_all(10)
	btn.set_content_margin_all(8)
	for c in _layer.find_children("*", "Button", true, false) + [_button]:
		for key in [&"normal", &"hover", &"pressed", &"focus"]:
			c.add_theme_stylebox_override(key, btn)
	var field := StyleBoxFlat.new()
	field.bg_color = Color(0, 0, 0, 0.6)
	field.set_corner_radius_all(6)
	field.set_content_margin_all(8)
	_entry.add_theme_stylebox_override(&"normal", field)
	_entry.add_theme_stylebox_override(&"focus", field)
	for c in [_button, _popup, _log, _entry] + _layer.find_children("*", "Label", true, false) \
			+ _layer.find_children("*", "Button", true, false):
		c.add_theme_font_size_override(&"font_size", 24)
	_popup.add_theme_color_override(&"font_shadow_color", Color.BLACK)
	_popup.add_theme_constant_override(&"shadow_offset_x", 2)
	_popup.add_theme_constant_override(&"shadow_offset_y", 2)


# --- the touch view: let fingers on our boxes through to the game ---------------------------------------------------
func _update_pad(delta: float) -> void:
	if _pad == null:
		return
	_pad_check -= delta
	if _pad_check > 0.0:
		return
	_pad_check = 0.25
	var to_window := get_tree().root.get_final_transform()
	var size := Vector2(DisplayServer.window_get_size())
	var rects := PackedFloat32Array()
	for c in _overlay:
		if is_instance_valid(c) and c.is_visible_in_tree():
			var r := c.get_global_rect()
			var a := to_window * r.position / size
			var b := to_window * r.end / size
			rects.append_array([a.x, a.y, b.x, b.y])
	if rects != _pad_rects:
		_pad_rects = rects
		_pad.setPassRects(rects)
