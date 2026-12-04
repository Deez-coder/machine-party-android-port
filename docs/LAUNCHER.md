# Launcher (Phase 6): Party Port

The app players install. It contains no part of Machine Party: the player copies their own `Machine Party.pck` from
their Steam folder to the phone and picks it here; the launcher checks it and converts it into the game data the
phone runs, on the phone. The launcher APK is the only file this project publishes.

- **Name:** Party Port. **Package:** `io.github.deezcoder.partyport` (chosen 2026-12-02; no game name, no official
  look).
- **Look:** the user's launcher UI kit (`KitActivity`, dark cards, blue accents, red Play).
- **Structure** (as the Buckshot port): the launcher activity is the app's entry point; the engine (GodotApp) runs in
  its own `:game` process, so leaving the game ends that process and the launcher stays.

## Pages

| Tab | Contents |
| --- | --- |
| Game | Game card: status (not set up / setting up with progress / ready), **Play** (red; grey and disabled until set up, says why), "Your game file" card: how to copy `Machine Party.pck` from Steam (Manage > Browse local files > `Machine Party_Windows`), pick it; space needed. **"You need your own copy of Machine Party from Steam"** notice and the buy link. Multiplayer card: your name (multiplayer.ini `nickname`), games on this Wi-Fi (`lan`), how hosting / joining works and what other players can see. "Something went wrong?" card with **Export logs** (same as About: Android's save dialog asks where the zip goes). |
| Graphics | As the Buckshot launcher: preset row High / Medium / Low (one tap writes every value; "Custom" when changed by hand; Medium when nothing is set), then Picture (3D resolution, lamp shadows, shadow distance, edges, moving shadows, object detail), Performance (frame rate, dynamic resolution), Performance overlay (a switch plus one toggle per line: FPS, FRAME, CPU, GPU, RES, DRAWS, MEM, PING, TEMP, BATT; `perf_overlay`, `perf_<item>`), Advanced (LOD threshold). Keys from `graphics.ini` (PortSettings / PortRender). |
| Controls | **Touch controls: 2 players / 1 player / Off (controllers only)** (`touch_players`; default 1 on phones, 2 on tablets), show touch (auto / always), opacity, size, haptics. Controllers: how they work. |
| About | What the app is, **not affiliated** disclaimer (Mike Klubnika, GDeavid, Oro Interactive, Valve), buy link (Steam app 4108000), license (GPL-3.0-or-later, covers only this project's code), export logs, reset settings. |

## Setup (Converter.java, the on-device counterpart of tools/build_patched_pck.py)

1. Read the picked file through Android's file picker (read only; the user's file is never changed).
2. Identify it: PCK format 3, engine 4.5.2, md5 of `project.binary` (patches/versions.json); then check its size and
   SHA-256 against the supported version. Anything else: "This version is not supported yet" with the supported list.
3. Patch: our autoloads first in `project.binary` and the common + Android setting overrides; our script classes in
   the global class list; the type swaps; the removed GDExtension files.
4. Textures: every S3TC texture to ETC2, the three HDR skies (BPTC) to half-float RGBH, on worker threads through
   `libpartyconvert.so` (native/partyconvert.cpp, from the Buckshot port's bdconvert plus BC6H).
5. Add our scripts (`assets/payload/port/`, the repository's `src/`) under `res://port/`.
6. Write `<external files>/game.pck` (format 3). The engine starts with `--main-pack` on it (assets/_cl_).
7. After an app update the converted game gets the new scripts and overrides without the game file (a minute).

Status in `<external files>/convert_status.json`; the Game page shows progress in place of Play.

## Files

- `android/java/port/launcher/`: `LauncherActivity`, `KitActivity` (kit), `Converter`, `NativeConvert`, `LogExport`.
- `android/java/port/touch/`: the touch controllers (Phase 4) and the shared `Ini`.
- `native/partyconvert.cpp`, `native/build_android.bat`: the texture converter library (built locally into
  `android/jniLibs/`, not stored in git).
- Engine patch 0016: launcher entry, `:game` process, app label, native library folder.
- `tools/package_apk.py`: the app APK (template + icon + payload + command line, privacy scrub, signed; `--dev` adds
  the test driver for phone benches, never published). `engine/build_android.bat` builds the template with the app's
  package and version.
- `tools/make_icon.py` -> `android/icon/`: the app icon, built from `android/icon/source.jpg` (the project owner's art).
- Benches: `tools/phone_bench.py` reads each APK's package and starts the game directly (GodotAppLauncher, exported
  without a home-screen entry).

## First run on a phone (2026-12-03, S24 Ultra)

- Fresh install of the normal (non-dev) build, the user's own `Machine Party.pck` copied to Download, picked in the
  launcher. First try: out of memory at 492 of 553 textures (Android gives the app a 256 MB Java heap; every converted
  texture stayed reachable through `items` until the end). Fixed in `Converter.write` (the texture's result is dropped
  once written); `tools/check_converter.py` now runs the JVM with `-Xmx256m`, where the old code fails the same way
  (460 of 553) and the fixed one passes.
- Second try: done in about 3 s from closing the file picker (identify, size + SHA-256, 553 textures on 6 threads,
  656 MB written). Play started the game; the user played and checked the pages: no script errors in the log, medium
  preset picked for the phone.
- Refresh after an app update: installing a build with other scripts and opening the launcher swapped the scripts by
  itself ("The game is up to date", no game file needed); going back restored the same 656,179,916-byte game file.

