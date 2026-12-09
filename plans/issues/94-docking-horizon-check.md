# 94 Fix: docking scenario fails the horizon image check

Milestone: M4 Cargo loop (quality loop fix) · Status: see README

## 1. Goal

Manual docking (58, build notes) re-ran the Cruise `docking` scenario after a fender change: the judge scored 4/4/4, but **563 horizon image checks failed** on its clip frames. When automatic docking (23) merged, `docking` passed every image check. Something between 23 and 58 broke it: candidates are the settings screen's High preset (52: SSAO on, sun shadow map 4096 -> 2048, real nav-light sources on the Mac's first launch), the marina town and marks (66: breakwater, townhouses, freighter on the horizon line), AI traffic (36: boats crossing the horizon), or the check itself not suiting a harbour scene where the horizon is hidden behind land and buildings. Find the cause and fix the right thing.

## 2. Depends on

- 23, 52, 58, 66, 68. All done.

## 3. Files

- `tools/quality/` horizon image check, `tests/quality/scenarios/docking.tres` (and any other harbour scenario that fails the same way)
- Whatever the cause turns out to be (preset values in `autoload/settings.gd`, harbour scene, scenario camera)

## 4. Interfaces

None new.

## 5. Behaviour

- Bisect on scratch worktrees (merge commits #23 ... #58): run `tools/quality.sh docking --no-judge` on each and find the first commit where the horizon check fails.
- If the game changed (a real horizon artefact: banding, aliasing, a bright seam), fix the game.
- If the check is wrong for harbour shots (no visible sea horizon), make the check skip frames where the horizon is occluded (e.g. less than a set fraction of the frame width shows sea at the horizon line), not lower its threshold for everyone. triangle_12's margin (~1.04x) must not change.
- Quality scenarios should run with a fixed graphics preset so a settings default cannot change their pictures: pin the preset the baselines were made with (state which) in the scenario runner.

## 6. Steps

1. Reproduce on main. 2. Bisect. 3. Fix game or check. 4. Pin the preset. 5. Re-run docking, triangle_12, region_tour, islands_tour.

## 7. Tests

- Unit test for the occlusion rule if added (Python, `tools/quality/tests`).

## 8. Quality gates

`tools/quality.sh docking triangle_12 islands_tour`: every image check passes; scores do not drop. Never run `--accept`.

## 9. Out of scope

- Re-judging art. Baselines (Yoeun accepts).

## 10. Done when

- [ ] Cause found and written in the ticket; docking passes every image check; triangle_12 unchanged; preset pinned for quality runs.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#94 Fix: docking scenario fails the horizon image check".

## Note from boat systems (60), added by planning 2026-12-08

The same false failure hit the `systems_overlay` still: a 480 px HUD panel covered the strip the chase-camera horizon check samples (horizon found at y 91), so that still uses the side camera. The occlusion rule in this ticket should also cover HUD panels over the horizon line; after the fix, `systems_overlay` can go back to the chase camera.
