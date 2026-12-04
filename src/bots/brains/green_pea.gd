## Bot brain: green pea - original code, GPL-3.0-or-later.
## action_1 stabs the plate (one pea onto the fork), action_2 eats what is on the fork. The coach reads his newspaper;
## when he lowers it he watches, and anyone who acts then gets shot (there is a short grace after he starts lowering it).
## The bot watches the newspaper itself (the coach's "reading blend", what a person sees): once it starts to lower,
## the bot stops after its reaction time, and starts again a moment after the paper is back up. A fake-out lowers it
## part way, so careful bots stop for those too.
extends "res://port/bots/brain.gd"

const FORK_FULL := {"easy": 4, "normal": 7, "hard": 11}   # peas on the fork before eating them

var _coach: Node
var _tree: AnimationTree
var _lowering_since := -1.0
var _up_since := 0.0
var _t := 0.0
var _fork_goal := 6
var stabs := 0
var bites := 0
var eaten := 0                         # read while playing; the summary comes after the round


func started() -> void:
	var handler = _find_coach_handler()
	if handler:
		_coach = handler.get("coach")
		if _coach:
			_tree = _coach.get("anim_tree_coach")
	_fork_goal = _goal()


## Bolder bots load the fork more before eating.
func _goal() -> int:
	return clampi(FORK_FULL[level] + int(round((nerve() - 0.5) * 6.0)) + rng.randi_range(-1, 2), 2, 15)


func _find_coach_handler() -> Node:
	var minigame := game.get_node_or_null(^"Minigame")
	if minigame == null:
		return null
	for n in minigame.find_children("*", "", true, false):
		if n.has_method("_on_player_acted") and n.get("coach") != null:
			return n
	return null


func _paper_down() -> float:
	if _tree == null:
		return 0.0
	var v = _tree.get("parameters/reading blend/blend_amount")
	return float(v) if v != null else 0.0


func think(delta: float) -> void:
	_t += delta
	eaten = maxi(eaten, int(pget("num_of_peas_eaten", 0)))
	if not pget("active", false) or pget("is_dead", false) or pget("is_finished", false):
		return
	var down := _paper_down()
	if down > 0.04:
		if _lowering_since < 0.0:
			_lowering_since = _t
		_up_since = -1.0
		# acting is still safe until this bot has noticed (reaction) - after that it freezes
		if _t - _lowering_since >= reaction_cached():
			return
	else:
		if _lowering_since >= 0.0:
			_lowering_since = -1.0
			_up_since = _t
			_react_once = -1.0
		if _up_since >= 0.0 and _t - _up_since < 0.35:
			return                       # wait until the paper is really back up
	if pget("is_player_being_executed", false) or pget("is_currently_eating", false):
		return
	var on_fork: int = pget("num_of_peas_on_fork", 0)
	var left: int = pget("num_peas_on_plate", 1)
	if on_fork >= _fork_goal or (left <= 0 and on_fork > 0):
		tap("action_2")
		bites += 1
		_fork_goal = _goal()
		wait(0.95)                       # the eating animation
	elif left > 0:
		tap("action_1")
		stabs += 1
		wait(press_gap())


## One reaction time per time the paper comes down.
var _react_once := -1.0
func reaction_cached() -> float:
	if _react_once < 0.0:
		_react_once = reaction()
		# a careless bot sometimes doesn't notice at all for a while
		if mistake():
			_react_once += 0.5
	return _react_once


func summary() -> String:
	return "%d stabs, %d bites, %d eaten%s" % [stabs, bites, eaten,
			", shot" if pget("is_dead", false) else ""]
