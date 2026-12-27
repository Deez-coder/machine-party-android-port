# Progress

Running log of where the port stands. Newest status first; the dated log at the bottom keeps the history.
Every behaviour change to the game is also listed, with its reason, in [CHANGELOG.md](../CHANGELOG.md).

## Status (2026-11-27)

| Phase | State | Notes |
|---|---|---|
| 0. Engine identification | Done | Godot 4.5.2.stable.official, Forward+. See [AUDIT.md](AUDIT.md). |
| 1. Audit | Done | [AUDIT.md](AUDIT.md). No game-script patches expected. |
| 2. Desktop proof of concept | Done, except real controllers (deferred by the user, 2026-11-27; to be done before Phase 7) | Game boots and plays local mode on stock 4.5.2 / 4.6.3 / 4.7.2 with our Steam stub and no GDExtensions. 4.6 T-pose fixed; all 16 minigames look the same on 4.5.2 and 4.6.3. Engine numbers corrected ([PERFORMANCE.md](PERFORMANCE.md)): 4.6.3's lead is small and its GPU time higher, to be settled on the phone. Open: crash on quit, real controllers, Android build. |
| 2b. Manual Android test build | Done (virtual controllers) | Runs on the Galaxy S24 Ultra (official templates, data embedded in a local-only test APK, Mobile renderer, ETC2 textures). Plays local mode; looks like the PC minus SSAO. Engine A/B done: 4.6.3 confirmed. GPU saturated: 4P shared ~35 fps, 4P split 12-15 fps. Open: real controllers on PC and phone. |
| 3. Platform stubbing | Done | Steam stub (`src/platform/steam_stub.gd`), achievements kept on the device, our own `SteamMultiplayerPeer`; the game never talks to Steam. |
| 4. Input | Done, except real controllers on the phone | Touch controllers (1-2 players, only the buttons each screen/minigame uses, online too since test3), haptics, Back = pause. See [INPUT.md](INPUT.md). |
| 5. Rendering and performance | Done (2026-12-01) | S24 Ultra, Medium: every minigame 60 fps (15-16 fps as made in the worst scenes); Low brings every heavy minigame to weak-phone range (Knife at the Office since the shared split-screen shadows, 2026-12-02). Hidden-view skipping, own engine with shadow budget, adaptive quality (shadow refresh, then resolution), LOD, presets. No shader stutter. Open: real weaker-phone test, preset auto-detect (Phase 6 launcher). See [PERFORMANCE.md](PERFORMANCE.md) 2c-2i. |
| 6. Launcher and multiplayer | Done; tester build 0.1.0-test3 (2026-12-03) | Party Port launcher (on-device setup ~3 s, settings pages, performance overlay toggles, Export logs), online play (LAN, internet over WebRTC with short room codes, chat, voice, 20 s reconnect hold). Played by two testers online. See [LAUNCHER.md](LAUNCHER.md), [MULTIPLAYER_NOTES.md](MULTIPLAYER_NOTES.md). |
| 7. Verification and release | Next | Waiting on test3 results from the testers. Then: release template + the user's own key, README with the legal texts and credits (mic icon permission), CI with dummy data, history audit, push (ask first). |

## Decisions

| Decision | Choice | Who | Why |
|---|---|---|---|
| License | GPL-3.0-or-later | User (2026-11-27) | Both UI kits are GPL-3.0-or-later (from SMO Android Port), and code reused from the Buckshot port is GPL-3.0. MIT is not possible with them included. |
| Launcher technology | Native Android Java on the user's launcher UI kit | User (2026-11-27) | The kit is native Java (`KitActivity`), as in the Buckshot port. The game runs in a Godot activity in its own process. |
| gdsdecomp on the phone | Not included | User (2026-11-27) | Scripts load unchanged (bytecode 101), and no script patches are planned. GDRE Tools stays a PC-only analysis tool. |
| Touch player | Presented to the game as a virtual controller (joypad device) | User (2026-11-27) | The game's joypad paths are complete in every minigame; no mouse emulation to get wrong. |
| Fewer than 2 people | Shared-phone 2-player touch layout (left and right halves) | User (2026-11-27) | Local co-op needs 2+ players and has no bots; adding bots would change gameplay. |
| Engine version | **Godot 4.6.3** (decided 2026-11-27; confirmed on the phone: 8-10% less GPU time than 4.5.2) | User | PC: 4.6.3 and 4.7.2 are 11-17% faster per frame than 4.5.2 and within 1-2% of each other; 4.6.3 has the 19 Buckshot patches ready. |
| Online play on desktop test builds | Steam never loaded | Claude | GodotSteam is not loaded in our builds, so test runs never sign in to the developer's Steam account or touch the PC game's saves (custom user dir). |

## Key findings

See [AUDIT.md](AUDIT.md) for the full audit. In short:
- Separate, unencrypted 635 MB `Machine Party.pck` (format 3). The user must copy the .pck, not the .exe.
- No ownership check. Local co-op runs on `OfflineMultiplayerPeer` and never touches Steam.
- `steam_backend.gd` names `SteamMultiplayerPeer`; without that class, `NetworkManager` fails to compile. Needs a stub class in our engine build.
- 172 shadowed lights; Knife at the Office and Chisel Gauntlet are split-screen with ~25 each: the performance worst case.
- 550 S3TC + 3 BPTC textures to transcode on the phone.
- **Godot 4.6 changed `MeshInstance3D.skeleton`'s default** (".." → empty): every character T-posed. Fixed by `PortCompat` (CHANGELOG). The animation itself was identical.
- **The game ignores all player input until the window reports focus** (`GameManager.game_focused`, set only on `focus_entered`). On Android, if the window starts focused and the signal never fires, nothing would respond. Phase 4's input layer must keep `game_focused` in step with real focus (start, background, resume).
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
- User chose Godot 4.6.3.
- **User report: players T-posing** in a 4.6.3 test run. Confirmed with 4.5.2/4.6.3 screenshots and a rig dump:
  4.6 changed `MeshInstance3D.skeleton`'s default. Fixed (`src/compat/newer_engine.gd`, autoload `PortCompat`).
- Re-measured 4.5.2 vs 4.6.3 with the fix: 4.6.3's frame-time lead shrinks to −12/−4/+1% and its GPU time is
  5-25% higher (the first table counted 4.6 without character skinning). Engine choice to be confirmed on the phone.
- Intro "stall" explained: the game ignores input until its window reports focus; test windows opened behind
  other windows never got it. Driver sets `GameManager.game_focused` in test runs. Same mechanism is a risk on Android
  (see key findings).
- Visual sweep: all 16 playlist minigames screenshotted on 4.5.2 and 4.6.3 (`tools/compare_shots.gd`); differences
  are gameplay randomness only, no rendering differences after the skeleton fix.
- Crash on quit: also on the game's own 4.5.2 template, only when quitting inside a minigame (menu quit is clean),
  not caused by our presences. Parked until Phase 6 (exit/background handling), with a debug-template backtrace.
- Phase 2b started with the user's phone (Galaxy S24 Ultra, SM8650 / Adreno 750, Android 16; user approved).
  - All 553 desktop textures converted on PC in 8.5 s (single thread): 215 → 236 MB. HDR skies kept as half-float.
  - Official 4.6.3 template refuses `--main-pack` from outside the APK ("compiled without support for path
    overrides"; the user saw the abort dialog), as the hand-off said. Test APKs now embed the data as assets
    (local only, never distributed). Our own engine build (Phase 6) will load the PCK from app storage instead.
  - Downloaded (user approved) the official 4.5.2 Android debug template for the comparison.
  - Game runs on the phone: Vulkan, Mobile renderer, reaches the menu, plays local mode; characters animate
    (compat fix works). Manufacture Gun 4P: ~40 fps, GPU at its top clock (932 MHz, 99% busy).
  - Apps can't read the GPU counters; `tools/phone_bench.py` samples them over adb while the driver measures.
  - One adb screen capture by mistake caught the phone's home screen instead of the game (discarded, not kept in
    docs); screenshots now come from the game itself (`--shots`, pulled with run-as).
  - Phone engine A/B (3 heavy 4P scenes, A B B A, temperature-matched): 4.6.3 needs 8-10% less GPU time per frame
    than 4.5.2 with the GPU saturated on both ([PERFORMANCE.md](PERFORMANCE.md) 2a). 4.6.3 confirmed. A phone call
    during one run didn't pause the game. Runner bug (one failed adb poll ended a healthy run) fixed.
  - Big finding for Phase 5: 4-player split screen runs at 12-15 fps even on the S24 Ultra.
- User: prioritise performance now (Phase 3 and 4 wait). Feature experiments added to the test driver (`--exp=`).
  Phone sweep on Knife at the Office 4P (partial, session ended): shadows ~75% of GPU time; shadow distance 12 m
  and all-shadows-off both hit the 60 fps cap (57-61 → 16.7 ms); dual-paraboloid −56%; half resolution −10%;
  post-processing, environment, particles, atlas size ~0. A first sweep lost its experiment runs to an argument-
  passing bug in my loop (fixed). Raw results kept locally in `.work/phone/`. Next steps in PERFORMANCE.md 2b.
- User: skip real-controller testing for now (no pads at hand). Phase 2 closed with that item deferred; local
  co-op so far proven with 2-4 virtual controllers through the game's own per-device input path.

### 2026-11-27 / 2026-11-30 (Phase 5)
- Presets measured on the phone (Knife and Chisel 4P): Medium −56% / −42% GPU time vs as made. The runner sets the
  preset per run (`--variant`, graphics.ini written as the app user). User: stop measuring level by level, find
  the shadow cost instead.
- Per-viewport draw report in the test driver. Found two views that render 3D and shadows nobody sees (the window
  under the split-screen pictures, the hidden intermission screen): a third of the shadow work. PortRender now skips
  them. PC: −37% / −22% GPU time, screenshots unchanged ([PERFORMANCE.md](PERFORMANCE.md) 2e). Phone check next.
- User's PC temporarily runs with 8 GB RAM (from 2026-11-30); PC timings after that are not comparable with earlier
  ones.
- Studied the Buckshot port's shadow work for next steps: shadow-update budget and back-facing shadow skip (engine
  patches, need our own engine build), shadow caster masks, shadows that change nothing on screen.
- Per-view report across all 15 minigames: one more hidden view fixed (Chisel's dead-players lobby; draw calls
  −40%). Our own engine started: Godot 4.6.3 + 10 of the Buckshot port's engine patches (`engine/patches`), Windows
  build for PC tests (`engine/build_windows.bat`; VS 2026 needed SCons 4.11 and a clean PATH). PC: back-facing
  shadow skip −7 to −11% GPU time, shadow refresh 2 (Medium) −18 to −25% ([PERFORMANCE.md](PERFORMANCE.md) 2f).
  Next: Android build of our engine, then measure everything on the phone.
- Android template of our engine builds (`engine/build_android.bat`); test APKs ready on our engine and on stock
  4.6.3 with the same data. Not yet run on the phone (phone not connected).
- Phone A/B (Knife and Chisel 4P, Medium): our engine runs on the phone and both scenes now hold 60 fps (as made
  15-16 fps). Stock 4.6.3 with the PortRender fixes: Knife 60 fps, Chisel ~48 fps; ours: 60 / 60, Knife with 10%
  less GPU load ([PERFORMANCE.md](PERFORMANCE.md) 2g). The phone was not connected at first (cable); worked after
  reseating.
- Fast survey of all 15 minigames on the phone (our engine, Medium): 14/15 at 60 fps with 4 players, Forklift
  Certified ~47 fps (2P ~57) ([PERFORMANCE.md](PERFORMANCE.md) 2c). Engine patch 0012: shadow budget for spot lights
  (no gain in Forklift on the phone). Forklift is per-pixel bound (½ scale → 60 fps). Phone heat-throttled after ~1.5 h
  of benchmarks; experiments paused. User: lower-end phones need more optimisation or graphics trade-offs (next).
- Dynamic resolution (FSR 1) in PortRender: Forklift Certified 4P now 60 fps on the phone (Medium, min 0.75).
  Driven by real frame times (Godot's GPU timings overlap between frames). Refinement noted: undo a resolution drop
  that didn't help (Knife on a hot phone). Phone tests stopped for heat.

### 2026-12-01 (Phase 5: Low preset for weaker phones)
- User: build the Low preset; keep the PC look as much as possible with the greatest performance; save every step.
- Plan: target ≤ ~500-600 GPU load (clock × busy) on the S24 Ultra at 60 fps in every scene, so a phone with ~1/3
  of its GPU holds Low's 30 fps. Measure each lever on the phone in the worst scenes (Knife 4P, Forklift 4P): mesh
  LOD threshold, hard shadows, shadow refresh 3, dynamic resolution to 0.5, shadow distance (never Knife); then pick
  the best look-per-gain set.
- LOD finding (PC): 146 of 167 imported models have LODs, but the game sets `lod_bias = 128` on many instances
  (always full detail). Capping it at 1 (Godot's default) halves Forklift Certified's shadow triangles
  (817k → 398k), no visible change in screenshots; LOD threshold 4 cuts Knife's by ~13%. Driver: `--exp=lod:T`,
  `--exp=lodbias:B`. Next: measure on the phone.
- Lever test on the phone (Knife 4P, Forklift 4P, Medium without dynamic resolution, one lever per run): spoiled by
  heat (30.8 → 38 °C despite 90 s cool-downs; later runs throttled) and the phone disconnected before the last two
  levers. Indicative only: LOD threshold 4 ≈ −7% GPU load, hard shadows ≈ −10% (Knife) / −17% (Forklift), LOD-bias
  cap ≈ 0 on the phone (despite halving Forklift's shadow triangles on PC). Method fix: each lever right next to a
  baseline (B L B L), cool to within 1 °C of the start before every run.
- Look check (PC, Chisel 4P, deterministic): hard shadows look very close to soft at the game's 960×540 (edges a bit
  crisper and more jagged, same lighting); LOD threshold 4 + bias cap 1 look the same as Medium. Paired phone test
  (`.work/phone/low_levers2.sh`) waits for the phone to cool from 39 °C to 32 °C, then runs.
- Paired lever test on the phone: hard shadows −10% (Knife) / −18% frame time (Forklift), LOD −4 to −6%; the
  every-3rd-frame lever was skipped (user had to go). Low preset set from these (PERFORMANCE.md 2h). Next session:
  measure the whole Low preset on the phone on the 5 heavy minigames (Forklift, Knife, Burn Recycle, Chisel, Duck
  Hunt), then estimate weaker phones; DRS refinement (undo drops that don't help); endurance/heat test.
- Phase 5 close-out batch (phone): Low holds 60 fps on the 5 heavy minigames (GPU load Forklift 557, Burn Recycle 540,
  Duck Hunt 374, Chisel 692, Knife 754; Medium was ~985/701/609/700-960/870). No shader-compile stutter (3 tiny
  hitches at the minigame switch, same with caches cleared). Endurance Knife 4P Medium: 60 fps for 4 min, then at
  38-39 °C the GPU throttles (890 → 660 MHz) to ~50-54 fps; dynamic resolution barely helps (shadow-bound). Fix in
  progress: adaptive shadow refresh before resolution.
- Adaptive quality now lowers shadow refresh before resolution: hot-phone endurance (Knife 4P Medium) ~55-57 fps
  instead of ~50-54, no 35 ms frames. **Phase 5 closed.** Left for later: a real weaker-phone test, preset
  auto-detect from the GPU (with the launcher), Knife at the Office on weak phones.

### 2026-12-01 (Phase 4: input, started)
- Research pass on further optimisations (research agent, at the user's request): saved as
  [OPTIMIZATION_IDEAS.md](OPTIMIZATION_IDEAS.md) with our notes.
- Phase 4 design written ([INPUT.md](INPUT.md)): touch as virtual Godot joypads from a Java view built on the touch
  kit (as the Buckshot port's TouchPad), 1-player and shared-phone 2-player modes, only the buttons the current
  screen uses, prompts' own symbols on the buttons (the game draws face buttons by position), haptics forwarded,
  focus fix, Back pauses.
- `src/input/port_input.gd` (autoload PortInput) written: screen context for the touch view, vibration forwarding,
  Back → Start, Android focus fix. Not yet tested (next: PC run to check the context log, then the Java touch view).

### 2026-12-02 (performance, PC only: phone in use elsewhere)
- PortInput checked on PC: loads without script errors, logs the screen context (`main_menu.tscn -> move,south,east,start`,
  `forklift_certified -> move,south,LT,RT,start`).
- Per-view draw report showed every split-screen view redrawing every shadow. Engine patch 0014 shares one shadow
  atlas between views whose cameras see the same shadow casters (exact by construction; on in every preset), and
  0013 fixes a stock Godot issue that redrew lights stuck in too-small atlas slots every frame. PC, Knife 4P:
  16.8 → 7.0 ms (High), 9.5 → 5.3 ms (Medium); Duck Hunt 4P −20%; others unchanged. Paused on/off pixel check:
  identical in Knife, slightly sharper shadow edges in Duck Hunt. See [PERFORMANCE.md](PERFORMANCE.md) 2j.
- Phone (test_ours8): Knife at the Office 4P GPU load −30% on Medium and Low; Low 754 → 525, now under the weak-phone
  target, so every heavy minigame on Low is. Duck Hunt neutral on the phone. PC sweep of all minigames: nothing slower.

### 2026-12-02 (Phase 4: touch controllers)
- Touch view written (`android/java/port/touch`, from the touch controls kit) and built into the template (engine
  patch 0015). Phone bench runs: attaches, announces touch players 1-2 as joypads 14-15, shows each screen's controls
  (snapshots via `debug_snapshot`). Next: the user tries it by hand (join, play, haptics); controller checks.
- User tried it: feels good, but sharing one phone is awkward. Touch players are a launcher setting (2 / 1 / off,
  controls.ini `touch_players`); no in-game switch (user's choice). Default until the launcher: 1 on phones, 2 on
  tablets. Note: a cooler may have been on the phone during the touch-control bench runs (functional checks only; their
  frame numbers are not performance results). The shared-shadow A/B was measured without a cooler.

### 2026-12-02 (Phase 6: launcher, phone lent out)
- User's order: launcher first, then real network multiplayer (LAN / direct IP between phones; never Steam or the
  official services). App name chosen: **Party Port**, package `io.github.deezcoder.partyport`.
- Native texture converter `native/partyconvert.cpp` (from the Buckshot port's bdconvert, plus BC5 and BC6H -> RGBH):
  BC5/BC6H output identical to Godot's, S3TC equal quality (tools/check_partyconvert.py).
- Launcher written (`android/java/port/launcher`): `LauncherActivity` (Game / Graphics / Controls / About; touch
  players 2 / 1 / off; the graphics preset plus single overrides that PortSettings reads), `Converter` (the on-device
  `build_patched_pck.py --android`: identify, size + SHA-256, autoloads, overrides, class list, type swaps, removed
  files, every desktop texture converted on worker threads, one-pass format-3 writer; refresh after app updates
  without the game file), `NativeConvert`, `KitActivity`, `LogExport`.
- Engine patch 0016: launcher is the entry, GodotApp in its own `:game` process, label "Party Port", native library
  folder `android/jniLibs`; GodotAppLauncher stays exported (no home-screen entry) so phone_bench can start the game.
  `engine/build_android.bat` now builds with the app's package and version (0.1.0, code 1).
- `tools/package_apk.py` (icon, payload, `_cl_`, privacy scrub, sign; `--dev` adds the test driver for benches),
  `tools/make_icon.py` (original icon: a gamepad with confetti), phone_bench reads each APK's package.
- PC check (`tools/check_converter.py`: Converter in a plain JVM with stand-ins for the Android classes): same 4246
  files and bytes as build_patched_pck.py (project.binary only differs in the order of the added settings, from the
  desktop org.json); refresh after an update replaces only the changed script; wrong files get clear messages.
- Not yet on the phone: first run = install `.work/apk/partyport_test.apk`, pick the .pck, time the setup with the
  real libpartyconvert, play, check the settings pages, refresh after an update.

### 2026-12-03 (multiplayer: local network, internet, chat and voice)
- Local network play, then internet play over WebRTC (the Buckshot port's room system), then the Buckshot-style launcher
  layout, then text and voice chat from the Buckshot port's newest release. Details and tests: docs/MULTIPLAYER_NOTES.md.
- Chat and voice checked on two PC copies and S24 Ultra hosting + PC joining (test tone, not the real microphone):
  lines both ways, voice frames none late, phone at 60 fps. Then the real microphone by hand: permission prompt, speech
  received on the PC, mic toggled by tap, a chat line typed on the phone. Still to do: an internet test from mobile data.
- Later the same day: reconnect hold (20 s, PC tests), microphone choice, ntfy.sh backup meeting point, and the
  launcher's first real run on the phone (fixed an out-of-memory bug in the converter; setup takes about 3 s; refresh
  after an app update works). Details: docs/LAUNCHER.md, docs/MULTIPLAYER_NOTES.md.
- Test build for other players: `.work/share/PartyPort-0.1.0-test1.apk` (debug template, local test key, no dev
  driver; checked: no game files, no personal strings; installed on the S24, refresh and start fine) with tester notes
  `.work/share/HOW-TO-TEST.txt`. Version name 0.1.0-test1 (engine/build_android.bat), code 1. The official release
  needs the release template and the user's own key; testers then uninstall the test build first.
- Short room codes (base32 as in the Buckshot port), the code shown in the lobby, a code box in JOIN A GAME, the game's
  fonts in our boxes; checked on PC and phone. Test build now `.work/share/PartyPort-0.1.0-test2.apk`.

### 2026-12-03 (tester feedback from test2)
- Two players (the user and a friend on a Snapdragon 680) played online: "ran pretty much perfectly", smooth on the
  680. Reports: no shoulder buttons in the sniper minigame online; the friend's first sniper turn showed the other
  player's view.
- Fixed: online minigames now get their own touch controls (were the menu set). Checked on PC: "duck_hunt -> controls
  move,south,east,LT,RT,LB,RB,start" online.
- Sniper view: the game's camera depends on one setup message; added a logged safety net (PortFixes). No false
  triggers in a PC sniper game.
- Added the performance overlay (per-line toggles in the launcher, Afterburner-style list), a 30 s perf line in the log,
  and Export logs on the Game page. PC check: overlay, ping 5 ms between two copies.
- Phone (S24 Ultra, test3): overlay on and per-line toggles in the launcher (first build forgot to add the card to the
  page; fixed), perf line in the log with battery 30.3 °C, no throttling, chip QTI SM8650, 60 fps / 1% low 60. Export
  logs now uses only the save dialog; checked by the user.

### 2026-12-03 (tester who cannot connect)
- A tester on a Huawei ANG-LX1 (Android 10) cannot connect online here or in the Buckshot port. His logs show the game
  stopping a few seconds after joining, inside the WebRTC calls (details in MULTIPLAYER_NOTES.md), not a carrier block.
  Added log lines before each WebRTC call and the STUN results; PC pair test over the room passes. Build 0.1.0-test4
  for his next log. Tester logs go in `logs/` (ignored by git: they hold players' names).
- test4 log: the hang is inside the WebRTC library's `create_offer`. Added a freeze watchdog that logs every thread's
  system call and kernel wait when the game stops for 5 s (checked on the S24). Build 0.1.0-test5 for his next log.
- test5 log: the freeze is the WebRTC library's crypto code waiting forever on `/dev/random` (older Android kernel)
  while making the connection's certificate. Fixed in our own Android build of the library (`native/build_webrtc.bat`,
  mbedtls reads `/dev/urandom` on Android). Build 0.1.0-test6; on the S24 it starts and the library loads.
- 2026-12-04: the Huawei tester confirmed test6 fixed it: he can join online games now.
- 2026-12-04: touch d-pad above the stick (launcher toggle, default on), checked drawn on the S24 via the touch layer's
  debug snapshot; pressing it still to be tried by the user (stairs minigame). New app icon from the user's art.
  Build 0.1.0-test7. Repo created by the user: github.com/Deez-coder/machine-party-android-port (not pushed yet).

- Repo setup (2026-12-04): README.md (official-source warning, own-the-game, buy link, not-affiliated, how it works,
  features, AI note, credits, license), CI (`.github/workflows/ci.yml`: audit of every file and of the whole history,
  `tools/ci_selftest.py` on made-up data, tools byte-compile), `tools/audit_repo.py --history`. History audit before
  the first push: 0 problems. APK audit of test7: 0 problems (the APK's own WebP icons are no longer flagged).
- 2026-12-04: d-pad confirmed by the user on the stairs minigame (test driver `--play=EscalatorPit`). History rewritten
  to drop the Windows user name from old tool paths, audited clean, **pushed** to
  github.com/Deez-coder/machine-party-android-port (main). Release 1.0.0 (version code 2, signed with the same test key
  so test builds update in place) started: the release engine build was stopped at about a third; to finish run
  `engine\build_android.bat release`, then `python tools/package_apk.py .work/share/PartyPort-1.0.0.apk --release
  --keystore .cache/android/test.keystore` and `python tools/audit_repo.py --apk` on it. Release notes draft:
  .work/share/RELEASE-NOTES-1.0.0.md.
- 2026-12-04: release APK built: `.work/share/PartyPort-1.0.0.apk` (27.8 MB, versionName 1.0.0, versionCode 2, release
  template, not debuggable, no dev driver; signed with the test key, same certificate as the test builds
  (SHA-256 0ebfffd4...be60), so it installs over them; release WebRTC library with the /dev/urandom fix; APK audit
  0 problems). Not yet run on a phone (the user had no time); the release template was never started on a device.
- 2026-12-04: release 1.0.0 run on the user's phone: OK.
- 2026-12-04: **bots** started (docs/BOTS.md), from the idea of a PC mod the user has (its code not used): PortBots,
  lobby buttons, brains for Stairs, Smoke Break, Green Pea, Burn & Recycle; achievements paused while bots play.
  PC test (test driver `--bots=... --bot-count=3 --bot-level=normal`): 3 bots join, ready up, play all four in a row,
  0 script errors. Normal level, one run: Stairs 21-61 right / 2-3 wrong presses; Smoke Break 8 drags, no choke;
  Burn & Recycle 78-118 right / 6-7 wrong; Green Pea stabs and eats (the user watched it). Bot actions are made by
  PortBots itself (MultiplayerInput's own function logs a GUID error for a device that doesn't exist). Not yet tried
  on a phone. Next: brains for the other 13 minigames (mid-size ones first, then Knife at the Office and Duck Hunt).
- 2026-12-04/05: bots for all 15 minigames (docs/BOTS.md): personalities, walk map (real body capsule, connected
  floor only, learned blocked spots), bots' split-screen views not drawn; Knife bots see/hear only what a person
  would and hide; Duck Hunt ducks take their own routes; Forklift and Manufacture Gun fixed. Full PC loop: all 15
  finish with four bots. Played on the user's phone: works.
- 2026-12-05: phone-renderer fixes (Mobile renderer, 8 lights per mesh): mine pings in Exploding Collar Race get a
  ground glow; level-sized meshes are cut into 12 m pieces so Knife at the Office rooms keep their lights; the pieces
  follow the floor's fog-of-war layers (the hunt phase had gone black). A tester's Exynos 1380 log read: no driver
  problem, Low is capped at 30 fps, Chisel on Medium is GPU-bound (advice given, no code change).
- 2026-12-05: **release 1.1.0** (version code 3, same test key): `.work/share/PartyPort-1.1.0.apk`, APK audit 0
  problems; installed and checked on the user's phone (all fixes work). Source pushed; the user uploads the release.
- 2026-12-05: 1.1.0 published by the user on GitHub Releases (APK SHA-256 2d5b4e54...e81e102, signer 0ebfffd4...be60).
  Open: Disco Dodge and DVD Roomba bots survive only briefly; Exynos tester to retry 1.1.0 on Low with 60 fps cap.
- 2026-12-07: disk cleanup, about 15 GB freed: old benchmark APKs (`.work/apk/test_*.apk`), PC engine copies except
  `.work/pc/4.6.3e`, spare packs, the 4.5.2/4.7.2 downloads in `.cache`, old test APKs, phone logs. Kept: `dev.pck`,
  `4.6.3e/mp.pck`, the 1.0.0 and 1.1.0 APKs, recovered scripts, WebRTC source, engine build caches.
  `tools/phone_bench.py` defaults to two of the deleted APKs: build new ones before using it.
- 2026-12-24: the user is submitting 1.1.0 to APKVision (description written; the same APK as on GitHub, checksum
  compared). README: the "only official source" warning removed at the user's request, pushed.
- 2026-12-27: player report (logs/, Snapdragon 680): Exploding Collar Race at 7 fps on 1.1.0. Cause: 1.1.0's mesh
  cutting made 2,900 pieces there. Fixed (only meshes over the light limit are cut; docs/PERFORMANCE.md 2k), checked
  on PC (frame time 10.1 -> 5.7 ms, screenshots of 7 minigames and Knife's hunt phase unchanged). Not yet on a phone
  or in a release.
- 2026-12-27: **1.1.1 built** (version code 4, same test key): `.work/share/PartyPort-1.1.1.apk`, SHA-256
  2f4e7031...ae5bf5; differs from 1.1.0 only in the two render scripts and the version. Not yet run on a phone. The
  user uploads the release.
