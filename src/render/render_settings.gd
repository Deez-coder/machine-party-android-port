## PortRender - original code, GPL-3.0-or-later. Structure adapted from Buckdroid Roulette's
## src/render/render_settings.gd; the measurements and choices below are this project's own.
##
## Visual-only rendering adjustments applied to the running game. Nothing here changes gameplay: lights, shadows and
## render resolution never feed back into rules, physics, timers or scoring.
##
## Why: on phones the game is GPU-bound and shadows are ~75% of the GPU time (docs/PERFORMANCE.md 2b). Every
## shadow-casting omni light in the game uses cube shadows (6 render passes), ranges reach 20 m, and in local split
## screen each player's view redraws the shadows of every light it sees. Galaxy S24 Ultra, Knife at the Office,
## 4 players: 59 ms per frame as made; 16.7 ms (the 60 fps cap) with shadows limited to 12 m from each camera.
##
## What it does, per settings (src/core/settings.gd, graphics.ini) and quality preset:
##   1. shadow distance: lights keep lighting everywhere, but a light's shadow is drawn only within N metres of the
##      camera looking at it (Godot's distance_fade_shadow, worked out per viewport, so per split-screen player).
##      Lights that already use distance fade keep their own settings.
##   2. omni shadow mode: cube (as made) or dual-paraboloid (2 passes instead of 6, slight shape distortion).
##   3. soft shadow filter quality, 3D render scale (window and split-screen views), fps cap.
##   4. always, every platform, no visible change: a light whose energy is currently ~0 (blinking or switched-off
##      lights) skips its shadow until it lights up again; its own shadow setting is restored exactly.
##   5. Android: 32-bit positional shadow atlas on every viewport (Buckshot lesson: the 16-bit atlas lost shadows on
##      Adreno, and the project setting alone did not take effect).
##   6. always, every platform, no visible change: views nobody can see are not rendered. Each 3D view draws every
##      shadow it needs again into its own shadow atlas, so a hidden view costs about as much as a visible one.
##      a. The window's own 3D view while local split-screen views cover the whole window (1, 2 and 4 players; with
##         3 players a quarter of the window is uncovered and the window's view keeps rendering). Only its 3D is
##         skipped; its 2D (the split-screen pictures, HUD) is drawn as before.
##      b. The intermission screen's view (1920x1080, set to update always) while the intermission scene is hidden,
##         i.e. during minigames. It rendered the minigame's world and its shadows behind a hidden screen.
##      c. Chisel Gauntlet's dead-players lobby view (update always, as costly as a player view): its screen hangs in a
##         room 20 m under the arena, so it renders only while that screen is inside a drawn camera's view.
##      PC, Knife at the Office 4P: a and b did a third of all shadow draws (root 1,132 + intermission 1,390
##      of 9,326 per frame).
##   8. adaptive quality (min_render_scale below render_scale): while frames miss the target and the GPU is the
##      bottleneck, first moving shadows are redrawn less often (up to every 4th frame; shadow-bound scenes and a hot,
##      throttled phone), then the views players look at lower their 3D resolution (FSR 1 upscaling below 1). Both
##      come back in reverse order when there is room.
##      Never applied to views that render data (Knife's fog-of-war mask). Medium: down to 0.75, Low: 0.5.
##   9. mesh detail: LOD threshold (pixels of error allowed before a simpler LOD is drawn; Godot default 1) and a cap
##      for the per-object LOD bias (the game sets 128 on many objects, i.e. always full detail, also in shadow maps).
##   7. shadow refresh (needs our engine, engine/patches 0001-0002): a changed omni or spot shadow is redrawn at most every
##      n-th frame; a moving shadow trails by up to n-1 frames. Same frame in every split-screen view.
##  10. always, every platform with our engine, no visible change: split-screen views share one shadow atlas when
##      their cameras see the same shadow casters (engine/patches 0014, port_share_atlas), so each shadow is drawn
##      once a frame instead of once per view. Views with private casters (a player's own body or walls) keep their own.
##
## Presets (defaults per platform; every value can be overridden in graphics.ini):
##   high:   PC look (cube shadows, unlimited shadow distance, soft shadows 2, full resolution, shadows redrawn every
##           frame). Desktop default.
##   medium: dual-paraboloid omni shadows, moving shadows redrawn every 2nd frame, everything else as high. Android default (auto). Screenshots (PC, Mobile
##           renderer) look practically identical to cube; S24 Ultra, Knife 4P split: 59 -> 25.5 ms.
##   low:    medium + shadows within 16 m of the camera, hard shadows, 30 fps, shadows every 3rd frame, simpler distant
##           models (LOD threshold 4, LOD bias capped at 1), dynamic resolution down to 0.5 (full when the phone keeps up).
## Shadow distance is never applied in minigames whose shadows hide information (NO_SHADOW_DISTANCE): Knife at the
## Office is a dark fog-of-war level where walls' shadows hide other players; a cut-off let light through walls.
extends Node

const ZERO_ENERGY := 0.0005   # below any real light: Knife at the Office keeps its players' AmbientLight at 0.01
const PRESETS := {
	"high": {"shadow_distance": 0.0, "omni_shadows": "cube", "shadow_softness": 2, "render_scale": 1.0, "fps_cap": 60,
			"shadow_refresh": 1, "min_render_scale": 1.0, "lod_threshold": 1.0, "lod_bias_cap": 0.0},
	"medium": {"shadow_distance": 0.0, "omni_shadows": "paraboloid", "shadow_softness": 2, "render_scale": 1.0,
			"fps_cap": 60, "shadow_refresh": 2, "min_render_scale": 0.75, "lod_threshold": 1.0, "lod_bias_cap": 0.0},
	"low": {"shadow_distance": 16.0, "omni_shadows": "paraboloid", "shadow_softness": 0, "render_scale": 1.0,
			"fps_cap": 30, "shadow_refresh": 3, "min_render_scale": 0.5, "lod_threshold": 4.0, "lod_bias_cap": 1.0},
}
# Our engine's shadow-update budget (engine/patches 0001-0002); stock engines don't have these settings.
const PARABOLOID_INTERVAL := "rendering/lights_and_shadows/positional_shadow/port_paraboloid_update_interval"
const CUBE_INTERVAL := "rendering/lights_and_shadows/positional_shadow/port_cube_update_interval"
const SPOT_INTERVAL := "rendering/lights_and_shadows/positional_shadow/port_spot_update_interval"
const SHARE_ATLAS := "rendering/lights_and_shadows/positional_shadow/port_share_atlas"  # 10, engine/patches 0014
const IN_WORLD_SCREEN_ROOMS := [&"DeadLobby"]  # rooms holding a 3D view's screen; see 6c
const NO_SCALE_HOLDERS := [&"FogOfWar"]  # views that render data (Knife's fog-of-war mask), not a picture: never scaled
const NO_SHADOW_DISTANCE := ["knife_at_the_office"]  # node-path fragments of minigames where shadows are information

var is_android := OS.get_name() == "Android"
var preset := "high"
var shadow_distance := 0.0
var omni_shadows := "cube"
var shadow_softness := 2
var render_scale := 1.0
var fps_cap := 0
var shadow_refresh := 1
var min_render_scale := 1.0          # below render_scale: dynamic resolution on (8)
var lod_threshold := 1.0             # 9: mesh LOD threshold in pixels (Godot default 1)
var lod_bias_cap := 0.0              # 9: cap for GeometryInstance3D.lod_bias (0 = leave as made)

var _lights: Array[Light3D] = []     # lights that cast shadows as made
var _parked := {}                    # instance id -> true while a zero-energy light's shadow is switched off


func _ready() -> void:
	_read_settings()
	_scale = render_scale
	print("[port] render: preset=%s shadow_distance=%.1f omni=%s softness=%d scale=%.2f (min %.2f) fps_cap=%d shadow_refresh=%d lod=%.1f/%s%s" % [
			preset, shadow_distance, omni_shadows, shadow_softness, render_scale, min_render_scale, fps_cap, shadow_refresh,
			lod_threshold, "as made" if lod_bias_cap <= 0.0 else "cap %.1f" % lod_bias_cap,
			"" if ProjectSettings.has_setting(PARABOLOID_INTERVAL) else " (engine without the shadow budget: ignored)"])
	set_shadow_refresh(shadow_refresh)
	set_share_atlas(true)
	RenderingServer.positional_soft_shadow_filter_set_quality(shadow_softness)
	RenderingServer.directional_soft_shadow_filter_set_quality(shadow_softness)
	if is_android:
		Engine.max_fps = fps_cap  # desktop keeps the game's own vsync / frame rate
	_setup_viewport(get_viewport())
	get_tree().node_added.connect(_on_node_added)
	for n in get_tree().root.find_children("*", "Light3D", true, false):
		_on_node_added(n)


## 7: a moving omni light's shadow is redrawn every n-th frame (1 = every frame). Read by the engine every frame.
func set_shadow_refresh(n: int) -> void:
	shadow_refresh = clampi(n, 1, 4)
	_apply_refresh()


## 10: split-screen views with the same shadow casters share one shadow atlas (no visible change).
func set_share_atlas(on: bool) -> void:
	if ProjectSettings.has_setting(SHARE_ATLAS):
		ProjectSettings.set_setting(SHARE_ATLAS, on)


## The engine's interval: the preset's shadow refresh plus the adaptive extra (8), at most every 4th frame.
func _apply_refresh() -> void:
	var n := clampi(shadow_refresh + _extra_refresh, 1, 4)
	if ProjectSettings.has_setting(PARABOLOID_INTERVAL):
		ProjectSettings.set_setting(PARABOLOID_INTERVAL, n)
		ProjectSettings.set_setting(CUBE_INTERVAL, n)
	if ProjectSettings.has_setting(SPOT_INTERVAL):
		ProjectSettings.set_setting(SPOT_INTERVAL, n)


func _read_settings() -> void:
	var s := get_node_or_null(^"/root/PortSettings")
	var g := func(key: String) -> String: return s.get_value("graphics", key) if s else ""
	preset = g.call("preset")
	if preset == "" or preset == "auto" or not PRESETS.has(preset):
		preset = "medium" if is_android else "high"
	var p: Dictionary = PRESETS[preset]
	shadow_distance = _num(g.call("shadow_distance"), p.shadow_distance)
	omni_shadows = g.call("omni_shadows") if g.call("omni_shadows") in ["cube", "paraboloid"] else p.omni_shadows
	shadow_softness = clampi(int(_num(g.call("shadow_softness"), p.shadow_softness)), 0, 3)
	render_scale = clampf(_num(g.call("render_scale"), p.render_scale), 0.5, 1.0)
	fps_cap = int(_num(g.call("fps_cap"), p.fps_cap))
	shadow_refresh = clampi(int(_num(g.call("shadow_refresh"), p.shadow_refresh)), 1, 4)
	min_render_scale = clampf(_num(g.call("min_render_scale"), p.min_render_scale), 0.5, render_scale)
	lod_threshold = clampf(_num(g.call("lod_threshold"), p.lod_threshold), 0.0, 16.0)
	lod_bias_cap = maxf(0.0, _num(g.call("lod_bias_cap"), p.lod_bias_cap))


static func _num(text: String, fallback: float) -> float:
	return float(text) if text.is_valid_float() else fallback


func _setup_viewport(vp: Viewport) -> void:
	vp.mesh_lod_threshold = lod_threshold
	if _scalable(vp):
		_apply_scale(vp, _scale)
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), min_render_scale < render_scale)
	if is_android:
		vp.positional_shadow_atlas_16_bits = false


## 8: dynamic resolution. Views players look at render their 3D at _scale x their size; FSR 1 upscales when below 1.
var _scale := 1.0
var _drs_gpu := 0.0
var _drs_frames := 0
var _drs_t := 0.0
var _drs_calm := 0
var _drs_dt := 0.0
var _drs_slow := 0
var _drs_hold_t := 0.0               # no shadow-refresh restore until this runs out
var _extra_refresh := 0              # adaptive extra shadow refresh frames on top of the preset's
var _drs_ceiling := 1.0
var _drs_ceiling_t := 0.0


func _scalable(vp: Viewport) -> bool:
	return vp == get_viewport() or not (vp.get_parent() and vp.get_parent().name in NO_SCALE_HOLDERS)


func _apply_scale(vp: Viewport, s: float) -> void:
	vp.scaling_3d_scale = s
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if s < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR


func _set_scale(s: float) -> void:
	_scale = s
	_apply_scale(get_viewport(), s)
	for sv in _known_subviewports:
		if is_instance_valid(sv) and _scalable(sv):
			_apply_scale(sv, s)


## Every half second, from real frame times (the GPU timings Godot reports overlap between frames and add up to more
## than the frame, so they can't be compared with a budget; they only tell whether the GPU is the bottleneck):
##   - frames slower than the target (fps cap) by >6% for 1 s, the GPU busy for most of the frame: lower the scale in
##     proportion; the scale that failed becomes a ceiling for 20 s, so it doesn't bounce.
##   - target met for 1.5 s: raise the scale by 5% (not above the ceiling while it lasts).
## Between min_render_scale and render_scale. CPU-bound frames never lower it (resolution wouldn't help).
func _update_dynamic_resolution(delta: float) -> void:
	if min_render_scale >= render_scale:
		return
	var g := RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()) 			if not get_viewport().disable_3d else 0.0
	for sv in _known_subviewports:
		if is_instance_valid(sv) and sv.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			g += RenderingServer.viewport_get_measured_render_time_gpu(sv.get_viewport_rid())  # all views: GPU share
	_drs_gpu += g
	_drs_dt += delta
	_drs_frames += 1
	_drs_t += delta
	_drs_ceiling_t -= delta
	_drs_hold_t -= delta
	if _drs_t < 0.5:
		return
	var frame_ms := 1000.0 * _drs_dt / _drs_frames
	var gpu_ms := _drs_gpu / _drs_frames
	_drs_gpu = 0.0
	_drs_dt = 0.0
	_drs_frames = 0
	_drs_t = 0.0
	var target := 1000.0 / (fps_cap if fps_cap > 0 else 60)
	var s := _scale
	if frame_ms > 1.06 * target and gpu_ms > 0.6 * frame_ms:
		_drs_calm = 0
		_drs_slow += 1
		if _drs_slow < 2:  # one slow half second (a hitch) is not enough
			return
		_drs_slow = 0
		_drs_hold_t = 20.0
		# First redraw moving shadows less often (barely visible; the main cost in shadow-bound scenes, where
		# resolution hardly helps), then lower the resolution.
		if _extra_refresh < 4 - shadow_refresh and ProjectSettings.has_setting(PARABOLOID_INTERVAL):
			_extra_refresh += 1
			_apply_refresh()
			return
		_drs_ceiling = _scale
		_drs_ceiling_t = 20.0
		s = maxf(min_render_scale, _scale * clampf(sqrt(target / frame_ms), 0.85, 0.97))  # pixels scale with s^2
	elif frame_ms <= 1.02 * target:
		_drs_slow = 0
		_drs_calm += 1
		var ceiling := _drs_ceiling if _drs_ceiling_t > 0.0 else render_scale
		if _drs_calm >= 3 and _scale + 0.05 < ceiling + 0.001:
			_drs_calm = 0
			s = minf(render_scale, _scale + 0.05)
		elif _drs_calm >= 3 and _scale >= render_scale - 0.001 and _extra_refresh > 0 and _drs_hold_t <= 0.0:
			# Resolution is back to full: give shadow refresh back, one step per 1.5 s, 20 s after the last slowdown.
			_drs_calm = 0
			_extra_refresh -= 1
			_apply_refresh()
	else:
		_drs_calm = 0
		_drs_slow = 0
	if absf(s - _scale) > 0.001:
		_set_scale(s)


func _on_node_added(node: Node) -> void:
	if node is SubViewport:
		_setup_viewport(node as Viewport)
		_track_hidden_view(node as SubViewport)
		return
	if lod_bias_cap > 0.0 and node is GeometryInstance3D and (node as GeometryInstance3D).lod_bias > lod_bias_cap:
		(node as GeometryInstance3D).lod_bias = lod_bias_cap
	if node is TextureRect:
		_split_rects.append(node)
		node.tree_exiting.connect(func(): _split_rects.erase(node), CONNECT_ONE_SHOT)
		return
	if _mobile_renderer and not _no_pieces and node is MeshInstance3D and MeshChunks.wants(node as MeshInstance3D):
		_cut_later.call_deferred(node)
	var l := node as Light3D
	if l != null and _mobile_renderer and not l is DirectionalLight3D and not _point_lights.has(l):
		_point_lights.append(l)
		l.tree_exiting.connect(_forget_point.bind(l), CONNECT_ONE_SHOT)
	if l == null or not l.shadow_enabled or _lights.has(l):
		return
	_lights.append(l)
	l.tree_exiting.connect(_forget.bind(l), CONNECT_ONE_SHOT)
	if l is OmniLight3D and omni_shadows == "paraboloid":
		(l as OmniLight3D).omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
		_n_paraboloid += 1
	if shadow_distance > 0.0 and not l is DirectionalLight3D and not l.distance_fade_enabled:
		if not _distance_allowed(l):
			_n_distance_skipped += 1
			return
		_n_distance += 1
		l.distance_fade_enabled = true
		l.distance_fade_begin = 4096.0   # the light itself never fades
		l.distance_fade_length = 10.0
		l.distance_fade_shadow = shadow_distance


func _distance_allowed(l: Light3D) -> bool:
	var path := String(l.get_path())
	for fragment in NO_SHADOW_DISTANCE:
		if path.contains(fragment):
			return false
	return true


var _n_paraboloid := 0
var _n_distance := 0
var _n_distance_skipped := 0


func stats() -> String:
	return _stats() + " scale=%.2f refresh=%d" % [_scale, clampi(shadow_refresh + _extra_refresh, 1, 4)]


func _stats() -> String:
	var idle := 0
	for sv: SubViewport in _gated_views:
		idle += int(sv.render_target_update_mode == SubViewport.UPDATE_DISABLED)
	return "preset=%s shadow lights=%d paraboloid=%d distance=%d (kept: %d) parked=%d dark_hidden=%d/%d window_3d_skipped=%s gated_views_idle=%d/%d" % [
			preset, _lights.size(), _n_paraboloid, _n_distance, _n_distance_skipped, _parked.size(), _hidden_dark.size(),
			_point_lights.size(), _root_3d_skipped, idle, _gated_views.size()]


## 5 (Mobile renderer only): a mesh there is lit by at most 8 omni and 8 spot lights, and lights switched to zero
## brightness still take those places. Exploding Collar Race has ~80-100 mines, each with a red ping light at zero
## until scanned, all over one big floor mesh: the scanned mine's light often wasn't among the 8 drawn, so the
## ping looked very weak or missing on phones (fine on PC: Forward+ has no such limit). A light at zero brightness
## is hidden (it then takes no place) and shown again the frame it brightens. Only lights we hid are shown again.
var _mobile_renderer := RenderingServer.get_current_rendering_method() == "mobile"
# dev A/B switches (command line after --): --exp-no-pieces, --exp-no-darkhide
var _no_pieces := OS.get_cmdline_user_args().has("--exp-no-pieces")
var _no_darkhide := OS.get_cmdline_user_args().has("--exp-no-darkhide")
var _pieces_skip: PackedStringArray = (func() -> PackedStringArray:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--exp-pieces-skip="):
			return a.trim_prefix("--exp-pieces-skip=").split(",")
	return PackedStringArray()).call()
var _point_lights: Array[Light3D] = []
var _hidden_dark := {}                  # instance id -> true while we keep a zero-brightness light hidden


## 7 (Mobile renderer only): level-sized floor and wall meshes are cut into pieces so each gets the lights near it
## (src/render/mesh_chunks.gd has the why: dark rooms in Knife at the Office on phones).
const MeshChunks := preload("res://port/render/mesh_chunks.gd")
var _cut_meshes: Array[MeshInstance3D] = []   # originals whose pieces follow their render layers


func _sync_pieces() -> void:
	for i in range(_cut_meshes.size() - 1, -1, -1):
		var mi := _cut_meshes[i]
		if not is_instance_valid(mi):
			_cut_meshes.remove_at(i)
		else:
			MeshChunks.sync_layers(mi)


## Whether more lights reach `mi` than the renderer can use on one mesh (8 omni, 8 spot). Only then does cutting help;
## otherwise it only costs (1.1.0 cut Exploding Collar Race's scenery, lit by 6 lights, into 2,900 pieces: 7 fps on
## weak phones). Lights at zero brightness don't count: effects (blood mist, explosions) and the mines' pings, which
## have their own glow (6). Runs a moment after the mesh entered, when its scene's lights are in too.
func _over_light_limit(mi: MeshInstance3D) -> bool:
	var box := mi.global_transform * mi.get_aabb()
	var omni := 0
	var spot := 0
	for l in _point_lights:
		if not l.is_inside_tree() or not (l.light_cull_mask & mi.layers) or l.light_energy < ZERO_ENERGY:
			continue
		# In a hidden room (the intermission's stays loaded, 3 lights with a 366 m range). A light that is only switched
		# off itself counts: Knife at the Office's ceiling lights all start that way and come on during play.
		var holder := l.get_parent() as Node3D
		if holder != null and not holder.is_visible_in_tree():
			continue
		var p := l.global_position
		var reach: float = (l as OmniLight3D).omni_range if l is OmniLight3D else (l as SpotLight3D).spot_range
		if p.distance_squared_to(p.clamp(box.position, box.end)) > reach * reach:
			continue
		if l is OmniLight3D:
			omni += 1
		else:
			spot += 1
	return omni > MeshChunks.LIGHT_LIMIT or spot > MeshChunks.LIGHT_LIMIT


func _cut_later(mi: MeshInstance3D) -> void:
	if not is_instance_valid(mi) or not mi.is_inside_tree() or not MeshChunks.wants(mi) or _pieces_skip.has(String(mi.name)):
		return
	if not _over_light_limit(mi):
		return
	var t0 := Time.get_ticks_usec()
	var n: int = MeshChunks.apply(mi)
	if n > 0:
		_cut_meshes.append(mi)
		print("[port] render: %s cut into %d pieces for the light limit (%.1f ms)" % [mi.name, n,
				(Time.get_ticks_usec() - t0) / 1000.0])


## 6 (Mobile renderer only): Exploding Collar Race's mine pings. A mesh there takes at most 8 omni lights, ranked by
## distance to the mesh's centre over range x energy; the field's six floodlights (36 m, energy 19) always win the
## ground's 8 places over a mine's 2 m ping light, so on phones the ping lit only small things next to it (the sonar
## ring) and not the ground. On that renderer each ping light gets a red glow disc on the ground under it, its size
## and colour, brightening and fading with the light's own energy (the game's tween), so it shows as on PC.
const PING_GLOW_FULL := 10.0            # the game tweens the ping to this energy
var _ping_glows := {}                   # light instance id -> MeshInstance3D
var _glow_material: StandardMaterial3D


func _is_ping_light(l: Light3D) -> bool:
	if not l is OmniLight3D or l.shadow_enabled or l.name != &"PingLight":
		return false
	var s: Script = l.get_parent().get_script() if l.get_parent() else null
	return s != null and String(s.get_global_name()) == "ExplodingCollarRaceMine"


func _ping_glow(l: OmniLight3D) -> MeshInstance3D:
	var id := l.get_instance_id()
	var g: MeshInstance3D = _ping_glows.get(id)
	if g != null and is_instance_valid(g):
		return g
	if _glow_material == null:
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 1))
		grad.set_color(1, Color(1, 1, 1, 0))
		grad.add_point(0.45, Color(1, 1, 1, 0.55))
		var tex := GradientTexture2D.new()
		tex.gradient = grad
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 64
		tex.height = 64
		_glow_material = StandardMaterial3D.new()
		_glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_glow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_glow_material.albedo_texture = tex
		_glow_material.vertex_color_use_as_albedo = false
	g = MeshInstance3D.new()
	g.name = "PortPingGlow"
	var quad := PlaneMesh.new()
	var reach := l.omni_range * 2.0
	quad.size = Vector2(reach, reach)
	g.mesh = quad
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.material_override = _glow_material.duplicate()
	l.add_child(g)
	g.position = Vector3(0.0, -l.position.y + 0.03, 0.0)      # on the ground under the light
	_ping_glows[id] = g
	return g


func _update_ping_glow(l: Light3D) -> void:
	var g := _ping_glow(l as OmniLight3D)
	var k := clampf(l.light_energy / PING_GLOW_FULL, 0.0, 1.0)
	var c := l.light_color
	(g.material_override as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, k)


func _update_dark_lights() -> void:
	for l in _point_lights:
		if l.visible and _is_ping_light(l):
			_update_ping_glow(l)
		var id := l.get_instance_id()
		if _hidden_dark.has(id):
			if l.light_energy >= ZERO_ENERGY:
				_hidden_dark.erase(id)
				l.visible = true
		elif l.visible and l.light_energy < ZERO_ENERGY:
			_hidden_dark[id] = true
			l.visible = false


func _forget_point(l: Light3D) -> void:
	_point_lights.erase(l)
	_ping_glows.erase(l.get_instance_id())
	if _hidden_dark.erase(l.get_instance_id()):
		l.visible = true


## A light leaving the tree gets its own shadow setting back (it may enter again, e.g. a pooled effect).
func _forget(l: Light3D) -> void:
	_lights.erase(l)
	if _parked.erase(l.get_instance_id()):
		l.shadow_enabled = true


## 6: views nobody can see.
var skip_hidden_views := true
var _split_rects: Array[TextureRect] = []
var _gated_views := {}               # SubViewport -> [Callable: is its picture seen?, its own update mode]
var _root_3d_skipped := false


var _known_subviewports: Array[SubViewport] = []


func _track_hidden_view(sv: SubViewport) -> void:
	_known_subviewports.append(sv)
	sv.tree_exiting.connect(func(): _known_subviewports.erase(sv), CONNECT_ONE_SHOT)
	var holder := sv.get_parent()
	var shown := Callable()
	# b. The intermission screen: <IntermissionManager>/viewport_intermission screen/SubViewport.
	var owner_root := holder.get_parent() if holder else null
	if holder and holder.name == &"viewport_intermission screen" and owner_root is Node3D and 			"viewport_screen_enabled" in owner_root:
		shown = (owner_root as Node3D).is_visible_in_tree
	# c. In-world screens shown only in a room of their own (Chisel Gauntlet's dead-players lobby, 20 m under the
	#    arena): rendered while one of the room's screens is inside the view of a camera that is being drawn.
	elif holder is Node3D and holder.name in IN_WORLD_SCREEN_ROOMS:
		var screens: Array[MeshInstance3D] = []
		for c in holder.get_children():
			if c is MeshInstance3D:
				screens.append(c)
		if not screens.is_empty():
			shown = _any_camera_sees.bind(screens, sv)
	if shown.is_valid():
		_gated_views[sv] = [shown, sv.render_target_update_mode]
		sv.tree_exiting.connect(func():  # leave it as the game made it
			sv.render_target_update_mode = _gated_views[sv][1]
			_gated_views.erase(sv), CONNECT_ONE_SHOT)


func _update_hidden_views() -> void:
	var root := get_viewport()
	var skip := skip_hidden_views and _split_views_cover(root.get_visible_rect())
	if skip != _root_3d_skipped:
		_root_3d_skipped = skip
		root.disable_3d = skip
	for sv: SubViewport in _gated_views:
		var entry: Array = _gated_views[sv]
		var shown: bool = not skip_hidden_views or (entry[0] as Callable).call()
		var mode: int = entry[1] if shown else SubViewport.UPDATE_DISABLED
		if sv.render_target_update_mode != mode:
			sv.render_target_update_mode = mode


## True when a visible screen mesh is (at least partly) inside the frustum of a camera that is drawn this frame.
func _any_camera_sees(screens: Array[MeshInstance3D], own: SubViewport) -> bool:
	var vps: Array[Viewport] = []
	if not get_viewport().disable_3d:
		vps.append(get_viewport())
	for sv in _known_subviewports:
		if sv != own and is_instance_valid(sv) and not sv.disable_3d and 				sv.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			vps.append(sv)
	for vp in vps:
		var cam := vp.get_camera_3d()
		if cam == null:
			continue
		var planes := cam.get_frustum()
		for m in screens:
			if m.is_visible_in_tree() and _aabb_in_frustum(m.global_transform * m.get_aabb(), planes):
				return true
	return false


static func _aabb_in_frustum(box: AABB, planes: Array[Plane]) -> bool:
	for pl in planes:
		# Outside if every corner is in front of a plane (Godot's frustum planes face outwards).
		var outside := true
		for i in 8:
			if not pl.is_point_over(box.get_endpoint(i)):
				outside = false
				break
		if outside:
			return false
	return true


## True when visible, opaque pictures of 3D sub-views cover the whole window (checked on a grid of points).
func _split_views_cover(win: Rect2) -> bool:
	var rects: Array[Rect2] = []
	for r in _split_rects:
		var tex := r.texture as ViewportTexture
		if tex == null or not r.is_visible_in_tree() or r.get_global_transform_with_canvas().get_rotation() != 0.0:
			continue
		var vp := _texture_viewport(tex)
		if vp == null or vp.transparent_bg or vp.disable_3d or r.self_modulate.a < 1.0 or r.modulate.a < 1.0:
			continue
		rects.append(r.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, r.size))
	if rects.is_empty():
		return false
	const STEPS := 24
	for iy in STEPS + 1:
		for ix in STEPS + 1:
			var p := win.position + win.size * Vector2(ix, iy) / STEPS
			p = p.clamp(win.position + Vector2(0.5, 0.5), win.end - Vector2(0.5, 0.5))
			var hit := false
			for rc in rects:
				if rc.grow(0.5).has_point(p):
					hit = true
					break
			if not hit:
				return false
	return true


## The SubViewport a ViewportTexture shows (textures made with get_texture() carry no viewport_path).
func _texture_viewport(tex: ViewportTexture) -> SubViewport:
	for sv in _known_subviewports:
		if is_instance_valid(sv) and sv.get_texture() == tex:
			return sv
	return null


## 4: shadows of lights at zero brightness. Checked every frame (a few dozen lights at most).
func _process(delta: float) -> void:
	_update_hidden_views()
	_update_dynamic_resolution(delta)
	if _mobile_renderer and not _no_darkhide:
		_update_dark_lights()
	if not _cut_meshes.is_empty():
		_sync_pieces()
	for l in _lights:
		var id := l.get_instance_id()
		var dark := l.light_energy < ZERO_ENERGY or not l.is_visible_in_tree()
		if dark and not _parked.has(id):
			_parked[id] = true
			l.shadow_enabled = false
		elif not dark and _parked.has(id):
			_parked.erase(id)
			l.shadow_enabled = true
