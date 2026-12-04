## Bot brain: knife at the office - original code, GPL-3.0-or-later.
## The lights are on and everyone searches desks and cabinets (hold action_1 for a second at one). Whoever finds the
## syringe becomes the hunter, the lights go out and each player only sees around them; the hunter stabs (action_1)
## people in reach and they join the hunt, the others try to last until the timer ends.
## The bot searches the nearest unsearched furniture, now and then letting go too early; as hunter it goes after
## whoever it can see and roams when it sees no one; as a survivor it runs from hunters it can see and otherwise
## keeps moving quietly, sometimes holding still in a corner.
extends "res://port/bots/brain.gd"

const SIGHT := {"easy": 7.0, "normal": 9.0, "hard": 11.0}

var _searchables: Array = []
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
		pts.append(s.global_position)
	return pts


func _searchable_ok(s) -> bool:
	return is_instance_valid(s) and not s.get("searched") and not s.get("in_use")


func _visible_others(pred: Callable) -> Array:
	var sight: float = SIGHT[level]
	return others().filter(func(o) -> bool:
		return o.get("is_alive") == true and pred.call(o) and my_pos().distance_to(o.global_position) < sight)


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
		var pool := _searchables.filter(_searchable_ok)
		pool.sort_custom(func(a, b) -> bool:
			return my_pos().distance_to(a.global_position) < my_pos().distance_to(b.global_position))
		if pool.is_empty():
			steer(Vector2.ZERO)
			return
		_target = pool[mini(pool.size() - 1, 0 if rng.randf() < 0.7 else 1)]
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
	var prey := _visible_others(func(o) -> bool: return not o.get("is_infected") and not o.get("has_item"))
	var target := nearest(prey)
	if target == null:
		_wander(0.9)
		return
	nav_to(target.global_position, 0.0)
	var reach = pget("in_item_range", [])
	if reach is Array and not reach.is_empty() and not pget("knife_on_cooldown", false):
		bots.get_tree().create_timer(reaction() * 0.4, false).timeout.connect(func() -> void: tap("action_1"))
		stabs += 1
		wait(0.5)


func _survive() -> void:
	var hunters := _visible_others(func(o) -> bool: return o.get("is_infected") or o.get("has_item"))
	if hunters.is_empty():
		_wander(0.45 if rng.randf() < 0.995 else 0.0)
		return
	var pts := hunters.map(func(o) -> Vector3: return o.global_position)
	if now >= _next_hide or _hide == Vector3.ZERO:
		_next_hide = now + rng.randf_range(1.5, 3.0)
		var best := -INF
		for s in _searchables:
			var p: Vector3 = s.global_position
			var score := 0.0
			for h in pts:
				score += minf(p.distance_to(h), 25.0)
			score -= my_pos().distance_to(p) * 0.4        # not across the whole office
			# not past the hunter to get there
			for h in pts:
				if (p - my_pos()).normalized().dot((h - my_pos()).normalized()) > 0.6:
					score -= 15.0
			if score > best:
				best = score
				_hide = p
	nav_to(_hide, 1.0)


func _wander(speed: float) -> void:
	if now >= _next_roam:
		_next_roam = now + rng.randf_range(1.5, 4.0)
		if rng.randf() < 0.25 * (1.0 - nerve()):
			_roam = Vector3.ZERO                      # hold still for a bit
		elif not _searchables.is_empty():
			var spot: Node3D = _searchables[rng.randi() % _searchables.size()]
			_roam = spot.global_position
	if _roam == Vector3.ZERO:
		steer(Vector2.ZERO)
		return
	if nav_to(_roam, 1.5) < 1.6:
		_next_roam = now


func summary() -> String:
	return "%d searched, %d stabs%s%s" % [searched, stabs, ", hunter" if pget("is_infected", false) or pget("has_item", false) else "",
			"" if pget("is_alive", true) else ", dead"]
