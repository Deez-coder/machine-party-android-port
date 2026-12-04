## PortBots - original code, GPL-3.0-or-later.
##
## Computer players for local games, so one person can play alone (or fill empty seats). Written for Party Port after
## looking at how a PC bot mod approached it; none of that mod's code or game-script edits are used. Instead:
##   - A bot is a local player on a virtual controller (device BOT_DEVICE_BASE + n). It joins the local lobby through
##     the lobby's own rejoin() path, so the game builds its player like any controller player's (set_local() marks
##     the controller connected, which every minigame checks).
##   - A bot "presses buttons" by sending InputEventAction events for its own device's actions ("40action_1",
##     "40left", ...), the actions MultiplayerInput creates per device. The game reads them exactly as a pad's: rules,
##     scoring and timing are the game's own. Scripts that read input in _unhandled_input get the events too.
##   - Each minigame has a brain (src/bots/brains/<minigame>.gd) that only reads the game's state and decides what
##     to press, with a reaction time and occasional mistakes by level (Easy, Normal, Hard). A minigame without a
##     brain: the bot stands still.
##   - Bots press "ready" in the lobby and on the briefing screens between minigames.
##   - While a bot is in the game, achievements and statistics don't change (src/platform/steam_stub.gd asks
##     blocks_achievements()): a bot's play must never unlock anything for the person.
## Local play only. The lobby gets three buttons (src/bots/lobby_buttons.gd): add a bot, remove one, level.
## multiplayer.ini bot_level = easy | normal | hard (the level new bots get; the lobby button changes it).
extends Node

const BOT_DEVICE_BASE := 40          # virtual devices 40..43 (touch pads are 14-15, the dev test driver 20+)
const MAX_PLAYERS := 4
const LEVELS := ["easy", "normal", "hard"]
const BRAINS := {
	"burn_recycle": "res://port/bots/brains/burn_recycle.gd",
	"chisel_gauntlet": "res://port/bots/brains/chisel_gauntlet.gd",
	"disco_dodge": "res://port/bots/brains/disco_dodge.gd",
	"duck_hunt": "res://port/bots/brains/duck_hunt.gd",
	"dvd_roomba": "res://port/bots/brains/dvd_roomba.gd",
	"escalator_pit": "res://port/bots/brains/escalator_pit.gd",
	"exploding_collar_race": "res://port/bots/brains/exploding_collar_race.gd",
	"forklift_certified": "res://port/bots/brains/forklift_certified.gd",
	"green_pea": "res://port/bots/brains/green_pea.gd",
	"junk_platform": "res://port/bots/brains/junk_platform.gd",
	"knife_at_the_office": "res://port/bots/brains/knife_at_the_office.gd",
	"manufacture_gun": "res://port/bots/brains/manufacture_gun.gd",
	"smoke_break": "res://port/bots/brains/smoke_break.gd",
	"spine_breaker": "res://port/bots/brains/spine_breaker.gd",
	"train_race": "res://port/bots/brains/train_race.gd",
}
const LobbyButtons := preload("res://port/bots/lobby_buttons.gd")
const BotViews := preload("res://port/bots/bot_views.gd")
const NavGrid := preload("res://port/bots/nav_grid.gd")

## device -> {name, level}
var bots := {}
var level := "normal"
var debug := false                   # brains log what they see and decide (dev test driver --bot-debug)
var all_bots_allowed := false        # dev test driver --all-bots: a game of bots only (normally a person is player 1)
var _brains := {}                    # device -> brain (RefCounted), for the current minigame
var _brain_context := ""
var _held := {}                      # "device|action" -> true (pressed and not yet released)
var _lobby_hooked: Node = null
var _blocked_logged := false
var _views := BotViews.new()
var _nav: Dictionary = {}            # minigame instance id -> NavGrid (built on first use, shared by all bots)
var _views_cool := 0.0
var show_bot_screens := false        # multiplayer.ini show_bot_screens: draw bots' split-screen views anyway


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var s := get_node_or_null(^"/root/PortSettings")
	show_bot_screens = s != null and str(s.get_value("multiplayer", "show_bot_screens")) == "true"
	var v: String = s.get_value("multiplayer", "bot_level") if s else ""
	if v in LEVELS:
		level = v
	get_tree().node_added.connect(_on_node_added)


func has_bots() -> bool:
	return not bots.is_empty()


func is_bot_device(device: int) -> bool:
	return bots.has(device)


## True while bots take part in a local game (achievements and statistics stay as they are).
func blocks_achievements() -> bool:
	if bots.is_empty() or not GameManager.local_game:
		return false
	for dev in bots:
		if PlayerManager.player_presences.has(dev):
			if not _blocked_logged:
				_blocked_logged = true
				print("[port] bots: achievements and statistics paused while bots play")
			return true
	return false


func set_level(l: String) -> void:
	if not l in LEVELS:
		return
	level = l
	for dev in bots:
		bots[dev].level = l
	var s := get_node_or_null(^"/root/PortSettings")
	if s and s.has_method("save_value"):
		s.save_value("multiplayer", "bot_level", l)


# --- the local lobby ---------------------------------------------------------------------------------------------------
func _on_node_added(n: Node) -> void:
	if n.get_parent() == get_tree().root and String(n.scene_file_path).ends_with("local_lobby.tscn"):
		_hook_lobby.call_deferred(n)


func _hook_lobby(lobby: Node) -> void:
	if not is_instance_valid(lobby):
		return
	_lobby_hooked = lobby
	_forget_missing_bots(lobby)
	var ui := LobbyButtons.new()
	ui.bots = self
	lobby.add_child(ui)                # goes away with the lobby


## The lobby rejoins every player of the last game; bots that are no longer in it are forgotten.
func _forget_missing_bots(lobby: Node) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(lobby):
		return
	var data: Dictionary = lobby.get("player_data") if lobby.get("player_data") != null else {}
	var present := {}
	for pid in data:
		present[int(data[pid].get("device", -99))] = true
	for dev in bots.keys():
		if not present.has(dev):
			bots.erase(dev)


func lobby() -> Node:
	return _lobby_hooked if is_instance_valid(_lobby_hooked) else null


## Can a bot be added now: a person must be player 1 (the lobby's main player), and a seat must be free.
func can_add() -> bool:
	var l := lobby()
	if l == null:
		return false
	var data: Dictionary = l.player_data
	if all_bots_allowed:
		return data.size() < MAX_PLAYERS
	return data.has(0) and not is_bot_device(int(data[0].device)) and data.size() < MAX_PLAYERS


func add_bot() -> bool:
	if not can_add():
		return false
	var l := lobby()
	var dev := -1
	for i in MAX_PLAYERS:
		if not bots.has(BOT_DEVICE_BASE + i):
			dev = BOT_DEVICE_BASE + i
			break
	if dev < 0:
		return false
	_create_actions(dev)
	var bot_name := "BOT %d" % (dev - BOT_DEVICE_BASE + 1)
	bots[dev] = {"name": bot_name, "level": level, "persona": _make_persona()}
	l.rejoin({"device_id": dev, "using_joystick": true, "player_name": bot_name})
	print("[port] bots: %s joined (%s)" % [bot_name, level])
	_dress_and_ready.call_deferred(dev)
	return true


## Each bot is its own player for the whole session: some are quicker, some steadier, some get distracted, some
## like to take risks. The brain multiplies its level's numbers by these (src/bots/brain.gd).
func _make_persona() -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.randomize()
	return {
		"speed": r.randf_range(0.8, 1.25),       # reaction time multiplier
		"pace": r.randf_range(0.8, 1.2),         # presses-per-second multiplier
		"steady": r.randf_range(0.0, 1.0),       # 1 = even rhythm, 0 = uneven, bursts and pauses
		"focus": r.randf_range(0.6, 1.0),        # lower = more moments of not paying attention
		"nerve": r.randf_range(0.0, 1.0),        # higher = takes more risks (greedier targets, later stops)
		"slip": r.randf_range(0.7, 1.4),         # mistake chance multiplier
		"wobble": r.randf_range(0.04, 0.16),     # how unsteady its stick is
	}


## The newest bot leaves.
func remove_bot() -> bool:
	var l := lobby()
	if l == null or bots.is_empty():
		return false
	var newest := -1
	for pid in l.player_data:
		var dev := int(l.player_data[pid].device)
		if is_bot_device(dev) and pid > newest:
			newest = pid
	if newest < 0:
		return false
	var dev := int(l.player_data[newest].device)
	l.leave(newest)
	l._on_player_ready_changed(newest, false)
	bots.erase(dev)
	print("[port] bots: %s left" % ("BOT %d" % (dev - BOT_DEVICE_BASE + 1)))
	return true


## The device's own copies of the game's actions, as MultiplayerInput makes them for a pad that connects (its own
## function asks Godot for the pad's GUID first, which logs an error for a device that doesn't exist).
## Adds only what is missing, so it can be called again: the game erases device actions at times (the local lobby
## reloads the input map; a pad disconnecting erases every action whose name starts with its number, e.g. pad 4
## takes "40up" with it), and PortBots puts a bot's back (_keep_actions).
func _create_actions(dev: int) -> int:
	var made: Dictionary = MultiplayerInput.device_actions.get(dev, {})
	var added := 0
	for core in MultiplayerInput.core_actions:
		var name := "%d%s" % [dev, core]
		if InputMap.has_action(name):
			made[core] = name
			continue
		var events := InputMap.action_get_events(core).filter(
				func(e: InputEvent) -> bool: return e is InputEventJoypadButton or e is InputEventJoypadMotion)
		if events.is_empty():
			continue
		added += 1
		InputMap.add_action(name, InputMap.action_get_deadzone(core))
		for e in events:
			var copy: InputEvent = e.duplicate()
			copy.device = dev
			InputMap.action_add_event(name, copy)
		made[core] = name
	MultiplayerInput.device_actions[dev] = made
	return added


var _keep_cool := 0.0

func _keep_actions(delta: float) -> void:
	_keep_cool -= delta
	if _keep_cool > 0.0:
		return
	_keep_cool = 0.5
	for dev in bots:
		if not InputMap.has_action("%dpause" % dev) or not InputMap.has_action("%daction_1" % dev):
			var n := _create_actions(dev)
			if n > 0:
				print("[port] bots: %s's controls were erased by the game; put back (%d)" % [bots[dev].name, n])


func bot_count() -> int:
	return bots.size()


func _control_for(dev: int) -> Node:
	var l := lobby()
	if l == null:
		return null
	for pid in l.player_data:
		if int(l.player_data[pid].device) == dev:
			var controls: Array = l.local_lobby_player_controls
			return controls[pid] if pid < controls.size() else null
	return null


## A random hat from the lobby's own list, then ready.
func _dress_and_ready(dev: int) -> void:
	await get_tree().process_frame
	var c := _control_for(dev)
	if c == null:
		return
	var hats = c.get("hats")
	if hats is Array and hats.size() > 1:
		c.customization_assigner.assign_hat(hats[randi_range(1, hats.size() - 1)])
	c.set_player_ready(true)


func _process(delta: float) -> void:
	if bots.is_empty():
		_release_all()
		return
	_keep_actions(delta)
	var l := lobby()
	if l != null and l.is_inside_tree():
		_lobby_tick(l)
		return
	_game_tick(delta)


## Bots back in the lobby after a game: ready again (and dressed, the lobby resets hats on rejoin only if missing).
func _lobby_tick(l: Node) -> void:
	for dev in bots:
		var c := _control_for(dev)
		if c and c.get("active") and not c.get("is_ready"):
			c.set_player_ready(true)


# --- in the game -------------------------------------------------------------------------------------------------------
func _game_tick(delta: float) -> void:
	var game := get_tree().root.get_node_or_null(^"LocalGame")
	if game == null:
		_drop_brains()
		return
	_ready_on_briefing(game)
	var context := _minigame_name(game)
	if context != _brain_context:
		_drop_brains()
		_brain_context = context
	if context == "" or not BRAINS.has(context):
		return
	_views_cool -= delta
	if _views_cool <= 0.0 and not show_bot_screens:
		_views_cool = 0.3
		var holder := game.get_node_or_null(^"Minigame")
		var mg := holder.get_node_or_null(NodePath(context)) if holder else null
		_views.apply(context, mg, func(d: int) -> bool: return bots.has(d))
	if get_tree().paused or (has_node(^"/root/PauseMenu") and get_node(^"/root/PauseMenu").get("active")):
		if debug and Engine.get_process_frames() % 300 == 0:
			print("[port] bots: paused (tree %s, pause menu %s)" % [get_tree().paused,
					get_node(^"/root/PauseMenu").get("active") if has_node(^"/root/PauseMenu") else "-"])
		return
	for dev in bots:
		if not _brains.has(dev):
			var player := _find_player(game, dev)
			if player == null:
				continue
			var brain = load(BRAINS[context]).new()
			if not bots[dev].has("persona"):
				bots[dev]["persona"] = _make_persona()
			brain.setup(self, dev, bots[dev].level, player, game, bots[dev].persona)
			_brains[dev] = brain
			print("[port] bots: %s plays %s (%s)" % [bots[dev].name, context, bots[dev].level])
		var b = _brains[dev]
		if not is_instance_valid(b.player):
			# some minigames rebuild players between rounds (Duck Hunt swaps hunter and duck); keep the brain
			var again := _find_player(game, dev)
			if again == null:
				continue
			b.player = again
			b.player_changed()
		b.tick(delta)


func _minigame_name(game: Node) -> String:
	var minigame := game.get_node_or_null(^"Minigame")
	if minigame == null:
		return ""
	var intermission := game.get_node_or_null(^"intermission")
	if intermission is Node3D and (intermission as Node3D).is_visible_in_tree():
		return ""
	var port_input := get_node_or_null(^"/root/PortInput")
	for child in minigame.get_children():
		var n := String(child.name)
		if BRAINS.has(n) or (port_input and port_input.MINIGAMES.has(n)):
			return n
	return ""


## The bot's player node: the node of the minigame whose player_presence is this device's.
func _find_player(game: Node, dev: int) -> Node:
	var minigame := game.get_node_or_null(^"Minigame")
	if minigame == null:
		return null
	# the player's own node first (a workstation or a delivery area can carry the same presence)
	var fallback: Node = null
	for n in minigame.find_children("*", "", true, false):
		var pp = n.get("player_presence")
		if pp is PlayerPresence and pp.device_id == dev:
			var script: Script = n.get_script()
			var cls := String(script.get_global_name()) if script else ""
			if cls.ends_with("Player") or cls.ends_with("Vehicle"):
				return n
			if fallback == null:
				fallback = n
	return fallback


## The walkable grid for the current minigame, built the first time a brain asks (see nav_grid.gd).
func nav_for(brain) -> RefCounted:
	var mg: Node = brain.minigame()
	if mg == null or not brain.player is CollisionObject3D:
		return null
	var key := mg.get_instance_id()
	if _nav.has(key):
		return _nav[key]
	for k in _nav.keys():
		if not is_instance_id_valid(k):
			_nav.erase(k)
	var rids: Array[RID] = []
	for n in mg.find_children("*", "CharacterBody3D", true, false):
		if n.get("player_presence") != null:
			rids.append((n as CollisionObject3D).get_rid())
	var grid = NavGrid.new()
	var t0 := Time.get_ticks_msec()
	grid.build((brain.player as Node3D).get_world_3d(), brain.nav_points(), (brain.player as CollisionObject3D).collision_mask,
			rids, (brain.player as Node3D).global_position.y, brain.player as Node3D)
	_nav[key] = grid
	if debug:
		var marks: Array = brain.nav_points()
		grid.save_picture("user://navmap_%s.png" % _brain_context, marks)
	print("[port] bots: walk map for %s: %d walkable cells of %d, %d ms (body r %.2f h %.1f)" % [_brain_context,
			grid.walkable_count, grid.astar.region.size.x * grid.astar.region.size.y, Time.get_ticks_msec() - t0,
			grid.body_radius, grid.body_height])
	return grid


func _drop_brains() -> void:
	if _brains.is_empty():
		return
	for dev in _brains:
		if _brains[dev].has_method("summary"):
			print("[port] bots: %s %s: %s" % [bots.get(dev, {}).get("name", dev), _brain_context, _brains[dev].summary()])
	_brains.clear()
	_release_all()


## The briefing screen between minigames: "ready" is a toggle, so a bot presses it only while it shows not ready.
var _briefing: Node
var _briefing_cool := 0.0

func _ready_on_briefing(game: Node) -> void:
	_briefing_cool -= get_process_delta_time()
	if _briefing_cool > 0.0:
		return
	_briefing_cool = 0.4
	if not is_instance_valid(_briefing):
		_briefing = null
		for n in game.find_children("*", "", true, false):
			if n.has_method("set_ready_rpc") and n.get("players_ready") != null:
				_briefing = n
				break
	if _briefing == null:
		return
	var ready_map = _briefing.get("players_ready")
	if not ready_map is Dictionary or ready_map.is_empty():
		return
	for dev in bots:
		if ready_map.has(dev) and not ready_map[dev]:
			tap(dev, "local_intermission_ready")


# --- input: the bot's virtual controller --------------------------------------------------------------------------------
func press(dev: int, action: String, strength := 1.0) -> void:
	var a := StringName("%d%s" % [dev, action])
	if not InputMap.has_action(a):
		return
	var e := InputEventAction.new()
	e.action = a
	e.pressed = true
	e.strength = clampf(strength, 0.0, 1.0)
	Input.parse_input_event(e)
	_held["%d|%s" % [dev, action]] = true


func release(dev: int, action: String) -> void:
	var key := "%d|%s" % [dev, action]
	if not _held.has(key):
		return
	_held.erase(key)
	var e := InputEventAction.new()
	e.action = StringName("%d%s" % [dev, action])
	e.pressed = false
	Input.parse_input_event(e)


func is_held(dev: int, action: String) -> bool:
	return _held.has("%d|%s" % [dev, action])


## A short press: down now, up after `ms` (two frames at least, so "just pressed" is seen).
func tap(dev: int, action: String, ms := 70) -> void:
	press(dev, action)
	get_tree().create_timer(ms / 1000.0, true, false, true).timeout.connect(func() -> void: release(dev, action))


## The stick: x, y in -1..1 (y down), as the four direction actions with strengths.
func stick(dev: int, v: Vector2) -> void:
	for pair in [["left", -v.x], ["right", v.x], ["up", -v.y], ["down", v.y]]:
		if pair[1] > 0.05:
			press(dev, pair[0], pair[1])
		elif is_held(dev, pair[0]):
			release(dev, pair[0])


func _release_all() -> void:
	for key in _held.keys():
		var parts: PackedStringArray = key.split("|")
		release(int(parts[0]), parts[1])
