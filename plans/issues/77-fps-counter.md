# 77 Always-on frame rate counter

Milestone: M1 Core sailing (tooling) · Status: see README

## 1. Goal

Yoeun (2026-12-05) found the game window slow and wants the frame rate visible at all times from now on, not only when the F3 panel is open. Add a small always-on FPS readout, in every build (debug and release), until a settings toggle hides it.

## 2. Depends on

- 11 (HUD), 67 (F3 `PerfPanel.stats()`), 76 (`HudStyle.box_panel()`). All done.

## 3. Files

- `ui/hud/fps_counter.gd` (+ add to `Hud` or as its own CanvasLayer above the HUD), `ui/theme.tres` if a style is needed
- `autoload` or `world/world.gd` wiring (a single node, not per-box)
- `tests/test_fps_counter.gd`
- `data/text/en.csv` only if the counter has a label (prefer no text: just the number and "fps")

## 4. Interfaces

```gdscript
class_name FpsCounter extends Control
static func format(fps: float, frame_ms: float, worst_ms: float) -> String   # "58 fps  17 ms"
```

Reads `Engine.get_frames_per_second()` and the frame time from the same source `PerfPanel` uses (`PerfPanel.stats()` keys `fps`, `frame_ms_avg`, `frame_ms_max`), so the two never disagree.

## 5. Behaviour

- Top-left corner, below the mode chip, small (14 px, Barlow Medium), no box fill beyond a faint dark pill so it reads on sky and sea; drawn through `HudStyle.box_panel()` so it keeps the night edge.
- Text: `58 fps · 17 ms` (average over the last second); the `ms` shows the worst frame in that second in a second, dimmer number only if it is more than 2× the average: `58 fps · 17 ms (worst 45)`.
- Colour: white at 50 fps or more, amber 30–49, red below 30. At 40 fps cap on the Deck (ticket 32) the thresholds are relative to the target: read `Engine.max_fps` when non-zero and use 90% / 60% of it.
- Updates twice a second, not every frame; costs nothing measurable.
- Always on in every build. Settings key `hud/show_fps` (default true) hides it; ticket 52 adds the toggle; read the key with a default so it works before 52.
- Hidden in screenshot/quality runs (`World.debug_root.hide_all()` / the scenario runner's clean-render mode) so baselines don't change.
- Paused: keeps showing (the pause menu is also rendered).

## 6. Steps

1. `FpsCounter` and `format`. 2. Wire it into the HUD layer. 3. Hide in clean renders. 4. Tests. 5. Screenshot at 12:00 and 22:00.

## 7. Tests

- `format` gives `"58 fps · 17 ms"` for (58, 17, 20) and appends `(worst 45)` for (58, 17, 45).
- Colour thresholds: 60 fps white, 40 amber, 20 red; with `Engine.max_fps = 40`, 38 fps is white and 20 fps is red.
- The counter is not in the node tree when the scenario runner's clean-render flag is set, and quality image checks still pass on a triangle_12 still.
- Setting `hud/show_fps` false hides it.

## 8. Quality gates

None. Do not re-accept any baseline: the counter must be absent from quality stills.

## 9. Out of scope

- Fixing slow frame rates (that is the performance pass, 32). Settings screen toggle UI (52).

## 10. Done when

- [ ] Counter shows at all times in a windowed run; absent from quality stills.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#77 Always-on FPS counter".
