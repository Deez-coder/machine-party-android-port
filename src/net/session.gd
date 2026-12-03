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
## Every device keeps a random player id (user://port/player.cfg) and shows the nickname from the launcher
## (multiplayer.ini nickname). The game itself checks its version when a player joins; the announcement carries it too.
extends Node

signal lobby_created(ok: bool, lobby_id: int)
signal lobby_joined(lobby_id: int, response: int)
signal lobbies_changed

const PROTOCOL := 1
const APP := "partyport"
const GAME_PORT := 47620
const DISCOVERY_PORT := 47630
const ANNOUNCE_EVERY := 1.0
const FOUND_TTL := 4.0             # a lobby not heard for this long leaves the list
const JOIN_WAIT := 6.0             # how long joining by code listens for the lobby
const MAX_CLIENTS := 8             # 4 players, spectators, and room for players reconnecting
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
	if OS.get_name() == "Android" and ClassDB.class_exists("JavaClassWrapper"):
		_lock = JavaClassWrapper.wrap("port.net.NetLock")
	print("[port] multiplayer: local network %s, player %s (%d)" % ["on" if lan_enabled else "off", my_name, my_id])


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
	_set_locks(true)
	print("[port] hosting lobby on port %d (local network %s)" % [_server_port, "announced" if _announce else "not announced"])
	lobby_created.emit.call_deferred(true, lobby_id)


## The listening server, for SteamMultiplayerPeer.create_host(). Once only.
func take_host_peer() -> MultiplayerPeer:
	var s := _server
	_server = null
	return s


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
	print("[port] joining a lobby on the local network")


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
	lobby_id = id
	owner_id = int(info.get("owner", 0))
	is_host = false
	_set_locks(true)
	print("[port] lobby found, connecting to its host")
	lobby_joined.emit(id, ENTER_SUCCESS)


## A client connection to the lobby's host, for SteamMultiplayerPeer.create_client().
func make_client_peer() -> MultiplayerPeer:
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
	if _joining:
		if _found.has(_joining):
			_finish_join(_joining, _found[_joining])
		elif not _direct.is_empty():
			_finish_join(_joining, {"ip": _direct.ip, "port": _direct.port, "owner": 0, "joinable": true})
		elif now - _join_started > JOIN_WAIT:
			var id := _joining
			_joining = 0
			stop_browsing()
			print("[port] lobby not found on the local network")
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


# --- Android Wi-Fi locks ---------------------------------------------------------------------------------------------
## Multicast lock while listening for lobbies (phones drop broadcasts without it), low-latency Wi-Fi while in a lobby.
func _set_locks(in_lobby: bool) -> void:
	if _lock == null:
		return
	_lock.setListening(_listen != null)
	_lock.setInLobby(in_lobby)


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
