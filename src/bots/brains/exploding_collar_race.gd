## Bot brain: exploding collar race - original code, GPL-3.0-or-later.
## A field of hidden mines between the start and the finish, a harvester grinding up from behind. Standing near a mine
## for a second sets it off, and a blast hurts everyone near it. The collar light's colour says how near the closest
## mine is; holding action_1 (standing still, radio up) sends out a sonar ring, and every mine it reaches flashes red
## at its spot for everyone to see. The bot walks toward the finish on its own line, apart from the others; when the
## collar warns about a mine it hasn't seen, it decides whether to stop and ping, remembers every mine it sees flash
## (its own pings and other players') and walks around them. Bolder bots ping less and push on; everyone pings less
## with the harvester close behind.
extends "res://port/bots/brain.gd"

var _known := {}                 # mine -> position, mines this bot saw ping
var _sonar_until := -1.0
var _sonar_r := 0.0
var _lane := 0.0                 # preferred x, so bots don't all walk one line
var _lane_t := 0.0
var pings := 0
var _best_z := INF
var _ignored := {}              # warnings it decided to push through
var _start_z := 0.0


func started() -> void:
	_lane = [-5.5, -1.8, 1.8, 5.5][(device - 40) % 4] + rng.randf_range(-0.8, 0.8)   # each bot its own line
	# and its own start: a blast hurts everyone within ~5 m, and the field is too narrow to be that far apart side by
	# side, so they spread out front to back too
	wait(((device - 40) % 4) * rng.randf_range(0.9, 1.6))
	_start_z = my_pos().z


func _mines() -> Array:
	var m := minigame()
	var parent = m.get("mines_node_parent") if m else null
	return parent.get_children() if parent is Node else []


## Mines whose red ping light is on (the game's own "pinging" flag), within what a person would notice on screen;
## a distracted bot misses far ones.
func _watch_pings(me: Vector3) -> void:
	var sight := 14.0 if distracted() else 30.0
	for mine in _mines():
		if is_instance_valid(mine) and not _known.has(mine) and mine.get("pinging") == true 				and me.distance_to(mine.global_position) < sight:
			_known[mine] = mine.global_position
			dbg("saw a mine flash %.1f m away" % me.distance_to(mine.global_position))


func _finish() -> Vector3:
	var m := minigame()
	var area = m.get("finish_area") if m else null
	return area_center(area) if area is Node3D else Vector3(0, 0, -95)


func _harvester_gap() -> float:
	var m := minigame()
	var h = m.get("harvester") if m else null
	if h is Node3D and h.get("active"):
		return absf((h as Node3D).global_position.z - my_pos().z)
	return 99.0


func think(delta: float) -> void:
	if not pget("active", false):
		steer(Vector2.ZERO)
		if held("action_1"):
			release("action_1")
		return
	var me := my_pos()
	_best_z = minf(_best_z, me.z)
	# any mine flashing red right now (anyone's sonar reached it) is seen by everyone: remember where it is
	_watch_pings(me)
	# sonar in progress: the ring grows (0.5 per second up to 4 m); mines inside it ping and are remembered
	if _sonar_until >= 0.0:
		steer(Vector2.ZERO)
		_sonar_r = minf(_sonar_r + delta * 0.5 * 4.0, 4.0)
		if now >= _sonar_until:
			_sonar_until = -1.0
			release("action_1")
			wait(reaction() * 0.5)                       # looking at what pinged
		return
	# the collar light says how near the closest mine is (not where). A close warning from a mine the bot hasn't
	# seen makes it decide, once per mine, whether to stop and ping.
	var near = pget("in_mine_proximity", [])
	var closest_unknown := INF
	var fresh := false
	if near is Array:
		for mine in near:
			if not is_instance_valid(mine) or _known.has(mine):
				continue
			var d := me.distance_to(mine.global_position)
			closest_unknown = minf(closest_unknown, d)
			if d < 2.8 and not _ignored.has(mine):
				fresh = true
				_ignored[mine] = true
	var detonating = pget("in_mine_detonation", [])
	var urgent: bool = detonating is Array and not detonating.is_empty()
	if fresh and not urgent:
		var hurry := clampf(1.0 - _harvester_gap() / 12.0, 0.0, 1.0)
		var skip := clampf(nerve() * 0.4 + hurry * 0.6 + (0.25 if distracted() else 0.0), 0.0, 0.9)
		if rng.randf() > skip:
			press("action_1")
			pings += 1
			_sonar_r = 0.0
			# the ring grows 2 m a second: hold until it has passed the mine the collar warned about
			_sonar_until = now + clampf(closest_unknown / 2.0 + rng.randf_range(0.25, 0.7) * (1.2 - nerve()), 0.8, 2.1)
			dbg("ping (unknown mine %.1f m)" % closest_unknown)
			return
	# walk: try a fan of directions, forward is good, passing close to a known mine is bad
	_lane_t -= delta
	if _lane_t <= 0.0:
		_lane_t = rng.randf_range(2.0, 5.0)
		_lane = clampf(_lane + rng.randf_range(-1.2, 1.2), -6.5, 6.5)
	var fwd := _finish() - me
	fwd.y = 0.0
	fwd = fwd.normalized()
	var mines_pos := _known.values()
	var best := fwd
	var best_score := -INF
	var spread := 100.0 if not urgent else 180.0
	for i in 11:
		var a := deg_to_rad(lerpf(-spread, spread, i / 10.0))
		var dir := fwd.rotated(Vector3.UP, a)
		var score := dir.dot(fwd)
		if urgent:
			score = -dir.dot(fwd) * 0.5              # flashing: back the way we came
		for step in [0.7, 1.4]:
			var p: Vector3 = me + dir * step
			for mp in mines_pos:
				var c := Vector2(p.x - mp.x, p.z - mp.z).length()
				if c < 1.8:
					score -= (1.8 - c) * 3.0
			if p.x > 7.0 or p.x < -7.0:
				score -= 2.0
		score -= absf((me + dir).x - _lane) * 0.03
		for o in others():
			if o.get("active") == true:
				var od := Vector2((me + dir).x - o.global_position.x, (me + dir).z - o.global_position.z).length()
				if od < 6.0:
					score -= (6.0 - od) * 0.6
		if score > best_score:
			best_score = score
			best = dir
	dbg("walk z=%.0f known=%d warn=%.1f" % [me.z, mines_pos.size(), closest_unknown], "walk", 2.0)
	go_dir(best)


func summary() -> String:
	var went := absf(_start_z - _best_z) if _best_z < INF else 0.0
	return "%d pings, %.0f m%s" % [pings, went, ", finished" if went > 80.0 else ("" if pget("active", false) else ", out")]
