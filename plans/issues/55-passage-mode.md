# 55 Passage mode (compress time on the chart)

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

A long leg can be fast-forwarded without ever showing sped-up water. In Cruise, with the full chart open and a destination set, the player presses X: auto-sail takes the leg, the 3D view is hidden, and the chart shows the boat, its track, the wind lines, the clock and the ETA moving at ×2, ×4, ×8 or ×16. The simulation is exactly the one that runs at ×1, just more of it per real second. Anything that needs the skipper (arrival, shoals ahead, a squall, bad weather, an alarm) stops the passage and brings back the 3D view with a message.

## 2. Depends on

- 21: full chart (`full_chart.gd`, `chips_row`, CHART context commands `passage` (X), `passage_factor_up/down` (D-pad), `chart_close`), `NavUtil`.
- 08: `Autopilot` (`enabled`, `destination`, `destination_kind`, `arrived`).
- 12: `world.sim_step(dt)`, `SimRunner` (headless).
- 13: `Weather` (`kind`, `kind_changed`), kinds sunny, partly_cloudy, cloudy, rain, stormy, hurricane.
- 14: `Clock` day-night (`time_of_day`).
- 17: `Squalls.nearest_ahead(pos, heading)`-style query (use the squall list directly: within 1,500 m and ±45° of the heading).
- 19 / 20: `Grounding.state`, `ShallowAlarm` (alarms), `Events.message`.
- 54: `Seabed.depth`.
- 01: `Clock.passage_factor`, `TimeConfig` (`passage_speeds` [2, 4, 8, 16], `passage_allowed` true, `passage_stop_shoal_m` 300), `Game.mode`.

## 3. Files

- `world/passage.gd` (class `Passage`, Node, child of World)
- `world/world.gd` (sim_step repeats its inner step `Clock.passage_factor` times; 3D hide/show)
- `autoload/clock.gd` (remove the `× passage_factor` from `advance`; see Behaviour)
- `ui/chart/passage_chips.gd` (the ×2–×16 chips in the chart's `chips_row`, and the factor chip top centre)
- `tests/test_passage.gd`, `tests/quality/scenarios/passage_x16.tres` with `tests/quality/scripts/passage_x16.gd` (quality scenarios live there; the ticket first said `tests/sim/scenarios/`)

## 4. Interfaces

```gdscript
class_name Passage extends Node
signal started(factor: int)
signal stopped(reason: StringName)   # &"arrived", &"shoal", &"squall", &"weather", &"alarm", &"cancel", &"autosail_off"
var active: bool = false
var factor: int = 8                  # the selected chip; persists between passages in the session
func can_start() -> String           # "" if allowed, else the reason text shown to the player
func start() -> void
func stop(reason: StringName) -> void
func set_factor(f: int) -> void      # one of TimeConfig.passage_speeds
```

**Audio (ticket 26, built):** on `started` call `World.audio.set_passage(true)`, on `stopped` `set_passage(false)`; `AudioDirector` then mutes Boat and Music and plays Ambience at -10 dB.

## 5. Behaviour

**Exact same simulation.** `world.sim_step(dt)` becomes: `for i in Clock.passage_factor: _inner_step(dt)`, where `_inner_step` is the old body (Clock advance, waves time, wind, weather, autopilot, controls, motor, anchor, physics, events). Change `Clock.advance(real_dt)` so it no longer multiplies by `passage_factor` (the loop does it): each inner step advances `sim_time` by dt and `game_time` by dt × `day_rate`. So at ×16 one 1/60 s frame runs sixteen ordinary 1/60 s steps, and a ×16 passage ends at the identical state to the same seed sailed at ×1 (spec acceptance asks for within 1%; this design gives an exact match). Ticket 12's `SimRunner` keeps `passage_factor` 1 and just loops.

**Cost while active** (budget, spec I5: at ×16 the simulation takes at most 6 ms a frame on the Deck): set `physics.visual_enabled = false` (skip ticket 04's visual heave/pitch/roll sampling, which applies no forces; add the flag if missing), hide the 3D world (`get_viewport().disable_3d = true` on the main viewport, or hide the World's 3D root and stop the ocean, island and effects `_process` work), and AI boats beyond 2 km move on rails (ticket 36 adds that switch; nothing to do here until it exists). Measure and print the average `sim_step` time per frame during a passage in debug builds.

**Starting** (`passage` command, X, with the chart open). `can_start()` returns the first failing reason, shown as an info message:
- Not in Cruise (`Game.mode != &"cruise"`) or `TimeConfig.passage_allowed` false → "Passage mode is not available here".
- No destination → "Set a destination first (A)".
- Auto-sail off → "Turn on auto-sail first (L3)" (spec I5: passage needs auto-sail and cannot start without it).
- Docked, anchor not UP, or GROUNDED → "Cast off first" / "Raise the anchor first" / "You're aground".
- Weather Stormy or Hurricane → "Too rough for a passage".
- Water under 10 m within `passage_stop_shoal_m` (300 m) of the boat (sample a 300 m radius on a 25 m grid) → "Too close to shallow water".
- Destination within 0.2 nm (370 m) → "Already close to the destination".
- An automated sequence running (docking, anchoring) → "Wait for the crew to finish".

Start: `Clock.passage_factor = factor`; hide 3D; the chart stays open and becomes the passage screen: the boat icon, track, course line and wind lines keep updating; the top centre shows a factor chip ("×8", 15 px bold, white on purple #7a4fd0) and the HUD's clock pill and objective pill (distance, ETA) stay visible above the chart. Ambience-only audio at −10 dB comes in ticket 26 (listen to `started`/`stopped`).

**During.** Input (spec I20): only B or View (stop), D-pad up/down (change the factor between the four speeds, applied next frame), the chart's own zoom and pan, and pause. All other boat input is ignored (CHART context already blocks it). Gusts, squalls, weather steps and tides run normally (they are part of the simulation). The chart keeps the boat in view: if the boat icon is within 120 px of the edge, recentre on it.

**Stopping** — checked after each inner step (so a stop happens at the exact sim moment, not up to 16 steps late); on stop: `Clock.passage_factor = 1`, show 3D, close the chart, `stopped(reason)`, and a message:
- Arrived: within 0.2 nm (370 m) of the destination → "Arrived near Palm Cay" (info). Auto-sail continues at ×1 (docking or anchoring happens in normal time).
- Shoal (spec I5): water under 5 m within 300 m ahead inside a 200 m wide corridor along the course to the destination (sample every 25 m ahead on three lines: centre and ±100 m) → "Shallow water ahead" (warning).
- Squall within 1,500 m and within ±45° of the heading → "Squall ahead" (warning).
- Weather turns Stormy or Hurricane → "Weather turning rough" (warning).
- Any alarm: `Grounding` enters GROUNDED, the anchor deploys or drags, a collision warning (ticket 36's signal when it exists), the shallow alarms from 20 → "Passage stopped: <alarm text>".
- Auto-sail switched off (any reason) → "Passage stopped".
- B or View → "Passage stopped" (info), reason `cancel`.
- A save is never taken during a passage (ticket 25 checks `Passage.active`).

**Learn mode:** never available (the chips row is hidden).

## 6. Steps

1. Loop in `sim_step`; `Clock.advance` change; prove ×1 is unchanged (all earlier tests pass).
2. `Passage` start checks, start/stop, 3D hide/show, factor chips.
3. Stop rules, checked per inner step.
4. Tests, the headless ×16 scenario.

## 7. Tests

`tests/test_passage.gd` and the scenario:
- **Clock at ×16:** 1 real second (60 frames) at factor 16 advances `sim_time` 16 s and `game_time` 16 × 12 = 192 s; at `day_rate` 24, 384 s.
- **Same result as ×1** (spec acceptance): seed "1234", 12 kn from 075°, auto-sail from Port Calder's entrance toward Palm Cay; run 600 frames at factor 16 (160 s of sim) and 9,600 frames at factor 1: final position, heading, `sim_time` and `game_time` equal (bit-identical; the test asserts within 1e-6).
- **Shoal stop** (spec acceptance): a 1 m shoal from `depth_override` placed 200 m to the side of the route ahead: the passage keeps going; placed on the route: it stops with reason `shoal` before the boat is within 250 m of it, factor back to 1, message "Shallow water ahead".
- **Start refusals:** each `can_start()` reason above, one case each.
- **Arrival:** stops with `arrived` within 370 m (+ one step's travel) of the destination; auto-sail still enabled.
- **Squall:** `Squalls.spawn_now(1200)` straight ahead → stops with `squall`.
- **Weather:** `Weather.set_kind_now(&"stormy")` during a passage → stops with `weather`.
- **B:** stops with `cancel`; 3D shown, chart closed.
- **Headless ×16 passage** (spec M25): `tests/quality/scenarios/passage_x16.tres`: a 10-minute (sim) passage at ×16 through the real `Passage` path, run by `SimRunner` with rendering off: must finish in under 60 s of wall time on the Mac; print the time.

## 8. Quality gates

Behaviour (gate 2): `tools/quality.sh passage_x16` reports wall time < 60 s and identical end state to the ×1 run (store both in the report). Render still `passage_chart` (the passage screen at ×8 mid-leg): rubric "Chart" (the factor chip, clock and ETA are readable; the boat icon and track are clear) and "HUD".

## 9. Out of scope

- Skip time (docked or anchored): 14. Ambience mix during passages: 26. Rails for distant AI boats: 36. Night-passage specifics such as lights: 30.

## 10. Done when

- [x] Tests and the quality gate pass; all earlier tests still pass with the `sim_step` loop.
- [x] In the game: set Palm Cay as destination, X at ×16: the 3D view hides, the boat crosses the chart in under two real minutes, and it stops near Palm Cay in normal time with "Arrived near Palm Cay".
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#55 Passage mode".

## Notes (built)

- **Loop.** `World.sim_step(dt)` runs `_inner_step(dt)` `Clock.passage_factor` times and calls `Passage.check_step()` after each while a passage runs; a stop ends that frame's loop. `Clock.advance(dt)` no longer multiplies by the factor (tickets 01 and 17 updated). Squalls' spawn timer and MarineLife's spawn minute also multiplied by `passage_factor`; both dropped it (the loop already repeats them).
- **Exactness.** ×16 and ×1 end bit-identical (test and quality gate: difference 0). Two Worlds in one process only match when the test resets the static sea state (`Waves.sea_scale`, `sea_dir`, `phase_anchor`) first, as `QualityScript.set_wind` does: a later test comparing two Worlds must do the same.
- **Shoal rule clarification.** The 300 m corridor ahead stops at the arrival circle (it samples at most `distance to destination − 370 m` ahead): every harbour is shallow inside 370 m, and the passage ends there anyway, so "Arrived near Palm Cay" can happen. The corridor is sampled again once the boat moved 1 m or the course turned (cheap per inner step).
- **Alarms** that stop the passage: GROUNDED ("Passage stopped: Aground"), the anchor not UP ("Anchor down") or dragging ("Dragging!"), the shallow alarms of 20 (their own text). Ticket 36 adds its collision warning in `Passage._alarm_text()`.
- **Start refusals** also count HOIST and anchor DROPPING/RAISING as "Wait for the crew to finish".
- **Passage screen.** `FullChart.locked` ignores A (select) and Y (tools) while active; zoom, pan, B/View and the D-pad factor keys work. `PassageChips` (ui/chart/passage_chips.gd): the row bottom centre (the X glyph, "Passage", ×2 ×4 ×8 ×16) and the factor chip top centre, just right of the HUD's objective pill (under it sits the event bar, whose messages hid the chip in the first still). The objective pill's and the chart's ETA in real minutes divide by `passage_factor` (`NavUtil.eta_minutes`).
- **3D off:** `get_viewport().disable_3d`, `BoatPhysics.visuals = false`, `Birds.set_forced_hidden(true)`; `World.audio.set_passage`. Debug builds print the average `sim_step` ms per frame when a passage stops (ticket 32 can read it).
- **Quality:** `passage_x16` picks a start 3 km from Palm Cay's dock where a passage may start (first bearing in its list that passes), runs 10 sim minutes at ×16 (about 14 s wall headless on the Mac), then rebuilds and sails the same start at ×1 for the same steps; targets `passage_completed`, `passage_wall_s` (< 60 s), `passage_end_diff` (≤ 1e-6). The render run uses ×8 for the `passage_chart` still.
- **For later tickets:** 85 (auto-sail after cast off): a passage cannot start within 300 m of water under 10 m, so it never starts in a harbour. 32: `--bench-passage` can call `Passage.start()` and read the debug print or `World.sim_step_usec`. 36: rails for AI boats beyond 2 km check `World.passage.active`.
- **Quality result:** `tools/quality.sh passage_x16` passed (targets 3/3, images 2/2, judge Chart 4, HUD 4; about 14 s wall at ×16, end state difference 0). There is no stored baseline for `passage_x16` yet: Yoeun may run `tools/quality.sh passage_x16 --accept` to keep this one. `test_save_rules` now flags the World's real Passage (World.passage is typed `Passage`).
