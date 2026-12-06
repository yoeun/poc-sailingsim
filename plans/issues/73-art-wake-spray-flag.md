# 73 Art pass: wake, spray, flag and Windex

Milestone: M5 Feel and wildlife (quality fix) · Status: see README

## 1. Goal

The 68 judge scores **Wake and spray** 2 and **Boat details** 3 (`68-quality-loop.md`, `## Blocked`). Its reasons: the wake is a blotchy, posterized ribbon that wave facets cut into chunks; spray at 20 kn is a few square specks; the flag is a stiff block; the Windex is too small to read the wind. Fix ticket 27's and 05's visuals so both lines average at least 4.

## 2. Depends on

- 05 (SailRig, Windex), 27 (wake, bow wave, spray, flag), 68, 71.

## 3. Files

- `boat/fx/wake_trail.gd`, `boat/fx/bow_wave.gd`, `boat/fx/spray.gd`, `shaders/wake.gdshader`
- The flag cloth shader and mesh (ticket 27), `boat/sail_rig.gd` (Windex size)

## 4. Interfaces

None new. Tuning numbers (e.g. `Spray.SLAM_MPS`, particle size) become config exports or stay as named constants already there.

## 5. Behaviour

- **Wake:** a smooth, continuous foam ribbon that follows the wave surface without being chopped into chunks by wave facets (sample height per wake vertex more finely, or offset slightly above the surface, soft alpha edges, no posterized bands).
- **Bow wave:** visible from the 15 m chase camera.
- **Lit by the scene, day and night (Yoeun, 2026-12-05):** the wake and bow wave are not bright white at night. Today `shaders/wake.gdshader` is `unshaded` and `fog_disabled`, so the foam keeps its daytime brightness at 22:00 (a grey-white ribbon far brighter than the sea and hull; see the night clip in the 2026-12-05 orchestrator session). Make the foam take the scene light (shaded, or tinted by the sun/moon/ambient light that ticket 14's `Celestial` and ticket 13's `Weather` set) and take fog, so at night it is a faint, moonlit grey a little lighter than the water and at noon it stays bright. Same for spray.
- **Spray:** at 20 kn true wind with slamming, soft, round, varied droplets and sheets (not square specks), scaling with sea state; check `Spray.SLAM_MPS` (27 noted slams were rare).
- **Flag:** cloth that ripples and streams with apparent wind, not a stiff block.
- **Windex:** large enough to read the wind direction from the chase camera.

## 6. Steps

1. Reproduce with `tools/quality.sh wake_spray triangle_18`. 2. Wake and bow wave. 3. Spray. 4. Flag and Windex. 5. Re-run the gate.

## 7. Tests

- Existing tests in `tests/` for the wake and spray still pass.
- New: render the wake at 12:00 and 22:00 (moonless and full moon); the wake's mean luminance at 22:00 is at most 2× the surrounding water's and at most 25% of its noon value.

## 8. Quality gates

`tools/quality.sh wake_spray triangle_12 triangle_18` plus a night run of wake_spray (game_time_h 22; add it as a scenario `wake_night` if needed): **Wake and spray** and **Boat details** each score at least 3 in every scenario and average at least 4; no other line drops; image checks pass. Up to 5 fix rounds, then `## Blocked`.

## 9. Out of scope

- Water and horizon (72). Audio (26).

## 10. Done when

- [ ] Both lines average ≥ 4, none under 3.
- [ ] `tools/check.sh` prints `CHECK PASSED`; baseline re-accepted; status done; squash-merged as "#73 Art pass: wake, spray, flag and Windex".
