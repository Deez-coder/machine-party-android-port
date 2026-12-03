## PortNetDriver - DEV BUILDS ONLY, never in a user's install. Original code, GPL-3.0-or-later.
##
## Drives the game's own online flow for multiplayer tests between copies of the game (PC + PC, PC + phone):
##   host: <exe> -- --net=host --net-players=2 --net-out=C:/x/lobby.txt --port-player=Host
##   join: <exe> -- --net=join --net-lobby=lan|<18 digits>|file:C:/x/lobby.txt --port-player=Guest
## Optional: --net-seconds=40 (time in the first minigame's play state before reporting and quitting),
##           --net-timeout=240.
##           --net-chat: send a chat line every 8 s while in a lobby and count the lines from the others.
##           --net-shot: save a picture of the window with every report (user://net_shot_<role>_<t>.png).
##           --net-type-code: a joiner joins through the JOIN A GAME menu, typing the short room code into its box.
##           --net-drop=S: a joiner drops its connection S seconds into the first minigame (no goodbye) and reconnects.
##           --net-drop-block=S: with --net-drop, reconnecting is held off S seconds (over 20: the seat expires).
##           --net-mic-on: switch the real microphone on as soon as a lobby is joined.
##           --net-mic-cycle: open the chat box and press its MIC: picker every 6 s (logs each choice).
##           --net-voice: the voice chat sends a test tone (mic on from the start) and logs frames received.
##           --net-minigame=DuckHunt: the host plays a custom game of only this minigame (Globals.MinigameIdentifier name).
## The host opens a lobby through the main menu's own lobby scene, writes the room code to --net-out, waits until
## --net-players are in, skips the intro and presses Start. Every copy presses Ready on briefing screens and, while a
## minigame is playing, turns its stick in a circle and pulses action_1. Every 5 s it prints the scene, the minigame
## state, the connected peers and how many players controlled by other copies moved since the last report: proof that
## state replicates. "[net] result:" at the end.
extends Node

var args := {}
var role := ""
var t := 0.0
var phase := "menu"
var play_t := -1.0
var seconds := 40.0
var timeout := 240.0
var _report_t := 0.0
var _last_pos := {}                 # node instance id -> position
var _remote_moves := 0
var _ready_t := 0.0
var _lobby_written := false
var _start_t := -1.0
var _chat_t := 0.0
var _chat_sent := 0
var _chat_heard := 0
var _mic_t := 0.0
var _dropped := false


func _ready() -> void:
	var raw := Array(OS.get_cmdline_user_args())
	if raw.is_empty() and FileAccess.file_exists("user://net_args.txt"):   # phones: written with adb run-as
		raw = Array(FileAccess.get_file_as_string("user://net_args.txt").strip_edges().split(" ", false))
	for a in raw:
		if a.begins_with("--"):
			var kv: PackedStringArray = String(a).substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	role = args.get("net", "")
	if role.is_empty():
		set_process(false)
		return
	seconds = float(args.get("net-seconds", "40"))
	timeout = float(args.get("net-timeout", "240"))
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("[net] driver: %s" % role)
	var net := get_node_or_null(^"/root/PortNet")
	if args.has("net-chat") and net:
		net.chat_received.connect(func(sender: int, _text: String) -> void:
			if sender != net.my_peer():
				_chat_heard += 1)
	var voice := get_node_or_null(^"/root/PortVoice")
	if args.has("net-mic-on") and voice:      # the real microphone on from the start (phones: permission given before)
		voice.mic_on = true
	if args.has("net-voice") and voice:
		voice._tone = true
		voice.mic_on = true


func _process(delta: float) -> void:
	t += delta
	if t > timeout:
		_finish("timeout in " + phase)
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	GameManager.game_focused = true
	var file := scene.scene_file_path.get_file()
	_report_t += delta
	if _report_t >= 5.0:
		_report_t = 0.0
		_report(scene)
	if args.has("net-chat"):
		_chat_t += delta
		var net := get_node_or_null(^"/root/PortNet")
		if _chat_t >= 8.0 and net and net.in_session():
			_chat_t = 0.0
			_chat_sent += 1
			net.send_chat("hello from %s #%d" % [role, _chat_sent])
	if args.has("net-mic-cycle"):
		_mic_t += delta
		var voice := get_node_or_null(^"/root/PortVoice")
		var chat := get_node_or_null(^"/root/PortChat")
		var net2 := get_node_or_null(^"/root/PortNet")
		if _mic_t >= 6.0 and voice and chat and net2 and net2.in_session() and voice._picker:
			_mic_t = 0.0
			if not chat.is_open():
				chat._toggle()
				print("[net] microphones: %s" % [voice.mic_options()])
			voice._picker.pressed.emit()
			print("[net] picker now: %s" % voice._picker.text)
	match phase:
		"menu":
			if file == "main_menu.tscn" and t > 4.0:
				var menu := _find_script(scene, "/main_menu.gd")
				if menu:
					_leave_menu(menu)
		"lobby":
			if role == "host":
				_host_lobby(scene)
		_:
			pass
	if file == "game.tscn" or phase == "game":
		phase = "game"
		_drive_game(scene, delta)
	if args.has("net-drop") and not _dropped and play_t >= 0.0 and t - play_t > float(args["net-drop"]):
		_dropped = true
		print("[net] dropping the connection now")
		get_node(^"/root/PortNet").debug_drop(float(args.get("net-drop-block", "0")))


func _leave_menu(menu: Node) -> void:
	if role == "host":
		GameManager.host_game = true
		GameManager.custom_game = args.has("net-minigame")
		GameManager.arcade_game = false
	else:
		var id := _lobby_to_join()
		if id <= 0:
			return
		if args.has("net-type-code"):
			# The player's way: the JOIN A GAME menu, the code typed into its box (lower case: case must not matter).
			phase = "lobby"
			var jm := get_node(^"/root/PortJoinMenu")
			jm.open(menu)
			var code: String = load("res://port/net/lobby_code.gd").encode(id).to_lower()
			jm._entry.text = code
			print("[net] typing the room code %s" % code)
			await get_tree().create_timer(1.0).timeout
			get_viewport().get_texture().get_image().save_png("user://net_shot_joinmenu.png")
			jm._join_typed()
			return
		GameManager.join_lobby_id = id
		GameManager.host_game = false
		GameManager.custom_game = false
	print("[net] t=%.1f opening the lobby scene as %s" % [t, role])
	phase = "lobby"
	menu.switch_to_lobby_scene()


static func _find_script(n: Node, suffix: String) -> Node:
	if n.get_script() and String(n.get_script().resource_path).ends_with(suffix):
		return n
	for c in n.get_children():
		var f := _find_script(c, suffix)
		if f:
			return f
	return null


func _lobby_to_join() -> int:
	var l: String = args.get("net-lobby", "lan")
	if l == "lan":
		var net := get_node(^"/root/PortNet")
		if net._browsing == 0:
			net.start_browsing()
		for f in net.lobbies():
			if f.joinable and f.compatible:
				net.stop_browsing()
				return int(f.lobby)
		return 0
	if l.begins_with("file:"):
		var p := l.trim_prefix("file:")
		var id := int(FileAccess.get_file_as_string(p).strip_edges()) if FileAccess.file_exists(p) else 0
		if int(t) % 10 == 0 and int(t) != int(t - get_process_delta_time()):
			print("[net] waiting for the room code in %s (exists: %s)" % [p, FileAccess.file_exists(p)])
		return id
	return int(l)


var _copy_checked := false


func _host_lobby(scene: Node) -> void:
	if args.has("net-copy-check") and not _copy_checked and t > 8.0:
		_copy_checked = true
		var h := _find_script(scene, "/lobby_handler.gd")
		if h and h.get("copy_lobby_id_button"):
			h.copy_lobby_id_button.pressed.emit()
			await get_tree().create_timer(0.6).timeout
			print("[net] clipboard after COPY ROOM ID: %s" % DisplayServer.clipboard_get())
	var nm := get_node(^"/root/NetworkManager")
	if nm.active_backend == null:
		return
	var id: int = nm.active_backend.lobby_id
	if id > 0 and not _lobby_written:
		_lobby_written = true
		print("[net] lobby %d" % id)
		if args.has("net-out"):
			var f := FileAccess.open(args["net-out"], FileAccess.WRITE)
			f.store_line(str(id))
			f.close()
	var want := int(args.get("net-players", "2"))
	if nm.active_backend.connected_players.size() >= want:
		if _start_t < 0.0:
			_start_t = t
			print("[net] t=%.1f %d players in the lobby" % [t, want])
		elif t - _start_t > 3.0:
			Globals.skipping_intro_cutscene = true
			if args.has("net-minigame"):
				Globals.session_playlist.clear()
				Globals.session_playlist.append(MinigameListResource.create(
						Globals.MinigameIdentifier[args["net-minigame"]], 2))
				print("[net] playlist: %s only" % args["net-minigame"])
			var lh = scene.get("lobby_handler")
			print("[net] t=%.1f pressing Start" % t)
			lh.start_pressed.emit()
			phase = "starting"


func _drive_game(scene: Node, delta: float) -> void:
	var state := _state_name(scene)
	_ready_t += delta
	if _ready_t > 2.0:
		_ready_t = 0.0
		_press_ready(scene)
	if state.contains("Play"):
		if play_t < 0.0:
			play_t = t
			print("[net] t=%.1f playing (%s)" % [t, state])
		var ang := t * 1.7 + (0.0 if role == "host" else PI)
		var v := Vector2(cos(ang), sin(ang))
		_axis("left", maxf(-v.x, 0.0))
		_axis("right", maxf(v.x, 0.0))
		_axis("up", maxf(-v.y, 0.0))
		_axis("down", maxf(v.y, 0.0))
		if fmod(t, 1.3) < 0.15:
			Input.action_press("action_1")
		else:
			Input.action_release("action_1")
		if t - play_t > seconds:
			_finish("ok")


func _press_ready(scene: Node) -> void:
	for n in scene.find_children("*", "", true, false):
		if n.get("button_ready") is Button and n.get("players_ready") != null:
			var b: Button = n.button_ready
			var me := multiplayer.get_unique_id()
			var ready: Dictionary = n.players_ready
			if b.is_visible_in_tree() and not b.disabled and not ready.get(me, false):
				b.pressed.emit()
			return


func _axis(action: String, s: float) -> void:
	if not InputMap.has_action(action):
		return
	if s > 0.05:
		Input.action_press(action, s)
	else:
		Input.action_release(action)


func _state_name(scene: Node) -> String:
	for n in scene.find_children("*", "", true, false):
		if n.get("current_state") is Node and n.get_parent() and n.get_parent().scene_file_path.contains("minigames"):
			return String(n.current_state.name)
	return "-"


func _report(scene: Node) -> void:
	var me := multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 0
	var moved := 0
	var remote := 0
	for n in scene.find_children("*", "CharacterBody3D", true, false):
		var b := n as Node3D
		if b.get_multiplayer_authority() == me or b.get_multiplayer_authority() == 1 and me == 1:
			continue
		remote += 1
		var id := b.get_instance_id()
		if _last_pos.has(id) and b.global_position.distance_to(_last_pos[id]) > 0.05:
			moved += 1
		_last_pos[id] = b.global_position
	_remote_moves += moved
	if args.has("net-shot"):
		get_viewport().get_texture().get_image().save_png("user://net_shot_%s_%d.png" % [role, int(t)])
	print("[net] t=%.0f %s phase=%s state=%s peers=%s players=%d remote bodies=%d moved=%d fps=%d" % [t,
			scene.scene_file_path.get_file(), phase, _state_name(scene),
			multiplayer.get_peers() if multiplayer.has_multiplayer_peer() else [],
			PlayerManager.player_presences.size(), remote, moved, Engine.get_frames_per_second()])


func _finish(status: String) -> void:
	set_process(false)
	var voice_in := 0
	var voice := get_node_or_null(^"/root/PortVoice")
	if voice:
		for sp in voice._remote.values():
			voice_in += sp.frames_in
	print("[net] result: %s, %s, remote movements seen %d, peers %s, chat sent %d heard %d, voice frames in %d" % [
			role, status, _remote_moves, multiplayer.get_peers() if multiplayer.has_multiplayer_peer() else [],
			_chat_sent, _chat_heard, voice_in])
	get_tree().quit()
