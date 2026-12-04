## Steam stub - original code, GPL-3.0-or-later. Adapted from Buckdroid Roulette's src/platform/steam_stub.gd.
##
## The PC game loads the GodotSteam GDExtension, which gives scripts a global `Steam` object. Our builds do not load
## it (there is no Steam on Android, and desktop test builds must not sign in to the developer's Steam account), so
## the installer registers this script as an autoload named "Steam". The game's scripts then compile and run
## unchanged against it.
##
## Behaviour:
##   - steamInitEx() reports success while our multiplayer (PortNet, src/net/session.gd) is loaded, so the game's own
##     Host / Join buttons work; nothing ever connects to Steam.
##   - Lobbies are PortNet's: createLobby / joinLobby / leaveLobby / getLobbyOwner / setLobbyJoinable go there, and its
##     results come back as the Steam signals the game's Steam backend listens to. The player id and name are PortNet's
##     (a random id kept on the device, the launcher's nickname).
##   - The invite button (activateGameOverlayInviteDialog) copies the lobby's code and shows it (src/net/join_menu.gd).
##   - Achievements and the two statistics are kept on this device by the Platform autoload (src/platform/platform.gd).
##
## It only provides the names Machine Party v2.1.2 uses (listed in docs/MULTIPLAYER_NOTES.md). Enum values follow the
## public Steamworks headers.
extends Node

# --- signals the game connects to ----------------------------------------------------------------------------------
signal join_requested(lobby_id: int, friend_id: int)
signal lobby_created(connect: int, lobby_id: int)
signal lobby_joined(lobby_id: int, permissions: int, locked: bool, response: int)
signal lobby_match_list(lobbies: Array)

# --- enums and constants (Steamworks values) -----------------------------------------------------------------------
enum LobbyType { LOBBY_TYPE_PRIVATE, LOBBY_TYPE_FRIENDS_ONLY, LOBBY_TYPE_PUBLIC, LOBBY_TYPE_INVISIBLE }
enum LobbyComparison {
	LOBBY_COMPARISON_EQUAL_TO_OR_LESS_THAN = -2, LOBBY_COMPARISON_LESS_THAN = -1, LOBBY_COMPARISON_EQUAL = 0,
	LOBBY_COMPARISON_GREATER_THAN = 1, LOBBY_COMPARISON_EQUAL_TO_GREATER_THAN = 2, LOBBY_COMPARISON_NOT_EQUAL = 3,
}
const LOBBY_DISTANCE_FILTER_CLOSE := 0
const LOBBY_DISTANCE_FILTER_DEFAULT := 1
const LOBBY_DISTANCE_FILTER_FAR := 2
const LOBBY_DISTANCE_FILTER_WORLDWIDE := 3
const CHAT_ROOM_ENTER_RESPONSE_SUCCESS := 1
const CHAT_ROOM_ENTER_RESPONSE_DOESNT_EXIST := 2
const CHAT_ROOM_ENTER_RESPONSE_NOT_ALLOWED := 3
const CHAT_ROOM_ENTER_RESPONSE_FULL := 4
const CHAT_ROOM_ENTER_RESPONSE_ERROR := 5
const CHAT_ROOM_ENTER_RESPONSE_BANNED := 6
const CHAT_ROOM_ENTER_RESPONSE_LIMITED := 7
const CHAT_ROOM_ENTER_RESPONSE_CLAN_DISABLED := 8
const CHAT_ROOM_ENTER_RESPONSE_COMMUNITY_BAN := 9
const CHAT_ROOM_ENTER_RESPONSE_MEMBER_BLOCKED_YOU := 10
const CHAT_ROOM_ENTER_RESPONSE_YOU_BLOCKED_MEMBER := 11

const STEAM_API_INIT_RESULT_NO_STEAM_CLIENT := 2
const LOCAL_ID := 0
const LOCAL_NAME := "Player"


func _platform() -> Node:
	return get_node_or_null(^"/root/PortPlatform")


func _net() -> Node:
	return get_node_or_null(^"/root/PortNet")


func _ready() -> void:
	var net := _net()
	if net:
		net.lobby_created.connect(func(ok: bool, id: int) -> void:
			lobby_created.emit(1 if ok else 2, id))   # k_EResultOK / k_EResultFail
		net.lobby_joined.connect(func(id: int, response: int) -> void:
			lobby_joined.emit(id, 0, false, response))


# --- core ----------------------------------------------------------------------------------------------------------
func steamInitEx(_app_id: int = 0, _embed_callbacks: bool = false) -> Dictionary:
	if _net():
		return {"status": 0, "verbal": "Multiplayer by Party Port (no Steam)."}
	return {"status": STEAM_API_INIT_RESULT_NO_STEAM_CLIENT, "verbal": "Steam is not used by this port (local play only)."}

func run_callbacks() -> void:
	pass

func getSteamID() -> int:
	var net := _net()
	return net.my_id if net else LOCAL_ID

func getFriendPersonaName(steam_id: int) -> String:
	var net := _net()
	return net.my_name if net and steam_id == net.my_id else LOCAL_NAME

func activateGameOverlayInviteDialog(lobby_id: int) -> void:
	var menu := get_node_or_null(^"/root/PortJoinMenu")
	if menu:
		menu.show_invite(lobby_id)

# --- achievements and statistics (kept on the device) --------------------------------------------------------------
func getAchievement(api_name: String) -> Dictionary:
	var p := _platform()
	return {"ret": true, "achieved": p != null and p.is_achievement_unlocked(api_name)}

## Bots in a local game: achievements and statistics stay as they are (src/bots/bots.gd).
func _bots_block() -> bool:
	var b := get_node_or_null(^"/root/PortBots")
	return b != null and b.blocks_achievements()

func setAchievement(api_name: String) -> bool:
	if _bots_block():
		return true
	var p := _platform()
	if p:
		p.unlock_achievement(api_name)
	return true

func clearAchievement(api_name: String) -> bool:
	var p := _platform()
	if p:
		p.clear_achievement(api_name)
	return true

func getStatInt(stat_name: String) -> int:
	var p := _platform()
	return p.get_stat(stat_name) if p else 0

func setStatInt(stat_name: String, value: int) -> bool:
	if _bots_block():
		return true
	var p := _platform()
	if p:
		p.set_stat(stat_name, value)
	return true

func storeStats() -> bool:
	return true

func resetAllStats(achievements_too: bool) -> bool:
	var p := _platform()
	if p:
		p.reset_stats(achievements_too)
	return true

# --- lobbies (PortNet) ---------------------------------------------------------------------------------------------
func createLobby(_lobby_type: int, max_members: int) -> void:
	var net := _net()
	if net:
		net.host_lobby(max_members)
	else:
		lobby_created.emit.call_deferred(2, 0)

func joinLobby(lobby_id: int) -> void:
	var net := _net()
	if net:
		net.join_lobby(lobby_id)
	else:
		lobby_joined.emit.call_deferred(lobby_id, 0, false, CHAT_ROOM_ENTER_RESPONSE_ERROR)

func leaveLobby(_lobby_id: int) -> void:
	var net := _net()
	if net:
		net.leave_lobby()

func requestLobbyList() -> void:
	var net := _net()
	var ids := []
	if net:
		for l in net.lobbies():
			ids.append(l.lobby)
	lobby_match_list.emit.call_deferred(ids)

func addRequestLobbyListDistanceFilter(_filter: int) -> void:
	pass

func addRequestLobbyListStringFilter(_key: String, _value: String, _comparison: int) -> void:
	pass

func setLobbyData(_lobby_id: int, _key: String, _value: String) -> bool:
	return true

func setLobbyJoinable(_lobby_id: int, joinable: bool) -> bool:
	var net := _net()
	if net:
		net.joinable = joinable
	return net != null

func setLobbyType(_lobby_id: int, _lobby_type: int) -> bool:
	return true

func getLobbyOwner(_lobby_id: int) -> int:
	var net := _net()
	return net.owner_id if net else 0
