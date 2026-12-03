## PortFixes - original code, GPL-3.0-or-later.
##
## Small runtime safety nets for problems seen in online play. Each one only acts when the game's own state is
## plainly wrong, does what the game itself would have done, and logs a "[port] fix:" line so exported logs show it.
##
## duck_hunt (the sniper minigame): the sniper's view only switches on when the host's setup message for the sniper
## (set_player_presence) runs on the sniper's own copy. A tester's friend once saw another player's view instead of the
## scope on their first sniper turn (slower phone, online); the second time it worked. If the local player is the sniper
## and their sniper still has no owner a few seconds after it appeared, or its camera is not the one shown, this runs the
## game's own setup locally / makes that camera current again.
extends Node

const GRACE := 3.0          # seconds a fresh sniper may wait for its setup message

var _seen := {}             # sniper instance id -> seconds seen without an owner
var _fixed := {}            # sniper instance id -> true once a camera fix was logged
var _t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	_t += delta
	if _t < 0.5:
		return
	var step := _t
	_t = 0.0
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return
	var mg := get_tree().root.get_node_or_null(^"Game/Minigame/duck_hunt")
	if mg == null:
		if not _seen.is_empty():
			_seen.clear()
			_fixed.clear()
		return
	_check_sniper(mg, step)


func _check_sniper(mg: Node, step: float) -> void:
	if mg.get("is_spectating") == true:
		return
	var me := multiplayer.get_unique_id()
	var my_name := ""
	var pm := get_node_or_null(^"/root/PlayerManager")
	if pm and pm.player_presences.has(me):
		my_name = pm.player_presences[me].network_name
	var i_am_hunter: bool = mg.get("is_hunter") == true or (my_name != "" and mg.get("hunter_name") == my_name)
	if not i_am_hunter:
		return
	var parent: Node = mg.get("hunter_player_spawn_parent")
	if parent == null:
		return
	for h in parent.get_children():
		if h.is_queued_for_deletion() or not h.has_method("set_player_presence"):
			continue
		var id := h.get_instance_id()
		var presence = h.get("player_presence")
		if presence == null:
			_seen[id] = _seen.get(id, 0.0) + step
			if _seen[id] >= GRACE:
				print("[port] fix: duck_hunt sniper had no setup after %.1f s; running it here for player %d" % [_seen[id], me])
				h.set_player_presence(me)
				_seen[id] = -1000.0
			continue
		if presence.network_id != me:
			continue
		var cam: Camera3D = h.get("camera")
		if cam and cam.is_inside_tree() and not cam.current and not _fixed.has(id):
			_fixed[id] = true
			var shown := get_viewport().get_camera_3d()
			print("[port] fix: duck_hunt sniper camera was not shown (showing %s); switching back" % [
					shown.get_path() if shown else "none"])
			cam.current = true
