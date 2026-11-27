## PortPlatform - original code, GPL-3.0-or-later. Adapted from Buckdroid Roulette's src/platform/platform.gd.
##
## The single place that knows which platform the game runs on. Gameplay never calls it: the Steam stub does. On
## Android and in desktop test builds, achievements and statistics are kept in user://port/achievements.cfg.
extends Node

signal achievement_unlocked(api_name: String)

const DIR := "user://port"
const FILE := DIR + "/achievements.cfg"

var is_android := OS.get_name() == "Android"
var _cfg := ConfigFile.new()


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_cfg.load(FILE)  # a missing file just means nothing unlocked yet


func is_achievement_unlocked(api_name: String) -> bool:
	return _cfg.has_section_key("achievements", api_name)


func unlock_achievement(api_name: String) -> void:
	if is_achievement_unlocked(api_name):
		return
	_cfg.set_value("achievements", api_name, Time.get_unix_time_from_system())
	_cfg.save(FILE)
	achievement_unlocked.emit(api_name)


func clear_achievement(api_name: String) -> void:
	if is_achievement_unlocked(api_name):
		_cfg.erase_section_key("achievements", api_name)
		_cfg.save(FILE)


func get_stat(stat_name: String) -> int:
	return int(_cfg.get_value("stats", stat_name, 0))


func set_stat(stat_name: String, value: int) -> void:
	_cfg.set_value("stats", stat_name, value)
	_cfg.save(FILE)


func reset_stats(achievements_too: bool) -> void:
	if _cfg.has_section("stats"):
		_cfg.erase_section("stats")
	if achievements_too and _cfg.has_section("achievements"):
		_cfg.erase_section("achievements")
	_cfg.save(FILE)
