## PortVoice - original code, GPL-3.0-or-later. From the Buckshot Roulette port's src/net/voice.gd (same author),
## adapted to Machine Party's scenes, PortNet and our touch view.
## The mic icon (src/ui/mic.png, the same one as the Buckshot port) was drawn by a friend of the author.
##
## Voice chat for multiplayer. A mic button sits left of the CHAT button in the lobby and during an online match (only
## while in a lobby; multiplayer.ini voice = on, the default). Two ways to talk (multiplayer.ini voice_mode):
##   - toggle (default): tap the button to switch your mic on or off. While it is on, you are only sent when you speak
##     (a simple loudness gate), so the others don't hear the room all the time;
##   - hold: you are sent while you hold the button down.
## The mic starts off. On Android the system asks for the microphone permission the first time the mic is switched on.
## Who is talking shows under the buttons. On the PC the V key does what the button does. The chat box has a "MIC: ..."
## button that picks the microphone (multiplayer.ini mic).
##
## Sound path: the engine's input buffer (AudioServer.get_input_frames, at the input rate) -> mono, 16 kHz -> 20 ms
## frames (320 samples) -> IMA ADPCM, 4 bits a sample (163 bytes a frame, about 8 KB/s while speaking) -> PortNet
## (unreliable RPC to the host, which forwards to the others). Each other speaker gets an AudioStreamGenerator; frames
## are put in order and kept 60-100 ms ahead, so small network hiccups don't cut the sound; a lost frame is skipped.
## On Android the engine records with the voice-communication preset (engine patch 0018): the phone's echo cancelling,
## noise suppression and level control. Nothing is recorded or kept: frames go out as they come.
extends Node

const LOBBY_SCENE := "res://scenes/lobby/lobby_scene.tscn"
const MATCH_SCENE := "res://scenes/game.tscn"
const ICON_PATH := "res://port/ui/mic.png"
const PortTheme := preload("res://port/ui/port_theme.gd")
const RATE := 16000
const FRAME := 320                    # samples in a 20 ms frame
const FRAME_SEC := 0.02
const GATE_OPEN := 0.012              # RMS loudness (0..1) that opens the gate in toggle mode (about -38 dBFS)
const GATE_HANG := 0.4                # the gate stays open this long after the last loud frame (ends of words)
const SPEAKING_HOLD := 0.3            # a player shows as speaking this long after their last frame
const PREBUFFER := 3                  # frames gathered before a speaker's sound starts (60 ms)
const AHEAD_MAX := 0.1                # sound queued ahead of what is playing, at most (s)
const QUEUE_MAX := 12                 # frames waiting at most; older ones are dropped to catch up
const QUEUE_CALM := 4                 # more than this waiting (after a hitch): skip a frame now and then to catch up

const _INDEX := [-1, -1, -1, -1, 2, 4, 6, 8]
const _STEP := [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80,
		88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658,
		724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026,
		4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350,
		22385, 24623, 27086, 29794, 32767]

var enabled := true
var mode := "toggle"                  # toggle | hold
var volume := 1.0
var mic_on := false                   # toggle mode: the player switched the mic on
var holding := false                  # hold mode: the button (or V) is held down
var transmitting := false             # frames are going out right now (the gate is open)

var _net: Node
var _chat: Node
var _layer: CanvasLayer
var _icon: Texture2D
var _button: TextureButton
var _talking: Label
var _scene_path := ""
var _capturing := false               # the engine's microphone input is running for us
var _skip_stale := false              # drop what was in the input buffer before we started
var _wait_permission := false
var _in_ratio := 2.75625              # input samples per 16 kHz sample
var _phase := 0.0
var _acc := 0.0
var _acc_n := 0
var _pcm := PackedFloat32Array()      # 16 kHz samples waiting to fill a frame
var _seq := 0
var _enc_pred := 0
var _enc_index := 0
var _gate_until := 0.0
var _tone := false                    # dev: --port-voice-tone sends a test tone instead of the microphone
var _tone_phase := 0.0
var _tone_carry := 0.0
var _remote := {}                     # peer id -> Speaker
var _key_down := false
var _touch_index := -1                # the finger holding the button (hold mode)
var _stats_at := 0.0
var _mic := ""                        # multiplayer.ini mic: the chosen microphone's key; "" = the system's pick
var _route = null                     # JavaClass port.net.MicRoute (Android)
var _picker: Button                   # "MIC: ..." in the chat box's top row


class Speaker:
	var player: AudioStreamPlayer
	var playback: AudioStreamGeneratorPlayback
	var queue: Array = []             # [[seq, PackedByteArray]] in order
	var next_seq := -1                # the next frame to play; -1 = take whatever comes first
	var started := false
	var ahead_until := 0.0            # when what was pushed to the generator runs out (engine time, s)
	var last_heard := -10.0
	var frames_in := 0                # received (diagnostics)
	var frames_late := 0              # arrived after their turn had passed
	var last_skip := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var settings := get_node_or_null(^"/root/PortSettings")
	if settings:
		enabled = settings.get_value("multiplayer", "voice").to_lower() != "off"
		mode = "hold" if settings.get_value("multiplayer", "voice_mode").to_lower() == "hold" else "toggle"
		var v: String = settings.get_value("multiplayer", "voice_volume")
		volume = clampf(v.to_float(), 0.0, 2.0) if v.is_valid_float() else 1.0
	var args := OS.get_cmdline_user_args() + OS.get_cmdline_args()
	_tone = "--port-voice-tone" in args
	_net = get_node_or_null(^"/root/PortNet")
	if _net and _net.has_signal("voice_received"):
		_net.voice_received.connect(_on_voice)
	_chat = get_node_or_null(^"/root/PortChat")
	if settings:
		_mic = settings.get_value("multiplayer", "mic")
	if OS.get_name() == "Android" and ClassDB.class_exists("JavaClassWrapper"):
		_route = JavaClassWrapper.wrap("port.net.MicRoute")
	_icon = _make_icon()
	get_tree().on_request_permissions_result.connect(_on_permission)
	_build()
	_build_picker()
	if "--port-voice-on" in args:          # dev: switch the mic on as soon as a lobby is joined
		mic_on = true


# --- the button --------------------------------------------------------------------------------------------------------
## The icon is dark (black and dark grey), which disappears on dark screens: it gets a white outline one icon-pixel
## wide (8 px), drawn here from the original file. Modulating then tints only the outline.
func _make_icon() -> Texture2D:
	var bytes := FileAccess.get_file_as_bytes(ICON_PATH)
	var src := Image.new()
	if bytes.is_empty() or src.load_png_from_buffer(bytes) != OK:
		return null
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	var r := 8
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var c := src.get_pixel(x, y)
			if c.a > 0.5:
				out.set_pixel(x, y, c)
				continue
			var near := false
			for dy in [-r, 0, r]:
				for dx in [-r, 0, r]:
					var sx: int = x + dx
					var sy: int = y + dy
					if sx >= 0 and sy >= 0 and sx < w and sy < h and src.get_pixel(sx, sy).a > 0.5:
						near = true
			if near:
				out.set_pixel(x, y, Color.WHITE)
	return ImageTexture.create_from_image(out)


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 55
	add_child(_layer)
	_button = TextureButton.new()
	_button.texture_normal = _icon
	_button.ignore_texture_size = true
	_button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_button.focus_mode = Control.FOCUS_NONE
	_button.anchor_left = 1.0
	_button.anchor_right = 1.0
	_button.pressed.connect(func() -> void:
		if mode == "toggle":
			_toggle())
	_button.button_down.connect(func() -> void:     # mouse (PC); touches come through _input
		if mode == "hold":
			_set_holding(true))
	_button.button_up.connect(func() -> void:
		if mode == "hold":
			_set_holding(false))
	_button.draw.connect(_draw_button)
	_layer.add_child(_button)
	_talking = Label.new()
	_talking.anchor_left = 1.0
	_talking.anchor_right = 1.0
	_talking.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_talking.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_talking.add_theme_font_size_override(&"font_size", 24)
	_talking.add_theme_color_override(&"font_color", Color(0.55, 1.0, 0.6))
	_talking.add_theme_color_override(&"font_shadow_color", Color.BLACK)
	_talking.add_theme_constant_override(&"shadow_offset_x", 2)
	_talking.add_theme_constant_override(&"shadow_offset_y", 2)
	_layer.add_child(_talking)
	PortTheme.apply(_talking)                # the game's fonts (the MIC: picker gets them from the chat box)
	_layer.visible = false
	if _chat and _chat.has_method("register"):
		_chat.register(_button)          # the touch view lets fingers on it through to the game


func _draw_button() -> void:
	if _talk_wanted():
		return
	var sz := _button.size                # a red slash while the mic is off
	var a := Vector2(sz.x * 0.2, sz.y * 0.85)
	var b := Vector2(sz.x * 0.8, sz.y * 0.15)
	_button.draw_line(a, b, Color.WHITE, 7.0)
	_button.draw_line(a, b, Color(0.85, 0.12, 0.1), 4.0)


func _update_button() -> void:
	if transmitting:
		_button.modulate = Color(0.45, 1.0, 0.5)   # green outline while you are being sent
	elif _talk_wanted():
		_button.modulate = Color.WHITE
	else:
		_button.modulate = Color(1, 1, 1, 0.6)
	_button.queue_redraw()


## Left of the CHAT button (top right), or in the corner when the chat is off. The line saying who is talking goes
## under the chat's own boxes (its message popup or its open box), so the two never overlap.
func _place() -> void:
	var right := -20.0
	if _chat and _chat.get("enabled"):
		right = -160.0
	_button.offset_left = right - 44.0
	_button.offset_right = right
	_button.offset_top = 16.0
	_button.offset_bottom = 60.0
	var top := 66.0
	if _chat and _chat.has_method("boxes_bottom"):
		top = maxf(top, _chat.boxes_bottom() + 6.0)
	_talking.offset_left = -560.0
	_talking.offset_right = -20.0
	_talking.offset_top = top
	_talking.offset_bottom = top + 30.0


## Touch: the game does not turn touches into mouse clicks, so fingers on the button are handled here (before
## PortChat, which comes earlier in the autoload list and so gets input later).
func _input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch) or not _layer.visible:
		return
	if event.pressed:
		if not _button.get_global_rect().grow(6.0).has_point(event.position):
			return
		if mode == "toggle":
			_toggle()
		else:
			_touch_index = event.index
			_set_holding(true)
		get_viewport().set_input_as_handled()
	elif event.index == _touch_index:
		_touch_index = -1
		_set_holding(false)
		get_viewport().set_input_as_handled()


func _toggle() -> void:
	mic_on = not mic_on
	print("[port] voice: mic %s" % ("on" if mic_on else "off"))
	_update_capture()


func _set_holding(on: bool) -> void:
	if holding == on:
		return
	holding = on
	_update_capture()


func _talk_wanted() -> bool:
	return mic_on if mode == "toggle" else holding


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or event.keycode != KEY_V or event.echo or not _layer.visible:
		return
	if OS.get_name() == "Android":
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit:
		return                          # typing in the chat
	if event.pressed and not _key_down:
		_key_down = true
		if mode == "toggle":
			_toggle()
		else:
			_set_holding(true)
	elif not event.pressed and _key_down:
		_key_down = false
		if mode == "hold":
			_set_holding(false)


# --- choosing the microphone -------------------------------------------------------------------------------------------
# PC: the engine's own list (AudioServer.get_input_device_list, "Default" first). Android: the engine cannot pick one
# itself, so port.net.MicRoute picks Android's communication device (phone, wired/USB or Bluetooth headset) while the mic
# is on. The choice is saved in multiplayer.ini (mic); a device that is gone falls back to the system's pick.
func _build_picker() -> void:
	if not enabled or _chat == null or not _chat.has_method("add_header_control"):
		return
	_picker = Button.new()
	_picker.focus_mode = Control.FOCUS_NONE
	_picker.clip_text = true
	_picker.custom_minimum_size = Vector2(280, 0)
	_picker.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_picker.pressed.connect(_next_mic)
	_chat.add_header_control(_picker)
	_update_picker()


## [{key, name}], the system's pick first.
func mic_options() -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"key": "", "name": "Auto"}]
	if _route != null:
		var parsed = JSON.parse_string(str(_route.list()))
		if parsed is Array:
			for d in parsed:
				if d is Dictionary and str(d.get("key", "")) != "":
					out.append({"key": str(d.key), "name": str(d.get("name", "Microphone"))})
	elif OS.get_name() != "Android":
		for n in AudioServer.get_input_device_list():
			if n != "Default":
				var short := n                # Windows: "Microphone (G06-BT)" -> "G06-BT"
				if short.begins_with("Microphone (") and short.ends_with(")"):
					short = short.trim_prefix("Microphone (").trim_suffix(")")
				out.append({"key": n, "name": short})
	return out


func _mic_name() -> String:
	for o in mic_options():
		if o.key == _mic:
			return o.name
	return "Auto"                         # the chosen one is unplugged: the system's pick is used


func _update_picker() -> void:
	if _picker:
		_picker.text = "MIC: " + _mic_name()


func _next_mic() -> void:
	var opts := mic_options()
	var i := 0
	for k in opts.size():
		if opts[k].key == _mic:
			i = (k + 1) % opts.size()
	_mic = opts[i].key
	var settings := get_node_or_null(^"/root/PortSettings")
	if settings and settings.has_method("save_value"):
		settings.save_value("multiplayer", "mic", _mic)
	print("[port] voice: microphone choice %s" % ("auto" if _mic == "" else _mic))
	_update_picker()
	if _capturing and not _tone:          # switch at once
		_stop_capture()
		_start_capture()


func _apply_mic() -> void:
	if _route != null:
		if not _route.use(_mic) and _mic != "":
			print("[port] voice: %s is not connected, using the system's microphone" % _mic)
			_route.use("")
	elif OS.get_name() != "Android":
		var want := _mic if _mic != "" and _mic in AudioServer.get_input_device_list() else "Default"
		if AudioServer.input_device != want:
			AudioServer.input_device = want


# --- capture -----------------------------------------------------------------------------------------------------------
func _update_capture() -> void:
	var want := enabled and _talk_wanted() and _layer.visible
	if want and not _capturing:
		_start_capture()
	elif not want and _capturing:
		_stop_capture()
	if not want:
		_set_transmitting(false)
	_update_button()


func _start_capture() -> void:
	if _tone:
		_capturing = true
		print("[port] voice: test tone on")
		return
	if OS.get_name() == "Android" and not OS.request_permission("RECORD_AUDIO"):
		_wait_permission = true          # the system asks; _on_permission carries on
		print("[port] voice: asking for the microphone permission")
		return
	_apply_mic()
	var err := AudioServer.set_input_device_active(true)
	# ERR_ALREADY_IN_USE: the engine already started the input itself (right after the permission was granted).
	if err != OK and err != ERR_ALREADY_IN_USE:
		AudioServer.set_input_device_active(false)
		print("[port] voice: the microphone could not be started (error %d)" % err)
		_notice("The microphone could not be started.")
		mic_on = false
		holding = false
		return
	_capturing = true
	_skip_stale = true
	var in_rate := AudioServer.get_input_mix_rate()
	_in_ratio = maxf(in_rate, 8000.0) / RATE
	print("[port] voice: microphone on (%d Hz)" % int(in_rate))


func _stop_capture() -> void:
	_capturing = false
	if not _tone:
		AudioServer.set_input_device_active(false)
		if _route != null and _mic != "":
			_route.use("")               # a Bluetooth headset leaves call mode
		print("[port] voice: microphone off")
	_pcm.clear()
	_acc = 0.0
	_acc_n = 0
	_phase = 0.0


func _on_permission(permission: String, granted: bool) -> void:
	if not permission.ends_with("RECORD_AUDIO"):
		return
	var was_waiting := _wait_permission
	_wait_permission = false
	print("[port] voice: microphone permission %s" % ("granted" if granted else "refused"))
	if granted:
		# The engine has just started the input by itself: take it over, or stop it if the mic is no longer wanted.
		AudioServer.set_input_device_active(true)
		if was_waiting and enabled and _talk_wanted() and _layer.visible:
			_capturing = false
			_start_capture()
		else:
			AudioServer.set_input_device_active(false)
	else:
		mic_on = false
		holding = false
		_notice("Voice chat needs the microphone permission (Android settings > Apps > Party Port).")
	_update_button()


func _poll_capture() -> void:
	if not _capturing:
		return
	if _tone:
		_tone_frames()
	else:
		var n := AudioServer.get_input_frames_available()
		if n <= 0:
			return
		var buf := AudioServer.get_input_frames(n)
		if _skip_stale:
			_skip_stale = false
			return
		for v in buf:
			_acc += (v.x + v.y) * 0.5
			_acc_n += 1
			_phase += 1.0
			if _phase >= _in_ratio:
				_phase -= _in_ratio
				_pcm.append(_acc / _acc_n)
				_acc = 0.0
				_acc_n = 0
	while _pcm.size() >= FRAME:
		var frame := _pcm.slice(0, FRAME)
		_pcm = _pcm.slice(FRAME)
		_send_frame(frame)


## Dev: a 440 Hz tone with a short pause every second (so the gate and the talking line can be watched).
func _tone_frames() -> void:
	_tone_carry += get_process_delta_time() * RATE
	var n := int(_tone_carry)
	_tone_carry -= n
	for i in n:
		_tone_phase += 1.0
		var t := _tone_phase / RATE
		var on := fmod(t, 1.0) < 0.7
		_pcm.append(sin(TAU * 440.0 * t) * 0.3 if on else 0.0)


func _send_frame(frame: PackedFloat32Array) -> void:
	var sum := 0.0
	for s in frame:
		sum += s * s
	var rms := sqrt(sum / FRAME)
	var now := _now()
	if mode == "hold" or rms >= GATE_OPEN:
		_gate_until = now + GATE_HANG
	var open := now < _gate_until
	_set_transmitting(open)
	if not open or _net == null:
		return
	_seq = (_seq + 1) & 0xFFFF
	_net.send_voice(_seq, _encode(frame))


func _set_transmitting(on: bool) -> void:
	if transmitting != on:
		transmitting = on
		_update_button()


# --- IMA ADPCM ---------------------------------------------------------------------------------------------------------
# A frame: predictor (s16), step index (u8), then 160 bytes holding 320 4-bit codes (low nibble first). Each frame
# starts from its own header, so a lost frame does not spoil the next one.
func _encode(frame: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(3 + FRAME / 2)
	out.encode_s16(0, _enc_pred)
	out[2] = _enc_index
	var pred := _enc_pred
	var index := _enc_index
	var byte := 0
	for i in FRAME:
		var s := clampi(int(frame[i] * 32767.0), -32768, 32767)
		var step: int = _STEP[index]
		var diff := s - pred
		var code := 0
		if diff < 0:
			code = 8
			diff = -diff
		var vpdiff := step >> 3
		if diff >= step:
			code |= 4
			diff -= step
			vpdiff += step
		step >>= 1
		if diff >= step:
			code |= 2
			diff -= step
			vpdiff += step
		step >>= 1
		if diff >= step:
			code |= 1
			vpdiff += step
		pred = clampi(pred - vpdiff if code & 8 else pred + vpdiff, -32768, 32767)
		index = clampi(index + _INDEX[code & 7], 0, 88)
		if i & 1 == 0:
			byte = code
		else:
			out[3 + (i >> 1)] = byte | (code << 4)
	_enc_pred = pred
	_enc_index = index
	return out


static func _decode(data: PackedByteArray, gain: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if data.size() != 3 + FRAME / 2:
		return out
	out.resize(FRAME)
	var pred := data.decode_s16(0)
	var index := clampi(data[2], 0, 88)
	var k := gain / 32768.0
	for i in FRAME:
		var b := data[3 + (i >> 1)]
		var code := (b & 0x0F) if i & 1 == 0 else (b >> 4)
		var step: int = _STEP[index]
		var vpdiff := step >> 3
		if code & 4:
			vpdiff += step
		if code & 2:
			vpdiff += step >> 1
		if code & 1:
			vpdiff += step >> 2
		pred = clampi(pred - vpdiff if code & 8 else pred + vpdiff, -32768, 32767)
		index = clampi(index + _INDEX[code & 7], 0, 88)
		var v := clampf(pred * k, -1.0, 1.0)
		out[i] = Vector2(v, v)
	return out


# --- playback ----------------------------------------------------------------------------------------------------------
func _on_voice(sender: int, seq: int, frame: PackedByteArray) -> void:
	if not enabled or volume <= 0.0:
		return
	var sp: Speaker = _remote.get(sender)
	if sp == null:
		sp = _new_speaker()
		_remote[sender] = sp
	sp.last_heard = _now()
	sp.frames_in += 1
	if sp.next_seq >= 0 and _seq_diff(seq, sp.next_seq) < 0:
		sp.frames_late += 1
		return                           # too late: already played past it
	var i := sp.queue.size()
	while i > 0 and _seq_diff(seq, sp.queue[i - 1][0]) < 0:
		i -= 1
	if i > 0 and sp.queue[i - 1][0] == seq:
		return                           # a copy
	sp.queue.insert(i, [seq, frame])
	while sp.queue.size() > QUEUE_MAX:
		sp.queue.pop_front()


func _new_speaker() -> Speaker:
	var sp := Speaker.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.4
	sp.player = AudioStreamPlayer.new()
	sp.player.stream = gen
	sp.player.volume_db = linear_to_db(maxf(volume, 0.0001)) if volume <= 1.0 else 0.0
	add_child(sp.player)
	sp.player.play()
	sp.playback = sp.player.get_stream_playback()
	return sp


static func _seq_diff(a: int, b: int) -> int:
	var d := (a - b) & 0xFFFF
	return d - 0x10000 if d >= 0x8000 else d


func _poll_playback() -> void:
	var now := _now()
	var gain := maxf(volume, 1.0)        # above 100 %: louder samples (the player is at 0 dB then)
	for id in _remote.keys():
		var sp: Speaker = _remote[id]
		if not sp.started:
			if sp.queue.size() >= PREBUFFER or (not sp.queue.is_empty() and now - sp.last_heard > 0.1):
				sp.started = true
				sp.ahead_until = now
			else:
				continue
		if sp.ahead_until < now:
			sp.ahead_until = now
		# Frames come in at the rate they play, so a backlog left by a hitch (a minigame loading) would stay for good
		# and delay every word: drop one frame every quarter second until it is gone (a 20 ms skip is hard to hear).
		if sp.queue.size() > QUEUE_CALM and now - sp.last_skip > 0.25:
			sp.last_skip = now
			var skipped: Array = sp.queue.pop_front()
			sp.next_seq = (int(skipped[0]) + 1) & 0xFFFF
		while sp.ahead_until - now < AHEAD_MAX and not sp.queue.is_empty() \
				and sp.playback.get_frames_available() >= FRAME:
			var item: Array = sp.queue.pop_front()
			sp.next_seq = (int(item[0]) + 1) & 0xFFFF
			var pcm := _decode(item[1], gain)
			if pcm.is_empty():
				continue
			sp.playback.push_buffer(pcm)
			sp.ahead_until += FRAME_SEC
		if sp.queue.is_empty() and now > sp.ahead_until + 0.05:
			sp.started = false           # ran dry: gather a few frames again before the next words
		if now - sp.last_heard > 10.0:
			sp.player.queue_free()      # quiet for a while: free it (a new one is made when they speak)
			_remote.erase(id)


func is_speaking(id: int) -> bool:
	var sp: Speaker = _remote.get(id)
	return sp != null and _now() - sp.last_heard < SPEAKING_HOLD


func _update_talking() -> void:
	var names: Array[String] = []
	if transmitting:
		names.append("You")
	for id in _remote.keys():
		if is_speaking(id):
			names.append(_net.member_name(id))
	_talking.text = (", ".join(names) + (" talking" if names.size() > 1 or names[0] != "You" else " are talking")) \
			if not names.is_empty() else ""


# --- every frame -------------------------------------------------------------------------------------------------------
func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	var path: String = scene.scene_file_path if scene else ""
	var in_lobby: bool = _net != null and _net.in_session()
	var show := enabled and _icon != null and in_lobby and (path == LOBBY_SCENE or path == MATCH_SCENE)
	_scene_path = path
	if show != _layer.visible:
		_layer.visible = show
		if not show:
			holding = false
			_touch_index = -1
			if not in_lobby and not _tone_on_test():
				mic_on = false           # a new lobby starts with the mic off again
		_update_capture()                # (a switched-on mic stays on from the lobby into the match)
	if show:
		_place()
		_update_talking()
		if _picker and _picker.is_visible_in_tree() and Engine.get_process_frames() % 60 == 0:
			_update_picker()              # a headset plugged in or out while the chat box is open
	_poll_capture()
	_poll_playback()
	if not in_lobby and not _remote.is_empty():
		for sp in _remote.values():
			sp.player.queue_free()
		_remote.clear()
	_log_stats()


func _tone_on_test() -> bool:
	return "--port-voice-on" in (OS.get_cmdline_user_args() + OS.get_cmdline_args())


## Dev runs: one line every 5 s while voice frames come in (the PC test checks these).
func _log_stats() -> void:
	if not _tone or _remote.is_empty() or _now() - _stats_at < 5.0:
		return
	_stats_at = _now()
	for id in _remote.keys():
		var sp: Speaker = _remote[id]
		print("[port] voice: from %d: %d frames, %d late, queue %d" % [id, sp.frames_in, sp.frames_late,
				sp.queue.size()])


func _notice(text: String) -> void:
	if _chat and _chat.has_method("notice"):
		_chat.notice(text)


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
