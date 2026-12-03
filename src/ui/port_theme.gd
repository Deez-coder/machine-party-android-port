## PortTheme - original code, GPL-3.0-or-later.
##
## The game's own fonts for our boxes (chat, voice, join menu, room code): like the game's lobby theme
## (themes/lobby_theme.tres), buttons and text fields in Terminal F4 and other text in White Rabbit. The fonts are
## loaded from the player's own game data at runtime; this project ships no game files. If a font is missing (another
## game version), Godot's default font is used.
extends RefCounted

const BUTTON_FONT := "res://fonts/Terminal F4.ttf"
const TEXT_FONT := "res://fonts/whitrabt.ttf"

static var _theme: Theme


static func theme() -> Theme:
	if _theme == null:
		_theme = Theme.new()
		var text: Font = load(TEXT_FONT) if ResourceLoader.exists(TEXT_FONT) else null
		var button: Font = load(BUTTON_FONT) if ResourceLoader.exists(BUTTON_FONT) else null
		if text:
			_theme.default_font = text
		if button:
			for type in ["Button", "LineEdit"]:
				_theme.set_font(&"font", type, button)
	return _theme


## Gives a top-level control (and everything inside it) the game's fonts.
static func apply(c: Control) -> void:
	c.theme = theme()
