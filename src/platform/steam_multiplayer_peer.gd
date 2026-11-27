## SteamMultiplayerPeer stand-in - original code, GPL-3.0-or-later.
##
## The game's Steam network backend declares a variable of type SteamMultiplayerPeer (from the steam-multiplayer-peer
## GDExtension), and the game's NetworkManager preloads that backend. Without the class, NetworkManager would not
## compile. The installer registers this script under the same class name in the game's global class list, so the
## backend compiles on any engine without the extension. The peer never connects: online play is disabled in this
## port. It never talks to Steam or to any network.
class_name SteamMultiplayerPeer
extends MultiplayerPeerExtension


func create_host(_virtual_port: int = 0) -> Error:
	return ERR_UNAVAILABLE

func create_client(_steam_id: int, _virtual_port: int = 0) -> Error:
	return ERR_UNAVAILABLE


# --- MultiplayerPeerExtension: an always-disconnected peer --------------------------------------------------------
func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return MultiplayerPeer.CONNECTION_DISCONNECTED

func _get_unique_id() -> int:
	return 1

func _poll() -> void:
	pass

func _close() -> void:
	pass

func _disconnect_peer(_peer: int, _force: bool) -> void:
	pass

func _get_available_packet_count() -> int:
	return 0

func _get_packet_script() -> PackedByteArray:
	return PackedByteArray()

func _put_packet_script(_buffer: PackedByteArray) -> Error:
	return ERR_UNAVAILABLE

func _get_max_packet_size() -> int:
	return 1 << 16

func _get_packet_peer() -> int:
	return 0

func _get_packet_channel() -> int:
	return 0

func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return MultiplayerPeer.TRANSFER_MODE_RELIABLE

func _set_target_peer(_peer: int) -> void:
	pass

func _is_server() -> bool:
	return false

func _is_server_relay_supported() -> bool:
	return false
