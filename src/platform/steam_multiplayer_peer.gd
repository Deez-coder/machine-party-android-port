## SteamMultiplayerPeer - original code, GPL-3.0-or-later.
##
## The game's Steam network backend (modules/multiplayer/backends/steam_backend.gd) creates a SteamMultiplayerPeer
## (a class from the steam-multiplayer-peer GDExtension, which our builds never load) and calls create_host() /
## create_client(owner_steam_id). The installer registers this script under that class name in the game's global
## class list, so the backend runs unchanged; it never talks to Steam.
##
## The traffic goes over our own connections instead, made by PortNet (src/net/session.gd): ENet on the local
## network, WebRTC over the internet. The peer can hold several connections at once (a host with players on the local network and, later,
## players over the internet through WebRTC), each with its own player ids; Godot's SceneMultiplayer above it does
## the rest (RPCs, relaying between clients through the host, spawning).
class_name SteamMultiplayerPeer
extends MultiplayerPeerExtension

var _peers: Array[MultiplayerPeer] = []
var _owner := {}                   # remote player id -> the connection that player is on
var _uid := 0
var _server := false
var _status := MultiplayerPeer.CONNECTION_DISCONNECTED
var _target := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel := 0
var _refusing := false


func _net() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(^"PortNet") if tree else null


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
	_uid = p.get_unique_id()
	_status = MultiplayerPeer.CONNECTION_CONNECTING
	add_connection(p)
	return OK


## A host takes connections from several transports (local network now, internet later).
func add_connection(p: MultiplayerPeer) -> void:
	_peers.append(p)
	p.refuse_new_connections = _refusing
	p.peer_connected.connect(func(id: int) -> void:
		_owner[id] = p
		peer_connected.emit(id))
	p.peer_disconnected.connect(func(id: int) -> void:
		if _owner.get(id) == p:
			_owner.erase(id)
			peer_disconnected.emit(id))


func _front() -> MultiplayerPeer:
	for p in _peers:
		if p.get_available_packet_count() > 0:
			return p
	return null


# --- MultiplayerPeerExtension ----------------------------------------------------------------------------------------
func _poll() -> void:
	for p in _peers:
		p.poll()
	if not _server and not _peers.is_empty():
		var st := _peers[0].get_connection_status()
		if st == MultiplayerPeer.CONNECTION_CONNECTED:
			_status = st
		elif st == MultiplayerPeer.CONNECTION_DISCONNECTED:
			_status = st


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _get_unique_id() -> int:
	return _uid


func _is_server() -> bool:
	return _server


func _is_server_relay_supported() -> bool:
	return true


func _close() -> void:
	for p in _peers:
		p.close()
	_peers.clear()
	_owner.clear()
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED


func _disconnect_peer(peer: int, force: bool) -> void:
	var p: MultiplayerPeer = _owner.get(peer)
	if p:
		p.disconnect_peer(peer, force)


func _get_available_packet_count() -> int:
	var n := 0
	for p in _peers:
		n += p.get_available_packet_count()
	return n


func _get_packet_script() -> PackedByteArray:
	var p := _front()
	return p.get_packet() if p else PackedByteArray()


func _get_packet_peer() -> int:
	var p := _front()
	return p.get_packet_peer() if p else 0


func _get_packet_channel() -> int:
	var p := _front()
	return p.get_packet_channel() if p else 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	var p := _front()
	return p.get_packet_mode() if p else MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _peers.is_empty():
		return ERR_UNCONFIGURED
	if not _server:
		return _put(_peers[0], _target, buffer)
	if _target > 0:
		var p: MultiplayerPeer = _owner.get(_target)
		return _put(p, _target, buffer) if p else ERR_INVALID_PARAMETER
	var err := OK
	for p in _peers:   # everyone (0), or everyone but one (-id): that one only on its own connection
		var t := _target if _target < 0 and _owner.get(-_target) == p else 0
		var e := _put(p, t, buffer)
		if e != OK:
			err = e
	return err


func _put(p: MultiplayerPeer, target: int, buffer: PackedByteArray) -> Error:
	p.transfer_mode = _mode
	p.transfer_channel = _channel
	p.set_target_peer(target)
	return p.put_packet(buffer)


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
	for p in _peers:
		p.refuse_new_connections = enable


func _is_refusing_new_connections() -> bool:
	return _refusing


func _get_max_packet_size() -> int:
	return 1 << 20
