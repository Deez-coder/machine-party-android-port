## PortJoinMenu - original code, GPL-3.0-or-later.
##
## The game's Join button only reads an 18-digit Steam lobby id from the clipboard. In the port it opens this menu
## instead: the games announced on this network (PortNet, src/net/session.gd), a box to type the host's room code, and
## "join with copied code" (a room code copied from a chat message, or a host's IP address for networks that block
## announcements). Choosing one starts the game's own join flow (GameManager.join_lobby_id,
## main_menu.switch_to_lobby_scene()). The menu is built in code and works with a controller or the on-screen pad
## (focus moves with the stick / D-pad, A chooses), a mouse, and taps (passed through the touch view by PortChat).
##
## Room codes are the lobby ID written short (src/net/lobby_code.gd, e.g. 7K3Q-M9XD-2PHT, as in the Buckshot port); the
## 18 digits still work everywhere. In the lobby, the code is shown above the bottom buttons, and the invite button and
## the game's COPY ROOM ID copy the short code.
extends Node

const LAYER := 90
const LobbyCode := preload("res://port/net/lobby_code.gd")
const LOBBY_SCENE := "res://scenes/lobby/lobby_scene.tscn"
const PortTheme := preload("res://port/ui/port_theme.gd")

var _menu: Node                     # the main menu scene while it is open
var _layer: CanvasLayer
var _list: VBoxContainer
var _status: Label
var _entry: LineEdit
var _first: Control
var _open := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)


func _net() -> Node:
	return get_node_or_null(^"/root/PortNet")


func _on_node_added(n: Node) -> void:
	var sc: Script = n.get_script()
	if sc == null:
		return
	var path := String(sc.resource_path)
	if path.ends_with("/main_menu.gd"):
		_hook.call_deferred(n)
	elif path.ends_with("/lobby_handler.gd"):
		_hook_lobby.call_deferred(n)


func _hook(menu: Node) -> void:
	await get_tree().process_frame   # the menu connects its buttons in _ready
	if not is_instance_valid(menu):
		return
	var join: Button = menu.get("start_join_button")
	if join == null or _net() == null:
		return
	for c in join.pressed.get_connections():
		join.pressed.disconnect(c.callable)
	join.pressed.connect(open.bind(menu))
	_menu = menu
	print("[port] join menu: ready")


# --- the menu --------------------------------------------------------------------------------------------------------
func open(menu: Node) -> void:
	if _open:
		return
	_open = true
	_menu = menu
	var net := _net()
	net.start_browsing()
	net.lobbies_changed.connect(_refresh)
	_build()
	_refresh()


func close() -> void:
	if not _open:
		return
	_open = false
	var net := _net()
	if net:
		net.stop_browsing()
		if net.lobbies_changed.is_connected(_refresh):
			net.lobbies_changed.disconnect(_refresh)
	DisplayServer.virtual_keyboard_hide()
	if _layer:
		_layer.queue_free()
		_layer = null
	_entry = null
	if is_instance_valid(_menu):
		var join: Button = _menu.get("start_join_button")
		if join and join.is_visible_in_tree():
			join.grab_focus()


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = LAYER
	add_child(_layer)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(shade)
	PortTheme.apply(shade)                   # the game's fonts
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(760, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.11, 0.97)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", style)
	shade.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	col.add_child(_label("JOIN A GAME", 34, Color.WHITE))
	col.add_child(_label("Games on this network", 22, Color(0.6, 0.65, 0.72)))
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	col.add_child(_list)
	col.add_child(HSeparator.new())
	col.add_child(_label("Or type the room code shown in the host's lobby:", 22, Color(0.6, 0.65, 0.72)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_entry = LineEdit.new()
	_entry.placeholder_text = "7K3Q-M9XD-2PHT"
	_entry.max_length = 40
	_entry.custom_minimum_size = Vector2(0, 56)
	_entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entry.add_theme_font_size_override("font_size", 26)
	_entry.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT     # codes have letters
	_entry.text_submitted.connect(func(_t: String) -> void: _join_typed())
	row.add_child(_entry)
	var join := _button("JOIN")
	join.custom_minimum_size.x = 140
	join.pressed.connect(_join_typed)
	row.add_child(join)
	col.add_child(row)
	var paste := _button("JOIN WITH COPIED CODE")
	paste.pressed.connect(_join_from_clipboard)
	col.add_child(paste)
	_status = _label("", 20, Color(0.95, 0.75, 0.4))
	col.add_child(_status)
	var back := _button("BACK")
	back.pressed.connect(close)
	col.add_child(back)
	_first = paste
	for c: Control in [_entry, join, paste, back]:
		_tappable(c)


func _refresh() -> void:
	if _list == null or not is_instance_valid(_list):
		return
	for c in _list.get_children():
		c.queue_free()
	var found: Array = _net().lobbies()
	var first: Control = null
	for l in found:
		var text := "%s   %d/%d" % [l.name, l.players, l.limit]
		if not l.compatible:
			text += "   (other game version)"
		elif not l.joinable:
			text += "   (playing)"
		var b := _button(text)
		b.disabled = not (l.compatible and l.joinable)
		b.pressed.connect(_join.bind(int(l.lobby)))
		_list.add_child(b)
		_tappable(b)
		if first == null and not b.disabled:
			first = b
	if found.is_empty():
		var looking := _label("Looking for games on this Wi-Fi...", 20, Color(0.6, 0.65, 0.72))
		_list.add_child(looking)
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null or not is_instance_valid(focused) or not focused.is_visible_in_tree() or focused.is_queued_for_deletion():
		(first if first else _first).grab_focus.call_deferred()


## Taps on it reach it (the touch view lets them through; PortChat turns them into presses and focus).
func _tappable(c: Control) -> void:
	var chat := get_node_or_null(^"/root/PortChat")
	if chat and chat.has_method("register"):
		chat.register(c)


func _join_typed() -> void:
	if _entry == null:
		return
	var id: int = LobbyCode.parse(_entry.text)
	if id == 0:
		_status.text = "A room code has 12 letters and digits, like 7K3Q-M9XD-2PHT."
		return
	_join(id)


func _join_from_clipboard() -> void:
	var text := DisplayServer.clipboard_get().strip_edges()
	var id: int = LobbyCode.parse(text)
	if id != 0:
		_join(id)
		return
	var host := text.get_slice(":", 0)
	if host.is_valid_ip_address():
		var port := int(text.get_slice(":", 1)) if text.contains(":") else 0
		_join(_net().add_address(host, port if port > 0 else _net().GAME_PORT))
		return
	_status.text = "The clipboard holds no room code or address. Copy the code first, or type it above."


func _join(lobby: int) -> void:
	var gm := get_node_or_null(^"/root/GameManager")
	if gm == null or not is_instance_valid(_menu):
		return
	gm.join_lobby_id = lobby
	gm.host_game = false
	gm.custom_game = false
	close()
	_menu.switch_to_lobby_scene()


# --- the lobby: the room code on screen, and copying it -------------------------------------------------------------
func _hook_lobby(handler: Node) -> void:
	await get_tree().process_frame
	if not is_instance_valid(handler):
		return
	var scene := get_tree().current_scene
	var copy: Button = handler.get("copy_lobby_id_button")
	if copy:
		# The game puts the 18 digits on the clipboard; a moment later (two clipboard writes must not land out of
		# order on a phone) the short code replaces them, as in the Buckshot port.
		copy.pressed.connect(func() -> void:
			get_tree().create_timer(0.2, true, false, true).timeout.connect(_copy_code), CONNECT_DEFERRED)
	var layer := CanvasLayer.new()
	layer.layer = 5
	handler.add_child(layer)                 # goes away with the lobby
	var label := Label.new()
	label.anchor_top = 1.0
	label.anchor_bottom = 1.0
	label.offset_left = 36
	label.offset_right = 700
	label.offset_top = -100
	label.offset_bottom = -64
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	PortTheme.apply(label)
	label.add_theme_font_size_override(&"font_size", 24)
	label.add_theme_color_override(&"font_color", Color.WHITE)
	label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	label.add_theme_constant_override(&"outline_size", 6)
	layer.add_child(label)
	var update := func() -> void:
		var id: int = _net().lobby_id if _net() else 0
		label.text = ("ROOM CODE  " + LobbyCode.encode(id)) if id > 0 else ""
	update.call()
	var t := Timer.new()                      # the id arrives once the lobby is created or joined
	t.wait_time = 0.5
	t.autostart = true
	t.timeout.connect(update)
	layer.add_child(t)
	if scene:
		print("[port] lobby: room code shown")


func _copy_code() -> void:
	var id: int = _net().lobby_id if _net() else 0
	if id > 0:
		DisplayServer.clipboard_set(LobbyCode.encode(id))


# --- invite: show and copy the room code -----------------------------------------------------------------------------
func show_invite(lobby_id: int) -> void:
	if lobby_id <= 0:
		return
	var code: String = LobbyCode.encode(lobby_id)
	DisplayServer.clipboard_set(code)
	var layer := CanvasLayer.new()
	layer.layer = LAYER
	add_child(layer)
	var box := PanelContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.position.y = 40
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.11, 0.95)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(20)
	box.add_theme_stylebox_override("panel", style)
	layer.add_child(box)
	PortTheme.apply(box)
	var col := VBoxContainer.new()
	box.add_child(col)
	col.add_child(_label("Room code (copied): " + code, 26, Color.WHITE))
	col.add_child(_label("Players on this Wi-Fi find the game under Join. Others type or paste this code there.", 20,
			Color(0.6, 0.65, 0.72)))
	get_tree().create_timer(6.0, true, false, true).timeout.connect(layer.queue_free)


# --- widgets ---------------------------------------------------------------------------------------------------------
func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 56)
	b.add_theme_font_size_override("font_size", 24)
	b.focus_mode = Control.FOCUS_ALL
	return b
