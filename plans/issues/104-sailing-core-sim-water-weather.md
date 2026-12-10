# 104 Sailing core addon: water, wind, seabed, weather and sky

Milestone: M14 Reusable sailing core · Status: see README

## 1. Goal

Second of three tickets that move the sailing and water code into `addons/sailing_core/` (103 made the frame, 105 moves the boat). This one moves everything that simulates or draws the sea, the wind, the sea floor, the weather and the sky, and cuts every link from those files to game code. Behaviour and look must not change: every existing test keeps passing and the quality baseline does not move.

## 2. Depends on

- 103 (addon frame, `SailClock`, the five Resources, `addon_guard`, `addon_standalone`).

## 3. Files

Move with `git mv` (keep the `.uid` file beside each script; move both together so UIDs stay valid). Paths below are old → new.

| Old | New |
|---|---|
| `sim/waves.gd`, `sim/wind.gd`, `sim/sun.gd`, `sim/geo_util.gd`, `sim/seabed.gd` | `addons/sailing_core/sim/` (same names) |
| `sim/water_config.gd` | `addons/sailing_core/data/sea_state.gd` (class renamed `SeaState`) |
| `sim/wind_config.gd` | `addons/sailing_core/data/wind_settings.gd` (class renamed `WindSettings`) |
| `sim/squall_config.gd` | `addons/sailing_core/data/squall_config.gd` |
| `water/` (all: `fft_ocean.*`, `gerstner_ocean.gd`, `sea_detail.gd`, `backends/`) | `addons/sailing_core/water/` |
| `world/ocean.gd`, `world/ocean.tscn`, `world/horizon_haze.gd` | `addons/sailing_core/water/` |
| `world/weather/weather.gd`, `weather_config.gd`, `weather_kind.gd`, `weather_plan.gd`, `squalls.gd`, `squall_cell.gd` | `addons/sailing_core/weather/` |
| `world/sky/` (`sky_controller.gd`, `celestial.gd`, `clouds3d.gd`) | `addons/sailing_core/sky/` |
| `shaders/ocean.gdshader`, `sky.gdshader`, `clouds3d.gdshader`, `horizon_haze.gdshader`, `wake.gdshader`, `flag.gdshader`, `sail_close.gdshader`, `seabed.gdshader` | `addons/sailing_core/shaders/` |
| `addons/ocean_waves/` (vendored GodotOceanWaves) | `addons/sailing_core/thirdparty/ocean_waves/` (keep its LICENSE; add a line to the addon README naming it, its licence and its upstream URL) |
| `data/water_config.tres`, `data/wind_config.tres`, `data/squall_config.tres` | stay in `data/` (game tuning); the addon gets its own defaults: `addons/sailing_core/data/default_sea_state.tres`, `default_wind_settings.tres`, `default_squall_config.tres`, exact copies of today's values |
| `data/weather/*` | stays in `data/weather/` (game data). `addons/sailing_core/weather/kinds/` gets copies of the weather kind `.tres` files so the sandbox can run alone |

Stays in the game (do not move): `sim/tide.gd`, `sim/current_field.gd`, `sim/wind_map.gd`, `sim/channels.gd`, `sim/nav_util.gd`, `sim/colregs.gd`, `sim/time_config.gd`, `sim/economy/`, `world/weather/rain.*`, `lightning.gd`, `squall_visual.gd`, `world/fog_overlay.gd`, every other shader.

New files:
- `addons/sailing_core/data/seabed_data.gd` (fill the empty `SeabedData` from 103)
- `world/region/seabed_bridge.gd` (game: builds a `SeabedData` from a `RegionData`)
- `world/weather/weather_bridge.gd` (game: connects the addon's weather signals to `Events`)
- `addons/sailing_core/text/sc_en.csv` rows for the moved messages
- Tests moved to `addons/sailing_core/tests/`: `test_waves.gd`, `test_waves_backends.gd`, `test_wind.gd`, `test_sun.gd`, `test_seabed.gd`, `test_weather.gd`, `test_squalls.gd`, `test_sky_controller.gd`. Stay in `tests/`: `test_seabed_real.gd` (reads region files), `test_tide.gd`, `test_wind_map.gd`.

After the move, fix every `res://` path in the game that pointed at a moved file (`grep -rn` for each old path across `.gd`, `.tscn`, `.tres`, `project.godot`, `tools/`, `plans/issues/ref/`); keep `preload` paths exact.

## 4. Interfaces

```gdscript
class_name SeabedData extends Resource
@export var depth_image: Image            # 16-bit depth below LAT + DEPTH_OFFSET_M, in cm (today's region format)
@export var bottom_image: Image           # bottom codes 0..5 (Seabed.CODE_*)
@export var origin: Vector2 = Vector2.ZERO  # world x,z of pixel (0,0)
@export var px_m: float = 5.0
@export var datum_m: float = 0.0
@export var patches: Array[Dictionary] = []  # same dictionaries Seabed builds today from SeabedPatch: {rect, depth, bottom, px_m}
@export var shelter_cell_m: float = 64.0
```

`Seabed` (static, addon):
- `load_data(d: SeabedData) -> void` replaces `load_region(r: RegionData, with_patches)`. Everything `load_region` and `set_maps` read from `RegionData` comes from `d` instead. `static var region: RegionData` is removed; `static var data: SeabedData` takes its place; `has_region()` keeps its name and returns `data != null`.
- `add_patch(...)`, `patch_rects()`, `depth()`, `bottom()`, `shelter()`, textures, grids: unchanged signatures.
- `tide_fn: Callable` (already exists) stays the only tide source; `tide_m()` returns `tide_fn.call(SailClock.sim_time)` if valid, else 0. Remove the `Tide` and `Clock` references.

Game `SeabedBridge` (static):
```gdscript
static func data_for(r: RegionData, with_patches: bool = true) -> SeabedData   # loads the PNGs and SeabedPatch files exactly as load_region does today
static func load_region(r: RegionData, with_patches: bool = true) -> void    # Seabed.load_data(data_for(r, with_patches)); Seabed.tide_fn = Tide's current hook
```
Replace every game call of `Seabed.load_region(` with `SeabedBridge.load_region(`.

`Waves` (static, addon):
- `time` stays, and is set from `SailClock.sim_time` by its caller as today (`World.sim_step` keeps `Waves.time = Clock.sim_time`; that equals `SailClock.sim_time`).
- New `static var current_fn: Callable` (`func(p: Vector2, sim_time: float) -> Vector2`, m/s x,z). `Waves.current(p)` returns `current_fn.call(p, SailClock.sim_time)` if valid, else `Vector2.ZERO`. Remove the `CurrentField` reference. The game sets `Waves.current_fn` where it loads the region (`RegionLoader`), to the same lookup used today, and clears it on unload.
- `config: SeaState` (was `WaterConfig`). If nothing set it, it loads `default_sea_state.tres`.

`Wind`: `config: WindSettings` (was `WindConfig`); default `default_wind_settings.tres`. `RegionLoader.attach_wind(Wind.main)` stays in the game and keeps working through Wind's existing public hooks (shadow / wind-map callables). If `Wind` reads `WindMap` or `RegionData` directly anywhere, replace that with a `Callable` hook set by `RegionLoader` the same way.

`Sun`, `SkyController`, `Celestial`: read `SailClock.time_of_day_h`, `SailClock.day_of_year`, `SailClock.latitude_deg`, `SailClock.sim_time` instead of `Clock`. Any `TimeConfig` value they read becomes an `@export` (or static var) with today's value, and the game sets it from `TimeConfig` at startup.

`Clouds3D`: replace `Settings` with `@export var max_clusters: int` plus `func set_max_clusters(n: int)`; the game's `GraphicsApplier` (or whoever owns graphics settings) calls it on start and on `Settings.changed` for `graphics/clouds`.

Ocean FFT backend: replace the `Game` node lookup with `static var seed_value: int = 0` on the backend, set by the game from `Game.rng_seed(...) + SEED_OFFSET` before the ocean is built (same number as today). Gerstner/FFT ocean scripts: whatever they read from `Region`/`RegionLoader` (water palette, visibility) becomes exported properties set by `RegionLoader` when a region loads.

`Weather` (addon node): signals on the node, and no `Events`, `Game` or `RegionData`:
```gdscript
signal weather_changed(kind_id: StringName)
signal message(key: String, args: Array, level: StringName)   # key is a tr() key; args fill its % slots
signal hurricane_warning(day: int, hhmm: String)
@export var allow_hurricanes: bool = true
func setup(seed_value: int, climate: Dictionary = {}) -> void
```
`climate` holds exactly the region fields `setup` reads today (weather kind weights, seasons, whatever `WeatherPlan` takes from `RegionData`), with the same keys as the `RegionData` properties. `WeatherPlan` takes the same `Dictionary`. TimeConfig values it reads become arguments or exported fields set by the game.

`Squalls`: `setup(wind, seed_value: int)` (the game passes `Game.rng_seed(Game.RNG_SQUALLS)`); `signal message(key, args, level)` replaces `Events.message`.

Game `WeatherBridge` (child of World, or code in `world.gd` next to where weather is set up):
- `weather.allow_hurricanes = Game.mode != &"learn"`; `weather.setup(seed, RegionLoader.climate_of(region))` (add `climate_of` returning the Dictionary).
- Connect `weather_changed` → `Events.weather_changed.emit`, `message` → `Events.message.emit(tr(key) % args, level)` (no `%` when args is empty), `hurricane_warning` → the same `Events.message` text as today. Same for `Squalls.message`.

Text: move the `MSG_WX_CHANGE`, `MSG_HURRICANE`, `MSG_HURRICANE_WARNING`, `MSG_SQUALL` rows (and any other key a moved file uses) to `addons/sailing_core/text/sc_en.csv`, renamed with the `SC_` prefix (`SC_MSG_WX_CHANGE`, …), and update the callers. Weather kind label keys used by moved code get the same treatment. The game's translation import (project settings `internationalization/locale/translations`) gets the addon CSV's `.translation`.

`BoatPhysics` stays in `sim/` until 105, but this ticket removes nothing from it.

## 5. Behaviour

Nothing visible changes. The rules from 103 apply: after this ticket, `tools/check.sh` job `addon_guard` passes with all moved files in the addon. If a moved file still needs something from the game, add a hook (exported property, `Callable` static var, or signal) and have the game set or connect it; never reference the game from the addon.

## 6. Steps

1. `git mv` the files in the table, with their `.uid` files. Fix every path. Open nothing in the editor: run `godot --headless --import` to refresh the cache, then the full check, before changing any code (only paths may break here).
2. Class renames `WaterConfig`→`SeaState`, `WindConfig`→`WindSettings` across code and the `.tres` files' `script_class`/`ext_resource` lines; create the three `default_*.tres` copies.
3. `SeabedData` + `Seabed.load_data` + `SeabedBridge`; `Waves.current_fn`; switch to `SailClock`.
4. Sun, sky, clouds, ocean backends: replace game refs with exports/hooks; game sets them.
5. Weather and squalls: node signals, `climate` Dictionary, `WeatherBridge`; text keys.
6. Move the tests listed in section 3; fix their paths. Tests that used `Clock` to set time now set `SailClock` (or both, where they test the game's wiring).
7. `addon_guard` and `addon_standalone` pass; full check; quality gate.

## 7. Tests

- All moved tests pass from `addons/sailing_core/tests/` in the standalone project (`tools/addon_check.sh`), not only in the game.
- New `addons/sailing_core/tests/test_seabed_data.gd`: a 4×4 `SeabedData` with known depths gives the same `Seabed.depth()` and `bottom()` at 6 points as building the same maps the old way; `tide_fn` returning 1.5 lowers depth by 1.5 m; no data → `STUB_DEPTH_M`.
- New `test_waves.gd` case: `current_fn` set → `Waves.current(p)` returns it; unset → zero.
- New `test_weather.gd` case: `allow_hurricanes = false` never picks hurricane in 2000 plan rolls; `weather_changed` is emitted on change (watch_signals).
- Game: `tests/test_seabed_real.gd` (through `SeabedBridge`) gives the same depths as before at its sample points; Learn mode still never gets a hurricane; a weather change still shows the same message text in the HUD (existing test or a new one in `tests/test_weather_bridge.gd`).

## 8. Quality gates

`tools/quality.sh --scenario triangle_12 sailing_day`: no metric moves beyond tolerance and the vision judge reports no change in water, sky or clouds against the approved baseline (this ticket must not change behaviour or look).

## 9. Out of scope

- The boat, sails, motor, anchor, autopilot, camera, `BoatPhysics`, hull contact, the demo sandbox (105).
- Rain, lightning and squall curtains (game visuals; they read the addon's `Weather` state through its public getters).
- Any tuning change.

## 10. Done when

- [ ] Every test passes in the game and in the standalone addon project; `addon_guard` and `addon_standalone` pass; the quality gate shows no change.
- [ ] No file outside `addons/sailing_core/` still references a moved file's old path (`grep -rn` for each old path is empty).
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#104 Sailing core addon: water, wind, seabed, weather, sky".
