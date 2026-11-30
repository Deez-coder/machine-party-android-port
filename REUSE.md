# What this project reuses, and from where

Everything in this repository is original code or the owner's own UI kits. None of it is game content. This file
lists what was taken or adapted from earlier work, so every piece's origin is clear. Kept up to date as work lands.

## From Buckdroid Roulette (the owner's Buckshot Roulette Android port, GPL-3.0)

| Here | There | How |
| --- | --- | --- |
| `tools/ecfg.py` | `tools/ecfg.py` | Unchanged (header updated) |
| `tools/gdpck.py` | `tools/gdpck.py` | Adapted: adds PCK format 3 (Godot 4.4+) reading and writing; format 2 reading kept |
| `tools/build_patched_pck.py` | `tools/build_patched_pck.py` | Adapted: format 3, our res://port/ prefix, script-class registration, GDExtension removal, same-length type swaps in binary resources; the Buckshot-specific script edits and ETC2 steps are not carried over |
| `tools/audit_repo.py` | `tools/audit_repo.py` | Adapted: adds GDScript bytecode and more data types, source provenance check, patch size limits, APK mode |
| `src/platform/steam_stub.gd` | `src/platform/steam_stub.gd` | Adapted: Machine Party's own (smaller) set of Steam calls; no network layer behind it |
| `src/platform/platform.gd` | `src/platform/platform.gd` | Adapted: achievements and statistics only (no leaderboard) |
| `src_dev/test_driver.gd` | `src_dev/test_driver.gd` | Idea only; rewritten for Machine Party's local mode and benchmarking |
| `src/compat/newer_engine.gd` | `src/compat/newer_engine.gd` | Fix 1 only (skeleton default), retargeted to 4.5 → 4.6; the 4.1-specific fixes are not carried over |
| `tools/transcode_etc2.gd` | `tools/transcode_etc2.gd` | Adapted: adds BPTC/HDR handling (kept as half-float) and keeps file names in place |
| `tools/make_test_apk.py` | `tools/make_test_apk.py` | Adapted: zipalign + apksigner with a local test key, `--embed` mode for official templates |
| `tools/phone_bench.py`, `tools/pc_bench.py`, `tools/compare_shots.gd` | — | New |
| `patches/versions.json`, `patches/autoloads.json` | same files | Same structure; new content for this game |
| `engine/patches/0001-0010` | `engine/godot46` commits (patches46 0001-0006, 0013-0015, 0017) | Cherry-picked unchanged onto 4.6.3-stable; 0011 renames their settings to `port_*` (see engine/README.md) |
| `engine/build_windows.bat` | `engine/build_windows.bat` | Adapted: 4.6.3, release template, Vulkan only, PATH and SCons fixes for VS 2026 |
| `src/render/render_settings.gd` | `src/render/render_settings.gd` | Structure and the zero-energy shadow idea; presets, shadow distance, hidden-view skipping are new |

## From the hand-off document (HANDOFF-GODOT-PORTING.md, kept local)

Guidance only, no code: measuring GPU load as clock × busy, release-build testing, the `.mobile` quality overrides,
60 Hz and touch-boost lessons, the test-driver workflow, never re-deferring in a loop.

## From the owner's UI kits (GPL-3.0-or-later, from SMO Android Port)

Not used yet. Copies will live in `ui-kits/` and be listed here with what was added on top.

## Third-party

| Component | License | Use |
| --- | --- | --- |
| Godot Engine | MIT | The engine we build and run on |
| GDRE Tools (gdsdecomp) | MIT | PC-only analysis tool; not in the repository or the APK |
