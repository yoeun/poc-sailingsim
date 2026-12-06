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

## Blocked

2026-12-05, after 5 fix rounds (plus one verification run after fixing a horizon image-check regression in triangle_12; see below). Last run of `tools/quality.sh wake_spray triangle_12 triangle_18 wake_night` (judge claude-sonnet-5-5):

| Scenario | Wake and spray | Boat details | Overall |
|---|---|---|---|
| wake_spray (day, 6 kn calm + 20 kn beat) | 4 (was 3) | 4 (was 3) | 4 |
| wake_night (the same run at about 22:00) | 4 | 3 | 3 |

- **Wake and spray** passes: average 4, none under 3. **Boat details** fails: average 3.5. At night the judge cannot see the wheel, telltales or flag well enough to confirm they move ("too small and dim"); by day it scores 4 (flag streams, Windex points into the apparent wind) but says the wheel and telltales are too small to judge at the scenario's camera distances. Across rounds Boat details scored 3-4 by day and always 3 at night (cloudy or partly cloudy sky). What would lift it is outside this ticket: night lighting of the rig (masthead / nav lights, ticket 30; sky, ticket 15), and telltales or wheel large enough to read (05/33/75); or a closer camera on the details.
- Triangle lines did not drop (triangle_12 Water 4, Wind 4, Boat motion 4, Overall 4; triangle_18 Water 4, Wind 4, Boat motion 3, Overall 4). All image checks pass. The first version of the brighter, continuous wake made the horizon check fail in 8 triangle_12 clip frames (a jibe: the wide wake's edge out-stepped the hazy horizon in the median strips), so the foam albedo is 0.8 (lit, it still reads white) and its opacity 0.7.
- Night requirement (Yoeun): done. `shaders/wake.gdshader` is lit (Lambert, upward normal) and fogged, and the foam's albedo is also tinted down at night by `WakeTrail.night_tint()` (Celestial's light level; NIGHT_TINT 0.35), because lit white foam was still about 4x the dark sea under a new moon. Spray and the motor's prop wash (which were unshaded square quads: the "square specks" and the bright squares in the night clip) use the same lit, soft, round material and tint. `tests/wake_luminance.tscn` (windowed: `godot --path . --resolution 1280x800 res://tests/wake_luminance.tscn`) passes: wake / water at 22:00 1.47 (new moon) and 1.50 (full moon), max 2; night / noon wake 0.02 and 0.16, max 0.25.
- Scenario changes: wake_spray's spray still and clip moved to 72-84 s (from about 90 s the boat rounds up into irons in the gusts and stops, so the old 100-135 s shots showed no spray), and its night still is now in the motoring phase. New scenario `wake_night` is wake_spray starting at 21:48 under a partly cloudy (moonlit) sky; under wake_spray's cloudy sky the moon is dimmed 80% and the judge could see nothing. `Spray.SLAM_MPS` 1.5 -> 1.2 (ticket 27 noted): at 1.5 the 20 kn beat gave about 2 bursts in 30 s.
- Baseline not re-accepted (the gate did not pass).

## Decision (Yoeun, 2026-12-06)

Yoeun played the game and judged the wheel, Windex, telltales and flag good by eye. The judge's Boat details average (3.5; night shots always 3 because the rig is too dark to see) does not count against the ticket. Status set to `done`; the night gate for Boat details is waived. Wake and spray passed on its own (average 4).
