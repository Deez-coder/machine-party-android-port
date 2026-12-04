## Bot brain: disco dodge - original code, GPL-3.0-or-later.
## The screens flash a symbol; three quick shuffles, then the real one, and a few seconds later every tile without that
## symbol drops. The bot watches the screen like a person: each time the symbol changes it picks a tile with that
## symbol near it (after its reaction) and walks there; it waits near the middle of the tile, wanders a little while
## nothing is showing, and shoves anyone in reach now and then.
extends "res://port/bots/brain.gd"

var _symbol := -1
var _target: Node3D = null
var _retarget_at := -1.0
var _idle_spot := Vector3.ZERO
var _offset := Vector3.ZERO
var moves := 0
var shoves := 0


func started() -> void:
	_idle_spot = my_pos()


func _shown_symbol(m: Node) -> int:
	var shown = m.get("display1_symbols")
	if not shown is Array:
		return -1
	for i in shown.size():
		if shown[i] is Node3D and (shown[i] as Node3D).visible:
			return i
	return -1


func _ok_tile(t: Node) -> bool:
	return is_instance_valid(t) and not t.get("is_tile_removed_from_play") and not t.get("armed") \
			and t.get("symbol_index") == _symbol


func think(_delta: float) -> void:
	if not pget("active", false) or pget("shoved", false) or pget("shoving", false):
		steer(Vector2.ZERO)
		return
	var m := minigame()
	if m == null:
		return
	var sym := _shown_symbol(m)
	if sym != _symbol:
		_symbol = sym
		_retarget_at = now + reaction()          # noticing the new symbol
		_target = null
	if _retarget_at >= 0.0 and now >= _retarget_at:
		_retarget_at = -1.0
		var tiles = m.get("tile_nodes")
		if tiles is Array and _symbol >= 0:
			# not always the very nearest: a person grabs one of the close ones
			var choices: Array = tiles.filter(_ok_tile)
			choices.sort_custom(func(a, b) -> bool:
				return my_pos().distance_to(a.global_position) < my_pos().distance_to(b.global_position))
			if not choices.is_empty():
				var pick := 0
				if choices.size() > 1 and (mistake() or rng.randf() < 0.25):
					pick = 1
				_target = choices[pick]
				dbg("symbol %d: tile at %s (%.1f m), %d candidates" % [_symbol, _target.global_position,
						my_pos().distance_to(_target.global_position), choices.size()])
				_offset = Vector3(rng.randf_range(-0.8, 0.8), 0.0, rng.randf_range(-0.8, 0.8))
				moves += 1
	if _target != null and is_instance_valid(_target) and _target.get("symbol_index") == _symbol \
			and not _target.get("is_tile_removed_from_play"):
		var left := go_to(_target.global_position + _offset, 1.2)
		if left < 0.5:
			steer(Vector2.ZERO)
	else:
		# nothing to go to yet: drift back toward the middle of the floor, unhurried
		var d := _idle_spot - my_pos()
		d.y = 0.0
		if d.length() > 3.0:
			go_dir(d.normalized() * 0.5)
		else:
			steer(Vector2.ZERO)
	if maybe_shove():
		shoves += 1
		dbg("shove")


func summary() -> String:
	return "%d moves, %d shoves%s" % [moves, shoves, "" if pget("active", false) else ", fell"]
