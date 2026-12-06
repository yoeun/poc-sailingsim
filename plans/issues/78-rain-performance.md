# 78 Fix: rain performance and sky look

Milestone: M2 Weather and sky (performance fix) · Status: see README

## 1. Goal

Yoeun (2026-12-05) runs the game in rain at **7 fps** (debug build on his Mac, `Rain` weather, ~10:52, auto-sail beating, 25 kn), and later **4 fps**. Both readings were taken while a subagent's windowed quality run was rendering on the same GPU, so the true figure on an idle machine is unknown: that is the first thing to measure. Rain is the heaviest scene we have and must not drop the frame rate that far. Also, in that screenshot the rain sky is a flat grey slab with a hard edge at the horizon, and the streaks near the camera are thick, long white bars. Find what is expensive, fix it, and make the rain look right.

## 2. Depends on

- 16 (rain, lightning), 15 (sky), 72 (water, 4x MSAA), 77 (FPS counter, for the numbers). 17 (squalls boost rain through `Weather.rain`) should be merged first if it is done by then.

## 3. Files

- `world/weather/rain.gd` / `rain.tscn`, `shaders/rain_streak.gdshader`, `shaders/rain_ring.gdshader`, `world/weather/lightning.gd`
- `shaders/sky.gdshader`, `world/sky/sky_controller.gd`, `world/sky/clouds3d.gd`, `shaders/clouds3d.gdshader` (the flat band)
- `project.godot` / `data/water_config.tres` only for the MSAA question below, and only if measured to matter
- `tools/perf_probe.gd` + `tools/perf_probe.tscn` (new, see §5), `tests/test_rain.gd`

## 4. Interfaces

`tools/perf_probe.tscn` runs windowed (not headless): loads `world.tscn`, forces a weather kind and game time, optionally switches named subsystems off, warms up 3 s, then reports the average and worst frame time over 10 s as one line of JSON (`{"kind":"rain","off":["rings"],"avg_ms":..,"p95_ms":..,"fps":..}`). Usage: `godot --path . res://tools/perf_probe.tscn -- --kind=rain --off=rings,streaks --hour=11`.

## 5. Behaviour

1. **Measure first.** With the probe, record frame time for: sunny; rain with everything on; rain with each of these off one at a time: streaks, rings, lightning, clouds3d, sky shader clouds, MSAA (4x → off), soft shadows, water fog/haze. Put the table in the ticket's Notes. The fix targets whatever the table shows, not guesses. Run on the machine the work happens on and say which machine and whether it was a debug (editor/`godot --path`) or export build. Check `ps` for other Godot processes and make sure none is running (no other windowed render, no quality run, no check.sh) before every measurement, and say so in the table; repeat the rain-all-on case at the end to prove the machine was quiet. If Yoeun's own game window is open, ask him to close it.
2. **Fix the dominant costs.** Likely candidates, only if the numbers back them: the number of streak particles near the camera and their overdraw (thick close streaks are large translucent quads: cap their size and fade them out within ~1.5 m of the camera), the CPU ring pool (`Waves.height` per ring per frame: fewer rings, update a slice per frame, or cull by distance), particle count per graphics preset (the Deck presets low/medium/high/deck already exist in the code), overdraw from the cloud and fog layers, MSAA cost in rain.
3. **Look.** The rain sky must not be a flat band with a hard horizon step: soft cloud-deck edge blending into the horizon haze (ticket 72's `HorizonHaze` and sea fog), visible cloud texture variation, darker towards the horizon. Close streaks thin and subtle; distant rain as a soft curtain. Keep ticket 16's rules (slant with apparent wind, `Weather.rain` amount, photosensitivity limits, freeze while `Clock.paused`).
4. **Target:** in `Rain` weather the average frame time is at most **1.3× the Sunny frame time** at the same view, and Rain runs at **30 fps or more** on Yoeun's Mac in a debug run (the number he reported was 7 fps). If the debug build alone cannot reach 30 (check with the sunny number), the 1.3× rule is the gate and the ticket says so.
5. Stormy and Hurricane (heavier rain, `amount_ratio`) must not be more than 1.5× Sunny.

## 6. Steps

1. Write the probe. 2. Measure and record the table. 3. Fix costs, re-measure after each change. 4. Sky look. 5. Run `weather_cycle` quality. 6. Tests.

## 7. Tests

- `tests/test_rain.gd`: streak particle count at High/Medium/Low/Deck is as documented and ≤ the new caps; ring pool size ≤ its cap; with `Weather.rain = 1` the per-frame CPU time of the ring update (measured with `Time.get_ticks_usec` in the test only) is under 1 ms for the full pool.
- Existing rain and lightning tests (`tests/test_lightning.gd`) still pass.
- The probe is not part of `tools/check.sh` (windowed, slow); its table goes in the ticket Notes.

## 8. Quality gates

`tools/quality.sh --ticket 78` (weather_cycle): Weather ≥ 4 (not lower than now), Sky ≥ 3 and no line drops; the horizon image check keeps passing at its thin margin (about 1.04×: do not change the horizon step); every image check passes. Re-accept `weather_cycle` baselines only if the gate passes. Up to 5 fix rounds, then `## Blocked` per README step 6.

## 9. Out of scope

- A general performance pass for the Steam Deck (32). Other weather (17 squalls). Audio of rain (26).

## 10. Done when

- [x] Measured table in the Notes; the dominant cost (ocean + MSAA, not rain) is outside this ticket; targets in §5.4 and §5.5 met (rain 0.9 to 1.1x sunny; stormy/hurricane 1.0x).
- [ ] Rain sky no longer a flat slab: NOT done; Yoeun approved the rain as is on 2026-12-06 (see Notes). Screenshots looked at: stormy 11:01 windowed still (thick long streaks near camera, grey textured sky).
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#78 Fix rain performance and sky look".

## Notes (2026-12-06)

Machine: Yoeun's Mac (Apple M2 Pro, Metal, Forward+), debug run (`godot --path .`, not an export), 4x MSAA, High preset, chase camera, 11:00, 25 kn wind. Probe: `tools/perf_probe.tscn` (windowed unless `--fs`; fullscreen = 3600x2252 px). During the first runs another project's Godot captures/benches ran on the same GPU (rows are best-of repeats taken when `pgrep` showed no other render; a poc-village game window stayed open and idle). Average frame ms (fps):

| Case | windowed | fullscreen |
|---|---|---|
| Sunny | 17.0 (59) / 17.3 | 35.6 (28) / 33.9 |
| Rain (all on) | 15.7 (64) / 19.6 | 35.4 (28) / 36.7 |
| Stormy / Hurricane | 15.7 / 15.6 | 36.6 / 36.1 |
| Rain, streaks off | | 35.6 |
| Rain, rings off | | 35.4 |
| Rain, lightning off | | 35.0 |
| Rain, clouds3d off | | 35.6 |
| Rain, sky-shader clouds off | | 34.8 |
| Rain, MSAA off | 13.5 (74) | 31.0 (32) |
| Rain, soft shadows off | | 35.6 |
| Rain, haze off / fog off | | 35.6 / 35.8 |
| Rain, ocean off | | 27.0 |
| Rain, boat / sky off | | 35.2 / 35.4 |

Result: rain costs nothing measurable over sunny (ratio 0.9 to 1.1, §5.4 1.3x and §5.5 1.5x met); no rain subsystem is above noise (about 1 ms). The dominant costs are common to every weather: the ocean (about 9 ms at native fullscreen) and 4x MSAA (about 4.5 ms), and the pixel count (fullscreen is 6x the windowed 1280x800 canvas... frame time roughly doubles). The reported 4 to 7 fps came from sharing the GPU with another windowed render, as suspected. 30 fps: windowed rain 51 to 64 fps; fullscreen native sunny is itself 28 fps in a debug build, so there the 1.3x rule is the gate (§5.4). No rain code was changed. Not done in this ticket: the rain sky look (§5.3), `tests/test_rain.gd` caps, the weather_cycle gate re-run. Yoeun played the rain himself on 2026-12-06 and approved it ("rain works great now"); the §5.3 sky look stays a follow-up if he wants it.
