## Bot brain: the stairs (escalator_pit) - original code, GPL-3.0-or-later.
## The player shows one arrow at a time (expected_input_direction); each right press speeds the climb up, a wrong one
## slows it down a lot. The bot reads the arrow after a reading time, then presses that direction (sometimes another).
extends "res://port/bots/brain.gd"

const DIRS := {1: "left", 2: "down", 3: "right", 4: "up"}   # the player's InputDirection values

var _seen := -1
var _due := -1.0
var _t := 0.0
var right := 0
var wrong := 0


func think(delta: float) -> void:
	_t += delta
	if not pget("active", false):
		_seen = -1
		return
	var want: int = pget("expected_input_direction", 0)
	if want != _seen:
		_seen = want
		# reading a new arrow takes part of a reaction; a run of arrows gets a steady rhythm
		_due = _t + reaction() * 0.55 + press_gap() * 0.5
	if _due < 0.0 or _t < _due or not DIRS.has(want):
		return
	_due = -1.0
	var dir := want
	if mistake():
		var others := DIRS.keys().filter(func(d: int) -> bool: return d != want)
		dir = others[rng.randi() % others.size()]
		wrong += 1
		_seen = -1                       # the arrow stays; read it again
	else:
		right += 1
	tap(DIRS[dir])


func summary() -> String:
	return "%d right, %d wrong presses" % [right, wrong]
