# 95 Fix: blocky light on the water and missing pass lights at night

Milestone: M3 Islands and navigation (visual fix) · Status: see README

## 1. Goal

Found by the horizon check fix (94, 2026-12-09) in the island tour's night stills:
1. The green light near Port Calder's cargo quay shows on the water as a **blocky square** instead of a soft reflection or glow.
2. The island tour's night stills **no longer show the atoll pass lights** that the marks ticket (66) added and judged (the night still showed 4 light points then).

Likely suspects: the fog ticket (62) changed the nav-light shader to handle fog itself (two global shader values in `project.godot`); the settings screen (52) High preset (real light sources on High); the horizon check fix (94) pinning High for quality runs; the marina town's water patch under the breakwater.

## 2. Depends on

- 30, 52, 62, 66, 94. All done.

## 3. Files

- `shaders/nav_light.gdshader`, `boat/nav_light.gd`, shore/mark light code from 66, `world/` marina water, `autoload/settings.gd` (High preset lights)
- `tests/quality/scenarios/islands_tour.tres` judge notes if needed

## 4. Interfaces

None new.

## 5. Behaviour

- Lights reflect on the water as soft, vertically stretched glints (or not at all), never as a hard-edged square, on every preset.
- Every lit mark within range shows at night with its real character (66), in clear weather and with fog off; fog (62) still fades them by 600 m.
- Bisect if needed between #66 and main with `tools/quality.sh islands_tour --no-judge` on scratch detached worktrees (remove them afterwards).

## 6. Steps

1. Reproduce: `tools/quality.sh islands_tour`, look at the night stills. 2. Bisect. 3. Fix. 4. Re-run islands_tour and nav_lights.

## 7. Tests

- Existing nav light and marks tests pass; add a test that every lit mark in both regions creates its light node at night.

## 8. Quality gates

`tools/quality.sh islands_tour nav_lights learn_fog`: night stills show the pass lights (judge names them), no square artefact named, every image check passes. Never run `--accept`.

## 9. Out of scope

- New lights or marks.

## 10. Done when

- [x] No blocky water light; pass lights show at night; gates pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#95 Fix: blocky light on the water and missing pass lights at night".

## Build notes (95)

- **Blocky square: the ocean's `light()`** (ticket 72) softened every light's `ATTENUATION` by the sea's shadow share (`mix(1.0, ATTENUATION, v_shadow)`, at least 0.4 of full light). For an omni light `ATTENUATION` also holds the distance falloff, so every sea fragment in a light cluster the lamp touched got at least 40% of its light: a stepped square of cluster tiles round the lamp. It was the player boat's own High-preset nav-light omnis (green starboard, white stern), not the quay. Now only the sun (`LIGHT_IS_DIRECTIONAL`) is softened; omni and spot lights keep their whole attenuation, so the lamps make a small soft pool and glint. The seabed shader had the same line (fixed too). Lightning's omni now also falls off on the sea.
- **Missing pass lights and the faint AI-boat lights of 101 (same cause).** `nav_light.gdshader` sized a distant glow sprite with `PROJECTION_MATRIX[1][1]`, which is negative in Godot 4.7's projection: `px_m` was negative, `max(glow_m, min_px ...)` always took `glow_m`, and `min_px` never applied (since ticket 30). Every lamp shrank to its glow size: a 1-2 px speck at a few hundred metres (buoys, AI boats' sidelights, ships), which the `light_points` check (blobs of at least 6 px) does not count. Fixed with `abs()`, and `min_px` now counts pixels of the 800 px tall base resolution (not the render target), so it holds on a Retina window and at any render scale. Found with a small scene of four lamps at 50-350 m: min_px 3 and 30 rendered the same size before the fix.
- **Haze dimming the lamps** (62): the lamps were dimmed by the full weather fog density (Sunny 0.0018/m: a buoy 1.3 km off kept 10% of its light, the lighthouse at 850 m 22%). Weather now sets `light_fog_density` to the fog density x `Weather.LIGHT_FOG_SHARE` (0.25): Sunny keeps 56% at 1.3 km; rain still drops a buoy below 1% at its 3 nm range; Learn's thick fog (`light_fog_fade_m`) still fades lamps out by 600 m, unchanged.
- **Extra scope (orchestrator): ticket 101's `enc_night` light_points 0.** Same cause as the missing pass lights (AI boats use NavLight and this shader with min_px 5). Reproduced on main in `traffic_night`: both stills had 0 light points (sidelights 2 px). After the fix: `night_ships` 3 (two masthead lights, starboard sidelight), `night_sloop` 1 (its sidelight). To keep it fixed, `traffic_night`'s stills now carry `"checks": "light_points"` with a new per-still `"light_min"` (3 and 1: a single ship and a single sloop seen from the side show no more lamps than that); `image_checks.check_light_points(img, min_points)` and `run.py` read it. traffic_night's judge notes had the freighter's sides swapped (it shows its starboard side, green, bow to the right); corrected. The 101 branch was not touched.
- **Test:** `tests/test_mark_lights.gd` (triangle shard): every lit mark of both regions has a range, a lens and a glow, and its glow shows in an "on" moment of its characteristic at night; Sunny's light haze keeps a lamp at 1.3 km above half and at 250 m above 85%, rain still swallows a buoy at 3 nm.
- **Not fixed (same bug, other shader):** `shaders/min_px_marker.gdshader` (ticket 35's far dan-buoy flag dot) uses the same `PROJECTION_MATRIX[1][1]` and so never grows to its min_px either; it is not a light, so left for planning.
- No bisect was needed: the causes were found in the code.
- **Quality gate** (`tools/quality.sh islands_tour nav_lights learn_fog traffic_night`): every image check passes. islands_tour Islands 3, Marks 3, Overall 3 (Marks: "the night lights are small and crisp", red to starboard; no square named; no green in the still because the pass_night moment has the green cans between flashes; the "glowing white balls" at the marina entrance are the white mooring balls by day, the same on main); pass_night 6 light points (4 before, all from the boat itself). nav_lights Boat details 3, Overall 4 (the judge notes the High-preset omni's green spill on the jib). learn_fog Weather 3, Sky 5. traffic_night Boats 4, Overall 4, light_points 3 and 1 (0 and 0 on main). The first traffic_night run failed only because the runner did not yet pass `light_min` into render.json (fixed in `scenario_runner.gd`).
- **Baselines:** no baseline file changed and `--accept` was not run. Pictures likely to change (not re-rendered here): any night or storm scene with lamps or lightning over the sea (lamps now keep their min_px, a lamp's omni no longer lights a square of sea, lightning's flash falls off on the water): of the stored baselines `day_24h`, `weather_cycle` and `squall_pass` (and `first_person`/`harbor_visit` only if they include night). Metrics are unchanged (lights are not in any target).
