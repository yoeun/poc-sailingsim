# 35 Crew-overboard practice (life ring with dan buoy)

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

Practise the most important rescue in sailing without any person in the game: a life ring with a dan buoy (a tall flag pole) is thrown from the stern, and the player must turn back and stop alongside it, slowly, within four minutes. The same object and rule serve the Learn lessons K7 and C10 and a Cruise practice item in the pause menu that ticks the skills logbook.

## 2. Depends on

- 02 (`Waves.height`, `Waves.current`), 03 (wind), 04 (boat physics, position, STW, SOG), 06 (engine state), 08 (auto-sail must be off during the practice), 21 (objective pill), 50 (pause menu registry), 57 (`SkillChecker`, `LearnProgress`).

## 3. Files

- `world/mob/dummy_overboard.gd` (class `DummyOverboard`, Node3D): the floating life ring and dan buoy
- `world/mob/mob_practice.gd` (class `MobPractice`, Node in World): the Cruise practice flow
- `learn/checkers/mob_checker.gd` (class `MobChecker` extends `SkillChecker`): the K7 rule
- `ui/hud/mob_pill.gd` (replaces the objective pill during a practice)
- `tests/test_mob.gd`

## 4. Interfaces

```gdscript
class_name DummyOverboard extends Node3D
var pos: Vector2
var drop_sim_time: float
func drop_from(boat: BoatPhysics) -> void
func tick(dt: float) -> void           # drifts with wind and current, floats on the waves
```

```gdscript
class_name MobChecker extends SkillChecker
const STOP_RADIUS_M := 3.0
const STOP_SPEED_MPS := 0.514          # 1 kn
const TOO_FAST_RADIUS_M := 1.0
const LIMIT_S := 240.0
var allow_engine: bool = false         # C10 run 1 allows it
var require_command: bool = false      # Learn: "Man overboard" on the wheel within 5 s (ticket 59 provides the event)
```

## 5. Behaviour

- **The dummy** (spec M21: everywhere a life ring with a dan buoy): an orange horseshoe ring (0.7 m) tied to a dan buoy (a 2 m pole with an orange flag and a small light that flashes white every 2 s at night), low-poly. Drops from the stern (0.5 m behind the transom, with the boat's velocity × 0.3), floats on `Waves.height` with the slope, drifts with the surface current plus 3% of the wind speed downwind (leeway of a floating object), and bobs. It is visible from 1 nm (the flag and light keep at least 3 px).
- **Rule** (spec sections 25 and 34.1, K7): after the drop, stop with the bow within 3 m of the dummy at under 1 kn SOG, within 4 min of the drop. Fails: passing within 1 m of the dummy at over 1 kn ("Too fast: you'd hit them"); the engine used (any throttle not neutral or engine started) unless `allow_engine`; time out. In Learn, the "Man overboard" command must be given within 5 s of the drop (ticket 59's event; `require_command`).
- **Bow within 3 m:** the distance from the boat's bow point (4.6 m forward of the CoG) to the dummy.
- **Cruise practice:** pause menu item "Throw a dummy overboard" (order 45; Cruise only; enabled when sailing with the main up, not docked/anchored/in a sequence/passage). On use: auto-sail switches off (message "Auto-sail off: get back to the dummy!"), the dummy drops at a random moment 5–30 s after closing the menu (seeded), with an alarm "Dummy overboard!". The HUD shows a MOB pill under the compass tape: "MOB 45 m · 210°M · 0:42" (distance from the boat, magnetic bearing, time since drop), and the chart shows a MOB symbol at the drop point and the dummy. On pass: "Dummy recovered in 2:14" (info), the dummy disappears, `LearnProgress.tick_skill(&"mob")`. On fail: a message with the reason, the dummy disappears after 3 s. Auto-sail stays off (the player turns it back on).
- **Learn:** lessons K7 and C10 (ticket 64) create a `DummyOverboard` and a `MobChecker` with their own settings.

## 6. Steps

1. `DummyOverboard` (look, drift, float, light). 2. `MobChecker`. 3. Cruise practice flow, pause item, MOB pill, chart symbol. 4. Tests.

## 7. Tests

`tests/test_mob.gd` (scripted helm with a simple figure-8 controller in the test, 12 kn TWS, broad reach):
- A scripted quick-stop that ends with the bow 2 m from the dummy at 0.6 kn at 2:30 → pass.
- Ending 4 m away → not passed; still running until 4:00, then fail "time".
- A pass through 0.8 m at 2 kn → fail "too fast".
- Starting the engine → fail (allow_engine false); with `allow_engine` true → allowed.
- The dummy drifts downwind at about 3% of the wind speed in still water (12 kn wind → 0.36 kn ± 0.05).
- Cruise: the pause item switches auto-sail off and drops the dummy within 5–30 s; pass ticks `mob` in `LearnProgress` (spec acceptance: the Cruise dummy practice passes and fails by the K7 rule).

## 8. Quality gates

Render still `mob_dummy` (chase camera 30 m from the dummy at 10:00 and at night): rubric "Boat details" (the ring and dan buoy are readable at distance; the light flashes at night).

## 9. Out of scope

- The command wheel: 59. Lesson scripts: 64. The logbook screen: 42.

## 10. Done when

- [ ] Tests and the quality gate pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#35 Crew-overboard practice".
