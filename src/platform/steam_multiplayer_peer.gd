## SteamMultiplayerPeer - original code, GPL-3.0-or-later.
##
## The game's Steam network backend (modules/multiplayer/backends/steam_backend.gd) creates a SteamMultiplayerPeer
## (a class from the steam-multiplayer-peer GDExtension, which our builds never load) and calls create_host() /
## create_client(owner_steam_id). The installer registers this script under that class name in the game's global
## class list, so the backend runs unchanged; it never talks to Steam.
##
## The traffic goes over our own connections instead, made by PortNet (src/net/session.gd): ENet on the local
## network, WebRTC over the internet. A host holds several connections at once (local and internet players in one
## lobby); Godot's SceneMultiplayer above it does the rest (RPCs, relaying between clients through the host, spawning).
##
## Dropped connections (a Wi-Fi hiccup, a phone switching networks): like the Buckshot port's REJOIN_GRACE, a player
## whose connection drops keeps their seat for HOLD seconds while their game reconnects by itself (local network
## or internet room, through PortNet); the game does not notice unless the time runs out. For that, players have ids
## of their own that survive a new connection (ENet gives each connection a new id): the joiner picks one (the same as
## its WebRTC peer id) and a secret, and says hello with both on every connection; the host answers welcome. Each packet
## carries one leading byte: 0 game data, 1 our control messages (JSON: hello, welcome, bye). While a seat is held, the
## reliable packets for it are kept and sent after the reconnect (unreliable ones are dropped); the joiner keeps its own
## the same way. Packets that were on their way when the connection died are lost, as in the Buckshot port.
## "bye" marks leaving on purpose (no hold); a host's bye sends its players back to the menu at once.
class_name SteamMultiplayerPeer
extends MultiplayerPeerExtension

const HOLD := 20.0                 # seconds a dropped player's seat is kept
const HELLO_WAIT := 10.0           # a new connection must say hello within this time
const QUEUE_MAX := 4000            # held packets per player at most
const K_DATA := 0
const K_CTL := 1

var _conns: Array[MultiplayerPeer] = []
var _routes := {}                  # player id -> {peer, id}: where that player is reached now
var _vid_of := {}                  # connection instance id -> {connection's own peer id -> player id}
var _pending := {}                 # host: "<instance>:<id>" -> {peer, id, since}: connected, no hello yet
var _held := {}                    # host: player id -> {since, queue}: dropped, waiting to come back
var _tokens := {}                  # host: player id -> the player's secret
var _kicked := {}                  # host: player ids being disconnected on purpose
var _inbox: Array = []             # [data, player id, channel, mode]
var _uid := 0
var _server := false
var _status := MultiplayerPeer.CONNECTION_DISCONNECTED
var _target := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel := 0
var _refusing := false
# joiner
var _token := ""
var _welcomed := false
var _lost_at := -1.0               # when the connection to the host dropped (-1: it did not)
var _attempt_at := 0.0
var _outq: Array = []              # [data, mode, channel] held while reconnecting
var _gen := 0                      # connection generation: signals of replaced connections are ignored
var _lost_events: Array = []       # disconnects seen during the inner polls, handled after their packets


func _net() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(^"PortNet") if tree else null


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func create_host(_virtual_port: int = 0) -> Error:
	var net := _net()
	var p: MultiplayerPeer = net.take_host_peer() if net else null
	if p == null:
		return ERR_CANT_CREATE
	_close()
	_server = true
	_uid = 1
	_status = MultiplayerPeer.CONNECTION_CONNECTED
	add_connection(p)
	for extra in net.host_extra_peers():   # players over the internet (WebRTC)
		add_connection(extra)
	return OK


func create_client(_owner_steam_id: int, _virtual_port: int = 0) -> Error:
	var net := _net()
	var p: MultiplayerPeer = net.make_client_peer() if net else null
	if p == null:
		return ERR_CANT_CONNECT
	_close()
	_server = false
	_uid = net.client_vid
	_token = Crypto.new().generate_random_bytes(16).hex_encode()
	_welcomed = false
	_lost_at = -1.0
	_status = MultiplayerPeer.CONNECTION_CONNECTING
	_attach_client(p)
	return OK


## Host: one more transport whose players join this lobby (local network, internet).
func add_connection(p: MultiplayerPeer) -> void:
	_conns.append(p)
	p.refuse_new_connections = _refusing
	p.peer_connected.connect(func(id: int) -> void:
		_pending["%d:%d" % [p.get_instance_id(), id]] = {"peer": p, "id": id, "since": _now()})
	p.peer_disconnected.connect(func(id: int) -> void: _lost_events.append([p, id]))


## Joiner: the connection to the host (a new one after a drop).
func _attach_client(p: MultiplayerPeer) -> void:
	for old in _conns:
		old.close()
	_conns = [p]
	_gen += 1
	var gen := _gen
	_attempt_at = _now()
	_vid_of = {p.get_instance_id(): {1: 1}}
	p.peer_connected.connect(func(id: int) -> void:
		if gen == _gen and id == 1:
			_send_ctl(p, 1, {"t": "hello", "vid": _uid, "token": _token, "re": _welcomed}))
	p.peer_disconnected.connect(func(id: int) -> void:
		if id == 1:
			_lost_events.append([null, gen]))


func _send_ctl(p: MultiplayerPeer, to: int, msg: Dictionary) -> void:
	var data := PackedByteArray([K_CTL])
	data.append_array(JSON.stringify(msg).to_utf8_buffer())
	p.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	p.transfer_channel = 0
	p.set_target_peer(to)
	p.put_packet(data)


static func _flush(p: MultiplayerPeer) -> void:
	if p is ENetMultiplayerPeer and p.host:
		p.host.flush()


# --- host: players arriving, dropping and coming back -----------------------------------------------------------------
func _on_ctl(p: MultiplayerPeer, from: int, msg: Dictionary) -> void:
	var t := str(msg.get("t", ""))
	if not _server:
		if t == "welcome":
			if not _welcomed:
				_welcomed = true
				_status = MultiplayerPeer.CONNECTION_CONNECTED
				peer_connected.emit(1)
			elif _lost_at >= 0.0:
				print("[port] reconnected to the host after %.1f s (%d held messages)" % [_now() - _lost_at, _outq.size()])
				_lost_at = -1.0
				var net := _net()
				if net:
					net.reconnect_done()
				for item in _outq:
					_put(p, 1, item[0], item[1], item[2])
				_outq.clear()
		elif t == "bye":
			print("[port] the host closed the lobby")
			_give_up()
		return
	var key := "%d:%d" % [p.get_instance_id(), from]
	if t == "hello" and _pending.has(key):
		_pending.erase(key)
		var vid := int(msg.get("vid", 0))
		var token := str(msg.get("token", ""))
		var known: bool = token != "" and _tokens.get(vid, "") == token
		if known and (_held.has(vid) or _routes.has(vid)):
			# Back after a drop (or a new connection before the host noticed the old one die).
			var old: Dictionary = _routes.get(vid, {})
			if not old.is_empty() and not (old.peer == p and old.id == from):
				_unmap(old.peer, old.id)
				old.peer.disconnect_peer(old.id, true)
			_map(p, from, vid)
			_send_ctl(p, from, {"t": "welcome"})
			var held: Dictionary = _held.get(vid, {})
			_held.erase(vid)
			for item in held.get("queue", []):
				_put(p, from, item[0], item[1], item[2])
			print("[port] player %d reconnected%s (%d held messages)" % [vid,
					" after %.1f s" % (_now() - held.since) if held.has("since") else "", held.get("queue", []).size()])
		elif vid >= 2 and vid <= 0x7FFFFFFF and not msg.get("re", false) and not _routes.has(vid) \
				and not _held.has(vid) and not _tokens.has(vid):
			_tokens[vid] = token
			_map(p, from, vid)
			_send_ctl(p, from, {"t": "welcome"})
			peer_connected.emit(vid)
		else:
			_send_ctl(p, from, {"t": "bye"})
			p.disconnect_peer(from)
	elif t == "bye":
		var vid := _vid_for(p, from)
		if vid != 0:
			_kicked[vid] = true                 # leaving on purpose: no hold
			p.disconnect_peer(from)


func _map(p: MultiplayerPeer, inner: int, vid: int) -> void:
	_routes[vid] = {"peer": p, "id": inner}
	var m: Dictionary = _vid_of.get(p.get_instance_id(), {})
	m[inner] = vid
	_vid_of[p.get_instance_id()] = m


func _unmap(p: MultiplayerPeer, inner: int) -> void:
	var m: Dictionary = _vid_of.get(p.get_instance_id(), {})
	m.erase(inner)


func _vid_for(p: MultiplayerPeer, inner: int) -> int:
	return int(_vid_of.get(p.get_instance_id(), {}).get(inner, 0))


func _inner_lost(p: MultiplayerPeer, inner: int) -> void:
	_pending.erase("%d:%d" % [p.get_instance_id(), inner])
	var vid := _vid_for(p, inner)
	if vid == 0:
		return                                  # a replaced connection, or one that never said hello
	_unmap(p, inner)
	var r: Dictionary = _routes.get(vid, {})
	if r.get("peer") != p or r.get("id") != inner:
		return
	_routes.erase(vid)
	if _kicked.has(vid) or _status != MultiplayerPeer.CONNECTION_CONNECTED:
		_drop_seat(vid)
		return
	_held[vid] = {"since": _now(), "queue": []}
	print("[port] lost player %d, holding the seat for %d s" % [vid, int(HOLD)])


func _drop_seat(vid: int) -> void:
	_held.erase(vid)
	_routes.erase(vid)
	_tokens.erase(vid)
	_kicked.erase(vid)
	peer_disconnected.emit(vid)


# --- joiner: losing the host and reconnecting -------------------------------------------------------------------------
func _client_lost(why: String) -> void:
	if _server or _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	if not _welcomed:
		_status = MultiplayerPeer.CONNECTION_DISCONNECTED   # never got in: the game's own failure path
		return
	if _lost_at >= 0.0:
		return                                  # a reconnect attempt failed; _poll tries again
	_lost_at = _now()
	print("[port] lost the connection to the host (%s), reconnecting for up to %d s" % [why, int(HOLD)])
	var net := _net()
	if net:
		net.start_reconnect()


## Dev (PortNet.debug_drop): the connection dies without a goodbye, as when the Wi-Fi goes.
func debug_drop() -> void:
	if _server or _conns.is_empty() or not _welcomed:
		return
	_gen += 1                               # its own signals are ignored from now on
	_conns[0].close()
	_client_lost("test drop")


func _give_up() -> void:
	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_outq.clear()
	_lost_at = -1.0
	var net := _net()
	if net:
		net.reconnect_done()
	if _welcomed:
		peer_disconnected.emit(1)


# --- MultiplayerPeerExtension ----------------------------------------------------------------------------------------
func _poll() -> void:
	for p in _conns:
		p.poll()
	for p in _conns:
		while p.get_available_packet_count() > 0:
			var from := p.get_packet_peer()
			var ch := p.get_packet_channel()
			var mode := p.get_packet_mode()
			var data := p.get_packet()
			if data.is_empty():
				continue
			if data[0] == K_CTL:
				var msg = JSON.parse_string(data.slice(1).get_string_from_utf8())
				if msg is Dictionary:
					_on_ctl(p, from, msg)
				continue
			var vid := _vid_for(p, from)
			if vid != 0:
				_inbox.append([data.slice(1), vid, ch, mode])
	# Disconnects come in during p.poll(), before the packets of that same poll are read: a goodbye sent just before
	# quitting arrives together with the disconnect, so disconnects are handled only now.
	var lost := _lost_events
	_lost_events = []
	for ev in lost:
		if ev[0] == null:
			if ev[1] == _gen:
				_client_lost("connection closed")
		else:
			_inner_lost(ev[0], ev[1])
	var now := _now()
	if _server:
		for key in _pending.keys():
			var e: Dictionary = _pending[key]
			if now - float(e.since) > HELLO_WAIT:
				_pending.erase(key)
				e.peer.disconnect_peer(e.id)
		for vid in _held.keys():
			if now - float(_held[vid].since) > HOLD:
				print("[port] player %d did not come back" % vid)
				_drop_seat(vid)
		return
	if _conns.is_empty():
		return
	var st := _conns[0].get_connection_status()
	if st == MultiplayerPeer.CONNECTION_DISCONNECTED and _lost_at < 0.0:
		_client_lost("connection failed")
	if _lost_at >= 0.0:
		if now - _lost_at > HOLD:
			print("[port] could not reconnect to the host")
			_give_up()
			return
		var net := _net()
		var p: MultiplayerPeer = net.take_reconnect_peer() if net else null
		if p:
			_attach_client(p)
		elif st == MultiplayerPeer.CONNECTION_DISCONNECTED and now - _attempt_at > 3.0 and net:
			_attempt_at = now
			net.start_reconnect()               # that attempt failed: another one


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _get_unique_id() -> int:
	return _uid


func _is_server() -> bool:
	return _server


func _is_server_relay_supported() -> bool:
	return true


## Leaving on purpose: tell the other side, so it does not hold a seat or try to reconnect.
func _say_bye() -> void:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if _server:
		for vid in _routes:
			_send_ctl(_routes[vid].peer, _routes[vid].id, {"t": "bye"})
	elif _welcomed and _lost_at < 0.0 and not _conns.is_empty():
		_send_ctl(_conns[0], 1, {"t": "bye"})
	for p in _conns:
		_flush(p)
	# A short linger with one more service: without it ENet tore the connection down before the goodbye left (tested),
	# and a joiner's ENet throws away packets that arrive together with the disconnect. 60 ms is more than a frame at
	# 30 fps, so the other side reads the goodbye before the disconnect.
	OS.delay_msec(60)
	for p in _conns:
		p.poll()
		_flush(p)


## Quitting the game never calls close(): Godot just releases the peer at shutdown (a PC host that quit left its
## players reconnecting for 20 s). The goodbye goes out here instead.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_say_bye()


func _close() -> void:
	_say_bye()
	for p in _conns:
		p.close()
	_conns.clear()
	_routes.clear()
	_vid_of.clear()
	_pending.clear()
	_held.clear()
	_tokens.clear()
	_kicked.clear()
	_inbox.clear()
	_outq.clear()
	_lost_events.clear()
	_welcomed = false
	_lost_at = -1.0
	_gen += 1
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED


func _disconnect_peer(peer: int, force: bool) -> void:
	if not _server:
		return
	_kicked[peer] = true
	if _held.has(peer):
		_drop_seat(peer)
		return
	var r: Dictionary = _routes.get(peer, {})
	if not r.is_empty():
		_send_ctl(r.peer, r.id, {"t": "bye"})
		_flush(r.peer)
		r.peer.disconnect_peer(r.id, force)


func _get_available_packet_count() -> int:
	if not _server and not _welcomed:
		return 0
	return _inbox.size()


func _get_packet_script() -> PackedByteArray:
	return _inbox.pop_front()[0] if not _inbox.is_empty() else PackedByteArray()


func _get_packet_peer() -> int:
	return _inbox[0][1] if not _inbox.is_empty() else 0


func _get_packet_channel() -> int:
	return _inbox[0][2] if not _inbox.is_empty() else 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return _inbox[0][3] if not _inbox.is_empty() else MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _put_packet_script(buffer: PackedByteArray) -> Error:
	var data := PackedByteArray([K_DATA])
	data.append_array(buffer)
	if not _server:
		if _conns.is_empty():
			return ERR_UNCONFIGURED
		if _lost_at >= 0.0 or not _welcomed:
			_hold(_outq, data)
			return OK
		return _put(_conns[0], 1, data, _mode, _channel)
	if _target > 0:
		_send_to(_target, data)
		return OK
	for vid in _routes.keys() + _held.keys():   # everyone (0), or everyone but one (-id)
		if _target < 0 and vid == -_target:
			continue
		_send_to(vid, data)
	return OK


func _send_to(vid: int, data: PackedByteArray) -> void:
	var r: Dictionary = _routes.get(vid, {})
	if not r.is_empty():
		_put(r.peer, r.id, data, _mode, _channel)
	elif _held.has(vid):
		_hold(_held[vid].queue, data)


func _hold(queue: Array, data: PackedByteArray) -> void:
	if _mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE and queue.size() < QUEUE_MAX:
		queue.append([data, _mode, _channel])


func _put(p: MultiplayerPeer, target: int, data: PackedByteArray, mode: int, channel: int) -> Error:
	p.transfer_mode = mode
	p.transfer_channel = channel
	p.set_target_peer(target)
	return p.put_packet(data)


func _set_target_peer(peer: int) -> void:
	_target = peer


func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _set_refuse_new_connections(enable: bool) -> void:
	_refusing = enable
	for p in _conns:
		p.refuse_new_connections = enable


func _is_refusing_new_connections() -> bool:
	return _refusing


func _get_max_packet_size() -> int:
	return 1 << 20
