# 68 Automated quality loop

Milestone: M1 Core sailing · Status: see README

## 1. Goal

Passing unit tests is not enough: the boat must also behave like a real 32 ft sloop and the world must look right (Yoeun: "tests pass but the game looks bad" is not done). This ticket builds `tools/quality.sh`: it runs fixed scenarios, measures behaviour from telemetry against target ranges, renders stills and short clips, checks the images automatically, asks Claude (through the Claude Code CLI already installed and logged in on Yoeun's Mac, so no API key) to score them against a look-and-feel rubric and approved reference images, compares everything with the last accepted baseline, and writes one HTML report. Every later ticket that touches physics, water, wind, weather, sky or visuals must pass it before merging. This ticket also runs the gates for tickets 02–06, which were built before the loop existed, and fixes what fails.

## 2. Depends on

- 01: project, `tools/check.sh`.
- 12: `SimRunner`, `SimSnapshot`, `Telemetry`, `Scenario`, the triangle scenarios and their CSV/JSON output.
- 67: debug root (render mode reuses its camera controls), live config editing.

## 3. Files

- `tools/quality.sh` (entry point)
- `tools/quality/requirements.txt` (`numpy`, `matplotlib`, `pillow`), `tools/quality/metrics.py`, `tools/quality/plots.py`, `tools/quality/image_checks.py`, `tools/quality/judge.py`, `tools/quality/report.py`, `tools/quality/baseline.py`, `tools/quality/run.py` (orchestrates)
- `tests/quality/quality_targets.gd` (class `QualityTargets`), `tests/quality/quality_targets.tres`
- `tests/quality/scenario.gd` (if ticket 12 didn't create it; add the render fields), `tests/quality/scenarios/*.tres`
- `tests/quality/scenario_runner.tscn`, `tests/quality/scenario_runner.gd` (Godot side: runs one scenario headless for telemetry, or windowed for renders)
- `tests/quality/scripts/*.gd` (scripted inputs per scenario)
- `tests/quality/rubric.md` (the rubric text sent to the judge)
- `tests/quality/reference/<rubric_line>/*.png` (approved reference images)
- `tests/quality/baseline/` (accepted metrics, scores and renders), `tests/quality/out/` (git-ignored)

## 4. Interfaces

```gdscript
# tests/quality/scenario.gd (fields added to ticket 12's Scenario)
@export var requires_ticket: int = 0            # skipped (reported "not yet") until that ticket's status is done in plans/issues/README.md
@export var script_path: String = ""            # scripted inputs; empty = auto-sail course
@export var stills: Array[Dictionary] = []      # { name: String, t: float (sim s), camera: StringName (&"chase", &"chase_low", &"top_down", &"side", &"bow"), game_time_h: float (optional) }
@export var clip_start_s: float = -1.0          # -1 = no clip; clip is 20 s at 30 fps
@export var tickets: Array[int] = []            # tickets whose targets and rubric lines this scenario measures
```

```gdscript
# tests/quality/quality_targets.gd
class_name QualityTargets extends Resource
@export var judge_model: String = "claude-sonnet-5-5"
@export var min_line_score: int = 3
@export var min_ticket_average: float = 4.0
@export var max_judge_frames_per_scenario: int = 16
@export var targets: Array[Dictionary] = []     # { id, ticket, scenario, metric, min, max, tolerance } (table in Behaviour)
```

Command line:

```
tools/quality.sh                     # every scenario whose requires_ticket is done
tools/quality.sh triangle_12 tack_jibe
tools/quality.sh --ticket 04         # scenarios listed for ticket 04
tools/quality.sh --no-judge          # metrics and image checks only
tools/quality.sh --accept            # copy the last run in tests/quality/out/ into tests/quality/baseline/
```

Exit code 0 = gate passed, 1 = failed. Always writes `tests/quality/out/report.html`.

## 5. Behaviour

**Setup.** `quality.sh` creates `tools/quality/.venv` with `python3 -m venv` on first run and installs `requirements.txt`; finds Godot like `check.sh`. The judge uses the `claude` command (Claude Code CLI) and its existing login; no API key is used or read anywhere. If `claude` is not on the PATH or fails to authenticate, the judge step is skipped with a red banner in the report ("Judge not run: Claude Code CLI not available") and the gate is decided by gates 1–2 and the image checks only; print the same warning to the terminal.

**Steps per scenario:**

1. **Telemetry run** (headless, fast): `godot --headless --path . res://tests/quality/scenario_runner.tscn -- --scenario=<id> --mode=telemetry` writes `out/<id>.csv` (ticket 12's `Telemetry` columns, 10 Hz) and `out/<id>.json` (events: tacks, jibes with start/end times, crash jibes, irons, reef changes, lap and leg times).
2. **Render run** (windowed, real GPU on the Mac; in a cloud session use `xvfb-run` with `VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json`): `godot --path . res://tests/quality/scenario_runner.tscn -- --scenario=<id> --mode=render --fixed-fps 30`. For each still, the runner fast-forwards by calling `sim_step` repeatedly inside one frame until 3 s before the still's time, then renders normally for 3 s (so motion blur-free but settled visuals), places the named camera and saves `out/<id>/<name>.png` (1280 × 800, Steam Deck graphics preset once ticket 52 exists). For the clip it fast-forwards to `clip_start_s` and saves 600 frames as `out/<id>/clip/0001.png …`. Camera presets: `chase` (default rig), `chase_low` (pitch 0.1), `top_down` (pitch 1.3, 80 m), `side` (90° off the bow, pitch 0.15, 25 m), `bow` (looking aft from 20 m ahead, pitch 0.2).
3. **Metrics** (`metrics.py`): compute each target's metric from the CSV/JSON (definitions below); mark pass/fail against `min`/`max`.
4. **Plots** (`plots.py`): speed and heel over time, polar overlay (boat speed vs TWA scatter on the `Polars` table curves for the scenario's TWS), track (x, z with marks), PNGs in `out/<id>/plots/`.
5. **Image checks** (`image_checks.py`, on every still and clip frame): no black or white frames (mean luminance under 0.03 or over 0.97 fails); horizon row (strongest vertical luminance gradient in the centre 200 columns) inside the band given per camera (chase: y 120–420; chase_low: 250–500; top_down: none); z-fighting: for each still, also render one extra frame with `Clock.paused = true` and compare the two: more than 0.5% of pixels changing by over 8/255 fails; sky brightness per time of day band (when ticket 14 adds `light` targets).
6. **Judge** (`judge.py`): one Claude Code headless call per scenario: `claude -p <prompt> --model claude-sonnet-5-5 --output-format json --allowedTools Read --max-turns 40` run from the project root with `subprocess.run` (timeout 600 s) and an environment copied from the current one with `ANTHROPIC_API_KEY` removed, so the CLI always uses Yoeun's Claude login. The prompt lists the absolute paths of the stills, up to 16 clip frames sampled evenly (about 1 per 1.25 s), the plots and the reference images for the scenario's rubric lines (max 3 per line), tells Claude to open every listed image with the Read tool before scoring, and includes the metric table and the rubric lines for the scenario's tickets from `rubric.md` as text. The prompt asks for strict JSON as the final answer: `{"lines": [{"line": "Water", "score": 1-5, "reason": "one sentence", "frame": "file name"}]}`. Scores: 3 = acceptable, 4 = good, 5 = matches the reference. Parse the CLI's JSON output, take its `result` text, and extract the first `{...}` JSON object from it. Retry once on invalid JSON or a non-zero exit. The model comes from `quality_targets.tres` (`judge_model`). Print the call's duration and, if the CLI output includes them, `total_cost_usd` and usage. Never import or require the `anthropic` Python SDK.
7. **Baseline** (`baseline.py`): compare with `tests/quality/baseline/<id>/metrics.json` and `scores.json`: a metric that moved by more than its `tolerance`, or a rubric line that dropped a point, is flagged as a regression even if still in range.
8. **Report** (`report.py`): `out/report.html`, one section per scenario: stills, an animated preview of the clip (a GIF made from every 3rd frame, 640 px wide), plots, metric table (value, range, pass/fail, baseline, delta), judge scores with reasons and the frame, regressions in red; a summary table at the top with the gate result per ticket.

**Gate** (exit 1 if any): a behaviour target fails; an image check fails; any rubric line scores under 3; the average rubric score of a ticket is under 4; a regression is flagged and the run was not accepted with `--accept`.

**Baseline and human loop** (Yoeun is a solo developer; no PRs): when the gate passes on a ticket branch, the builder runs `tools/quality.sh --accept` before the squash merge, so the merge updates the baseline. Yoeun reviews the merged reports at the end of each milestone; a report Yoeun rejects means rolling that baseline back (git revert of the baseline files) and a fix ticket. A rubric line Yoeun disagrees with becomes a new line in `rubric.md` or a tighter target in `quality_targets.tres`, so the loop learns Yoeun's taste.

**Fix loop** (the builder, when the gate fails): read the failed metrics and judge reasons in the report, change the named tuning knobs (`.tres`) or the code, re-run; up to 5 rounds, then write a `## Blocked` note in the ticket and stop (README workflow step 6).

**First scenarios** (`tests/quality/scenarios/`):

| id | requires | tickets | What it does | Stills / clip |
| --- | --- | --- | --- | --- |
| triangle_06, _12, _18, _23 | 12 | 03, 04, 08 | ticket 12's triangle course | chase on the beat (lap 1, 300 s), side on the reach, top_down on leg 3; clip around the M3 jibe |
| tack_jibe | 12 | 04, 05 | 12 kn: close-hauled 120 s, tack (rudder 25°), 90 s, bear away to TWA 150, 60 s, jibe, 60 s; then sheets fully eased and steer TWA 35° (luffing) to measure coasting from about 6 kn | chase during the tack, bow during the jibe; clip of the tack |
| standstill | 12 | 04 | 12 kn, beam reach from rest, auto trim, 120 s | chase at 10 s and 60 s |
| trim_sweep | 12 | 05 | 12 kn TWA 60°: trimmed (AoA 15°) 60 s, over-trimmed (AoA 30°) 60 s, under-trimmed (AoA 0°) 60 s | side on each phase |
| turning_circle | 12 | 06 | no wind, sails down: full ahead 40 s, rudder 35° 60 s, straighten, at 5 kn full astern until stopped | top_down in the turn |
| flat_calm | 12 | 02, 04 | no wind, sea_scale 0.15; at 10 s set heel 10° and release; at 40 s set pitch impulse | chase_low; clip of the roll |
| weather_cycle | 13 | 02, 13 | sunny → partly cloudy → cloudy → rain → stormy → hurricane → sunny, 10 min each | chase at the end of each kind |
| day_24h | 14 | 14, 15 | 24 game hours at day_rate 12 | chase at 06:00, 09:00, 12:00, 17:30, 18:15, 21:00, 03:00 |
| squall_pass | 17 | 17 | Rain, a squall placed 2 km upwind | chase before and in the squall |
| harbor_visit | 18 | 18 | 12 kn, auto-sail from 600 m off toward a HARBOR island at the origin (ticket 18 section 8); rubrics Overall and Water against the PoC island references | chase and bow at 400 m, 150 m and at the T-head |
| wake_spray | 27 | 27 | ticket 27 section 8: flat calm at 6 kn; 20 kn wind with Hs ~1.5 m on a beat; a night still. Rubrics "Wake and spray" and "Boat details" | side and top_down of the wake; side of the spray, clip `spray_bow` 10 s; night still |
| birds | 28 | 28 | ticket 28 section 8: 10:00 sunny, islands from the region (Palm Cay and a booby cay), boat sailing within 2 km of land; rubrics "Wildlife" and "Overall" | chase at Palm Cay's dock, a booby cay from 200 m; clip `followers` 15 s over the stern |
| region_tour | 54 | 54, 02 | ticket 54 section 8: auto-sail route Port Calder → Palm Cay → Blue Lagoon pass → Saltwind; rubrics "Water" (shallow colours read as sand and reef, the sea floor visible through shallow water and matching the chart, lagoon calm) and "Overall" | chase stills at each stop, top_down over Blue Lagoon |
| first_person | 33 | 33 | ticket 33 section 8: 12 kn TWS close-hauled from the helm (`CameraRig.set_view_mode(FIRST_PERSON)`), jib under-trimmed (sheet eased 15° past best), correctly trimmed, over-trimmed (sheet 10° too tight), 20 s each; R3 hold through `FirstPersonRig.look_at_telltales()`; rubrics "First person" and "Overall"; the judge classifies the three unlabeled R3 stills (all three must be right) | `fp_under`, `fp_right`, `fp_over` (R3 held), `fp_ahead` (default look); a new camera preset `first_person` = the rig itself |
| ocean_fft | 45 | 45, 02 | ticket 45 section 8: every water scenario above (flat_calm, weather_cycle, squall_pass, harbor_visit, wake_spray, and those of tickets 15, 54, 66 once they exist) run again with `SAILSIM_WAVES=fft`, scored next to the Gerstner run; no rubric line below its Gerstner score, "Water" ≥ 4 on the Stormy and Hurricane stills | the same stills as each source scenario |

**Behaviour targets** (`quality_targets.tres`; metric definitions in `metrics.py`):

| id | ticket | scenario | target |
| --- | --- | --- | --- |
| water_hs | 02 | weather_cycle | significant wave height (4 × std of `wave_h_m` over each kind's last 5 min) within ±25% of: 6 kn 0.2 m, 12 kn 0.6, 18 kn 1.2, 23 kn 2.0 (interpolate by the kind's TWS) |
| water_tp | 02 | weather_cycle | peak period from the wave height spectrum: 6 kn 2–3 s, 12 kn 3–4, 18 kn 4–5, 23 kn 5–6 |
| roll_period | 02/04 | flat_calm | roll natural period 3–5 s (zero crossings after the release) |
| pitch_period | 02/04 | flat_calm | pitch period 2–3 s after the impulse |
| bobbing | 02/04 | flat_calm | heave stays within ±0.1 m |
| gust_factor | 03 | triangle_12 | peak 3 s gust / 10 min mean 1.2–1.5 |
| gust_interval | 03 | triangle_12 | a gust every 30–120 s on average (gust = 3 s mean over 1.12 × the 10 min mean until under 1.05 ×) |
| wind_shift | 03 | triangle_12 | 60 s mean direction swings 5–15° within 1–3 min windows |
| polar_match | 04 | triangle_06/12/18 | mean boat speed per leg within ±10% of the polar at the leg's mean TWA |
| heel_upwind | 04 | triangle_12 + tack_jibe | close-hauled full sail: 8–14° at 10 kn (interpolate from 6/12 kn runs), 18–25° at 16 kn (from the 18 kn run before reef 1 goes in); never above 30° with correct reefing |
| accel | 04 | standstill | 90% of polar speed in 30–60 s |
| tack | 04 | tack_jibe | bow through the wind in 4–8 s; speed loss 20–40%; back to 90% in 15–30 s; heading change 85–100° |
| coast | 04 | tack_jibe | from 6 kn luffing: under 2 kn after 40–80 s |
| leeway_helm | 04 | triangle_12 | leeway close-hauled 3–6°; rudder 2–6° to hold course at 15° heel |
| trim_loss | 05 | trim_sweep | over- or under-trimmed by 15° loses 10–30% speed |
| flog | 05 | trim_sweep | luffing flag set within 0.5 s of AoA under 4° |
| motor_speed | 06 | turning_circle | 6 kn ± 0.3 at full in flat water |
| turn_circle | 06 | turning_circle | diameter 2–3 boat lengths (19.5–29.3 m) |
| motor_stop | 06 | turning_circle | stops from 5 kn within 3 boat lengths |
| weather_ramp | 13 | weather_cycle | each kind's wind, sea, rain and light reach target within the ramp time; no frame-to-frame change over 5% in sky brightness, fog density or rain rate |
| sun_times | 14 | day_24h | sunrise and sunset within 2 game minutes of the latitude formula; ambient light never fully black at night |
| grounding_events | 19 | triangle_06/12/18/23 | `grounding_events` in the scenario JSON (count of `Events.grounded`) == 0 |
| squall_front | 17 | squall_pass | TWS rises 8–15 kn and veers 10–30° within 30 s; auto-sail reefs before the front arrives |

Tolerances for regression flags: 5% of the range width for each metric.

**Rubric** (`tests/quality/rubric.md`, one line per heading; the judge scores each 1–5):

- **Water (02):** waves read as one coherent sea moving with the wind, not a repeating pattern; no visible tiling within 200 m; the hull sits in the water (no floating, no clipping deeper than the waterline); spray and wake follow the hull.
- **Wind (03, 22):** the sea's ripples, whitecaps and the flag agree with the wind direction and strength; gusts are visible as darker cat's-paws before they hit.
- **Boat motion (04):** heel, pitch and roll look weighty, not twitchy or floaty; the boat slows visibly in a tack; no jitter on the mast tip at rest.
- **Sails (05):** sails are on the leeward side, shaped by trim, swing across smoothly in a tack or jibe, flog when luffing, and look smaller after each reef.
- **Weather (13, 16, 17):** each kind is recognisable from one still (sunny, partly cloudy, cloudy, rain, stormy, hurricane); rain streaks and lightning read as weather, not noise; a squall is visible as a dark cell before it arrives.
- **Sky (14, 15):** sunsets and sunrises are vivid (warm horizon gradient, lit cloud undersides); night shows stars and moonlight and the boat is still readable; no banding in the sky gradient.
- **Wildlife (28, 29):** birds look like gulls and boobies in the low-poly style, flap and glide naturally, bank in turns, and never pop in or out within 300 m (28); marine life per ticket 29 section 8 (29).
- **First person (33):** the three jib states (under-trimmed, right, over-trimmed) can be told apart by the telltales alone; the cockpit and rig read clearly; the horizon tilt is comfortable. Tuning knobs if it fails: `FirstPersonRig.HELM_X` (eye offset to windward, line of sight past the mast), `FirstPersonRig.FOV`, `SailRig.THROUGH_CLOTH` (telltales seen through the jib).
- **Overall:** the still could pass as a screenshot from a polished low-poly game; nothing looks broken, placeholder or out of style.

A rubric line whose ticket isn't done yet is not scored (for example "spray and wake" until ticket 27): the prompt lists only the parts that exist, from a per-line list of `(text, ticket)` sub-clauses in `rubric.md`.

**Reference images** (`tests/quality/reference/`): start with `plans/issues/ref/hud_v3_sailing.png` and `hud_v3_motoring.png` (Overall), and renders from the proof of concept: `git worktree add /tmp/poc poc-final`, then run its island previews with `-- --shots=<dir>` (they save 1280 × 800 shots and quit) and copy 2–3 that show water and the low-poly style (Water, Overall). Each milestone's accepted baseline stills can be promoted to references when Yoeun approves the milestone.

**Retro gates:** after the loop works, run `tools/quality.sh --ticket` for every ticket already merged that has quality gates (at least 02, 03, 04, 05, 06, 08, 11, 12, 18, 27, 28, 33; check the README for others marked done) and fix failures (knobs first) in this ticket's branch, then `--accept`.

## 6. Steps

1. `Scenario` fields, `QualityTargets` + `.tres` with the table, scenario files, scripted input scripts (`tests/quality/scripts/tack_jibe.gd` etc., each a `func tick(world, t)` that drives `BoatControls`/`Motor` commands).
2. `scenario_runner` telemetry mode; `metrics.py` for the M1 targets; check against hand calculations on a short run.
3. Render mode with fast-forward, camera presets, stills and clip; `image_checks.py`.
4. `judge.py` with a dry-run mode that prints the prompt and image list without calling `claude`; then a real call on `standstill`.
5. `baseline.py`, `report.py`, `quality.sh` and its flags.
6. Reference images; retro gates for 02–06; `--accept`.

## 7. Tests

- `python3 -m pytest tools/quality/tests` (add `pytest` to requirements): metrics on synthetic CSVs (a sine roll at 4 s period → roll_period 4.0 ± 0.1; a tack trace with known times); image checks on synthetic images (all black fails, a gradient sky with a horizon at y 300 passes chase); judge JSON parsing (valid, invalid then valid on retry, invalid twice → error reported, gate fails); baseline regression flag on a metric moved by 6% of its range.
- `tools/quality.sh --no-judge standstill` runs end to end in under 3 minutes and writes the report.
- `tools/check.sh` also runs the pytest suite (add it as a step if `tools/quality/.venv` exists).

## 8. Quality gates

This ticket's own gate: `tools/quality.sh` passes for every M1 scenario (`triangle_*`, `tack_jibe`, `standstill`, `trim_sweep`, `turning_circle`, `flat_calm`), with the judge run at least once for real through `claude -p`.

## 9. Out of scope

- Weather, day and squall scenarios run once tickets 13, 14 and 17 are done (they're defined now with `requires_ticket`). Frame-time budget checks on the benchmark scene `tests/bench_stormy.tscn`: ticket 32. HUD screenshot overlap check at 100% and 150%: already a GUT test in ticket 11.

## 10. Done when

- [x] `tools/quality.sh` works with and without the `claude` CLI available, writes the report, and returns the gate result.
- [x] Retro gates for every already-merged ticket with quality gates pass and the baseline is accepted. (Under the revised gate of the Decisions below, after ticket 71's fixes; see Resolved.)
- [x] Every later ticket's "Quality gates" section can be run with `tools/quality.sh --ticket NN`.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#68 Automated quality loop". (Merged blocked; set done by ticket 71.)

## Notes from the build

- **Pieces.** `tools/quality.sh` sets up `tools/quality/.venv` (numpy, matplotlib, pillow, pytest), runs Godot `--import`, then `tools/quality/run.py`. Extra flags beyond section 4: `--only behaviour` (telemetry and metrics only, as ticket 19 asks), `--judge-dry-run` (prints each prompt and image list), `--reuse` (keeps the telemetry and renders already in `out/`, to iterate on metrics, checks or the judge). `scenario_runner.tscn -- --mode=describe` dumps every scenario, `quality_targets.tres` and a polar table to `out/` as JSON, so Python never parses `.tres`. Scenarios run when their `requires_ticket` is `done` or `doing` (a ticket's own gate runs while it is being built).
- **Scenario fields added** beyond section 4: `clip_at` / `clip_offset_s` (clip start from a telemetry marker), `clip_s`, `clip_camera`, `rubric` (explicit rubric lines; empty = lines whose tickets meet `tickets`, plus Overall), `judge_notes`, `classify` (still -> label the judge must name blind; first_person), `env` (ocean_fft's `SAILSIM_WAVES=fft`). Still dictionaries also take `at` (a marker) + `offset`, `settle_s`, `hud: false`. Camera presets add `first_person` and `first_person_telltales` (R3 held).
- **Markers.** The telemetry run writes named sim times (`tack_start`, `leg3_mid`, `d150`, ...) into `out/<id>.json`; the render run replays the same deterministic simulation (same seed, 1/60 s steps, script inputs before each step) and places stills at those markers. A still that starts before the current sim time restarts the run from t = 0. Scripts keep their own record of passed marks (`QualityScript.has_mark`), not the runner's, which already holds the telemetry run's.
- **Settle time.** Section 5 says 3 s; the wake is laid in `_process` and a fast-forward jump leaves it 3 s long (or joined to pre-jump points), so stills of a moving boat use `settle_s` 10-25 (default stays 3).
- **Z-fighting frame** is rendered with `Clock.paused` *and* the chase rig's `_process` off: the rig keeps easing toward its target otherwise and every edge "flickers" (0.8% of pixels on a plain chase still).
- **Horizon check** (deviation from section 5): the centre 200 columns hold the boat, its sails, its wake and the HUD's event message pills, which won over the sky / sea edge on 40% of chase frames. `image_checks.horizon_row` takes the per-row median over two 200-column strips either side of the centre (x 340-540 and 740-940) and the largest step between the 30 rows above and below. 244 of 245 chase frames then sit in the band.
- **chase_low** (pitch 0.1) looked *up* at `LOOK_HEIGHT` 3 m from about 1.5 m, putting the horizon at y 570 (band 250-500). `CameraRig._place` now never looks up: the look point drops to the camera's height. No effect at the default pitch.
- **Judge.** `claude -p` with `--allowedTools Read`, about 15-40 s and $0.10-0.30 per scenario. The judge sometimes repeats the line's text in `"line"`; the parser matches the name before the colon, and the prompt names the allowed values.
- **Targets measured like ticket 04's unit tests** (`tests/test_boat_physics.gd`): tack "bow through the wind" = helm over until TWA changes sign; loss on SOG; back to 90% counted from the end of the turn (heading within 5 deg of the new course); the scripted tack sails close-hauled at TWA 43 as test_tack does. `heel_upwind_16`: auto-sail reefs the 18 kn run 6 s in (reef1_kn 16), before any close-hauled sailing, so the metric fits heel = a + b TWS^2 over every full-sail close-hauled row (the 12 kn gusts reach 16-17 kn) and reads it at 16 kn.
- **harbor_visit** uses Palm Cay: Port Calder at the origin is type MARINA (ticket 66), not HARBOR. Auto-sail cannot finish a dock approach before ticket 23 (it circles about 120 m off the T-head), so at 150 m the script drops the sails and motors in to the approach point. **region_tour** sails deep-water waypoints with the wind from 220 deg so every leg is a reach or a run; **birds** teleports the boat from Palm Cay's dock to Little Cay and motors along its shore.
- **F-key / engine report (67).** Not reproducible: synthetic F2-F5 `InputEventKey`s with only `keycode`, only `physical_keycode`, only `key_label`, or none set match no InputMap action, and the motor stayed OFF for 6 s in the play scene after F3/F5 presses. Every action key is bound by `physical_keycode` and `InputEventKey.action_match` compares that field only. The only other callers of `Motor.cmd_toggle` are auto-sail (`_engine_on`: irons recovery, hoisting, raising and approaching the anchor) and the M key, so the "Starting" was most likely auto-sail. The runner now forces `Clock.paused = false` before every step, because a paused World (pause menu, lost controller, help overlay) hung one render run.
- **Tuning and fixes made in the fix rounds.** `BoatConfig.main_ce_x_m` -1.4 -> -2.1 (weather helm at 15 deg heel was 1.1 deg, now 2.8; the 12 kn upwind legs went from -12% to -9% of the polar; every GUT test still passes). `ocean.gdshader`: the hard 25% white crest cut became a soft 0-14% lift, and ROUGHNESS 0.08 / SPECULAR 0.5 -> 0.4 / 0.3 (the judge flagged "pasted-on decal" crests and "blown-out white triangles"; both complaints are gone). `wake.gdshader`: `edge_soft` 0.08 -> 0.2, opacity 0.9 -> 0.75. Tried and reverted: `added_mass_surge` 0.9-1.3 (standstill 30 s, tack loss down, but test_tack's recovery goes to 31 s), `windage_front_m2` 3-4 (tack loss 35%, coast 30 s, but test_irons, test_anchor and the backed-jib test fail), `gz_scale` 0.74-0.76 and `AutoConfig.reef2_kn` 21 (heel_max under 30, but triangle_18 then misses its lap time).
- **Baseline accepted** (`tools/quality.sh --accept`, 640 px JPEG stills, metrics and scores) from the last run of each scenario although the gate fails, so later tickets compare against something; Yoeun's milestone review decides whether it stands.

## Blocked

`tools/quality.sh` works end to end (with and without the `claude` CLI, `--ticket NN`, `--accept`, the report; the pytest suite runs in `tools/check.sh`), but the gate does not pass after the fix rounds (round 1 = the full run, rounds 2-3 on triangle_12, wake_spray, standstill). What fails, per scenario (last run, judge model claude-sonnet-5-5):

| scenario | behaviour targets failing | image checks | judge (min 3 per line, ticket average 4) |
| --- | --- | --- | --- |
| triangle_06 (known issue) | polar_match_06 -38% | 1207/1207 | Water 2, Wind 3, Boat motion 3, Overall 3 |
| triangle_12 | none (8/8) | 1204/1207 (3 clip frames: horizon) | Water 2, Wind 3, Boat motion 3, Overall 2 |
| triangle_18 | polar_match_18 +11.5%, heel_max 32 deg | 1207/1207 | Water 2, Wind 3, Boat motion 3, Overall 3 |
| triangle_23 (known issue) | none measured (stalls in irons at 18 min, so no reach / leg 3 / jibe shots) | 3/3 | Water 3, Wind 2, Boat motion 2, Overall 3 |
| tack_jibe | tack_heading 82 deg, coast 23 s | 1205/1205 | Water 3, Boat motion 3, Sails 3, Overall 3 |
| standstill | accel 27.8 s | 6/6 | Water 3, Boat motion 3, Overall 3 |
| trim_sweep | trim_loss_under 86% | 6/6 | Sails 3, Overall 3 |
| turning_circle | none (3/3) | 2/2 | Overall 3 |
| flat_calm | none (3/3) | 1206/1206 | Water 3, Boat motion 4, Overall 3 |
| harbor_visit (18) | - | 15/15 | Water 3, Overall 4 |
| wake_spray (27) | - | 309/309 | Wake and spray 2, Boat details 3, Overall 3 |
| birds (28) | - | 906/906 | Wildlife 2, Overall 3 |
| first_person (33) | - | 8/8 | First person 2, Overall 3; classification 3/3 right |
| region_tour (54) | - | 14/14 | Water 3, Overall 3 |

Passing everywhere: gust_factor 1.26, gust_interval 41 s, wind_shift 5.9 deg, polar_match_12, heel_upwind_10 9.4, heel_upwind_16 18.8, leeway 4.4, helm 2.8, tack_turn 4.7 s, tack_loss 39%, tack_recover 29 s, trim_loss_over 22%, flog 0 s, motor_speed 5.9 kn, turn_circle 19.7 m, motor_stop 22 m, roll_period 4.6 s, pitch_period 2.1 s, bobbing 0.07 m, grounding_events 0 on all four courses.

Why they need more than knobs (for the planning thread to turn into fix tickets):

- **Rubric averages** are 2-3 almost everywhere; no ticket reaches 4. The judge's repeated reasons: the wake is a blotchy, posterized ribbon that wave facets cut into chunks (27); an aliased, shimmering band of far ocean at the horizon (02); dithered shadow and sail edges; the flag is a stiff block and the Windex too small to read the wind (05/27); spray at 20 kn is a few square specks (27); birds are a few dots, followers did not show over the stern in the clip (28); the first-person telltale view is a washed-out sail filling the screen with tiny telltales (33). These are art passes on tickets 02, 27, 28, 33, not knob changes.
- **trim_loss_under** vs **coast** contradict each other in the current sail model: under-trimming by 15 deg from AoA 15 puts the boom at AoA 0, where `SailCoeffs` gives C_L = 0 (the boat nearly stops, 86% loss), and a fully eased sheet also weathervanes the boom to AoA 0. A 10-30% loss needs lift at AoA 0, which would keep the "luffing" boat sailing in the coast test. Fix: model camber (a negative zero-lift angle) so a sheeted sail at AoA 0 still draws and a free sail feathers to zero lift: a ticket 05 change.
- **coast** (12 kn, TWA 35, sheets eased) stops in 23 s: windage (5 m^2 front) and flogging-sail drag at 15 kn apparent take about 400 N. Ticket 04's own test_coasting (8 kn, TWA 45) passes; at 12 kn only an unphysical added mass or windage below test_irons' needs gets 40 s. Either the target is meant for lighter air (then 68's tack_jibe should coast in 8 kn), or windage needs another look with test_irons and test_anchor.
- **tack_heading** 82 deg: the polar's best beat angle at 12 kn is 42 deg (`Polars.BEAT_TWA`) and the scenario sails 43 deg as test_tack does, so the heading change is 2 x 43 minus the wind's shifts = 82-86. 85-100 needs beat angles of 43-50 deg in `Polars` (and test_tack passes at 86 only because its wind is steady). The polar or the target needs a decision.
- **accel** 27.8 s: test_standstill (steady wind) gives 34 s; the scenario's partly-cloudy gusts speed it up. `added_mass_surge` 0.9 fixes it but breaks test_tack's recovery time.
- **triangle_18**: heel_max 32 deg and polar_match_18 +11.5% move with every knob change by +-1.5 (gust timing); more reefing (reef2_kn 21) makes the boat miss its lap time. Needs auto-sail reef/ease rules for gusts (ticket 08).
- **triangle_06 / triangle_23** stay known issues as ticket 12 described (light-air speed -38%; the storm beat stalls in irons).

## Decisions (Yoeun, 2026-12-05)

How the Blocked items are resolved; ticket 71 carries them out and sets this ticket `done` when the revised gate passes.

- **tack_heading:** widen the polar's beat angle (~45° at 12 kn) so tacks turn ~90°. Target unchanged.
- **coast:** measure coasting at 8 kn true wind (matches 04's `test_coasting`). No windage change.
- **trim_loss_under:** add sail camber (negative zero-lift angle) to `SailCoeffs`. Target unchanged.
- **accel:** run the standstill scenario in steady wind, as `test_standstill` does. (Orchestrator's call, same reasoning as coast; Yoeun may overrule.)
- **triangle_18:** auto-sail gust rules (ease, then reef). Targets unchanged.
- **Revised gate for this ticket (until 72–75 are done):** every behaviour target passes except the known issues triangle_06/23; every image check passes; every rubric line scores at least 3 **except** the lines owned by the art passes, which are deferred: Water (72), Wake and spray and Boat details (73), Wildlife (74), First person (75). The per-ticket average-4 rule is not applied here; each art ticket enforces average 4 for its own lines. Once 72–75 are done, the full gate in §5 applies again.

## Resolved (ticket 71, 2026-12-05)

Ticket 71 (`71-quality-physics-fixes.md`) carried out the Decisions above and this ticket is now `done`. `tools/quality.sh` (every scenario whose ticket is done, judge claude-sonnet-5-5) passes the revised gate; the new baseline is accepted.

- Behaviour targets, all passing: accel 32.7 s, tack_turn 4.6 s, tack_loss 38%, tack_recover 20 s, tack_heading 86°, coast 42.5 s, trim_loss_over 24%, trim_loss_under 22%, flog 0 s, polar_match_12 −8.5%, polar_match_18 −3.5%, heel_upwind_10 9.9°, heel_upwind_16 19.9°, heel_max 28.7°, leeway 3.9°, helm 2.6°, the wind, motor and flat-calm targets as before, grounding 0. Known issues: triangle_06 polar_match −31.6% (was −38%); triangle_23 still stalls in irons.
- Image checks: all pass. Rubric (min 3 on every line not deferred): passes; deferred lines scoring 2 are Water (triangle_18, ticket 72), Wake and spray (73), Wildlife (74), First person (75).
- Changes to this ticket's loop: the `coast` target runs in its own `coast` scenario (8 kn steady, TWA 45, calm sea, as test_coasting) instead of tack_jibe's coast phase, which is gone (tack_jibe ends after the jibe and sails close-hauled at the polar's best angle, 45° at 12 kn); `standstill` runs in steady wind. `QualityTargets.deferred_lines` and `average_rule_after` hold the revised gate: an art-pass line gates once its ticket (72–75) is done, and the ticket-average-4 rule once all four are done (`run.decide`, tests in `tools/quality/tests/test_gate.py`). A `known_issue` scenario's skipped shots and low rubric lines are reported as known, not gating (triangle_23's shots after the stall and its "Boat motion" 2 while in irons).
- Baseline regressions against the previous (failing) baseline were the intended moves above and were accepted with `--accept`.
