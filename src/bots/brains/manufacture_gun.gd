## Bot brain: manufacture gun - original code, GPL-3.0-or-later.
## Each player has a workbench with a recipe of five parts in order; parts lie around the room. Pick a part up
## (action_1), bring it to your bench and put it in (action_2); the right part moves the recipe on, a wrong one is
## refused. Five parts make a gun: take it (action_1 at the bench) and shoot (action_1) whoever is in front of you.
## The bot looks at its bench for the next part, fetches the nearest one, sometimes grabs a lookalike by mistake
## (and drops it once refused), keeps clear of an armed player when it can, and hunts with the gun.
extends "res://port/bots/brain.gd"

var _bench: Node3D = null
var _target: Node3D = null
var _next_look := 0.0
var _wrong_carry := false
var parts := 0
var shots := 0
var _victim: Node3D = null


func started() -> void:
	_find_bench()


func _find_bench() -> void:
	var m := minigame()
	var benches = m.get("workstations") if m else null
	if not benches is Array:
		return
	var pp = pget("player_presence")
	for b in benches:
		var bp = b.get("player_presence")
		if bp != null and pp != null and bp.network_id == pp.network_id and bp.device_id == pp.device_id:
			_bench = b
			return


func nav_points() -> Array:
	var pts := super.nav_points()
	for it in _items():
		if it.global_position.y > -100.0:
			pts.append(it.global_position)
	var m := minigame()
	var benches = m.get("workstations") if m else null
	if benches is Array:
		for b in benches:
			pts.append(b.global_position)
	return pts


var _backing := false
var _skip := {}                 # part -> time until it's tried again
var _target_since := 0.0


func _skipped(it) -> bool:
	return float(_skip.get(it, -INF)) > now


func _items() -> Array:
	var m := minigame()
	var arr = m.get("items") if m else null
	return arr if arr is Array else []


func _needed() -> int:
	if _bench == null:
		return 0
	var seq = _bench.get("item_sequence")
	var i: int = _bench.get("current_item_sequence_index")
	return int(seq[i]) if seq is Array and i >= 0 and i < seq.size() else 0


func _any_bench_in_range() -> bool:
	var arr = pget("interacts_in_range", [])
	return arr is Array and (arr as Array).any(func(x) -> bool:
		return is_instance_valid(x) and String(x.get_script().get_global_name()) == "ManufactureGunWorkstation")


## The first thing of class `cls` in reach; for benches, my own bench comes first (the game ignores presses while
## someone else's bench is in reach).
func _in_range(cls: String) -> Node:
	if cls == "ManufactureGunWorkstation":
		var arr0 = pget("interacts_in_range", [])
		if arr0 is Array and (arr0 as Array).has(_bench):
			return _bench
	var arr = pget("interacts_in_range", [])
	if arr is Array:
		for x in arr:
			if is_instance_valid(x) and String(x.get_script().get_global_name()) == cls:
				return x
	return null


## Walk to the bench; the walk map ends a little short of it (the bench itself isn't floor), so the last steps are
## straight at it until it's in reach.
func _to_bench() -> void:
	var d := _bench.global_position - my_pos()
	d.y = 0.0
	if d.length() < 3.5 and _in_range("ManufactureGunWorkstation") != _bench:
		go_dir(d.normalized())
	else:
		nav_to(_bench.global_position, 1.0)


func think(_delta: float) -> void:
	if not pget("active", false) or pget("finished", false):
		dbg("idle: active %s finished %s" % [pget("active", false), pget("finished", false)], "mi", 3.0)
		steer(Vector2.ZERO)
		return
	if _bench == null:
		_find_bench()
		return
	if pget("has_gun", false):
		_hunt()
		return
	var holding: int = pget("held_item_variation", 0)
	dbg("need %d holding %d target %s bench %.1f m items %d" % [_needed(), holding,
			("%.1f m" % my_pos().distance_to(_target.global_position)) if _target and is_instance_valid(_target) else "-",
			my_pos().distance_to(_bench.global_position), _items().size()], "m", 1.5)
	var danger := []
	for o in others():
		if o.get("has_gun") and o.get("active"):
			danger.append(o.global_position)
	if holding != 0:
		if _wrong_carry:
			# refused: walk away from every bench (a part can only be dropped with no bench in reach), then drop it
			if _any_bench_in_range() or my_pos().distance_to(_bench.global_position) < 3.0:
				go_dir(away_from([_bench.global_position], 8.0).normalized() if my_pos().distance_to(_bench.global_position) > 0.1 else Vector3.FORWARD)
				return
			steer(Vector2.ZERO)
			tap("action_2")                      # drop it
			_wrong_carry = false
			wait(reaction())
			return
		# bring it to my own bench
		_to_bench()
		if _in_range("ManufactureGunWorkstation") == _bench:
			steer(Vector2.ZERO)
			tap("action_2")
			if holding == _needed():
				parts += 1
			else:
				_wrong_carry = true                  # refused: notice, walk off and drop it
			wait(reaction() + 0.2)
		return
	if _bench.get("has_gun"):
		_to_bench()
		if _in_range("ManufactureGunWorkstation") == _bench:
			tap("action_1")
			wait(reaction())
		return
	var need := _needed()
	if need == 0:
		return
	if now >= _next_look or _target == null or not is_instance_valid(_target) or int(_target.get("variation")) == 0:
		_next_look = now + reaction() * 2.0
		var want := need
		if mistake():
			want = rng.randi_range(1, 5)                 # mixed up two parts
		var prev := _target
		_target = nearest(_items(), func(it) -> bool: return int(it.get("variation")) == want and not _skipped(it))
		if _target == null:
			_target = nearest(_items(), func(it) -> bool: return int(it.get("variation")) == need and not _skipped(it))
		if _target != prev:
			_target_since = now
	if _target == null:
		steer(Vector2.ZERO)
		return
	if now - _target_since > 6.0:
		# can't get at this one (deep on a table, behind others): another of the same kind, this one later
		dbg("can't get the part at %s, trying another" % _target.global_position, "skip", 1.0)
		_skip[_target] = now + 20.0
		_target = null
		_next_look = 0.0
		return
	var d := _target.global_position - my_pos()
	d.y = 0.0
	if d.length() < 3.0 and not _in_range("ManufactureGunItem"):
		go_dir(d.normalized())                      # the last steps straight at it (the table isn't floor)
	else:
		nav_to(_target.global_position, 0.8)
	if _in_range("ManufactureGunItem") == _target or (_in_range("ManufactureGunItem") and my_pos().distance_to(_target.global_position) < 1.0):
		steer(Vector2.ZERO)
		tap("action_1")
		wait(reaction() * 0.5)


func _hunt() -> void:
	var live := others().filter(func(o) -> bool: return o.get("active") == true and not o.get("finished"))
	if _victim == null or not is_instance_valid(_victim) or not live.has(_victim):
		_victim = nearest(live)
	if _victim == null:
		steer(Vector2.ZERO)
		return
	var area = pget("gun_shot_area")
	var lined_up: bool = area is Area3D and (area as Area3D).get_overlapping_bodies().has(_victim)
	var to: Vector3 = _victim.global_position - my_pos()
	to.y = 0.0
	var dist := to.length()
	dbg("hunt: victim %.1f m, lined up %s, cooldown %.1f" % [dist, lined_up, float(pget("shoot_cooldown_timer", 0.0))], "mh", 1.5)
	# the gun hits a zone a few metres in front of the barrel, not point-blank: keep 4-11 m off and face the target
	if dist < 3.5:
		_backing = true
	elif dist > 6.0:
		_backing = false
	if _backing:
		go_dir(-to.normalized())                    # step back (facing away), then turn round to it
	elif dist > 10.0:
		nav_to(_victim.global_position, 0.0)
	elif not lined_up:
		go_dir(to.normalized())                     # walking at it turns the body, and the gun, to face it
	else:
		steer(Vector2.ZERO)
	if pget("shoot_cooldown_timer", 1.0) <= 0.0:
		if lined_up:
			# lined up: pulls the trigger after a moment (or too early, and misses)
			bots.get_tree().create_timer(reaction() * 0.4, false).timeout.connect(func() -> void: tap("action_1"))
			shots += 1
			wait(0.6)


func summary() -> String:
	return "%d parts, %d shots%s" % [parts, shots, "" if pget("active", false) else ", shot"]
