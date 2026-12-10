# 01 Project skeleton, Clock, TimeConfig, stub Seabed, check script

Milestone: M1 Core sailing · Status: see README

## 1. Goal

Turn the throwaway proof of concept into a clean Godot 4.7 project that every later ticket builds on. The player gets nothing visible yet beyond an empty ocean-coloured scene, but after this ticket the project has its folders, its autoloads, a two-clock time system that every rule in the game reads, a seabed stub with the final API, a test runner and one script (`tools/check.sh`) that tells you whether the build is healthy.

## 2. Depends on

Nothing. This is the first ticket.

## 3. Files

Create (paths from the repo root):

- `poc/` — the whole proof of concept moved here (step 2), plus `poc/.gdignore` (empty file) so Godot ignores it.
- `project.godot` — new, written by hand (step 3).
- `.gitignore`, `.gitattributes`, `.gdlintrc`
- `README.md` (replace the PoC README; keep the PoC one as `poc/README.md`), `CREDITS.md`, `LICENSE`
- `autoload/game.gd`, `autoload/clock.gd`, `autoload/settings.gd`, `autoload/events.gd`
- `sim/time_config.gd` (class `TimeConfig`), `data/time_config.tres`
- `sim/seabed.gd` (class `Seabed`)
- `sim/geo_util.gd` (class `GeoUtil`)
- `data/text/en.csv` (+ the `en.en.translation` import Godot generates; it is git-ignored and rebuilt by `--import`)
- `world/world.tscn`, `world/world.gd` (empty play scene, set as main scene)
- `boat/`, `ui/`, `audio/`, `shaders/`, `tests/` folders (each with a `.gdkeep` empty file until used)
- `addons/gut/` (GUT test framework, step 6)
- `tests/test_clock.gd`, `tests/test_seabed.gd`, `tests/test_geo_util.gd`, `tests/test_time_config.gd`
- `tools/check.sh` (executable)
- `CLAUDE.md` already exists or is added by this ticket (step 1); do not remove it.

## 4. Interfaces

```gdscript
# sim/time_config.gd
class_name TimeConfig extends Resource
@export var cruise_day_rate: float = 24.0        # game seconds per real second in Cruise (12 until ticket 99)
@export var learn_day_rate: float = 1.0          # game seconds per real second in Learn
@export var passage_speeds: Array[int] = [2, 4, 8, 16]
@export var passage_allowed: bool = true
@export var passage_stop_shoal_m: float = 300.0
@export var weather_step_game_h: float = 3.0
@export var skip_targets: Array[StringName] = [&"sunrise", &"midday", &"sunset", &"nightfall"]
@export var start_time_game_h: float = 8.0
@export var start_day_of_year: int = 60          # 1 March
@export var moon_phase_day1: float = 0.25        # first quarter
```

```gdscript
# autoload/clock.gd   (autoload name: Clock)
extends Node
signal day_changed(day: int)
var config: TimeConfig                 # loaded from res://data/time_config.tres in _ready()
var sim_time: float = 0.0              # real seconds of play (physics, waves, wind noise, fuel, holds)
var game_time: float = 0.0             # game seconds since day 1 00:00
var day_rate: float = 24.0             # game seconds per real second; set from config by set_mode() (12 until ticket 99)
var passage_factor: int = 1            # 1 normally; 2/4/8/16 in passage mode (ticket 55)
var paused: bool = false               # true while a pausing screen is open (ticket 50)
func set_mode(mode: StringName) -> void          # &"cruise" -> config.cruise_day_rate, &"learn" -> config.learn_day_rate
func advance(real_dt: float) -> void             # called once per physics tick by Game; does nothing while paused
func time_of_day() -> float                      # game hours 0..24
func day() -> int                                # 1-based
func set_start(day_of_year_unused: int, hour: float) -> void   # game_time = hour * 3600, sim_time = 0
func skip_game_seconds(s: float) -> void         # moves game_time only (tow, skip time)
func to_dict() -> Dictionary                     # {"sim_time": float, "game_time": float}
func from_dict(d: Dictionary) -> void
```

`advance(dt)`: `sim_time += dt`; `game_time += dt * day_rate`; emits `day_changed` when `day()` increases. (Ticket 55 changed this: `advance` no longer multiplies by `passage_factor`; `World.sim_step` repeats its inner step `passage_factor` times instead.)

```gdscript
# sim/seabed.gd
class_name Seabed extends RefCounted
enum Bottom { SAND, MUD, CORAL, ROCK, WEED, LAND }
static func depth(p: Vector2) -> float    # metres of water below mean sea level at world (x, z); stub: 50.0
static func bottom(p: Vector2) -> Bottom  # stub: Bottom.SAND
static func holding_factor(b: Bottom) -> float  # SAND 1.0, MUD 0.8, CORAL 0.4, ROCK 0.25, WEED 0.5, LAND 0.0
# Test and scenario hooks: when set, depth()/bottom() return these instead (tests, triangle course, quality scenarios)
static var depth_override: Callable = Callable()   # func(p: Vector2) -> float
static var bottom_override: Callable = Callable()  # func(p: Vector2) -> Seabed.Bottom
```

Ticket 54 replaces the stub bodies with real region data behind exactly this API. Nothing may call anything else on the seabed.

```gdscript
# sim/geo_util.gd
class_name GeoUtil extends RefCounted
static var origin_lat_deg: float = 15.0
static var origin_lon_deg: float = -61.0
static func to_latlon(p: Vector2) -> Vector2     # returns (lat_deg, lon_deg); Vector2 is single precision (~1e-6 deg, ~0.1 m)
static func to_lat_deg(p: Vector2) -> float      # double-precision latitude, use when precision matters
static func to_lon_deg(p: Vector2) -> float      # double-precision longitude
static func from_latlon(lat_deg: float, lon_deg: float) -> Vector2
```

Formula (local equirectangular): `x = (lon − lon0) · 111320 · cos(lat0)`, `z = −(lat − lat0) · 110574` (north is −Z).

```gdscript
# autoload/events.gd  (autoload name: Events) — signal bus only, no logic
signal message(text: String, kind: StringName)   # kind: &"info", &"warning", &"alarm"
signal docked(dock_id: StringName)
signal cast_off()
signal grounded(severity: float)                 # severity = impact speed / 3 m/s, clamped 0..1
signal anchor_state_changed(state: int)
signal weather_changed(kind: StringName)
signal contract_completed(id: StringName)
```

```gdscript
# autoload/game.gd  (autoload name: Game)
extends Node
var seed_text: String = "1234"
var seed: int = 1234
var mode: StringName = &"cruise"   # &"cruise" or &"learn"
func set_seed(text: String) -> void   # digits only -> int(text); any other text -> hash(text)
func rng_seed(offset: int) -> int     # seed + offset; every random source uses its own fixed offset
func _physics_process(delta: float) -> void   # clamps delta to 0.1, then Clock.advance(delta)
```

Fixed RNG offsets (used by later tickets; define them now as constants in `game.gd`): `RNG_WIND = 101`, `RNG_WEATHER = 202`, `RNG_ISLANDS = 303`, `RNG_MARKET = 404`, `RNG_TRAFFIC = 505`, `RNG_WILDLIFE = 606`, `RNG_SQUALLS = 707`.

```gdscript
# autoload/settings.gd  (autoload name: Settings)
extends Node
const PATH := "user://settings.cfg"
var cfg: ConfigFile
func get_value(section: String, key: String, default: Variant) -> Variant
func set_value(section: String, key: String, value: Variant) -> void   # sets and saves immediately
```

If the file is missing or fails to parse, start from an empty ConfigFile and save it (a corrupt settings file is replaced by defaults).

## 5. Behaviour

- **Godot project settings** (in `project.godot`):
  - `application/config/name = "Sailing Sim"`, `application/run/main_scene = "res://world/world.tscn"`.
  - `physics/common/physics_ticks_per_second = 60`, `physics/common/max_physics_steps_per_frame = 8`.
  - `display/window/size/viewport_width = 1280`, `viewport_height = 800`, stretch mode `canvas_items`, aspect `expand`.
  - Rendering method Forward+ (the Deck runs it); `rendering/textures/canvas_textures/default_texture_filter` linear.
  - Autoloads in this order: `Game`, `Clock`, `Settings`, `Events` (paths under `res://autoload/`).
  - `internationalization/locale/translations` includes `res://data/text/en.en.translation` (Godot 4 names CSV imports `<file>.<locale>.translation`); fallback locale `en`.
- **Two clocks** (the core time rule of the game, used by every later ticket):
  - `Clock.sim_time` is real seconds of play. Physics, waves, wind gust noise, sea-state ramps, fuel burn, engine hours, hold timers, hoist and reef timers, auto-sail retries and the ship's log read it.
  - `Clock.game_time` is game seconds since day 1 00:00 and advances `day_rate` game seconds per real second (24 in Cruise since ticket 99, so one game day = 1 real hour; it was 12 (2 real hours) before; 1 in Learn). Sun, moon, sky, weather steps, tides, markets, contracts and forecasts read it.
  - Physics is never shown sped up. `passage_factor` is 1 except in passage mode (ticket 55), which hides the 3D view.
  - Both clocks stop while `Clock.paused` is true.
  - `time_of_day() = fmod(game_time / 3600.0, 24.0)`; `day() = int(game_time / 86400.0) + 1`.
  - Nothing in the game reads `Time` or keeps its own timer for game logic.
- **Frame robustness:** `Game._physics_process` clamps `delta` to 0.1 s before using it.
- **Seed:** `Game.set_seed("1234")` → 1234; `Game.set_seed("trade winds")` → `hash("trade winds")`.
- **Text:** `data/text/en.csv` has header `keys,en`. Add the first keys now: `APP_TITLE,Sailing Sim` and `MSG_PAUSED,Paused`. Every player-facing string in every later ticket gets a key here and is shown with `tr("KEY")`.
- **world.tscn:** a `Node3D` named `World` with a `WorldEnvironment` (plain blue-grey sky colour #8fb8d8, ambient light from sky), a `DirectionalLight3D` named `Sun` (rotation −50° X, 30° Y, energy 1.0, shadows on), and a placeholder flat `MeshInstance3D` plane 2 km square in #1d6f9a at y = 0 so the screen is not empty. Ticket 02 replaces the plane.
- **Licence and docs:** `LICENSE` = "Copyright (c) 2026 Yoeun. All rights reserved." (all rights reserved until decided). `CREDITS.md` lists GUT (MIT) and Barlow fonts (OFL, added in ticket 11). `README.md`: one paragraph on the game, how to run (`godot --path .`), how to test (`tools/check.sh`), and a pointer to `plans/issues/README.md`.

## 6. Steps

1. **Snapshot the PoC.** On `main` (the repo has no commits yet): if `CLAUDE.md` is missing, create it with the text in "CLAUDE.md content" below. `git add -A && git commit -m "Proof of concept snapshot"` then `git tag poc-final`. Then create the branch `issue/01-project-skeleton`.
2. **Move the PoC aside.** `git mv` `project.godot`, `scenes/`, `scripts/`, `shaders/`, `README.md` and `.gitattributes` into `poc/`. Delete the `.godot/` cache folder. Add `poc/.gdignore` (empty). Keep `plans/` and `CLAUDE.md` at the root.
3. Write the new `project.godot`, `.gitignore` (`.godot/`, `*.translation`, `tests/quality/out/`, `.DS_Store`, `export/`), `.gitattributes` (`* text=auto eol=lf`, `*.png binary`, `*.exr binary`, `*.wav binary`, `*.ogg binary`).
4. Create the folders and the autoloads, `TimeConfig` + `data/time_config.tres` (default values above), `Seabed`, `GeoUtil`, `en.csv`, `world.tscn`.
5. Open the project once headless so Godot imports: `$GODOT --headless --path . --import` (or `--editor --quit` if `--import` is not available in this build).
6. **GUT:** download the latest GUT 9.x release for Godot 4 from github.com/bitwes/Gut/releases and copy its `addons/gut` folder into `addons/gut`. Enable the plugin in `project.godot`. Add `.gutconfig.json` at the root: `{"dirs": ["res://tests/"], "include_subdirs": true, "prefix": "test_", "suffix": ".gd", "should_exit": true, "log_level": 1}`.
7. **gdtoolkit:** `pip3 install --user "gdtoolkit==4.*"` (if not installed). `.gdlintrc`: start from `gdlint --dump-default-config`, then set `max-line-length: 110`, `max-file-lines: 1200`, `max-public-methods: 40`, `function-arguments-number: 10`, and add `excluded_directories: !!set {.git: null, addons: null, poc: null, .godot: null}`.
8. **`tools/check.sh`:** bash, `set -euo pipefail`. `GODOT="${GODOT:-godot}"`; if `godot` is not on the PATH and `/Applications/Godot.app/Contents/MacOS/Godot` exists, use that. Steps, each printing a header:
   1. `gdformat --check $(git ls-files '*.gd' | grep -v '^addons/' | grep -v '^poc/')`
   2. `gdlint` on the same file list.
   3. `"$GODOT" --headless --path . --import` (quiet) then `"$GODOT" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=.gutconfig.json -gexit`; fail if the exit code is non-zero or the output contains `SCRIPT ERROR` or `Parse Error`.
   4. For each of `tests/triangle.tscn` and `tests/smoke.tscn` that exists (ticket 12 and later add them): `"$GODOT" --headless --path . res://tests/<name>.tscn -- --ci`; fail on non-zero exit.
   5. Print `CHECK PASSED` at the end.
9. Write the four test files (section 7) and make `tools/check.sh` pass.
10. Run the project windowed once (`$GODOT --path .`) to confirm the placeholder scene shows with no errors.

**CLAUDE.md content** (create if missing, keep if present):

```
# Sailing sim
Godot 4.7 + GDScript. All work is driven by tickets in plans/issues/.
To build: read plans/issues/README.md and follow "How to build a ticket" exactly.
Run tools/check.sh before every merge. Never edit poc/ (old proof of concept, read only).
```

## 7. Tests

`tests/test_clock.gd` (extends `GutTest`; set `Clock.paused = false`, `sim_time = 0`, `game_time = 0`, `passage_factor = 1` in `before_each`):

- `set_mode(&"cruise")`, call `advance(1.0/60.0)` 3600 times (60 s) → `sim_time` = 60 ± 1e-6, `game_time` = 720 ± 1e-4.
- With `config.cruise_day_rate = 24`, `set_mode(&"cruise")`, 60 s → `game_time` = 1440. Restore the loaded config value after (24 since ticket 99).
- `set_mode(&"learn")`, 60 s → `game_time` = 60.
- `paused = true`, 60 s → both unchanged.
- `passage_factor = 16`, 1 s of `advance` → still `sim_time` 1, `game_time` 12 (ticket 55; the ×16 clock test is in `tests/test_passage.gd`, through `World.sim_step`).
- `game_time = 86400 * 2 + 3600 * 18.5` → `day()` = 3, `time_of_day()` = 18.5.
- `day_changed` is emitted exactly once when `game_time` crosses 86400.
- `to_dict()` then `from_dict()` restores both clocks exactly.
- Sunrise to sunrise at `day_rate` 12 is 7200 real s (formula check: 86400 / 12).

`tests/test_seabed.gd`: `depth(Vector2(123, -456))` = 50; with `depth_override` set to a slope function, `depth()` returns its value, and clearing it returns 50; `bottom(...)` = SAND; `holding_factor` returns the five values above.

`tests/test_geo_util.gd`: `to_latlon(Vector2.ZERO)` = (15, −61); a point 1852 m north (`Vector2(0, -1852)`) gives `to_lat_deg` = 15 + 1852/110574 within 1e-9 (and `to_latlon(...).x` within 2e-6, single precision); round trip `from_latlon(to_lat_deg(p), to_lon_deg(p))` = p within 1 mm, and via the Vector2 `to_latlon` within 0.5 m, for 10 random points within 20 km.

`tests/test_time_config.gd`: loading `res://data/time_config.tres` gives every default value listed in section 4; `Game.set_seed("1234")` → 1234, `Game.set_seed("abc")` → `hash("abc")`.

## 8. Quality gates

None (no physics or visuals yet).

## 9. Out of scope

- Water, wind, boat: tickets 02, 03, 04.
- Debug panel F4 for editing `TimeConfig` live: ticket 67.
- Pause menu and `Clock.paused` being set by screens: ticket 50.
- Sun position from latitude and day of year, skip time: ticket 14.
- Real seabed from region images: ticket 54.
- Save files: ticket 25.

## 10. Done when

- [x] PoC committed as "Proof of concept snapshot" and tagged `poc-final`; PoC lives in `poc/` with `.gdignore`.
- [x] `godot --path .` opens the placeholder scene with no errors or warnings in the output.
- [x] All interfaces above exist with static types.
- [x] `tools/check.sh` prints `CHECK PASSED`.
- [x] Ticket status set to done in `plans/issues/README.md`; squash-merged into main as "#01 Project skeleton, Clock, TimeConfig, stub Seabed, check script".
