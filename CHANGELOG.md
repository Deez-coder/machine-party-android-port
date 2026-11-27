# Changelog

Every change this project makes to how Machine Party behaves, and why it exists. The game's own scripts are not
edited unless an entry says so. Changes are made from our own code (autoloads), project-setting overrides applied
by the on-device installer, engine patches, and resource conversions. Gameplay logic (rules, scoring, damage,
timers, RNG, physics) is never changed.

Format: each entry says **what**, **where** (our file or setting), and **why**.

## Unreleased

### Platform (desktop proof of concept; applies to Android too)
- **Steam replaced by a stub** (`src/platform/steam_stub.gd`, autoload `Steam`; `patches/autoloads.json`): our builds
  do not load the GodotSteam GDExtension (no Steam on Android; desktop tests must not sign in to a Steam account).
  The stub reports "no Steam client", so the game itself keeps its Host/Join buttons from going online and shows its
  own message. *Why:* the game's scripts reference a global `Steam` object and must compile unchanged.
- **Achievements and the two statistics stay on the device** (`src/platform/platform.gd`, autoload `PortPlatform`,
  `user://port/achievements.cfg`), reached through the Steam stub. *Why:* the game's achievement backend talks to
  Steam.
- **`SteamMultiplayerPeer` stand-in class** (`src/platform/steam_multiplayer_peer.gd`, registered in the game's global
  class list by the installer): an always-disconnected peer. *Why:* the game's Steam network backend declares a
  variable of that type and NetworkManager preloads it; without the class NetworkManager would not compile. It never
  connects to anything.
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

### Settings overrides (`patches/versions.json` `overrides.common`)
- `application/config/use_custom_user_dir` + `custom_user_dir_name = MachinePartyAndroidPort`: our data never mixes
  with the PC game's saves.
- `physics/3d/physics_engine = GodotPhysics3D`: pins the physics engine the game was made with, whichever engine
  version runs it. Same value the game already uses by default.
- `input_devices/pointing/emulate_mouse_from_touch = false`: touch goes through our own input layer (Phase 4).
- `application/run/flush_stdout_on_print = true`: a frozen or killed game still leaves a complete log (lesson from
  the Buckshot port).

### Developer tools (not part of the app)
- `tools/gdpck.py` (PCK format 3), `tools/build_patched_pck.py`, `tools/pc_bench.py`, `src_dev/test_driver.gd`
  (benchmark mode), `tools/audit_repo.py`.
