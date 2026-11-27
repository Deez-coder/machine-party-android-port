# Progress

Running log of where the port stands. Newest status first; the dated log at the bottom keeps the history.
Every behaviour change to the game is also listed, with its reason, in [CHANGELOG.md](../CHANGELOG.md).

## Status (2026-11-27)

| Phase | State | Notes |
|---|---|---|
| 0. Engine identification | Done | Godot 4.5.2.stable.official, Forward+. See [AUDIT.md](AUDIT.md). |
| 1. Audit | Done | [AUDIT.md](AUDIT.md). No game-script patches expected. |
| 2. Desktop proof of concept | In progress | Game boots and plays local mode on stock 4.5.2 / 4.6.3 / 4.7.2 with our Steam stub and no GDExtensions. Engine comparison done on PC ([PERFORMANCE.md](PERFORMANCE.md)): 4.6.3 ≈ 4.7.2, 11-17% faster than 4.5.2. Open: intermittent intro stall, crash on quit, real controllers, Android build. |
| 2b. Manual Android test build | Not started | |
| 3. Platform stubbing | Not started | |
| 4. Input | Not started | |
| 5. Rendering and performance | Not started | |
| 6. Launcher | Not started | |
| 7. Verification | Not started | |

## Decisions

| Decision | Choice | Who | Why |
|---|---|---|---|
| License | GPL-3.0-or-later | User (2026-11-27) | Both UI kits are GPL-3.0-or-later (from SMO Android Port), and code reused from the Buckshot port is GPL-3.0. MIT is not possible with them included. |
| Launcher technology | Native Android Java on the user's launcher UI kit | User (2026-11-27) | The kit is native Java (`KitActivity`), as in the Buckshot port. The game runs in a Godot activity in its own process. |
| gdsdecomp on the phone | Not included | User (2026-11-27) | Scripts load unchanged (bytecode 101), and no script patches are planned. GDRE Tools stays a PC-only analysis tool. |
| Touch player | Presented to the game as a virtual controller (joypad device) | User (2026-11-27) | The game's joypad paths are complete in every minigame; no mouse emulation to get wrong. |
| Fewer than 2 people | Shared-phone 2-player touch layout (left and right halves) | User (2026-11-27) | Local co-op needs 2+ players and has no bots; adding bots would change gameplay. |
| Engine version | **Recommended 4.6.3, awaiting the user** (PC data in; phone check in Phase 2b) | User + Claude | PC: 4.6.3 and 4.7.2 are 11-17% faster per frame than 4.5.2 and within 1-2% of each other; 4.6.3 has the 19 Buckshot patches ready. |
| Online play on desktop test builds | Steam never loaded | Claude | GodotSteam is not loaded in our builds, so test runs never sign in to the developer's Steam account or touch the PC game's saves (custom user dir). |

## Key findings

See [AUDIT.md](AUDIT.md) for the full audit. In short:
- Separate, unencrypted 635 MB `Machine Party.pck` (format 3). The user must copy the .pck, not the .exe.
- No ownership check. Local co-op runs on `OfflineMultiplayerPeer` and never touches Steam.
- `steam_backend.gd` names `SteamMultiplayerPeer`; without that class, `NetworkManager` fails to compile. Needs a stub class in our engine build.
- 172 shadowed lights; Knife at the Office and Chisel Gauntlet are split-screen with ~25 each: the performance worst case.
- 550 S3TC + 3 BPTC textures to transcode on the phone.
- Godot 4.6 keeps GodotPhysics3D as the default physics server (Jolt only goes into new projects' settings), so the game's physics do not change on 4.6.

## Log

### 2026-11-27
- Read the hand-off document, both UI kits, and the Buckshot port repository.
- Phase 0: identified Godot 4.5.2 from the PCK header and the .exe's version string.
- Downloaded GDRE Tools 2.7.4 (user approved) into `.cache/gdre`; recovered the project into `.work/recovered` (both gitignored). 371/371 scripts decompiled.
- Phase 1 audit written ([AUDIT.md](AUDIT.md)). User accepted decisions 2-6; engine version to be measured first.
- Started this log, [CHANGELOG.md](../CHANGELOG.md), and a local git repository.
- Phase 2 started. Downloaded (user approved, checksums/CRC verified) stock Godot 4.5.2 and 4.7.2 editors and the
  4.6.3 / 4.7.2 Windows release templates into `.cache/`.
- `tools/gdpck.py` now reads and writes PCK format 3 (round trip: all 4,243 entries identical). `tools/build_patched_pck.py`
  builds a dev PCK in ~2 s.
- Steam stub, local achievements and a `SteamMultiplayerPeer` script class (registered in the global class list,
  so no C++ module is needed after all) let the game run with **no GDExtensions**: boots, reaches the main menu,
  plays local mode.
- Found: without the audio_gate extension the whole audio bus layout failed to load (Master bus only). Fixed with a
  same-length type swap to a flat EQ (see CHANGELOG).
- Test driver benchmark mode (`src_dev/test_driver.gd`, `tools/pc_bench.py`): starts a chosen minigame with 2-4
  virtual controllers through the game's own local flow and measures it.
- Engine comparison on PC: results in [PERFORMANCE.md](PERFORMANCE.md). Recommendation 4.6.3.
- Open: intermittent stall in the session intro (3/24 runs), crash on quit on all engines, Disco Dodge too short
  for a 30 s window (dropped from the comparison).
