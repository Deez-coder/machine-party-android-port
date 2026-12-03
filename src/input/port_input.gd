## PortInput - original code, GPL-3.0-or-later.
##
## The Godot side of the touch controls (docs/INPUT.md). The touch view itself is Java (from the user's touch controls
## kit) and presses buttons on virtual Godot joypads, so the game's own per-controller input handles touch players
## like real controllers. This autoload:
##   1. tells the touch view which controls the current screen uses (per minigame, from the game's own input use;
##      menus and the lobby have their own sets), so each player sees only the buttons that matter;
##   2. forwards controller vibration that the game starts on a touch player's virtual pad to the phone's vibrator;
##   3. turns Android's Back into Start (pause) on touch player 1 instead of quitting;
##   4. keeps GameManager.game_focused true while the app is in front on Android (the game ignores all input while
##      it is false and only sets it from window focus events).
## Nothing here changes gameplay: it only routes input that the game already reads.
extends Node

const TOUCH_PADS := [14, 15]          # Godot joypad ids of touch players 1 and 2 (TouchPad.java)
const JAVA_CLASS := "port.touch.TouchPad"

# Control bits shared with TouchPad.java.
const MOVE := 1
const SOUTH := 2
const EAST := 4
const WEST := 8
const NORTH := 16
const LT := 32
const RT := 64
const LB := 128
const RB := 256
const START := 512
const BACK := 1024

const MENU := MOVE | SOUTH | EAST | START
const LOBBY := MENU | WEST | LT | RT | LB | RB | BACK
# Minigame scene root names -> controls they read (from each minigame's scripts; docs/INPUT.md).
const MINIGAMES := {
	"burn_recycle": MOVE | SOUTH | EAST,
	"chisel_gauntlet": MOVE | SOUTH,
	"disco_dodge": MOVE | SOUTH,
	"duck_hunt": MOVE | SOUTH | EAST | LT | RT | LB | RB,
	"dvd_roomba": MOVE | SOUTH,
	"escalator_pit": MOVE,
	"exploding_collar_race": MOVE | SOUTH,
	"forklift_certified": MOVE | SOUTH | LT | RT,
	"green_pea": SOUTH | EAST,
	"junk_platform": MOVE | SOUTH,
	"knife_at_the_office": MOVE | SOUTH | EAST,
	"manufacture_gun": MOVE | SOUTH | EAST | NORTH,
	"scavenger_chairs": MOVE | SOUTH | EAST,
	"shape_cutter": SOUTH | EAST,
	"smoke_break": SOUTH,
	"spine_breaker": MOVE | SOUTH,
	"train_race": MOVE | SOUTH,
}

var is_android := OS.get_name() == "Android"
var controls := -1                    # last set sent to the touch view
var context := ""
var _java: Object = null
var _vibrating := [false, false]
var _t := 0.0
var _back_release := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # also while the game is paused (pause menu needs its buttons)
	if is_android and Engine.has_singleton("JavaClassWrapper"):
		_java = Engine.get_singleton("JavaClassWrapper").wrap(JAVA_CLASS)  # null until the touch view is in the app
	print("[port] input: touch view %s" % ("connected" if _java else "not present (desktop or no touch view)"))
	if is_android:
		get_tree().root.focus_entered.connect(_set_focus.bind(true))
		_set_focus.call_deferred(true)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			if is_android:
				_set_focus(true)
		NOTIFICATION_APPLICATION_PAUSED:
			if is_android:
				_set_focus(false)
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_press_start()


func _set_focus(on: bool) -> void:
	var gm := get_node_or_null(^"/root/GameManager")
	if gm and "game_focused" in gm:
		gm.game_focused = on


## 3: Back -> Start (button 6) on touch player 1 for one frame.
func _press_start() -> void:
	var e := InputEventJoypadButton.new()
	e.device = TOUCH_PADS[0]
	e.button_index = JOY_BUTTON_START
	e.pressed = true
	Input.parse_input_event(e)
	_back_release = true


func _process(delta: float) -> void:
	if _back_release:
		_back_release = false
		var e := InputEventJoypadButton.new()
		e.device = TOUCH_PADS[0]
		e.button_index = JOY_BUTTON_START
		e.pressed = false
		Input.parse_input_event(e)
	_forward_vibration()
	_t += delta
	if _t < 0.25:
		return
	_t = 0.0
	var c := _current_controls()
	if c != controls:
		controls = c
		print("[port] input: %s -> controls %s" % [context, _names(c)])
		if _java:
			_java.setControls(c)


## 1: what the current screen uses.
func _current_controls() -> int:
	var root := get_tree().root
	# Local play runs under LocalGame, online play under Game (same children). Online used to fall back to the menu
	# controls, so minigames needing more (duck_hunt's shoulder buttons) were missing them (tester report).
	var game := root.get_node_or_null(^"LocalGame")
	if game == null:
		game = root.get_node_or_null(^"Game")
	var minigame := game.get_node_or_null(^"Minigame") if game else null
	if minigame:
		var intermission := game.get_node_or_null(^"intermission")
		var between := intermission is Node3D and (intermission as Node3D).is_visible_in_tree()
		for child in minigame.get_children():
			if not between and MINIGAMES.has(String(child.name)):
				context = String(child.name)
				return MINIGAMES[context] | START
		context = "intermission"
		return MENU
	var scene := get_tree().current_scene
	context = String(scene.scene_file_path.get_file()) if scene else "?"
	return LOBBY if context.contains("lobby") else MENU


## 2: the game's vibration on a touch pad -> the phone's vibrator.
func _forward_vibration() -> void:
	for i in TOUCH_PADS.size():
		var strength := Input.get_joy_vibration_strength(TOUCH_PADS[i])
		var on := strength.length() > 0.01
		if on == _vibrating[i]:
			continue
		_vibrating[i] = on
		var ms := int(Input.get_joy_vibration_duration(TOUCH_PADS[i]) * 1000.0)
		if _java:
			_java.vibrate(i, maxf(strength.x, strength.y) if on else 0.0, ms if ms > 0 else 200)


static func _names(c: int) -> String:
	var out: PackedStringArray = []
	for pair in [[MOVE, "move"], [SOUTH, "south"], [EAST, "east"], [WEST, "west"], [NORTH, "north"], [LT, "LT"],
			[RT, "RT"], [LB, "LB"], [RB, "RB"], [START, "start"], [BACK, "back"]]:
		if c & pair[0]:
			out.append(pair[1])
	return ",".join(out)
