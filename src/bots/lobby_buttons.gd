## Bot buttons in the local lobby - original code, GPL-3.0-or-later. Part of PortBots (src/bots/bots.gd).
##
## A row at the top left: "+ BOT", "- BOT" and the level ("BOTS: NORMAL", tap to change). Mouse, touch (taps go through
## PortChat's routing, like the chat button's) and keyboard: B adds a bot, N removes one. Added as a child of the lobby,
## so it goes away with it.
extends CanvasLayer

var bots: Node
var _add: Button
var _remove: Button
var _level: Button
var _row: HBoxContainer


func _ready() -> void:
	layer = 6
	_row = HBoxContainer.new()
	_row.position = Vector2(24, 20)
	_row.add_theme_constant_override(&"separation", 10)
	add_child(_row)
	_add = _button("+ BOT", func() -> void: bots.add_bot())
	_remove = _button("- BOT", func() -> void: bots.remove_bot())
	_level = _button("", _next_level)
	var chat := get_node_or_null(^"/root/PortChat")
	if chat and chat.has_method("register"):
		for b in [_add, _remove, _level]:
			chat.register(b)
	_refresh()


func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 44)
	b.pressed.connect(func() -> void:
		on_press.call()
		_refresh())
	_row.add_child(b)
	var theme_script := load("res://port/ui/port_theme.gd")
	if theme_script:
		theme_script.apply(b)
	b.add_theme_font_size_override(&"font_size", 22)
	return b


func _next_level() -> void:
	var i: int = bots.LEVELS.find(bots.level)
	bots.set_level(bots.LEVELS[(i + 1) % bots.LEVELS.size()])


func _refresh() -> void:
	if not is_instance_valid(_add):
		return
	_add.disabled = not bots.can_add()
	_remove.disabled = bots.bot_count() == 0
	_level.text = "BOTS: " + String(bots.level).to_upper()


func _process(_delta: float) -> void:
	_refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or get_viewport().gui_get_focus_owner() is LineEdit:
		return                            # (not while a name is being typed)
	if k.keycode == KEY_B:
		bots.add_bot()
	elif k.keycode == KEY_N:
		bots.remove_bot()
