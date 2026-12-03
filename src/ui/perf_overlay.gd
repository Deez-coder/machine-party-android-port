## PortPerf - original code, GPL-3.0-or-later.
##
## The performance overlay (a list in the top left corner, one item per line: a short coloured label and its value)
## and a performance line in the log.
##   graphics.ini perf_overlay = off | on                       (launcher: Graphics > Performance overlay; F3 on a keyboard)
##                perf_<item>  = on | off for each item below   (which lines show; defaults in ITEMS)
## Every 30 s, overlay on or off, a "[port] perf:" line goes to the log, so exported logs show how a game ran.
## Ping: a small unreliable message to the host (or, on the host, to each player) every 2 s while that line shows;
## the answer comes straight back. Nothing here changes the game.
extends Node

## key, label, shown by default
const ITEMS := [
	["fps", "FPS", true],            # frames per second now, and the 1% low over the last 10 s
	["frametime", "FRAME", true],    # average frame time and the slowest frame over the last 10 s
	["cpu", "CPU", false],           # game logic + render setup time per frame
	["gpu", "GPU", false],           # GPU time of the main view
	["resolution", "RES", false],    # 3D resolution (dynamic resolution's current scale)
	["drawcalls", "DRAWS", false],   # draw calls per frame
	["memory", "MEM", false],        # video memory and game memory
	["ping", "PING", true],          # round trip to the host / to each player, online only
	["temperature", "TEMP", true],   # battery temperature and Android's throttling level (phones)
	["battery", "BATT", false],      # battery level (phones)
]
const WINDOW := 10.0
const LOG_EVERY := 30.0
const PING_EVERY := 2.0
const LABEL_COLOR := Color(1.0, 0.62, 0.2)

var on := false
var shown: Array[String] = []        # item keys in ITEMS order
var _layer: CanvasLayer
var _panel: PanelContainer
var _grid: GridContainer
var _values := {}                    # item key -> value Label
var _times := PackedFloat32Array()   # recent frame times (s)
var _times_sum := 0.0
var _ui_t := 0.0
var _log_t := 0.0
var _dev_t := 99.0
var _device := {}                    # DeviceStats.stats() on Android
var _java = null
var _ping_t := 0.0
var _ping := {}                      # peer id -> round trip in ms
var _measuring := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var s := get_node_or_null(^"/root/PortSettings")
	var get_v := func(key: String, def: String) -> String:
		var v: String = s.get_value("graphics", key) if s else ""
		return v if v != "" else def
	on = get_v.call("perf_overlay", "off") in ["on", "fps", "full"]
	var is_phone := OS.get_name() == "Android"
	for it in ITEMS:
		if it[0] in ["temperature", "battery"] and not is_phone:
			continue
		if get_v.call("perf_" + it[0], "on" if it[2] else "off") == "on":
			shown.append(it[0])
	if is_phone and ClassDB.class_exists("JavaClassWrapper"):
		_java = JavaClassWrapper.wrap("port.perf.DeviceStats")
	_build()
	_apply()
	print("[port] perf overlay: %s %s; %s, %s, GPU %s (%s)" % ["on" if on else "off", shown, OS.get_model_name(),
			OS.get_processor_name(), RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()])


func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and k.pressed and not k.echo and k.keycode == KEY_F3:
		on = not on
		_apply()


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 120                # above the game and the port's menus
	add_child(_layer)
	_panel = PanelContainer.new()
	_panel.position = Vector2(10, 10)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.45)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10
	style.content_margin_right = 12
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	_panel.add_theme_stylebox_override("panel", style)
	_layer.add_child(_panel)
	var theme_script := load("res://port/ui/port_theme.gd")
	if theme_script:
		theme_script.apply(_panel)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override(&"h_separation", 14)
	_grid.add_theme_constant_override(&"v_separation", 0)
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_grid)
	for it in ITEMS:
		if not it[0] in shown:
			continue
		_grid.add_child(_cell(it[1], LABEL_COLOR))
		var v := _cell("-", Color.WHITE)
		_grid.add_child(v)
		_values[it[0]] = v


func _cell(text: String, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override(&"font_size", 17)
	l.add_theme_color_override(&"font_color", color)
	l.add_theme_color_override(&"font_outline_color", Color.BLACK)
	l.add_theme_constant_override(&"outline_size", 4)
	return l


func _apply() -> void:
	_layer.visible = on and not shown.is_empty()
	# GPU time needs Godot's render timing on the main view (the dynamic resolution may have it on already).
	var want := on and "gpu" in shown
	var render := get_node_or_null(^"/root/PortRender")
	var drs_on: bool = render != null and render.min_render_scale < render.render_scale
	if want != _measuring and not drs_on:
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), want)
	_measuring = want
	_ui_t = 99.0


func _process(delta: float) -> void:
	_times.append(delta)
	_times_sum += delta
	while _times_sum > WINDOW and _times.size() > 1:
		_times_sum -= _times[0]
		_times.remove_at(0)
	_log_t += delta
	_dev_t += delta
	var live := on and ("temperature" in shown or "battery" in shown)
	if _java and _dev_t >= (5.0 if live else LOG_EVERY):
		_dev_t = 0.0
		var parsed = JSON.parse_string(str(_java.stats()))
		if parsed is Dictionary:
			_device = parsed
	if on and "ping" in shown:
		_ping_t += delta
		if _ping_t >= PING_EVERY:
			_ping_t = 0.0
			_send_pings()
	if _log_t >= LOG_EVERY:
		_log_t = 0.0
		print("[port] perf: %s" % _log_line())
	if not _layer.visible:
		return
	_ui_t += delta
	if _ui_t < 0.5:
		return
	_ui_t = 0.0
	for key in _values:
		_values[key].text = _value(key)
	_panel.size = Vector2.ZERO        # shrink to the text


## The frame numbers over the last WINDOW seconds: [average fps, 1% low fps, slowest frame ms, average frame ms].
func _frames() -> Array:
	var n := _times.size()
	if n == 0:
		return [0, 0, 0.0, 0.0]
	var sorted := _times.duplicate()
	sorted.sort()
	var low_n := maxi(1, n / 100)
	var low_sum := 0.0
	for i in low_n:
		low_sum += sorted[n - 1 - i]
	return [n / _times_sum, low_n / low_sum, sorted[n - 1] * 1000.0, 1000.0 * _times_sum / n]


func _value(key: String) -> String:
	match key:
		"fps":
			return "%d   1%% low %d" % [Engine.get_frames_per_second(), int(round(_frames()[1]))]
		"frametime":
			var f := _frames()
			return "%.1f ms   max %.0f" % [f[3], f[2]]
		"cpu":
			var vp := get_viewport().get_viewport_rid()
			var logic := 1000.0 * (Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
			var render_cpu := RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
			return "%.1f ms" % (logic + render_cpu)
		"gpu":
			return "%.1f ms" % RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
		"resolution":
			var size := get_viewport().get_visible_rect().size
			var render := get_node_or_null(^"/root/PortRender")
			var s: float = render._scale if render else 1.0
			return "%dx%d   %d%%" % [int(size.x * s), int(size.y * s), int(round(s * 100))]
		"drawcalls":
			return "%d" % Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		"memory":
			return "%d MB   VRAM %d MB" % [int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0),
					int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)]
		"ping":
			if not multiplayer.has_multiplayer_peer() or multiplayer.get_peers().is_empty():
				return "-"
			var parts: PackedStringArray = []
			for id in multiplayer.get_peers():
				parts.append(("%d" % _ping[id]) if _ping.has(id) else "...")
			return "%s ms" % " / ".join(parts)
		"temperature":
			if not _device.has("battery_c"):
				return "-"
			var th: String = _device.get("thermal", "none")
			return "%.1f °C%s" % [float(_device.battery_c), "" if th == "none" else "   throttling: " + th]
		"battery":
			if not _device.has("battery_pct"):
				return "-"
			return "%d%%%s" % [int(_device.battery_pct), "   charging" if _device.get("charging", false) else ""]
	return "-"


## For the log: everything in one line, whatever the overlay shows.
func _log_line() -> String:
	var f := _frames()
	var t := "fps avg %.1f, 1%% low %.0f, slowest %.0f ms, draw calls %d, video memory %d MB" % [f[0], f[1], f[2],
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)]
	var render := get_node_or_null(^"/root/PortRender")
	if render:
		t += ", " + render.stats()
	if not _device.is_empty():
		t += ", device %s" % JSON.stringify(_device)
	if not _ping.is_empty():
		t += ", ping %s" % [_ping.values()]
	return t


# --- ping --------------------------------------------------------------------------------------------------------------
func _send_pings() -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	var now := Time.get_ticks_usec()
	for id in multiplayer.get_peers():
		if multiplayer.is_server() or id == 1:
			_ping_rpc.rpc_id(id, now)
	for id in _ping.keys():
		if not id in multiplayer.get_peers():
			_ping.erase(id)


@rpc("any_peer", "call_remote", "unreliable")
func _ping_rpc(t: int) -> void:
	_pong_rpc.rpc_id(multiplayer.get_remote_sender_id(), t)


@rpc("any_peer", "call_remote", "unreliable")
func _pong_rpc(t: int) -> void:
	_ping[multiplayer.get_remote_sender_id()] = int((Time.get_ticks_usec() - t) / 1000)
