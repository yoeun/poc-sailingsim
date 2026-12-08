# 81 Faster check: parallel runs and a changed-files mode

Milestone: M1 Core sailing (tooling) · Status: see README

## 1. Goal

Yoeun (2026-12-06): "can we make check.sh run faster? can we break up the tests and be smarter about what to run?" `tools/check.sh` runs everything one after another and takes over 15 minutes, which slows every ticket. Make the full check run its pieces in parallel, and add a changed-files mode for use while working on a ticket. The full check stays the gate before every merge (README step 5) and must catch everything it catches today.

Measured on main at 922f87f (2026-12-07, M-series Mac, 12 cores, one process at a time):

| Piece | Time |
|---|---|
| `tests/triangle.tscn --ci`, all four conditions in one process | 601 s: triangle_06 281 s, triangle_12 162 s, triangle_18 155 s, triangle_23 2 s |
| GUT, each test file in its own Godot process (sum) | 260 s: test_autopilot 89 s, test_triangle 36 s, test_waves_backends 25 s, test_boat_physics 20 s; the other 37 files 2-6 s each, mostly Godot start-up |
| gdformat, gdlint, pytest | seconds |

triangle_06 (light air) is a known, non-gating failure (`known_issue` set) yet costs almost half the triangle time.

## 2. Depends on

- 01 (check script), 12 (triangle course runner), 68 (pytest step). All done.

## 3. Files

- `tools/check.sh` (rewrite of the run order; keep its exit codes and the `CHECK PASSED` / `CHECK FAILED: ...` last lines)
- `tests/triangle.gd` (`--ci` with one condition)
- New: `tools/check_map.txt` (or a section in check.sh) for the changed-files rules, `tools/tests/` shell or pytest tests for the selection logic if useful
- `plans/issues/README.md` step 5: document `--changed` for work in progress and that the full check is still required before the merge

## 4. Interfaces

- `tools/check.sh`: full check, parallel. Exit 0 and last line `CHECK PASSED`, or exit 1 and last line `CHECK FAILED: <which job>`.
- `tools/check.sh --changed [BASE]`: BASE defaults to `main`; runs only what the branch's changes (committed since `git merge-base BASE HEAD`, plus uncommitted and untracked files) can affect. Last line `CHECK PASSED (changed only)` so it is never mistaken for the full gate.
- `tools/check.sh --jobs N` and env `CHECK_JOBS`: maximum parallel Godot processes. Default: half the cores, at most 6, so a game window or another session keeps some CPU.
- `tests/triangle.tscn -- --ci --condition=NN`: runs one condition and prints the same summary/FAIL/KNOWN ISSUE lines and a final `TRIANGLE PASSED` / `TRIANGLE FAILED`. `--ci` alone still runs all four (unchanged behaviour).

## 5. Behaviour

**Full check (default)**
- Run `godot --headless --import` once first, then everything else in parallel (up to `--jobs` Godot processes; gdformat, gdlint and pytest alongside): each triangle condition as its own process, the smoke scene, and the GUT tests split into shards.
- GUT shards: test_autopilot alone; the other heavy files (test_triangle, test_waves_backends, test_boat_physics) spread across shards; the light files grouped so each shard runs roughly the same time. Use GUT's `-gtest` (comma list of script paths) or an equivalent; a new test file must be picked up automatically (default shard), never silently left out. Print a warning when a file is in no shard list.
- Start the longest jobs first (triangle_06, test_autopilot, triangle_12, triangle_18).
- Each job writes its own log under `tests/out/check/` (gitignored). On success print one line per job with its time; on failure print the failing job's full log, then the `CHECK FAILED` line. Keep every failure rule of today's script: GUT exit code, `SCRIPT ERROR` / `Parse Error` in any output, the triangle `PASSED` line, and the accepted `recursive_mutex lock failed` abort on exit only after a PASSED line.
- Same verdicts as the serial run: known-issue conditions stay non-gating; a known-issue condition that now passes still prints its `NOTE ... clear its known_issue`.
- Target: the full check finishes in about the time of its longest job (≈ 5 min, triangle_06) on a quiet machine.

**Changed-files mode (`--changed`)**
- gdformat and gdlint only the changed `.gd` files (skip deleted files).
- GUT: run a test file when it changed, or when it refers to a changed script (by `class_name`, autoload name or `res://` path; a simple grep is fine), or when a rule in `check_map.txt` maps a changed path to it.
- Triangle races: run only when a changed path matches the sailing rules (at least `boat/`, `sim/`, `autoload/`, `world/world.gd`, `tests/triangle*`, `tests/quality/scenarios/triangle_*`, and the boat, sail, wind, water, motor and autopilot `.tres` files in `data/`). Skip the known-issue conditions (06, 23) in this mode; the full check still runs them.
- Changes to `project.godot`, `addons/`, `tools/check.sh` or `.gutconfig.json` fall back to the full check.
- No changes: print what was skipped and pass.
- Print which tests and races were selected and why (one line each).

## 6. Steps

1. Add `--condition=NN` to the triangle `--ci` mode; check one condition gives the same summary line as in the full `--ci` run.
2. Rewrite `tools/check.sh` with parallel jobs, per-job logs and the summary.
3. Add `--changed` with the selection rules.
4. Time the full check (quiet machine, default jobs) and a `--changed` run for a HUD-only change and for a boat-physics change; write the numbers in the ticket's Notes.
5. Prove failures still fail: temporarily break one GUT assertion, one triangle gate (e.g. a polar limit in a temp copy of a scenario) and one lint rule; each must end in `CHECK FAILED`. Revert.
6. Update README step 5.

## 7. Tests

- The full check passes on main with the same verdicts as the serial script (same tests run: compare the GUT totals of passed/failed/pending tests).
- The step 5 failure drills.
- Selection logic: a few cases (HUD file, boat physics file, a test file, project.godot) select what section 5 says.

## 8. Quality gates

None (no game code changes). Do not run `tools/quality.sh`.

## 9. Out of scope

- Making individual tests faster (e.g. shorter triangle laps, lighter autopilot tests): may be a later ticket once these numbers are in.
- `tools/quality.sh` speed.
- CI services: everything stays local (README step 10).

## 10. Done when

- [x] Full check runs in parallel, catches everything the serial check caught, and its time is written in the Notes.
- [x] `--changed` selects as section 5 says; example timings in the Notes.
- [x] `tools/check.sh` prints `CHECK PASSED`; README step 5 updated; status done; squash-merged as "#81 Faster check: parallel runs and a changed-files mode".

## Notes

Built 2026-12-07 on the M-series Mac (12 cores, default 6 Godot jobs).

- Full check: **286 s** wall clock (319 s for the final run with the solo shard, on a busy machine) (was ≈ 860 s serial: 601 s triangle + 260 s GUT, plus lint). Job times: triangle_06 282 s, triangle_12 166 s, triangle_18 158 s, gut_autopilot 86 s, gut_physics 71 s, gut_triangle 55 s, gut_misc 8 s, triangle_23 3 s, gdformat/gdlint 5 s, selection tests 6 s. The longest job (triangle_06, a known issue) sets the time.
- Same verdicts as the serial run: GUT 41 scripts, 359 tests, 359 passing, 86181 asserts in both (serial GUT alone took 212 s); triangle_12 and 18 pass, 06 and 23 fail as known issues. Ticket 80's `tests/test_world_start.gd` passes.
- `--changed HEAD` timings: no changes 0 s; a HUD-only change (`ui/hud/hud.gd`) 23 s (≈ 17 s of it the Godot import, 5 test files in 3 shards); a boat-physics change (`sim/boat_physics.gd`) 165 s (11 test files plus triangle_12 and 18; 06 and 23 skipped as known issues).
- Failure drills, each ending in `CHECK FAILED` and reverted: a gdformat break (`gdformat: exit code 1`, other jobs killed), a broken assertion in test_clock (`gut_triangle: GUT exit code 1`), a triangle gate (REEF1_SHARE 1.01 in triangle_run.gd: `triangle_18: did not pass`; with LEG_SPEED_TOL 0.01 the GUT test_triangle shard caught it first).
- The check stops at the first failing job, prints its log and kills the rest.
- Wall-clock asserts: the second full run failed `test_seabed_real` ("SeabedMesh built in under 2 s": 3198 ms under parallel load with other programs busy; 1742 ms serially, already close to the limit). `test_seabed_real` and `test_birds` (birds step under 0.5 ms) now run in a `solo` GUT shard, alone after every other job (≈ +10 s). The 2 s limit itself is unchanged and tight; a later ticket may want to look at it.
- `--changed` diffs against `git merge-base BASE HEAD`; on a branch that touches `tools/check.sh` (like this one) it falls back to the full check, so use `--changed HEAD` to check only uncommitted work.
- `tests/test_triangle.gd` (GUT) and the triangle_12 process both write `tests/quality/out/triangle_12.{csv,json}` at the same time in the full check; only those artifacts can be garbled, not the verdicts. `tools/quality.sh` writes its own.
- `tools/check.sh --explain PATH...` prints the selection for given paths; `tools/tests/test_check_select.sh` (run by the full check) covers the HUD, physics, config, test-file, project.godot/addons/check, pytest, scenario and docs cases.
