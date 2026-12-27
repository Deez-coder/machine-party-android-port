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

### 2b. What costs the GPU: feature experiments on the phone (2026-11-27, partial)

**Setup:** as 2a, Godot 4.6.3 only. Knife at the Office, 4 players, split screen. One feature changed per run by the
test driver (`--exp=`, dev only, applied to every node as it enters the tree), 10 s warm-up, 20 s measured, a
baseline run every three experiments to track drift (57.2 → 59.3 → 60.9 ms). Battery 34.5 °C at every start.
The sweep was stopped early (session ended): Manufacture Gun and the soft-shadow experiment were not measured yet.

| Experiment | Frame ms | GPU ms | GPU clock × busy | vs neighbouring baseline |
| --- | --- | --- | --- | --- |
| baseline | 57.2 / 59.3 / 60.9 | 56.6 / 58.8 / 60.3 | ~970 MHz × 99% | — |
| all shadows off (`noshadows`) | **16.7** | 13.1 | 503 MHz × 80% | **−71%**, hits the 60 fps cap, GPU half-clocked |
| shadows cut off 12 m from each camera (`shadowfade:12`) | **16.7** | 15.3 | 875 MHz × 92% | **−71%**, hits the 60 fps cap |
| omni shadows dual-paraboloid instead of cube (`paraboloid`) | 25.5 | 25.1 | 962 MHz × 98% | **−56%** |
| 3D render scale ½ (`scale:0.5`) | 53.4 | 52.7 | 985 MHz × 99% | −10% |
| full-screen post shaders hidden (`nopost`) | 57.8 | 57.2 | 992 MHz × 99% | ~0 |
| glow / fog / adjustments off (`noenv`) | 59.5 | 58.9 | 984 MHz × 99% | ~0 |
| GPU particles off (`noparticles`) | 59.0 | 58.4 | 972 MHz × 99% | ~0 |
| shadow atlas 2048 (`atlas:2048`) | 62.0 | 61.5 | 896 MHz × 99% | ~0 |

**Findings**
- **Shadows are ~75% of the GPU time** in 4-player split screen (as in the Buckshot port). Pixels are not the
  problem (half resolution only saves 10%), nor are post-processing, environment effects or particles.
- Every shadowed omni light uses **cube shadows** (6 passes) with ranges up to 20 m, and each of the 4 split-screen
  viewports keeps its own shadow atlas, so moving players make every light redraw its 6 faces in every view.
- Two cheap fixes each reach the 60 fps cap on this phone in the worst scene:
  1. **Shadow distance**: lights keep shining everywhere, but only lights within ~12 m of a camera draw shadows
     (the cameras are top-down and close; far shadows are small or off screen). Visual check still to do.
  2. **Dual-paraboloid** omni shadows (2 passes instead of 6): −56%, slight shape distortion.

**Visual check (PC, Mobile renderer, 4 scenes × base / 12 m / 16 m / paraboloid, `tools/compare_shots.gd`):**
- Dual-paraboloid looks practically identical to cube in every scene checked.
- A 12 m shadow distance visibly flattens shared-screen scenes with a distant camera (Manufacture Gun: the back of
  the room loses its shadows), and in **Knife at the Office** (fog of war) light leaks through walls around each
  player, revealing what the walls should hide. So: distance cut-off only in the Low preset, 16 m, never in Knife.
- Result: `PortRender` presets (CHANGELOG). Medium (dual-paraboloid) is the Android default.

**Plan (next session, as written before the visual check)**
1. Finish the sweep: Manufacture Gun (shared screen), soft shadows, and combinations (fade + paraboloid; fade
   distances 8 / 12 / 16 m).
2. Screenshot comparisons (`tools/compare_shots.gd`) of each candidate against the PC look.
3. `src/render/render_settings.gd` (autoload, visual-only, from Buckshot's): shadow distance and omni shadow mode per
   quality preset; split-screen viewports get the cheaper settings; skip shadows of lights at zero brightness.
4. Then the per-minigame phone baseline for all 16 minigames, 1 and 4 players, and mid/low-end phone estimates.

### 2d. Presets on the phone (2026-11-27)

**Setup:** S24 Ultra, Godot 4.6.3, test APK with PortRender, preset set per run through `config/graphics.ini`
(`tools/phone_bench.py --variant`, written as the app user: a file the adb shell user creates there is unreadable for
the app). 10 s warm-up, 30 s measured, order A B C C B A. The test driver caps every run at 60 fps (so the Low
preset's 30 fps cap is not in these numbers; GPU time per frame is the comparison).

| Scene (4 players) | High (as made) | Medium (Android default) | Low |
| --- | --- | --- | --- |
| Knife at the Office (split) | 63.1 ms | **27.6 ms** (−56%) | 23.6 ms (no shadow distance here: fog of war) |
| Chisel Gauntlet (split) | 68.8 ms (1 run) | **40.0 ms** (1 run, −42%) | 32.3 ms |

Stopped after these (user: don't measure level by level; find what the shadows cost and fix that).

### 2e. Views nobody sees (2026-11-30)

**Tool:** the test driver now prints, per viewport, the draw calls of the visible pass and of the shadow passes
(`RenderingServer.viewport_get_render_info`). Godot 4.6 gives every viewport its own shadow atlas
(`renderer_viewport.cpp`), so each 3D view redraws every shadow it needs.

**Finding (PC, Medium preset, 4 players):**
- Knife at the Office has 10 viewports: the window, 4 player views (480×270 each on PC), 4 fog-of-war cameras
  (2048², each sees only its player's layer and one light: 0 shadow draws, cheap) and the **intermission screen**
  (1920×1080, `UPDATE_ALWAYS`). The window itself rendered 3D under the 4 player pictures that cover it
  (1,132 shadow draws) and the hidden intermission screen rendered the minigame world (1,390 shadow draws, 3 visible
  draws). Together a third of the frame's shadow work, for nothing on screen.
- Chisel Gauntlet: same two, plus a jumbotron view and the dead-players lobby view; those two are shown on in-world
  screens and stay.

**Fix:** PortRender 6 (CHANGELOG): skip the window's 3D while split-screen pictures cover it; stop the intermission
view while the intermission scene is hidden.

| PC, 2 runs each, A/B interleaved | GPU ms as made | GPU ms with the fix | draw calls |
| --- | --- | --- | --- |
| Knife at the Office 4P | 6.0 | **3.8** (−37%) | 9,750 → 7,020 |
| Chisel Gauntlet 4P | 6.4 | **5.0** (−22%) | 9,740 → 7,200 |

Screenshots during play: Chisel Gauntlet (deterministic) differs by 0.3-0.5 of 255 on average (TV noise and grain);
Knife at the Office looks the same (frames differ only by random spawn positions). The intermission intro screen
still shows (the view runs whenever the intermission is visible). 2 players: window 3D skipped; 3 players: kept (a
quarter of the window is uncovered). Phone measurement: next.

### 2f. All minigames, and our engine's shadow patches (PC, 2026-11-30)

**Views across all 15 minigames** (4 players, report only): the hidden window 3D is skipped in every split-screen
minigame (Chisel Gauntlet, Duck Hunt, Knife at the Office, Burn Recycle); the intermission view is idle in all of
them; shared-screen minigames have no other costly views. One more found and fixed: Chisel Gauntlet's
**dead-players lobby** view (update always, 1,340 shadow draws, more than a player view) whose screen hangs in a room
20 m under the arena; it now renders only while that screen is inside a drawn camera's view. Chisel 4P draw calls
9,946 → 5,923. (DvdRoomba and JunkPlatform did not start from the test driver; to check.)

**Our engine** (engine/patches, Windows build of 4.6.3 + the Buckshot port's shadow patches). PC with 8 GB RAM from
here on. 4 players, Medium preset, all fixes above, 2 runs each (GPU ms per frame / frame ms):

| | Knife at the Office | Chisel Gauntlet |
| --- | --- | --- |
| stock 4.6.3 | 4.04 / 10.2 | 4.02 / 8.4 |
| ours, shadow refresh 1 (as made; back-facing shadow skip only) | 3.61 / 8.6 (−11%) | 3.73 / 7.6 (−7%) |
| ours, shadow refresh 2 (Medium) | **3.32 / 7.7 (−18%)** | **3.02 / 6.0 (−25%)** |
| ours, shadow refresh 3 (Low) | 3.29 / 7.8 (−19%) | 2.87 / 5.5 (−29%) |

Screenshots: lighting and shadows look the same; the remaining picture differences are gameplay state (input timing
is not deterministic between runs). A moving shadow trails by one frame at refresh 2. Refresh 3 adds little over 2,
so Medium uses 2. The phone (Mobile renderer, more shadow-bound) should gain more; to be measured with an Android
build of our engine.

### 2g. Phone: everything together, stock vs our engine (2026-11-30)

**Setup:** S24 Ultra, Medium preset, all PortRender fixes (2e/2f) in both builds. Stock = official 4.6.3 template;
ours = engine/patches build (shadow refresh 2, back-facing shadow skip). Same game data, order A B B A per scene,
15 s warm-up (past Chisel's intro), 30 s measured, 60 fps cap (the test driver's). Battery 28.6 → 31.4 °C over the
session (each cool-down wait hit its 4-minute limit; A B B A balances that).

| Scene (4 players, split) | As made (2d) | Medium before today (2d) | Stock + fixes | **Ours + fixes** |
| --- | --- | --- | --- | --- |
| Knife at the Office: frame ms | 63.1 | 27.6 | 16.7 (60 fps cap) | **16.7** (60 fps cap) |
| GPU ms / clock × busy | 62.5 / - | 26.9 / - | 21.2 / 917 | **19.8 / 821** (−10%) |
| Chisel Gauntlet: frame ms | 68.8 | 40.0 | 20.95 (~48 fps) | **16.8** (60 fps) |
| GPU ms / clock × busy | 72.8 / - | 41.9 / - | 30.3 / 986 | **25.3 / 964** |

**Result:** both heavy 4-player split-screen scenes now run at 60 fps on the S24 Ultra on Medium with our engine
(15-16 fps as made). Knife already reaches the cap with the stock engine; ours does it with 10% less GPU load
(heat headroom). In Chisel the stock engine stays at ~48 fps; ours reaches 60. Phone screenshots not compared (PC
checks in 2e/2f).

### 2h. Low preset levers on the phone (2026-12-01)

**Method:** after a first attempt was spoiled by heat (31 → 38 °C, later runs throttled), each lever ran right next
to a baseline (A B B A per scene), and every run started within 1 °C of the session's start temperature (cool-downs
up to 5 min). Medium without dynamic resolution as the base; S24 Ultra, our engine, 4 players.

| Lever | Knife at the Office (60 fps cap): GPU load base → lever | Forklift Certified: frame ms base → lever |
| --- | --- | --- |
| LOD threshold 4 + LOD-bias cap 1 | 879 → 827 (−6%) | 20.9 → 21.2 (load 984 → 948, −4%) |
| hard shadows (`shadow_softness = 0`) | 866 → 778 (−10%) | **20.9 → 17.2 (−18%)** |
| shadows every 3rd frame | not run (user short on time; Medium's every-2nd-frame result applies) | |

Look (PC screenshots): LOD settings identical; hard shadows very close at 960×540 (edges crisper).

**Low preset now:** 2-pass omni shadows, hard shadows, shadows every 3rd frame, LOD threshold 4 + bias cap 1, shadow
distance 16 m (never Knife), 30 fps cap, and full resolution with dynamic resolution down to 0.5 (instead of a fixed
0.85). Medium unchanged. Not yet measured on the phone as a whole.

### 2i. Phase 5 close-out on the phone (2026-12-01)

**Low preset, heavy minigames** (4P, our engine, one run each, every run within 1 °C of 30 °C; the test driver caps at
60 fps, so Low's own 30 fps cap and its dynamic resolution, which aims at 30, are not active here):

| Minigame | Medium (2c) | **Low** | ≤ ~600-670 = holds 30 fps on a phone with ~1/3 of this GPU |
| --- | --- | --- | --- |
| Forklift Certified | ~985 (48 fps) | **557** (60 fps) | yes |
| Burn Recycle | 701 | **540** | yes |
| Duck Hunt | 609 | **374** | yes |
| Chisel Gauntlet | 700-960 | **692** | borderline (dynamic resolution helps here) |
| Knife at the Office | 870 | **754** → **525** with engine 0013/0014 (2j) | was no (~26 fps estimated); now yes |

**Shader-compile stutter:** none during play. Chisel 4P with Godot's shader and pipeline caches cleared: 3 frames over
50 ms, all in the first 0.2 s of the minigame (the scene switch), worst 145 ms; with warm caches the same 3 (worst
100 ms). Nothing to fix.

**Endurance (Knife 4P, Medium, 6 × 60 s back to back, phone charging over USB):**

| Minute | 1 | 2 | 3 | 4 | 5 | 6 |
| --- | --- | --- | --- | --- | --- | --- |
| battery °C | 32.4 | 34.3 | 35.9 | 36.9 | 38.0 | 38.8 |
| GPU MHz | 891 | 834 | 788 | 791 | 660 | 667 |
| frame ms (p95) | 16.7 (16.7) | 16.8 (16.7) | 16.8 (16.7) | 16.9 (18.1) | 20.0 (35.0) | 18.6 (20.4) |

60 fps for four minutes, then the GPU throttles at ~38 °C and the shadow-bound scene drops to ~50-54 fps; lowering
resolution barely helps there. Change: adaptive quality first redraws moving shadows less often (up to every 4th
frame), then lowers resolution (PortRender 8). Re-run with that change, same start temperature:

| Minute | 1 | 2 | 3 | 4 | 5 | 6 |
| --- | --- | --- | --- | --- | --- | --- |
| battery °C | 32.5 | 34.2 | 35.9 | 37.3 | 38.1 | 38.9 |
| frame ms (p95) | 16.7 (16.7) | 16.7 (16.7) | 16.9 (17.6) | 17.6 (20.8) | **18.0 (19.1)** | **17.5 (20.4)** |
| adaptive state at the end | full | full | refresh 4, scale 0.96 | refresh 4, 0.80 | refresh 4, 0.75 | refresh 4, 0.82 |

Hot, the scene now holds ~55-57 fps instead of ~50-54 and the 35 ms frames are gone; the throttled GPU (~660 MHz) is the
limit. (Each test minute restarts the game, so adaptive quality starts from full every minute; in one session it
keeps its state.)

### 2j. Split-screen shadows drawn once: engine patches 0013 and 0014 (PC, 2026-12-02)

Found from the per-view draw report (test driver `--vp-lights`, `--vp-layers`): in 4-player split screen every
player view drew every shadow again into its own shadow atlas (Knife at the Office: ~2,900 shadow draws per view,
x4 per frame). Godot's omni and spot shadows don't depend on the camera, so views of the same world can share them.

- **0014, shared shadow atlas** (`port_share_atlas`, on in every preset): views whose cameras see the same layers of
  shadow-casting geometry use one atlas, so the first view draws a changed shadow and the others reuse it. Exact by
  construction: shadows are drawn with the camera's layers, so views with private casters keep their own atlas
  (Chisel Gauntlet: each player's own body and first-person hands; Burn Recycle: each player's own walls). Knife at
  the Office and Duck Hunt share.
- **0013, stock Godot issue found on the way**: a light that wants a bigger atlas slot than is free stays in its slot,
  but Godot didn't record the version drawn there, so it was redrawn every frame although nothing changed; this also
  bypassed our shadow-refresh budget. Knife: ~13 lights stuck like that.

PC, 4 players, frame ms (draw calls), one run each; old = previous engine (0001-0012), fix = 0013, share = 0013+0014:

| Minigame | High old | High share | Medium old | Medium fix | Medium share |
| --- | --- | --- | --- | --- | --- |
| Knife at the Office | 16.8 (11,798) | **7.0 (3,101)** | 9.5 (6,236) | 7.6 (3,519) | **5.3 (1,306)** |
| Duck Hunt | 5.9 (2,278) | **4.6 (1,314)** | 4.6 (794) | 3.9 (727) | **3.9 (490)** |
| Forklift Certified (1 view) | 3.5 | 3.5 | 3.3 (656) | 3.4 (431) | 3.1 (439) |
| Chisel Gauntlet | 12.4 | 11.9 | 6.8 (2,700) | 6.9 (2,970) | 6.9 (2,960) |
| Burn Recycle | 6.8 | 6.4 | 4.3 | - | 4.2 |

Chisel and Burn: equal within noise over 3 runs each (Chisel draws +8% with 0013, frame time unchanged). A first
version also gave lone views (Chisel's jumbotron) the shared rules and cost Chisel ~0.5 ms; now an atlas is shared
only while two or more views use it.

**Look:** paused-frame comparison with sharing on and off (`--sharecheck`): Knife 4P and 2P pixel-identical (one run 3
of 518,400 pixels); Duck Hunt differs only along shadow edges (a shared shadow gets the slot size of the view that
needs it largest, so a few shadows are slightly sharper than with per-view atlases).

**All minigames, PC, Medium 4P, old → new (frame ms):** nothing slower beyond noise; Knife 7.8 → 4.8, Exploding
Collar Race 6.7 → 5.5, Burn Recycle 5.4 → 4.7, Duck Hunt 4.6 → 4.2, Smoke Break 3.2 → 2.6, Manufacture Gun 3.4 → 3.2.
Chisel and Shape Cutter: draw calls +18-20% from 0013, frame time unchanged (not explained yet).

**Phone (S24 Ultra, 4P, A B B A, battery 25.5-29 °C, all runs at the 60 fps cap, no cooler), GPU load MHz x busy:**

| | old #1 | new #2 | new #3 | old #4 |
| --- | --- | --- | --- | --- |
| Knife, Medium | 900 | 613 | 663 | 920 |
| Knife, **Low** | 738 | **524** | **527** | 754 |
| Duck Hunt, Medium | 577 | 682 | 644 | 581 |
| Duck Hunt, Low | 317 | 395 | 310 | 393 |

Knife at the Office −30% on both presets (render CPU 5.5 → 3.5 ms); on Low it is now under the weak-phone target
(~600), so every heavy minigame on Low is in that range (2i). Duck Hunt: neutral on the phone (busy 74-80% in every
run; the load swings with the clock the governor picks, both directions).

### 2k. The Mobile renderer's 8 lights per mesh (2026-12-05, release 1.1.0)

The Mobile renderer lights each mesh with at most 8 omni and 8 spot lights (engine `MAX_RDL_CULL = 8`), chosen
when the mesh's lighting is re-paired, by distance from the mesh's centre over range × energy
(`renderer_scene_cull.cpp`). Forward+ (PC) has no such limit, so these showed only on phones:

| Where | What went wrong | Fix (`src/render/`) |
|---|---|---|
| Exploding Collar Race | a scanned mine's ping light (2 m, energy 10) never beat the six floodlights (36 m, energy 19) for the ground's 8 places: only the sonar ring next to it lit up | each ping light gets a red ground glow following its energy (`render_settings.gd`, part 6) |
| Knife at the Office | floor, walls and baseboards (66 × 66 m) each reached by all 22 ceiling lights: rooms away from the middle dark, props in them lit | level-sized meshes (> 24 m) cut into 12 m pieces at load, triangles clipped (`mesh_chunks.gd`; ~115 ms once) |
| Everywhere | lights at zero brightness still take places | hidden while at zero (threshold 0.0005; the office's player AmbientLight sits at 0.01) |

Pieces must follow the original's render layers: the office adds each player's fog-of-war layer to the floor when
the hunt starts, and pieces that kept the load-time layers blinded the fog cameras (whole screen black). Checked on
PC with `--rendering-method mobile` (dev driver `--bot-shots`, `--p1-flashlight`, `--dump-cameras`; A/B switches
`--exp-no-pieces`, `--exp-no-darkhide`, `--exp-pieces-skip=`) and on the user's phone.

**Cutting has a price (2026-12-27):** 1.1.0 cut every static mesh over 24 m. Exploding Collar Race's scenery became
2,900 pieces (one distant sand mesh 2,150) though only 6 lights reach it. Player logs on 1.1.0: Snapdragon 680
7.5 fps, Galaxy Tab A9 (SM-X110) 7.6-9.8; a Galaxy A54 on a build without cutting: 25-29. Now only meshes that more
than 8 omni or 8 spot lights reach are cut (lights in a hidden room or at zero brightness don't count; lights only
switched off do), into at most 64 pieces. PC, Mobile renderer, 4 players, old-new-new-old: 10.1 / 5.8 / 5.5 / 10.2 ms
per frame, draw calls 240 -> 114. Still cut: Knife at the Office (149 pieces), a few small ones in Manufacture Gun
and Train Race. Not yet measured on a phone.

**Bots' split-screen views** (1.1.0, `src/bots/bot_views.gd`): a bot's view is hidden and its SubViewport stops
rendering, so Knife at the Office, Chisel Gauntlet and Duck Hunt with bots draw only the people's views.

## 2c. Phone baseline per minigame

**2026-11-30, our engine, Medium, S24 Ultra.** Fast survey: one install, no cool-down waits (battery 31.6 → 34.8 °C
over the session), 8 s warm-up, 12 s measured, 60 fps cap. GPU load = clock (MHz) × busy, sampled over adb; about
1,000 is the GPU saturated at its top clock. "Round ended early": the test driver's simple input loses quickly
there, so fewer frames were measured (still valid).

| Minigame | 4P frame ms | 4P GPU load | 2P frame ms | 2P GPU load |
| --- | --- | --- | --- | --- |
| ForkliftCertified | 21.1 | 978 | 17.6 | 909 |
| KnifeAtTheOffice | 16.7 | 870 | 16.7 | 569 |
| BurnRecycle | 16.7 | 701 | 16.7 | 392 |
| ChiselGauntlet | 16.9 | 687 | 16.9 | 516 |
| DuckHunt | 16.7 | 609 | 16.7 | 515 |
| ExplodingCollarRace | 16.7 | 431 | 16.7 | 408 |
| ManufactureGun | 16.7 | 377 | 16.7 | 324 |
| GreenPea | 16.7 | 241 | 16.7 | 195 |
| EscalatorPit | 16.7 | 223 | 16.7 | 217 |
| SmokeBreak | 16.7 | 221 | 16.7 | 191 |
| DiscoDodge | 16.7 | 192 | 16.7 | 187 |
| SpineBreaker | 16.7 | 175 | 16.7 | 158 |
| DvdRoomba | 16.7 (round ended early) | 130 | 16.7 (round ended early) | 120 |
| JunkPlatform | 16.7 (round ended early) | 127 | 16.7 (round ended early) | 119 |
| TrainRace | 16.7 (round ended early) | 125 | 16.7 (round ended early) | 122 |

**Reading it:** 14 of 15 minigames hold 60 fps at 4 players, all but one at 2 players. Forklift Certified is the
exception (~47 fps at 4P, ~57 at 2P): 16 shadowed lights (8 moving forklift headlights, 4 whole-level omni lights
of 48 m range, 4 spots); its moving spot lights weren't covered by the shadow budget (engine patch 0012 adds them).
For weaker phones (roughly 1/4 to 1/3 of this GPU), anything above ~250-300 here will miss 30 fps on Medium:
Forklift, Knife, Burn Recycle, Chisel, Duck Hunt, and probably Exploding Collar Race and Manufacture Gun. That is
the target list for the Low preset.

**Forklift Certified, what costs (phone, 4P, our engine, 2026-11-30):**
- Shadow budget for spot lights (engine patch 0012): no change on the phone (A B B A: 22.8 / 23.1 ms). Kept (harmless,
  helps other scenes with moving spots), but redrawing moving shadows is not Forklift's problem.
- One feature off per run: shadows off 22.9 → 18.1 ms; **3D scale ½ → 16.7 ms (60 fps cap)**. Unlike the split-
  screen scenes, Forklift is mostly per-pixel bound: many lights reach every pixel (4 whole-level omni lights,
  8 headlights), each with soft-shadow filtering. Hard shadows / post / environment runs were invalid: the phone
  had reached 36.6 °C and the GPU throttled to 470-700 MHz. To redo after cooling.

**Dynamic resolution on the phone (PortRender 8, Medium: down to 0.75, FSR 1):**
- Forklift Certified 4P: ~47 → **60 fps** (scale settles at 0.75-0.86); 2P: 60 fps.
- First version compared Godot's GPU timings with the frame budget; those timings overlap between frames (21 ms
  reported at a real 16.7 ms), so every busy scene would have dropped to the minimum. Now driven by real frame
  times (lower after 1 s of frames >6% slow while the GPU is the bottleneck; raise 5% after 1.5 s on target; a failed
  scale is a ceiling for 20 s).
- Knife at the Office 4P on a hot phone (35 °C, GPU throttled to ~810 MHz) also dropped to 0.75, correctly (it was
  missing 60), but resolution barely helps there (17.3 ms at 0.75: shadow-geometry bound). Refinement to do: give the
  resolution back when lowering it didn't speed frames up.
- Tests stopped after ~2 h of benchmarks: the phone's heat now skews results.

## 3. Install time

Not started (Phase 6).
