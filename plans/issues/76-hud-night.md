# 76 Fix: HUD readable at night

Milestone: M2 Weather and sky (bug fix) · Status: see README

## 1. Goal

At night (seen at 22:00, 2026-12-05, and flagged by the 68 judge on ticket 14's day_24h run) two HUD problems show: the weather pill still shows a **sun** icon for sunny or partly cloudy weather, and the dark HUD boxes **fade into the night** sky and sea so their edges are lost. Fix both.

## 2. Depends on

- 11 (HUD), 13 (weather pill), 14 (day/night, `SunCalc`, `Celestial`). All done.

## 3. Files

- `ui/hud/weather_pill.gd` (wherever the pill picks its icon), any icon SVGs it needs in `ui/` (paths only, no `<text>`: see CLAUDE.md)
- `ui/hud/hud_style.gd` / `ui/hud/hud_box.gd`, `ui/theme.tres`
- `tests/test_hud_layout.gd` or a new `tests/test_hud_night.gd`

## 4. Interfaces

None new. Night thresholds and colours are constants or theme values, not magic numbers in draw code.

## 5. Behaviour

- **Weather icon:** when the sun is below the horizon (sun elevation < −0.833°, the same sunrise/sunset rule as ticket 14), the clear-sky kinds (sunny, partly cloudy) show a **moon** icon (crescent; partly cloudy = moon behind a cloud) instead of the sun. Cloudy, rain, stormy and hurricane icons are unchanged. The icon switches at sunrise and sunset, not on a timer.
- **Box contrast at night:** every HUD box keeps a visible edge against a dark scene: a thin, lighter border (about 1 px, white at ~20% alpha) and/or a slightly lighter panel fill when the scene light is low. Text and dial colours stay as they are. Day appearance must not change noticeably (compare against `tests/reference/hud_v3_sailing.png`).
- **Out of scope:** the 3D scene's own night look (wake 73, sky 15, water 72).

## 6. Steps

1. Weather icon. 2. Box edge/contrast. 3. Tests. 4. Screenshots at 12:00 and 22:00.

## 7. Tests

- At game time 22:00 with weather sunny, the pill's icon is the moon; at 12:00 it is the sun; partly cloudy likewise; cloudy unchanged at both.
- The icon flips within one update of sunset.
- A rendered HUD at 22:00 over the night scene: the luminance difference between a box's border pixels and the scene pixels just outside it is at least 0.08 for every visible box.

## 8. Quality gates

None of its own. Check by eye: render the HUD at 12:00 and 22:00 in sunny weather and look at both; the day shot should match the reference HUD by eye.

## 9. Out of scope

- HUD layout or new boxes. Sky (15), wake (73), water (72).

## 10. Done when

- [ ] Moon icon at night; HUD boxes keep visible edges at night; day look unchanged.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#76 Fix HUD readable at night".
