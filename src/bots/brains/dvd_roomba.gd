## Bot brain: DVD roomba (lethal rebound) - original code, GPL-3.0-or-later.
## Bladed roombas bounce around the room in straight diagonal lines, more of them over time; touching one is death.
## The bot looks at where each roomba is heading, tries a handful of directions and takes the one that keeps it
## furthest from where the roombas will be in a moment, leaning toward the middle of the room (corners are traps).
## It re-plans at a person's pace, not every frame, and shoves anyone who wanders into reach.
extends "res://port/bots/brain.gd"

var _center := Vector3.ZERO
var _plan := Vector3.ZERO
var _next_plan := 0.0
var shoves := 0
var _alive_t := 0.0


func started() -> void:
	var sum := Vector3.ZERO
	var n := 0
	for o in others():
		sum += o.global_position
		n += 1
	sum += my_pos()
	_center = sum / float(n + 1)


func _roombas() -> Array:
	var out := []
	var m := minigame()
	var parent = m.get("roomba_parent_node") if m else null
	if parent is Node:
		for r in parent.get_children():
			if r is CharacterBody3D and is_instance_valid(r):
				out.append(r)
	return out


## How close the roombas come to a point `p` over the next ~0.8 s (smaller is worse).
func _danger_clearance(p: Vector3, roombas: Array) -> float:
	var worst := INF
	for r in roombas:
		var dir: Vector3 = r.get("direction") if r.get("direction") is Vector3 else Vector3.ZERO
		var v: Vector3 = dir * float(r.get("speed") if r.get("speed") != null else 10.0) \
				* float(r.get("warmup") if r.get("warmup") != null else 1.0)
		if r.get("in_setup"):
			var to_mid: Vector3 = -r.global_position
			to_mid.y = 0.0
			v = to_mid.normalized() * float(r.get("warmup_speed") if r.get("warmup_speed") != null else 6.0)
		elif not r.get("active"):
			v = Vector3.ZERO
		for i in 5:
			var t := i * 0.2
			var rp: Vector3 = r.global_position + v * t
			var d := Vector2(p.x - rp.x, p.z - rp.z).length()
			worst = minf(worst, d + t * 1.5)   # later is less certain
	return worst


func think(delta: float) -> void:
	if not pget("active", false) or pget("shoved", false) or pget("shoving", false):
		steer(Vector2.ZERO)
		return
	_alive_t += delta
	if now >= _next_plan:
		_next_plan = now + reaction() * 0.6 + rng.randf_range(0.0, 0.12)
		var roombas := _roombas()
		var me := my_pos()
		var best := Vector3.ZERO
		var best_score := -INF
		var speed: float = float(pget("speed", 4.0))
		for i in 13:
			var dir := Vector3.ZERO
			if i > 0:
				var a := (i - 1) * TAU / 12.0 + rng.randf_range(-0.15, 0.15)
				dir = Vector3(cos(a), 0.0, sin(a))
			var p := me + dir * speed * 0.6
			var score := minf(_danger_clearance(p, roombas), 8.0) * 1.5
			score -= maxf(p.distance_to(_center) - 4.0, 0.0) * 0.08        # the middle has room to dodge
			score += dir.dot(_plan) * 0.3                  # people don't zig-zag for nothing
			if score > best_score:
				best_score = score
				best = dir
		# an inattentive moment: keeps going the old way
		if not distracted():
			_plan = best
		var nd := INF
		for r in roombas:
			nd = minf(nd, me.distance_to(r.global_position))
		dbg("%d roombas, nearest %.1f m, clearance %.1f, me %s" % [roombas.size(), nd, best_score, me], "plan", 0.5)
	go_dir(_plan)
	if maybe_shove():
		shoves += 1


func summary() -> String:
	return "alive %.0f s, %d shoves" % [_alive_t, shoves]
