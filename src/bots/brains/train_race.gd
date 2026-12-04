## Bot brain: train race - original code, GPL-3.0-or-later.
## A train is coming; a few nooks along the wall open (green) and anyone not inside one when it passes is hit.
## There are fewer nooks every round, and shoving is how you get one. Between trains the bot hangs around in front of
## a nook, moves between them and, if it's bold, goes after someone nearby to shove them. When nooks turn green it
## runs for a free one near it (after its reaction), shoving anyone in the way; with none free it tries to shove
## someone out of one; inside, it shoves whoever tries to push in. It leaves before the nook shuts.
extends "res://port/bots/brain.gd"

var _home := Vector3.ZERO
var _nook: Node = null
var _open_seen := false
var _go_at := -1.0
var shoves := 0
var _home_offset := Vector3.ZERO
var _opened_at := -1.0
var _leaving := false
var _next_plan := 0.0
var _victim: Node3D = null
var _wait_spot := Vector3.ZERO


func started() -> void:
	_home = my_pos()
	_wait_spot = _home


## Whether the train has gone past this bot (every visible car beyond it along the track), or there is none.
func _train_passed() -> bool:
	var m := minigame()
	var gh = m.get("game_handler") if m else null
	var th = gh.get("train_handler") if gh else null
	if th == null:
		return false
	var a = th.get("train_start_position")
	var b = th.get("train_end_position")
	if not (a is Node3D and b is Node3D):
		return false
	var dir: Vector3 = ((b as Node3D).global_position - (a as Node3D).global_position).normalized()
	var mine := my_pos().dot(dir)
	var seen := false
	for car in th.get("cars"):
		if car is Node3D and (car as Node3D).visible:
			seen = true
			if (car as Node3D).global_position.dot(dir) < mine + 12.0:
				return false
	return seen or not th.get("train_active")


func _nooks() -> Array:
	var m := minigame()
	var gh = m.get("game_handler") if m else null
	var nh = gh.get("nook_handler") if gh else null
	var arr = nh.get("nooks") if nh else null
	return arr if arr is Array else []


func _spot(n: Node) -> Vector3:
	var a = n.get("player_detector_area")
	return area_center(a) if a is Node3D else (n as Node3D).global_position


func _is_open(n: Node) -> bool:
	return is_instance_valid(n) and int(n.get("state")) == 0


func _free_for_me(n: Node) -> bool:
	if not _is_open(n):
		return false
	var who = n.get("player_in_nook")
	return who == null or who == player


func think(_delta: float) -> void:
	if not pget("active", false) or pget("shoved", false) or pget("shoving", false):
		steer(Vector2.ZERO)
		return
	var nooks := _nooks()
	var any_open := nooks.any(_is_open)
	if any_open and not _open_seen:
		_open_seen = true
		_go_at = now + reaction()
		_nook = null
		_opened_at = now
		_leaving = false
	elif not any_open and _open_seen:
		_open_seen = false
		_nook = null
		_home_offset = Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.0, 1.0))
	dbg("nooks %d open %d, mine %s" % [nooks.size(), nooks.filter(_is_open).size(),
			("%.1f m" % my_pos().distance_to(_spot(_nook))) if _nook else "-"], "n", 1.0)
	# out before the nook shuts: once the train has gone by (after a moment to see it), or when it's late
	if _open_seen and not _leaving and _opened_at >= 0.0 and now - _opened_at > 3.0:
		var late := now - _opened_at > lerpf(7.2, 7.6, nerve())
		if (_train_passed() and now - _opened_at > 2.0 + reaction()) or late:
			_leaving = true
			dbg("leaving the nook (%s)" % ("late" if late else "train passed"))
	if _open_seen and _leaving:
		go_to(_home + _home_offset, 1.0)
		return
	if _open_seen and now >= _go_at:
		if _nook == null or not _free_for_me(_nook):
			_nook = null
			var best := INF
			for n in nooks:
				if not _free_for_me(n):
					continue
				# nearest free nook, but other runners closer to it make it less tempting
				var d := my_pos().distance_to(_spot(n))
				for o in others():
					if o.get("active") and o.global_position.distance_to(_spot(n)) < d * 0.7:
						d += 4.0 * (1.0 - nerve())
				if d < best:
					best = d
					_nook = n
		if _nook == null and nerve() > 0.25:
			# all taken: try to shove someone out of the nearest one
			var taken := nooks.filter(func(n) -> bool: return _is_open(n) and n.get("player_in_nook") != null 					and n.get("player_in_nook") != player)
			_nook = nearest(taken)
		if _nook != null:
			var who = _nook.get("player_in_nook")
			if who != null and who != player and is_instance_valid(who):
				go_to((who as Node3D).global_position, 0.0)        # at them, to shove
				if maybe_shove(0.6):
					shoves += 1
					dbg("shoving someone out of a nook")
				return
			var left := go_to(_spot(_nook), 0.8)
			if left < 0.4:
				steer(Vector2.ZERO)
		if maybe_shove(0.35):
			shoves += 1
		return
	# between trains: nobody stands still. Hang around in front of a nook (to be close when they open), move to another
	# now and then, and bold bots go after someone nearby to shove them.
	if now >= _next_plan:
		_next_plan = now + rng.randf_range(1.2, 3.5) * (1.3 - nerve() * 0.5)
		_victim = null
		var near_ones := others().filter(func(o) -> bool:
			return o.get("active") == true and my_pos().distance_to(o.global_position) < 7.0)
		if not near_ones.is_empty() and rng.randf() < nerve() * 0.7:
			_victim = near_ones[rng.randi() % near_ones.size()]
		elif not nooks.is_empty():
			var n: Node3D = nooks[rng.randi() % nooks.size()]
			var out := (_home - _spot(n))
			out.y = 0.0
			_wait_spot = _spot(n) + out.normalized() * rng.randf_range(1.8, 3.2) + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
	if _victim != null and is_instance_valid(_victim) and _victim.get("active") == true:
		go_to(_victim.global_position, 0.0)
		if maybe_shove(0.5):
			shoves += 1
			_next_plan = now + rng.randf_range(0.3, 1.0)        # done with them for now
	else:
		if my_pos().distance_to(_wait_spot) > 0.8:
			go_to(_wait_spot, 1.5)
		else:
			steer(Vector2.ZERO)
		if maybe_shove(0.1):
			shoves += 1


func summary() -> String:
	return "%d shoves%s" % [shoves, "" if pget("active", false) else ", hit"]
