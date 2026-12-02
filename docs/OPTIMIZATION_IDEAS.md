# Further optimisation ideas (not done yet)

From a web research pass (2026-12-01, delegated to a research agent at the user's request) plus our own measurements.
Ranked by expected value for this port; "status" says what we already know.

| # | Idea | How in this port | Look | Effort | Status / our notes |
| --- | --- | --- | --- | --- | --- |
| 1 | Per-light shadow caster masks | PortRender: move small props to a layer the big fill lights leave out of `shadow_caster_mask` (the Buckshot port did this for room geometry) | minor | small-medium | Promising for Forklift / Knife; needs screenshot checks per scene |
| 2 | Smaller atlas / equal subdivisions for split-screen views (superseded where views share one atlas, PERFORMANCE.md 2j) | PortRender: `positional_shadow_atlas_size` and quadrant subdivision per player view | minor | small | Atlas 2048 showed no gain in Knife (2b) on the phone; subdivision not tried |
| 3 | Thermal headroom (Android ADPF Thermal API) | Launcher/Java side reads headroom, tells PortRender to step down early | minor | medium | Fits adaptive quality; endurance showed throttling at ~38 °C (2i) |
| 4 | ADPF performance hint session | engine patch (render thread work durations) | none | medium | Frame pacing; unverified gain |
| 5 | Shadow-only proxy meshes for heavy casters | PortRender adds low-poly `SHADOWS_ONLY` children | minor | medium | LOD-bias cap already halves Forklift's shadow triangles on PC, little gain on the phone (2h) |
| 6 | Static / dynamic caster split (cached static shadows) | engine patch | none | large | Big potential where casters are mostly static; Godot has no split |
| 7 | Tighter light ranges | PortRender per scene | none if tuned | small | Needs per-scene review; ranges up to 48 m |
| 8 | 16-bit shadow atlas on Mali / Adreno 6xx | per GPU family | minor | small | Adreno 750 lost shadows with 16-bit (Buckshot); test on other GPUs only |
| 9 | Explicit FP16 in mobile shaders (Mali) | engine patch | none | large | Arm reports Godot's Mali shaders register-bound |
| 10 | Tile-based render pass hygiene (load/store, prepass) | engine patch | none | medium-large | Unverified for Godot 4.6 |
| 11 | Occluders for indoor scenes | runtime occluder nodes | none | medium | Unverified whether shadow passes use them |
| - | Baked static lights | - | visible | large | Not suitable (game data stays as made) |

Sources: Godot docs (3D lights and shadows; Optimizing 3D performance), Arm community blog "Optimizing 3D scenes in
Godot on Arm GPUs, part 2", Android developers ADPF pages (thermal, performance hints), Vulkan guide (tile-based
rendering best practices), Godot 4.6 release notes. Already done (see PERFORMANCE.md): dual-paraboloid shadows,
hidden-view skipping, shadow-update budget, back-facing shadow skip, adaptive quality, LOD, hard shadows on Low,
shadow distance, zero-energy shadow skip, 32-bit atlas on Adreno.
