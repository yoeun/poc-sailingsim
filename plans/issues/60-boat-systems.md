# 60 Boat systems: battery, breakers, VHF, pumps, seacocks, tiller, extinguishers

Milestone: M12 Learn mode · Status: see README

## 1. Goal

The boat gets the systems a skipper checks before leaving harbour and reaches for in trouble: a battery switch, a DC breaker panel, a VHF radio with a radio check, electric and manual bilge pumps, five seacocks, a fuel shut-off, an emergency tiller and two fire extinguishers. They live on one Systems overlay that opens while play continues, in Cruise and Learn alike. Lesson C1 (boat checks) and the emergencies of ticket 61 are built on them, and the Cruise logbook's "Boat checks" row becomes available.

## 2. Depends on

- 50 (pause menu registry; the Menu hold 0.6 s fires `systems_overlay`, ticket 10).
- Also used (built earlier): 04 (`BoatPhysics`, `BoatConfig` rudder values), 06 (`Motor`: start, stop, `fuel_l`), 10 (`InputRouter` contexts), 11 (HUD speed and depth boxes, theme), 20 (depth chart number), 25 (`SaveGame.register`), 30 (`NavLights.lights_on()` already reads `BoatSystems.battery_on` if present), 42 (`Logbook` rows, `data/logbook.tres`), 56 (`HullState.electric_pump_on`, `manual_pumping`, `water_l`), 57 (`LessonRunner` event forwarding, `SkillChecker`, `LearnProgress`).

## 3. Files

- `boat/boat_systems.gd` (class `BoatSystems`, Node, child of the player boat)
- `boat/boat_physics.gd` (add `rudder_authority`, `rudder_jammed`, `rudder_jam_angle`)
- `boat/motor.gd` (start refusals, raw-water and fuel stops)
- `ui/systems/systems_overlay.tscn/.gd`
- `autoload/input_router.gd` (SYSTEMS context)
- `autoload/events.gd` (add `systems_changed`, `radio_check`, `engine_start_refused`)
- `learn/lesson_runner.gd` and `learn/logbook.gd` (forward the new events)
- `learn/checkers/boat_checks_checker.gd` (logbook rule) and `data/logbook.tres` (`boat_checks` row available)
- `world/save/save_game.gd` (register `systems` after `hull`)
- `data/text/en.csv`
- `tests/test_boat_systems.gd`

## 4. Interfaces

```gdscript
class_name BoatSystems extends Node
enum Battery { OFF, ONE, TWO, BOTH }
enum Tiller { STOWED, RIGGING, RIGGED }
const BREAKERS: Array[StringName] = [&"nav_lights", &"steaming_light", &"anchor_light", &"vhf", &"bilge_pump", &"instruments"]
const SEACOCKS: Array[StringName] = [&"head_intake", &"head_outlet", &"galley_sink", &"engine_raw_water", &"cockpit_drains"]
signal changed(what: StringName, value: Variant)
var battery: Battery = Battery.BOTH
var breakers: Dictionary = {}          # id → bool; Cruise default all true
var seacocks: Dictionary = {}          # id → true = open; default all open
var fuel_open: bool = true
var electric_pump_auto: bool = true    # pump switch Off / Auto
var vhf_channel: int = 16
var tiller: Tiller = Tiller.STOWED
var tiller_progress_s: float = 0.0
var extinguishers: Dictionary = { &"b": true, &"abc": true }   # true = charged
var battery_on: bool:                  # battery != OFF
	get: return battery != Battery.OFF
func powered(breaker: StringName) -> bool   # battery_on and breakers[breaker]
func set_battery(b: Battery) -> void
func set_breaker(id: StringName, on: bool) -> void
func set_seacock(id: StringName, open: bool) -> void
func set_fuel(open: bool) -> void
func set_vhf_channel(ch: int) -> void
func radio_check() -> void
func rig_emergency_tiller() -> void    # STOWED → RIGGING (30 s) → RIGGED; RIGGED → STOWED at once
func use_extinguisher(kind: StringName) -> bool   # &"b" or &"abc"; false if empty
func tick(dt: float) -> void
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void
```

```gdscript
# boat_physics.gd additions
var rudder_authority: float = 1.0      # multiplies the rudder's lift and drag
var rudder_jammed: bool = false        # ticket 61: the rudder stays at rudder_jam_angle whatever the target
var rudder_jam_angle: float = 0.0
```

```gdscript
# events.gd additions
signal systems_changed(what: StringName, value: Variant)   # every BoatSystems change; forwarded to checkers as `systems`
signal radio_check(channel: int, answered: bool)            # forwarded as `radio_check`
signal engine_start_refused(reason: StringName)             # &"battery_off", &"fuel_off"; forwarded as `engine_refused`
```

## 5. Behaviour

### Electrical

- **Battery switch** Off / 1 / 2 / Both. Two house banks, no drain or charging in v1. `battery_on` is any position but Off.
- **Breakers** (each needs `battery_on`): nav lights (sidelights and stern light), steaming light, anchor light, VHF, bilge pump, instruments.
- **What power does** (spec I21): ticket 30's lights show only when `powered` for their own breaker (sidelights and stern → `nav_lights`, steaming → `steaming_light`, anchor light → `anchor_light`) and ticket 30's own on/off rules say so (sunset to sunrise, Stormy, Hurricane; the lesson C1 starts at dusk). `instruments` off → the HUD speed box shows "—" for SOG, STW and VMG, the depth chart number shows "—" and the shallow alarm is silent (ticket 20); heading, wind rose and the chart's own boat symbol stay (they're the compass and a paper chart). `vhf` off → radio check impossible ("The VHF has no power"). Engine start needs `battery_on` (not a breaker).
- **Turning the battery Off with the engine running:** the engine keeps running (diesel) and a warning shows: "Never switch the battery off with the engine running".

### Engine interlocks (changes to ticket 06's `Motor.cmd_toggle`)

- Start refused when the battery is Off: message "Battery switch is off" and `Events.engine_start_refused(&"battery_off")`. When the fuel shut-off is closed: "Fuel shut-off is closed" (`&"fuel_off"`). Starting in gear is still refused (ticket 06's rule: "Throttle to neutral to start"), and the attempt emits `Events.systems_changed(&"engine_started_in_gear", true)` (lesson C2 fails on it). *(Corrected while building: the ticket said ticket 06 allows a start in gear; it refuses one.)*
- Engine raw-water seacock closed while running: at 30 s "Engine overheating: check the raw-water seacock" (warning), at 60 s the engine stops ("Engine stopped: overheated"). Reopening before 60 s cancels it; a stopped engine restarts normally once reopened.
- Fuel shut-off closed while running: the engine stops after 20 s (fuel left in the lines).

### VHF

- Channels the panel offers (US marine): 6, 9, 13, 16, 22A, 68, 69, 71, 72 (D-pad left/right on the row). Default 16.
- **Radio check** (a row button): needs `powered(&"vhf")`. On 9 or 68: after 3 s the reply shows in the overlay and as an info message: "Sloop 32, Port Calder Harbour. Reading you loud and clear. Over." → `Events.radio_check(ch, true)`. On 16: "Channel 16 is for calls and distress. Please use a working channel for radio checks." → `radio_check(16, false)`. Any other channel: after 10 s "No reply" → `radio_check(ch, false)`. A short radio squelch sound plays (ticket 26's bus; add `vhf_squelch.wav` to `synth.py`: 0.2 s of filtered noise).

### Water

- Bilge level shown as a bar: `HullState.water_l / 2000` as a percentage.
- **Electric pump**: switch Off / Auto. Runs (2 L/s, ticket 56's rate) when Auto, `powered(&"bilge_pump")` and water over 5 L. Set `HullState.electric_pump_on` from that every tick.
- **Manual pump**: the row "Manual bilge pump: hold A" sets `HullState.manual_pumping = true` while A is held on it (1 L/s, ticket 56) and shows a stroke animation on the row.

### Seacocks

Head intake, head outlet, galley sink, engine raw water, cockpit drains, each Open or Closed (A toggles). Effects in v1: engine raw water as above; the others only matter to ticket 61's "taking on water" (a failed hose behind one seacock leaks until that seacock is closed). Cockpit drains closed: nothing in v1.

### Steering

- **Emergency tiller** row: "Emergency tiller: Stowed · A to rig". A (or the command wheel's "Rig emergency tiller", ticket 59) starts RIGGING: 30 s with a progress bar on the row and a HUD message "Rigging the emergency tiller… 12 s" every 10 s; then RIGGED: `physics.rudder_authority = 0.6`, and if `rudder_jammed` it is cleared (the tiller fits the rudder stock directly). A while RIGGED stows it (authority back to 1.0) — refused while the rudder is jammed with "The wheel steering is broken". The stick steers the tiller exactly like the wheel.
- `rudder_authority` multiplies the rudder's lift and drag forces in ticket 04's rudder model. `rudder_jammed` makes the rudder angle stay at `rudder_jam_angle` regardless of `rudder_target` (the helm still turns on screen, the rudder doesn't).

### Fire extinguishers

Two: "Cabin: dry chemical, class B" (`b`) and "Companionway: dry chemical, class A/B/C" (`abc`). A on a row (or the command wheel's extinguisher page) uses it: 10 s discharge (a white cloud from the companionway, simple particles), then empty. If ticket 61's fire is burning, it decides the outcome; otherwise "Extinguisher discharged". Empty ones are recharged free whenever the boat is docked in Cruise; every Learn lesson starts with both full.

### Systems overlay

- Opens with Menu held 0.6 s (`systems_overlay`) in both modes, or from the pause menu item "Systems" (order 15; closes the pause menu and opens the overlay). Closes with B or Menu. Time keeps running and the boat keeps its sticks, triggers and bumpers (spec I19).
- New InputRouter context SYSTEMS (priority just below COMMAND_WHEEL): D-pad up/down move the selection, D-pad left/right change a row's value, A activates or toggles (hold A for the manual pump), B closes; X and Y do nothing; `boat_input_active()` stays true. Keyboard: arrow keys, Enter, Esc; mouse clicks work.
- Look: a panel 480 × 620 px at (24, 90), over the left HUD column (which it hides while open), dark #10202cee with a 1 px #e2b33c border, menu theme fonts; one scrolling list with group headers Electrical, Radio, Water, Seacocks, Engine, Steering, Safety; each row: name, value chip (Off/1/2/Both, On/Off, Open/Closed, channel, Stowed/Rigging 18 s/Rigged, Full/Empty), and a one-line explanation in grey for the selected row (for example "Engine raw water: cooling water for the engine. Close it and the engine overheats."). The bilge bar in red when over 50%.
- Every change: `changed` and `Events.systems_changed(what, value)` (what = the breaker, seacock or switch id), a click sound.

### Defaults, Learn and saving

- New Cruise game: battery Both, every breaker on, every seacock open, fuel open, pump Auto, channel 16, tiller stowed, both extinguishers full.
- Learn: defaults as Cruise unless the lesson's checker params set `systems` (ticket 64; for example C1 starts with the battery Off and every breaker off).
- Cruise save: register `systems` after `hull` (`to_dict`: every field above, including tiller progress and the raw-water timer).

### Logbook (ticket 42) and lessons

- Flip `boat_checks` to available in `data/logbook.tres`. Its rule (Cruise): during one stay in harbour (docked, or anchored or moored within 500 m of a dock), the player switches each of: the battery (to 1, 2 or Both), and the nav lights, VHF and instruments breakers, from off to on by hand, does a radio check that is answered, and then leaves (more than 500 m from the dock) between sunset and sunrise → `LearnProgress.tick_skill(&"boat_checks")`. (Cruise boats keep their switches as the player left them, so this needs the player to have switched things off first; the logbook description says "Shut down at the dock, then do a full boat check before a night departure".)
- `LessonRunner` and `Logbook` forward `systems`, `radio_check` and `engine_refused` events to checkers (`{ "what", "value" }`, `{ "channel", "answered" }`, `{ "reason" }`).

## 6. Steps

1. `BoatSystems` state, defaults, save; physics rudder fields; motor interlocks.
2. Power effects: lights, instruments ("—"), VHF, pump.
3. Overlay UI and the SYSTEMS context.
4. VHF radio check; tiller; extinguishers; seacock effects.
5. Events forwarding; logbook row and checker; tests.

## 7. Tests

`tests/test_boat_systems.gd`:
- Battery Off: engine start refused with the message and event; nav lights off at night even with the breaker on; HUD SOG and depth read "—"; the electric pump does not run with 100 L aboard.
- Battery Both + nav lights breaker at 21:00 game time → sidelights and stern light on; breaker off → off.
- Raw-water seacock closed with the engine running: warning at 30 s ± 0.1, engine OFF at 60 s ± 0.1; reopened at 45 s → still running at 90 s.
- Fuel closed → engine stops at 20 s; start refused.
- Radio check on 68 → answered after 3 s; on 16 → refused text; on 72 → "No reply" after 10 s; VHF breaker off → impossible.
- Emergency tiller: rig → RIGGED after 30 s ± 0.1; with `rudder_jammed` at 10° before, the jam clears once rigged; a 20° rudder at 6 kn gives 60% ± 5% of the yaw moment of the wheel at the same angle.
- Manual pump held 10 s with 100 L → 90 L ± 0.5 (pump only).
- Overlay: opens on Menu held 0.6 s; while open the rudder follows the stick and `Clock.sim_time` advances; D-pad and A change rows; B closes.
- Save and load restore every switch and the raw-water timer.
- Logbook: the scripted Cruise sequence (switch off at the dock, switch the four on, radio check on 9, leave at 20:00) ticks `boat_checks`; the same at noon does not.

## 8. Quality gates

Render still `systems_overlay` (Cruise, sailing, overlay open on the Seacocks group): rubric "Menus" (readable, the boat and right HUD column visible, values clear).

## 9. Out of scope

- Emergencies, random breakdowns, the rigging failure and dismasting: 61 (ticket 56 pointed the rigging failure here; it lives in 61 with the other breakdowns). Lesson C1 checker: 64. Battery drain and charging, DSC, AIS.

## 10. Done when

- [x] Every test above passes; the quality still passes.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#60 Boat systems".

## Notes from the build

- `BoatSystems` lives on the PlayerBoat (`boat.systems`) and is also `World.boat_systems`; it ticks first in `PlayerBoat.sim_step`. Tunables are in `data/boat_systems_config.tres` (`BoatSystemsConfig`): timers, tiller authority, pump threshold, VHF channels (22 is shown as 22A).
- `use_extinguisher()` takes `&"b"` / `&"abc"` and the command wheel's `&"extinguisher_b"` / `&"extinguisher_abc"`. For ticket 61: `fire_burning: Callable` (return true while a fire burns: the generic "Extinguisher discharged" message is then left to 61), the `extinguisher_emptied(kind)` signal at the end of the 10 s discharge, and `Events.systems_changed(&"extinguisher_<kind>_use", true)` at its start. `Motor.stop_now(key)` stops the engine at once. `BoatPhysics.rudder_jammed` / `rudder_jam_angle` are saved with the systems (and with the physics' exact vars).
- Lesson params (ticket 64): `checker_params["systems"]` is applied by `LearnSetup` through `BoatSystems.apply_lesson()` (defaults first, then any `to_dict()` keys, the battery as an int or its name, plus `"all_breakers": false`).
- The save gains a `systems` section after `hull`; older saves without it load with the defaults, so `SAVE_VERSION` stays 1 (the same as the sections tickets 36 and 38 added).
- The VHF reply names "Port Calder Harbour" in every region for now.
