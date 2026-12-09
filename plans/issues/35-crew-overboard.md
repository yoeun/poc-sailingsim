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

- [x] Tests and the quality gate pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#35 Crew-overboard practice".

## Notes from the build (ticket 35)

Corrections and choices made while building, for 42, 61 and 64:

- **Tunables** live in `data/mob_config.tres` (`MobConfig`, world/mob/mob_config.gd): drop offset and velocity share, leeway 3%, bob, look sizes, strobe period/on time, `min_px` 3, the 5-30 s delay, the 3 s fail linger. The K7 numbers stay `MobChecker` constants as the interface says.
- **Too-fast check** uses the hull's centreline (bow point 4.6 m forward to the transom 4.85 m aft), not only the bow: "passing within 1 m" means under the hull. It **arms** only once the hull has been more than `ARM_M` (3 m) from the dummy: it drops 0.5 m behind the transom, so without this every practice failed "too fast" at the drop (ticket correction).
- **Engine rule:** started, starting, running or the lever out of neutral all count as "used" unless `allow_engine`. So the Cruise pause item also needs the engine **off** (an addition to "sailing with the main up"); its disabled reason says so.
- `MobChecker`: nothing runs until `dummy.dropped` (K7's lesson can make it at Start, before the 30-90 s drop). Steps: `call_step` ("Call 'Man overboard' within 5 s", only with `require_command`) then `recover_step`. The call is counted from an `on_event(&"command", {id: &"man_overboard"})` within 5 s after the drop; with none by then it fails `MOB_FAIL_NO_CALL`. `reason_id()` gives `&"time"`, `&"too_fast"`, `&"engine"`, `&"no_call"`. `since_drop` is the run's time. In `logbook` mode a pass calls `LearnProgress.tick_skill(&"mob")` itself (as `HoveToChecker`); Learn mode never ticks. **Ticket 64:** C10 needs a second run: make a new `DummyOverboard` and `MobChecker` per run (or reset `since_drop`, `_armed`, `_called`); its "gear engaged within 5 m" fail is not here.
- **Cruise practice** (`MobPractice`, child of World, ticked after `HeavyWeather`): pause item `mob_practice`, order 45. It switches auto-sail off as `Autopilot.cancel_sequence` does (all assists off) with its own message. It is cancelled without a result by a tow, docking or a passage. **Ticket 42:** the Logbook can take the item over or leave it; the skill id is `mob` (MobChecker.SKILL_ID).
- **MOB pill** (`ui/hud/mob_pill.gd`, `Hud.mob_pill`): text from a `source` Callable (World sets `MobPractice.pill_text`; a lesson can set its own). Distances under 100 m show whole metres ("45 m": the shared 10 m rounding said "50 m"), bearing magnetic `%03d°M`. While shown it hides the objective pill, the shelter banner and the docking banner. Charts: `MobPractice.draw_chart` is an overlay on the full chart and the round depth chart (`ChartSymbols.mob`: a red-orange disc with a white cross at the drop point, an orange dot for the dummy, a line between).
- **Look:** low-poly ring (tube 0.09 m, riding slightly high: the first render's flat, half-sunk 0.065 m tube vanished edge-on at 30 m), an orange float, a 2 m yellow pole, an orange flag that turns downwind, a strobe using ticket 30's `nav_light.gdshader` (white, all round, `min_px` 3) lit only with the sun below 0°. By day `shaders/min_px_marker.gdshader` keeps an orange dot of at least 3 px at the flag once the flag itself gets smaller (out to 1 nm). The orange has a little emission so it stays bright on both regions' water. Sounds: the existing `alarm_drag` cue and a positional `marine_splash` (no new sound files).
- Test `test_figure_eight_under_sail_recovers_the_dummy` sails a real figure-8 (reach off 14 s, tack, come back below the dummy, a 60° close-reach approach easing the sheets, shooting up toward the wind from 10 m to brake): recovered in 1:32 at 12 kn. The 2:30 quick-stop is a kinematic script (tolerance 1 s).
- **Quality:** still scenario `mob_dummy` (requires_ticket 35; rubric Boat details (35) line added): Boat details 3, Overall 3. The boat lies close to the wind with the main let fly and the jib furled; the script pins the dummy 10 m ahead of the bow and 9 m to starboard (about 31 m from the chase camera, clear of the main and the HUD's right column) and the drop time, so one night still catches the strobe on and one off. No baselines exist for it; nothing to accept. The first render showed the Controls help overlay (a stray H key press in the render window, not the code); later renders were clean.
