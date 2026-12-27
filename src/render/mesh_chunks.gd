## Mesh chunks - original code, GPL-3.0-or-later.
##
## The Mobile renderer lights each mesh with at most 8 omni and 8 spot lights, the ones nearest the mesh's centre
## (scaled by range x energy). A floor or wall mesh spanning a whole level is reached by many more: in Knife at the
## Office the floor, walls and baseboards (66 x 66 m) are each reached by all 22 ceiling lights, so rooms away from
## the middle got none of theirs and went dark on phones while the props in them (small meshes, near their lights)
## stayed bright. Forward+ (PC) has no such limit.
##
## This cuts such a mesh into square pieces (triangles are clipped at the piece borders, with positions, normals,
## tangents, colours and UVs interpolated), so each piece gets the 8 lights nearest to it. The pieces are children
## of the original MeshInstance3D (same transform, materials, layers and shadow settings) and the original draws an
## empty mesh, so its own children and every reference to the node stay as they were. Pieces are cached per mesh.
## The game may change the original's render layers later (the office adds each player's fog-of-war layer to the
## floor during play, and the fog cameras see only those): sync_layers() keeps the pieces' layers the same.
extends RefCounted

const PIECE := 12.0          # metres; ceiling lights in the office are 10-17 m apart with a 20 m range
const LIGHT_LIMIT := 8       # the Mobile renderer's omni lights per mesh, and spot lights per mesh
const MAX_PIECES := 64       # a larger mesh gets larger pieces (each piece costs draw and light-pairing time)
const MIN_SIZE := 24.0       # only meshes at least this long on the ground plan
const MAX_TRIANGLES := 20000 # leave big detailed meshes alone (cost at load)

static var _cache := {}      # mesh instance id -> Array[ArrayMesh] (one per piece) and their offsets


## Whether `mi` is worth cutting: a plain static triangle mesh, long on the ground plan.
static func wants(mi: MeshInstance3D) -> bool:
	var m := mi.mesh as ArrayMesh
	if m == null or mi.has_meta(&"port_light_piece") or mi.skin != null or m.get_blend_shape_count() > 0:
		return false
	var box := m.get_aabb()
	if maxf(box.size.x, box.size.z) < MIN_SIZE:
		return false
	var tris := 0
	for s in m.get_surface_count():
		if m.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			return false
		var fmt := m.surface_get_format(s)
		if fmt & (Mesh.ARRAY_FORMAT_BONES | Mesh.ARRAY_FORMAT_WEIGHTS | Mesh.ARRAY_FORMAT_CUSTOM0 |
				Mesh.ARRAY_FORMAT_CUSTOM1 | Mesh.ARRAY_FORMAT_CUSTOM2 | Mesh.ARRAY_FORMAT_CUSTOM3):
			return false
		var a := m.surface_get_arrays(s)
		var idx = a[Mesh.ARRAY_INDEX]
		tris += (idx.size() if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return tris > 0 and tris <= MAX_TRIANGLES


## Cut `mi` into pieces; returns how many pieces it got (0: left as it was).
static func apply(mi: MeshInstance3D) -> int:
	var m := mi.mesh as ArrayMesh
	var pieces: Array = _cache.get(m.get_instance_id(), [])
	if pieces.is_empty():
		pieces = _cut(m)
		_cache[m.get_instance_id()] = pieces
	if pieces.size() <= 1:
		return 0
	var overrides := []
	for s in m.get_surface_count():
		overrides.append(mi.get_surface_override_material(s))
	for piece in pieces:
		var pm: ArrayMesh = piece["mesh"]
		var child := MeshInstance3D.new()
		child.name = "PortLightPiece"
		child.set_meta(&"port_light_piece", true)   # found by this (Godot renames same-named siblings)
		child.mesh = pm
		child.layers = mi.layers
		child.cast_shadow = mi.cast_shadow
		child.gi_mode = mi.gi_mode
		child.material_override = mi.material_override
		child.material_overlay = mi.material_overlay
		child.transparency = mi.transparency
		child.visibility_range_begin = mi.visibility_range_begin
		child.visibility_range_end = mi.visibility_range_end
		child.lod_bias = mi.lod_bias
		var src: Array = piece["surfaces"]      # piece surface -> original surface index
		for i in src.size():
			var o = overrides[src[i]]
			if o != null:
				child.set_surface_override_material(i, o)
		mi.add_child(child, true, Node.INTERNAL_MODE_BACK)
	mi.mesh = ArrayMesh.new()                   # the original now draws nothing; the pieces draw it
	return pieces.size()


## Copy the original's render layers (changed during play) onto its pieces. The renderer picks each mesh's lights
## (cull masks included) when it enters the scene, not when its layers change, so a changed piece is hidden for one
## frame and shown again (the second step happens on the next call) to have its lights picked again.
static func sync_layers(mi: MeshInstance3D) -> void:
	# Called every frame: the pieces are looked at only when the layers changed, and until all are shown again.
	if not mi.has_meta(&"port_reshow") and mi.get_meta(&"port_synced_layers", -1) == mi.layers:
		return
	mi.set_meta(&"port_synced_layers", mi.layers)
	var pending := false
	for c in mi.get_children(true):
		if not (c is MeshInstance3D and c.has_meta(&"port_light_piece")):
			continue
		var piece := c as MeshInstance3D
		if piece.layers != mi.layers:
			piece.layers = mi.layers
			piece.visible = false
			piece.set_meta(&"port_reshow", true)
			pending = true
		elif piece.has_meta(&"port_reshow"):
			piece.remove_meta(&"port_reshow")
			piece.visible = true
	if pending:
		mi.set_meta(&"port_reshow", true)
	elif mi.has_meta(&"port_reshow"):
		mi.remove_meta(&"port_reshow")


## The pieces of mesh `m`: [{mesh: ArrayMesh, surfaces: [original surface index per piece surface]}].
static func _cut(m: ArrayMesh) -> Array:
	var box := m.get_aabb()
	var size := PIECE
	while ceili(box.size.x / size) * ceili(box.size.z / size) > MAX_PIECES:
		size *= 1.25
	var nx := maxi(1, ceili(box.size.x / size))
	var nz := maxi(1, ceili(box.size.z / size))
	if nx * nz <= 1:
		return []
	var sx := box.size.x / nx
	var sz := box.size.z / nz
	# cell -> {surface index -> per-surface arrays being filled}
	var cells := {}
	for s in m.get_surface_count():
		var a := m.surface_get_arrays(s)
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var idx = a[Mesh.ARRAY_INDEX]
		var n := (idx as PackedInt32Array).size() if idx != null else verts.size()
		for t in range(0, n, 3):
			var ids := [idx[t], idx[t + 1], idx[t + 2]] if idx != null else [t, t + 1, t + 2]
			var poly: Array = []
			for i in ids:
				poly.append(_vertex(a, i))
			var lo := Vector3(INF, 0, INF)
			var hi := Vector3(-INF, 0, -INF)
			for v in poly:
				var p: Vector3 = v["p"]
				lo = Vector3(minf(lo.x, p.x), 0, minf(lo.z, p.z))
				hi = Vector3(maxf(hi.x, p.x), 0, maxf(hi.z, p.z))
			var cx0 := clampi(floori((lo.x - box.position.x) / sx), 0, nx - 1)
			var cx1 := clampi(floori((hi.x - box.position.x) / sx), 0, nx - 1)
			var cz0 := clampi(floori((lo.z - box.position.z) / sz), 0, nz - 1)
			var cz1 := clampi(floori((hi.z - box.position.z) / sz), 0, nz - 1)
			for cx in range(cx0, cx1 + 1):
				for cz in range(cz0, cz1 + 1):
					var x0 := box.position.x + cx * sx
					var z0 := box.position.z + cz * sz
					var clipped := poly
					# the outer cells keep everything beyond the box edge (rounding)
					if cx > 0: clipped = _clip(clipped, 0, x0, true)
					if cx < nx - 1: clipped = _clip(clipped, 0, x0 + sx, false)
					if cz > 0: clipped = _clip(clipped, 2, z0, true)
					if cz < nz - 1: clipped = _clip(clipped, 2, z0 + sz, false)
					if clipped.size() < 3:
						continue
					var key := Vector2i(cx, cz)
					if not cells.has(key):
						cells[key] = {}
					if not cells[key].has(s):
						cells[key][s] = _new_arrays(a)
					var out: Dictionary = cells[key][s]
					for k in range(1, clipped.size() - 1):     # a convex polygon: a fan of triangles
						_put(out, clipped[0])
						_put(out, clipped[k])
						_put(out, clipped[k + 1])
	var pieces := []
	for key in cells:
		var pm := ArrayMesh.new()
		var src := []
		for s in cells[key]:
			var lists: Dictionary = cells[key][s]
			if lists["p"].is_empty():
				continue
			pm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _to_arrays(lists))
			pm.surface_set_material(pm.get_surface_count() - 1, m.surface_get_material(s))
			src.append(s)
		if pm.get_surface_count() > 0:
			pieces.append({"mesh": pm, "surfaces": src})
	return pieces


## One vertex's attributes as a dictionary (only the arrays the surface has).
static func _vertex(a: Array, i: int) -> Dictionary:
	var v := {"p": (a[Mesh.ARRAY_VERTEX] as PackedVector3Array)[i]}
	if a[Mesh.ARRAY_NORMAL] != null:
		v["n"] = (a[Mesh.ARRAY_NORMAL] as PackedVector3Array)[i]
	if a[Mesh.ARRAY_TANGENT] != null:
		var t: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
		v["t"] = Vector4(t[i * 4], t[i * 4 + 1], t[i * 4 + 2], t[i * 4 + 3])
	if a[Mesh.ARRAY_COLOR] != null:
		v["c"] = (a[Mesh.ARRAY_COLOR] as PackedColorArray)[i]
	if a[Mesh.ARRAY_TEX_UV] != null:
		v["uv"] = (a[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[i]
	if a[Mesh.ARRAY_TEX_UV2] != null:
		v["uv2"] = (a[Mesh.ARRAY_TEX_UV2] as PackedVector2Array)[i]
	return v


static func _lerp_vertex(a: Dictionary, b: Dictionary, f: float) -> Dictionary:
	var v := {"p": (a["p"] as Vector3).lerp(b["p"], f)}
	if a.has("n"):
		v["n"] = (a["n"] as Vector3).lerp(b["n"], f).normalized()
	if a.has("t"):
		var ta: Vector4 = a["t"]
		var tb: Vector4 = b["t"]
		var t3 := Vector3(ta.x, ta.y, ta.z).lerp(Vector3(tb.x, tb.y, tb.z), f).normalized()
		v["t"] = Vector4(t3.x, t3.y, t3.z, ta.w)
	if a.has("c"):
		v["c"] = (a["c"] as Color).lerp(b["c"], f)
	if a.has("uv"):
		v["uv"] = (a["uv"] as Vector2).lerp(b["uv"], f)
	if a.has("uv2"):
		v["uv2"] = (a["uv2"] as Vector2).lerp(b["uv2"], f)
	return v


## Sutherland-Hodgman against one axis-aligned plane: keep the side >= at (keep_above) or <= at.
static func _clip(poly: Array, axis: int, at: float, keep_above: bool) -> Array:
	var out := []
	var n := poly.size()
	for i in n:
		var a: Dictionary = poly[i]
		var b: Dictionary = poly[(i + 1) % n]
		var da: float = (a["p"] as Vector3)[axis] - at
		var db: float = (b["p"] as Vector3)[axis] - at
		if not keep_above:
			da = -da
			db = -db
		if da >= 0.0:
			out.append(a)
		if (da >= 0.0) != (db >= 0.0):
			out.append(_lerp_vertex(a, b, da / (da - db)))
	return out


## Per-surface lists being filled (plain Arrays: packed arrays are copied on every append through an Array).
static func _new_arrays(src: Array) -> Dictionary:
	var a := {"p": []}
	for k in [["n", Mesh.ARRAY_NORMAL], ["t", Mesh.ARRAY_TANGENT], ["c", Mesh.ARRAY_COLOR], ["uv", Mesh.ARRAY_TEX_UV],
			["uv2", Mesh.ARRAY_TEX_UV2]]:
		if src[k[1]] != null:
			a[k[0]] = []
	return a


static func _put(a: Dictionary, v: Dictionary) -> void:
	for k in a:
		a[k].append(v[k])


## The lists as mesh arrays.
static func _to_arrays(a: Dictionary) -> Array:
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = PackedVector3Array(a["p"])
	if a.has("n"): out[Mesh.ARRAY_NORMAL] = PackedVector3Array(a["n"])
	if a.has("t"):
		var t := PackedFloat32Array()
		t.resize(a["t"].size() * 4)
		for i in a["t"].size():
			var v: Vector4 = a["t"][i]
			t[i * 4] = v.x
			t[i * 4 + 1] = v.y
			t[i * 4 + 2] = v.z
			t[i * 4 + 3] = v.w
		out[Mesh.ARRAY_TANGENT] = t
	if a.has("c"): out[Mesh.ARRAY_COLOR] = PackedColorArray(a["c"])
	if a.has("uv"): out[Mesh.ARRAY_TEX_UV] = PackedVector2Array(a["uv"])
	if a.has("uv2"): out[Mesh.ARRAY_TEX_UV2] = PackedVector2Array(a["uv2"])
	return out
