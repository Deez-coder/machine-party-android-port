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
extends Node

const DEVICE_BASE := 20
const ACTIONS_STICK := ["left", "right", "up", "down"]

var args := {}
var players := 2
var bench := ""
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
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	bench = args.get("bench", "")
	if bench.is_empty():
		set_process(false)
		return
	players = clampi(int(args.get("players", "2")), 2, 4)
	warmup = float(args.get("warmup", "8"))
	seconds = float(args.get("seconds", "30"))
	out_path = args.get("out", "")
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("[bench] %s, %d players, warm-up %.0f s, %.0f s measured, engine %s" % [bench, players, warmup, seconds, Engine.get_version_info().string])


func _apply_display() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	if DisplayServer.window_get_size() != Vector2i(1600, 900):
		DisplayServer.window_set_size(Vector2i(1600, 900))


func _process(delta: float) -> void:
	t += delta
	if int(t * 2.0) != int((t - delta) * 2.0):
		_apply_display()
	if int(t / 5.0) != int((t - delta) / 5.0):
		var sc := get_tree().current_scene
		print("[bench] t=%.0f heartbeat: paused=%s scene=%s state=%s fps=%d" % [t, get_tree().paused,
				sc.scene_file_path.get_file() if sc else "-", last_state, Engine.get_frames_per_second()])
	if t > timeout:
		_finish("timeout in state " + last_state)
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	if not started:
		if scene.scene_file_path.ends_with("main_menu.tscn") and t > 3.0:
			_start()
		return
	_ensure_actions()
	_measure_viewports(scene)
	var state := _state_name(scene)
	if state != last_state:
		print("[bench] t=%.1f state %s" % [t, state])
		last_state = state
	if state == "MinigamePlaying":
		if play_t < 0.0:
			play_t = t
		_drive_play()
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
		var dev := DEVICE_BASE + i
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
	MultiplayerInput.set_ui_action_device(DEVICE_BASE)
	print("[bench] starting local game")
	get_tree().change_scene_to_file("res://scenes/local_game/local_game.tscn")


## The game re-reads the InputMap at times (MultiplayerInput.initialize); give the virtual devices their actions back.
func _ensure_actions() -> void:
	for i in players:
		var dev := DEVICE_BASE + i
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


func _drive_menus() -> void:
	var on := int(t * 4.0) % 2 == 0
	for i in players:
		var dev := DEVICE_BASE + i
		for a in ACTIONS_STICK:
			_pulse("%d%s" % [dev, a], false)
		_pulse("%dlocal_intermission_ready" % dev, on)
	_pulse("ui_accept", on)


func _drive_play() -> void:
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
	_pulse("ui_accept", false)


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
	var g := 0.0
	var c := 0.0
	for r in measured.keys():
		g += RenderingServer.viewport_get_measured_render_time_gpu(r)
		c += RenderingServer.viewport_get_measured_render_time_cpu(r)
	frames.append(delta * 1000.0)
	gpu.append(g)
	cpu.append(c)
	draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))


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


func _finish(status: String) -> void:
	set_process(false)
	var v := Engine.get_version_info()
	var line := "%s,%s,%d,%s,%d,%.2f,%.2f,%.2f,%.2f,%.2f,%.0f,%d" % [
		"%d.%d.%d" % [v.major, v.minor, v.patch], bench, players, status, frames.size(),
		_avg(frames), _pct(frames, 0.95), _avg(gpu), _pct(gpu, 0.95), _avg(cpu), _avg(draws), measured.size()]
	print("[bench] result: " + line)
	if not out_path.is_empty():
		var exists := FileAccess.file_exists(out_path)
		var f := FileAccess.open(out_path, FileAccess.READ_WRITE if exists else FileAccess.WRITE)
		if f:
			if exists:
				f.seek_end()
			else:
				f.store_line("engine,minigame,players,status,frames,frame_ms_avg,frame_ms_p95,gpu_ms_avg,gpu_ms_p95,render_cpu_ms_avg,draw_calls_avg,viewports")
			f.store_line(line)
			f.close()
	get_tree().quit()
