## Steam stub - original code, GPL-3.0-or-later. Adapted from Buckdroid Roulette's src/platform/steam_stub.gd.
##
## The PC game loads the GodotSteam GDExtension, which gives scripts a global `Steam` object. Our builds do not load
## it (there is no Steam on Android, and desktop test builds must not sign in to the developer's Steam account), so
## the installer registers this script as an autoload named "Steam". The game's scripts then compile and run
## unchanged against it.
##
## Behaviour:
##   - steamInitEx() reports "no Steam client". The game then keeps Steamworks.is_initialized = false, which makes its
##     own Host / Join buttons show their "Steam is not available" message. Online play is unreachable.
##   - Achievements and the two statistics are kept on this device by the Platform autoload (src/platform/platform.gd).
##   - Lobby, invite and overlay calls do nothing, and no lobby signal is ever emitted.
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


# --- core ----------------------------------------------------------------------------------------------------------
func steamInitEx(_app_id: int = 0, _embed_callbacks: bool = false) -> Dictionary:
	return {"status": STEAM_API_INIT_RESULT_NO_STEAM_CLIENT, "verbal": "Steam is not used by this port (local play only)."}

func run_callbacks() -> void:
	pass

func getSteamID() -> int:
	return LOCAL_ID

func getFriendPersonaName(_steam_id: int) -> String:
	return LOCAL_NAME

func activateGameOverlayInviteDialog(_lobby_id: int) -> void:
	pass

# --- achievements and statistics (kept on the device) --------------------------------------------------------------
func getAchievement(api_name: String) -> Dictionary:
	var p := _platform()
	return {"ret": true, "achieved": p != null and p.is_achievement_unlocked(api_name)}

func setAchievement(api_name: String) -> bool:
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

# --- lobbies: never available (online play is disabled in this port) -----------------------------------------------
func createLobby(_lobby_type: int, _max_members: int) -> void:
	pass

func joinLobby(_lobby_id: int) -> void:
	pass

func leaveLobby(_lobby_id: int) -> void:
	pass

func requestLobbyList() -> void:
	pass

func addRequestLobbyListDistanceFilter(_filter: int) -> void:
	pass

func addRequestLobbyListStringFilter(_key: String, _value: String, _comparison: int) -> void:
	pass

func setLobbyData(_lobby_id: int, _key: String, _value: String) -> bool:
	return false

func setLobbyJoinable(_lobby_id: int, _joinable: bool) -> bool:
	return false

func setLobbyType(_lobby_id: int, _lobby_type: int) -> bool:
	return false

func getLobbyOwner(_lobby_id: int) -> int:
	return 0
