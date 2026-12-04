## Bot navigation grid - original code, GPL-3.0-or-later. Part of PortBots (src/bots/bots.gd).
##
## Minigames with rooms and furniture (Knife at the Office, Manufacture Gun) have no navigation mesh, and walking
## straight at a target runs a bot into walls. Once per minigame this samples the floor on a grid with the physics
## engine (is there floor under the point, and is there room for a body at knee and chest height), keeps the walkable
## cells in an AStarGrid2D and answers "how do I get from here to there". Paths are smoothed: a waypoint is skipped
## when the way past it is clear, so bots cut corners like people instead of walking cell by cell.
## (A PC bot mod for this game builds a similar grid; this one is written from scratch.)
extends RefCounted

const CELL := 1.0
const PAD := 6.0
const MIN_EXTENT := 20.0
const BODY_RADIUS := 0.42
const PROBE_HEIGHTS := [0.55, 1.25]

var origin := Vector3.ZERO          # world position of cell (0, 0)
var floor_y := 0.0
var astar := AStarGrid2D.new()
var space: PhysicsDirectSpaceState3D
var exclude: Array[RID] = []
var mask := 1
var walkable_count := 0


## Build over the area around `points` (Vector3s), for bodies on collision mask `body_mask`, ignoring `skip_rids`
## (the players themselves).
func build(world: World3D, points: Array, body_mask: int, skip_rids: Array[RID], floor_height: float) -> void:
	space = world.direct_space_state
	mask = body_mask
	exclude = skip_rids
	floor_y = floor_height
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in points:
		lo = lo.min(Vector2(p.x, p.z))
		hi = hi.max(Vector2(p.x, p.z))
	var mid := (lo + hi) * 0.5
	var half := ((hi - lo) * 0.5 + Vector2(PAD, PAD)).max(Vector2(MIN_EXTENT, MIN_EXTENT) * 0.5)
	lo = mid - half
	var cells := Vector2i(ceili(half.x * 2.0 / CELL), ceili(half.y * 2.0 / CELL))
	origin = Vector3(lo.x, floor_y, lo.y)
	astar.region = Rect2i(Vector2i.ZERO, cells)
	astar.cell_size = Vector2(CELL, CELL)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	var shape := SphereShape3D.new()
	shape.radius = BODY_RADIUS
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = mask
	q.exclude = exclude
	q.collide_with_areas = false
	for x in cells.x:
		for z in cells.y:
			var c := cell_center(Vector2i(x, z))
			var ground := _floor_at(c)
			var ok := not is_nan(ground)
			if ok:
				c.y = ground                         # slopes and steps: check for room above the floor here
				for h in PROBE_HEIGHTS:
					q.transform = Transform3D(Basis.IDENTITY, c + Vector3.UP * h)
					if not space.intersect_shape(q, 1).is_empty():
						ok = false
						break
			astar.set_point_solid(Vector2i(x, z), not ok)
			if ok:
				walkable_count += 1


## Height of walkable floor under `c` within a few metres of the start height (slopes, ramps), or NAN.
func _floor_at(c: Vector3) -> float:
	var rq := PhysicsRayQueryParameters3D.create(c + Vector3.UP * 3.0, c + Vector3.DOWN * 3.0, mask, exclude)
	rq.collide_with_areas = false
	var hit := space.intersect_ray(rq)
	if hit.is_empty():
		return NAN
	if (hit.normal as Vector3).y < 0.6:
		return NAN                                   # a wall or a steep face, not floor
	return (hit.position as Vector3).y


func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori((p.x - origin.x) / CELL), floori((p.z - origin.z) / CELL))


func cell_center(c: Vector2i) -> Vector3:
	return origin + Vector3((c.x + 0.5) * CELL, 0.0, (c.y + 0.5) * CELL)


func walkable(c: Vector2i) -> bool:
	return astar.is_in_boundsv(c) and not astar.is_point_solid(c)


## The walkable cell nearest to `p` (searching outward a few rings), or (-1, -1).
func nearest_walkable(p: Vector3, rings := 4) -> Vector2i:
	var c := cell_of(p)
	if walkable(c):
		return c
	var best := Vector2i(-1, -1)
	var bd := INF
	for r in range(1, rings + 1):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var n := c + Vector2i(dx, dz)
				if walkable(n):
					var d := cell_center(n).distance_squared_to(Vector3(p.x, origin.y, p.z))
					if d < bd:
						bd = d
						best = n
		if best.x >= 0:
			return best
	return best


## Waypoints (world, at floor height) from `from` to `to`, smoothed; empty when there is no way.
func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var a := nearest_walkable(from)
	var b := nearest_walkable(to)
	var out := PackedVector3Array()
	if a.x < 0 or b.x < 0:
		return out
	var cells := astar.get_id_path(a, b, true)
	if cells.is_empty():
		return out
	var pts: Array[Vector3] = []
	for c in cells:
		pts.append(cell_center(c))
	pts[pts.size() - 1] = Vector3(to.x, origin.y, to.z) if walkable(cell_of(to)) else pts[pts.size() - 1]
	# string-pulling: from each kept point, jump to the furthest point still in clear view
	var i := 0
	var here := Vector3(from.x, origin.y, from.z)
	while i < pts.size():
		var j := pts.size() - 1
		while j > i and not clear(here, pts[j]):
			j -= 1
		out.append(pts[j])
		here = pts[j]
		i = j + 1
	return out


## Whether a body fits along the straight line from `a` to `b` (two rays, one each side, at knee height).
func clear(a: Vector3, b: Vector3) -> bool:
	var d := b - a
	d.y = 0.0
	if d.length() < 0.01:
		return true
	var side := d.normalized().cross(Vector3.UP) * (BODY_RADIUS * 0.9)
	var ya := _floor_at(a)
	var yb := _floor_at(b)
	if is_nan(ya) or is_nan(yb) or absf(ya - yb) > 1.0:
		return false                                 # height changes: follow the cells
	a.y = ya
	b.y = yb
	for off in [side, -side]:
		var rq := PhysicsRayQueryParameters3D.create(a + off + Vector3.UP * 0.6, b + off + Vector3.UP * 0.6, mask, exclude)
		rq.collide_with_areas = false
		if not space.intersect_ray(rq).is_empty():
			return false
	return true
