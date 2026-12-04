# Network multiplayer (next phase after the launcher): plan

User's call (2026-12-02): add real multiplayer instead of keeping the online buttons disabled. Hard rule: **never Steam,
Steam matchmaking or any official service**; games are played directly between devices (port to port): on the same
Wi-Fi with discovery, or by typing the host's address. No relay server of ours either, for now.

## What the game already has (read from the local recovered scripts; not in this repository)

- `NetworkManager` (autoload) picks a `MultiplayerBackend`. Two exist: `steam_backend.gd` (Steam lobbies) and
  `enet_backend.gd` (`EnetBackend`, ENet on port 25565, server IP fixed to 127.0.0.1; used by the developers in the
  editor). Outside the editor `_ready` forces the Steam backend and creates it at once.
- The ENet backend already does the whole join handshake: version check (`Globals.game_version`), player data
  (name, cosmetics), reconnect by name, "session ended" refusal, the 4-player limit, join queue while a game runs.
- Entry points: main menu Host (-> lobby scene, `NetworkManager.start_host`), Join (reads an 18-digit Steam lobby id
  from the clipboard, -> lobby scene, `start_client(name, lobby_id)`), the Steam lobby browser.
- The online game is the same minigames over Godot's high-level multiplayer (RPCs, MultiplayerSpawner, authority per
  player), so nothing in the minigames needs to change.

## Plan

1. **Backend**: our `src/net/lan_backend.gd` extends the game's `EnetBackend` (its class is global): host listens on
   25565, client connects to a chosen address instead of 127.0.0.1. NetworkManager uses it instead of the Steam
   backend (how: set `active_backend_type = Enet` before its first `create_backend`, then give the created backend
   node our script, or hook `set_active_backend`; to be tried, preferring no game-script edits).
2. **Discovery**: the host broadcasts a small UDP beacon on the local network every second (port 25566: app id, host
   name, players, game version, port); the Join screen lists hosts it hears. Android needs a Wi-Fi multicast lock to
   receive broadcasts (Java side, `CHANGE_WIFI_MULTICAST_STATE`) and the `INTERNET` permission.
3. **UI**: Join opens our dialog (hosts found + "enter address") instead of reading the clipboard; Host shows the
   phone's local address. Players' names: from a launcher setting (nickname).
4. **Rules**: only players running Party Port with the same game version and the same app protocol can join
   (beacon/app id + `game_version`). Nothing goes to the internet unless the player types an outside address.
5. **Checks**: two PC instances on one machine, then PC + phone, then two phones; every minigame once with 2-4
   players; host leaving, client leaving and rejoining mid-game.

Open questions for later: PC <-> phone play (needs a desktop build of the port), voice chat (the game's VOIP buses
are online-only; keep off at first).

## Step 1 done: local network (2026-12-03)

- Hook: the game's lobby scene always uses its **Steam backend**; our Steam stub (`steamInitEx` succeeds when PortNet
  is loaded) answers the lobby calls and our `SteamMultiplayerPeer` (a `MultiplayerPeerExtension`) carries the
  traffic. No game script is changed. The peer can hold several connections (local players now, internet players
  through WebRTC next) and forwards Godot's packets; SceneMultiplayer relays between clients through the host.
- `src/net/session.gd` (autoload PortNet, before Steam): ENet server on UDP 47620 (up to 47629), announcements by
  UDP broadcast to 47630 once a second (limited broadcast, each private /24's broadcast address, and loopback for two
  copies on one PC), lobby id = 18 random digits (the game's "copy lobby ID" button copies it), random player id per
  device, nickname from multiplayer.ini. Joining by code listens up to 6 s for that lobby.
- `src/net/join_menu.gd` (PortJoinMenu): the main menu's Join opens a list of games on this network plus "join with
  copied code" (a room code or a host's IP address). The lobby's invite button copies and shows the code.
- Android: `android/java/port/net/NetLock.java` (multicast lock while listening, low-latency Wi-Fi lock while in a
  lobby), engine patch 0017 (INTERNET, ACCESS_NETWORK_STATE, ACCESS_WIFI_STATE, CHANGE_WIFI_MULTICAST_STATE,
  WAKE_LOCK).
- Tests (`src_dev/net_driver.gd`, `--net=host|join`): two PC copies; S24 Ultra hosting + PC joining; PC hosting + S24
  joining. Each time: lobby found by announcement, joined, host started, both reached the first minigame (Exploding
  Collar Race) and saw the other player move; phone at 60 fps. Some "node not found" errors while the slower copy
  loads the minigame (load-order noise in Godot's multiplayer; to compare with the original online game later).

## Step 2: internet play over WebRTC (2026-12-03, the Buckshot port's system)

- Room signalling: `src/net/room_signal.gd`, from the Buckshot port (same author) with Party Port's own key
  derivation and topics (`partyport-room-v1|<code>`, `partyport/v1/<hash>`). Four public MQTT brokers over wss at
  once; messages AES-256-CBC + HMAC-SHA-256 with keys from the room code; brokers see a hash, never the code.
- The host waits in the room for its lobby id; a joiner with a code listens on the local network for 2.5 s first,
  then sends a WebRTC offer (its chosen peer id 2..2^31-1 and the game version) through the room, resent every 4 s;
  the host answers, ICE candidates follow through the room, then the game runs over Godot's
  `WebRTCMultiplayerPeer` (server mode on the host, client on the joiner), added to our SteamMultiplayerPeer next to
  the ENet server, so local and internet players can share one lobby.
- Local addresses ("typ host" candidates) are never sent through the room; STUN (Google, Cloudflare) by address,
  looked up in the background. No relay: two strict carrier NATs cannot connect (as in Buckshot).
- WebRTC library: webrtc-native 1.2.2 (MIT), Android build made here since test6 (`native/build_webrtc.bat`, one mbedtls patch, see the end of this file), before that the Buckshot port's builds: `android/jniLibs/arm64-v8a`
  (template_debug / template_release .so, local, not in git), Windows debug DLL next to the PC test executable.
  Listed in `res://.godot/extension_list.cfg` by `tools/build_patched_pck.py` and `Converter.java`
  (`src/net/webrtc.gdextension`). Without it, only the local network is offered.
- Tests: two PC copies with the local network off (room code through the brokers, WebRTC, match, movement in sync);
  S24 Ultra hosting + PC joining by code with the PC's local network off: room, answer, direct WebRTC connection,
  match at 60 fps on the phone, movement in sync. Both devices were behind the same router (the router allowed the
  way back in to its own public address); a test from mobile data is still to do.
- PC tests run on the Godot 4.6.3 editor binary (`.work/pc/4.6.3e`, it loads the debug WebRTC DLL; its headless mode
  crashes, so tests use small windows).

## Step 3: text and voice chat (2026-12-03, from the Buckshot port's newest release)

- `src/net/chat.gd` (PortChat) and `src/net/voice.gd` (PortVoice), adapted from the Buckshot port. Both ride on RPCs on
  the PortNet node: members send to the host, which checks the sender and limits (chat 10 per 10 s, voice 100 frames a
  second, 512 bytes at most) and forwards to the others. Voice frames are unreliable RPCs.
- Buttons at the top right of the lobby and the match: mic icon, then CHAT. A line under the chat's boxes says who is
  talking (it moves below the chat's message popup or its open box). On the PC, V does what the mic button does.
- Touch: the touch view lets fingers on our boxes through (`TouchPad.setPassRects`, rects in 0..1 window units, sent
  every 0.25 s when they change); taps are handled in GDScript since the game does not turn touches into clicks.
- Android: engine patch 0018 (RECORD_AUDIO, OpenSL recorder with SL_ANDROID_RECORDING_PRESET_VOICE_COMMUNICATION);
  the permission is asked the first time the mic is switched on. `audio/driver/enable_input = true` in the overrides.
- Test flags (`src_dev/net_driver.gd`): `--net-chat` (a line every 8 s, counts the others' lines), `--net-voice` (test
  tone instead of the mic), `--net-shot` (window pictures). Two PC copies on the local network: chat lines arrive both
  ways, about 1,800-2,500 voice frames received each way with none late; the talking line no longer covers the popup.
- Real microphone (2026-12-03): S24 Ultra hosting, PC joining. The user tapped the mic: Android asked, permission
  granted, mic at 44.1 kHz; the PC received the speech (the gate opened and closed with the talking, none late);
  the mic switched off and on again by tap; a chat line typed on the phone reached the PC.

## Mobile data test and the ntfy.sh backup (2026-12-03)

- S24 Ultra on mobile data (Saudi carrier), PC at home. First runs: the phone reached none of the four MQTT brokers
  (8084, 8884, 8081 timed out; shiftr.io on 443 only now and then), while normal sites and ntfy.sh worked, so the PC's
  offer never arrived. The Buckshot port uses the same brokers and would have the same problem on that network.
- Added ntfy.sh as a fifth meeting point (`room_signal.gd`): WebSocket subscription `wss://ntfy.sh/<topic>/ws`, HTTPS
  POST to publish, `Cache: no` and `Firebase: no`, topic `partyport_v1_<same hash>`, same sealed messages (base64,
  under 3900 bytes). Dev flag `--port-room-only=mqtt|ntfy`. Two PC copies with only ntfy.sh: joined and played.
- With the backup, the phone on mobile data got the offer and the PC got the answer; the brokers also came through
  after a minute. The direct WebRTC connection still did not form (the carrier's NAT; STUN alone cannot get through
  it). Only a TURN relay would fix that, which would carry the game traffic through a server: not done (direct play
  only, the user's rule), to be decided by the user.

## Microphone choice (2026-12-03)

- The chat box's top row has "MIC: ..." (voice.gd `_build_picker`), which cycles through the microphones and saves the
  choice in multiplayer.ini `mic` (PortSettings.save_value keeps the file's other lines). Default "Auto" = the system's
  pick; a chosen device that is gone falls back to it. Switching while the mic is on restarts the capture at once.
- PC: the engine's list (AudioServer.get_input_device_list; "Microphone (X)" shown as "X"), set with input_device.
- Android: the engine's OpenSL driver cannot list or pick inputs, so `android/java/port/net/MicRoute.java` uses
  AudioManager.getAvailableCommunicationDevices / setCommunicationDevice (Android 12+): phone microphone, wired or USB
  headset, Bluetooth headset. Set while the mic is on, cleared when it goes off (a Bluetooth headset leaves call mode,
  which lowers its sound quality while active). Our recording uses the voice-communication preset, which follows it.
- Tests (`--net-mic-cycle`, `--net-mic-on`): PC lists Auto, Steam Streaming Microphone, G06-BT and switches while the
  real mic is on; S24 Ultra lists Auto and Phone microphone (no headset connected) and switches cleanly.

## Reconnecting after a drop (2026-12-03, like the Buckshot port's REJOIN_GRACE)

- Before: short hiccups survived inside ENet/WebRTC's own timeouts; a real drop removed the player at once (the game
  keeps their score and takes them back if they join again with the code; a host drop sends everyone to the menu).
- Now `SteamMultiplayerPeer` holds a dropped player's seat for 20 s while their game reconnects by itself, and the game
  does not notice. Players have their own ids that survive a new connection (the joiner picks one, the same as its
  WebRTC peer id, plus a secret); every packet has a leading byte (0 game data, 1 control: hello / welcome / bye).
  While a seat is held, reliable packets for it are kept and sent after the reconnect (unreliable dropped); the joiner
  keeps its own the same way. Packets on their way when the connection died are lost (as in the Buckshot port).
- PortNet reconnects the way the player joined: the host's address on the local network (a new try every 3 s), or a new
  WebRTC offer through the room with the same peer id marked "re" (the host replaces the dead connection and accepts it
  even once the lobby is no longer joinable). "bye" = leaving on purpose (no hold); a host's bye ends the joiner's game.
- Dev flags: `--net-drop=S` (a joiner drops without a goodbye S seconds into the first minigame), `--net-drop-block=S`.
- PC tests: local network (reconnected at once, 8 held messages, play and chat went on); internet room (reconnected
  after 1.0 s, 132 held messages, play went on); reconnect held off 25 s (the host dropped the seat after 20 s and played
  on, the joiner went back to the menu). No new errors after the reconnects. Phone run still to do (it was on mobile
  data, where the direct connection does not form).
- Not covered: the host dropping (its players reconnect to it for 20 s, but a host that loses its network for longer
  ends the game); a joiner quitting without a goodbye (app killed) is held 20 s before the game hears it left.

## Reconnect on the phone, and goodbyes on quit (2026-12-03)

- S24 Ultra on Wi-Fi: phone hosting, PC guest dropped: seat held, reconnected at once, play went on at 60 fps on the
  phone. PC hosting, phone guest dropped: reconnected after 0.1 s, play went on at 60 fps.
- Found: a host that quit left its players reconnecting for 20 s, and a guest that quit was held 20 s. Causes: ENet tore the
  connection down before the goodbye left (the game's own shutdown does call close()), and a joiner's ENet peer throws
  away packets that arrive with the disconnect (client mode calls close()). Fixes in `SteamMultiplayerPeer`: a 60 ms
  linger with one more poll after the goodbye, and disconnects handled after the packets of the same poll. (A goodbye
  on NOTIFICATION_PREDELETE was tried and removed: a script cannot call its methods there.) PC checks: host quits -> "the host closed the lobby" at once;
  guest quits -> no seat held; drop and reconnect still work.
- Not done: the internet-path drop with the phone, and a headset in the mic picker on the phone.

## Short room codes, a code box, the game's fonts (2026-12-03, as in the Buckshot port)

- `src/net/lobby_code.gd` (from the Buckshot port): the 18-digit lobby ID as 12 Crockford base32 characters in groups
  of four (7K3Q-M9XD-2PHT); case and dashes do not matter, O reads as 0 and I/L as 1; the 18 digits still work. The
  number itself is unchanged (it also keys the internet room). The user asked for base62 "the same way as Buckshot";
  Buckshot uses base32 on purpose (base62 would be case-sensitive), so base32 it is.
- Lobby: "ROOM CODE  XXXX-XXXX-XXXX" above LEAVE / COPY ROOM ID / INVITE (join_menu.gd `_hook_lobby`); COPY ROOM ID
  and INVITE copy the short code (the game's digits are replaced 0.2 s later).
- JOIN A GAME: a box to type the code and a JOIN button, next to the list and "join with copied code". Its boxes are
  passed through the touch view (PortChat now routes taps on registered boxes also while the chat is hidden).
- Fonts: our boxes use the game's own fonts at runtime (`src/ui/port_theme.gd`: Terminal F4 for buttons and text
  fields, White Rabbit for other text, as in the game's lobby theme).
- Tests: PC guest typed the code in lower case and joined over the internet room; COPY ROOM ID left the short code on
  the clipboard; pictures of the lobby and join screen checked. Phone (0.1.0-test2): the user typed the PC's code,
  joined, chatted.

## Tester session (0.1.0-test2, 2026-12-03)
- The user and a friend (Snapdragon 680) played online together: ran "pretty much perfectly", smooth on the 680.
- Online minigames showed the menu's touch buttons (port_input only knew local games); fixed in test3.
- The friend's first sniper turn (duck_hunt) showed the other player's view. The game makes the sniper camera current
  only in `set_player_presence`, sent by the host right after spawning the sniper; if it never runs on the sniper's
  copy, Godot falls back to another camera in the scene (the duck's). Not reproduced; spawn is sent before the RPC on
  the same reliable channel, so the order should hold. Safety net in test3: `src/compat/game_fixes.gd` (logs
  "[port] fix:"). Look for that line in testers' logs.
- test3 adds a ping line to the performance overlay (unreliable RPC on /root/PortPerf, host <-> each player).

## A phone that freezes when connecting (tester logs, 2026-12-03)

- Tester on a Huawei ANG-LX1 (nova, Kirin 820E, Mali-G57, Android 10, test3), who also never connected in the Buckshot
  port. Logs: `logs/` (not in git). All 5 sessions: joins by code, room code shown, 1-4 of the 5 meeting servers
  connect, then the log ends. Missing: "room: asking the host to connect" (2.5-6 s after joining), the 30 s "lobby not
  found", and "unreachable" for the brokers still connecting (10 s). The log is flushed per line, so the game stopped
  within seconds of joining: inside the WebRTC calls (create the peer, initialize, add_peer, create_offer). Not the
  carrier: a blocked network would leave the game running and log the failed connection.
- Same picture in his Buckshot 1.0.3 logs, which led to the background STUN lookup (Buckshot 1.0.4); Party Port has
  that, so something else in the WebRTC library hangs on this phone.
- Added "[port] STUN server ...: found/could not be looked up" and "[port] webrtc: <call>" before each WebRTC call
  (joiner and host). PC pair test over the room: all lines in order, joined and played. Next: his log with these lines;
  ask whether the lobby screen freezes completely.
- test4 log (same phone): STUN servers found (74.125.250.129, 162.159.207.0), 3 brokers, then "webrtc: multiplayer
  peer", "create_client", "new connection object", "initialize", "add_peer", "create_offer" and nothing more: the
  game hangs inside `create_offer` (webrtc-native `setLocalDescription(Offer)`, libdatachannel 0.24.6 with libjuice).
  Candidates inside: `initIceTransport` (juice_create), `populateLocalDescription` waiting for the certificate future
  (`make_certificate` on libdatachannel's thread pool, started at initialize), `gatherLocalCandidates` (libjuice:
  conn thread, getifaddrs, STUN by address). Sources: `../buckdroid roulette/.cache/webrtc-native`.
- test5 adds the freeze watchdog (PortWatch + ThreadDump.java): after 5 s without a frame, every thread's state,
  system call (futex = waiting for another thread, e.g. the certificate; recvfrom/recvmsg on a netlink socket =
  listing addresses; getrandom/read of /dev/random = waiting for randomness) and kernel wait. Checked on the S24 with a
  test sleep: the game's thread (VkThread) is marked.
- test5 log: game thread (VkThread) in futex, four "RTC worker" threads in `read [_random_read]` on `/dev/random`.
  Cause: mbedtls 3.6.7 uses the getrandom system call only with glibc, so on Android it reads
  `MBEDTLS_PLATFORM_DEV_RANDOM`, default `/dev/random`, which blocks on kernels before 5.6 while the entropy estimate is
  low (his Kirin 820E kernel; the S24's newer kernel never blocks). libdatachannel makes the DTLS certificate on its
  thread pool at `initialize`; `create_offer` waits for it. Fix: our own build of webrtc-native
  (`native/build_webrtc.bat`, source in `.work/webrtc-native`, copied from the Buckshot port's checkout of 1.2.2-stable)
  with `native/patches/mbedtls-android-urandom.patch` (`/dev/urandom` on Android). getrandom was not enabled instead:
  older Android versions may not allow it for apps, which would make the connection fail outright.
- Confirmed 2026-12-04: on test6 the Huawei tester joins online games.
