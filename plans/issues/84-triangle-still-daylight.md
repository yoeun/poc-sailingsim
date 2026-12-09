# 84 Fix: triangle race top-down still in daylight

Milestone: M1 Core sailing (quality loop fix) · Status: see README

## 1. Goal

From the water and horizon art pass (72, `## Blocked again`, 2026-12-07): the 12 kn triangle race's top-down still `leg3` is taken at about 17:13 game time, with the sun low, so it reads as "an almost featureless flat navy" whatever the water does. Since day/night (14) the race's clock runs through late afternoon. Take that still in daylight so it judges the water, not the dusk.

## 2. Depends on

- 12 (triangle runner), 14 (day/night), 68 (quality loop). All done.

## 3. Files

- `tests/quality/scenarios/triangle_12.tres` (`stills`; region_tour already sets `game_time_h` per still, use the same mechanism)
- `tests/quality/scenario_runner.gd` only if per-still time does not already work for top-down stills

## 4. Interfaces

None new.

## 5. Behaviour

- The `leg3` top-down still renders at `game_time_h` 12 (midday). The beat and reach stills keep their times unless they too fall after 16:30 (check and report).
- The race itself, its metrics and its pass/fail lines do not change (only the clock used for that still's render).
- The horizon image check (thin margin, ~1.04x) must still pass on every frame.

## 6. Steps

1. Print the game time at each triangle_12 still; 2. set `game_time_h` on the late ones; 3. `tools/quality.sh triangle_12` and look at the new `leg3` PNG yourself.

## 7. Tests

- Full `tools/check.sh` (triangle races unchanged).

## 8. Quality gates

`tools/quality.sh triangle_12`: every image check passes; no rubric line drops except where the new still is a different picture (report the scores). The baseline will differ for this still: Yoeun accepts it; never run `--accept`.

## 9. Out of scope

- Water look (83), sea floor (82).

## 10. Done when

- [x] `leg3` still is in daylight; looked at; image checks pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#84 Fix: triangle race top-down still in daylight".

## Result (2026-12-09)

- Game time at each still before the fix: `beat` 11:00, `reach` 14:54, `leg3` 17:13. Only `leg3` fell after 16:30; it now has `game_time_h` 12.0 and renders at 12:04. `beat` and `reach` are unchanged. The runner needed no change.
- `tools/quality.sh triangle_12`: images 1207/1207, targets 7/8 (the one failure is `heel_upwind_10` with no data, the known problem when triangle_06 does not run alongside). Judge: Water 3, Wind 3, Boat motion 3, Overall 3, all equal to the baseline, so nothing dropped.
- Looked at the new `leg3`: a bright blue sea in daylight, a white hull and a clear wake. Daylight reveals a blocky, grid-like pattern of pale patches on the water (it looks like cloud shadow or lighting tiles). The judge names it in its Water reason. It is water look work for the art pass (72), not this ticket.
- The baseline for the `leg3` still differs (a new picture) and needs Yoeun's `tools/quality.sh triangle_12 --accept`. It was not run here.
