## Bot brain: burn & recycle - original code, GPL-3.0-or-later.
## An item arrives in front of the player at a time; action_1 burns it, action_2 recycles it. Burnable items burn,
## the rest recycle; a wrong lever costs a short penalty. The bot looks at the item in front (what a person sees),
## takes a moment to decide, pulls a lever, and now and then picks the wrong one.
extends "res://port/bots/brain.gd"

var _item: Object = null
var _due := -1.0
var _t := 0.0
var right := 0
var wrong := 0
var best_score := 0                    # the game clears its score when the round ends


func think(delta: float) -> void:
	_t += delta
	best_score = maxi(best_score, int(pget("valid_burns", 0)) + int(pget("valid_recycles", 0)))
	if not pget("active", false) or pget("is_dead", false) or pget("penalty_timer", 0.0) > 0.0:
		_item = null
		return
	var items = pget("items", {})
	var idx: int = pget("active_item_index", 3)
	var item: Object = items.get(idx) if items is Dictionary else null
	if item == null or not is_instance_valid(item):
		_item = null
		return
	if item != _item:
		_item = item
		_due = _t + reaction() * 0.5 + press_gap() * 0.6
	if _t < _due:
		return
	_due = 1e9                            # once per item
	var burn: bool = item.get("burnable") == true
	if mistake():
		burn = not burn
		wrong += 1
	else:
		right += 1
	tap("action_1" if burn else "action_2")


func summary() -> String:
	return "%d right, %d wrong (score %d)" % [right, wrong, best_score]
