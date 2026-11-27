# Performance and install-time report

Measurements only; settings and optimisations are described in [CHANGELOG.md](../CHANGELOG.md). Phone numbers are
GPU load as clock × busy where available (hand-off lesson: milliseconds hide savings when the GPU clocks down).

## 1. Engine comparison on PC (2026-11-27)

**Question:** does moving the game from its own Godot 4.5.2 to a newer engine (as the Buckshot port did, 4.1 → 4.6)
pay off?

**Setup:** official release templates (4.5.2 = the game's own .exe; 4.6.3 and 4.7.2 from the official template
archives), the same dev PCK (game data + our Steam stub + the test driver), Forward+ (the game's renderer), Vulkan,
1600×900 window, vsync off and uncapped. i5-12400F, RTX 4060. Each scene: local mode, 4 virtual players running a
fixed input pattern, 10 s warm-up after the minigame starts, then 30 s measured. Engines alternated run by run.
Tool: `python tools/pc_bench.py`.

| Scene | Engine | Frame ms (avg / p95) | GPU ms (all viewports) | Render CPU ms | Draw calls |
| --- | --- | --- | --- | --- | --- |
| Chisel Gauntlet, 4P split screen | 4.5.2 | 22.4 / 30.3 | 8.59 | 12.9 | 17,816 |
| | 4.6.3 | **18.8** / 25.0 | 7.26 | 11.5 | 17,222 |
| | 4.7.2 | 19.0 / 25.5 | 7.12 | 11.7 | 17,225 |
| Knife at the Office, 4P split screen | 4.5.2 | 24.6 / 34.2 | 7.91 | 13.2 | 16,621 |
| | 4.6.3 | **20.4** / 30.7 | 6.98 | 11.4 | 16,415 |
| | 4.7.2 | 20.6 / 29.9 | 7.02 | 11.7 | 16,557 |
| Manufacture Gun, 4P shared screen | 4.5.2 | 6.33 / 7.06 | 3.25 | 2.77 | 3,432 |
| | 4.6.3 | **5.62** / 6.36 | 3.59 | 2.51 | 3,366 |
| | 4.7.2 | 5.69 / 6.23 | 3.46 | 2.56 | 3,375 |

Runs: 2 per engine for Chisel and Manufacture, 1 for Knife (the other Knife runs stalled before the minigame, see
open problems). Run-to-run spread was under 1%.

**Findings**
- **4.6.3 and 4.7.2 are 11-17% faster per frame** than 4.5.2 in every scene. 4.6.3 and 4.7.2 are within 1-2% of
  each other.
- The 4-player split-screen scenes are **CPU-bound** on this PC: ~12 ms of render CPU per frame against ~7-9 ms of
  GPU, with **~17,000 draw calls** (four viewports, each drawing ~25 shadow-casting lights). Newer engines cut render
  CPU by 10-13% and GPU by 12-17% there.
- On the shared-screen scene the GPU time went **up** 7-11% on the newer engines while total frame time still went
  down. One scene, one GPU vendor: to be checked on phones.
- Phones are much weaker in CPU than this PC relative to their GPU, so the CPU savings should matter at least as much
  there. **Not yet measured on a phone.** The desktop Forward+ path is also not the renderer the phone will use.

> **Correction (same day): the table above favours 4.6/4.7 unfairly.** On 4.6+ every character was drawn
> unskinned in its bind pose (T-pose; see CHANGELOG, `PortCompat`), so those engines skipped the skinning work.
> Re-measured with the fix below.

### 1b. Re-measured with the skeleton fix (4.5.2 vs 4.6.3)

Same setup, 2 runs per engine and scene, engines alternated; all 12 runs completed. The PC was noisier during this
session (4.5.2's own numbers are worse than in the first table and p95 times doubled), so compare within this table
only.

| Scene (4 players) | Engine | Frame ms (avg / p95) | GPU ms | Render CPU ms |
| --- | --- | --- | --- | --- |
| Chisel Gauntlet (split) | 4.5.2 | 28.95 / 59.1 | 12.36 | 16.20 |
| | 4.6.3 | 25.48 / 55.9 | 12.94 | 14.88 |
| Knife at the Office (split) | 4.5.2 | 27.69 / 57.6 | 10.63 | 14.48 |
| | 4.6.3 | 26.47 / 57.0 | 11.34 | 14.14 |
| Manufacture Gun (shared) | 4.5.2 | 9.11 / 15.6 | 5.33 | 3.59 |
| | 4.6.3 | 9.21 / 14.2 | 6.65 | 3.42 |

- Frame time on 4.6.3: −12% / −4% / +1%. The lead is much smaller than the first table suggested.
- **GPU time is 5-25% higher on 4.6.3** in every scene; render CPU is 2-8% lower.
- Phones are usually GPU-bound in 3D, so on a phone 4.6.3 could come out **slower**. This has to be settled on the
  phone (Android, Mobile renderer, clock × busy) before more engine work is built on 4.6.3.

**Earlier recommendation (before the correction):** Godot **4.6.3**. Same speed as 4.7.2, and the Buckshot port's 19 engine patches are already
written for it. To be confirmed on the phone with the Phase 2b test build (4.5.2 vs 4.6.3, official Android
templates, same scenes).

**Open problems seen while benchmarking**
- 3 of 24 runs stalled in the session intro (the minigame pick never started), on all three engines. Under
  investigation; it may be the test driver's timing rather than the game.
- Every engine sometimes crashes **when quitting** (access violation / heap corruption), after the results are
  written. To be checked against the unmodified game.
- Split-screen draw-call count (~17,000) is the main mobile risk: Phase 5 work (shadow budget, per-viewport
  shadow and effect reduction).

### 1c. Visual comparison 4.5.2 vs 4.6.3

All 16 playlist minigames, 2 players, screenshots 3 s and 10 s into each minigame on both engines, composed side by
side with `tools/compare_shots.gd` (screenshots stay in `.work/`). After the skeleton fix, every difference is
gameplay randomness (positions, random layouts, camera progress); lighting, materials, shadows and post-processing
match.

## 2. Phone measurements

### 2a. Engine comparison on the phone (2026-11-27): 4.6.3 confirmed

**Setup:** Galaxy S24 Ultra (Snapdragon 8 Gen 3, Adreno 750, Android 16), USB-connected (charging). Official
Godot 4.5.2 and 4.6.3 Android debug templates with the same converted data embedded (local-only test APKs),
Mobile renderer with the PC-value `.mobile` overrides, ETC2 textures, 60 fps cap with vsync. 4 virtual players per
scene, 10 s warm-up, 30 s measured; engines in A B B A order, each run started within 1 °C of the first run's
battery temperature (35.9-36.9 °C). GPU clock and busy sampled over adb every ~0.5 s during the measured window
(apps can't read them). Tool: `python tools/phone_bench.py`.

| Scene (4 players) | Engine | Runs | Frame ms (avg / p95) | GPU ms (Godot) | Render CPU ms | GPU clock × busy |
| --- | --- | --- | --- | --- | --- | --- |
| Manufacture Gun (shared) | 4.5.2 | 2 | 29.5 / 30.3 | 29.3 | 6.1 | 852 MHz × 99% |
| | 4.6.3 | 1 | **26.6** / 28.3 | **26.4** | 5.8 | 874 MHz × 99% |
| Knife at the Office (split) | 4.5.2 | 2 | 71.8 / 79.9 | 71.2 | 16.8 | 860 MHz × 99% |
| | 4.6.3 | 2 | **66.1** / 69.7 | **65.5** | 17.6 | 842 MHz × 99% |
| Chisel Gauntlet (split) | 4.5.2 | 2 | 85.8 / 91.2 | 91.5 | 20.7 | 848 MHz × 99% |
| | 4.6.3 | 2 | **79.1** / 84.4 | **84.2** | 21.4 | 852 MHz × 99% |

(One 4.6.3 Manufacture Gun run was lost to a runner bug, since fixed. A phone call came in during one Knife run;
the game was never paused and the run matches its repeat.)

**Findings**
- The GPU is **saturated** in all three scenes on both engines (top clock, 99% busy), so frame time is GPU time.
  **4.6.3 needs 8-10% less GPU time per frame** than 4.5.2: the opposite of the desktop Forward+ result (1b),
  consistent with the Buckshot port's experience of 4.6's Mobile renderer. **Decision: Godot 4.6.3 confirmed.**
- **The game is far too heavy for phones as it is.** Even on the fastest Android GPU: 4-player shared screen ~34-38
  fps, 4-player split screen **12-15 fps**. Mid-range and low-end phones will be several times slower. Phase 5 has
  to cut GPU work hard (render scale per viewport, shadow budget, shadow-caster reduction, per-viewport effects),
  with PC-faithful look as the High preset only where the phone can carry it.

## 2b. Phone baseline per minigame

Not started (Phase 5).

## 3. Install time

Not started (Phase 6).
