## Bot views - original code, GPL-3.0-or-later. Part of PortBots (src/bots/bots.gd).
##
## Split-screen minigames (Knife at the Office, Chisel Gauntlet, Duck Hunt) give every local player a view of their
## own: a SubViewport drawn into a TextureRect. A bot doesn't need to see anything (its brain reads the game's state,
## and aiming checks are physics), so its view is a whole extra render of the scene for nobody. Like an online
## player's view, it isn't shown: its TextureRect is hidden and its viewport stops rendering, and the people's views
## are laid out with the minigame's own layout for that many players (one person: full screen).
## Nothing in the game's scripts is changed; this only moves and hides the rects the game made, and is applied again
## whenever the game makes new ones (Duck Hunt does each round). multiplayer.ini show_bot_screens = true turns it off.
extends RefCounted

const CONTEXTS := ["knife_at_the_office", "chisel_gauntlet", "duck_hunt"]

var _logged := {}


## Called a few times a second during a minigame. `is_bot` tells whether a device is a bot's.
func apply(context: String, minigame: Node, is_bot: Callable) -> void:
	if not CONTEXTS.has(context) or minigame == null:
		return
	var handler = minigame.get("local_handler")
	if handler == null or not is_instance_valid(handler):
		return
	var root = handler.get("viewport_parent") if context == "duck_hunt" else handler.get("local_canvas_root")
	if not root is Control:
		return
	# which viewport belongs to a bot, which to a person
	var bot_of := {}                         # SubViewport -> true (bot) / false (person)
	var owner_of := {}                       # SubViewport -> player node (for overlays)
	if context == "duck_hunt":
		var hunter = minigame.get("hunter_player")
		if hunter and is_instance_valid(hunter) and hunter.get("local_viewport") is SubViewport:
			bot_of[hunter.local_viewport] = _is_bot_player(hunter, is_bot)
		var shared = minigame.get("local_multiplayer_camera_viewport")
		var ducks = minigame.get("duck_players")
		if shared is SubViewport and ducks is Dictionary and not ducks.is_empty():
			var all_bots := true
			for d in ducks.values():
				if is_instance_valid(d) and not _is_bot_player(d, is_bot):
					all_bots = false
			bot_of[shared] = all_bots
	else:
		var players = minigame.get("players")
		if not players is Dictionary:
			return
		for p in players.values():
			if is_instance_valid(p) and p.get("local_viewport") is SubViewport:
				bot_of[p.local_viewport] = _is_bot_player(p, is_bot)
				owner_of[p.local_viewport] = p
	if not bot_of.values().has(true) or not bot_of.values().has(false):
		return                               # no bots, or nobody to give the screen to
	# the game's rects for those viewports, in the order it made them
	var people: Array[TextureRect] = []
	for child in (root as Control).get_children():
		if not child is TextureRect or not is_instance_valid(child):
			continue
		var tex = (child as TextureRect).texture
		if not tex is ViewportTexture:
			continue
		var vp := _viewport_of(tex as ViewportTexture, bot_of.keys())
		if vp == null:
			continue
		if bot_of[vp]:
			if child.visible:
				child.visible = false
			if vp.render_target_update_mode != SubViewport.UPDATE_DISABLED:
				vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_hide_overlays(handler, owner_of.get(vp))
		else:
			people.append(child)
	if people.is_empty():
		return
	# the people's views, laid out as the game lays out that many players
	var screen: Vector2 = (root as Control).get_viewport_rect().end
	var layout := _layout(handler, context, people.size())
	for i in people.size():
		var r := people[i]
		var spot: Array = layout[mini(i, layout.size() - 1)]
		var pos: Vector2 = screen * (spot[0] as Vector2)
		var size: Vector2 = screen * (spot[1] as Vector2)
		if r.position != pos or r.size != size:
			r.position = pos
			r.size = size
			var vp := _viewport_of(r.texture as ViewportTexture, bot_of.keys())
			if vp:
				vp.size = Vector2i(size)
			_move_overlays(handler, owner_of.get(vp) if vp else null, pos, size)
			# Chisel Gauntlet maps the mouse into the keyboard player's view with its layout spot
			if handler.get("keyboard_rect") == r and handler.get("keyboard_values") is Array:
				handler.set("keyboard_values", spot)
	var key := "%s:%d" % [context, minigame.get_instance_id()]
	if not _logged.has(key):
		_logged[key] = true
		print("[port] bots: %s: bot views not drawn, %d person view(s) laid out" % [context, people.size()])


func _is_bot_player(p: Node, is_bot: Callable) -> bool:
	var pp = p.get("player_presence")
	return pp != null and is_bot.call(int(pp.device_id))


func _viewport_of(tex: ViewportTexture, viewports: Array) -> SubViewport:
	for vp in viewports:
		if is_instance_valid(vp) and (vp as SubViewport).get_texture() == tex:
			return vp
	return null


func _layout(handler: Object, context: String, count: int) -> Array:
	if context != "duck_hunt":
		var consts: Dictionary = handler.get_script().get_script_constant_map()
		var layouts = consts.get("Layouts")
		if layouts is Dictionary and layouts.has(count):
			return layouts[count]
	if count <= 1:
		return [[Vector2.ZERO, Vector2.ONE]]
	return [[Vector2.ZERO, Vector2(0.5, 1.0)], [Vector2(0.5, 0.0), Vector2(0.5, 1.0)]]


## Per-player things drawn over a view: name tags (Chisel Gauntlet) and the infection vignette (Knife).
func _overlays(handler: Object, p) -> Array:
	var out := []
	if p == null:
		return out
	for prop in ["overlay_templates", "vignette_color_rects"]:
		var d = handler.get(prop)
		if d is Dictionary and d.has(p) and d[p] is Control and is_instance_valid(d[p]):
			out.append(d[p])
	return out


func _hide_overlays(handler: Object, p) -> void:
	for c in _overlays(handler, p):
		c.visible = false


func _move_overlays(handler: Object, p, pos: Vector2, size: Vector2) -> void:
	for c in _overlays(handler, p):
		c.position = pos
		c.size = size
