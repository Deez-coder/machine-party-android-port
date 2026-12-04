## Bot brain: knife at the office - original code, GPL-3.0-or-later.
## The lights are on and everyone searches desks and cabinets (hold action_1 for a second at one). Whoever finds the
## syringe becomes the hunter, the lights go out and each player only sees around them; the hunter stabs (action_1)
## people in reach and they join the hunt, the others try to last until the timer ends.
## The bot searches the nearest unsearched furniture, now and then letting go too early. In the dark it only knows
## what a person would: someone in plain view close by (the light around each player), someone in its flashlight
## beam, someone carrying a lit flashlight, and footsteps of someone running nearby - never through walls. As hunter
## it keeps its flashlight on, chases whoever it sees, goes to where it last saw or heard someone and checks the
## hiding spots there, and otherwise sweeps the office. As a survivor it switches its light off, hides somewhere
## the hunter can't see, holds still, and runs when the hunter comes close.
extends "res://port/bots/brain.gd"

const SIGHT := {"easy": 7.0, "normal": 9.0, "hard": 11.0}

var _searchables: Array = []
var _target_since := 0.0
var _skip := {}           # searchable -> time until it's tried again (no way to it found)
var _target: Node3D = null
var _holding_since := -1.0
var _hold_for := 1.1
var _roam: Vector3 = Vector3.ZERO
var _next_roam := 0.0
var _hide := Vector3.ZERO
var _next_hide := 0.0
var searched := 0
var stabs := 0


func started() -> void:
	var m := minigame()
	if m:
		for n in m.find_children("*", "", true, false):
			var s: Script = n.get_script()
			if s and String(s.get_global_name()) == "KnifeAtTheOfficeSearchable" and n is Node3D:
				_searchables.append(n)


func nav_points() -> Array:
	var pts := super.nav_points()
	for s in _searchables:
		if s is Area3D:
			pts.append_array(area_spots(s))
		pts.append(s.global_position)
	return pts


func _searchable_ok(s) -> bool:
	return is_instance_valid(s) and not s.get("searched") and not s.get("in_use")


const NEAR := 5.0          # seen in the light around a player
const BEAM := 24.0         # how far a flashlight beam shows someone
const HEAR := 6.5          # footsteps of someone running

var _last_known := Vector3.INF     # where a hunted (or hunting) player was last seen or heard
var _last_known_t := -INF
var _checks: Array = []            # hiding spots to look into around the last known spot
var _light_t := -INF


func _light_on(o: Node) -> bool:
	var f = o.get("flashlight")
	return f is Node3D and (f as Node3D).visible


func _eye(o: Node3D) -> Vector3:
	return o.global_position + Vector3.UP * 1.5


## A straight look from my eyes to `o` that no wall or furniture blocks (players don't block it).
func _clear_line(o: Node3D) -> bool:
	var rq := PhysicsRayQueryParameters3D.create(_eye(player as Node3D), o.global_position + Vector3.UP * 1.1)
	var ex: Array[RID] = []
	for b in others() + [player]:
		if b is CollisionObject3D:
			ex.append((b as CollisionObject3D).get_rid())
	rq.exclude = ex
	return (player as Node3D).get_world_3d().direct_space_state.intersect_ray(rq).is_empty()


func _can_see(o: Node3D) -> bool:
	var d := my_pos().distance_to(o.global_position)
	var m := minigame()
	var dark: bool = m != null and m.get("searching_disabled") == true
	if not dark:
		return d < 25.0 and _clear_line(o)
	var near: float = NEAR * {"easy": 0.8, "normal": 1.0, "hard": 1.1}[level]
	var lit := d < near \
			or (_light_on(player) and d < BEAM and facing(o.global_position, 28.0)) \
			or (_light_on(o) and d < BEAM * 1.2)
	return lit and _clear_line(o)


func _can_hear(o: Node3D) -> bool:
	var v = o.get("velocity")
	return v is Vector3 and Vector2((v as Vector3).x, (v as Vector3).z).length() > 2.0 \
			and my_pos().distance_to(o.global_position) < HEAR


func _visible_others(pred: Callable) -> Array:
	return others().filter(func(o) -> bool:
		return o is Node3D and o.get("is_alive") == true and pred.call(o) and _can_see(o))


func _heard_others(pred: Callable) -> Array:
	return others().filter(func(o) -> bool:
		return o is Node3D and o.get("is_alive") == true and pred.call(o) and _can_hear(o))


## Switch the flashlight to `on` (one press toggles it), not more often than a person fiddles with it.
func _set_light(on: bool) -> void:
	if _light_on(player) == on or now - _light_t < 1.0:
		return
	_light_t = now
	var before := _light_on(player)
	tap("action_2")
	bots.get_tree().create_timer(0.3, false).timeout.connect(func() -> void:
		if is_instance_valid(player):
			dbg("flashlight %s -> %s (wanted %s, hunter %s)" % [before, _light_on(player), on,
					pget("has_item", false) or pget("is_infected", false)]))


## Remember where someone was, a little off when only heard.
func _note(p: Vector3, fuzzy: float) -> void:
	_last_known = p + Vector3(rng.randf_range(-fuzzy, fuzzy), 0.0, rng.randf_range(-fuzzy, fuzzy))
	_last_known_t = now
	_checks.clear()


func think(_delta: float) -> void:
	if not pget("active", false) or not pget("is_alive", true):
		steer(Vector2.ZERO)
		if held("action_1"):
			release("action_1")
		return
	var m := minigame()
	var hunting: bool = m != null and m.get("searching_disabled") == true
	if pget("has_item", false) or pget("is_infected", false):
		if hunting or pget("is_infected", false):
			_hunt()
		else:
			steer(Vector2.ZERO)
		return
	dbg("hunting %s searchables %d searching %s" % [hunting, _searchables.size(), pget("searching", false)], "k", 2.0)
	if not hunting:
		_search()
	else:
		if held("action_1"):
			release("action_1")
		_survive()


func _search() -> void:
	if pget("searching", false):
		steer(Vector2.ZERO)
		if _holding_since < 0.0:
			_holding_since = now
			# an impatient or distracted bot lets go too early now and then
			_hold_for = 1.1 if not mistake() else rng.randf_range(0.4, 0.9)
		if now - _holding_since >= _hold_for:
			release("action_1")
			_holding_since = -1.0
			searched += 1
			_target = null
			wait(reaction() * 0.6)
		return
	if held("action_1"):
		release("action_1")
		_holding_since = -1.0
	if _target == null or not _searchable_ok(_target):
		var pool := _searchables.filter(func(x) -> bool:
			return _searchable_ok(x) and float(_skip.get(x, -INF)) < now)
		pool.sort_custom(func(a, b) -> bool:
			return my_pos().distance_to(a.global_position) < my_pos().distance_to(b.global_position))
		if pool.is_empty():
			steer(Vector2.ZERO)
			return
		_target = pool[mini(pool.size() - 1, 0 if rng.randf() < 0.7 else 1)]
		_zone_goal = Vector3.INF
		_target_since = now
	if now - _target_since > 10.0:
		# can't get into reach of this one (a chair in the way...): another one, this one later
		dbg("can't get to the searchable at %s, picking another" % _target.global_position, "skip", 1.0)
		_skip[_target] = now + 40.0
		_target = null
		steer(Vector2.ZERO)
		return
	# the furniture's own spot is inside the desk (not on the walk map): walk to the nearest free spot of its
	# search zone, then step in
	if _target is Area3D:
		nav_into(_target, 1.0)
		if _zone_goal == Vector3.INF and bots.nav_for(self) != null:
			# no way to stand next to this one on the walk map: try another rather than walk into a wall
			dbg("can't reach searchable at %s, picking another" % _target.global_position, "skip", 1.0)
			_skip[_target] = now + 30.0
			_target = null
			steer(Vector2.ZERO)
			return
	else:
		nav_to(_target.global_position, 1.0)
	var in_range = pget("searchables_in_range", [])
	dbg("search target %.1f m, in range %d (has target %s), can_search %s" % [my_pos().distance_to(_target.global_position),
			in_range.size() if in_range is Array else -1, in_range is Array and in_range.has(_target), pget("can_search", true)], "ks", 1.0)
	# anything searchable in reach will do (a person searches what's in front of them)
	if in_range is Array:
		for s in in_range:
			if _searchable_ok(s):
				_target = s
				break
	if in_range is Array and in_range.has(_target):
		steer(Vector2.ZERO)
		press("action_1")
		wait(0.1)


func _hunt() -> void:
	_set_light(true)
	var is_prey := func(o) -> bool: return not o.get("is_infected") and not o.get("has_item")
	var target := nearest(_visible_others(is_prey))
	if target != null:
		_note(target.global_position, 0.0)
		nav_to(target.global_position, 0.0)
		var reach = pget("in_item_range", [])
		if reach is Array and not reach.is_empty() and not pget("knife_on_cooldown", false):
			bots.get_tree().create_timer(reaction() * 0.4, false).timeout.connect(func() -> void: tap("action_1"))
			stabs += 1
			wait(0.5)
		return
	var heard := nearest(_heard_others(is_prey))
	if heard != null and (now - _last_known_t > 1.0 or _last_known == Vector3.INF):
		_note(heard.global_position, 1.5)
		wait(reaction() * 0.5)                    # stops to listen, then turns that way
		return
	if _last_known != Vector3.INF and now - _last_known_t < 25.0:
		if _checks.is_empty() and my_pos().distance_to(_last_known) > 2.0:
			if nav_to(_last_known, 0.0) > 2.0:
				return
		if _checks.is_empty():
			# lost them here: look behind the furniture nearby, nearest first
			var near := _searchables.filter(func(x) -> bool:
				return is_instance_valid(x) and (x as Node3D).global_position.distance_to(_last_known) < 9.0)
			near.sort_custom(func(a, b) -> bool:
				return my_pos().distance_to(a.global_position) < my_pos().distance_to(b.global_position))
			for x in near.slice(0, 3):
				_checks.append(_stand_by(x))
			if _checks.is_empty():
				_last_known = Vector3.INF
				return
		if nav_to(_checks[0], 0.3) < 2.2 or not nav_ok():
			_checks.pop_front()
			if _checks.is_empty():
				_last_known = Vector3.INF
			wait(rng.randf_range(0.2, 0.7))       # a look around before the next one
		return
	_wander(0.75)


func _survive() -> void:
	var is_hunter := func(o) -> bool: return o.get("is_infected") or o.get("has_item")
	var seen := _visible_others(is_hunter)
	var heard := _heard_others(is_hunter)
	for h in seen:
		_note(h.global_position, 0.0)
	for h in heard:
		_note(h.global_position, 1.5)
	var danger := now - _last_known_t < 12.0
	# a lit flashlight gives you away: off once there's danger about; the nervous keep it on when all is quiet
	_set_light(not danger and nerve() < 0.35 and rng.randf() < 0.999)
	var close := nearest(seen)
	if close != null and my_pos().distance_to(close.global_position) < 7.0:
		# the hunter is right there: run, away from it
		var away := my_pos() + away_from([close.global_position], 12.0).normalized() * 6.0
		nav_to(away, 0.0)
		_hide = Vector3.ZERO
		return
	if _hide == Vector3.ZERO or now >= _next_hide or (danger and _hide_seen_from(_last_known)):
		_next_hide = now + rng.randf_range(12.0, 25.0)
		_hide = _pick_hide()
	if _hide == Vector3.ZERO:
		_wander(0.4)
		return
	if nav_to(_hide, 0.55) < 1.0 or not nav_ok():
		steer(Vector2.ZERO)                       # in the spot: hold still and keep quiet
		if not nav_ok():
			_hide = Vector3.ZERO


## A hiding spot next to furniture: away from where the hunter was, out of its line of sight, not past it.
func _pick_hide() -> Vector3:
	var best := -INF
	var pick := Vector3.ZERO
	var best_node: Node3D = null
	for s in _searchables:
		if not is_instance_valid(s):
			continue
		var p: Vector3 = (s as Node3D).global_position
		var d_me := my_pos().distance_to(p)
		if d_me > 22.0:
			continue
		var score := -d_me * 0.3 + rng.randf_range(0.0, 3.0)
		if _last_known != Vector3.INF:
			score += minf(p.distance_to(_last_known), 20.0)
			if _hide_seen_from(_last_known, p):
				score -= 12.0
			if (p - my_pos()).normalized().dot((_last_known - my_pos()).normalized()) > 0.6:
				score -= 15.0
		if score > best:
			best = score
			pick = p
			best_node = s
	return _stand_by(best_node) if best_node else Vector3.ZERO


## Where a person stands next to a piece of furniture (its own spot is inside it): the nearest reachable floor.
func _stand_by(s: Node3D) -> Vector3:
	var nav = bots.nav_for(self)
	if nav and s is Area3D:
		var p: Vector3 = nav.best_reachable(my_pos(), area_spots(s), 6)
		if p != Vector3.INF:
			return p
	return s.global_position


## Whether a spot (my hiding spot by default) can be seen in a straight line from `from`.
func _hide_seen_from(from: Vector3, spot := Vector3.INF) -> bool:
	if from == Vector3.INF:
		return false
	var p := _hide if spot == Vector3.INF else spot
	if p == Vector3.ZERO:
		return false
	var rq := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 1.5, p + Vector3.UP * 1.0)
	var ex: Array[RID] = []
	for b in others() + [player]:
		if b is CollisionObject3D:
			ex.append((b as CollisionObject3D).get_rid())
	rq.exclude = ex
	return (player as Node3D).get_world_3d().direct_space_state.intersect_ray(rq).is_empty()


func _wander(speed: float) -> void:
	if now >= _next_roam:
		_next_roam = now + rng.randf_range(1.5, 4.0)
		if rng.randf() < 0.25 * (1.0 - nerve()):
			_roam = Vector3.ZERO                      # hold still for a bit
		elif not _searchables.is_empty():
			var spot: Node3D = _searchables[rng.randi() % _searchables.size()]
			_roam = _stand_by(spot)
	if _roam == Vector3.ZERO:
		steer(Vector2.ZERO)
		return
	if nav_to(_roam, 1.5) < 1.6 or not nav_ok():
		_next_roam = now


func summary() -> String:
	return "%d searched, %d stabs%s%s" % [searched, stabs, ", hunter" if pget("is_infected", false) or pget("has_item", false) else "",
			"" if pget("is_alive", true) else ", dead"]
