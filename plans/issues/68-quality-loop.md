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

- [ ] `tools/quality.sh` works with and without the `claude` CLI available, writes the report, and returns the gate result.
- [ ] Retro gates for every already-merged ticket with quality gates pass and the baseline is accepted.
- [ ] Every later ticket's "Quality gates" section can be run with `tools/quality.sh --ticket NN`.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#68 Automated quality loop".
