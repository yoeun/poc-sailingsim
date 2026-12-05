# 03 Wind model

Milestone: M1 Core sailing · Status: see README

## 1. Goal

The wind feels alive the way it does on a real boat: it shifts a few degrees back and forth, it builds and fades over minutes, and gusts roll down the water toward you. Everything (sails, sea state, auto-sail, HUD, later the gust warning and wind lines on the chart) reads the wind through one function, so island shadows and squalls can be layered in later without touching the readers. The same seed always gives the same wind.

## 2. Depends on

- 01: `Game.rng_seed()` and `Game.RNG_WIND`, `Clock.sim_time`, folders, check script.
- 02 is not required, but if it is done, this ticket wires the wind into `Waves.update_sea_state` (step 5).

## 3. Files

- `sim/wind.gd` (class `Wind`, a RefCounted model, stepped by its owner)
- `sim/wind_config.gd` (class `WindConfig`), `data/wind_config.tres`
- `world/world.gd` (creates and steps the wind)
- `tests/test_wind.gd`

## 4. Interfaces

```gdscript
# sim/wind_config.gd
class_name WindConfig extends Resource
@export var shift_amp_deg: float = 12.0      # persistent shift
@export var shift_freq_hz: float = 0.004
@export var osc_amp_deg: float = 5.0         # oscillation
@export var osc_freq_hz: float = 0.05
@export var swell_amp: float = 0.15          # speed swell, fraction
@export var swell_freq_hz: float = 0.006
@export var gust_amp: float = 0.35           # gusts, fraction, positive half only
@export var gust_freq_hz: float = 0.07       # tuning knob 0.02–0.10 (see quality gates)
@export var ramp_time_s: float = 90.0        # real seconds to move to a new target
@export var sail_height_m: float = 6.0
```

```gdscript
# sim/wind.gd
class_name Wind extends RefCounted
static var main: Wind                         # the wind of the running World; set by world.gd
var config: WindConfig
var t: float = 0.0                            # model time, real seconds (advanced by step)
var base_from: float                          # radians, compass, where the wind blows FROM
var base_speed: float                         # m/s at 10 m
var gustiness: float = 0.6
func _init(seed: int, from_rad: float, speed_mps: float, gustiness_: float = 0.6) -> void
func set_target(from_rad: float, speed_mps: float, gustiness_: float) -> void   # ramps over ramp_time_s
func set_now(from_rad: float, speed_mps: float, gustiness_: float) -> void      # no ramp (tests, load)
func step(dt: float) -> void
func velocity_at(p: Vector2) -> Vector2       # air velocity at 10 m (where the air GOES), m/s, x/z
func speed_from_at(p: Vector2) -> Vector2     # (speed m/s, from radians) at 10 m, convenience
static func at_height(v10: Vector2, h: float) -> Vector2   # v10 × (h / 10) ^ (1/7)
var extra_fields: Array[Callable] = []        # later layers: func(p: Vector2, t: float, v: Vector2) -> Vector2
func to_dict() -> Dictionary                  # t, base, targets, ramp progress (noise is seeded, so t is enough)
func from_dict(d: Dictionary) -> void
```

## 5. Behaviour

**Base wind and ramps.** `set_target` stores the start values and the target; over `ramp_time_s` (90 real s) the current base direction, speed and gustiness move linearly from start to target (direction the shortest way round). A new `set_target` during a ramp starts from the current values.

**Noise layers.** Four `FastNoiseLite` instances, type `TYPE_SIMPLEX_SMOOTH`, `frequency = 1.0`, seeds `seed + 0`, `seed + 1`, `seed + 2`, `seed + 3` where `seed` is passed in (world.gd passes `Game.rng_seed(Game.RNG_WIND)`). Each is sampled 1-D as `n_i(x) = noise_i.get_noise_1d(x)`, values about −1..1.

For a point p, let `dir_to = Vector2(sin(base_from + π), −cos(base_from + π))` (where the air goes) and the travel time `τ(p) = dot(p, dir_to) / max(base_speed, 1.0)`, so gusts and swells move downwind across the water at the wind speed. With `g = gustiness`:

- persistent shift `Δθ₁ = deg_to_rad(shift_amp_deg) × g × n₀(t × shift_freq_hz)` (whole area, no τ)
- oscillation `Δθ₂ = deg_to_rad(osc_amp_deg) × g × n₁(t × osc_freq_hz)` (whole area)
- speed swell `s₁ = swell_amp × g × n₂((t − τ) × swell_freq_hz)`
- gust `s₂ = gust_amp × g × max(0, n₃((t − τ) × gust_freq_hz))`

`from = base_from + Δθ₁ + Δθ₂`, `speed = base_speed × (1 + s₁ + s₂)`, and `velocity_at(p)` returns `speed × Vector2(sin(from + π), −cos(from + π))`, then applies each Callable in `extra_fields` in order (ticket 22 adds island shadows, ticket 17 adds squalls). With no extra fields the result is the same everywhere except for the gust and swell travel delay.

**Height.** Wind is stored as 10 m wind, like a forecast. Sails use `at_height(v, 6.0)` = v × (0.6)^(1/7) ≈ 0.9296 v.

**Gustiness by weather kind** (ticket 13 passes these): sunny 0.6, partly cloudy 0.8, cloudy 0.9, rain 1.1, stormy 1.3, hurricane 1.5.

**World wiring** (`world.gd`): in `_ready()` create `Wind.new(Game.rng_seed(Game.RNG_WIND), deg_to_rad(75), 11 × 0.514444, 0.6)` (tropical prevailing wind from 075°, sunny 11 kn) and set `Wind.main`. In `_physics_process(delta)` (process priority −90, after Ocean, before the boat): `Wind.main.step(delta)` unless `Clock.paused`. If ticket 02 is done, also `Waves.update_sea_state(delta, v.length(), from)` with the wind at the ocean's follow point.

**Debug keys** (only when `OS.is_debug_build()`, raw key events in `world.gd`'s `_unhandled_key_input`, not input actions): `[` / `]` change base speed by ∓/±1 m/s, `,` / `.` change base direction by ∓/±10°, both through `set_now` on the base (keep the noise).

## 6. Steps

1. `WindConfig` + `.tres`, `Wind` with ramps and the four layers.
2. Tests (section 7).
3. World wiring and debug keys; if 02 is done, the sea state call.
4. Print a 30 s trace once in a scratch run to check the numbers look sane (do not commit the scratch).

## 7. Tests (`tests/test_wind.gd`)

Step the model at dt = 1/60 s.

- **Determinism:** two `Wind` objects with seed 42 give identical `velocity_at(Vector2(100, −200))` at every step for 10 min; seed 43 differs.
- **Ramp:** from (from 0°, 5 m/s) `set_target(90°, 10 m/s, 0.6)`: after 45 s base = (45°, 7.5 m/s) ± 0.1; after 90 s (90°, 10 m/s); from 350° to 10° goes through 0°, not 180°.
- **Height:** `at_height(Vector2(10, 0), 6)` = (9.296, 0) ± 0.001.
- **Spec acceptance:** sunny 11 kn (5.659 m/s, gustiness 0.6) over 30 min: every 10 s average direction is within ±20° of base, and the peak instantaneous speed is under 1.4 × base.
- **Travel:** at seed 42, the gust layer value at p = 100 m downwind equals the value at the origin about 100 / speed seconds earlier (compare `s₂` streams with the shift; within 1%).
- **Save:** `to_dict()` at t = 300 s, then `from_dict()` into a new Wind with the same seed: the next 60 s match exactly.
- **Behaviour targets** (partly cloudy 12 kn = 6.173 m/s, gustiness 0.8, 30 min at 10 Hz samples at the origin):
  - gust factor = (max 3 s running mean) / (each 10-minute mean), for each 10 min block: 1.2–1.5;
  - gusts: a gust starts when the 3 s mean rises above 1.12 × the 10 min mean and ends when it falls below 1.05 ×; mean interval between gust starts 30–120 s;
  - direction: the 60 s running mean direction swings by 5–15° (max − min) within every 3-minute window, on average over the run.

If a behaviour target fails, tune `gust_freq_hz` (0.02–0.10), `gust_amp` (0.25–0.90), `osc_amp_deg` and `shift_amp_deg` (±50%) in the `.tres`, not the code, and keep the spec acceptance test passing.

Note (build of 03): `FastNoiseLite` simplex-smooth `get_noise_1d` has RMS about 0.25 and peaks about ±0.75, not ±1, so the original `gust_amp` range 0.25–0.45 could not reach a 1.2 gust factor (0.45 gave 1.16). Range widened to 0.25–0.90; tuned values in `data/wind_config.tres`: `gust_amp` 0.75, `gust_freq_hz` 0.08, `osc_amp_deg` 7.5, `shift_amp_deg` 15 (measured: gust factor 1.24–1.26, gust interval 41 s, direction swing 6.1°). The script defaults in `WindConfig` stay as written above.

## 8. Quality gates

`tools/quality.sh` arrives with ticket 68; until then skip workflow step 6. Ticket 68 runs these on 03:

- Behaviour (scenario "triangle course"): the three targets above, measured at the boat.
- Rubric "Wind": the sea's ripples, whitecaps and the flag agree with the wind direction and strength (flag in ticket 05; cat's-paws in ticket 22).

## 9. Out of scope

- Weather kinds setting targets: ticket 13. Squalls: ticket 17. Island wind shadows and the baked wind map: ticket 22.
- Gust warning pill on the HUD: ticket 17.

## 10. Done when

- [x] All tests pass, including the behaviour targets.
- [x] `Wind.main.velocity_at()` is the only way any code reads the wind.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#03 Wind model".
