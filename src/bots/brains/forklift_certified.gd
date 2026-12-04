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
## Whether a point is within the area's box (on the ground plan).
func _inside(area: Node, p: Vector3) -> bool:
	for c in area.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
			var cs := c as CollisionShape3D
			var l := cs.global_transform.affine_inverse() * p
			var half: Vector3 = (cs.shape as BoxShape3D).size * 0.5
			if absf(l.x) < half.x * 0.85 and absf(l.z) < half.z * 0.85:
				return true
	return false


func _fork_point() -> Vector3:
	var f = pget("fork_item_position")
	return (f as Node3D).global_position if f is Node3D else my_pos()


func _drive_to(target: Vector3, arrive := 1.2, from: Node3D = null) -> float:
	var me := my_pos()
	var body := player as Node3D
	var fwd := -body.global_basis.z                 # left trigger (pedal > 0) moves this way
	fwd.y = 0.0
	var fork_dir := _fork_point() - me
	fork_dir.y = 0.0
	var lead := fwd if fork_dir.dot(fwd) >= 0.0 else -fwd     # the fork leads when driving this way
	var gas_forward := fork_dir.dot(fwd) >= 0.0
	var to := target - (from.global_position if from else _fork_point())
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
	# what the game should end up with: movement_input.z = pedal direction (+ drives toward -basis.z), x = wheel
	var pedal_cmd := (1.0 if go_forward else -1.0) if dist > arrive * 0.5 else 0.0
	var pedal := float(pget("pedal", 0.0))
	var want := clampf(ang * 1.4, -1.0, 1.0)
	var steer_cmd := 0.0
	if absf(ang) > 0.06:
		# the wheel turns the body only while moving, and its effect flips with the pedal
		steer_cmd = signf(want) * (1.0 if pedal >= 0.0 else -1.0) * clampf(absf(want) + 0.3, 0.0, 1.0)
	# the game turns the stick and triggers by scene_rotation before using them: send them turned back
	var u := Vector3(steer_cmd, 0.0, pedal_cmd).rotated(Vector3.UP, -deg_to_rad(float(pget("scene_rotation", 0.0))))
	stick(Vector2(u.x, 0.0))
	if u.z > 0.05:
		_pedal("left_trigger", true, absf(u.z))
	elif u.z < -0.05:
		_pedal("right_trigger", true, absf(u.z))
	else:
		_pedal("", false)
	return dist


func _pedal(which: String, on: bool, strength := 1.0) -> void:
	if _gas != "" and (_gas != which or not on):
		release(_gas)
		_gas = ""
	if on:
		bots.press(device, which, strength)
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
		# the crate rides on the fork as a picture (the real one waits hidden): steer the fork into the area
		var left := _drive_to(area_center(area), 1.5)
		var inside := _inside(area, _fork_point())
		dbg("to area %.1f m, inside %s, pedal %.2f steering %.2f, fork %s local %s" % [left, inside,
				float(pget("pedal", 0.0)), float(pget("steering", 0.0)), _fork_point(),
				(player as Node3D).global_transform.affine_inverse() * _fork_point()], "fa", 1.0)
		if (left < 1.6 or inside) and not pget("is_fork_down", true):
			_pedal("", false)
			tap("action_1")                       # lower: the crate is placed
			delivered += 1
			_reverse_until = now + 1.0 + 0.7       # then backs away from it before looking for the next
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
	# only a crate that isn't already in my own area (not the one just put down there)
	var in_reach = pget("in_fork_range", [])
	var worth := in_reach is Array and (in_reach as Array).any(func(c) -> bool:
		return is_instance_valid(c) and not _in_my_area(c))
	if worth:
		if mistake():
			wait(reaction())                      # fumbled: overshoots, tries again
			return
		_pedal("", false)
		tap("action_1")                           # raise: picks the crate up
		wait(0.6 + reaction() * 0.4)


func summary() -> String:
	return "%d crates delivered" % delivered
