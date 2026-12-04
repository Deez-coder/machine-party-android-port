## Bot brain: chisel gauntlet - original code, GPL-3.0-or-later.
## Every round the screen shows a shape made of the cube's 19 pieces; each player chisels their cube to match it
## (d-pad moves the highlight between pieces, action_1 chisels the highlighted one) and moves to SUBMIT before time
## runs out; wrong shapes get shot. The bot reads the shape from the screen, works out which pieces must go, moves the
## highlight there with the d-pad the way the game moves it, chisels, and submits. It looks at the shape again now
## and then (a pause), sometimes knocks off a wrong piece, and then usually notices and starts over with RESET.
extends "res://port/bots/brain.gd"

const DIRS := {"up": Vector2.UP, "down": Vector2.DOWN, "left": Vector2.LEFT, "right": Vector2.RIGHT}
const SUBMIT := -1
const RESET := -2

var _handler: Node
var _matrix: Dictionary
var _due := -1.0
var _broken := false            # knocked off a piece that should have stayed
var chiseled := 0
var resets := 0
var submits := 0


func started() -> void:
	player_changed()


func player_changed() -> void:
	_handler = pget("interaction_handler")
	if _handler:
		var consts: Dictionary = _handler.get_script().get_script_constant_map()
		_matrix = consts.get("segment_matrix", {})


func _seg_active(segs: Dictionary, i: int) -> bool:
	return segs.has(i) and segs[i].get("active") == true


## Where the highlight lands after pressing `dir` on piece `index` (the game's own rule: skip chiselled pieces).
func _move(segs: Dictionary, index: int, dir: Vector2) -> int:
	var idx := index
	for _i in 32:
		if not _matrix.has(idx) or not _matrix[idx].has(dir):
			return index
		var nxt = _matrix[idx][dir]
		var temp := -99
		if nxt is Array:
			for c in nxt:
				if _seg_active(segs, c):
					temp = c
					break
			if temp == -99:
				temp = nxt[0]
		else:
			temp = int(nxt)
		if _seg_active(segs, temp):
			return temp
		idx = temp
	return index


## The first press on the shortest way from `from` to any of `goals`, or "" when there is none.
func _first_step(segs: Dictionary, from: int, goals: Array) -> String:
	if goals.has(from):
		return "*"
	var seen := {from: ""}
	var queue := [from]
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		for name in DIRS:
			var nxt := _move(segs, cur, DIRS[name])
			if seen.has(nxt):
				continue
			seen[nxt] = seen[cur] if seen[cur] != "" else name
			if goals.has(nxt):
				return seen[nxt]
			queue.append(nxt)
	return ""


func think(_delta: float) -> void:
	if _handler == null or not is_instance_valid(_handler):
		player_changed()
		return
	if not pget("alive", true) or not _handler.get("active"):
		_due = -1.0
		_broken = false
		return
	var hl = _handler.get("highlighted_segment")
	var segs = _handler.get("segments_by_id")
	var m := minigame()
	var keep = m.get("round_instructions") if m else null
	if hl == null or not segs is Dictionary or not keep is Array or keep.is_empty():
		return
	if _due < 0.0:
		_due = now + reaction() * 2.0                   # study the shape first
	if now < _due:
		return
	var goals := []
	var press_target := ""
	if _broken:
		goals = [RESET]
		press_target = "reset"
	else:
		for i in segs:
			if i >= 0 and _seg_active(segs, i) and not keep.has(i):
				goals.append(i)
		if goals.is_empty():
			goals = [SUBMIT]
			press_target = "submit"
	var step := _first_step(segs, int(hl.index), goals)
	if step == "":
		return
	if step == "*":
		tap("action_1")
		if press_target == "reset":
			_broken = false
			resets += 1
			_due = now + 0.5 + reaction()
		elif press_target == "submit":
			submits += 1
			_due = now + 1.0
		else:
			chiseled += 1
			_due = now + press_gap() * 1.4
			if rng.randf() < 0.12:
				_due += rng.randf_range(0.4, 1.0)       # a look back at the screen
		return
	# a slip of the thumb: chisel the wrong piece on the way
	if int(hl.index) >= 0 and _seg_active(segs, int(hl.index)) and keep.has(int(hl.index)) and mistake() \
			and rng.randf() < 0.35:
		tap("action_1")
		# whether it's noticed and fixed depends on the bot
		if rng.randf() < {"easy": 0.45, "normal": 0.75, "hard": 0.95}[level]:
			_broken = true
		_due = now + reaction()
		return
	tap(step)
	_due = now + press_gap() * 1.15


func summary() -> String:
	return "%d chiselled, %d resets, %d submits%s" % [chiseled, resets, submits,
			"" if pget("alive", true) else ", shot"]
