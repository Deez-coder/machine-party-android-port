## Bot brain base - original code, GPL-3.0-or-later. Part of PortBots (src/bots/bots.gd).
##
## One brain per bot per minigame. It reads the minigame's state (never changes it) and presses the bot's virtual
## controller through PortBots. What makes the levels differ is here: how quickly a bot reacts to something it can see,
## how often it gets something wrong, and how fast it can press.
##
## What makes bots differ from each other (so three bots of one level don't play in lockstep): each has a persona
## (PortBots._make_persona, kept for the session) that scales its reactions, pace and mistakes, and the timing here is
## human-shaped rather than uniform: reaction times are skewed (mostly quick, sometimes slow), the press rhythm drifts
## (hurrying, slowing down) and has short hesitations, attention lapses now and then, each bot starts a minigame at its
## own moment, presses last different lengths, and the stick wobbles and turns smoothly instead of snapping.
extends RefCounted

## per level: reaction time range (s), mistake chance per decision, presses per second at most
const LEVEL := {
	"easy": {"react": Vector2(0.45, 0.75), "mistake": 0.14, "rate": 3.5},
	"normal": {"react": Vector2(0.28, 0.45), "mistake": 0.06, "rate": 5.5},
	"hard": {"react": Vector2(0.17, 0.28), "mistake": 0.02, "rate": 8.0},
}
const DEFAULT_PERSONA := {"speed": 1.0, "pace": 1.0, "steady": 0.5, "focus": 0.8, "nerve": 0.5, "slip": 1.0,
		"wobble": 0.08}

var bots: Node
var device: int
var level: String
var persona: Dictionary = DEFAULT_PERSONA
var player: Node            # the bot's player node in the minigame
var game: Node              # LocalGame
var rng := RandomNumberGenerator.new()
var now := 0.0              # seconds since this brain started (game time)
var _wait := 0.0
var _rhythm_phase := 0.0
var _rhythm_freq := 0.3
var _lapse_until := -1.0
var _next_lapse_check := 0.0
var _stick := Vector2.ZERO
var _stick_goal := Vector2.ZERO
var _wobble_phase := 0.0
var _dt := 0.016


func setup(_bots: Node, _device: int, _level: String, _player: Node, _game: Node, _persona := {}) -> void:
	bots = _bots
	device = _device
	level = _level if LEVEL.has(_level) else "normal"
	player = _player
	game = _game
	if not _persona.is_empty():
		persona = _persona
	rng.randomize()
	_rhythm_phase = rng.randf() * TAU
	_rhythm_freq = rng.randf_range(0.2, 0.45)
	_wobble_phase = rng.randf() * TAU
	_next_lapse_check = rng.randf_range(2.0, 6.0)
	started()
	# everyone notices "go" at their own moment
	wait(rng.randf_range(0.05, 0.45) * p("speed"))


## Override: once, when the brain starts.
func started() -> void:
	pass


## Override: the game replaced this bot's player node (a new round); `player` is the new one.
func player_changed() -> void:
	pass


## Called every frame while the minigame runs and the game isn't paused. Override think(delta).
func tick(delta: float) -> void:
	now += delta
	_dt = delta
	_update_stick(delta)
	if _wait > 0.0:
		_wait -= delta
		return
	think(delta)


func think(_delta: float) -> void:
	pass


## A one-line result for the log when the minigame ends.
func summary() -> String:
	return ""


# --- persona -----------------------------------------------------------------------------------------------------------
func p(key: String) -> float:
	return float(persona.get(key, DEFAULT_PERSONA[key]))


## 0..1, how much this bot leans toward risk (nerve), also a little by level.
func nerve() -> float:
	return clampf(p("nerve") * 0.7 + {"easy": 0.0, "normal": 0.15, "hard": 0.3}[level], 0.0, 1.0)


# --- timing ------------------------------------------------------------------------------------------------------------
## How long this bot takes to notice and respond to something. Skewed like a person's: mostly near the quick end, now
## and then a slow one; longer still while its attention has lapsed.
func reaction() -> float:
	var r: Vector2 = LEVEL[level].react
	var u := rng.randf()
	var t := lerpf(r.x, r.y, u * u)                    # most reactions near the quick end
	if rng.randf() < 0.12:
		t += rng.randf_range(0.1, 0.35) * (r.y / 0.45)   # a slow one
	t *= p("speed")
	if distracted():
		t += rng.randf_range(0.25, 0.7)
	return t


func mistake() -> bool:
	var m: float = LEVEL[level].mistake * p("slip")
	if distracted():
		m *= 2.0
	return rng.randf() < m


## Time between presses at this level's pace. The rhythm drifts slowly (hurrying, then easing off) and an uneven
## bot also has short hesitations and bursts.
func press_gap() -> float:
	var base: float = 1.0 / (LEVEL[level].rate * p("pace"))
	var unsteady := 1.0 - p("steady")
	var drift := 1.0 + sin(now * _rhythm_freq + _rhythm_phase) * (0.08 + 0.12 * unsteady)
	var g := base * drift * (1.0 + rng.randfn(0.0, 0.08 + 0.14 * unsteady))
	var roll := rng.randf()
	if roll < 0.04 + 0.08 * unsteady:
		g += rng.randf_range(0.15, 0.5)                  # a hesitation
	elif roll > 1.0 - 0.06 * unsteady:
		g *= 0.65                                        # a quick burst
	return maxf(g, base * 0.55)


## True for a moment now and then: the bot isn't watching closely (slower reactions, more mistakes). Less focused bots
## lapse more often and for longer.
func distracted() -> bool:
	if now >= _next_lapse_check:
		_next_lapse_check = now + rng.randf_range(3.0, 8.0)
		if rng.randf() < (1.0 - p("focus")) * 0.6 + {"easy": 0.12, "normal": 0.05, "hard": 0.02}[level]:
			_lapse_until = now + rng.randf_range(0.4, 1.4) * (1.6 - p("focus"))
	return now < _lapse_until


## Don't think for `s` seconds.
func wait(s: float) -> void:
	_wait = maxf(_wait, s)


# --- buttons -----------------------------------------------------------------------------------------------------------
## A press of a person's length (a quick jab to a firmer press), never shorter than two frames.
func tap(action: String) -> void:
	bots.tap(device, action, int(clampf(rng.randfn(80.0, 18.0), 45.0, 140.0)))


func press(action: String) -> void:
	bots.press(device, action)


func release(action: String) -> void:
	bots.release(device, action)


func held(action: String) -> bool:
	return bots.is_held(device, action)


# --- stick -------------------------------------------------------------------------------------------------------------
## Set the stick right away (no smoothing), x, y in -1..1, y down.
func stick(v: Vector2) -> void:
	_stick = v
	_stick_goal = v
	bots.stick(device, v)


## Steer toward a direction the way a thumb does: the stick turns over a short time instead of snapping, and it
## wobbles a little. Length of `v` is how far it's pushed (0 lets go).
func steer(v: Vector2) -> void:
	_stick_goal = v.limit_length(1.0)


func _update_stick(delta: float) -> void:
	if _stick_goal == Vector2.ZERO and _stick == Vector2.ZERO:
		return
	var turn := clampf(delta * (9.0 / p("speed")), 0.0, 1.0)
	_stick = _stick.lerp(_stick_goal, turn)
	var out := _stick
	if _stick_goal != Vector2.ZERO:
		var w := p("wobble")
		out += Vector2(sin(now * 3.1 + _wobble_phase), cos(now * 2.3 + _wobble_phase * 1.7)) * w * 0.5
		out = out.limit_length(1.0)
	elif _stick.length() < 0.08:
		_stick = Vector2.ZERO
		out = Vector2.ZERO
	bots.stick(device, out)


## Steer toward a world point on the ground (x/z), from a node's position; `cam_basis` turns world directions into
## stick directions when the minigame's controls follow a camera (null: world x is stick x, world z is stick y).
func steer_to(from: Vector3, to: Vector3, cam_basis = null, slow_radius := 0.0) -> float:
	var d := to - from
	d.y = 0.0
	var dist := d.length()
	if dist < 0.001:
		steer(Vector2.ZERO)
		return 0.0
	var dir := d / dist
	var v := Vector2(dir.x, dir.z)
	if cam_basis is Basis:
		var right: Vector3 = cam_basis.x
		var fwd: Vector3 = -cam_basis.z
		right.y = 0.0
		fwd.y = 0.0
		v = Vector2(dir.dot(right.normalized()), -dir.dot(fwd.normalized()))
	var push := 1.0 if slow_radius <= 0.0 else clampf(dist / slow_radius, 0.35, 1.0)
	steer(v.normalized() * push)
	return dist


## A property of the player node, or `def` when the game has none by that name (another game version).
func pget(prop: String, def = null):
	var v = player.get(prop) if is_instance_valid(player) else null
	return def if v == null else v


## The minigame's own node (its script holds the shared state: tiles, the roomba, the duck...).
func minigame() -> Node:
	var m := game.get_node_or_null(^"Minigame") if is_instance_valid(game) else null
	return m.get_child(0) if m and m.get_child_count() > 0 else null


## The other players' nodes in this minigame (anyone with a player_presence other than this bot), live ones only.
func others() -> Array:
	var out := []
	var m := minigame()
	if m == null:
		return out
	for n in m.find_children("*", "", true, false):
		if n == player or not is_instance_valid(n) or n.is_queued_for_deletion():
			continue
		var pp = n.get("player_presence")
		if pp is PlayerPresence and n is Node3D:
			out.append(n)
	return out


## Where this bot's player stands.
func my_pos() -> Vector3:
	return (player as Node3D).global_position if is_instance_valid(player) and player is Node3D else Vector3.ZERO


# --- moving around -------------------------------------------------------------------------------------------------------
## Stick direction for a wanted world direction (x/z) in minigames whose player script turns the stick by
## `scene_rotation` degrees (world = stick rotated by it).
func world_to_stick(dir: Vector3, yaw_deg := 0.0) -> Vector2:
	var d := Vector3(dir.x, 0.0, dir.z)
	if yaw_deg != 0.0:
		d = d.rotated(Vector3.UP, -deg_to_rad(yaw_deg))
	var v := Vector2(d.x, d.z)
	return v.normalized() if v.length() > 0.001 else Vector2.ZERO


## Walk toward a world point; returns the distance left. Slows down inside `slow` metres, as a person lines up.
func go_to(to: Vector3, slow := 1.5) -> float:
	var d := to - my_pos()
	d.y = 0.0
	var dist := d.length()
	if dist < 0.05:
		steer(Vector2.ZERO)
		return dist
	var push := clampf(dist / slow, 0.4, 1.0) if slow > 0.0 else 1.0
	steer(world_to_stick(_unstick(d.normalized()), float(pget("scene_rotation", 0.0))) * push)
	return dist


## Walk along a world direction (length = how far the stick is pushed).
func go_dir(dir: Vector3) -> void:
	var push := minf(Vector3(dir.x, 0.0, dir.z).length(), 1.0)
	if push < 0.01:
		steer(Vector2.ZERO)
		return
	steer(world_to_stick(_unstick(dir.normalized()), float(pget("scene_rotation", 0.0))) * push)


## A direction away from points to avoid (mines, roombas, the hunter...), stronger when close; `radius` is how
## near counts.
func away_from(points: Array, radius: float) -> Vector3:
	var out := Vector3.ZERO
	var me := my_pos()
	for p in points:
		var d: Vector3 = me - (p as Vector3)
		d.y = 0.0
		var l := d.length()
		if l < radius and l > 0.001:
			out += d / l * (1.0 - l / radius)
	return out


# Walls: when the bot has been pushing but not moving, it sidesteps for a moment (left or right, as a person would
# feel along a wall), then tries again.
var _last_pos := Vector3.ZERO
var _stuck_t := 0.0
var _side_until := -1.0
var _side_sign := 1.0

func _unstick(dir: Vector3) -> Vector3:
	var me := my_pos()
	var moved := me.distance_to(_last_pos)
	_last_pos = me
	if now < _side_until:
		return (dir.cross(Vector3.UP) * _side_sign + dir * 0.3).normalized()
	if moved < 0.01:
		_stuck_t += get_physics_delta()
	else:
		_stuck_t = maxf(_stuck_t - get_physics_delta() * 2.0, 0.0)
	if _stuck_t > 0.6:
		_stuck_t = 0.0
		_path_t = -INF                               # caught on something: plan the way again
		_side_sign = -1.0 if rng.randf() < 0.5 else 1.0
		_side_until = now + rng.randf_range(0.4, 0.9)
	return dir


func get_physics_delta() -> float:
	return _dt


## Nearest of `nodes` (Node3D) to this bot, or null; `ok` filters.
func nearest(nodes: Array, ok := Callable()) -> Node3D:
	var best: Node3D = null
	var bd := INF
	var me := my_pos()
	for n in nodes:
		if not is_instance_valid(n) or not (n is Node3D):
			continue
		if ok.is_valid() and not ok.call(n):
			continue
		var d := me.distance_to((n as Node3D).global_position)
		if d < bd:
			bd = d
			best = n
	return best


## Whether this bot's player faces `to` within `deg` degrees (players face where they walk: visuals -Z).
func facing(to: Vector3, deg := 35.0) -> bool:
	var vis = pget("visuals")
	if not vis is Node3D:
		return true
	var fwd: Vector3 = -(vis as Node3D).global_basis.z
	fwd.y = 0.0
	var d := to - my_pos()
	d.y = 0.0
	if d.length() < 0.01 or fwd.length() < 0.01:
		return true
	return rad_to_deg(fwd.normalized().angle_to(d.normalized())) <= deg


# Shoving (Disco Dodge, DVD Roomba, Train Race): a player in reach and in front gets a shove now and then. Bold bots
# shove more; nobody shoves twice in a row without a breather. `bonus` raises the chance (a target near a hole).
var _next_shove := 0.0

func maybe_shove(bonus := 0.0) -> bool:
	if now < _next_shove:
		return false
	var near = pget("players_in_shove_proximity", [])
	if not near is Array or near.is_empty():
		return false
	var target: Node3D = near[0] if near[0] is Node3D else null
	if target == null or not is_instance_valid(target) or not facing(target.global_position, 50.0):
		return false
	_next_shove = now + rng.randf_range(0.6, 1.4)
	if rng.randf() > clampf(0.15 + nerve() * 0.45 + bonus, 0.0, 0.95):
		return false
	bots.get_tree().create_timer(reaction() * 0.5, false).timeout.connect(func() -> void: tap("action_1"))
	_next_shove = now + rng.randf_range(1.2, 2.6)
	return true


# --- debugging -----------------------------------------------------------------------------------------------------------
var _log_next := {}

## A line in the log when PortBots.debug is on, at most once per `every` seconds per key.
func dbg(msg: String, key := "", every := 1.0) -> void:
	if not bots or not bots.debug:
		return
	if key != "":
		if now < float(_log_next.get(key, -1.0)):
			return
		_log_next[key] = now + every
	print("[port] bot %d %.1f: %s" % [device - 40 + 1, now, msg])


# --- finding the way (rooms, furniture) -----------------------------------------------------------------------------------
var _path := PackedVector3Array()
var _path_goal := Vector3.INF
var _path_t := -INF

## Points the walk map must cover (override: furniture, items...). Default: where the players are.
func nav_points() -> Array:
	var pts := [my_pos()]
	for o in others():
		pts.append(o.global_position)
	return pts


## Walk to `target` around walls and furniture (PortBots' walk map); returns the straight distance left.
## Re-plans every 1.5 s or when the target has moved, like a person glancing at the room again; between plans it
## heads for the furthest point of the route it can walk straight to.
var _wp := 0
var _best_left := INF
var _progress_t := 0.0
var _last_nav_call := -INF
var _stuck_from := Vector3.INF
var _last_stuck_at := Vector3.INF
var _stuck_count := 0
var _no_way_logged := false

## False when the last nav_to found no way on the walk map to its goal (so the caller can pick another goal).
func nav_ok() -> bool:
	return bots.nav_for(self) == null or not _path.is_empty()


func nav_to(target: Vector3, slow := 1.2) -> float:
	var nav = bots.nav_for(self)
	if nav == null:
		return go_to(target, slow)
	var me := my_pos()
	if _path.is_empty() or now - _path_t > 1.5 or _path_goal.distance_to(target) > 1.5:
		if _path_goal.distance_to(target) > 1.5:
			_best_left = INF                         # a new goal: progress counts afresh
			_progress_t = now
		_path = nav.path(me, target)
		_path_t = now
		_path_goal = target
		_wp = nav.furthest_clear(me, _path, 0) if not _path.is_empty() else 0
	var left := Vector2(target.x - me.x, target.z - me.z).length()
	if _path.is_empty():
		if not _no_way_logged:
			_no_way_logged = true
			dbg("no way found on the walk map to %s" % target)
		# close by: straight there; far with no way known: don't walk into the wall in between
		if left < 4.0:
			return go_to(target, slow)
		steer(Vector2.ZERO)
		return left
	# Stuck against something the map doesn't have: only time spent actually walking the route counts (a pause -
	# waiting, crouching, hiding, standing in a nook - starts the clock afresh), the bot must stay on one spot
	# (moving at all, even sideways or being shoved, isn't stuck), and a player in the way isn't a wall.
	if now - _last_nav_call > 0.3 or left < _best_left - 0.5 or me.distance_to(_stuck_from) > 1.0:
		_best_left = minf(left, _best_left) if now - _last_nav_call <= 0.3 else left
		_progress_t = now
		_stuck_from = me
	elif now - _progress_t > 5.0 and left > 1.5:
		var ahead := (_path[_wp] - me)
		ahead.y = 0.0
		var spot: Vector3 = me + ahead.normalized() * (float(nav.body_radius) + 0.5)
		var person_there := false
		for o in others():
			if o.global_position.distance_to(spot) < float(nav.body_radius) * 2.5:
				person_there = true
		if not person_there:
			# stuck again near the same place: block a bigger patch each time
			if me.distance_to(_last_stuck_at) < 3.0:
				_stuck_count += 1
			else:
				_stuck_count = 1
			_last_stuck_at = me
			var r: float = float(nav.body_radius) * (0.8 + 0.6 * (_stuck_count - 1))
			nav.block(spot, r)
			dbg("stuck near %s (%d): marked %s blocked (%.1f m), re-planning" % [me, _stuck_count, spot, r])
		_progress_t = now
		_stuck_from = me
		_best_left = left
		_path = PackedVector3Array()
		_last_nav_call = now
		return left
	_last_nav_call = now
	if Vector2(_path[_wp].x - me.x, _path[_wp].z - me.z).length() < 0.6 and _wp < _path.size() - 1:
		_wp = nav.furthest_clear(me, _path, _wp + 1)
	if _wp >= _path.size() - 1:
		go_to(_path[_path.size() - 1], slow)
	else:
		go_to(_path[_wp], 0.0)
	return left


## Where an Area3D really is: the middle of its collision shapes (an area's own origin can be metres away).
func area_center(area: Node) -> Vector3:
	if not area is Node3D:
		return my_pos()
	var sum := Vector3.ZERO
	var n := 0
	for c in area.get_children():
		if c is CollisionShape3D:
			sum += (c as CollisionShape3D).global_position
			n += 1
	return sum / float(n) if n > 0 else (area as Node3D).global_position


## Spots on the floor inside an Area3D's box shapes (1 m apart), for "get anywhere into this zone".
func area_spots(area: Node) -> Array:
	var out := []
	if not area is Node:
		return out
	for c in area.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
			var cs := c as CollisionShape3D
			var size: Vector3 = (cs.shape as BoxShape3D).size
			for ix in range(-int(size.x / 2.0), int(size.x / 2.0) + 1):
				for iz in range(-int(size.z / 2.0), int(size.z / 2.0) + 1):
					var p := cs.global_transform * Vector3(ix, 0.0, iz)
					p.y = my_pos().y
					out.append(p)
	if out.is_empty():
		# another shape (a desk, a cabinet): spots in rings around it - the floor next to it is where a person stands
		var c := area_center(area)
		out.append(c)
		for r in [1.0, 1.8, 2.6]:
			for k in 8:
				var p: Vector3 = c + Vector3(r, 0.0, 0.0).rotated(Vector3.UP, TAU * k / 8.0)
				p.y = my_pos().y
				out.append(p)
	return out


## Walk into a zone (finish line...): to whichever spot inside it is reachable by the shortest route, re-chosen
## every few seconds. Falls back to the zone's middle.
var _zone_goal := Vector3.INF
var _zone_t := -INF

func nav_into(area: Node, slow := 0.0) -> float:
	var nav = bots.nav_for(self)
	if nav == null:
		return go_to(area_center(area), slow)
	if _zone_goal == Vector3.INF or now - _zone_t > 3.0:
		_zone_t = now
		_zone_goal = nav.best_reachable(my_pos(), area_spots(area))
		dbg("zone goal %s" % _zone_goal, "zg", 3.0)
	if _zone_goal == Vector3.INF:
		return nav_to(area_center(area), slow)
	var left := nav_to(_zone_goal, slow)
	if left < 1.2:
		# at the edge of the zone (its inside may not be on the map): walk straight on in
		var into := area_center(area) - my_pos()
		into.y = 0.0
		go_dir(into.normalized())
	return left
