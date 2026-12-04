## PortTestDriver - DEV BUILDS ONLY, never in a user's install. Original code, GPL-3.0-or-later.
## Idea taken from Buckdroid Roulette's src_dev/test_driver.gd; this one is written for Machine Party's local mode.
##
## Benchmark mode, repeatable without touching the game:
##   <template>.exe -- --bench=KnifeAtTheOffice --players=4 --warmup=8 --seconds=30 --out=C:/path/result.csv
##
## What it does, using the game's own local-mode flow (as scenes/local_lobby does when its countdown ends):
##   1. waits for the main menu;
##   2. creates N virtual controllers (device ids 20+), gives each the game's per-device actions (MultiplayerInput),
##      and builds the same PlayerPresence entries the local lobby builds;
##   3. sets a one-minigame custom playlist and opens scenes/local_game;
##   4. presses "ready" for every player between minigame phases, and while playing sends a fixed, repeatable pattern:
##      each player's stick turns in a circle at its own phase, action_1 pulses every 1.3 s;
##   5. once the minigame's playing state starts and the warm-up has passed, records frame time and the GPU/CPU render
##      time of every viewport (split screen included) for --seconds, writes one CSV line and quits.
## Vsync is off and the frame rate uncapped, so the numbers measure work, not the display.
##
## Play mode, for trying the touch controls in one minigame by hand (phones):
##   --play=EscalatorPit [--players=2]
## The same local game, but player 1 is touch player 1 (Godot joypad 14) and plays by hand; the other players are idle
## virtual controllers that only press "ready" on the briefing screens. Nothing is measured and it never quits.
##
## Bots mode, for checking PortBots without a person (PC):
##   --bots=EscalatorPit,SmokeBreak --bot-count=3 --bot-level=normal [--seconds=400] [--bot-debug] [--all-bots: four bots, no keyboard player]
## Opens the real local lobby with that playlist, seats an idle keyboard player as player 1 (it only presses ready),
## adds the bots with PortBots' own add_bot() and lets the game run; PortBots logs each bot's result per minigame.
## Quits when the game is back in the lobby or after --seconds.
extends Node

const DEVICE_BASE := 20
const TOUCH_PAD := 14
const ACTIONS_STICK := ["left", "right", "up", "down"]

var args := {}
var players := 2
var bench := ""
var play_mode := false
var bots_mode := false
var _bots_phase := 0
var warmup := 8.0
var seconds := 30.0
var out_path := ""
var started := false
var t := 0.0
var play_t := -1.0
var frames: Array[float] = []
var gpu: Array[float] = []
var cpu: Array[float] = []
var draws: Array[float] = []
var last_state := ""
var measured := {}  # viewport RID -> true
var timeout := 150.0


func _ready() -> void:
	var raw := Array(OS.get_cmdline_user_args())
	if raw.is_empty() and FileAccess.file_exists("user://bench_args.txt"):
		# Android test builds: arguments in the app's private folder, written with `adb shell run-as` (debuggable
		# test builds only), so one install serves every scenario. Results go to user://bench.csv.
		raw = Array(FileAccess.get_file_as_string("user://bench_args.txt").strip_edges().split(" ", false))
	for a in raw:
		if a.begins_with("--"):
			var kv: PackedStringArray = String(a).substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	bench = args.get("bench", "")
	if args.has("bots"):
		bots_mode = true
		timeout = float(args.get("seconds", "400"))
		process_mode = Node.PROCESS_MODE_ALWAYS
		print("[bench] bots test: %s, %s bots, %s" % [args["bots"], args.get("bot-count", "3"), args.get("bot-level", "normal")])
		return
	if args.has("play"):
		bench = args["play"]
		play_mode = true
		timeout = 1e12
	if args.has("quit-at-menu"):
		bench = "none"
	if bench.is_empty():
		set_process(false)
		return
	players = clampi(int(args.get("players", "2")), 2, 4)
	warmup = float(args.get("warmup", "8"))
	seconds = float(args.get("seconds", "30"))
	out_path = args.get("out", "user://bench.csv" if OS.get_name() == "Android" else "")
	process_mode = Node.PROCESS_MODE_ALWAYS
	if args.has("exp"):
		for e in String(args["exp"]).split(",", false):
			var kv := e.split(":")
			experiments[kv[0]] = kv[1] if kv.size() > 1 else "1"
		get_tree().node_added.connect(_apply_experiment)
		_apply_global_experiments()
		if experiments.has("noshare"):  # A/B for PortRender 10: every view keeps its own shadow atlas
			var pr2 := get_node_or_null(^"/root/PortRender")
			if pr2:
				pr2.set_share_atlas(false)
		if experiments.has("keepviews"):  # A/B for PortRender 6: render hidden views as the game does
			var pr := get_node_or_null(^"/root/PortRender")
			if pr:
				pr.skip_hidden_views = false
		print("[bench] experiments: %s" % experiments)
	print("[bench] %s, %d players, warm-up %.0f s, %.0f s measured, engine %s" % [bench, players, warmup, seconds, Engine.get_version_info().string])


func _apply_display() -> void:
	if OS.get_name() == "Android":
		# Phones: measure at the frame rate players get (60, vsync on); GPU work is then read as clock x busy.
		Engine.max_fps = 60
		return
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	if DisplayServer.window_get_size() != Vector2i(1600, 900):
		DisplayServer.window_set_size(Vector2i(1600, 900))


func _process(delta: float) -> void:
	t += delta
	if bots_mode:
		_bots_process()
		return
	if int(t * 2.0) != int((t - delta) * 2.0):
		_apply_display()
	if int(t / 5.0) != int((t - delta) / 5.0):
		var sc := get_tree().current_scene
		print("[bench] t=%.0f heartbeat: paused=%s scene=%s state=%s fps=%d ready=%s" % [t, get_tree().paused,
				sc.scene_file_path.get_file() if sc else "-", last_state, Engine.get_frames_per_second(),
				_briefing_ready_map() if started else "-"])
		if started and last_state == "SessionIntro":
			_print_picker()
		var render := get_node_or_null(^"/root/PortRender")
		if render and int(t) % 20 < 5:
			print("[bench]   render: " + render.stats())
	if t > timeout:
		_finish("timeout in state " + last_state)
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	if not started:
		if scene.scene_file_path.ends_with("main_menu.tscn") and t > 3.0:
			if args.has("quit-at-menu"):
				print("[bench] quitting at the main menu")
				get_tree().quit()
				set_process(false)
				return
			_start()
		return
	_ensure_actions()
	# The game ignores all player input while GameManager.game_focused is false, and only sets it on the window's
	# focus_entered signal; a test window that opens behind another one never gets it (this was the "intro stall").
	GameManager.game_focused = true
	_measure_viewports(scene)
	var state := _state_name(scene)
	if state != last_state:
		print("[bench] t=%.1f state %s" % [t, state])
		last_state = state
	if state == "MinigamePlaying":
		if play_t < 0.0:
			play_t = t
		_drive_play()
		_maybe_screenshot()
		if args.has("sharecheck") and not _share_checked and t - play_t >= float(args["sharecheck"]):
			_share_checked = true
			_share_check()
		if play_mode:
			return
		_count_hitch(delta)
		if t - play_t >= warmup:
			_record(delta)
			if frames.size() > 0 and t - play_t >= warmup + seconds:
				_finish("ok")
	else:
		_drive_menus()


func _start() -> void:
	started = true
	var id: int = Globals.MinigameIdentifier.get(bench, -1)
	if id < 0:
		_finish("unknown minigame " + bench)
		return
	var player_data := {}
	PlayerManager.player_presences.clear()
	for i in players:
		var dev := _dev(i)
		MultiplayerInput._create_actions_for_device(dev)
		player_data[i] = {"device": dev, "is_joystick": true, "is_main": i == 0}
		var p := PlayerPresence.new()
		p.local = true
		p.local_main = i == 0
		p.device_id = dev
		p.using_joystick = true
		p.network_name = "P%d" % (i + 1)
		p.network_id = dev
		p.customization = ["none", "none", ["red", "blue", "green", "yellow"][i]]
		p.active = false
		p.set_local()
		PlayerManager.player_presences[dev] = p
	Globals.session_playlist.clear()
	Globals.session_playlist.append(MinigameListResource.create(id, 1))
	Globals.skipping_intro_cutscene = true
	GameManager.custom_game = true
	GameManager.arcade_game = false
	GameManager.custom_shuffled = false
	GameManager.current_input_device = GameManager.InputDevice.Controller
	GameManager.local_game_keyboard_main = false
	GameManager.local_game = true
	GameManager.local_game_data = player_data
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	MultiplayerInput.set_ui_action_device(_dev(0))
	print("[bench] starting local game")
	get_tree().change_scene_to_file("res://scenes/local_game/local_game.tscn")


## --exp=a,b:value,... : performance experiments (dev only), applied to every node as it enters the tree.
##   noshadows        every light's shadow off
##   paraboloid       omni lights: dual-paraboloid shadows (2 passes) instead of cube (6 passes)
##   shadowfade:D     every light's shadow cut off D metres from the camera (the light itself stays)
##   scale:F          3D render scale F on the window and every SubViewport
##   atlas:N          positional shadow atlas size N on the window and every SubViewport
##   softshadow:Q     soft shadow filter quality Q (0 = hard)
##   nopost           hide full-screen shaders that read the screen (vignette, posterize, VHS, colour filters)
##   noenv            environment: glow, fog and adjustments off
##   noparticles      GPU particles off
##   nolights         every light hidden (reference only)
##   lod:T            mesh LOD threshold T pixels on the window and every SubViewport (Godot default 1)
##   lodbias:B        GeometryInstance3D.lod_bias capped at B (the game sets 128 on many, forcing full detail)
var experiments := {}


func _apply_global_experiments() -> void:
	if experiments.has("softshadow"):
		var q := int(experiments["softshadow"])
		RenderingServer.positional_soft_shadow_filter_set_quality(q)
		RenderingServer.directional_soft_shadow_filter_set_quality(q)
	_apply_viewport_experiments(get_viewport())


func _apply_viewport_experiments(vp: Viewport) -> void:
	if experiments.has("scale"):
		vp.scaling_3d_scale = float(experiments["scale"])
	if experiments.has("atlas"):
		vp.positional_shadow_atlas_size = int(experiments["atlas"])
	if experiments.has("lod"):
		vp.mesh_lod_threshold = float(experiments["lod"])


func _apply_experiment(node: Node) -> void:
	if node is GeometryInstance3D and experiments.has("lodbias"):
		var gi := node as GeometryInstance3D
		gi.lod_bias = minf(gi.lod_bias, float(experiments["lodbias"]))
	if node is Light3D:
		var l := node as Light3D
		if experiments.has("nolights"):
			l.visible = false
		if experiments.has("noshadows"):
			l.shadow_enabled = false
		if experiments.has("paraboloid") and l is OmniLight3D:
			(l as OmniLight3D).omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
		if experiments.has("shadowfade") and l.shadow_enabled and not l is DirectionalLight3D:
			if not l.distance_fade_enabled:  # keep the light itself; only its shadow gets a cut-off distance
				l.distance_fade_enabled = true
				l.distance_fade_begin = 500.0
				l.distance_fade_length = 10.0
			l.distance_fade_shadow = float(experiments["shadowfade"])
	elif node is SubViewport:
		_apply_viewport_experiments(node as Viewport)
	elif node is GPUParticles3D and experiments.has("noparticles"):
		(node as GPUParticles3D).emitting = false
		(node as GPUParticles3D).visible = false
	elif node is WorldEnvironment and experiments.has("noenv"):
		_strip_env.call_deferred(node)
	elif node is CanvasItem and experiments.has("nopost"):
		_hide_screen_shader.call_deferred(node)


func _strip_env(we: WorldEnvironment) -> void:
	if not is_instance_valid(we) or we.environment == null:
		return
	var env := we.environment.duplicate() as Environment
	env.glow_enabled = false
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	env.adjustment_enabled = false
	we.environment = env


func _hide_screen_shader(ci: CanvasItem) -> void:
	if not is_instance_valid(ci):
		return
	var sm := ci.material as ShaderMaterial
	if sm and sm.shader and sm.shader.code.contains("screen_texture"):
		ci.visible = false


## --shots=2,4,8 --shot-prefix=C:/path/name : saves the window at those seconds after the minigame starts.
var _shots_done := {}


func _maybe_screenshot() -> void:
	if not args.has("shots"):
		return
	for s in String(args["shots"]).split(","):
		var at := float(s)
		if t - play_t >= at and not _shots_done.has(s):
			_shots_done[s] = true
			var prefix: String = args.get("shot-prefix", "user://shot")
			if args.has("shot-dir"):
				var v := Engine.get_version_info()
				var tag: String = args.get("shot-tag", "%d.%d.%d" % [v.major, v.minor, v.patch])
				prefix = "%s/%s_%dp_%s" % [args["shot-dir"], bench, players, tag]
			var path := "%s_%ss.png" % [prefix, s]
			get_viewport().get_texture().get_image().save_png(path)
			print("[bench] screenshot " + path)
			if args.has("dump-rig"):
				_dump_rig()


## --sharecheck=T: at T s into the minigame, pauses the game and compares the frame with the shared shadow atlas
## (PortRender 10) on, off, and on again (the last pair is the noise floor: anything still moving while paused).
var _share_checked := false


func _share_check() -> void:
	var pr := get_node_or_null(^"/root/PortRender")
	if not pr:
		return
	get_tree().paused = true
	var grab := func(on: bool) -> Image:
		pr.set_share_atlas(on)
		for i in 20:
			await RenderingServer.frame_post_draw
		return get_viewport().get_texture().get_image()
	var a: Image = await grab.call(true)
	var b: Image = await grab.call(false)
	var c: Image = await grab.call(true)
	pr.set_share_atlas(true)
	get_tree().paused = false
	print("[bench] sharecheck on/off: %s | on/on (noise): %s" % [_image_diff(a, b), _image_diff(a, c)])
	if args.has("shot-dir"):
		a.save_png("%s/%s_%dp_sharecheck_on.png" % [args["shot-dir"], bench, players])
		b.save_png("%s/%s_%dp_sharecheck_off.png" % [args["shot-dir"], bench, players])


func _image_diff(a: Image, b: Image) -> String:
	var n := 0
	var worst := 0.0
	for y in a.get_height():
		for x in a.get_width():
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			var d := maxf(maxf(absf(p.r - q.r), absf(p.g - q.g)), absf(p.b - q.b))
			if d > 2.0 / 255.0:
				n += 1
			worst = maxf(worst, d)
	return "%d of %d pixels differ (>2/255), max %.0f/255" % [n, a.get_width() * a.get_height(), worst * 255.0]


## --dump-rig: prints the state of every skeleton, skinned mesh and AnimationTree/AnimationPlayer in the scene.
func _dump_rig() -> void:
	var scene := get_tree().current_scene
	var n_done := 0
	for node in scene.find_children("*", "Skeleton3D", true, false):
		var sk := node as Skeleton3D
		if n_done >= 3:
			break
		n_done += 1
		var b: int = sk.find_bone("upper_arm.L")
		var info := "[rig] skeleton %s bones=%d" % [scene.get_path_to(sk), sk.get_bone_count()]
		if b >= 0:
			info += " upper_arm.L pose_rot=%s rest_rot=%s" % [sk.get_bone_pose_rotation(b), sk.get_bone_rest(b).basis.get_rotation_quaternion()]
		print(info)
		for m in sk.find_children("*", "MeshInstance3D", true, false):
			print("[rig]   mesh %s skeleton=%s skin=%s" % [m.name, m.skeleton, m.skin != null])
		var root: Node = sk.get_parent().get_parent()
		for at in root.find_children("*", "AnimationTree", true, false):
			print("[rig]   tree %s active=%s player=%s root_node=%s callback=%s tree_root=%s" % [at.name, at.active, at.anim_player, at.root_node, at.callback_mode_process, at.tree_root])
		for ap in root.find_children("*", "AnimationPlayer", true, false):
			print("[rig]   player %s current=%s playing=%s root_node=%s active=%s" % [ap.name, ap.current_animation, ap.is_playing(), ap.root_node, ap.active])


## The game re-reads the InputMap at times (MultiplayerInput.initialize); give the virtual devices their actions back.
## Player i's device: in play mode player 1 is the touch controls.
func _dev(i: int) -> int:
	return TOUCH_PAD if play_mode and i == 0 else DEVICE_BASE + i


func _ensure_actions() -> void:
	for i in players:
		var dev := _dev(i)
		if not InputMap.has_action("%dleft" % dev):
			MultiplayerInput._create_actions_for_device(dev)


func _state_name(scene: Node) -> String:
	var sm := scene.get_node_or_null(^"StateMachine")
	if sm == null:
		for c in scene.get_children():
			if c.get("current_state") != null:
				sm = c
				break
	if sm == null or sm.get("current_state") == null:
		return "?"
	return String(sm.current_state.name)


func _pulse(action: String, on: bool) -> void:
	if not InputMap.has_action(action):
		return
	if on:
		Input.action_press(action)
	else:
		Input.action_release(action)


## "Ready" on the briefing screen is a toggle: press it only for players the screen shows as not ready, or the
## players flip between ready and not ready and the start countdown never completes.
func _drive_menus() -> void:
	var on := int(t * 4.0) % 2 == 0
	var ready_map = _briefing_ready_map()
	for i in players:
		if play_mode and i == 0:
			continue                    # the person playing presses ready themselves
		var dev := _dev(i)
		for a in ACTIONS_STICK:
			_pulse("%d%s" % [dev, a], false)
		var is_ready: bool = ready_map != null and ready_map.get(dev, false)
		_pulse("%dlocal_intermission_ready" % dev, on and not is_ready)


var _briefing: Node


func _briefing_ready_map():
	if not is_instance_valid(_briefing):
		_briefing = null
		var scene := get_tree().current_scene
		if scene:
			for n in scene.find_children("*", "", true, false):
				if n.has_method("set_ready_rpc") and n.get("players_ready") != null:
					_briefing = n
					break
	return _briefing.get("players_ready") if _briefing else null


func _drive_play() -> void:
	if play_mode:
		for i in range(1, players):     # idle players: nothing held
			_pulse("%dlocal_intermission_ready" % _dev(i), false)
		return
	for i in players:
		var dev := DEVICE_BASE + i
		var ang := t * 1.7 + i * PI * 0.5
		var v := Vector2(cos(ang), sin(ang))
		_set_axis("%dleft" % dev, maxf(-v.x, 0.0))
		_set_axis("%dright" % dev, maxf(v.x, 0.0))
		_set_axis("%dup" % dev, maxf(-v.y, 0.0))
		_set_axis("%ddown" % dev, maxf(v.y, 0.0))
		_pulse("%daction_1" % dev, fmod(t + i * 0.3, 1.3) < 0.15)
		_pulse("%dlocal_intermission_ready" % dev, false)


func _set_axis(action: String, strength: float) -> void:
	if not InputMap.has_action(action):
		return
	if strength > 0.05:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _measure_viewports(scene: Node) -> void:
	var rid := get_viewport().get_viewport_rid()
	if not measured.has(rid):
		RenderingServer.viewport_set_measure_render_time(rid, true)
		measured[rid] = true
	for vp in scene.find_children("*", "SubViewport", true, false):
		var r: RID = vp.get_viewport_rid()
		if not measured.has(r):
			RenderingServer.viewport_set_measure_render_time(r, true)
			measured[r] = true


func _record(delta: float) -> void:
	if frames.is_empty():
		print("[bench] measuring")  # tools/phone_bench.py samples GPU clock x busy from here to the result line
	var g := 0.0
	var c := 0.0
	for r in measured.keys():
		g += RenderingServer.viewport_get_measured_render_time_gpu(r)
		c += RenderingServer.viewport_get_measured_render_time_cpu(r)
	frames.append(delta * 1000.0)
	gpu.append(g)
	_sample_gpu_load(delta)
	cpu.append(c)
	draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))


## Adreno phones: GPU clock (MHz) x busy (%) every 0.25 s. Frame milliseconds hide savings when the GPU clocks
## down; clock x busy does not (hand-off lesson from the Buckshot port). Other GPUs: the lists stay empty.
const KGSL := "/sys/class/kgsl/kgsl-3d0/"
var gpu_mhz: Array[float] = []
var gpu_busy: Array[float] = []
var _gpu_t := 0.0


func _sample_gpu_load(delta: float) -> void:
	_gpu_t += delta
	if _gpu_t < 0.25 or not FileAccess.file_exists(KGSL + "gpu_busy_percentage"):
		return
	_gpu_t = 0.0
	var mhz := float(FileAccess.get_file_as_string(KGSL + "devfreq/cur_freq").strip_edges()) / 1e6
	var busy := float(FileAccess.get_file_as_string(KGSL + "gpu_busy_percentage").strip_edges().trim_suffix("%"))
	gpu_mhz.append(mhz)
	gpu_busy.append(busy)


static func _avg(a: Array[float]) -> float:
	if a.is_empty():
		return 0.0
	var s := 0.0
	for x in a:
		s += x
	return s / a.size()


static func _pct(a: Array[float], p: float) -> float:
	if a.is_empty():
		return 0.0
	var b := a.duplicate()
	b.sort()
	return b[mini(int(b.size() * p), b.size() - 1)]


func _print_picker() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	for n in scene.find_children("*", "", true, false):
		if n.has_method("start_minigame_pick"):
			var icons = n.get("active_icons")
			var ui = n.get("ui_picker_parent")
			var im = n.get("intermission_manager")
			print("[bench]   picker: icons=%s ui_visible=%s viewport_screen=%s next=%s tree_timers=%d" % [
				icons.size() if icons != null else -1, ui.visible if ui else "-",
				im.get("viewport_screen_enabled") if im else "-", im.get("next_minigame_identifier") if im else "-",
				get_tree().get_processed_tweens().size()])
			return


## Per-viewport report: where the frame's draw calls go, split into the visible pass and the shadow passes.
func _report_viewports() -> void:
	var vps: Array = [get_viewport()]
	vps.append_array(get_tree().root.find_children("*", "SubViewport", true, false))
	for vp: Viewport in vps:
		var r := vp.get_viewport_rid()
		var info := func(type, what) -> int: return RenderingServer.viewport_get_render_info(r, type, what)
		var cam := vp.get_camera_3d()
		print("[bench]   viewport %s size=%s update=%s 3d_off=%s scale=%.2f atlas=%d cam_mask=%s | visible draws=%d prims=%d | shadow draws=%d objects=%d prims=%d | gpu=%.2f ms" % [
			vp.get_path() if vp != get_viewport() else NodePath("root"), vp.size if vp is SubViewport else vp.get_visible_rect().size,
			vp.render_target_update_mode if vp is SubViewport else "-", vp.disable_3d, vp.scaling_3d_scale, vp.positional_shadow_atlas_size,
			cam.cull_mask if cam else "-",
			info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
			info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
			info.call(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
			RenderingServer.viewport_get_measured_render_time_gpu(r)])
	var lights := get_tree().root.find_children("*", "Light3D", true, false)
	var shown := 0
	for l: Light3D in lights:
		if l.shadow_enabled and l.is_visible_in_tree() and l.light_energy > 0.01:
			shown += 1
			if args.has("vp-lights"):
				print("[bench]     light %s %s range=%.1f layers=%d cull=%d casters=%d" % [l.get_path(), l.get_class(),
					l.get("omni_range") if l is OmniLight3D else l.get("spot_range") if l is SpotLight3D else 0.0,
					l.layers, l.light_cull_mask, l.shadow_caster_mask])
	print("[bench]   shadowed lights visible and lit: %d of %d lights" % [shown, lights.size()])
	if args.has("vp-layers"):
		_report_layers()


## --vp-layers: visible shadow-casting geometry grouped by render layers (which casters only some views see).
func _report_layers() -> void:
	var groups := {}  # layers -> [count, sample path]
	for g: GeometryInstance3D in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		if not g.is_visible_in_tree() or g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var e: Array = groups.get(g.layers, [0, String(g.get_path()).replace("/root/LocalGame/Minigame/", "")])
		e[0] += 1
		groups[g.layers] = e
	for layers in groups:
		print("[bench]     casters layers=%d (0x%x): %d, e.g. %s" % [layers, layers, groups[layers][0], groups[layers][1]])


## Hitches from the minigame's start (warm-up included): frames over 50 ms, e.g. shaders compiled on first use.
var hitches := 0
var hitch_max := 0.0
var hitch_first := []  # seconds after the minigame started, first few


func _count_hitch(delta: float) -> void:
	if delta > 0.05:
		hitches += 1
		hitch_max = maxf(hitch_max, delta * 1000.0)
		if hitch_first.size() < 8:
			hitch_first.append("%.1f" % (t - play_t))


func _finish(status: String) -> void:
	set_process(false)
	print("[bench] hitches since minigame start: %d over 50 ms, worst %.0f ms, at s %s" % [hitches, hitch_max, hitch_first])
	_report_viewports()
	if status.begins_with("timeout") and args.has("shot-dir"):
		get_viewport().get_texture().get_image().save_png("%s/timeout_%s_%d.png" % [args["shot-dir"], bench, Time.get_ticks_msec()])
	var v := Engine.get_version_info()
	var load := 0.0
	for i in gpu_mhz.size():
		load += gpu_mhz[i] * gpu_busy[i] / 100.0
	load = load / gpu_mhz.size() if gpu_mhz.size() > 0 else 0.0
	var line := "%s,%s,%d,%s,%d,%.2f,%.2f,%.2f,%.2f,%.2f,%.0f,%d,%.0f,%.1f,%.0f,%s" % [
		"%d.%d.%d" % [v.major, v.minor, v.patch], bench, players, status, frames.size(),
		_avg(frames), _pct(frames, 0.95), _avg(gpu), _pct(gpu, 0.95), _avg(cpu), _avg(draws), measured.size(),
		_avg(gpu_mhz), _avg(gpu_busy), load,
		ProjectSettings.get_setting("rendering/renderer/rendering_method", "?") + ("|" + String(args.get("exp", "base")).replace(",", "+"))]
	print("[bench] result: " + line)
	if not out_path.is_empty():
		var exists := FileAccess.file_exists(out_path)
		var f := FileAccess.open(out_path, FileAccess.READ_WRITE if exists else FileAccess.WRITE)
		if f:
			if exists:
				f.seek_end()
			else:
				f.store_line("engine,minigame,players,status,frames,frame_ms_avg,frame_ms_p95,gpu_ms_avg,gpu_ms_p95,render_cpu_ms_avg,draw_calls_avg,viewports,gpu_mhz_avg,gpu_busy_avg,gpu_load_mhz,renderer")
			f.store_line(line)
			f.close()
	if args.has("cleanup"):
		var freed := 0
		for p in PlayerManager.player_presences.values():
			if is_instance_valid(p) and not p.is_inside_tree():
				p.free()
				freed += 1
		print("[bench] freed %d out-of-tree player presences before quitting" % freed)
	get_tree().quit()


# --- bots mode ---------------------------------------------------------------------------------------------------------
var _bot_shot_t := 0.0
var _cams_dumped := false

func _bots_process() -> void:
	if t > timeout:
		print("[bench] bots test: time is up")
		get_tree().quit()
		set_process(false)
		return
	GameManager.game_focused = true
	# --bot-shots=10 --shot-prefix=C:/path/name : saves the window every 10 s (bot runs: what the screen shows)
	if args.has("bot-shots") and t - _bot_shot_t >= float(args["bot-shots"]):
		_bot_shot_t = t
		var path0 := "%s_%03d.png" % [args.get("shot-prefix", "user://botshot"), int(t)]
		get_viewport().get_texture().get_image().save_png(path0)
	# --dump-cameras=S : at S seconds, logs every camera's cull mask and the office floor's layers (layer checks)
	if args.has("dump-cameras") and not _cams_dumped and t >= float(args["dump-cameras"]):
		_cams_dumped = true
		for c in get_tree().root.find_children("*", "Camera3D", true, false):
			var vp := (c as Camera3D).get_viewport()
			print("[bench] camera %s cull %d current %s viewport %s" % [c.get_path(), (c as Camera3D).cull_mask,
					(c as Camera3D).current, vp.name])
		for n in get_tree().root.find_children("floor", "MeshInstance3D", true, false):
			print("[bench] floor %s layers %d" % [n.get_path(), (n as MeshInstance3D).layers])
			var shown := 0
			for c in n.get_children(true):
				if String(c.name).begins_with("PortLightPiece"):
					shown += int((c as MeshInstance3D).is_visible_in_tree())
					if shown == 1:
						print("[bench]   piece layers %d visible %s cast %d mesh surfaces %d" % [(c as MeshInstance3D).layers,
								(c as MeshInstance3D).visible, (c as MeshInstance3D).cast_shadow, (c as MeshInstance3D).mesh.get_surface_count()])
			var total := 0
			var meta := 0
			for c in n.get_children(true):
				if String(c.name).begins_with("PortLightPiece"):
					total += 1
					meta += int(c.has_meta(&"port_reshow"))
			print("[bench]   pieces shown %d of %d (waiting to reshow %d), children %d / internal incl %d" % [shown, total, meta,
					n.get_child_count(), n.get_child_count(true)])
		for l in get_tree().root.find_children("FogOfWarLight", "Light3D", true, false):
			print("[bench] fog light %s layers %d cull %d visible %s" % [l.get_path(), (l as Light3D).layers,
					(l as Light3D).light_cull_mask, (l as Light3D).visible])
	# --p1-flashlight : keeps the idle keyboard player's flashlight on (Knife at the Office checks, screenshots)
	if args.has("p1-flashlight") and Engine.get_process_frames() % 30 == 0:
		for n in get_tree().root.find_children("*", "CharacterBody3D", true, false):
			var pp = n.get("player_presence")
			var fl = n.get("flashlight")
			if pp != null and fl is Light3D and int(pp.get("device_id")) < 40 and not (fl as Light3D).visible 					and n.has_method("toggle_flashlight"):
				n.toggle_flashlight()
	var scene := get_tree().current_scene
	if scene == null:
		return
	var path := String(scene.scene_file_path)
	match _bots_phase:
		0:
			if path.ends_with("main_menu.tscn") and t > 3.0:
				GameManager.custom_game = true
				GameManager.arcade_game = false
				GameManager.custom_shuffled = false
				Globals.session_playlist.clear()
				for n in String(args["bots"]).split(",", false):
					var id: int = Globals.MinigameIdentifier.get(n, -1)
					if id >= 0:
						Globals.session_playlist.append(MinigameListResource.create(id, 1))
				get_tree().change_scene_to_file("res://scenes/local_lobby/local_lobby.tscn")
				_bots_phase = 1
				_phase_t = t
		1:
			if path.ends_with("local_lobby.tscn") and t - _phase_t > 3.0:
				var bots := get_node(^"/root/PortBots")
				bots.set_level(args.get("bot-level", "normal"))
				bots.debug = args.has("bot-debug")
				var all_bots := args.has("all-bots")
				bots.all_bots_allowed = all_bots
				if not all_bots:
					scene.rejoin({"device_id": -1, "using_joystick": false, "player_name": "TESTER"})
				for i in (4 if all_bots else int(args.get("bot-count", "3"))):
					bots.add_bot()
				_bots_phase = 2
				_phase_t = t
		2:
			if t - _phase_t > 1.5:
				var c = scene.local_lobby_player_controls[0]
				if not c.get("is_ready"):
					c.set_player_ready(true)
				print("[bench] bots test: lobby has %d players, countdown" % scene.player_data.size())
				_bots_phase = 3
		3:
			if path.ends_with("local_game.tscn"):
				_bots_phase = 4
				print("[bench] bots test: game started")
		4:
			_ready_keyboard_player()
			if int(t) % 10 == 0 and int(t - get_process_delta_time()) % 10 != 0:
				var game := get_tree().root.get_node_or_null(^"LocalGame")
				print("[bench] t=%.0f bots test: scene=%s fps=%d" % [t, path.get_file(), Engine.get_frames_per_second()])
			if path.ends_with("local_lobby.tscn"):
				print("[bench] bots test: back in the lobby, done")
				get_tree().quit()
				set_process(false)


var _phase_t := 0.0
var _kb_cool := 0.0

## The idle keyboard player (device -1) presses "ready" on briefing screens (a toggle: only while it shows not ready).
func _ready_keyboard_player() -> void:
	_kb_cool -= get_process_delta_time()
	if _kb_cool > 0.0:
		return
	_kb_cool = 0.5
	var ready_map = _briefing_ready_map()
	if ready_map is Dictionary and ready_map.has(-1) and not ready_map[-1]:
		var e := InputEventAction.new()
		e.action = &"local_intermission_ready"
		e.pressed = true
		Input.parse_input_event(e)
		get_tree().create_timer(0.08).timeout.connect(func() -> void:
			var u := InputEventAction.new()
			u.action = &"local_intermission_ready"
			u.pressed = false
			Input.parse_input_event(u))

