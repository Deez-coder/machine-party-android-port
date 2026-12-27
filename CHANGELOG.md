# Changelog

Every change this project makes to how Machine Party behaves, and why it exists. The game's own scripts are not
edited unless an entry says so. Changes are made from our own code (autoloads), project-setting overrides applied
by the on-device installer, engine patches, and resource conversions. Gameplay logic (rules, scoring, damage,
timers, RNG, physics) is never changed.

Format: each entry says **what**, **where** (our file or setting), and **why**.

## 1.1.0 (2026-12-05)
Since 1.0.0 (details in the sections below):
- **Bots** for local games: lobby buttons, three levels, a brain for each of the 15 minigames, personalities, a
  walk map, bots' split-screen views not drawn, achievements paused while a bot plays (docs/BOTS.md).
- **Phones (Mobile renderer):** mine pings in Exploding Collar Race light the ground again; rooms in Knife at the
  Office no longer go dark (level-sized meshes cut into pieces); the hunt phase there stays visible.

## Unreleased (after 1.1.0)
- **Exploding Collar Race slow on phones since 1.1.0 (7 fps on weak ones), fixed** (`src/render/render_settings.gd`
  `_over_light_limit`, `src/render/mesh_chunks.gd`): meshes are cut into pieces only when more than 8 omni or 8 spot
  lights with some brightness reach them, a mesh gets at most 64 pieces, pieces are never cut again, and the layer
  sync looks at the pieces only when layers change. *Why:* 1.1.0 cut every mesh over 24 m; this level's scenery, lit
  by 6 lights, became 2,900 pieces (also ~4 s more loading). Knife at the Office is cut as before.

## Details (all versions)

### Platform (desktop proof of concept; applies to Android too)
- **Steam replaced by a stub** (`src/platform/steam_stub.gd`, autoload `Steam`; `patches/autoloads.json`): our builds
  do not load the GodotSteam GDExtension (no Steam on Android; desktop tests must not sign in to a Steam account).
  The stub reports "no Steam client", so the game itself keeps its Host/Join buttons from going online and shows its
  own message. *Why:* the game's scripts reference a global `Steam` object and must compile unchanged.
- **Achievements and the two statistics stay on the device** (`src/platform/platform.gd`, autoload `PortPlatform`,
  `user://port/achievements.cfg`), reached through the Steam stub. *Why:* the game's achievement backend talks to
  Steam.
- **`SteamMultiplayerPeer` class of our own** (`src/platform/steam_multiplayer_peer.gd`, registered in the game's global
  class list by the installer): a `MultiplayerPeerExtension` that carries the game's traffic over our own connections
  (see Multiplayer below). *Why:* the game's Steam network backend declares a variable of that type and NetworkManager
  preloads it; it never talks to Steam.
- **GDExtension descriptors removed** from the converted data (`patches/versions.json` `remove_files`: GodotSteam,
  steam-multiplayer-peer, audio_gate and the extension list). *Why:* their libraries don't exist for Android, and the
  port must never load Steam.
- **Voice-chat noise gate swapped for a flat EQ** (`patches/versions.json` `type_swaps`, applied to the two exported
  bus layouts): `AudioEffectGate` (from the audio_gate GDExtension) becomes the built-in `AudioEffectEQ10`, same name
  length so nothing else in the file moves; all bands stay at 0 dB. *Why:* without the class the whole bus layout
  failed to load and only the Master bus existed (music, effects and volume settings broken). The gate only sits on
  the voice-chat buses, which are online-only.

### Engine compatibility (Godot 4.6.3 running a 4.5.2 game)
- **Characters no longer T-pose** (`src/compat/newer_engine.gd`, autoload `PortCompat`): up to Godot 4.5,
  `MeshInstance3D.skeleton` defaulted to `".."`, so the game's character scenes never store it; 4.6 defaults to an
  empty path and drew every character unanimated in its bind pose. An empty skeleton path on a mesh directly under a
  `Skeleton3D` is set back to `".."` as the mesh enters the tree. Only active on 4.6+. *Why:* user report from a PC
  test run (players T-posing in Manufacture Gun); confirmed with side-by-side 4.5.2/4.6.3 screenshots and a rig dump
  (bone animation identical, only the mesh's skeleton link missing). Same bug the Buckshot port fixed.

### Rendering performance (`src/render/render_settings.gd`, autoload `PortRender`; `src/core/settings.gd`, autoload `PortSettings`)
Visual-only; gameplay is never affected. *Why:* on phones the game is GPU-bound and shadows are ~75% of the GPU
time (Galaxy S24 Ultra, Knife at the Office 4P split screen: 59 ms per frame as made). Measurements in
docs/PERFORMANCE.md 2b.
- **Quality presets** from `config/graphics.ini` (`preset = auto | high | medium | low`, each value overridable):
  High = the PC look (desktop default). **Medium = dual-paraboloid omni shadows** (2 render passes instead of 6;
  screenshots practically identical; Knife 4P 59 → 25.5 ms on the S24 Ultra) - Android default. Low = Medium +
  shadows within 16 m of the camera, hard shadows, 85% 3D resolution, 30 fps.
- **Shadow distance never applies in Knife at the Office**: its walls' shadows hide other players (fog of war); a
  cut-off let light through walls and showed what the game hides.
- **No dark rooms on phones** (`src/render/mesh_chunks.gd`, Mobile renderer only): a level-sized floor or wall mesh
  (over 24 m, plain static triangles) is cut into 12 m pieces at load, triangles clipped at the borders, so each
  piece gets the 8 lights nearest to it. *Why:* in Knife at the Office the floor, walls and baseboards (66 × 66 m)
  are each reached by all 22 ceiling lights; with only 8 per mesh, rooms away from the middle went dark while
  their props stayed lit. ~115 ms once at load there. The pieces follow the original's render layers during play
  (found by a tag, not by name: Godot renames same-named siblings): the office adds each player's fog-of-war layer
  to the floor when the hunt starts and the fog cameras see only those, so pieces that kept the old layers made the
  whole hunt phase black.
- **Mine pings show on phones** (Exploding Collar Race, Mobile renderer only): a mesh there takes at most 8 omni
  lights, ranked by distance over range × energy, so the field's six floodlights always beat a mine's 2 m ping light
  for the ground and the ping only lit the sonar ring. Each ping light now gets a red glow disc on the ground, its
  size and colour, following the light's own fade. Lights at zero brightness are also hidden on that renderer so they
  don't take any of the 8 places (threshold 0.0005: the office's player AmbientLight sits at 0.01 and must stay).
  *Why:* tester report, the ping was barely visible on the phone.
- **Lights at zero brightness skip their shadow** until they light up again (every platform, no visible change).
- **Views nobody can see are not rendered** (every platform, no visible change): the window's own 3D view while the
  local split-screen pictures cover the whole window (1, 2, 4 players), and the intermission screen's view while the
  intermission scene is hidden (it was set to update always and drew the minigame's world and shadows during play).
  PC, 4 players: GPU time −37% in Knife at the Office, −22% in Chisel Gauntlet (docs/PERFORMANCE.md 2e). Also
  Chisel Gauntlet's dead-players lobby view (update always; its screen hangs in a room under the arena): rendered
  only while that screen is inside the view of a camera being drawn. Chisel 4P draw calls 9,946 → 5,923.
- **Low preset reworked** (2026-12-01): hard shadows, simpler distant models (`lod_threshold = 4`, `lod_bias_cap = 1`:
  the game forces full detail with `lod_bias = 128` on many objects), full resolution with dynamic resolution down to
  0.5 instead of a fixed 0.85; keeps 2-pass shadows, every-3rd-frame shadow refresh, 16 m shadow distance (never in
  Knife at the Office) and 30 fps. Phone: hard shadows −10 to −18%, LOD −4 to −6% (docs/PERFORMANCE.md 2h).
- **Dynamic resolution** (`min_render_scale` in graphics.ini): the views players look at lower their 3D resolution
  while the GPU misses the frame budget (90% of 1/fps cap) and raise it again when there is room; FSR 1 upscaling
  below full resolution. High off (as made), Medium down to 0.75, Low down to 0.5. Never applied to views that
  render data rather than a picture (Knife at the Office's fog-of-war mask); the fixed `render_scale` now skips those
  too (it used to scale them on Low). *Why:* Forklift Certified is per-pixel bound on the phone (½ scale: 47 → 60 fps)
  and weaker phones will be in more scenes.
- **Shadow refresh** (`shadow_refresh` in graphics.ini; needs our engine, engine/patches 0001-0002): a moving
  light's shadow (omni and, from engine patch 0012, spot) is redrawn every n-th frame. High 1 (as made), Medium 2, Low 3. Ignored on stock engines.
- **Split-screen views share shadows** (engine/patches 0014, `port_share_atlas`, turned on by PortRender): views
  whose cameras see the same shadow casters use one shadow atlas, so each shadow is drawn once a frame instead of
  once per player view. Views with private casters (Chisel Gauntlet, Burn Recycle) keep their own. PC, Knife at the
  Office 4P: 16.8 → 7.0 ms (High), 9.5 → 5.3 ms (Medium); no visible change (docs/PERFORMANCE.md 2j).
- **Engine fix: no endless shadow redraws** (engine/patches 0013, every platform): a light wanting a bigger shadow
  slot than was free was redrawn every frame although nothing changed (stock Godot behaviour).
- **32-bit shadow atlas on every viewport on Android** (Buckshot lesson: the 16-bit atlas lost shadows on Adreno).
- Android fps cap from the preset (60 / 30); desktop keeps the game's own frame-rate settings.

### Input (Phase 4; `src/input/port_input.gd`, autoload `PortInput`; `android/java/port/touch`; engine patch 0015)
- **Touch controllers** on Android: one or two players on the phone (`touch_players` in controls.ini, default 2: the
  screen split down the middle), each a virtual Godot joypad (14, 15), so the game's own local co-op treats them as
  controllers. Only the controls the current screen uses are shown (per minigame from the game's own input use);
  face buttons carry the game's prompt symbol (diamond of four dots). *Why:* the game is controller-only; phones
  have no controller by default.
- **Haptics**: vibration the game starts on a touch player's controller is played on the phone (`haptics`).
- **Android Back** presses Start (pause) for touch player 1 instead of quitting.
- **Focus**: `GameManager.game_focused` follows Android's app focus / resume (the game ignores all input while it is
  false and only set it from window focus events).

- **Touch d-pad** (`android/java/port/touch/TouchPad.java`, `TouchRenderer.java`; controls.ini `dpad = on | off`,
  launcher Controls > D-pad, default on): a d-pad above the stick, shown wherever the stick is. It sends Godot's d-pad
  buttons (11-14), which the game maps to the same up/down/left/right actions as the stick; four directions, the
  dominant one under the finger, sliding changes direction, nothing in the small centre. *Why:* the user found
  minigames that react to single presses hard with the stick, such as the stairs minigame (`escalator_pit`, which
  reads "just pressed" up/down/left/right).
### Settings overrides (`patches/versions.json` `overrides.common`)
- `application/config/use_custom_user_dir` + `custom_user_dir_name = MachinePartyAndroidPort`: our data never mixes
  with the PC game's saves.
- `physics/3d/physics_engine = GodotPhysics3D`: pins the physics engine the game was made with, whichever engine
  version runs it. Same value the game already uses by default.
- `input_devices/pointing/emulate_mouse_from_touch = false`: touch goes through our own input layer (Phase 4).
- `application/run/flush_stdout_on_print = true`: a frozen or killed game still leaves a complete log (lesson from
  the Buckshot port).

### Android (`patches/versions.json` `overrides.android`, texture conversion)
- **Textures converted for phones** (`tools/transcode_etc2.gd`, PC reference for the installer; applied by
  `build_patched_pck.py --etc2-dir`): the 550 S3TC textures become ETC2 (mipmaps kept; normal maps as RG11), the 3
  BPTC HDR skies become uncompressed half-float (ETC2 can't hold HDR; keeps the skies' brightness exact). Converted
  data replaces the desktop file in place and each texture's remap gets a `path.etc2` entry. *Why:* phones can't
  sample S3TC/BPTC, so scenes wouldn't load.
- **Mobile renderer** on Android (`rendering_method(.mobile) = mobile`), with Godot's silent `.mobile` quality cuts
  set back to the game's PC values (no vertex shading, no Lambert, 4096 shadow atlases, soft shadow quality 2, PC
  glow upscale and reflections). *Why:* PC-faithful defaults (Buckshot lesson: the `.mobile` overrides made the game
  look flat). Known loss: Godot's Mobile renderer has no SSAO (10 scenes use it). Phase 5 decides whether to keep
  Forward+ as an option.
- Landscape (`display/window/handheld/orientation = 4`, sensor landscape), Back doesn't quit
  (`quit_on_go_back = false`), file logging on.

### Launcher (Phase 6; `android/java/port/launcher`, engine patch 0016, docs/LAUNCHER.md)
- **Party Port app** (`io.github.deezcoder.partyport`): the launcher is the app's entry point and the game runs in its
  own `:game` process. *Why:* players need a way to set up their own copy and change settings outside the game.
- **On-device setup** (`Converter.java`, `native/partyconvert.cpp`): the player picks their own `Machine Party.pck`;
  it is identified, checked (size and SHA-256), patched exactly as `tools/build_patched_pck.py --android` does and its
  textures are converted for phones (S3TC/BC5 -> ETC2, BC6H skies -> half float). The picked file is only read.
  After an app update the converted game gets the new scripts without the game file. *Why:* the app must not contain
  any part of the game.
- **Settings pages** write the same `graphics.ini` / `controls.ini` the game side reads: graphics preset plus single
  overrides, touch players 2 / 1 / off (user's choice: a launcher setting, no in-game switch), touch look, vibration.
- **Required texts**: "you need your own copy from Steam", the not-affiliated notice, a Steam store link, the license
  scope. The app never connects to Steam or the game's online services.

- **New app icon** (`android/icon/source.jpg`, the project owner's art; `tools/make_icon.py` now builds the adaptive,
  themed and legacy icons from it): the art at 64 % on its own dark colour so launcher masks keep the frame.
### Multiplayer (`src/net`, `src/platform/steam_stub.gd`, engine patches 0017-0018; docs/MULTIPLAYER_NOTES.md)
- **Local network play**: the game's lobby scene runs unchanged on its Steam backend; our Steam stub answers its lobby
  calls with PortNet (`src/net/session.gd`): ENet on UDP 47620, announcements on 47630, 18-digit room codes. The main
  menu's Join opens our list of nearby games plus "join with copied code" (`src/net/join_menu.gd`). Android keeps a
  multicast lock and a low-latency Wi-Fi lock (`android/java/port/net/NetLock.java`); patch 0017 adds the network
  permissions. *Why:* real multiplayer without Steam or any official service.
- **Internet play**: WebRTC peer to peer (webrtc-native 1.2.2, MIT) with encrypted room signalling over public MQTT
  brokers (`src/net/room_signal.gd`), the Buckshot port's system. Local addresses are never sent; no relay server.
- **Short room codes and a code box** (`src/net/lobby_code.gd`, `src/net/join_menu.gd`): the room code is shown in the
  lobby as 12 characters (Crockford base32, from the Buckshot port) and can be typed into JOIN A GAME; COPY ROOM ID
  and INVITE copy it. *Why:* the user's request; 18 digits were long to read out and type.
- **The game's fonts in our boxes** (`src/ui/port_theme.gd`): chat, voice, join menu and room code use Terminal F4 /
  White Rabbit from the player's own game data. *Why:* the user's request; they now match the game.
- **Reconnecting after a drop** (`src/platform/steam_multiplayer_peer.gd`, `src/net/session.gd`): a dropped player's seat
  is held for 20 s while their game reconnects by itself (local network or internet room); held messages are delivered
  after. *Why:* Wi-Fi hiccups and phones switching networks, as in the Buckshot port.
- **ntfy.sh as a backup meeting point** (`src/net/room_signal.gd`): the same sealed messages over HTTPS on port 443.
  *Why:* a mobile network blocked all four MQTT brokers; ntfy.sh stayed reachable. It carries only the setup messages.
- **Text chat** (`src/net/chat.gd`, autoload PortChat; multiplayer.ini `chat`): a CHAT button in the lobby and during
  online games; messages go through the host (200 characters, plain text, 10 per 10 s). Touch: our boxes are passed
  through the touch view (`TouchPad.setPassRects`). *Why:* the user's request, as in the Buckshot port.
- **Voice chat** (`src/net/voice.gd`, autoload PortVoice; multiplayer.ini `voice`, `voice_mode`, `voice_volume`): a mic
  button (the Buckshot port's icon, `src/ui/mic.png`) next to CHAT, tap to switch or hold to talk, loudness gate,
  16 kHz IMA ADPCM through the host, a line saying who is talking. `audio/driver/enable_input = true`
  (`patches/versions.json`); patch 0018 adds RECORD_AUDIO and records with Android's voice-communication preset (echo
  cancelling, noise suppression). The mic starts off and nothing is stored. *Why:* the user's request.
- **Microphone choice** (`src/net/voice.gd`, `android/java/port/net/MicRoute.java`; multiplayer.ini `mic`): "MIC: ..." in
  the chat box cycles through the microphones (PC: the engine's input devices; Android: phone, wired/USB or Bluetooth
  headset through AudioManager's communication device). *Why:* the user's request.
- Launcher Multiplayer card: name, local network, chat, voice, talk mode, voice volume.

### Bots (`src/bots`, autoload `PortBots`; docs/BOTS.md)
- **Computer players for local games**: "+ BOT" / "- BOT" / "BOTS: <LEVEL>" in the local lobby (keys B / N) seat up
  to three bots on virtual devices 40-43 through the lobby's own `rejoin()`; a bot presses its own device's actions
  (`InputEventAction`) and reads only what a person can see. All 15 minigames in the game's local playlists have a
  brain. Easy / Normal / Hard (multiplayer.ini `bot_level`), and every bot has its own personality (reaction speed,
  pace, steadiness, focus, nerve, slips) with human-shaped timing, so bots don't play in lockstep. Bots press
  "ready" on the briefing screens. *Why:* to play alone or fill seats. The idea came from a PC mod; none of its code
  is used and no game script is changed.
- **Walk map for bots** (`src/bots/nav_grid.gd`): a floor grid sampled with physics once per minigame, A* routes
  around walls and furniture. *Why:* the office, the workshop and the duck field have no navigation mesh.
  Uses the players' real body capsule; zones are reached by their nearest reachable floor; a bot stuck for 5 s while
  walking marks the spot ahead blocked and re-plans; no walking straight at a far goal with no route.
- **Bots that don't know more than a person** (Knife at the Office): sight needs a clear line and light (close by, a
  flashlight beam, or the other's lit flashlight), hearing picks up running nearby; hunters search where they last
  saw or heard someone, survivors switch the light off and hide out of sight. Duck Hunt ducks take their own ways
  across; the sniper fires once its laser rests on a duck. Forklift bots no longer re-lift the crate they delivered.
  A Knife bot that can't get into reach of a desk within 10 s tries another.
- **Bots' split-screen views aren't drawn** (`src/bots/bot_views.gd`, multiplayer.ini `show_bot_screens`): in Knife at
  the Office, Chisel Gauntlet and Duck Hunt a bot's view is hidden and its viewport stops rendering, and the people's
  views take the screen with the minigame's own layout. *Why:* each view is a full extra render, for nobody.
- **Achievements and statistics paused while a bot is in the game** (`src/platform/steam_stub.gd`). *Why:* a bot's
  play must never unlock anything for the person.

### Performance overlay and reports (`src/ui/perf_overlay.gd`, autoload `PortPerf`; `android/java/port/perf/DeviceStats.java`)
- **Performance overlay**: a list in the top left corner, one value per line with a short coloured label (FPS with 1%
  low, FRAME time with the slowest frame, CPU, GPU, RES, DRAWS, MEM, PING, TEMP with Android's throttling level, BATT).
  Launcher: Graphics > Performance overlay, a switch plus a toggle per line (graphics.ini `perf_overlay`,
  `perf_<item>`); F3 on a keyboard. Ping is a small message to the host and back every 2 s, only while shown.
  *Why:* testers' request (a Snapdragon 680 felt smooth but couldn't say whether it held 60).
- **Performance line in the log** every 30 s, overlay on or off (`[port] perf:`: fps, 1% low, slowest frame, draw
  calls, video memory, the render settings in use, temperature). *Why:* exported logs then show how a game ran.
- **Export logs on the Game page** too (it was only under About), and the zip's info.txt names the chip. It now opens
  only Android's save dialog and writes the zip where the player picks (it used to save to Downloads and also open the
  share menu). *Why:* easier to find when reporting a bug; the user wanted one place, chosen by the player.

### Fixes
- **Online games showed the menu's touch buttons in minigames** (`src/input/port_input.gd`): only local games' minigames
  were recognised (`LocalGame`), so online play (`Game`) fell back to the menu set; the sniper minigame's shoulder
  buttons (scope speed) were missing. Found by testers.
- **Sniper view safety net** (`src/compat/game_fixes.gd`, autoload `PortFixes`, online clients only): a tester's friend
  saw another player's view instead of the scope on their first sniper turn. The game switches to the sniper camera only
  when the host's setup message for the sniper runs on that player's copy; if it is still missing 3 s after the sniper
  appears, the game's own setup runs locally, and if another camera is shown the sniper camera is made current again.
  Logs "[port] fix:" when it acts (never in normal PC tests). Cause not proven (no log from that game).
- **WebRTC steps in the log** (`src/net/session.gd`): whether each STUN server was found, and one line
  ("[port] webrtc: ...") before each call into the WebRTC library, on the joiner and the host. *Why:* a tester's phone
  (Huawei ANG-LX1, Kirin 820E, Android 10) never connects online, here and in the Buckshot port: his log stops a few
  seconds after joining, with no "asking the host to connect", no 30 s "lobby not found" and no broker timeouts, so the
  whole game stops inside the WebRTC calls, even with the STUN servers looked up in the background. The log is flushed
  per line, so his next log names the call that hangs.
- **Online play froze on some phones when connecting** (WebRTC library built here: `native/build_webrtc.bat`,
  `native/patches/mbedtls-android-urandom.patch`): the library's crypto code (mbedtls 3.6.7) reads its randomness from
  `/dev/random` on Android (its faster system call is only used on desktop Linux). On older Android kernels
  `/dev/random` waits whenever the kernel thinks it is low on randomness; on a tester's Huawei (Android 10) it never
  returned, so the connection's certificate was never made and the game froze in `create_offer`, as joiner and as
  host. Android builds now read `/dev/urandom`, which never waits (Android's own Java crypto uses it). *Found with:*
  the freeze watchdog's dump: the game thread waiting (futex) and four "RTC worker" threads in `read` on
  `/dev/random` (`_random_read`). The same library is in the Buckshot port and explains the same tester's failures
  there.
- **Freeze watchdog** (`src/core/freeze_watch.gd`, autoload `PortWatch`; `android/java/port/perf/ThreadDump.java`):
  when the game's main loop has not run for 5 s, the log gets each thread of the app with its state, the system call
  it waits in, the kernel wait and, for reads and writes, what the file handle points to (from /proc/self/task, read
  in Java because Godot's file access cannot read /proc on Android); again after 10 s if still stuck, 6 dumps at most;
  "the game runs again" when it recovers. Read only. *Why:* the Huawei tester's test4 log ends at
  "[port] webrtc: create_offer": the call never returns. Inside it the WebRTC library sets up its network part, waits
  for its DTLS certificate (made on a worker thread) and lists the phone's network addresses; the dump shows which
  one the game is stuck in. Checked on the S24 with a 7 s test sleep (settings folder file `watch_test`).
- **Launcher setup ran out of memory on phones** (`Converter.java`): converted textures were kept until the end of the
  setup; each is now released once written. Found on the first phone run (stopped at 492 of 553 textures).

### Developer tools (not part of the app)
- `tools/gdpck.py` (PCK format 3), `tools/build_patched_pck.py`, `tools/pc_bench.py`, `src_dev/test_driver.gd`
  (benchmark mode, rig dump, screenshots), `src_dev/net_driver.gd` `--net-minigame=<id>` (a custom game of one minigame), `tools/audit_repo.py`, `tools/compare_shots.gd`,
  `tools/transcode_etc2.gd`, `tools/make_test_apk.py`, `tools/phone_bench.py` (adb only: install, start, stop,
  read results; no taps or key presses).
