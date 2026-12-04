## Bot brain: forklift certified - original code, GPL-3.0-or-later.
## Everyone drives a forklift (triggers: gas and reverse, stick: steer, action_1: raise or lower the fork). Crates lie
## around; whoever has none in their own delivery area when a round ends is out. The bot drives to a crate fork
## first, lifts it, drives it to its own area and lowers it there; bold bots also take crates out of other players'
## areas. It steers like a driver, turning the wheel a bit at a time, backs up when it's stuck, and misses a lift now
## and then.
extends "res://port/bots/brain.gd"

var _crate: Node3D = null
var _next_look := 0.0
var _reverse_until := -1.0
var _drive_stuck := 0.0
var _last := Vector3.ZERO
var delivered := 0
var _gas := ""


func _crates() -> Array:
	var m := minigame()
	var cm = m.get("crate_manager") if m else null
	var inst = cm.get("instances") if cm else null
	if not inst is Dictionary:
		return []
	return inst.values().filter(func(c) -> bool:
		return is_instance_valid(c) and c.get("active") != false and (c as Node3D).global_position.y > -10.0)


func _my_area() -> Node3D:
	var a = pget("delivery_area")
	return a if a is Node3D else null


func _in_my_area(c: Node) -> bool:
	var a := _my_area()
	var inside = a.get("crates_in_area") if a else null
	return inside is Array and inside.has(c)


## The fork end of the forklift, and which pedal drives toward it.
func _fork_point() -> Vector3:
	var f = pget("fork_item_position")
	return (f as Node3D).global_position if f is Node3D else my_pos()


func _drive_to(target: Vector3, arrive := 1.2) -> float:
	var me := my_pos()
	var body := player as Node3D
	var fwd := -body.global_basis.z                 # left trigger (pedal > 0) moves this way
	fwd.y = 0.0
	var fork_dir := _fork_point() - me
	fork_dir.y = 0.0
	var lead := fwd if fork_dir.dot(fwd) >= 0.0 else -fwd     # the fork leads when driving this way
	var gas_forward := fork_dir.dot(fwd) >= 0.0
	var to := target - _fork_point()
	to.y = 0.0
	var dist := to.length()
	# stuck against something: back off with the wheel turned for a moment
	if me.distance_to(_last) < 0.01 and _gas != "":
		_drive_stuck += _dt
	else:
		_drive_stuck = maxf(_drive_stuck - _dt, 0.0)
	_last = me
	if _drive_stuck > 1.0:
		_drive_stuck = 0.0
		_reverse_until = now + rng.randf_range(0.8, 1.4)
	var ang := lead.signed_angle_to(to.normalized(), Vector3.UP) if dist > 0.01 else 0.0
	var go_forward := gas_forward
	if now < _reverse_until:
		go_forward = not go_forward
		ang = -ang
	_pedal("left_trigger" if go_forward else "right_trigger", dist > arrive * 0.5)
	# steering: the wheel turns the body only while moving; the sign flips with the pedal
	var pedal := float(pget("pedal", 0.0))
	var want := clampf(ang * 1.4, -1.0, 1.0)
	var sx := 0.0
	if absf(ang) > 0.06:
		sx = signf(want) * (1.0 if pedal >= 0.0 else -1.0)
	stick(Vector2(sx * clampf(absf(want) + 0.3, 0.0, 1.0), 0.0))
	return dist


func _pedal(which: String, on: bool) -> void:
	if _gas != "" and (_gas != which or not on):
		release(_gas)
		_gas = ""
	if on and _gas == "":
		press(which)
		_gas = which


func think(_delta: float) -> void:
	if not pget("active", false) or not pget("can_control", false):
		_pedal("", false)
		stick(Vector2.ZERO)
		return
	var carrying = pget("forked_crate")
	dbg("crates %d carrying %s fork_down %s target %s" % [_crates().size(), carrying != null, pget("is_fork_down", true),
			("%.1f m" % _fork_point().distance_to(_crate.global_position)) if _crate and is_instance_valid(_crate) else "-"], "f", 1.5)
	if carrying != null and is_instance_valid(carrying):
		var area := _my_area()
		if area == null:
			return
		var left := _drive_to(area_center(area), 1.5)
		dbg("to area %.1f m, pedal %.2f steering %.2f, me %s area %s" % [left, float(pget("pedal", 0.0)),
				float(pget("steering", 0.0)), my_pos(), area_center(area)], "fa", 1.0)
		if left < 1.6 and not pget("is_fork_down", true):
			_pedal("", false)
			tap("action_1")                       # lower: the crate is placed
			delivered += 1
			wait(0.7 + reaction() * 0.5)
		return
	if not pget("is_fork_down", true):
		tap("action_1")                           # fork up and empty: lower it first
		wait(0.6)
		return
	if now >= _next_look or _crate == null or not is_instance_valid(_crate) or _in_my_area(_crate) \
			or _crate.global_position.y < -10.0:
		_next_look = now + reaction() * 3.0
		var steal := nerve() > 0.55
		_crate = nearest(_crates(), func(c) -> bool:
			return not _in_my_area(c) and (steal or not c.get("in_delivery_area")))
		if _crate == null:
			_crate = nearest(_crates(), func(c) -> bool: return not _in_my_area(c))
	if _crate == null:
		_pedal("", false)
		stick(Vector2.ZERO)
		return
	_drive_to(_crate.global_position, 1.0)
	var in_reach = pget("in_fork_range", [])
	if in_reach is Array and not in_reach.is_empty():
		if mistake():
			wait(reaction())                      # fumbled: overshoots, tries again
			return
		_pedal("", false)
		tap("action_1")                           # raise: picks the crate up
		wait(0.6 + reaction() * 0.4)


func summary() -> String:
	return "%d crates delivered" % delivered
