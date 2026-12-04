## Bot navigation grid - original code, GPL-3.0-or-later. Part of PortBots (src/bots/bots.gd).
##
## Minigames with rooms and furniture (Knife at the Office, Manufacture Gun) have no navigation mesh, and walking
## straight at a target runs a bot into walls. Once per minigame this samples the floor on a grid with the physics
## engine (is there floor under the point, and is there room for a body at knee and chest height), keeps the walkable
## cells in an AStarGrid2D and answers "how do I get from here to there". Paths are smoothed: a waypoint is skipped
## when the way past it is clear, so bots cut corners like people instead of walking cell by cell.
## (A PC bot mod for this game builds a similar grid; this one is written from scratch.)
extends RefCounted

const CELL := 0.5
const PAD := 6.0
const MIN_EXTENT := 20.0
const LIFT := 0.35                  # the rounded bottom of a body slides over bumps lower than this

# the players' own body (read from their collision shape in build(); these are fallbacks)
var body_radius := 0.5
var body_height := 2.0
var body_center := 1.0              # height of the body's middle above its feet
var _probe: Shape3D

var origin := Vector3.ZERO          # world position of cell (0, 0)
var floor_y := 0.0
var astar := AStarGrid2D.new()
var space: PhysicsDirectSpaceState3D
var exclude: Array[RID] = []
var mask := 1
var walkable_count := 0
var reason := {}                    # cell -> 0 walkable, 1 no floor, 2 body doesn't fit (for the debug picture)
var _comp := {}                     # cell -> number of its connected patch of floor (built when first needed)
var _comp_dirty := true


## Build over the area around `points` (Vector3s), for bodies on collision mask `body_mask`, ignoring `skip_rids`
## (the players themselves).
func build(world: World3D, points: Array, body_mask: int, skip_rids: Array[RID], floor_height: float,
		body: Node3D = null) -> void:
	space = world.direct_space_state
	_read_body(body)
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
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _probe
	q.collision_mask = mask
	q.exclude = exclude
	q.collide_with_areas = false
	for x in cells.x:
		for z in cells.y:
			var c := cell_center(Vector2i(x, z))
			var ground := _floor_at(c)
			var ok := not is_nan(ground)
			reason[Vector2i(x, z)] = 1 if not ok else 0
			if ok:
				c.y = ground                         # slopes and steps: check for room above the floor here
				q.transform = Transform3D(Basis.IDENTITY, c + Vector3.UP * (body_center + LIFT * 0.5))
				if not space.intersect_shape(q, 1).is_empty():
					ok = false
					reason[Vector2i(x, z)] = 2
			astar.set_point_solid(Vector2i(x, z), not ok)
			if ok:
				walkable_count += 1


## The players' body: the first enabled capsule (or cylinder / sphere) right under the player node. The probe is that
## body, a little slimmer, raised by LIFT so bumps the rounded bottom slides over don't count.
func _read_body(body: Node3D) -> void:
	if body:
		for c in body.get_children():
			if not c is CollisionShape3D or (c as CollisionShape3D).disabled:
				continue
			var sh: Shape3D = (c as CollisionShape3D).shape
			var y: float = (c as CollisionShape3D).position.y
			if sh is CapsuleShape3D:
				body_radius = (sh as CapsuleShape3D).radius
				body_height = (sh as CapsuleShape3D).height
			elif sh is CylinderShape3D:
				body_radius = (sh as CylinderShape3D).radius
				body_height = (sh as CylinderShape3D).height
			elif sh is SphereShape3D:
				body_radius = (sh as SphereShape3D).radius
				body_height = body_radius * 2.0
			else:
				continue
			body_center = y
			break
	var cap := CapsuleShape3D.new()
	cap.radius = body_radius
	cap.height = maxf(body_height - LIFT, cap.radius * 2.0 + 0.01)
	_probe = cap


## Height of walkable floor under `c` within a few metres of the start height (slopes, ramps), or NAN.
func _floor_at(c: Vector3) -> float:
	var rq := PhysicsRayQueryParameters3D.create(c + Vector3.UP * 2.0, c + Vector3.DOWN * 3.0, mask, exclude)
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
func nearest_walkable(p: Vector3, rings := 10) -> Vector2i:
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


## Like nearest_walkable(), but only cells of patch `patch` (the one the bot stands on).
func nearest_walkable_in(p: Vector3, patch: int, rings := 10) -> Vector2i:
	var c := cell_of(p)
	if walkable(c) and patch_of(c) == patch:
		return c
	var best := Vector2i(-1, -1)
	var bd := INF
	for r in range(1, rings + 1):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var n := c + Vector2i(dx, dz)
				if walkable(n) and patch_of(n) == patch:
					var d := cell_center(n).distance_squared_to(Vector3(p.x, origin.y, p.z))
					if d < bd:
						bd = d
						best = n
		if best.x >= 0:
			return best
	return best


## The route from `from` to `to` as cell centres (the last one is `to` itself when it's walkable); empty when there
## is no way. Followed with furthest_clear(), which skips ahead to the furthest point still in the clear.
func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var a := nearest_walkable(from)
	var b := nearest_walkable_in(to, patch_of(a)) if a.x >= 0 else Vector2i(-1, -1)
	var out := PackedVector3Array()
	if a.x < 0 or b.x < 0:
		return out
	var cells := astar.get_id_path(a, b, false)
	if cells.is_empty():
		# can't get there: as close as possible, but only when that's near it (else it would end against a wall)
		cells = astar.get_id_path(a, b, true)
		if cells.is_empty() or Vector2(cells[cells.size() - 1] - b).length() * CELL > 4.0:
			return out
	for c in cells:
		out.append(cell_center(c))
	if out.size() > 0 and walkable(cell_of(to)):
		out[out.size() - 1] = Vector3(to.x, origin.y, to.z)
	return out


## Of `goals` (world points; any will do, e.g. spots inside a finish zone), the one reachable by the shortest
## route from `from`; Vector3.INF when none is. Tries the nearest few by straight distance.
func best_reachable(from: Vector3, goals: Array, tries := 12) -> Vector3:
	var a := nearest_walkable(from)
	if a.x < 0:
		return Vector3.INF
	# a goal on a cell without floor on the map (a drop, a vehicle floor) counts by the walkable cell next to it
	var cands := []
	var seen := {}
	var mine := patch_of(a)
	for g in goals:
		var c := nearest_walkable_in(g, mine, 6)
		if c.x >= 0 and not seen.has(c):
			seen[c] = true
			cands.append(c)
	cands.sort_custom(func(x, y) -> bool:
		return cell_center(x).distance_squared_to(from) < cell_center(y).distance_squared_to(from))
	var best := Vector3.INF
	var best_len := INF
	for c in cands.slice(0, tries):
		var route := astar.get_id_path(a, c, false)
		if route.is_empty():
			continue
		if route.size() < best_len:
			best_len = route.size()
			best = cell_center(c)
	return best


## Of route points `pts` from index `first` on (looking at most `window` ahead), the furthest one a body can walk
## to in a straight line from `from` - the next point to head for. A person cuts corners the same way.
func furthest_clear(from: Vector3, pts: PackedVector3Array, first: int, window := 24) -> int:
	var last := mini(pts.size() - 1, first + window)
	for j in range(last, first, -1):
		if clear(from, pts[j]):
			return j
	return mini(first, pts.size() - 1)


## Whether a body fits along the straight line from `a` to `b` (two rays, one each side, at knee height).
func clear(a: Vector3, b: Vector3) -> bool:
	var d := b - a
	d.y = 0.0
	if d.length() < 0.01:
		return true
	var ya := _floor_at(a)
	var yb := _floor_at(b)
	if is_nan(ya) or is_nan(yb) or absf(ya - yb) > 1.0:
		return false                                 # height changes: follow the cells
	a.y = ya
	b.y = yb
	# sweep the body along the way
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _probe
	q.collision_mask = mask
	q.exclude = exclude
	q.collide_with_areas = false
	q.transform = Transform3D(Basis.IDENTITY, a + Vector3.UP * (body_center + LIFT * 0.5))
	q.motion = (b - a)
	var r := space.cast_motion(q)
	return not r.is_empty() and r[0] >= 1.0


## Mark the cells around `p` as blocked (something there the probes missed: a bot kept bumping into it).
func block(p: Vector3, radius := 0.6) -> void:
	var r := int(ceil(radius / CELL))
	var c := cell_of(p)
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			var n := c + Vector2i(dx, dz)
			if astar.is_in_boundsv(n) and Vector2(dx, dz).length() * CELL <= radius + 0.01:
				astar.set_point_solid(n, true)
	_comp_dirty = true


## Which connected patch of floor a cell belongs to (-1 for none). Small pockets of floor shut in by furniture are
## patches of their own, so a goal is only worth trying when it's in the same patch as the bot.
func patch_of(c: Vector2i) -> int:
	if _comp_dirty:
		_comp_dirty = false
		_comp.clear()
		var size := astar.region.size
		var next := 0
		for x in size.x:
			for z in size.y:
				var start := Vector2i(x, z)
				if _comp.has(start) or not walkable(start):
					continue
				var stack: Array[Vector2i] = [start]
				_comp[start] = next
				while not stack.is_empty():
					var cur: Vector2i = stack.pop_back()
					for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var n: Vector2i = cur + d
						if not _comp.has(n) and walkable(n):
							_comp[n] = next
							stack.append(n)
				next += 1
	return int(_comp.get(c, -1))


## A picture of the map for debugging: white walkable, red no floor, dark body doesn't fit, blue marks.
func save_picture(path: String, marks: Array) -> void:
	var size := astar.region.size
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	for x in size.x:
		for z in size.y:
			var r: int = reason.get(Vector2i(x, z), 0)
			var col := Color.WHITE if r == 0 else (Color(0.8, 0.2, 0.2) if r == 1 else Color(0.15, 0.15, 0.15))
			if astar.is_point_solid(Vector2i(x, z)) and r == 0:
				col = Color.ORANGE                       # blocked later (a bot got stuck there)
			img.set_pixel(x, z, col)
	for m in marks:
		var c := cell_of(m)
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var n := c + Vector2i(dx, dz)
				if astar.is_in_boundsv(n):
					img.set_pixel(n.x, n.y, Color(0.1, 0.3, 1.0))
	img.save_png(path)
