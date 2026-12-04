## Bot brain: smoke break - original code, GPL-3.0-or-later.
## Hold action_1 to drag on the cigarette (drag_progress rises, faster the longer the drag), let go to breathe out
## (it falls back to 0). Over 1.0 the player chokes and loses seconds; pressing again before breathing out completely
## also chokes. The bot drags up to a target that is greedier the better it is, lets go after its reaction time once
## it sees the target, and waits until the smoke is out before the next drag.
extends "res://port/bots/brain.gd"

const TARGET := {"easy": 0.62, "normal": 0.78, "hard": 0.88}

var _target := 0.8
var _release_at := -1.0
var _t := 0.0
var drags := 0
var chokes := 0
var _was_choking := false


func started() -> void:
	_pick_target()


func _pick_target() -> void:
	_target = TARGET[level] + (nerve() - 0.5) * 0.12 + rng.randf_range(-0.06, 0.04)


func think(delta: float) -> void:
	_t += delta
	var choking: bool = pget("choke_timer", 0.0) > 0.0
	if choking and not _was_choking:
		chokes += 1
	_was_choking = choking
	var can_act: bool = pget("active", false) and pget("handle_input", false) and not pget("finished", false)
	if not can_act or choking:
		if held("action_1"):
			release("action_1")
		_release_at = -1.0
		return
	var drag: float = pget("drag_progress", 0.0)
	if held("action_1"):
		if _release_at < 0.0 and drag >= _target - _lead():
			_release_at = _t + reaction() * 0.5     # seeing the bar near the mark, letting go takes a moment
		if _release_at >= 0.0 and _t >= _release_at:
			release("action_1")
			_release_at = -1.0
			_pick_target()
			wait(0.15)
		return
	# breathing out: only drag again once it's all out (pressing earlier chokes)
	if pget("exhaling", false) or drag > 0.0:
		return
	if pget("cigarette_left", 1.0) <= 0.0:
		return
	press("action_1")
	drags += 1
	wait(0.1)


## How far ahead of the mark the bot starts letting go: the drag keeps rising during the reaction time, and better
## bots know it.
func _lead() -> float:
	return {"easy": 0.0, "normal": 0.06, "hard": 0.12}[level]


func summary() -> String:
	return "%d drags, %d chokes" % [drags, chokes]
