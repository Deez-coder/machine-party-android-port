## PortSettings - original code, GPL-3.0-or-later. Adapted from Buckdroid Roulette's src/core/settings.gd.
##
## Reads the port's settings, shared with the launcher. The files follow the launcher UI kit's contract: plain
## "key = value" lines, ';' starts a comment, keys match without regard to case, a missing key means the default
## (both sides must agree on defaults), values are short words or numbers.
##
## Location: on Android the app's external files folder (<external>/config/), where the launcher writes; elsewhere
## user://config/. Override for tests: --port-config-dir=<folder>.
##
##   graphics.ini   preset          = auto | high | medium | low     (auto: picked for the device; see PortRender)
##                  shadow_distance = "" | 0 | metres                (0 = unlimited, the PC look)
##                  omni_shadows    = "" | cube | paraboloid
##                  shadow_softness = "" | 0 .. 3
##                  render_scale    = "" | 0.50 .. 1.00
##                  fps_cap         = "" | 30 | 60 | 0 (unlimited)
##                  shadow_refresh  = "" | 1 .. 4                    (moving shadows redrawn every n-th frame)
##                  min_render_scale = "" | 0.50 .. render_scale     (dynamic resolution; = render_scale: off)
##                  lod_threshold   = "" | 0 .. 16                   (mesh LOD threshold in pixels; Godot default 1)
##                  lod_bias_cap    = "" | 0 | number                (cap for per-object LOD bias; 0 = as made)
##   An empty value (or a missing key) means "as the preset says". Read once at start.
##   multiplayer.ini nickname   = the name other players see ("" = "Player" plus 4 digits of the player id)
##                   lan        = on | off                       (look for and announce games on the local network)
##                   chat       = on | off                       (in-game chat, src/net/chat.gd)
##                   voice      = on | off      voice_mode = toggle | hold      voice_volume = 0 .. 2 (src/net/voice.gd)
extends Node

const DEFAULTS := {
	"graphics": {"preset": "auto", "shadow_distance": "", "omni_shadows": "", "shadow_softness": "",
			"render_scale": "", "fps_cap": "", "shadow_refresh": "", "min_render_scale": "", "lod_threshold": "", "lod_bias_cap": ""},
	"multiplayer": {"nickname": "", "lan": "on", "chat": "on", "voice": "on", "voice_mode": "toggle", "voice_volume": "1.0"},
}

var config_dir := "user://config"
var _values := {}  # file -> {key: value}


func _ready() -> void:
	if OS.get_name() == "Android":
		# /data/user/0/<package>/files -> /storage/emulated/0/Android/data/<package>/files
		var parts := OS.get_user_data_dir().split("/", false)
		if parts.size() >= 2:
			var external := "/storage/emulated/0/Android/data/%s/files" % parts[parts.size() - 2]
			if DirAccess.dir_exists_absolute(external):
				config_dir = external.path_join("config")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port-config-dir="):
			config_dir = arg.trim_prefix("--port-config-dir=")
	for file in DEFAULTS:
		_load(file)
	print("[port] settings from %s: %s" % [config_dir, _values])


func get_value(file: String, key: String) -> String:
	return String(_values.get(file, {}).get(key, DEFAULTS.get(file, {}).get(key, "")))


func set_value(file: String, key: String, value: String) -> void:
	_values[file][key] = value


func _load(file: String) -> void:
	var vals := {}
	for k in DEFAULTS[file]:
		vals[k] = DEFAULTS[file][k]
	var f := FileAccess.open(config_dir.path_join(file + ".ini"), FileAccess.READ)
	if f:
		while not f.eof_reached():
			var line := f.get_line().strip_edges()
			if line.is_empty() or line.begins_with(";") or line.begins_with("#") or not line.contains("="):
				continue
			var key := line.get_slice("=", 0).strip_edges().to_lower()
			if vals.has(key):
				vals[key] = line.substr(line.find("=") + 1).strip_edges()
	_values[file] = vals
