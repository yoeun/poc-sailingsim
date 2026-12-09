# 91 Fix: the boat cannot hold a beat in a storm

Milestone: M1 Core sailing (physics fix) · Status: see README

## 1. Goal

The triangle_23 race (storm, 30-36 kn gusts) has failed since ticket 12 as a known, non-gating issue: with reef 2 and the jib at 0.5 or the storm jib (ticket 41), the boat cannot hold a beat and stalls in irons. Heavy weather (41, build notes) measured it in `storm_beat`: the boat loses about 550 m upwind in 15 minutes, stalling and going backwards at 3-4 kn in irons, which is far too fast. A real 32 ft sloop, deeply reefed with a storm jib, can make slow progress to windward in 30+ kn, or at worst fore-reach. Fix the physics and auto-sail so it does, and drop the known issue.

## 2. Depends on

- 04 (boat physics), 05 (sails), 08 (auto-sail), 12 (triangle races), 41 (storm jib, reefing rules). All done.

## 3. Files

- `sim/boat_physics.gd`, `data/boat_config.tres` (windage of hull and bare rig, keel stall and lift at low speed, reverse-speed drag)
- Auto-sail heavy-weather code in `boat/auto_heavy.gd` (not `boat/autopilot.gd`: it is at 1195/1200 lint lines): steering in gusts (feather up in gusts, bear away to keep speed), tack timing in waves
- `tests/quality/scenarios/triangle_23.tres` (clear `known_issue` when it passes), `storm_beat.tres`

## 4. Interfaces

None new. Tunables in the configs.

## 5. Behaviour

- **No fast sternway:** a stalled boat in irons in 35 kn drifts backwards at a believable rate (under 1.5 kn), with high drag going astern.
- **Holds a beat:** with reef 2 and the storm jib, auto-sail keeps at least 2.5 kn through the water close-hauled (about 50-55° true wind angle) in triangle_23's gusts, and makes net progress upwind; tacks complete in waves (it may bear away to build speed first).
- **Hand sailing:** a player steering at a sensible angle has the same result; pinching still stalls (that is real).
- **No change** to triangle_12 and triangle_18 results beyond the usual margins (per-leg polar rule, tack loss under 40%), and the light-air triangle_06 known issue is not made worse.
- Heel under 30° most of the time in the storm (41's `storm_beat` target stays).

## 6. Steps

1. Reproduce: `tools/quality.sh triangle_23 storm_beat`; plot speed, heel, true wind angle and leeway over time (F3 debug panel, telemetry).
2. Fix sternway drag and low-speed keel behaviour.
3. Tune auto-sail storm steering and tacking.
4. Re-run all four triangle races.

## 7. Tests

- Physics test: bow-to-wind at 35 kn with storm sails, sternway after 60 s under 1.5 kn.
- All triangle races in the full check; storm_beat.

## 8. Quality gates

`tools/quality.sh triangle_12 triangle_18 triangle_23 storm_beat`: triangle_23 completes its laps and passes its leg rules (then remove its `known_issue`); triangle_12 and _18 still pass; storm_beat targets met. Up to 5 fix rounds, then `## Blocked`. Never run `--accept`.

## 9. Out of scope

- Light-air performance (triangle_06). Heaving to (34). Capsize.

## 10. Done when

- [ ] triangle_23 passes without a known issue; sternway is believable; other races unchanged.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#91 Fix: the boat cannot hold a beat in a storm".

## Note from the horizon check fix (94), added by planning 2026-12-09

The tack_jibe scenario shows a small recovery-time regression (20 -> 21.2 s) of unknown origin. While tuning the physics and auto-sail here, find its cause and bring it back, or say why 21.2 s is right.
