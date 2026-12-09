# 93 Fix: overlapping chart labels and a pill off the screen edge

Milestone: M3 Islands and navigation (HUD fix) · Status: see README

## 1. Goal

The aids to navigation ticket (37, build notes) found the judge marking region_tour's Overall down from 4 to 3 twice, for two HUD problems that came in with the marks (66) and later HUD additions: mark labels overlap each other on the round depth chart (the "minimap"), and a pill sits half off the right edge of the screen. Both are layout bugs, not art: fix them so every HUD element stays on screen and readable at every supported size and text scale.

## 2. Depends on

- 20 (round depth chart, label reservation), 21 (pills), 37, 52 (HUD text size 100-150%), 66 (marks and labels). All done.

## 3. Files

- `ui/hud/` round chart overlay (mark and island labels), the pill row(s) at the top right (objective, MOB 35, passage speed chip 55, tide 39, forecast/hurricane banners 40/41, collision warning 36), `HudStyle`
- A layout test (new file, add it to a shard list in `tools/check.sh`)

## 4. Interfaces

None new.

## 5. Behaviour

- **Chart labels:** on the round chart, labels never overlap each other or the boat icon; when two would collide, the lower-priority one is hidden (priority: island names, then harbour names, then lighthouses, then numbered marks, then buoys) or moved to a free side of its symbol. Mark numbers stay legible at 200 px; full mark names show only on the full chart.
- **Pills:** every pill stays fully inside the safe area (at least 16 px from the edge at 1280x800, 1920x1080 and the Steam Deck's 1280x800 with HUD text size 150%). Long text wraps or truncates with an ellipsis; pills stack downward instead of growing off-screen.
- Nothing else in the HUD moves unless needed to fit.

## 6. Steps

1. Reproduce: `tools/quality.sh region_tour`, find the still and the pill named. 2. Label collision for the round chart. 3. Pill layout and clamping. 4. Layout test over sizes, text scales and the longest strings in `data/text/en.csv`.

## 7. Tests

- Layout test: for each screen size and text scale, every visible HUD Control's rect is inside the safe area; no two chart labels' rects intersect.

## 8. Quality gates

`tools/quality.sh region_tour charts`: the judge no longer names overlapping labels or a cut-off pill; Overall at least 4 in region_tour; every image check passes. Never run `--accept`.

## 9. Out of scope

- Full-chart label density (21). New HUD content.

## 10. Done when

- [ ] No overlapping chart labels; all pills on screen at every size and text scale; region_tour Overall 4.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#93 Fix: overlapping chart labels and a pill off the screen edge".
