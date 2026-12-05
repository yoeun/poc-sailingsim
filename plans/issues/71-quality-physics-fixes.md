# 71 Fix: boat physics and auto-sail to pass the 68 behaviour targets

Milestone: M1 Core sailing (bug fix) · Status: see README

## 1. Goal

Ticket 68's quality loop works, but its behaviour targets fail (see `68-quality-loop.md`, `## Blocked`). Yoeun decided how to resolve each one (2026-12-05). Make the changes below, re-run the 68 gate as revised in 68's `## Decisions` section, and when it passes set 68's status to `done` as well as this ticket's.

## 2. Depends on

- 04, 05, 08, 12, 67 (all done). 68 is merged but `blocked`; this ticket unblocks it.

## 3. Files

- `sim/polars.gd` (beat angles), `sim/sail_coeffs.gd` (camber), `data/boat_config.tres` / `sim/boat_config.gd` (new knobs only if needed)
- `boat/autopilot.gd` is at ~1184/1200 lint lines: put new auto-sail rules in a separate file (e.g. `boat/auto_gust.gd`), `sim/auto_config.gd`, `data/auto_config.tres`
- `tests/quality/scenarios/` (tack_jibe coast phase, standstill), `tests/quality/targets` / `QualityTargets` if a target's conditions change
- Existing tests that move: `tests/test_boat_physics.gd`, `tests/test_controls.gd`, `tests/test_autopilot.gd`, `tests/test_triangle.gd`
- `plans/issues/68-quality-loop.md` (status, notes), `plans/issues/04-boat-physics.md`, `05-sail-handling.md`, `08-auto-sail.md` (note the changed rules in their Notes)

## 4. Interfaces

None new beyond config knobs. Any new number is a config export with its value in the `.tres`.

## 5. Behaviour

Each item names the failing 68 target and Yoeun's decision.

1. **tack_heading (82°, target 85–100°): widen the polar's beat angle.** Set the best beat TWA in `Polars` to about 45° at 12 kn (scale the other wind speeds to match a 32 ft cruiser: wider in light air, about 43° in 16–20 kn). The tack then turns about 90°. Re-check polar_match and the triangle lap times; auto-sail beats at the new angle.
2. **coast (23 s, target 40–80 s): run the coast measurement at 8 kn.** The target is a light-air figure, matching ticket 04's `test_coasting` (8 kn, TWA 45°). Change the tack_jibe scenario's coasting phase (or split it into its own `coast` scenario) to 8 kn true wind. No windage or drag change.
3. **trim_loss_under (86%, target 10–30%): add sail camber.** Model a negative zero-lift angle in `SailCoeffs` so a sheeted, cambered sail at AoA 0 still makes lift, while a sail that is free to weathervane (sheet fully eased, flogging) feathers to zero lift. Coasting with sheets eased must still lose drive (item 2's target). Re-tune `sail_lift_scale` if polar_match moves.
4. **accel (27.8 s, target 30–60 s):** the standstill scenario's gusts make it too quick; `test_standstill` in steady wind gives 34 s. Run the standstill scenario in steady wind (gustiness 0), as the unit test does. Do not change `added_mass_surge` (0.9 breaks tack recovery).
5. **triangle_18 (heel_max 32°, polar_match +11.5%):** add auto-sail gust rules: when a gust lifts heel past a threshold, ease the main (and the traveller if modelled) first, then reef if the gust lasts, then recover. Knobs in `AutoConfig`. Keep `reef2_kn` at 23 (21 makes the lap time miss).
6. **triangle_06 / triangle_23** stay `known_issue`; do not try to fix them here.

## 6. Steps

1. Items 3, 1, 4, 2, 5 in that order (camber first, since it moves every speed). 2. Re-run the unit tests and re-tune until they pass without weakening any. 3. `tools/quality.sh` on triangle_12, triangle_18, tack_jibe, standstill, trim_sweep, turning_circle, flat_calm. 4. Full `tools/quality.sh`, then `--accept` the new baseline.

## 7. Tests

- Every existing GUT test still passes at its current tolerance.
- New: `test_sail_coeffs` checks C_L > 0 at AoA 0 for a sheeted sail and C_L → 0 for a free (weathervaning) sail.
- New: an auto-sail gust test: a 25% gust at 18 kn on a beat keeps heel ≤ 28° and the main eases within 2 s.

## 8. Quality gates

`tools/quality.sh` under 68's revised gate (68 `## Decisions`): every behaviour target passes except the two known issues, every image check passes, and every rubric line not deferred to 72–75 scores at least 3. The average-4 rule is not applied here.

## 9. Out of scope

- Visual art passes (72 water/horizon, 73 wake/spray/flag, 74 birds, 75 first person).
- Light-air speed (triangle_06) and the storm beat (triangle_23).

## 10. Done when

- [x] Items 1–5 done; unit tests pass; the 68 gate passes as revised.
- [x] New baseline accepted; 68's status set to `done` with a note pointing here.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#71 Fix physics and auto-sail for quality targets".

## Notes from the build

- **Camber** (item 3): `SailCoeffs.cl_cd(alpha, cl_max, camber_deg)` with `BoatConfig.sail_camber_deg` 9 and `sail_camber_fade_deg` 5 (ticket 05's notes have the model). A linear remap (camber added at every AoA under 20°) raised the trimmed speed so much that over-trim loss went to 30-32%; the quadratic fade keeps AoA 15 almost unchanged. `sail_lift_scale` 1.1 -> 1.09 (test_speed_cap was 7.603 kn). trim_sweep: over 24%, under 22%.
- **Beat angles** (item 1): `Polars.BEAT_TWA` 50/48/46/45/43/43 at 6/8/10/12/16/20 kn. `test_polars` table points moved with the table (52° at 12 kn is now 5.93 kn; half the beat speed at 37.5°), plus asserts on the new best angles. tack_jibe sails `best_upwind_twa()` (45°): heading change 86°. `test_tack` still sails 43° and passes unchanged.
- **Standstill** (item 4): steady wind in `scripts/standstill.gd`: 32.7 s.
- **Coast** (item 2): in tack_jibe at 8 kn the coast took 36-39 s, against 44.6 s for test_coasting: the 12 kn reach before it ends at 6.3 kn, and the 8 kn sea's orbital flow costs about 6 s. It is now its own `coast` scenario matching test_coasting (8 kn steady, TWA 45, from 6.3 kn, calm sea at `sea_scale_min`): 42.5 s. The `coast` target's scenario changed to `coast` in `quality_targets.tres`.
- **Gust rules** (item 5): `boat/auto_gust.gd` + `AutoConfig.gust_*` (ticket 08's notes). triangle_18: heel_max 28.7°, polar_match_18 −3.5%; `test_gust_ease` (25% gust at 18 kn): main eased in 1.1 s, max heel 25.8°.
- **Revised gate** in `run.decide`: `QualityTargets.deferred_lines` / `average_rule_after`, and known-issue scenarios' skipped shots and rubric lines reported as known (see 68's Resolved). One judge call returned invalid JSON (turning_circle) and passed on a `--reuse` re-run.
- Judge scores of the gating run, lowest per scenario: 3 everywhere except Boat motion 4 on coast, flat_calm and tack_jibe, harbor_visit 4/4; deferred: Water 2 (triangle_18), Wake and spray 2, Wildlife 2, First person 2.
