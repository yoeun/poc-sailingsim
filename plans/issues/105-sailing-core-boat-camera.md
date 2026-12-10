# 105 Sailing core addon: boat, autopilot, camera and sandbox

Milestone: M14 Reusable sailing core · Status: see README

## 1. Goal

Last of the three tickets that move the sailing code into `addons/sailing_core/` (103 frame, 104 sea and sky). This one moves the boat (physics, sails, rig, motor, anchor, grounding, hull state and contact, autopilot core, boat visuals and water effects) and the two camera rigs, adds a reusable `SailBoat` node that emits its own signals, and adds `demo/sandbox.tscn`: an empty-project scene where you can sail the sloop with keyboard or pad and toggle auto-sail. After this, the addon runs alone and the game is a user of it. Behaviour and look must not change.

## 2. Depends on

- 104.

## 3. Files

Move with `git mv`, each script with its `.uid`. Old → new:

| Old | New `addons/sailing_core/…` |
|---|---|
| `sim/boat_physics.gd`, `polars.gd`, `polar_table.gd`, `sail_coeffs.gd`, `hull_contact.gd`, `contact_world.gd`, `hull_outline.gd` | `sim/` |
| `sim/boat_config.gd`, `motor_config.gd`, `anchor_config.gd`, `auto_config.gd`, `boat/grounding_config.gd` | `data/` |
| `boat/boat_controls.gd`, `anchor.gd`, `anchor_visual.gd`, `motor.gd`, `motor_fx.gd`, `grounding.gd`, `hull_state.gd`, `hull_mesh.gd`, `sail_mesh.gd`, `sail_rig.gd`, `rig_visuals.gd`, `helm_lock.gd` | `boat/` |
| `boat/autopilot.gd`, `auto_nav.gd`, `auto_gust.gd`, `auto_heave_to.gd`, `auto_heavy.gd`, `auto_tuning.gd` | `autopilot/` |
| `boat/close_lod/` (all), `boat/details/` (all) | `boat/close_lod/`, `boat/details/` |
| `boat/fx/bow_wave.gd`, `spray.gd`, `wake_trail.gd` | `boat/fx/` |
| `boat/camera_rig.gd`, `boat/camera_rig.tscn`, `camera/first_person_rig.gd` | `camera/` |

Stays in the game: `sim/boat_type.gd`, `boat_types.gd`, `livery*.gd`, `boat_systems_config.gd`, `heavy_weather_config.gd`, `emergency_config.gd`; `boat/player_boat.*`, `boat_systems.gd`, `emergencies.gd`, `heavy_weather.gd`, `nav_light(s).gd`, `boat_props.gd`, `part_tags.gd`, `input_setup.gd`, `auto_channel.gd`, `auto_traffic.gd`, `auto_clear.gd`, `boat/fx/smoke.*`; `data/boats/`, `data/auto_config.tres`.

New in the addon:
- `data/boat_spec.gd` (fill `BoatSpec`), `data/sail_plan.gd` (fill `SailPlan`), `boats/sloop32.tres` (a `BoatSpec` with the same values as `data/boats/sloop32.tres`, and its configs inlined as sub-resources), `data/default_auto_config.tres` (copy of `data/auto_config.tres`)
- `boat/sail_boat.gd` (class `SailBoat`), `boat/sail_boat.tscn`
- `autopilot/auto_channel_hook.gd`, `autopilot/auto_clear_hook.gd` (base classes)
- `demo/sandbox.tscn`, `demo/sandbox.gd`, `demo/sandbox_hud.gd`
- `tests/` gets the moved tests: `test_boat_physics.gd`, `test_polars.gd`, `test_sail_coeffs.gd`, `test_boat_controls.gd`, `test_anchor.gd`, `test_motor.gd`, `test_grounding.gd`, `test_hull_state.gd`, `test_hull_mesh.gd`, `test_hull_contact.gd`, `test_autopilot.gd`, `test_heave_to.gd`, `test_camera_rig.gd`, plus new `test_sail_boat.gd`, `test_sandbox.gd`, `test_triangle_core.gd`. Stay in `tests/`: `test_boat_types.gd`, `test_boat_systems.gd`, `test_heavy_weather.gd`, `test_triangle.gd` (game version), lesson tests.
- `tools/convert_rig_to_sail_plan.gd` (one-shot game tool, kept in the repo for the record)

## 4. Interfaces

### BoatSpec and SailPlan

```gdscript
class_name BoatSpec extends Resource
# Everything BoatType holds today EXCEPT: id, name_key, price, default_livery, dock_side_points.
# Same property names, same groups, same helper functions (auto_config, mast_x, gooseneck_y, stem_z,
# transom_z, half_beam, berth_length_m, berth_beam_m, berth_draft_m), with one change: the "Rig" group
# moves into `rig`.
@export var rig: SailPlan
static func default() -> BoatSpec   # load("res://addons/sailing_core/boats/sloop32.tres"), cached
```

```gdscript
class_name SailPlan extends Resource
# The "Rig" group of today's BoatType, same names and defaults:
# mast_z, mast_top_y, spreader_share, boom_above_deck, boom_length, jib_tack, backstay_foot,
# chainplate, head_chord, jib_head_along, jib_foot, jib_clew_rise, pole_y, traveller, winch
```

Game: `class_name BoatType extends BoatSpec` keeping only `id`, `name_key`, `price`, `default_livery`, `dock_side_points`. Every `type.<rig field>` read anywhere becomes `type.rig.<rig field>` (`grep -rnE '\.(mast_z|mast_top_y|spreader_share|boom_above_deck|boom_length|jib_tack|backstay_foot|chainplate|head_chord|jib_head_along|jib_foot|jib_clew_rise|pole_y|traveller|winch)\b'`; check each hit is a boat type, not another object).

Data conversion (do it in this order so no value is lost):
1. Add `rig: SailPlan` to `BoatType` while the flat rig fields still exist.
2. `tools/convert_rig_to_sail_plan.gd` (`godot --headless -s`): for every `.tres` in `data/boats/`, load, write a dump of every property to `/tmp/boats_before.json`, build a `SailPlan` from the flat fields, set `rig`, `ResourceSaver.save`.
3. Remove the flat fields, change the reads, make `BoatType extends BoatSpec`.
4. Run the tool's `--verify` mode: load every type, dump with rig fields read from `rig`, compare with `/tmp/boats_before.json`; any difference fails. Paste its "N types, 0 differences" line in the commit message.

Replace lookups: `BoatTypes.of(node)` in addon files becomes `SailBoat.spec_of(node)`; `BoatTypes.of_physics(p)` becomes `p.spec if p.spec else BoatSpec.default()`; `BoatTypes.default_type()` becomes `BoatSpec.default()`. `BoatPhysics.boat_type: BoatType` is renamed `spec: BoatSpec` (the game's `BoatTypes.of_physics` returns `p.spec as BoatType` when it is one, else the default type). `Polars` reads `BoatSpec.default().polar` when given no spec.

### SailBoat

```gdscript
class_name SailBoat extends Node3D
@export var spec: BoatSpec           # null = BoatSpec.default()
var input: BoatInput                 # null = ScActionInput.new() on _ready
@export var auto_allowed: bool = true    # the game sets Game.mode == &"cruise"
var physics: BoatPhysics
var controls: BoatControls
var motor: Motor
var anchor: Anchor
var autopilot: Autopilot
var grounding: Grounding
var hull_state: HullState
var hull_contact: HullContact

signal grounded(severity: float)
signal anchor_state_changed(state: int)
signal tacked()
signal gybed()
signal crash_gybe()
signal collided(other_id: StringName, speed: float)            # was Events.boat_contact
signal hull_contact(speed: float, damaging: bool, damage: float)
signal motor_changed(on: bool)
signal engine_start_refused(reason: StringName)
signal message(key: String, args: Array, level: StringName)    # every tr() message the boat raises
signal camera_shake(seconds: float, amplitude: float)

static func spec_of(node: Node) -> BoatSpec  # nearest ancestor (or node) with a BoatSpec `spec`, else BoatSpec.default()
func build() -> void      # creates the children exactly as PlayerBoat._ready does today for the moved parts, same order and names
func sim_step(delta: float) -> void   # the moved part of PlayerBoat.sim_step, same order
func snap_visual() -> void
func on_cast_off() -> void            # forwards to autopilot (was Events.cast_off)
```

`PlayerBoat` becomes `extends SailBoat`. Its `setup(type, livery)` sets `spec = type` (and keeps `boat_type` as a typed getter returning `spec as BoatType`). Its `_ready` calls `build()`, then adds the game parts (BoatSystems, Emergencies, NavLights, BoatProps, smoke, livery) as today, and wires:
- `input = RouterBoatInput.new()` (from 103); `auto_allowed = Game.mode == &"cruise"` (and on mode change).
- each `SailBoat` signal → the `Events` signal of today: `grounded`→`Events.grounded`, `anchor_state_changed`→`Events.anchor_state_changed`, `tacked`→`Events.tacked`, `gybed`→`Events.jibed`, `crash_gybe`→`Events.crash_jibe`, `collided`→`Events.boat_contact`, `hull_contact`→`Events.hull_contact`, `engine_start_refused`→`Events.engine_start_refused`, `camera_shake`→`Events.camera_shake`, `message`→`Events.message.emit(tr(key) % args if args else tr(key), level)`.
- `Events.cast_off` → `on_cast_off()`.
- Learn-specific collision text (`hull_contact.gd` checks `Game.mode == &"learn"`): HullContact emits `message` with key `SC_MSG_COLLISION` or `SC_MSG_BUMP…` exactly as in cruise; PlayerBoat replaces the key with today's Learn key when `Game.mode == &"learn"`.
- `SaveGame` registrations that moved files made (`grounding.gd`, `hull_contact.gd`): move the `SaveGame.register(...)` calls into `PlayerBoat`; the addon nodes keep their `save_state()`/`load_state()` (or whatever methods SaveGame calls today) unchanged.

Inside the addon, every `Events.x.emit(...)` in a moved file becomes a signal on that node (`Grounding.grounded`, `Anchor.state_changed`, `BoatControls.tacked`/`gybed`/`crash_gybe`, `Motor.start_refused`, `HullContact.collided`/`contact`, `HullState.message`, …), and `SailBoat.build()` connects each to the matching `SailBoat` signal. Messages use `SC_` keys in `addons/sailing_core/text/sc_en.csv` with today's English.

### Game hooks the boat needs

- `Motor.systems: BoatSystems` → `Motor.start_check: Callable` (`func() -> StringName`, `&""` = may start, else the refusal reason: `&"battery_off"`, `&"fuel_off"`) and `Motor.started_in_gear: Signal`-style call → `signal started_in_gear()`; PlayerBoat sets `start_check` from BoatSystems and connects `started_in_gear` to `Events.systems_changed.emit(&"engine_started_in_gear", true)`.
- `Anchor` low-tide check uses `Tide.lowest_between` → `Anchor.low_tide_fn: Callable` (`func(from_s, to_s) -> float`, default returns 0); PlayerBoat sets it to `Tide.lowest_between`.
- `Autopilot`: `Game.mode != &"cruise"` → `not auto_allowed` (SailBoat sets it). `via := AutoChannel.new()` → `var via: AutoChannelHook = AutoChannelHook.new()`; `AutoClear.new()` / `AutoClear.open_course(...)` → `var clear_hook: AutoClearHook = AutoClearHook.new()` and `clear_hook.open_course(...)`. The two base classes declare exactly the methods and properties autopilot.gd uses on them today, with neutral defaults (not in a channel, no waypoints; course returned unchanged; never needs clearing). Game `AutoChannel extends AutoChannelHook`, `AutoClear extends AutoClearHook` (make `open_course` an instance method there, calling the old static logic). PlayerBoat sets `autopilot.via = AutoChannel.new()` and `autopilot.clear_hook = AutoClear.new()`. AutoTraffic keeps calling the autopilot's public override method; no change.
- `AutoClear` and other `Settings` readers inside moved files: each setting becomes an exported property the game sets from `Settings` at start and on `Settings.changed` (camera: `sensitivity`, `invert_x`, `invert_y`, `reduced_shake`; spray: `graphics_preset`).
- `CameraRig`: `Events.camera_shake` → the game connects `Events.camera_shake` to `camera_rig.shake`; `InputRouter` reads → the rig's `input: BoatInput` (`look_stick()`, and commands `cam_reset`, `view`).
- `Clock` reads in moved files → `SailClock`.

### Sandbox

`addons/sailing_core/demo/sandbox.tscn` (root `Node3D`, script `sandbox.gd`), runnable in an empty project:
- On ready: `ScInput.register_defaults()`; `SailClock.reset()`; builds `Ocean` (addon ocean scene), `SkyController`, a `Weather` node set to `partly_cloudy` with `allow_hurricanes = false`, `Wind.main` at 12 kn from north with default `WindSettings`, a `SailBoat` with `BoatSpec.default()` and `ScActionInput`, a `CameraRig` following it, and `Seabed` with no data (stub depth).
- `_physics_process(dt)`: `SailClock.advance(dt)`, then the same step order the game's `World.sim_step` uses for sea, wind and boat (`Waves.time = SailClock.sim_time`, `Waves.update_sea_state`, `Wind.main.step`, `boat.sim_step`).
- `sandbox_hud.gd`: a `Label` top-left: SOG kn, heading, TWS/TWA, heel, main/jib sheet %, reef, `auto ON/OFF`, and the key list (`sc_` default keys); no game UI.
- `sc_auto` toggles auto-sail toward a mark 1 nm upwind (sandbox picks it at start).
- Command-line: `-- --sandbox-auto` starts with auto-sail on; `--sandbox-seconds=N` quits after N sim seconds (used by `addon_check.sh`).

## 5. Behaviour

Nothing in the game changes. In the sandbox, the boat sails, tacks, reefs, furls, motors and anchors with the default keys, and auto-sail beats to the mark.

## 6. Steps

1. `git mv` the files in the table (with `.uid`). Fix every `res://` path; `godot --headless --import`; full check before any code change.
2. `SailPlan` conversion (section 4 order); `BoatSpec`; `BoatType extends BoatSpec`; lookups.
3. Signals: replace each `Events`/`Game`/`Settings`/`SaveGame`/`InputRouter`/`Clock`/`Tide`/`BoatTypes` use in the moved files with the hooks above. Run `addon_guard` after each file.
4. `SailBoat`; `PlayerBoat extends SailBoat`; game wiring.
5. Autopilot hook base classes; game subclasses.
6. Sandbox and its HUD; `tools/addon_check.sh` now runs it (`--sandbox-auto --sandbox-seconds=120`) and fails if the boat has not moved at least 100 m or any error line appears.
7. Move the tests; add new ones; `tools/check.sh` shard list includes the addon tests by file name.
8. Update `addons/sailing_core/README.md`: classes, signals, hooks, how to add the addon to another project (copy the folder, enable the plugin, call `ScInput.register_defaults()`, drive `SailClock`, instance `SailBoat`), and the sandbox.
9. `CLAUDE.md`: append "Boat code lives in addons/sailing_core/boat and autopilot; the game's PlayerBoat extends SailBoat and wires its signals to Events."
10. Full check; quality gate.

## 7. Tests

- All moved tests pass in the standalone addon project.
- `test_sail_boat.gd`: a `SailBoat` with default spec and a scripted `BoatInput` (subclass returning fixed values) builds every child; tacking from 45° to -45° TWA emits `tacked` once; driving at 2 m/s onto a 1 m stub depth emits `grounded`; `start_check` returning `&"fuel_off"` refuses the engine and emits `engine_start_refused(&"fuel_off")`; `auto_allowed = false` keeps auto-sail off when `sc_auto` is pressed.
- `test_triangle_core.gd`: the triangle course (beat 1 nm, beam reach 1 nm, broad reach 1.41 nm, jibe at mark 3) run headless with `SailBoat` + auto-sail at 12 kn, as fast as the CPU allows; finishes all three marks within the same time bounds the game's `test_triangle.gd` uses for 12 kn.
- `test_sandbox.gd`: loads `sandbox.tscn`, runs 600 physics frames, no errors, boat moved.
- `tools/convert_rig_to_sail_plan.gd --verify`: 0 differences.
- Game: every existing test passes, including `test_triangle.gd`, lesson tests and save/load round trips; a save made before this ticket loads after it.

## 8. Quality gates

`tools/quality.sh --scenario triangle_12 sailing_day docking anchoring`: no metric moves beyond tolerance and the vision judge reports no change against the approved baseline.

## 9. Out of scope

- A separate git repository or submodule for the addon (later).
- Moving AI traffic, wildlife, docking, nav lights, emergencies, boat systems, liveries, heavy-weather rules, Learn.
- Any tuning or behaviour change.

## 10. Done when

- [ ] Every test passes in the game and standalone; `addon_guard` and `addon_standalone` (with the sandbox run) pass; the quality gate shows no change.
- [ ] `grep -rnE '\b(Game|Events|Clock|Settings|InputRouter|SaveGame|BoatTypes|BoatType|Tide|Cues)\b' addons/sailing_core/` finds only comments that name the game as a user (better: none).
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#105 Sailing core addon: boat, autopilot, camera, sandbox".
