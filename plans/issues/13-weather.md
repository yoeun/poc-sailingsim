# 13 Weather kinds and weather plan

Milestone: M2 Weather and sky · Status: see README

## 1. Goal

The weather changes on its own through the game day: sunny, partly cloudy, cloudy, rain, stormy and (rarely, always forecast a day ahead) hurricane. Each kind sets the wind, the sea, the light, the fog and the rain, and changes blend smoothly, never popping. The whole next game day of weather is rolled in advance from the seed, so a forecast (ticket 40) can show it and a save reproduces it. A weather pill top-right shows the current kind.

## 2. Depends on

- 02: `Waves` sea state follows the wind on its own (no change needed).
- 03: `Wind.main.set_target(from, speed, gustiness)`.
- 01: `Clock.game_time`, `TimeConfig.weather_step_game_h` (3), `Game.rng_seed(Game.RNG_WEATHER)`, `Events.weather_changed`.
- 11: HUD `slot_top_right` for the weather pill.
- 68: quality loop (scenario `weather_cycle`).

## 3. Files

- `world/weather/weather_kind.gd` (class `WeatherKind`, Resource), `data/weather/sunny.tres`, `partly_cloudy.tres`, `cloudy.tres`, `rain.tres`, `stormy.tres`, `hurricane.tres`
- `world/weather/weather_config.gd` (class `WeatherConfig`), `data/weather/tropical.tres` (region mix and prevailing wind until ticket 54 moves it into the region file)
- `world/weather/weather.gd` (class `Weather`, Node under World; autoload-free, reachable as `Weather.main`)
- `world/weather/weather_plan.gd` (class `WeatherPlan`, RefCounted)
- `ui/hud/weather_pill.gd`
- `world/world.gd` (create Weather; call `weather.tick(dt)` in `sim_step` after `Clock.advance`)
- `ui/debug/weather_page.gd` (replace ticket 67's wind sliders with the six kinds, "Next step now", and "Force hurricane warning")
- `data/text/en.csv`
- `tests/test_weather.gd`

## 4. Interfaces

```gdscript
class_name WeatherKind extends Resource
@export var id: StringName
@export var label_key: String
@export var index: int                 # 0 sunny … 5 hurricane (the Markov ladder)
@export var cloud_cover: float
@export var overcast: float
@export var darkness: float
@export var rain: float
@export var wind_kn: float
@export var gustiness: float
@export var fog_density: float
@export var lightning_per_min: float
```

| Kind | Cloud cover | Overcast | Darkness | Rain | Wind (kn) | Gustiness | Fog density | Lightning /min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sunny | 0.05 | 0 | 0 | 0 | 11 | 0.6 | 0.0018 | 0 |
| Partly cloudy | 0.45 | 0.15 | 0 | 0 | 13 | 0.8 | 0.0020 | 0 |
| Cloudy | 0.85 | 0.7 | 0.15 | 0 | 15 | 0.9 | 0.0026 | 0 |
| Rain | 1.0 | 0.85 | 0.35 | 0.6 | 18 | 1.1 | 0.0050 | 0 |
| Stormy | 1.0 | 0.95 | 0.55 | 1.0 | 32 | 1.3 | 0.0080 | 3 |
| Hurricane | 1.0 | 1.0 | 0.7 | 1.0 | 75 | 1.5 | 0.0120 | 6 |

```gdscript
class_name WeatherConfig extends Resource
@export var mix: Dictionary = {&"sunny": 0.35, &"partly_cloudy": 0.30, &"cloudy": 0.15, &"rain": 0.13, &"stormy": 0.06, &"hurricane": 0.01}
@export var prevailing_from_deg: float = 75.0
@export var dir_drift_deg: float = 20.0
@export var p_stay: float = 0.60
@export var p_step: float = 0.35         # split evenly up/down; all to the one direction at an end of the ladder
@export var p_jump: float = 0.05         # pick by the mix
@export var plan_steps: int = 8          # 8 × 3 game h = 24 game h ahead
@export var no_hurricane_days: int = 3
@export var visual_blend_per_s: float = 0.03   # real seconds
```

```gdscript
class_name Weather extends Node
static var main: Weather
signal kind_changed(kind: WeatherKind)
signal hurricane_warning(arrives_game_time: float)
signal hurricane_arrived()
var current: WeatherKind
var target: WeatherKind
var blend: float = 1.0                 # 0..1 visual blend from previous to target
var plan: WeatherPlan
var locked: bool = false               # Learn lessons and scenarios fix the weather
# blended outputs (read by sky 15, rain 16, squalls 17, environment)
var cloud_cover: float; var overcast: float; var darkness: float; var rain: float; var fog_density: float; var lightning_per_min: float
func tick(dt: float) -> void
func set_kind_now(id: StringName, wind_from_deg: float = NAN) -> void    # tests, scenarios, lessons (no blend)
func set_kind(id: StringName) -> void                                    # blends
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void
```

```gdscript
class_name WeatherPlan extends RefCounted
var steps: Array[Dictionary] = []      # [{ "at_game_time": float, "kind": StringName, "wind_from_deg": float }] next 8 steps
var rng: RandomNumberGenerator
func _init(seed: int) -> void
func roll_next(prev_kind: StringName, at_game_time: float, day: int) -> Dictionary
func forecast(from_step: int) -> Array[Dictionary]   # what ticket 40 shows: each block has a seeded 10% chance of showing one step off
```

## 5. Behaviour

- **Steps:** every `TimeConfig.weather_step_game_h` (3) game hours (15 real minutes at day rate 12) the weather moves to the next planned step. At start the plan is filled with 8 steps (24 game hours) from the seed; whenever a step is consumed, one more is rolled at the end, so the plan always reaches 24 game hours ahead and reality always follows the plan.
- **Markov roll** (`roll_next`): stay 60%; move one step up or down the ladder (sunny … hurricane) about 35%; jump to a kind drawn from the region mix 5%. Wind direction for the step: prevailing (075°) + uniform(−20°, +20°).
  (Corrected in 13: the rung move is weighted toward the mix, a Metropolis–Hastings step: propose up or down half each (the one way at an end of the ladder), accept with min(1, mix ratio × proposal ratio), else stay; the share of rolls that try a rung move is set so the overall stay rate is `p_stay`. The plain 17.5%/17.5% walk settles near 16/27/21/17/13/6% whatever the mix, so hurricanes came six times and stormy twice as often as the mix and sunny half as often, which fails the ±40% test below, and a region without hurricanes in its mix would still get them.)
- **Hurricane rules:** never in the first 3 game days (re-roll as Stormy). A hurricane may only enter the plan as a newly rolled step at the end, which is 24 game hours ahead, so it always comes with a 24 h warning: emit `hurricane_warning(at)` and send the message "Hurricane warning: arrives Day 4 around 09:00. Seek shelter in a harbour" (alarm). The HUD shows a "Seek shelter" banner (in `slot_objective`, red) from the warning until it arrives, unless docked. When it arrives emit `hurricane_arrived`; ticket 56 handles the free tow for a boat at anchor or sailing (until then, just the message "Hurricane! Head for harbour").
- **Changing kind:** wind ramps over 90 real seconds through `Wind.main.set_target(from, kind.wind_kn × 0.514444, kind.gustiness)`. The visual parameters (cloud cover, overcast, darkness, rain, fog density, lightning rate) blend from the previous kind toward the new one at 0.03 per real second (33 s for a full change), linear in `blend`, never a jump.
- **Environment:** this ticket owns the `WorldEnvironment`. Fog: depth fog on, density = blended `fog_density`, colour from the sky horizon (ticket 15 sets it; until then #9fb7c6 mixed toward #59656d by `darkness`). Ambient light energy × (1 − 0.6 × darkness). Volumetric fog off (Deck).
- **Fog is not a weather kind in Cruise:** the heavy fog overlay is Learn only (lesson C12, ticket 62).
- **Locked weather:** Learn lessons and quality scenarios call `set_kind_now` and set `locked = true`, which stops the Markov steps.
- **Polar above 20 kn:** `Polars` already uses the 20 kn row above 20 kn.
- **Weather pill** (in the HUD's `slot_top_right`, right of the clock pill from ticket 14): a 20 px icon (sun, sun with cloud, cloud, cloud with rain, cloud with lightning, hurricane spiral; simple vector shapes) and the kind name, panel style, 15 px text. During a change it shows the target kind.
- **Messages:** on each kind change: "Weather: Rain" (info); Stormy and Hurricane as warning/alarm. Keys `WX_SUNNY`, `WX_PARTLY_CLOUDY`, `WX_CLOUDY`, `WX_RAIN`, `WX_STORMY`, `WX_HURRICANE`, `MSG_WX_CHANGE`, `MSG_HURRICANE_WARNING`, `MSG_HURRICANE`, `BANNER_SEEK_SHELTER`.
- **Save:** current, target, blend, plan steps, RNG state (`rng.state`), locked.
- **Debug:** K cycles kinds with `set_kind` (kept from the proof of concept); the pause menu's debug Weather page lists the six kinds, "Next step now" and "Force hurricane warning".

- **Region (corrected in 13):** ticket 54 is done, so a loaded region's `weather_mix` and `prevailing_from_deg` replace `tropical.tres`'s (open water and tests use `data/weather/tropical.tres`).
- **Sea phases (ticket 02 fix, found by this ticket's gate):** the Gerstner phase `k (d·p) − ω t` jumped whenever the sea state changed late in a run (ω t with t in the thousands of seconds): after a weather change the waves raced and the measured peak period was off by up to a second. `Waves.wave_phase` (per component) is rebased in `update_sea_state` so the phase stays continuous at `Waves.phase_anchor` (the boat; World.sim_step sets it); the ocean shader takes the same offsets (`wave_phase[4]`), World start resets them, `SimSnapshot` saves them.
- **Until tickets 14 and 15:** the background colour greys toward the fog colour with overcast (half fogged at the horizon), and the sun's energy is × (1 − 0.75 × overcast) (`Weather.sun_factor`); the sky and sun tickets take these over.

## 6. Steps

1. `WeatherKind` resources and `WeatherConfig`.
2. `WeatherPlan` with tests; `Weather` stepping, blending, wind targets, environment fog and ambient.
3. Hurricane warning and banner; pill; messages; debug page and K.
4. Quality scenario `weather_cycle` (defined in ticket 68) runs; fix and tune.

## 7. Tests (`tests/test_weather.gd`)

- Same seed → identical plan for 30 game days; different seed differs.
- Over 10,000 simulated steps from sunny: the long-run frequency of each kind is within ±40% (relative) of the region mix; the stay rate is 60% ± 3%.
- No hurricane in steps that fall in game days 1–3; every hurricane step was announced by `hurricane_warning` at least 24 game hours (8 steps) before it.
- A step at day rate 12 happens every 900 real seconds; at day rate 24 every 450.
- Blend: changing sunny → stormy, `cloud_cover` never changes by more than 0.03 × dt per tick and reaches 1.0 after 33.3 s ± 0.1 (blend at 0.03 per s); wind reaches 32 kn after 90 s.
- Save mid-blend and mid-plan, load: the next 5 steps and the blended values match an unbroken run.
- `locked = true`: 2 game days pass with no change.

## 8. Quality gates

Run `tools/quality.sh --ticket 13` (scenario `weather_cycle`):

- Each kind's wind, sea, rain and light reach their targets within the ramp time; no visible step change (no frame-to-frame change over 5% in sky brightness, fog density or rain rate).
- Water targets (ticket 02) are re-measured in this scenario: significant wave height and period per wind.
- Rubric "Weather": each kind is recognisable from one still (rain and lightning visuals arrive in 16, the sky in 15: score only what exists).
- How it is measured (13): the boat lies with bare poles on a mooring at the origin (the script holds its position, so the wave period at the boat has no Doppler shift). Hs and Tp are taken from the water height at the boat over each kind's last 5 min, interpolated by the mean TWS at the boat; kinds whose wind is outside the 6–23 kn table (stormy, hurricane) have no target, and a window where the sea is still catching up with the wind (mean `sea_scale` over 15% off; the sunny after the hurricane) is left to `weather_ramp`, which checks each kind's wind within the 90 s ramp, the visuals within 33.3 s, the sea within the ramp + 3 time constants (15% of the target or of the change), and no 10 Hz step over 5% of full scale in sky brightness, light, fog or rain.

## 9. Out of scope

- Sky shader and clouds: 15. Sun and moon: 14. Rain and lightning visuals: 16. Squalls: 17. Forecast screen: 40. Free hurricane tow: 56. Weather in the region file: 54 (moves `tropical.tres` values there).

## 10. Done when

- [x] Tests pass; the quality gate passes; the weather changes by itself in play and the pill shows it.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#13 Weather kinds and weather plan".
