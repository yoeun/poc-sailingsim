# 61 Emergencies and breakdowns

Milestone: M12 Learn mode · Status: see README

## 1. Goal

Things break at sea. This ticket adds scripted emergencies, each with a clear start, the symptoms a skipper would notice, and the right first actions: taking on water, steering failure, a fouled propeller, engine failure, a parted shroud, a dragging anchor and an engine fire. Learn lesson C13 runs each of them on purpose; in Cruise, the mechanical ones can happen at random when the player turns breakdowns on (off by default).

## 2. Depends on

- 56 (`HullState`: water, pumps, cap 2,000 L; `Tow` reasons `bilge_full` and `dismasted`), 60 (`BoatSystems`: seacocks, fuel shut-off, battery, emergency tiller, extinguishers, `rudder_jammed`, `rudder_authority`).
- Also used: 04 (`BoatPhysics`), 05 (`BoatControls`, `tacked`, sails, `main_lift_enabled`), 06 (`Motor`), 07 (`Anchor`, holding), 19 (grounding), 24 (`Events.charge` for repairs), 25 (save registry), 42 (logbook `emergencies` row), 52 (Settings > Gameplay), 57 (`LessonRunner` events, `LearnProgress`).

## 3. Files

- `boat/emergencies.gd` (class `Emergencies`, Node, child of the player boat)
- `data/emergency_config.tres` (class `EmergencyConfig`)
- `boat/hull_state.gd` (add `extra_leak_lps`)
- `boat/motor.gd` (add `prop_fouled`, `failed`)
- `boat/boat_physics.gd` (add `dismasted`)
- `boat/rig_visuals.gd` (dismasted look: broken stump, mast and sails gone)
- `boat/fx/smoke.tscn` (fire smoke from the companionway)
- `ui/menus/settings_gameplay.gd` (Breakdowns row), `ui/dock/services_tab.gd` (breakdown repairs)
- `learn/checkers/emergency_checker.gd` (logbook rule) and `data/logbook.tres` (`emergencies` row available)
- `learn/lesson_runner.gd`, `learn/logbook.gd` (forward `emergency` events)
- `data/text/en.csv`
- `tests/test_emergencies.gd`

## 4. Interfaces

```gdscript
class_name EmergencyConfig extends Resource
@export var hose_leak_lps: float = 3.0
@export var bilge_alarm_l: float = 50.0
@export var fire_out_of_control_s: float = 60.0
@export var fire_reignite_s: float = 15.0
@export var fouled_damage_s: float = 10.0          # engine left running fouled this long → engine failure
@export var shroud_grace_s: float = 30.0
@export var shroud_heel_deg: float = 15.0
@export var shroud_back_s: float = 10.0            # broken side to windward with heel over 15° this long → dismasted
@export var drag_holding_factor: float = 0.3
@export var rare_mean_interval_s: float = 10800.0  # Cruise "Rare": one per 3 real hours of sailing on average
@export var min_session_s: float = 1800.0          # none in the first 30 real minutes after loading
@export var repair_costs: Dictionary = { &"taking_on_water": 40, &"steering_failure": 150, &"fouled_prop": 60, &"engine_failure": 200, &"rigging_failure": 300 }
```

```gdscript
class_name Emergencies extends Node
const KINDS: Array[StringName] = [&"taking_on_water", &"steering_failure", &"fouled_prop", &"engine_failure", &"rigging_failure", &"dragging_anchor", &"fire"]
const CRUISE_KINDS: Array[StringName] = [&"taking_on_water", &"steering_failure", &"fouled_prop", &"engine_failure", &"rigging_failure"]
signal started(kind: StringName)
signal resolved(kind: StringName)                   # the right first actions are complete
signal failed(kind: StringName, reason_key: String) # sinking, dismasted, fire out of control, engine damaged
var cfg: EmergencyConfig
var active: Dictionary = {}                         # kind → state Dictionary
var broken: Dictionary = {}                         # kind → true until repaired at a dock (Cruise)
func start(kind: StringName, params: Dictionary = {}) -> void
func is_active(kind: StringName) -> bool
func repair_all() -> void                           # dock services
func repair_cost() -> int
func tick(dt: float) -> void
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void
```

Additions: `HullState.extra_leak_lps: float = 0.0` (added to the leak rate), `Motor.prop_fouled: bool`, `Motor.failed: bool`, `BoatPhysics.dismasted: bool`. Every `started`, `resolved` and `failed` is also sent as `Events.message` and forwarded to checkers as the event `emergency` with `{ "kind", "phase": &"started" | &"resolved" | &"failed", "reason" }`.

## 5. Behaviour

Each emergency: trigger, symptoms, the right actions, resolution, failure. Messages are alarms unless marked.

**Taking on water** (`params.seacock`, default random among head intake, head outlet, galley sink, engine raw water): the hose behind that seacock fails: `extra_leak_lps = 3.0`. When the water passes 50 L: "Bilge alarm: water rising" and a location hint: head intake/outlet "Water is coming in near the head", galley sink "Water under the galley sink", engine raw water "Water in the engine compartment". Closing the right seacock (ticket 60 overlay) stops the leak (closing raw water also starts ticket 60's overheating timer). Closing a wrong one does nothing. **Resolved** when the right seacock is closed and the water is under 200 L (10% of the 2,000 L cap). **Failed** "sinking" when the water reaches 2,000 L (Learn fails; Cruise follows ticket 56: the tow is offered).

**Steering failure:** `physics.rudder_jammed = true` at the current rudder angle (or `params.angle_deg`): "Steering failure: the wheel turns but the rudder doesn't!". The fix is the emergency tiller (60: 30 s to rig, then 60% authority, the jam cleared). **Resolved** when the tiller is RIGGED. In Cruise the jam stays broken until repaired at a dock (the tiller stays usable).

**Fouled propeller** (`start` arms it): the next time the engine is RUNNING in astern at the full astern step for 1 s (or, in Cruise, at a random moment while motoring in gear) the line wraps: `prop_fouled = true`, thrust 0, the engine sound labours (pitch −20%, louder), "Engine labouring: line round the propeller! Stop the engine". **Resolved** when the engine is switched off within 10 s and the boat then sails 200 m from the stall point. **Failed** "engine damaged" if it runs more than 10 s fouled: `Motor.failed = true` (an engine failure follows). While fouled the engine can start but any gear stalls it in 1 s. Cleared at a dock (a diver, Cruise repair cost).

**Engine failure:** the engine stops ("Engine stopped and won't restart") and `Motor.failed = true`: every start attempt cranks for 2 s and fails ("Engine won't start"). **Resolved** when the boat is anchored (anchor SET, not dragging) or docked, under sail. Cruise: repaired at a dock.

**Rigging failure** (shroud parted): on the side currently to windward. "Shroud parted! Tack now to take the load off it". Within 30 s the boat must be on the other tack (broken side to leeward) or have heel under 15° the whole time; otherwise **failed** "dismasted": the mast falls (a 0.5 s fall to leeward, then mast, boom and sails hidden and a 1.5 m broken stump shown), `dismasted = true`, `main_lift_enabled = false`, jib furl forced to 0, sail controls do nothing; Cruise offers the tow (56 reason `dismasted`). After a good tack, putting the broken side to windward again with heel over 15° for 10 s also dismasts. **Resolved** when tacked in time and reef ≥ 1 (spec C13). Cruise: repaired at a dock (and a dismasted boat gets its rig back with the repair).

**Dragging anchor** (Learn only; the boat must be anchored): `Anchor` holding × 0.3 until the anchor is raised and dropped again: the anchor drags under ticket 07's rules (its drag alarm fires). **Resolved** when re-anchored with scope ≥ 7:1, SET and not dragging, within 5 min (the C13 rule; the lesson checks the time).

**Grounding** (Learn only): no extra code; lesson C13 starts the boat gently aground on sand (ticket 19) and the resolution is ticket 19's AFLOAT again.

**Fire** (Learn only; `params.variant` &"engine" default, or &"electrical"): smoke pours from the companionway (grey particles, thickening over 60 s), crackle sound, "Fire in the engine compartment!" (or "Electrical fire behind the panel!"). Put it out with the right extinguisher (ticket 60, command wheel or overlay) after cutting its source: engine fire = class B (`b` or `abc`) with the fuel shut-off closed; electrical fire = class C, only `abc`, with the battery Off. A right extinguisher with the source cut → out when its 10 s discharge ends ("Fire out"), **resolved**. A right extinguisher with the source still on → out, then it reignites 15 s later ("The fire is back: cut its source"). A wrong class → no effect. **Failed** "fire out of control" if burning 60 s in total. Lesson C13's rule (class B and fuel off within 30 s) is checked by its checker from the events.

**Cruise random breakdowns:** Settings > Gameplay "Breakdowns: Off / Rare" (default Off; spec I21). With Rare: while sailing or motoring (not docked, anchored, moored, in passage mode or in an automated sequence), after the first 30 real minutes of the session, a breakdown starts with probability `dt / 10,800` per tick (seeded RNG, saved), only in water deeper than 20 m and more than 500 m from land. Kind: uniform among `CRUISE_KINDS` that are not already broken. Auto-sail does not fix emergencies: the alarm switches auto-sail off ("Auto-sail off: emergency") and the player handles it. Unresolved breakdowns stay `broken` until repaired: the dock services tab (ticket 24) shows "Breakdown repairs $X" (the sum of `repair_costs`) and the Repair button fixes them through `Events.charge`.

**Logbook:** flip `emergencies` to available. Rule: any Cruise breakdown resolved (the `resolved` signal) → `LearnProgress.tick_skill(&"emergencies")`.

**Save** (Cruise): register `emergencies` after `systems`: active states with their timers, `broken`, the RNG state, the session timer.

## 6. Steps

1. Config, `Emergencies` skeleton, events and forwarding; hull, motor and physics fields.
2. Taking on water, steering failure, engine failure.
3. Fouled prop with the labouring sound; rigging failure and the dismasted look.
4. Dragging anchor, fire with smoke.
5. Cruise breakdowns, setting, repairs, logbook, save.
6. Tests.

## 7. Tests

`tests/test_emergencies.gd`:
- Taking on water at the galley sink: water rises 3 L/s (with pumps off); closing the head intake doesn't stop it; closing the galley sink does; with the electric pump on and the seacock closed at 60 s, water falls under 200 L and `resolved` fires; left alone it reaches 2,000 L and `failed("sinking")`.
- Steering failure at 12° → the rudder stays at 12° with full stick; rigging the tiller clears it after 30 s and `resolved` fires.
- Fouled prop armed: full astern 1 s → thrust 0 and the message; engine off within 10 s then sailing 200 m → `resolved`; leaving it running 10 s → `failed`, `Motor.failed` true, restart fails.
- Engine failure: restart attempts fail; anchoring under sail → `resolved`.
- Rigging failure on starboard tack, 15 kn: tacking within 30 s and reefing → `resolved`; holding on with heel over 15° for 30 s → dismasted, sail area 0, Cruise tow offered.
- Fire (engine): `abc` with fuel open → out then back after 15 s; fuel closed + `b` → out, `resolved`; electrical with `b` → still burning; burning 60 s → `failed`.
- Dragging anchor: the anchor drags; re-anchored at 7:1 → `resolved`.
- Breakdowns Off: 10 real hours simulated → none; Rare with seed "1234": the first one starts at the same sim time on every run, never in the first 30 min or within 500 m of land; the alarm switches auto-sail off.
- Dock repair charges the configured costs and clears `broken`; save/load mid-leak resumes the same leak and timers.

## 8. Quality gates

Render stills `dismasted` (boat-up view, broken stump and no sails) and `engine_fire` (first person, smoke from the companionway): rubric "Boat and props". No behaviour gate.

## 9. Out of scope

- Lesson C13's scenario order, start states and the hypothermia/fire quiz: 63/64. Crew injuries, life rafts, flares, mayday calls (v1 has no DSC or distress procedure beyond the lesson quiz).

## 10. Done when

- [x] Every test above passes; the quality stills pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#61 Emergencies and breakdowns".

## Notes from the build (61)

Where the ticket and the code base differ, the code follows the code base:

- Paths: `BoatPhysics` is `sim/boat_physics.gd`, the config class is `sim/emergency_config.gd` (with the other configs), the Services tab is `ui/trade/services_tab.gd`. The Settings > Gameplay "Breakdowns: Off / Rare" row already existed (ticket 52), so `ui/menus/settings_gameplay.gd` was not needed.
- Extra knobs in `EmergencyConfig` (`data/emergency_config.tres`): `water_resolved_l` (200), `fouled_astern_s` (1), `fouled_clear_m` (200), `fouled_gear_min_s` / `fouled_gear_max_s` (Cruise: the line wraps after 5–120 s in gear), `reanchor_scope` (7), `min_depth_m` (20), `min_land_m` (500), `labour_pitch` / `labour_gain`. `MotorConfig` gained `failed_crank_s` (2) and `fouled_stall_s` (1).
- New hooks: `Events.emergency(kind, phase, reason)` (Logbook and LessonRunner forward it as the `emergency` event), `Anchor.holding_scale` (the dragging anchor's × 0.3, back to 1 when raised), `Motor.labouring` (the first wrap: the engine labours on in gear; the "any gear stalls in 1 s" rule applies to restarts), `Tow` trigger `dismasted` (the prompt pops up on dismasting), `Economy.repair_breakdowns()`, `World.emergencies` / `PlayerBoat.emergencies`, `PlayerBoat.rig_visuals`, `HullMesh.build` returns the mast and rigging.
- `started` for taking on water and the dragging anchor fires when the symptom shows (the bilge alarm at 50 L; the anchor starting to drag, whose own alarm is the message), and for the fouled propeller when the line wraps; before that the emergency is armed (`is_active` true).
- A dismasted boat in Cruise: `Tow.dismasted` is set and the tow offered; the repair brings the rig back (main down, the player hoists).
- Breakdown repairs are offered at every dock (not only docks with the hull repair service), so a towed boat can always be fixed. The session timer is saved and restored with the RNG (the 30 min grace counts from the game's start, not each load).
- The fire's crackle reuses `audio/sfx/rain_deck.ogg` at pitch 0.55 (cue `fire`, AudioDirector layer `fire` at the companionway): `tools/audio/synth.py` could not be run here (no venv). A dedicated `fire_crackle` loop can be synthesised later.
- Quality: two scenarios, `dismasted` (chase, boat-up, zoom 0.6) and `engine_fire` (first person, 22 s after the fire starts), rubric "Boat and props"; both passed (judge 4 and 3). The smoke comes out of the companionway hatch at the aft end of the cabin top (`FireSmoke.HATCH`; ticket 60's `BoatSystems.COMPANIONWAY` sits in the cockpit, too close to the helm eye) and leans to leeward with the apparent wind. No baseline needed.

For lesson content (64): start each scenario with `world.emergencies.start(kind, params)` (fire `{"variant": &"engine" | &"electrical"}`, water `{"seacock": ...}`, steering `{"angle_deg": ...}`); a dragging anchor is refused unless the anchor is SET. Learn failures (sinking, dismasted, fire out of control, engine damaged) are only the `emergency` event with phase `failed`: the C13 checker must fail the lesson on it. The C13 timing rules (class B and fuel off within 30 s, re-anchor within 5 min) are the checker's, from the `systems` and `emergency` events. Grounding needs no code here.
