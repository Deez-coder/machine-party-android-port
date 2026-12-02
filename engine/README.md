# Engine

The port runs the game on a self-built **Godot 4.6.3-stable** (the game was made with 4.5.2; see
docs/PERFORMANCE.md 1-2a for why 4.6.3). Godot is MIT-licensed (its LICENSE.txt). The engine source is not stored in
this repository: `engine/godot46/` is a local, gitignored checkout of the official 4.6.3-stable tag, and our changes
live as patch files in `engine/patches/`.

## Get the source and apply the patches

```text
git clone --branch 4.6.3-stable https://github.com/godotengine/godot.git engine/godot46
git -C engine/godot46 am ../patches/*.patch
```

## Patches

Most come from the Buckshot Roulette port (Buckdroid Roulette, same author; see REUSE.md). Settings added by the
patches are project settings that our installer sets (`patches/versions.json`) or PortRender changes at run time.

| Patch | What it does | Default |
| --- | --- | --- |
| 0001, 0002 | **Shadow-update budget**: an omni light whose shadow changed redraws it at most once every N frames (`rendering/lights_and_shadows/positional_shadow/port_paraboloid_update_interval` and `.../port_cube_update_interval`); the change stays pending and is drawn later. Read every frame, so it can change while the game runs. Works across split-screen views: Godot tracks one shadow version per light, so all views redraw a light in the same frame. | 1 (Godot's behaviour) |
| 0003 | Shader: skips omni shadow lookups on surfaces facing away from the light (their result is unused there). Materials whose lighting reaches back faces keep them. | always |
| 0004-0006 | Android: requests 60 Hz for the game's surface (`display/window/port_preferred_refresh_rate`) and turns off touch boost (the panel otherwise returns to 120 Hz on every touch). | 0 = system |
| 0007 | Mobile renderer: per-instance fade (`transparency`, distance fade), ported from Forward+ (the Mobile renderer ignored it). | always |
| 0008 | etcpak texture compression in export templates (the launcher converts textures on the phone). | - |
| 0009, 0010 | Android cursor fixes (no Java asset lookups for an unchanged cursor; pointer shown again after hiding). | always |
| 0011 | Neutral `port_*` names for the settings above. | - |
| 0012 | Shadow-update budget for spot lights too (`.../port_spot_update_interval`), e.g. Forklift's headlights. | 1 |
| 0013 | **Atlas fix** (stock Godot issue): when a light wants a bigger atlas slot than is free, its shadow stays in its slot but Godot didn't record the version drawn there, so it was redrawn every frame (and in every split-screen view) although nothing changed. Seen with many large omni lights (Knife at the Office: ~13 lights, every frame). Now it redraws only when its shadow changes. | always |
| 0014 | **Shared shadow atlas** (`.../port_share_atlas`): views of one world whose cameras see the same layers of shadow-casting geometry share one positional shadow atlas, so split screen draws each omni/spot shadow once a frame instead of once per view. Exact by construction (omni and spot shadows don't depend on the camera; shadows are drawn with the camera's layers, so views with private casters keep their own atlas). A shared shadow is sized for the view needing it largest (this or the last frame) and always drawn in full (never culled to one camera). | false (PortRender turns it on) |
| 0015 | Android: the touch controllers (`android/java/port/touch`, compiled into the template from this repository) over the game: GodotApp attaches the view, announces the touch players' joypads once Godot runs and tells it when a real controller is used; `VIBRATE` permission for haptics. | `controls.ini` `touch_players` (default 1 on phones, 2 on tablets) |
| 0016 | Android: the launcher (`port.launcher.LauncherActivity`, from `android/java`) is the app's entry point, GodotApp runs in its own `:game` process, app label "Party Port", native libraries from `android/jniLibs` (libpartyconvert). GodotAppLauncher keeps no home-screen entry but stays exported for test tools. | always |

Not taken yet (need the launcher, Phase 6): launcher entry activity and separate game process, app label and
package, the views' 60 Hz preference (uses launcher classes). (`disable_path_overrides=no`, needed so `--main-pack`
works from the app folder, is a build option, set by `build_android.bat`.)

## Build

- Windows runtime for desktop tests: `engine\build_windows.bat` (Visual Studio 2026 C++ tools, SCons 4.10+ in
  `.cache\scons`; see the script). Output `engine/godot46/bin/godot.windows.template_release.x86_64.exe`.
- Android template (arm64): `engine\build_android.bat [release]` (JDK 17 and Android SDK/NDK from `ANDROID_TOOLS`,
  default the Buckshot port's workspace; `disable_path_overrides=no`; no Swappy yet). Output
  `engine/godot46/bin/android_debug.apk` (about 30 MB, package com.godot.game for tests). About 10 minutes for the
  native part with 6 jobs, then Gradle.
