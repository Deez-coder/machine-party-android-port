# Phase 0 + Phase 1 audit: Machine Party (Steam, Windows)

Audited 2026-11-27 against the developer's own Steam install. Game internals are described by file and function
name only. No game code, assets or recovered scripts are reproduced here or committed anywhere. The recovered
working copy lives in the gitignored `.work/recovered/`.

## 0. Engine identification

| Item | Finding |
| --- | --- |
| Engine | **Godot 4.5.2.stable.official** (stock official export template, `Machine Party.exe`) |
| Game version | `v2.1.2` (the game's own version string), Steam app 4108000, build 24734326 |
| Install layout | `Machine Party_Windows/` with a **separate** `Machine Party.pck` (634.8 MB). The PCK is **not** embedded in the .exe |
| PCK | Format 3, flag `REL_FILEBASE`, **not encrypted**, 4,243 files |
| Scripts | 371 GDScript files exported as **binary tokens** (`.gdc`, bytecode version 101). GDRE Tools 2.7.4 decompiles all 371 with 0 failures, 27 s on PC |
| Renderer | **Forward+** (no `rendering_method` set; features `4.5, Forward Plus`) |
| Base resolution | 960 x 540, stretch mode `viewport`: the game renders 3D at 960x540 and scales it up |
| Physics | Project default (GodotPhysics3D; `physics/3d/physics_engine` not set) |
| C# / Mono | No |
| Ownership check / DRM | **None.** `Steamworks.initialize_steam()` only records whether `steamInitEx` worked. Host/Join show a message if it didn't. Local play never checks Steam |

Identification data for `patches/versions.json` (hashes and sizes of the user's own files, no content):

| File | Size | SHA-256 |
| --- | --- | --- |
| `Machine Party.pck` | 634,798,100 | `326cc3988d3ac554d1f288bed89b1f89d450f78ec9d4470f88558975753dfa8e` |
| `Machine Party.exe` | 96,412,672 | `87ca9313fd86bdf84609caf04e258e7f79985113fd12b072ca1fa80fe8cf5f39` |
| `project.binary` (inside the PCK) | 35,799 | md5 `1bf5dbe028b126dda2aeea89688de2c6` |

**Compared with Buckshot Roulette:** Buckshot is Godot 4.1.1, with the PCK embedded in an 800 MB .exe and scripts as
plain text. Machine Party is 4.5.2, with a separate PCK and compiled scripts. The Buckshot port runs on Godot 4.6.3.

Bytecode check: per GDRE's bytecode table, every Godot release from 4.5.0 to the newest one GDRE knows uses bytecode
version 101. So the game's `.gdc` files load unchanged on 4.5.2 **and** on 4.6.x. Neither engine choice needs
decompiling on the phone.

## 1. Project structure

### Autoloads (in project order)
`Globals` (autoloads/globals.gd: settings, saves, playlists, minigame enum), `Steamworks` (modules/steamworks: Steam
init + callbacks), `NetworkManager` (modules/multiplayer: backend selection, RPC entry points), `GameManager`
(input-device switching, mode flags, Steam join requests), `PlayerManager` (player presences + MultiplayerSpawner),
`DecalManager`, `EffectManager`, `SoundManager`, `CursorManager`, `Shaker` (addon), `PauseMenu`, `GlobalOverlay`,
`MusicManager`, `PropManager`, `MultiplayerInput` (addon), `AchievementManager`, `DebugTools`,
`LocalizationDebugMenu`.

### Main scenes
`scenes/bootstrap` (entry) → `scenes/main_menu` → `scenes/local_lobby` → `scenes/local_game` (local co-op)
or `scenes/lobby` → `scenes/game.tscn` (online). Others: `scenes/character_customization`, `scenes/credits`,
`scenes/debug_lobby` (dev only), `modules/pause_menu`, `modules/multiplayer_lobby/multiplayer_menu` (Steam lobby
browser).

### Game-state scripts
`scripts/scenes/game/game.gd` (online session) and `scenes/local_game/script/local_game.gd` (local session), each
driving a state machine (`modules/state_machine`) with the states in `scripts/scenes/game/states/`: session intro
→ minigame pick → brief → cutscene transition → playing → end → session end. Each minigame derives from
`modules/minigame/minigame.gd` with a shared UI (`minigames/shared`). The intermission/score screen is
`minigames/intermission_new`.

### Third-party addons inside the game (MIT-licensed upstream projects, the game's copies)
`multiplayer_input` (per-device InputMap actions), `shaker` (camera shake), `jigglebones`. They ship with the game. We
use them through the game and never copy them.

## 2. Minigames

The default playlist (`Globals.default_playlist`) has 16 minigames plus one cutscene round. Three more
(`ShapeCutter`, `ScavangerChairs`, `MemorizePath`) are in the enum but not in the playlist or the custom whitelist.
They are unused or prototypes. All minigames take 2-4 players (`NetworkManager.MAX_PLAYERS = 4`).

| Minigame (rounds) | Input actions (via DynamicInput) | Camera (local mode) | Heavy features |
| --- | --- | --- | --- |
| Exploding Collar Race (3) | move + action_1 | shared | 9 shadowed lights, SSAO, 3 particle systems |
| Chisel Gauntlet (2) | move + action_1; **aim** (mouse for keyboard player, stick for pads) | **split screen 1-4** + jumbotron viewport | 24 shadowed lights, SSAO, fog, 226 meshes, ×4 viewports. **Worst case** |
| Manufacture Gun (3) | move + action_1/2 | shared | 15 shadowed lights, SSAO, fog, decals |
| Escalator Pit (2) | move | shared | 6 shadowed lights, SSAO |
| Duck Hunt (2) | move + action_1/2 + shoulders + triggers; hunter **aims** (mouse-look or stick) | **split screen** (duck / hunter views) | 11 shadowed lights, SSAO, glow, 210 meshes |
| Disco Dodge (3) | move + action_1 | shared | light |
| Green Pea (2) | action_1/2 | shared | 223 meshes, 10 decals |
| Cutscene round (1) | move | shared | 8 shadowed lights, glow |
| Train Race (3) | move + action_1 | shared | 8 shadowed lights |
| Knife at the Office (3) | move + action_1/2 | **split screen** + fog-of-war viewport | 25 shadowed lights, SSAO, ×4 viewports. **Worst case** |
| Smoke Break (2) | action_1 | shared | 6 GPU particle systems, 13 decals |
| Junk Platform (3) | move + action_1 | shared | rigid-body cubes (physics) |
| Spine Breaker (3) | move + action_1 | shared | light |
| DVD Roomba (3) | move + action_1 | shared | light |
| Forklift Certified (3) | left/right + action_1 | shared | 11 shadowed lights, decals |
| Burn Recycle (2) | action_1/2 | **split screen** | 12 shadowed lights |

"move" = the up/down/left/right actions (left stick, d-pad, WASD/arrows). Every minigame can be played with a
**stick + at most 4 buttons** (plus shoulders/triggers in Duck Hunt). No minigame needs online play.

## 3. Native dependencies (GDExtensions)

| Extension | Used for | Android plan |
| --- | --- | --- |
| `godotsteam` | Global `Steam` singleton: init, achievements/stats, lobbies, overlay invite, friend names | Not loadable (no Steam on Android). Replace with a **`Steam` autoload stub** (as Buckshot's `steam_stub.gd`): achievements/stats stored locally, Steam online features report "not available" |
| `steam-multiplayer-peer` | Class `SteamMultiplayerPeer` used by `modules/multiplayer/backends/steam_backend.gd` | **Compile hazard:** `steam_backend.gd` declares a variable of that type, and `NetworkManager` preloads it. Without the class, the NetworkManager autoload fails to compile. Plan: a tiny **engine module** in our build registering a no-op `SteamMultiplayerPeer` class (original code). Zero script edits. Buckshot never had this problem |
| `audio_gate` | `AudioEffectGate` on the two VOIP buses (`default_bus_layout.tres`) | VOIP is online-only and gets disabled. Register a pass-through `AudioEffectGate` class in the same engine module, so the bus layout loads without errors |

The converter removes the three `.gdextension` files and `.godot/extension_list.cfg` from the converted PCK.

## 4. Multiplayer map

- **Abstraction already in the game:** `MultiplayerBackend` (modules/multiplayer/backends/multiplayer_backend.gd)
  with **two implementations**: `steam_backend.gd` (Steam lobbies + SteamMultiplayerPeer) and **`enet_backend.gd`**
  (ENetMultiplayerPeer, fixed port 25565, used by the developers in the editor). `NetworkManager._ready` forces the
  Steam backend in exported builds.
- **Online gameplay** uses Godot's high-level multiplayer API: RPCs across the game (~690 `@rpc`/authority checks in
  minigames, 68 in game.gd), a MultiplayerSpawner in PlayerManager, and authority per PlayerPresence.
- **Online entry points:** main menu Host and Join buttons (`main_menu.gd` start_host/start_join, Join reads a lobby
  id from the clipboard), the lobby browser (`multiplayer_menu.gd`), Steam invites
  (`GameManager._on_steam_join_requested`, `Steam.activateGameOverlayInviteDialog` in the lobby/intermission),
  reconnect (`scenes/lobby/components/reconnect_handler.gd`), VOIP (`modules/voip`, microphone capture).
- **Local co-op (v2.0 feature):** main menu → Local → Original / Custom / Arcade → `local_lobby` →
  `local_game`. It sets `multiplayer.multiplayer_peer = OfflineMultiplayerPeer`, so every RPC runs locally and
  **nothing touches Steam or the network**. Fully playable offline.
- **Slots and devices:** `local_lobby.gd` polls `local_join` for every unjoined device (connected joypads plus
  device **-1 = keyboard/mouse**), up to 4 players. Each player's `PlayerPresence` carries `device_id`, `using_joystick`
  and `local_main`. The first joiner owns the UI (`MultiplayerInput.set_ui_action_device`). **At least 2 ready players
  are required to start.**
- **Controller disconnect:** in the lobby, a disconnected pad's player is removed. During a match,
  `PlayerPresence.local_controller_connected` turns false, and most player scripts already check it (input ignored
  until the pad returns). There is no re-claim UI. Ours adds that.
- **Bots / AI players:** none. Debug players exist only in editor/debug builds.

Full touchpoint list for the future LAN phase goes in `docs/MULTIPLAYER_NOTES.md` (Phase 3).

## 5. Input

- **All gameplay input** goes through one static helper, `modules/utilities/dynamic_input.gd` (`DynamicInput`). In
  local mode it forwards to the `MultiplayerInput` addon, which duplicates every joypad action per device
  (`"<device><action>"`); device -1 reads the plain actions (keyboard + mouse). 78 call sites, all with a device id.
- Other direct reads: `Input.is_action_just_pressed` in intermission, duck hunt, manufacture gun (action_4),
  scavenger chairs, shape cutter. `_input`/`_unhandled_input` in chisel gauntlet, duck hunt (mouse motion), escalator
  pit, forklift, green pea, memorize path, intermission, the pause menu and GameManager (device switching).
- **Mouse-only paths:** chisel gauntlet aim for the keyboard player (mouse position + `warp_mouse`, a fake cursor per
  viewport) and the duck hunt hunter (mouse-look). Both have joystick alternatives.
- **Menus:** Godot Controls with `ui_*` actions (ui_accept is joypad A). Controller focus is handled by the game.
  `GameManager.switch_input_device` hides the mouse and blocks mouse input while a pad is used.
- Input map: move = WASD/arrows/left stick/d-pad. action_1..4 = J K L I (also Z X C V) / A B X Y. pause =
  Esc / Start. local_join = any face button, d-pad or shoulder. local_leave = Esc / Back. Triggers and shoulders exist
  for Duck Hunt.

## 6. Rendering

- Forward+ with **SSAO in 10 scenes**, glow in 6, fog in 6. No SSR, SSIL, SDFGI, volumetric fog, VoxelGI or
  lightmaps.
- **Shadows dominate:** 172 shadowed lights (151 omni, 15 spot, 6 directional). Knife at the Office has 25,
  Chisel Gauntlet 24, both drawn in up to 4 split-screen viewports. Buckshot's lesson ("shadows are the heat") applies
  even more here.
- 42 GPU particle systems, 58 decals, 64 skeletons, 2,235 mesh instances in total. Low base resolution (960x540)
  keeps fill cost small.
- Textures: 842 total. **550 S3TC + 3 BPTC** (VRAM-compressed, need transcoding), 288 lossless (usable as they are),
  none above 2048 px. 244 MB of `.ctex` (Buckshot: 874 S3TC textures, 416 MB).
- Shaders: ~30 small custom shaders (posterize, VHS/CRT, vignette, outline, colour-blind filter, a few per minigame).
  Nothing Forward+-only.
- **Mobile renderer note:** SSAO is Forward+-only. On the Mobile renderer those scenes lose their ambient occlusion.
  Decide in Phase 5 whether Forward+ stays available as the "High" option (as Buckshot's PC-faithful default) or
  Mobile becomes the default.

## 7. What needs changing, and how (target: zero game-script patches)

| Need | How | Patch to a game script? |
| --- | --- | --- |
| Steam singleton missing | `Steam` autoload stub (from Buckshot) | No |
| `SteamMultiplayerPeer` / `AudioEffectGate` classes missing | Stub classes in an engine module | No |
| Achievements/stats | Through the Steam stub → local storage | No |
| Hide/grey online entry points | Our autoload finds the main menu's Host/Join buttons when the scene enters the tree, disables them and adds a "Coming soon" note. Steam invites never fire (stub). A guard keeps the lobby scene from loading | No |
| Future LAN backend | The game's own `MultiplayerBackend` interface. Our backend later replaces the Steam backend script by path or by stub hook | No (later phase) |
| Touch input | Virtual controller fed into the engine as a joypad device (see decision 5) | No |
| Back button / pause | Our autoload sends the `pause`/`local_leave` events, as Buckshot's back_button.gd did | No |
| Textures | Transcode S3TC/BPTC on device | No (data conversion) |
| Renderer / quality | project.binary overrides + our render-settings autoload | No |
| Windows-only paths | None found. Saves already use `user://` | No |
| Window/fullscreen/vsync settings in the game's options | Harmless on Android. Hide if confusing (Phase 6) | No |

## 8. Buckshot Roulette port: what to reuse

| Buckshot piece | Verdict |
| --- | --- |
| Java launcher (`LauncherActivity`, `KitActivity`, `LogExport`, `StaleScripts`, `FrameRate`) | **Reuse/adapt.** The launcher kit is the same Java code base |
| `Converter.java` + `native/bdconvert.cpp` (S3TC→ETC2, reads the picked file in place) | **Adapt:** PCK format 3 instead of 2, read the separate .pck, add BC7 (BPTC) decoding (bcdec supports it) |
| `tools/gdpck.py`, `ecfg.py`, `build_patched_pck.py`, `audit_repo.py`, `package_apk.py`, test driver | **Adapt** (PCK v3) / reuse |
| `src/platform/steam_stub.gd`, `platform.gd` | **Adapt.** Different Steam call set; drop leaderboards, lobbies report unavailable |
| `src/core/settings.gd`, `render/*` (render settings, perf overlay, thermal guard, idle pacing) | **Reuse/adapt** |
| `src/input/back_button.gd`, `ui/toast.gd` | **Adapt** |
| `src/input/touch_adapter.gd` (touch→mouse with hover frame) | **Mostly does not apply:** Machine Party is played with sticks and buttons, not by clicking 3D objects. Kept only for menus if needed |
| `TouchPad.java` / the touch kit's `TouchControlsView` | **Reuse, extended** for per-minigame layouts and several touch players |
| `src/compat/newer_engine.gd` (4.1→4.6 fixes) | **Does not apply** if we stay on 4.5.2. Partly applies on 4.6 (scene-change clear colour, release null-call guard) |
| `src/net/*` (WebRTC + MQTT internet play), `ui/chat.gd` | **Does not apply.** Online stays disabled. The future phase is LAN-only and uses the game's own ENet path |
| Engine patches 46-0001..0019 | Shadow budget, 60 Hz, touch boost, launcher entry/`:game` process, pointer and stale-script fixes: **port to the chosen version.** Instance-fade patch: check whether 4.5's Mobile renderer needs it |
| gdsdecomp | Buckshot **did not** compile gdsdecomp into its engine (plain-text scripts, nothing to decompile). The prompt's statement that it did is not accurate. See decision 4 |

## 9. UI kits

- **Launcher UI kit:** native Android Java (`KitActivity`: page, tabs, cards, choice/slider/toggle, dialogs,
  background work, ini contract). The reference folder holds SMO Android Port's full launcher and in-game menu.
  **Missing for this game:** a step-by-step onboarding flow (welcome/ownership, how to copy files, select, version
  check), an install progress card with stages (Buckshot has one to adapt), a controller test page, a player-slot /
  device page, an About/licenses page, a "newer launcher needed" notice.
- **Touch controls kit:** native Android `View` (Switch-style pad, sticks appear under the finger, layout editor,
  `controls.ini`). It assumes **one** touch player with a full console pad. **Missing for this game:**
  per-minigame layouts defined in data (most minigames need a stick + 1-2 buttons), a "two players share the phone"
  layout (left and right halves), a mapping from the kit's Switch buttons to Godot joypad buttons, and the editor
  working per layout.
- **License:** both kits say "From SMO Android Port, licensed under GPL-3.0-or-later" (see decision 2).

## 10. On-device install: feasibility on a low-end phone

| Step | Estimate | Risk |
| --- | --- | --- |
| Pick file | User copies `Machine Party.pck` (635 MB). The .exe alone is useless here because the PCK isn't embedded; the picker says so | Low |
| Verify | SHA-256 of 635 MB: ~3-6 s mid, ~10-15 s low | Low |
| Extract/repack | Stream copy of ~390 MB of non-texture files; no full extraction needed | Low |
| Decompile/patch | **Not needed** (no script patches) | None |
| Transcode 553 textures (244 MB) | Buckshot: 874 textures natively on a thread pool, a few minutes on high-end. Expect ~1-2 min mid, 3-6 min low | Medium on low-end (time, heat) |
| Inject + project.binary rewrite | Seconds | Low |
| Storage | ~1.3 GB free during install (read the picked file in place, write a new ~650 MB PCK), ~0.7 GB after | **Medium**: tell the user before starting |
| RAM | Per-texture work, at most 2048² images: tens of MB per worker | Low |

The pipeline is resumable per stage (status JSON, as Buckshot's convert_status), and textures are written in order so
a killed run can restart that stage.

## 11. Decisions for the owner (see the chat summary)

1. Engine version: 4.5.2 (exact) or 4.6.3 (Buckshot's) or 4.7.2 (newest, 2026-08). To be settled by measurement at
   the start of Phase 2: the same recovered game on each engine, same scenes, GPU load as clock × busy. Note: in 4.6
   Jolt is only written into *new* projects' settings; the engine's default server is still GodotPhysics3D, so the
   game (which sets no physics engine) keeps its physics on 4.6. We still pin the setting in the overrides.
2. License: GPL-3.0-or-later (required by the kits and Buckshot code), not MIT.
3. Launcher technology: native Java (what the kit is) instead of a Godot shell.
4. gdsdecomp on the device: not needed; leave it out.
5. Touch player: virtual joypad device (recommended) vs keyboard/mouse emulation.
6. Fewer than 2 players: the game needs 2+. A shared-phone 2-player touch layout makes "phone alone" playable without changing game rules.
