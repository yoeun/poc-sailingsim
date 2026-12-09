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

- [ ] No blocky water light; pass lights show at night; gates pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#95 Fix: blocky light on the water and missing pass lights at night".
