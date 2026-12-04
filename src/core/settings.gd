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
##                  perf_overlay    = off | on, perf_<item> = on | off  (src/ui/perf_overlay.gd; "" = its default; not presets)
##   An empty value (or a missing key) means "as the preset says". Read once at start.
##   multiplayer.ini nickname   = the name other players see ("" = "Player" plus 4 digits of the player id)
##                   lan        = on | off                       (look for and announce games on the local network)
##                   chat       = on | off                       (in-game chat, src/net/chat.gd)
##                   voice      = on | off      voice_mode = toggle | hold      voice_volume = 0 .. 2 (src/net/voice.gd)
##                   mic        = "" (the system's pick) or a microphone chosen in the chat box (saved by voice.gd)
##                   bot_level  = easy | normal | hard  (the level of new computer players in local games, src/bots)
##                   show_bot_screens = false | true  (false: bots' split-screen views are not drawn, src/bots/bot_views.gd)
extends Node

const DEFAULTS := {
	"graphics": {"preset": "auto", "shadow_distance": "", "omni_shadows": "", "shadow_softness": "",
			"render_scale": "", "fps_cap": "", "shadow_refresh": "", "min_render_scale": "", "lod_threshold": "", "lod_bias_cap": "", "perf_overlay": "off", "perf_fps": "", "perf_frametime": "", "perf_cpu": "",
			"perf_gpu": "", "perf_resolution": "", "perf_drawcalls": "", "perf_memory": "", "perf_ping": "", "perf_temperature": "",
			"perf_battery": ""},
	"multiplayer": {"nickname": "", "lan": "on", "chat": "on", "voice": "on", "voice_mode": "toggle", "voice_volume": "1.0", "mic": "", "bot_level": "normal",
		"show_bot_screens": "false"},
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


## Sets a value and writes it to its .ini file, keeping the file's other lines (the launcher's Ini class does the same).
func save_value(file: String, key: String, value: String) -> void:
	set_value(file, key, value)
	var path := config_dir.path_join(file + ".ini")
	var lines: PackedStringArray = []
	if FileAccess.file_exists(path):
		lines = FileAccess.get_file_as_string(path).split("\n")
	while not lines.is_empty() and lines[lines.size() - 1].strip_edges() == "":
		lines.remove_at(lines.size() - 1)
	var done := false
	for i in lines.size():
		var t := lines[i].strip_edges()
		var is_key := t.contains("=") and not t.begins_with(";") and not t.begins_with("#")
		if is_key and t.get_slice("=", 0).strip_edges().to_lower() == key:
			lines[i] = "%s = %s" % [key, value]
			done = true
	if not done:
		lines.append("%s = %s" % [key, value])
	DirAccess.make_dir_recursive_absolute(config_dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines) + "\n")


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
