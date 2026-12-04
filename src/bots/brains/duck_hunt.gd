## Bot brain: duck hunt - original code, GPL-3.0-or-later.
## One player is the hunter with a scoped rifle (stick aims, action_2 zooms, action_1 fires); everyone else is a duck
## running across the field to the finish, crouching (hold action_2) to slip behind cover. Roles swap every round.
## As hunter the bot picks a duck it can see (cover hides them), swings onto it the way a thumb does (fast, then fine
## adjustments, with some sway), scopes in when lined up (which shows the laser the ducks watch for) and fires once
## the crosshair is on the duck, sooner or later by level; with nobody in view it sweeps the field and holds fire. As a duck
## it runs for the finish on its own zig-zag line, and when it notices the hunter's aim on it, it ducks or swerves.
extends "res://port/bots/brain.gd"

var _is_hunter := false
# hunter
var _prey: Node3D = null
var _prey_since := 0.0

var _aim_offset := Vector3.ZERO
var shots := 0
var _lost_at := -1.0
var _early := false
var _scoped := false
var _on_time := 0.0
var _need_on := -1.0
var _look_at := Vector3.ZERO
var _last_seen := Vector3.INF
var _sweep_t := 0.0
# duck
var _zig := 0.0
var _zig_t := 0.0
var _crouch_until := -1.0
var _planned := false
var _route: Array = []        # this duck's own waypoints across the field to the finish
var _noticed_at := -1.0


func started() -> void:
	player_changed()


func player_changed() -> void:
	var s: Script = player.get_script() if player else null
	_is_hunter = s != null and String(s.get_global_name()) == "DuckHuntHunterPlayer"
	_prey = null
	_on_time = 0.0
	steer(Vector2.ZERO)
	for a in ["action_2"]:
		if held(a):
			release(a)


func think(delta: float) -> void:
	dbg("%s active %s" % ["hunter" if _is_hunter else "duck", pget("active", false)], "d", 2.0)
	if _is_hunter:
		_hunter(delta)
	else:
		_duck(delta)


# --- hunter --------------------------------------------------------------------------------------------------------
func _ducks() -> Array:
	var m := minigame()
	var d = m.get("duck_players") if m else null
	if not d is Dictionary:
		return []
	return d.values().filter(func(x) -> bool: return is_instance_valid(x) and x.get("active") == true)


func _aim_error(target: Vector3) -> Vector2:
	var ch = pget("camera_horizontal")
	var cv = pget("camera_vertical")
	if not (ch is Node3D and cv is Node3D):
		return Vector2.ZERO
	var parent := (ch as Node3D).get_parent() as Node3D
	var dir := target - (cv as Node3D).global_position
	var local := parent.global_basis.inverse() * dir if parent else dir
	var yaw := atan2(-local.x, -local.z)
	var pitch := atan2(local.y, Vector2(local.x, local.z).length())
	return Vector2(wrapf(yaw - (ch as Node3D).rotation.y, -PI, PI), pitch - (cv as Node3D).rotation.x)


## Whether the hunter can see this duck from the scope: a ray from the camera to its body reaches the duck first.
func _can_see(duck: Node3D) -> bool:
	var cv = pget("camera_vertical")
	if not cv is Node3D:
		return false
	var from: Vector3 = (cv as Node3D).global_position
	var crouch: float = float(duck.get("crouch_progress") if duck.get("crouch_progress") != null else 0.0)
	var to := duck.global_position + Vector3.UP * lerpf(1.1, 0.6, crouch)
	var rq := PhysicsRayQueryParameters3D.create(from, to)
	rq.collide_with_areas = true
	if player is CollisionObject3D:
		rq.exclude = [(player as CollisionObject3D).get_rid()]
	var hit := (player as Node3D).get_world_3d().direct_space_state.intersect_ray(rq)
	if hit.is_empty():
		return true
	var c = hit.collider
	return c == duck or (c != null and c.get("player") == duck)


func _hunter(_delta: float) -> void:
	if not pget("active", false) or not pget("can_aim", false):
		steer(Vector2.ZERO)
		return
	var seen := _ducks().filter(_can_see)
	dbg("hunter: %d ducks, %d seen, prey %s, scoped %s, can_shoot %s" % [_ducks().size(), seen.size(), _prey != null,
			float(pget("zoom_fov_index", 0)) > 0.0, pget("can_shoot", false)], "h", 2.0)
	if _prey != null and (not is_instance_valid(_prey) or not seen.has(_prey)):
		# lost sight: keeps looking at the spot for a moment, as people do, then lets it go
		if now - _lost_at > 0.6 + reaction():
			_prey = null
		elif _lost_at < 0.0:
			_lost_at = now
	if _prey != null and seen.has(_prey):
		_lost_at = -1.0
		_last_seen = _prey.global_position + Vector3.UP * 0.8
	if _prey == null:
		_lost_at = -1.0
		if not seen.is_empty():
			_prey = seen[rng.randi() % seen.size()]
			_prey_since = now
			_aim_offset = Vector3(rng.randf_range(-1.2, 1.2), rng.randf_range(-0.6, 0.6), 0.0)
			_early = mistake()
			_scoped = false
			_on_time = 0.0
			_need_on = -1.0
			wait(reaction())
			return
		# nobody in view: scan where ducks have to come through - first where one was last seen, then points along
		# their way from the start to the finish - turning slowly, no shooting
		_sweep_t -= _dt
		if _sweep_t <= 0.0:
			_sweep_t = rng.randf_range(1.2, 2.6)
			_look_at = _scan_point()
		var e := _aim_error(_look_at)
		steer(Vector2(-clampf(e.x * 2.0, -0.45, 0.45), -clampf(e.y * 2.0, -0.3, 0.3)))
		return
	var crouch: float = float(_prey.get("crouch_progress") if _prey.get("crouch_progress") != null else 0.0)
	var aim_point := _prey.global_position + Vector3.UP * lerpf(1.1, 0.6, crouch)
	# the miss shrinks as the bot settles on the target
	_aim_offset = _aim_offset.lerp(Vector3.ZERO, clampf(_dt * {"easy": 0.8, "normal": 1.6, "hard": 3.0}[level], 0.0, 1.0))
	var err := _aim_error(aim_point + _aim_offset)
	steer(Vector2(-clampf(err.x * 5.0, -1.0, 1.0), -clampf(err.y * 5.0, -1.0, 1.0)))
	# scope in when roughly lined up (the game drops the scope after every shot, so again each time)
	if not _scoped and err.length() < 0.25 and float(pget("zoom_fov_index", 0)) == 0.0 and pget("can_shoot", false):
		tap("action_2")
		_scoped = true
		wait(0.15)
		return
	var hit = null
	var ray = pget("laser_raycast")
	if ray is RayCast3D and (ray as RayCast3D).is_colliding():
		hit = (ray as RayCast3D).get_collider()
	var on_duck: bool = hit != null and hit.get("player") != null and hit.get("player").get("active") == true
	dbg("aim err %.3f, laser on %s" % [err.length(), (hit.get_script().get_global_name() if hit and hit.get_script() else (hit.get_class() if hit else "-"))], "aim", 1.0)
	if not pget("can_shoot", false):
		_on_time = 0.0
		return
	# time on target builds up while the laser is on the duck and drains slowly when it slips off, so a duck that
	# moves under the dot still gets shot; the trigger delay is rolled once per aim
	if _need_on < 0.0:
		_need_on = reaction() * 0.5
	if on_duck:
		_on_time += _dt
	else:
		_on_time = maxf(0.0, _on_time - _dt * 0.5)
	if _on_time > 0.0 and _on_time >= _need_on:
		_fire()
	elif seen.has(_prey) and err.length() < 0.02 and _scoped and now - _prey_since > 1.2 + _need_on:
		# lined up on a duck the bot can see for a while: fires on the aim alone (the laser can catch cover)
		_fire()
	elif _early and err.length() < 0.03 and seen.has(_prey):
		# a nervous finger, once per aim: fires when it's almost on
		_early = false
		_fire()


## A point on the ducks' route to look at: the last place a duck was seen (once), else somewhere between the duck
## start and the finish, a little to either side.
func _scan_point() -> Vector3:
	if _last_seen != Vector3.INF:
		var p := _last_seen
		_last_seen = Vector3.INF
		return p
	var m := minigame()
	var start := my_pos()
	var sp = m.get("duck_player_spawn_parent") if m else null
	if sp is Node3D:
		start = (sp as Node3D).global_position
	var finish := _finish()
	var p := start.lerp(finish, rng.randf_range(0.1, 0.95))
	var across := (finish - start).cross(Vector3.UP).normalized()
	return p + across * rng.randf_range(-6.0, 6.0) + Vector3.UP * 0.8


func _fire() -> void:
	tap("action_1")
	shots += 1
	_on_time = 0.0
	_need_on = -1.0
	_prey_since = now
	_scoped = false
	_early = mistake()
	wait(0.35)


# --- duck ----------------------------------------------------------------------------------------------------------
func nav_points() -> Array:
	var pts := [my_pos(), _finish()]
	var area = minigame().get("finish_area") if minigame() else null
	if area:
		pts.append_array(area_spots(area))
	for o in others():
		if o.get_script() and String(o.get_script().get_global_name()) == "DuckHuntDuckPlayer":
			pts.append(o.global_position)
	return pts


func _finish() -> Vector3:
	var m := minigame()
	var area = m.get("finish_area") if m else null
	return area_center(area) if area is Node3D else my_pos()


func _hunter_node() -> Node3D:
	var m := minigame()
	var h = m.get("hunter_player") if m else null
	return h if h is Node3D and is_instance_valid(h) else null


## How far (radians) the hunter's view is from this duck, and whether the scope is up.
func _aimed_at() -> float:
	var h := _hunter_node()
	var cam = h.get("camera") if h else null
	if not cam is Camera3D:
		return PI
	var c := cam as Camera3D
	var to := my_pos() + Vector3.UP - c.global_position
	return (-c.global_basis.z).angle_to(to)


## Each duck its own way across: one to three waypoints spread to the sides of the straight line (each bot leans to
## its own side), snapped to walkable floor.
func _plan_route(keep_side := 0.0) -> void:
	_route.clear()
	var start := my_pos()
	var d := _finish() - start
	d.y = 0.0
	if d.length() < 20.0:
		return
	var across := d.cross(Vector3.UP).normalized()
	var width := minf(16.0, d.length() * 0.3)
	var lean: float = keep_side if keep_side != 0.0 else [-0.6, 0.6, -0.2, 0.2][(device - 40) % 4]
	var n := rng.randi_range(1, 3)
	var nav = bots.nav_for(self)
	for i in n:
		var t := (i + 1.0) / (n + 1.0) + rng.randf_range(-0.08, 0.08)
		var lat := clampf(lean + rng.randf_range(-0.6, 0.6), -1.0, 1.0) * width
		var p := start + d * t + across * lat
		if nav:
			var c: Vector2i = nav.nearest_walkable(p, 12)
			if c.x < 0:
				continue
			p = nav.cell_center(c)
		_route.append(p)


func _duck(delta: float) -> void:
	if not pget("active", false):
		steer(Vector2.ZERO)
		if held("action_2"):
			release("action_2")
		return
	var aim := _aimed_at()
	var threat := aim < deg_to_rad(4.0)
	if threat and _noticed_at < 0.0:
		_noticed_at = now + reaction()
	elif not threat:
		_noticed_at = -1.0
	if _noticed_at >= 0.0 and now >= _noticed_at:
		_noticed_at = -1.0
		if rng.randf() < 0.65 - nerve() * 0.3:
			_crouch_until = now + rng.randf_range(0.6, 1.6)
		else:
			_zig = -signf(_zig if _zig != 0.0 else 1.0)    # swerve the other way
			_zig_t = rng.randf_range(0.5, 1.0)
			if rng.randf() < 0.35:
				_plan_route(rng.randf_range(-1.0, 1.0))    # spooked: takes another way from here
	if now < _crouch_until:
		if not held("action_2"):
			press("action_2")
	elif held("action_2"):
		release("action_2")
	_zig_t -= delta
	if _zig_t <= 0.0:
		_zig_t = rng.randf_range(0.6, 1.8)
		_zig = rng.randf_range(-0.7, 0.7) * (0.4 + nerve())
	# around fences and cover by the walk map, toward a point a little to the side of the finish (its zig-zag)
	var to := _finish() - my_pos()
	to.y = 0.0
	var fwd := to.normalized()
	var side := fwd.cross(Vector3.UP)
	var ahead := minf(to.length(), 8.0)
	var area = minigame().get("finish_area") if minigame() else null
	var left: float
	if not _planned:
		_planned = true
		_plan_route()
	while not _route.is_empty() and (my_pos().distance_to(_route[0]) < 3.0
			or (_route[0] - my_pos()).dot(fwd) < -2.0 and to.length() < (_finish() - _route[0]).length()):
		_route.pop_front()                                  # reached, or already past it
	if not _route.is_empty() and to.length() > 25.0:
		var wp: Vector3 = _route[0]
		left = nav_to(wp + side * _zig * 2.0, 0.0)
		if not nav_ok():
			_route.pop_front()
	elif to.length() > 25.0 or area == null:
		left = nav_to(my_pos() + fwd * ahead + side * _zig * 3.0, 0.0)
	else:
		left = nav_into(area)                                # the last stretch: anywhere into the finish zone
	dbg("duck: %.1f m to finish, crouch %s" % [to.length(), held("action_2")], "dk", 2.0)
	if left < 0.3 and to.length() > 2.0:
		go_dir(fwd)


func summary() -> String:
	return ("hunter, %d shots" % shots) if _is_hunter else ("duck%s" % ("" if pget("active", false) else ", out"))
