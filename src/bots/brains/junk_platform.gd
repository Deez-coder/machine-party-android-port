## Bot brain: junk platform (debris platforms) - original code, GPL-3.0-or-later.
## Junk keeps dropping onto everyone's own platform; too much junk on a platform and it collapses. The bot picks up
## junk from its own platform (action_1), turns toward another player and throws it at them (action_1 again), and
## doesn't wander off its platform. It clears its platform more urgently the fuller it gets, and some bots throw
## rather than tidy (nerve).
extends "res://port/bots/brain.gd"

var _home := Vector3.ZERO
var _radius := 5.0
var _target_junk: Node3D = null
var _victim: Node3D = null
var _turn_since := -1.0
var throws := 0
var _next_look := 0.0


func started() -> void:
	_home = my_pos()
	var m := minigame()
	var h = m.get("junk_handler") if m else null
	if h and h.get("platform_radius") != null:
		_radius = float(h.platform_radius)


func _junk() -> Array:
	var m := minigame()
	var h = m.get("junk_handler") if m else null
	var inst = h.get("junk_instances") if h else null
	return inst.values() if inst is Dictionary else []


func _free_junk_on_my_platform(j) -> bool:
	if not is_instance_valid(j) or j.get("held_by") != null or j.get("thrown"):
		return false
	var p: Vector3 = j.global_position
	return Vector2(p.x - _home.x, p.z - _home.z).length() < _radius - 0.2 and p.y < _home.y + 2.5


func think(_delta: float) -> void:
	if not pget("active", false) or pget("is_hit", false):
		steer(Vector2.ZERO)
		return
	var me := my_pos()
	if pget("held_item") != null:
		# carrying: face someone and throw
		if _victim == null or not is_instance_valid(_victim) or _victim.get("active") != true:
			var live := others().filter(func(o) -> bool: return o.get("active") == true)
			_victim = live[rng.randi() % live.size()] if not live.is_empty() else null
			_turn_since = now
		if _victim == null:
			return
		var dir := _victim.global_position - me
		dir.y = 0.0
		# a small step toward them turns the body; stay on the platform
		var back := _home - me
		back.y = 0.0
		go_dir(dir.normalized() * 0.35 + (back * 0.25 if back.length() > _radius * 0.5 else Vector3.ZERO))
		var aim_deg := lerpf(30.0, 12.0, {"easy": 0.0, "normal": 0.5, "hard": 1.0}[level])
		if facing(_victim.global_position, aim_deg) and now - _turn_since > reaction() * 0.6:
			tap("action_1")
			throws += 1
			_victim = null
			wait(press_gap() + 0.2)
		return
	# not carrying: go get junk from my platform (fuller platform: hurry)
	if now >= _next_look or _target_junk == null or not _free_junk_on_my_platform(_target_junk):
		_next_look = now + reaction()
		_target_junk = nearest(_junk(), _free_junk_on_my_platform)
	var nj := nearest(_junk())
	if nj:
		dbg("nearest junk dxz %.1f dy %.1f held %s thrown %s" % [Vector2(nj.global_position.x - _home.x, nj.global_position.z - _home.z).length(),
				nj.global_position.y - _home.y, nj.get("held_by") != null, nj.get("thrown")], "jn", 1.5)
	dbg("junk %d, mine %s, reach %d, home %.1f m" % [_junk().size(), _target_junk != null,
			pget("in_grab_area", []).size(), me.distance_to(_home)], "j", 1.5)
	if _target_junk != null:
		# never closer to the edge than 1.2 m: reach for junk out there from inside
		var aim := _target_junk.global_position
		var off := aim - _home
		off.y = 0.0
		var safe := _radius - 1.2
		if off.length() > safe:
			aim = _home + off.normalized() * safe
		go_to(aim, 0.8)
		if Vector2(aim.x - me.x, aim.z - me.z).length() < 0.5:
			go_dir((_target_junk.global_position - me).normalized() * 0.25)   # lean toward it to face it
		var in_reach = pget("in_grab_area", [])
		if in_reach is Array and not in_reach.is_empty():
			tap("action_1")
			_turn_since = now
			wait(reaction() * 0.4)
	else:
		var back := _home - me
		back.y = 0.0
		if back.length() > 1.0:
			go_to(_home, 1.5)
		else:
			steer(Vector2.ZERO)


func summary() -> String:
	return "%d throws%s" % [throws, "" if pget("active", false) else ", fell"]
