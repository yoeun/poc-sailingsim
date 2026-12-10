# 103 Sailing core addon: foundation, clock, input source, guard

Milestone: M14 Reusable sailing core · Status: see README

## 1. Goal

The sailing and water code must be reusable in another Godot project with no game code (Yoeun, 2026-12-09). It moves into one addon, `addons/sailing_core/`, in three tickets: this one (the addon's frame, its own clock, its input source, its data resources, and the checks that keep it clean), 104 (water, wind, seabed, weather and sky) and 105 (the boat, autopilot and camera, plus the demo sandbox). Behaviour must not change: every existing test keeps passing, and the quality baseline does not move.

## 2. Depends on

- Every ticket queued before it (Yoeun chose to do the move after all of them): 88, 89, 90, 91, 92, 95, 96, 97, 98, 99, 100, 101, 102. If one of these is blocked, build this anyway once the rest are done, and note it in the commit.

## 3. Files

- `addons/sailing_core/plugin.cfg`, `addons/sailing_core/plugin.gd` (EditorPlugin: nothing but enabling), `addons/sailing_core/README.md` (what is in it, the rules below, how to use it in another project), `addons/sailing_core/LICENSE` (copy of the project's)
- `addons/sailing_core/core/sail_clock.gd` (class `SailClock`)
- `addons/sailing_core/core/sail_signals.gd` (doc only: the list of node signals the addon emits; filled by 104/105)
- `addons/sailing_core/input/boat_input.gd` (class `BoatInput`), `addons/sailing_core/input/sc_action_input.gd` (class `ScActionInput`), `addons/sailing_core/input/sc_input.gd` (class `ScInput`)
- `addons/sailing_core/data/boat_spec.gd`, `sail_plan.gd`, `sea_state.gd`, `wind_settings.gd`, `seabed_data.gd` (the five Resources; filled in 104/105)
- `autoload/clock.gd` (drives `SailClock`), `autoload/input_router.gd` (`RouterBoatInput` adapter), `data/input_map.gd` (action names), `autoload/settings.gd` (rebinding key migration)
- `tools/check.sh` (jobs `addon_guard` and `addon_standalone`), `tools/addon_check.sh`
- `CLAUDE.md` (the addon rules line)
- `addons/sailing_core/tests/test_sail_clock.gd`, `test_sc_input.gd`; `tests/test_addon_guard.sh` (shell test of the guard, run by check.sh)

## 4. Interfaces

```gdscript
class_name SailClock extends RefCounted
# The addon's only time source. Standalone (no game), the sandbox calls advance(); in the game,
# Clock.advance() sets these fields each tick and never lets SailClock advance on its own.
static var sim_time: float = 0.0        # real seconds of simulation (physics, waves, wind noise)
static var time_scale: int = 1          # sub-steps per tick (the game's passage factor)
static var time_of_day_h: float = 12.0  # 0..24, for sun, sky and lights
static var day_of_year: int = 60
static var latitude_deg: float = 15.0
static var paused: bool = false
static var driven: bool = false         # true while a game clock drives it
static var standalone_day_rate: float = 1.0   # game-free use: time-of-day seconds per real second
static func advance(dt: float) -> void  # standalone only: sim_time += dt; time_of_day_h += dt * standalone_day_rate / 3600 (wraps); does nothing when driven or paused
static func reset() -> void
```

```gdscript
class_name BoatInput extends RefCounted   # what the boat reads; the game and the sandbox each provide one
signal command(name: StringName)           # the same command names the game's InputRouter emits today (tack-independent: engine_toggle, throttle_up, reef_in, …)
func steer() -> float: return 0.0
func steer_is_keyboard() -> bool: return false
func main_trim() -> float: return 0.0
func main_ease() -> float: return 0.0
func jib_trim() -> float: return 0.0
func jib_ease() -> float: return 0.0
func held_time(action: StringName) -> float: return 0.0
func look_stick() -> Vector2: return Vector2.ZERO
func active() -> bool: return true         # false = hold last control values (the game's boat_input_active())
```

```gdscript
class_name ScActionInput extends BoatInput   # reads the sc_ actions straight from Input (sandbox, other projects)
class_name ScInput extends RefCounted
const ACTIONS: Array[StringName] = [&"sc_helm_left", &"sc_helm_right", &"sc_main_in", &"sc_main_out", &"sc_jib_in", &"sc_jib_out", &"sc_furl", &"sc_reef_in", &"sc_reef_out", &"sc_engine", &"sc_throttle_up", &"sc_throttle_down", &"sc_anchor", &"sc_helm_lock", &"sc_cam_left", &"sc_cam_right", &"sc_cam_up", &"sc_cam_down", &"sc_cam_reset", &"sc_view", &"sc_auto"]
static func register_defaults(overwrite: bool = false) -> void   # adds each action with the game's current default pad and key bindings and hold times if it doesn't exist
static func hold_time(action: StringName) -> float
```

The five Resources are created here as empty classes with a comment saying which ticket fills them (`BoatSpec`, `SailPlan`: 105; `SeaState`, `WindSettings`, `SeabedData`: 104).

## 5. Behaviour

### Rules (spec section 1, "Reusable sailing core"; copy into the addon README and CLAUDE.md)

- In the addon: everything that simulates sailing and the sea (104 and 105 list the files). Not in it: `Game`, contracts, cargo, economy, docking and trade, regions and islands, AI traffic, wildlife, HUD, menus, saves, Learn lessons, the logbook.
- One direction only: game code may use the addon; no file under `addons/sailing_core/` may name an autoload of the game, a game path, or a game class.
- The addon emits its own signals on its nodes; the game's `Events` bus connects to them and re-emits. The addon never touches `Events`.
- Player-facing text from the addon is a `tr()` key (prefix `SC_`) with English in `addons/sailing_core/text/sc_en.csv`; the game loads that file into its translations.
- Later the addon moves to its own repository as a git submodule; nothing in the game may depend on anything but its public classes.

### Clock

`Clock.advance(real_dt)` keeps its current logic and, at the end of each call, sets `SailClock.driven = true`, `SailClock.sim_time = Clock.sim_time`, `SailClock.time_scale = Clock.passage_factor`, `SailClock.time_of_day_h = Clock.time_of_day()`, `SailClock.day_of_year`, `SailClock.paused = Clock.paused`, and `SailClock.latitude_deg` from the current region. Nothing reads `SailClock` yet; 104/105 switch the moved code to it.

### Input

- The game's input actions are renamed to the `sc_` names for the boat and camera actions above (the other game actions keep their names): `steer_left`→`sc_helm_left`, `steer_right`→`sc_helm_right`, `main_trim`→`sc_main_in`, `main_ease`→`sc_main_out`, `jib_trim`→`sc_jib_in`, `jib_ease`→`sc_jib_out`, `jib_furl`→`sc_furl`, `reef_in`→`sc_reef_in`, `reef_out`→`sc_reef_out`, `engine`→`sc_engine`, `throttle_up`→`sc_throttle_up`, `throttle_down`→`sc_throttle_down`, `anchor`→`sc_anchor`, `helm_lock`→`sc_helm_lock`, `cam_left/right/up/down`→`sc_cam_*`, `cam_reset`→`sc_cam_reset`, `view`→`sc_view`, `auto_mode`→`sc_auto`. Update `InputMapTable` rows, every `is_action_*` and `held_time` call, `SHARED_OK`, glyph lookups and help labels. The emitted command names (`engine_toggle`, `reef_in`, …) do not change.
- `ScInput.register_defaults()` holds the default bindings for those actions; `InputSetup.apply_defaults()` calls it first and keeps owning the other actions and the contexts.
- Saved rebinds: `Settings` migrates keys `controls/<pad|keys>/<old name>` to the new name once on load (then saves).
- `RouterBoatInput` (in `autoload/input_router.gd` or a new `ui/input/router_boat_input.gd`) extends `BoatInput` and forwards to `InputRouter`'s getters, `boat_input_active()` and `command`. 105 makes `BoatControls`, `Motor`, `Anchor`, `Autopilot` and the camera read a `BoatInput` instead of `InputRouter`.

### Checks

- **`addon_guard`** (new check job, fast, always runs): fails with the file and line if any file under `addons/sailing_core/` (`.gd`, `.tscn`, `.tres`, `.gdshader`) contains:
  - an autoload name of `project.godot` other than ones the addon declares (today: `Game`, `Clock`, `Settings`, `Events`, `InputRouter`, `Cues`, `LearnProgress`, `QuizHost`), as a whole word;
  - `res://` followed by anything outside `res://addons/sailing_core/` (except `res://addons/gut/` in its tests);
  - any `class_name` declared in a `.gd` file outside `addons/` (the list is built by the script each run, so new game classes are covered automatically), as a whole word.
  `tests/test_addon_guard.sh` creates a temporary file in the addon that says `Events.message` and checks the guard fails, then removes it.
- **`addon_standalone`** (`tools/addon_check.sh`, a check job): makes a temporary directory, writes a minimal `project.godot` (config_version 5, `config/features` 4.7, the plugin enabled, `[autoload]` empty), copies `addons/sailing_core/` and `addons/gut/` in, runs `godot --headless --path <tmp> --import`, then GUT on `res://addons/sailing_core/tests/`, then (once 105 adds it) `addons/sailing_core/demo/sandbox.tscn` headless for 10 s (`--quit-after` with 600 frames at 60 Hz). Fails on any non-zero exit, failing test, or a line containing `SCRIPT ERROR`, `ERROR:` or `Parse Error`. Prints `ADDON STANDALONE PASSED` on success. Until 105, the sandbox step is skipped when the scene doesn't exist.
- `tools/check.sh` runs both jobs in the full check and in `--changed` mode whenever anything under `addons/sailing_core/` changed; GUT shard discovery also looks under `addons/sailing_core/tests/` (moved tests keep their shard by file name).

## 6. Steps

1. Addon folder, plugin, README, LICENSE, text CSV (empty, header only), the five empty Resources.
2. `SailClock` and Clock driving it; tests.
3. `BoatInput`, `ScActionInput`, `ScInput`; action renames across the game; settings migration; `RouterBoatInput`.
4. Guard and standalone checks in `tools/check.sh`; shell test.
5. CLAUDE.md line: "Sailing core addon: addons/sailing_core/ never references game code (Game, Events, Clock, Settings, InputRouter, world/, ui/, data/, game classes); tools/check.sh enforces it. Boat input goes through BoatInput, time through SailClock."
6. Full check, quality gate on the `triangle` and `sailing_day` scenarios: no change.

## 7. Tests

- `test_sail_clock.gd`: standalone `advance(1.0)` 3600 times at day rate 1 moves time of day by 1 h; driven = true ignores `advance`; paused ignores it.
- `test_sc_input.gd`: `register_defaults()` in a clean InputMap creates every action with its default key and pad event; calling it twice adds nothing; `ScActionInput.main_trim()` reads `sc_main_in` strength.
- Game: an old `settings.cfg` with `controls/keys/reef_in` rebound to T loads as `sc_reef_in` → T, and pressing T reefs; every existing test passes; the help overlay shows the same glyphs as before.
- `tests/test_addon_guard.sh` as above; `tools/addon_check.sh` passes.

## 8. Quality gates

`tools/quality.sh --scenario triangle_12 sailing_day`: no metric moves beyond tolerance (this ticket must not change behaviour or look).

## 9. Out of scope

- Moving sim, water, weather, sky (104) and boat, autopilot, camera, sandbox (105). A separate git repository (later).

## 10. Done when

- [ ] Every test passes; `addon_guard` and `addon_standalone` pass; the quality gate shows no change.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#103 Sailing core addon: foundation".
