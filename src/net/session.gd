## PortNet - original code, GPL-3.0-or-later. Structure after the Buckshot Roulette port's src/net/session.gd (same
## author); written for Machine Party, whose online mode runs on Godot's high-level multiplayer.
##
## Multiplayer between devices without Steam or any official service. The game's own online flow stays as it is: its
## lobby scene always uses its Steam backend, which calls our Steam stub (src/platform/steam_stub.gd) for lobbies and
## creates our SteamMultiplayerPeer (src/platform/steam_multiplayer_peer.gd) for the traffic. Both come here.
##
## Local network (this file, step 1 of docs/MULTIPLAYER_NOTES.md):
##   - Hosting opens an ENet server (UDP port 47620, or the next free one up to 47629) and announces the lobby on the
##     local network once a second (UDP broadcast to port 47630): app, protocol, lobby id, host player id, name,
##     players, game version, port. Nothing is sent beyond the local network.
##   - The lobby id is the game's own "room id": 18 random digits, shown and copied by the lobby's "copy lobby ID"
##     button. Joining with it looks for that lobby on the local network (up to 6 s), then connects to its host.
##   - Join without a code: the join menu (src/net/join_menu.gd) lists the lobbies heard on this network.
##   - A host can also be reached by address (join menu, or --port-net-host=IP[:PORT] for tests) when the network
##     blocks broadcasts.
## Internet (step 2), the same system as the Buckshot Roulette port:
##   - The host also waits in an internet "room" named after the lobby id: encrypted messages through public MQTT
##     brokers (src/net/room_signal.gd); the brokers can neither read them nor learn the code.
##   - A joiner with a code listens on the local network first (2.5 s); if the lobby is not there, it sends a WebRTC
##     offer through the room, the host answers, and the two connect directly (WebRTC data channels, encrypted, with
##     public STUN servers for the way through routers). The game traffic never passes through a server.
##   - Local network addresses are never sent through the room (only public ones from STUN), as in Buckshot.
##   - WebRTC comes from the webrtc-native GDExtension (MIT, src/net/webrtc.gdextension); without it only the local
##     network works.
## Every device keeps a random player id (user://port/player.cfg) and shows the nickname from the launcher
## (multiplayer.ini nickname). The game itself checks its version when a player joins; the announcement carries it too.
extends Node

signal lobby_created(ok: bool, lobby_id: int)
signal lobby_joined(lobby_id: int, response: int)
signal lobbies_changed
signal chat_received(sender: int, text: String)                      # sender: the player's network peer id
signal voice_received(sender: int, seq: int, frame: PackedByteArray)

const PROTOCOL := 1
const APP := "partyport"
const GAME_PORT := 47620
const DISCOVERY_PORT := 47630
const ANNOUNCE_EVERY := 1.0
const FOUND_TTL := 4.0             # a lobby not heard for this long leaves the list
const JOIN_WAIT := 6.0             # how long joining by code listens for the lobby
const MAX_CLIENTS := 8             # 4 players, spectators, and room for players reconnecting
const LAN_FIRST := 2.5             # joining by code: listen this long on the local network before using the room
const ROOM_JOIN_TIMEOUT := 30.0    # the host may be in another app for a moment (sharing the code)
const OFFER_RETRY := 4.0           # brokers deliver at most once: the offer is resent until answered
const STUN := ["stun:stun.l.google.com:19302", "stun:stun.cloudflare.com:3478"]
const STUN_WAIT := 6.0
const RoomSignal := preload("res://port/net/room_signal.gd")
const MAX_CHAT := 200
const CHAT_PER_10S := 10           # per player, checked by the host
const MAX_VOICE_FRAME := 512
const VOICE_PER_SEC := 100
const ENTER_SUCCESS := 1
const ENTER_DOESNT_EXIST := 2
const ENTER_FULL := 4
const ENTER_ERROR := 5

var my_id := 0
var my_name := "Player"
var lobby_id := 0
var owner_id := 0
var is_host := false
var joinable := true
var member_limit := 4
var lan_enabled := true
var online_available := false      # the WebRTC extension is loaded

var _server: ENetMultiplayerPeer
var _server_port := 0
var _target := {}                  # the host a client connects to: {ip, port}
var _announce: PacketPeerUDP
var _announce_timer := 0.0
var _listen: PacketPeerUDP
var _browsing := 0                 # open join menus (or other users of the lobby list)
var _found := {}                   # lobby id -> {ip, port, owner, name, players, limit, version, joinable, seen}
var _joining := 0
var _join_started := 0.0
var _direct := {}                  # --port-net-host
var _lock: Object                  # Android: port.net.NetLock (Wi-Fi multicast and low-latency locks)
var _no_room := false              # --port-no-room (tests: local network only)
var _room_only := ""               # --port-room-only=mqtt|ntfy (tests: one kind of meeting point)
var _room: RefCounted              # RoomSignal while hosting or joining by code
var _rtc_server: WebRTCMultiplayerPeer
var _host_pcs := {}                # host: room session id -> {pc, pid}
var _rtc_client: WebRTCMultiplayerPeer
var _rtc_pc: WebRTCPeerConnection
var _rtc_pid := 0
var _host_sid := ""                # joiner: the host's room session id, once it answered
var _offer := {}
var _offer_at := 0.0
var _via_room := false             # this client's connection is the WebRTC one
var _stun := {}
var client_vid := 0                # joiner: our player id for SteamMultiplayerPeer (kept across reconnects)
var _rejoining := false            # joiner: the connection to the host dropped, a new one is being made
var _reconnect_peer: MultiplayerPeer
var _block_reconnect_until := 0.0  # dev (--net-drop-block): reconnects are not offered until then
var _stun_started := -1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000       # read the network before the game's scripts run this frame
	_load_identity()
	var settings := get_node_or_null(^"/root/PortSettings")
	if settings:
		lan_enabled = settings.get_value("multiplayer", "lan") != "off"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port-net-host="):
			var v := arg.trim_prefix("--port-net-host=")
			_direct = {"ip": v.get_slice(":", 0), "port": int(v.get_slice(":", 1)) if v.contains(":") else GAME_PORT}
		elif arg == "--port-no-lan":
			lan_enabled = false
		elif arg == "--port-no-room":
			_no_room = true
		elif arg.begins_with("--port-room-only="):
			_room_only = arg.trim_prefix("--port-room-only=")
	if OS.get_name() == "Android" and ClassDB.class_exists("JavaClassWrapper"):
		_lock = JavaClassWrapper.wrap("port.net.NetLock")
	online_available = ClassDB.class_exists("WebRTCPeerConnection") and ClassDB.can_instantiate("WebRTCPeerConnection") \
			and WebRTCPeerConnection.new().initialize({}) == OK
	print("[port] multiplayer: local network %s, internet %s, player %s (%d)" % ["on" if lan_enabled else "off",
			"available" if online_available else "not available (no WebRTC)", my_name, my_id])


# --- identity --------------------------------------------------------------------------------------------------------
func _load_identity() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port-player="):  # tests: several copies on one machine, each its own player
			my_name = _clean_name(arg.trim_prefix("--port-player="))
			my_id = _positive_id(my_name.hash() * 2654435761)
			return
	var cfg := ConfigFile.new()
	var path := "user://port/player.cfg"
	DirAccess.make_dir_recursive_absolute("user://port")
	cfg.load(path)
	my_id = int(cfg.get_value("player", "id", 0))
	if my_id <= 0:
		my_id = _positive_id(Crypto.new().generate_random_bytes(8).decode_s64(0))
		cfg.set_value("player", "id", my_id)
		cfg.save(path)
	my_name = "Player %04d" % (my_id % 10000)
	var settings := get_node_or_null(^"/root/PortSettings")
	if settings:
		var n: String = settings.get_value("multiplayer", "nickname")
		if n.strip_edges() != "":
			my_name = _clean_name(n)


static func _positive_id(v: int) -> int:
	v = v & 0x0FFFFFFFFFFFFFFF     # positive, and far from Steam's id range
	return v if v > 0 else 1


static func _clean_name(s: String) -> String:
	var out := ""
	for c in s.strip_edges():
		if c.unicode_at(0) >= 32 and c not in "[]<>{}":
			out += c
	return out.substr(0, 24) if out != "" else "Player"


static func new_lobby_id() -> int:
	# 18 digits, because the game's "join with pasted ID" takes exactly 18 characters (a Steam lobby id's length).
	var b := Crypto.new().generate_random_bytes(8)
	return 100000000000000000 + absi(b.decode_s64(0)) % 900000000000000000


static func game_version() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var g: Node = tree.root.get_node_or_null(^"Globals") if tree else null
	return str(g.get("game_version")) if g else ""


# --- hosting ---------------------------------------------------------------------------------------------------------
func host_lobby(limit: int) -> void:
	leave_lobby()
	_server = ENetMultiplayerPeer.new()
	var err := FAILED
	for i in 10:
		err = _server.create_server(GAME_PORT + i, MAX_CLIENTS)
		if err == OK:
			_server_port = GAME_PORT + i
			break
	if err != OK:
		_server = null
		push_warning("[port] cannot open a game port (%d-%d busy?)" % [GAME_PORT, GAME_PORT + 9])
		lobby_created.emit.call_deferred(false, 0)
		return
	lobby_id = new_lobby_id()
	owner_id = my_id
	is_host = true
	joinable = true
	member_limit = clampi(limit, 2, 5)
	if lan_enabled:
		_announce = PacketPeerUDP.new()
		_announce.set_broadcast_enabled(true)
		_announce_timer = 0.0
	if online_available and not _no_room:
		_step("multiplayer peer (host)")
		_rtc_server = WebRTCMultiplayerPeer.new()
		_step("create_server")
		_rtc_server.create_server()
		_resolve_stun()
		_start_room(lobby_id)
	_set_locks(true)
	print("[port] hosting lobby on port %d (local network %s, internet room %s)" % [_server_port,
			"announced" if _announce else "not announced", "on" if _room else "off"])
	lobby_created.emit.call_deferred(true, lobby_id)


## The listening server, for SteamMultiplayerPeer.create_host(). Once only.
func take_host_peer() -> MultiplayerPeer:
	var s := _server
	_server = null
	return s


## The host's other connections (players over the internet), added next to the local one.
func host_extra_peers() -> Array:
	return [_rtc_server] if _rtc_server else []


func players_in_lobby() -> int:
	var nm := get_node_or_null(^"/root/NetworkManager")
	if nm and nm.get("active_backend"):
		return nm.active_backend.connected_players.size()
	return 1


# --- joining ---------------------------------------------------------------------------------------------------------
func join_lobby(id: int) -> void:
	leave_lobby()
	_joining = id
	_join_started = _now()
	start_browsing()
	if online_available and not _no_room and _direct.is_empty() and not (_found.has(id) and _found[id].owner == 0):
		_resolve_stun()
		_start_room(id)
	print("[port] joining a lobby (local network%s)" % [" and internet room" if _room else ""])


## A lobby reached by address (networks that block broadcasts): registered under a new id, which the game then
## joins like any other lobby.
func add_address(ip: String, port: int = GAME_PORT) -> int:
	var id := new_lobby_id()
	_found[id] = {"ip": ip, "port": port, "owner": 0, "name": ip, "players": 0, "limit": 4, "version": "",
			"joinable": true, "seen": _now() + 3600.0}
	return id


func _finish_join(id: int, info: Dictionary) -> void:
	_joining = 0
	stop_browsing()
	if not info.get("joinable", true):
		lobby_joined.emit(id, ENTER_ERROR)
		return
	if int(info.get("players", 0)) >= int(info.get("limit", 4)) + 1:
		lobby_joined.emit(id, ENTER_FULL)
		return
	_target = {"ip": info.ip, "port": info.port}
	client_vid = randi_range(2, 0x7FFFFFFF)
	_via_room = false
	_close_client_rtc()
	_stop_room()
	lobby_id = id
	owner_id = int(info.get("owner", 0))
	is_host = false
	_set_locks(true)
	print("[port] lobby found, connecting to its host")
	lobby_joined.emit(id, ENTER_SUCCESS)


## A client connection to the lobby's host, for SteamMultiplayerPeer.create_client().
func make_client_peer() -> MultiplayerPeer:
	if _via_room:
		return _rtc_client
	if _target.is_empty():
		return null
	var p := ENetMultiplayerPeer.new()
	if p.create_client(_target.ip, _target.port) != OK:
		return null
	return p


func leave_lobby() -> void:
	if _server:
		_server.close()
		_server = null
	_announce = null
	_stop_room()
	_close_client_rtc()
	for sid in _host_pcs:
		_host_pcs[sid].pc.close()
	_host_pcs.clear()
	if _rtc_server:
		_rtc_server.close()
		_rtc_server = null
	_via_room = false
	_rtc_client = null
	_rejoining = false
	_reconnect_peer = null
	_target = {}
	lobby_id = 0
	owner_id = 0
	is_host = false
	if _joining:
		_joining = 0
		stop_browsing()
	_set_locks(false)


# --- the lobby list (local network) ---------------------------------------------------------------------------------
func start_browsing() -> void:
	_browsing += 1
	if _listen or not lan_enabled:
		return
	_listen = PacketPeerUDP.new()
	if _listen.bind(DISCOVERY_PORT) != OK:
		push_warning("[port] lobby discovery port %d is busy" % DISCOVERY_PORT)
		_listen = null
	_set_locks(lobby_id != 0)


func stop_browsing() -> void:
	_browsing = maxi(0, _browsing - 1)
	if _browsing == 0 and _listen:
		_listen.close()
		_listen = null
		_set_locks(lobby_id != 0)


## Lobbies heard on this network, newest first: [{lobby, name, players, limit, compatible, joinable}].
func lobbies() -> Array:
	var out := []
	var mine := game_version()
	for id in _found:
		var f: Dictionary = _found[id]
		if f.owner == 0:
			continue
		out.append({"lobby": id, "name": f.name, "players": f.players, "limit": f.limit, "joinable": f.joinable,
				"compatible": f.version == mine})
	return out


func _process(delta: float) -> void:
	if _announce and is_host:
		_announce_timer -= delta
		if _announce_timer <= 0.0:
			_announce_timer = ANNOUNCE_EVERY
			_send_announcement()
	if _listen:
		while _listen.get_available_packet_count() > 0:
			var raw := _listen.get_packet()
			_heard(raw, _listen.get_packet_ip())
	var now := _now()
	var changed := false
	for id in _found.keys():
		if now - float(_found[id].seen) > FOUND_TTL:
			_found.erase(id)
			changed = true
	if changed:
		lobbies_changed.emit()
	if _room:
		_room.poll()
		_poll_stun()
		_poll_room_join()
	if _rtc_client and not _via_room:
		_rtc_client.poll()        # until the game's peer takes it over
	if _via_room and _room and _rtc_client and _rtc_client.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		print("[port] connected to the host over the internet")
		_stop_room()              # a client needs the room only to connect
	if _joining:
		if _found.has(_joining):
			_finish_join(_joining, _found[_joining])
		elif not _direct.is_empty():
			_finish_join(_joining, {"ip": _direct.ip, "port": _direct.port, "owner": 0, "joinable": true})
		elif _host_sid != "":
			_finish_room_join()
		elif now - _join_started > (ROOM_JOIN_TIMEOUT if _room else JOIN_WAIT):
			var id := _joining
			_joining = 0
			stop_browsing()
			_stop_room()
			_close_client_rtc()
			print("[port] lobby not found (local network%s)" % [" and internet room" if online_available and not _no_room else ""])
			lobby_joined.emit(id, ENTER_DOESNT_EXIST)


func _send_announcement() -> void:
	var msg := JSON.stringify({"app": APP, "p": PROTOCOL, "lobby": str(lobby_id), "owner": str(my_id), "name": my_name,
			"port": _server_port, "players": players_in_lobby(), "limit": member_limit, "ver": game_version(),
			"join": joinable}).to_utf8_buffer()
	for dest in _broadcast_addresses():
		_announce.set_dest_address(dest, DISCOVERY_PORT)
		_announce.put_packet(msg)


## The limited broadcast address, each private IPv4 network's /24 broadcast (some phones drop 255.255.255.255) and
## this machine itself (two copies on one PC).
static func _broadcast_addresses() -> Array:
	var out := ["255.255.255.255", "127.0.0.1"]
	for a in IP.get_local_addresses():
		var p := String(a).split(".")
		if p.size() == 4 and (p[0] == "10" or (p[0] == "192" and p[1] == "168")
				or (p[0] == "172" and int(p[1]) >= 16 and int(p[1]) < 32)):
			var b := "%s.%s.%s.255" % [p[0], p[1], p[2]]
			if b not in out:
				out.append(b)
	return out


func _heard(raw: PackedByteArray, ip: String) -> void:
	if raw.size() > 1024:
		return
	var m = JSON.parse_string(raw.get_string_from_utf8())
	if not (m is Dictionary) or m.get("app") != APP or int(m.get("p", 0)) != PROTOCOL:
		return
	var id := int(str(m.get("lobby", "0")))
	if id <= 0 or id == lobby_id:
		return
	var known := _found.has(id)
	var prev: Dictionary = _found.get(id, {})
	# The same lobby arrives once per broadcast address; keep a real network address over this machine's loopback.
	if known and ip.begins_with("127.") and not String(prev.ip).begins_with("127."):
		ip = prev.ip
	_found[id] = {"ip": ip, "port": clampi(int(m.get("port", GAME_PORT)), 1, 65535), "owner": int(str(m.get("owner", "0"))),
			"name": _clean_name(str(m.get("name", ""))), "players": int(m.get("players", 0)),
			"limit": int(m.get("limit", 4)), "version": str(m.get("ver", "")), "joinable": bool(m.get("join", true)),
			"seen": _now()}
	if not known or prev.get("players") != _found[id].players or prev.get("joinable") != _found[id].joinable:
		lobbies_changed.emit()


# --- chat and voice (src/net/chat.gd, voice.gd): RPCs on this node, which every copy has at the same path ----------
## Members send to the host; the host checks the sender and the limits, delivers to itself and forwards to the others
## (the same star as the game). Text is plain and short; voice frames are small and sent without resends.
func in_session() -> bool:
	return lobby_id != 0 and multiplayer.has_multiplayer_peer() and multiplayer.multiplayer_peer is SteamMultiplayerPeer 			and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func my_peer() -> int:
	return multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 0


func member_name(peer: int) -> String:
	var nm := get_node_or_null(^"/root/NetworkManager")
	if nm and nm.get("active_backend"):
		var info: Dictionary = nm.active_backend.connected_players.get(peer, {})
		if info.has("name"):
			return _clean_name(str(info.name))
	return "Player"


func send_chat(text: String) -> void:
	if not in_session():
		return
	if multiplayer.is_server():
		_deliver_chat(1, text)
	else:
		_chat_to_host.rpc_id(1, text)


func send_voice(seq: int, frame: PackedByteArray) -> void:
	if not in_session():
		return
	if multiplayer.is_server():
		_deliver_voice(1, seq, frame)
	else:
		_voice_to_host.rpc_id(1, seq, frame)


var _chat_times := {}              # host: peer -> [times]
var _voice_count := {}             # host: peer -> [second, count]


@rpc("any_peer", "call_remote", "reliable")
func _chat_to_host(text: String) -> void:
	if not multiplayer.is_server():
		return
	var from := multiplayer.get_remote_sender_id()
	var now := _now()
	var times: Array = _chat_times.get(from, [])
	times = times.filter(func(t2: float) -> bool: return now - t2 < 10.0)
	if times.size() >= CHAT_PER_10S:
		return
	times.append(now)
	_chat_times[from] = times
	_deliver_chat(from, text)


func _deliver_chat(from: int, text: String) -> void:
	text = clean_chat(text)
	if text == "":
		return
	chat_received.emit(from, text)
	_chat_out.rpc(from, text)


@rpc("authority", "call_remote", "reliable")
func _chat_out(from: int, text: String) -> void:
	chat_received.emit(from, clean_chat(text))


@rpc("any_peer", "call_remote", "unreliable")
func _voice_to_host(seq: int, frame: PackedByteArray) -> void:
	if not multiplayer.is_server() or frame.size() > MAX_VOICE_FRAME:
		return
	var from := multiplayer.get_remote_sender_id()
	var sec := int(_now())
	var c: Array = _voice_count.get(from, [sec, 0])
	if c[0] != sec:
		c = [sec, 0]
	c[1] += 1
	_voice_count[from] = c
	if c[1] > VOICE_PER_SEC:
		return
	_deliver_voice(from, seq, frame)


func _deliver_voice(from: int, seq: int, frame: PackedByteArray) -> void:
	if from != 1:
		voice_received.emit(from, seq, frame)
	for p in multiplayer.get_peers():
		if p != from:
			_voice_out.rpc_id(p, from, seq & 0xFFFF, frame)


@rpc("authority", "call_remote", "unreliable")
func _voice_out(from: int, seq: int, frame: PackedByteArray) -> void:
	if frame.size() <= MAX_VOICE_FRAME:
		voice_received.emit(from, seq, frame)


## Plain text only: no control characters, one line, at most 200 characters.
static func clean_chat(t: String) -> String:
	var out := ""
	for ch in t.strip_edges():
		if ch.unicode_at(0) >= 32:
			out += ch
	return out.substr(0, MAX_CHAT)


# --- internet: the room and WebRTC --------------------------------------------------------------------------------------
func _start_room(id: int) -> void:
	_stop_room()
	_room = RoomSignal.new(str(id))
	_room.message.connect(_on_room)
	_room.start(RoomSignal.BROKERS if _room_only != "ntfy" else [], _room_only != "mqtt")


func _stop_room() -> void:
	if _room:
		_room.stop()
		_room = null


func _new_pc() -> WebRTCPeerConnection:
	_step("new connection object")
	var pc := WebRTCPeerConnection.new()
	var urls := _stun_urls()
	_step("initialize (STUN %s)" % [urls])
	pc.initialize({"iceServers": [{"urls": urls}] if not urls.is_empty() else []})
	return pc


## One line before each call into the WebRTC library: a tester's game froze inside one of them (Huawei, Android 10);
## the log is flushed per line, so the last line names the call that hung.
static func _step(what: String) -> void:
	print("[port] webrtc: %s" % what)


func _close_client_rtc() -> void:
	if _rtc_client and not _via_room:
		_rtc_client.close()
	if not _via_room:
		_rtc_client = null
	_rtc_pc = null
	_host_sid = ""
	_offer = {}


## Joining: after LAN_FIRST without an answer on the local network, one WebRTC connection to the host (peer 1),
## offered to the room; resent until the host answers.
func _poll_room_join() -> void:
	if is_host or (_joining == 0 and not _rejoining) or _room == null or _room.connected_count() == 0 or not _stun_done():
		return
	if _now() - _join_started < LAN_FIRST:
		return
	if _rtc_client == null:
		_rtc_pid = client_vid if _rejoining else randi_range(2, 0x7FFFFFFF)
		client_vid = _rtc_pid
		print("[port] room: starting the connection (%d room servers, STUN %d)" % [_room.connected_count(), _stun_urls().size()])
		_step("multiplayer peer")
		_rtc_client = WebRTCMultiplayerPeer.new()
		_step("create_client")
		_rtc_client.create_client(_rtc_pid)
		_rtc_pc = _new_pc()
		var pc := _rtc_pc
		pc.session_description_created.connect(func(type: String, sdp: String) -> void:
			_step("%s made, set_local_description" % type)
			pc.set_local_description(type, sdp)
			_step("local description set")
			if type == "offer":
				_offer = {"t": "sdp", "type": "offer", "sdp": _strip_host_candidates(sdp), "pid": _rtc_pid,
						"ver": game_version(), "re": _rejoining}
				_offer_at = _now()
				_room.send("", _offer))
		pc.ice_candidate_created.connect(func(media: String, index: int, cand: String) -> void:
			if " typ host" not in cand and _room:
				_room.send(_host_sid, {"t": "cand", "media": media, "index": index, "name": cand}))
		_step("add_peer")
		_rtc_client.add_peer(pc, 1)
		_step("create_offer")
		pc.create_offer()
		_step("create_offer returned")
		if _rejoining:
			_reconnect_peer = _rtc_client     # SteamMultiplayerPeer takes it and polls it
		print("[port] room: asking the host to connect (%d room servers, STUN %d)" % [_room.connected_count(), _stun_urls().size()])
		return
	if _host_sid == "" and not _offer.is_empty() and _now() - _offer_at > OFFER_RETRY:
		_offer_at = _now()
		_room.send("", _offer)


func _finish_room_join() -> void:
	var id := _joining
	_joining = 0
	stop_browsing()
	_via_room = true
	lobby_id = id
	owner_id = 0
	is_host = false
	_set_locks(true)
	print("[port] the host answered through the internet room, connecting directly")
	lobby_joined.emit(id, ENTER_SUCCESS)


func _on_room(from: String, m: Dictionary) -> void:
	var t := str(m.get("t", ""))
	if is_host:
		if not _host_pcs.has(from):
			var re := bool(m.get("re", false))    # a player of this lobby coming back after a drop
			if t != "sdp" or str(m.get("type", "")) != "offer" or _rtc_server == null or not (joinable or re):
				return
			if str(m.get("ver", "")) != game_version() or _host_pcs.size() >= MAX_CLIENTS:
				return
			var pid := int(m.get("pid", 0))
			if pid < 2 or pid > 0x7FFFFFFF:
				return
			if re and _rtc_server.has_peer(pid):
				_rtc_server.remove_peer(pid)      # the dead connection (SteamMultiplayerPeer holds the seat)
			for sid in _host_pcs.keys():
				if _host_pcs[sid].pid == pid:
					_host_pcs[sid].pc.close()
					_host_pcs.erase(sid)
			print("[port] room: a player asks to connect (STUN %d)" % _stun_urls().size())
			var pc := _new_pc()
			pc.session_description_created.connect(func(type: String, sdp: String) -> void:
				_step("%s made, set_local_description" % type)
				pc.set_local_description(type, sdp)
				_step("local description set")
				if _room:
					_room.send(from, {"t": "sdp", "type": type, "sdp": _strip_host_candidates(sdp)}))
			pc.ice_candidate_created.connect(func(media: String, index: int, cand: String) -> void:
				if " typ host" not in cand and _room:
					_room.send(from, {"t": "cand", "media": media, "index": index, "name": cand}))
			_step("add_peer")
			if _rtc_server.add_peer(pc, pid) != OK:
				return
			_host_pcs[from] = {"pc": pc, "pid": pid}
			_step("set_remote_description (offer)")
			pc.set_remote_description("offer", str(m.get("sdp", "")))
			_step("set_remote_description returned")
			print("[port] room: a player is connecting over the internet")
			return
		if t == "cand":
			_host_pcs[from].pc.add_ice_candidate(str(m.get("media", "")), int(m.get("index", 0)), str(m.get("name", "")))
		return
	if _rtc_pc == null:
		return
	if _host_sid == "":
		if t == "sdp" and str(m.get("type", "")) == "answer":
			_host_sid = from
			print("[port] room: the host answered")
			_step("set_remote_description (answer)")
			_rtc_pc.set_remote_description("answer", str(m.get("sdp", "")))
			_step("set_remote_description returned")
		return
	if from == _host_sid and t == "cand":
		_rtc_pc.add_ice_candidate(str(m.get("media", "")), int(m.get("index", 0)), str(m.get("name", "")))


# --- reconnecting after a drop (SteamMultiplayerPeer asks; see its header) ---------------------------------------------
## A new connection to the same host, the same way as before: the host's address on the local network, or a new WebRTC
## offer through the room (with our player id, marked as a reconnect).
func start_reconnect() -> void:
	if is_host or lobby_id == 0:
		return
	if _via_room:
		if _rejoining and _room:
			return                            # the offer is still being resent
		_rejoining = true
		_rtc_client = null
		_rtc_pc = null
		_host_sid = ""
		_offer = {}
		_join_started = _now() - LAN_FIRST
		_resolve_stun()
		_start_room(lobby_id)
		print("[port] reconnecting through the internet room")
		return
	_rejoining = true
	var p := ENetMultiplayerPeer.new()
	if not _target.is_empty() and p.create_client(_target.ip, _target.port) == OK:
		_reconnect_peer = p
		print("[port] reconnecting on the local network")


func take_reconnect_peer() -> MultiplayerPeer:
	if _now() < _block_reconnect_until:
		return null
	var p := _reconnect_peer
	_reconnect_peer = null
	return p


func reconnect_done() -> void:
	_rejoining = false
	_reconnect_peer = null
	if not is_host and _via_room:
		_stop_room()


## Dev: drop the connection to the host as a network failure would (no goodbye); block_seconds keeps reconnects away.
func debug_drop(block_seconds: float = 0.0) -> void:
	var p := multiplayer.multiplayer_peer
	if is_host or not (p is SteamMultiplayerPeer):
		return
	_block_reconnect_until = _now() + block_seconds
	p.debug_drop()


static func _strip_host_candidates(sdp: String) -> String:
	var out := PackedStringArray()
	for line in sdp.split("\n"):
		if line.begins_with("a=candidate:") and " typ host" in line:
			continue
		out.append(line)
	return "\n".join(out)


# STUN server addresses, looked up in the background (a blocking lookup inside the WebRTC library froze the game on
# networks where lookups hang: Buckshot port tester report).
func _resolve_stun() -> void:
	if _stun_started >= 0.0 and (not _stun_urls().is_empty() or _now() - _stun_started < 60.0):
		return
	_stun_started = _now()
	for u in STUN:
		var rest: String = u.trim_prefix("stun:")
		var host := rest.get_slice(":", 0)
		_stun[u] = {"host": host, "port": rest.get_slice(":", 1), "ip": "", "state": 0,
				"rid": IP.resolve_hostname_queue_item(host, IP.TYPE_IPV4)}


func _poll_stun() -> void:
	for u in _stun:
		var e: Dictionary = _stun[u]
		if e.state != 0:
			continue
		var st := IP.get_resolve_item_status(e.rid)
		if st == IP.RESOLVER_STATUS_WAITING and _now() - _stun_started < STUN_WAIT:
			continue
		if st == IP.RESOLVER_STATUS_DONE:
			e.ip = str(IP.get_resolve_item_address(e.rid))
		e.state = 1 if e.ip != "" else 2
		IP.erase_resolve_item(e.rid)
		print("[port] STUN server %s: %s" % [e.host, ("found " + e.ip) if e.state == 1 else "could not be looked up"])


func _stun_done() -> bool:
	if not _stun_urls().is_empty() or _now() - _stun_started >= STUN_WAIT:
		return true
	for u in _stun:
		if _stun[u].state == 0:
			return false
	return true


func _stun_urls() -> Array:
	var out := []
	for u in STUN:
		var e: Dictionary = _stun.get(u, {})
		if e.get("state", 0) == 1:
			out.append("stun:%s:%s" % [e.ip, e.port])
	return out


# --- Android Wi-Fi locks ---------------------------------------------------------------------------------------------
## Multicast lock while listening for lobbies (phones drop broadcasts without it), low-latency Wi-Fi while in a lobby.
func _set_locks(in_lobby: bool) -> void:
	if _lock == null:
		return
	_lock.setListening(_listen != null)
	_lock.setInLobby(in_lobby)


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
