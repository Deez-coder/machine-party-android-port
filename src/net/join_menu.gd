## PortJoinMenu - original code, GPL-3.0-or-later.
##
## The game's Join button only reads an 18-digit Steam lobby id from the clipboard. In the port it opens this menu
## instead: the games announced on this network (PortNet, src/net/session.gd), and "join with a code or address" from
## the clipboard (a room code copied in the lobby, or a host's IP address for networks that block announcements).
## Choosing one starts the game's own join flow (GameManager.join_lobby_id, main_menu.switch_to_lobby_scene()).
## The menu is built in code and works with a controller (focus moves with the stick / D-pad, A chooses) as well
## as with a mouse.
##
## show_invite() is what the lobby's invite button does here: copies the room code and shows it.
extends Node

const LAYER := 90

var _menu: Node                     # the main menu scene while it is open
var _layer: CanvasLayer
var _list: VBoxContainer
var _status: Label
var _first: Control
var _open := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)


func _net() -> Node:
	return get_node_or_null(^"/root/PortNet")


func _on_node_added(n: Node) -> void:
	if n.get_script() and String(n.get_script().resource_path).ends_with("/main_menu.gd"):
		_hook.call_deferred(n)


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
	if _layer:
		_layer.queue_free()
		_layer = null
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
	_status = _label("", 20, Color(0.6, 0.65, 0.72))
	col.add_child(_status)
	col.add_child(HSeparator.new())
	col.add_child(_label("Or copy a room code (the host's lobby: \"copy lobby ID\") or the host's address, then:", 20,
			Color(0.6, 0.65, 0.72)))
	var paste := _button("JOIN WITH COPIED CODE")
	paste.pressed.connect(_join_from_clipboard)
	col.add_child(paste)
	var back := _button("BACK")
	back.pressed.connect(close)
	col.add_child(back)
	_first = paste


func _refresh() -> void:
	if _list == null:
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
		if first == null and not b.disabled:
			first = b
	_status.text = "Looking for games on this Wi-Fi..." if found.is_empty() else ""
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null or not is_instance_valid(focused) or not focused.is_visible_in_tree() or focused.is_queued_for_deletion():
		(first if first else _first).grab_focus.call_deferred()


func _join_from_clipboard() -> void:
	var text := DisplayServer.clipboard_get().strip_edges()
	var digits := text.replace(" ", "").replace("-", "")
	if digits.length() == 18 and digits.is_valid_int():
		_join(int(digits))
		return
	var host := text.get_slice(":", 0)
	if host.is_valid_ip_address():
		var port := int(text.get_slice(":", 1)) if text.contains(":") else 0
		_join(_net().add_address(host, port if port > 0 else _net().GAME_PORT))
		return
	_status.text = "The clipboard holds no room code or address. Copy the code from the host's lobby first."


func _join(lobby: int) -> void:
	var gm := get_node_or_null(^"/root/GameManager")
	if gm == null or not is_instance_valid(_menu):
		return
	gm.join_lobby_id = lobby
	gm.host_game = false
	gm.custom_game = false
	close()
	_menu.switch_to_lobby_scene()


# --- invite: show and copy the room code -----------------------------------------------------------------------------
func show_invite(lobby_id: int) -> void:
	if lobby_id <= 0:
		return
	DisplayServer.clipboard_set(str(lobby_id))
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
	var col := VBoxContainer.new()
	box.add_child(col)
	var code := str(lobby_id)
	col.add_child(_label("Room code (copied): %s %s %s" % [code.substr(0, 6), code.substr(6, 6), code.substr(12)], 26, Color.WHITE))
	col.add_child(_label("Players on this Wi-Fi find the game under Join. Others paste this code there.", 20,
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
