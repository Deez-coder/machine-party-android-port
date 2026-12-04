## Bot brain: spine breaker - original code, GPL-3.0-or-later.
## A hot potato: one player has the device on their back, and it goes off after a while. Whoever has it chases
## someone and throws it (release action_1) when close and facing them; everyone else keeps away from the carrier,
## staying in open floor rather than corners.
extends "res://port/bots/brain.gd"

var _center := Vector3.ZERO
var _target: Node3D = null
var _aim_since := -1.0
var throws := 0
var _wander := Vector3.ZERO
var _next_wander := 0.0


func started() -> void:
	var sum := my_pos()
	var n := 1
	for o in others():
		sum += o.global_position
		n += 1
	_center = sum / float(n)


func _alive_others() -> Array:
	return others().filter(func(o) -> bool: return o.get("active") == true and o.get("can_act") != false)


func think(_delta: float) -> void:
	if not pget("active", false) or not pget("can_act", false):
		steer(Vector2.ZERO)
		if held("action_1"):
			release("action_1")
		return
	var rest := _alive_others()
	if pget("has_spine_breaker", false):
		if _target == null or not is_instance_valid(_target) or not rest.has(_target) or rng.randf() < 0.004:
			_target = nearest(rest)
		if _target == null:
			return
		var dist := go_to(_target.global_position, 0.0)
		var reach := lerpf(4.5, 7.0, nerve())          # bolder bots throw from further away
		if dist < reach and facing(_target.global_position, 25.0):
			if _aim_since < 0.0:
				_aim_since = now
				press("action_1")
			elif now - _aim_since > reaction() * 0.4:
				release("action_1")                     # the throw happens on release
				throws += 1
				_aim_since = -1.0
				wait(0.4)
		elif _aim_since >= 0.0 and dist > reach + 2.0:
			_aim_since = -1.0
			release("action_1")
		return
	if held("action_1"):
		release("action_1")
	_aim_since = -1.0
	var carrier: Node3D = null
	for o in rest:
		if o.get("has_spine_breaker"):
			carrier = o
	var me := my_pos()
	if carrier != null and me.distance_to(carrier.global_position) < 11.0:
		var flee := away_from([carrier.global_position], 11.0) * 2.0
		flee += (_center - me).normalized() * 0.45       # not into a corner
		go_dir(flee.normalized())
	else:
		if now >= _next_wander:
			_next_wander = now + rng.randf_range(1.0, 2.5)
			_wander = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * rng.randf_range(0.0, 0.6)
		go_dir(_wander + (_center - me) * 0.03)


func summary() -> String:
	return "%d throws%s" % [throws, "" if pget("active", false) else ", out"]
