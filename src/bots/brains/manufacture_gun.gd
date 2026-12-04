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


func _in_range(cls: String) -> Node:
	var arr = pget("interacts_in_range", [])
	if arr is Array:
		for x in arr:
			if is_instance_valid(x) and String(x.get_script().get_global_name()) == cls:
				return x
	return null


func think(_delta: float) -> void:
	if not pget("active", false) or pget("finished", false):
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
		# bring it to the bench
		if _wrong_carry and my_pos().distance_to(_bench.global_position) > 4.0:
			tap("action_2")                      # drop the wrong part away from the bench
			_wrong_carry = false
			wait(reaction())
			return
		nav_to(_bench.global_position, 1.0)
		if _in_range("ManufactureGunWorkstation"):
			steer(Vector2.ZERO)
			tap("action_2")
			if holding == _needed():
				parts += 1
			else:
				_wrong_carry = true                  # refused: notice, walk off and drop it
			wait(reaction() + 0.2)
		return
	if _bench.get("has_gun"):
		nav_to(_bench.global_position, 1.0)
		if _in_range("ManufactureGunWorkstation"):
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
		_target = nearest(_items(), func(it) -> bool: return int(it.get("variation")) == want)
		if _target == null:
			_target = nearest(_items(), func(it) -> bool: return int(it.get("variation")) == need)
	if _target == null:
		steer(Vector2.ZERO)
		return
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
	var dist := nav_to(_victim.global_position, 0.0)
	if dist < 1.6:
		steer(Vector2.ZERO)
	if pget("shoot_cooldown_timer", 1.0) <= 0.0:
		var area = pget("gun_shot_area")
		if area is Area3D and (area as Area3D).get_overlapping_bodies().has(_victim):
			# lined up: pulls the trigger after a moment (or too early, and misses)
			bots.get_tree().create_timer(reaction() * 0.4, false).timeout.connect(func() -> void: tap("action_1"))
			shots += 1
			wait(0.6)


func summary() -> String:
	return "%d parts, %d shots%s" % [parts, shots, "" if pget("active", false) else ", shot"]
