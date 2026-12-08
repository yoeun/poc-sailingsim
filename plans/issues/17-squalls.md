# 17 Squalls and gust warning

Milestone: M2 Weather and sky · Status: see README

## 1. Goal

In rain and storms, squalls roll across the water: dark cells you can see coming, with a sudden wind jump and a shift at their leading edge and heavy rain inside. The HUD warns when one is ahead, and a gust pill warns of the next gust a few seconds before it hits, the way a sailor reads darker water upwind. Auto-sail reefs before a squall arrives.

## 2. Depends on

- 13: `Weather.main` (current kind, `rain`), `locked`.
- 03: `Wind.extra_fields` (the squall wind layer), gust and swell layers travelling downwind.
- 15: sky (darker sky inside a squall), 16: rain (heavier inside).
- 08: `Autopilot` (pre-emptive reefing).
- 11: HUD `slot_gust`, event bar.
- 12: triangle scenario `triangle_23` (gets squalls now).

## 3. Files

- `world/weather/squalls.gd` (class `Squalls`, Node under World), `world/weather/squall_cell.gd` (class `SquallCell`, RefCounted)
- `world/weather/squall_visual.gd` (dark cloud base and rain curtain mesh per cell)
- `sim/squall_config.gd` (class `SquallConfig`), `data/squall_config.tres`
- `ui/hud/gust_pill.gd`
- `boat/autopilot.gd` (pre-emptive reef rule)
- `world/world.gd` (skip-time check: a squall forming within 3 km stops a skip)
- `tests/test_squalls.gd`

## 4. Interfaces

```gdscript
class_name SquallConfig extends Resource
@export var rain_interval_game_min: Vector2 = Vector2(60, 120)     # 5–10 real minutes at day rate 12
@export var stormy_interval_game_min: Vector2 = Vector2(30, 60)    # 2.5–5 real minutes at day rate 12
@export var diameter_m: Vector2 = Vector2(400, 1200)
@export var speed_factor: float = 0.8                               # × wind speed, moving with the wind
@export var wind_boost: Vector2 = Vector2(0.4, 0.8)                 # +40–80% inside
@export var veer_deg: Vector2 = Vector2(20, 40)                     # at the leading edge
@export var front_width_m: float = 150.0                            # leading-edge band where the veer and jump happen
@export var spawn_distance_m: Vector2 = Vector2(2500, 4000)         # upwind of the boat
@export var warn_distance_m: float = 1500.0
@export var warn_half_angle_deg: float = 45.0
@export var gust_lookahead_s: float = 10.0
@export var gust_warn_ratio: float = 1.15                           # pill shows when the coming wind ≥ 1.15 × now
```

```gdscript
class_name SquallCell extends RefCounted
var center: Vector2; var radius: float; var velocity: Vector2; var boost: float; var veer: float; var age: float; var life: float
func factor_at(p: Vector2) -> Vector2    # (speed multiplier, veer radians) at p
```

```gdscript
class_name Squalls extends Node
static var main: Squalls
var cells: Array[SquallCell] = []
func tick(dt: float) -> void
func spawn_now(upwind_distance: float = 2000.0) -> SquallCell   # tests, scenarios, debug
func nearest_ahead(pos: Vector2, heading: float) -> SquallCell   # within warn distance and ±45° of heading, else null
func rain_boost_at(p: Vector2) -> float  # 0..1 extra rain inside a cell
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void
```

## 5. Behaviour

- **When:** only in Rain, Stormy and Hurricane (not when `Weather.locked`, unless a scenario calls `spawn_now`). The next spawn is scheduled uniformly in the kind's interval: Rain every 60–120 game minutes, Stormy and Hurricane every 30–60 game minutes. (The spec's earlier 8–20 game minutes for Stormy was written before the 2-hour day; at day rate 12 it would mean a squall every minute, so it is scaled like Rain's. Tunable in the `.tres`.) Seeded from `Game.rng_seed(Game.RNG_SQUALLS)`.
- **Cell:** spawns 2.5–4 km upwind of the boat (± 1 km across the wind), diameter 400–1,200 m, moves with the wind at 0.8 × the 10 m wind speed, lives until it is 4 km downwind of the boat.
- **Wind inside** (a Callable appended to `Wind.main.extra_fields`): for a point at distance `r` from the centre, `inside = smoothstep(radius, radius − 100, r)`; the leading edge is the downwind half's outer band (`front_width_m`): there the direction veers by `veer` (20–40°, clockwise) and the speed jumps; inside the whole cell speed × (1 + boost) (boost 0.4–0.8). Speed multiplier ramps from 1 to (1 + boost) across the 150 m front, so a boat at 6 kn meets the jump within about 30 s.
- **Rain and sky:** inside a cell, rain = max(weather rain, 1.0 × inside); the sky darkness + 0.25 × inside (ticket 16 and 15 read `rain_boost_at` and a `darkness_boost_at`).
- **Visuals:** each cell has a dark flat cloud base (low-poly disc, #3b4650, at 500 m, the cell's diameter) and a rain curtain (a ring of semi-transparent grey vertical streak quads from the cloud base to the water), visible from 6 km, so a squall is visible as a dark cell before it arrives.
- **HUD warning:** when `nearest_ahead` finds a cell within 1.5 km and ±45° of the heading: warning message "Squall approaching from 080°" (bearing the squall comes from, three digits), at most once per cell. The chart shows cells as dark patches (ticket 21 reads `cells`). Passage mode stops for a squall within 1.5 km ±45° (ticket 55).
- **Gust pill** (HUD `slot_gust`): sample the wind field 10 s upwind at the current TWS (point = boat position − wind direction (where it goes) × TWS × 10 s); if that speed ≥ 1.15 × the current TWS, show "Gust in 10 s · 17 kn" (amber outline pill, 15 px); hide when the gust arrives or the ratio drops under 1.10. Settings may hide it (ticket 52).
- **Auto-sail pre-emptive reef:** when a cell ahead (within 1 km, ±45°) would push the TWS at the boat (current TWS × (1 + boost)) past the next reef threshold (16 or 21 kn), tuck in that reef now, even inside the 60 s reef interval; shake out by the normal rule after it passes.
- **Skip time:** a squall forming within 3 km stops a skip (append the check to `world.gd`'s list from ticket 14).
- **Triangle:** `triangle_23` now has squalls (Stormy, not locked for squalls: the scenario calls `spawn_now` every 6 min of sim time).
- **Save:** cells and the next spawn time.

## 6. Steps

1. `SquallConfig`, `SquallCell`, `Squalls` spawn/move/despawn and the wind layer; tests.
2. Visuals; rain and darkness boosts.
3. HUD warning and gust pill; auto-sail rule; skip-time check; triangle_23.
4. Quality scenario `squall_pass` (defined in 68); fix and tune.

## 7. Tests (`tests/test_squalls.gd`)

- Spec acceptance: a cell crossing a stopped boat (Rain, 18 kn base, boost and veer at their minimums 0.4 and 20°) raises TWS at the boat by at least 40% and shifts it at least 20°; auto-sail (12 kn base, full sail) has reefed before the front arrives.
- Spawn intervals at day rate 12 over 10 game days in Rain fall within 60–120 game min; none in Sunny.
- The front's jump at the boat takes under 30 s for a boat at 6 kn heading into it.
- Gust pill: with a scripted gust 1.3 × the current TWS travelling toward the boat, the pill shows 10 s ± 1 before it arrives.
- Save and load mid-crossing: the wind at the boat matches an unbroken run for the next 120 s.

## 8. Quality gates

Run `tools/quality.sh --ticket 17` (scenario `squall_pass`, and `triangle_23`):

- Squall front: TWS rises 8–15 kn and veers 10–30° within 30 s; auto-sail reefs before the front arrives.
- Rubric "Weather": a squall is visible as a dark cell before it arrives.
- The triangle_23 fail rules still pass with squalls.

## 9. Out of scope

- Chart display of squalls: 21. Passage mode stop: 55. Squall sounds: 26.

## 10. Done when

- [x] Tests and the quality gate pass; squalls appear, warn, hit and pass in play.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#17 Squalls and gust warning".

## Notes from the build

- **Wind layer.** `Squalls` appends `_wind_field` to `Wind.main.extra_fields` (after any island field). Per cell: `factor_at(p)` = (speed multiplier, veer). The speed ramps 1 to 1 + boost across the front band (`front_width()` = 150 m, at most half the radius for a small cell); the veer (clockwise, `Vector2.rotated`) is full from the leading edge back to 0.25 R from the centre and fades to 0 at the centre (so the rear half does not veer; the ticket's "leading edge" band was too thin for the smallest cell to reach the full veer). Cells travel at `speed_factor` x the base wind (`Wind.base_speed`, not the field, so no recursion).
- **Rain and darkness** go through `Weather`: `rain` = max(kind rain, `rain_boost_at`), `darkness` = kind darkness + `darkness_boost_at` (0.25 x inside); the blend keeps the kind's own values (`_kind_rain`, `_kind_darkness`). Rain (16), the sky (15), the sun and the ambient light read `Weather` as before. `Squalls.boat_pos` / `boat_heading` are set by `world.gd` each tick.
- **Spawn timer** counts game seconds (`dt` x `Clock.day_rate`; ticket 55 dropped the `x passage_factor`: passage mode repeats the whole step instead); it only runs in Rain, Stormy and Hurricane while `Weather.locked` is false, re-rolls when the weather changes between the Rain and the Stormy interval. `spawn_now(upwind_distance, across_m)` takes an optional second argument (scenarios and tests); both paths use the same rolls.
- **Warning, reef.** `nearest_ahead` (spec: within 1.5 km of the edge, +-45 deg of the heading, boat not inside) warns once per cell. Auto-sail's pre-emptive reef (`AutoGust.squall_reef`, one line in `Autopilot._reef_rules`, which is 1196/1200 lint lines) uses `Squalls.incoming_boost`: cells ahead, or upwind (+-45 deg of where the wind comes from, so a boat running downwind is overtaken from astern), within 1 km, and the cell the boat is inside (the reef stays in until the normal 60 s shake-out rule). The reef-in interval is skipped when a squall asks for it.
- **Skip time.** `Squalls.skip_check` is on `World.skip_checks`: it advances the squalls by the game time since the last tick (a skip does not step the sim) and stops the skip with `SKIP_STOP_SQUALL` when a cell's edge is within `skip_stop_m` (3 km) of the boat.
- **Gust pill** (`ui/hud/gust_pill.gd`, in `slot_gust`): samples `Wind.velocity_at` at 1..10 s upwind of the boat along the air's path; "Gust in N s · X kn" with N the first sample at or over 1.15 x now (hides under 1.10 x). The `hud/gust_warning` setting (default true) hides it (screen: ticket 52).
- **Visuals** (`squall_visual.gd`, `shaders/squall_curtain.gdshader`): lumpy dark cloud base at 500 m (#3b4650) and two rings of dark rain streaks, not fogged. The camera's far plane is 4 km, so a cell spawned 4 km out is clipped at the far plane (spawn distance is 2.5-4 km), not visible from 6 km as the text says.
- **Quality.** `squall_pass`: the boat sails close-hauled under auto-sail on a treadmill (the script resets its position, the sea and wind are those of a sailing boat), the cell is placed with boost 0.6, veer 25 deg, radius 500 m (inside the spec ranges and the gate's 8-15 kn / 10-30 deg); gustiness 0.5. Metric `squall_front` (metrics.py): mean TWS 22-30 s after the front against the 30 s before it, the veer likewise, and the reef at the front. The runner got a `look` camera (bearing_deg, pitch_deg) and a `yaw_deg` still key.
- **triangle_23.** `Scenario.squall_every_s` = 360 places a squall upwind of the boat (`TriangleRun._place_squalls`, alternating 500 m to either side), and `SimSnapshot` carries the squalls so the save/load run B continues. The run still stalls in irons at 140 s (the known storm-beat issue), before the first squall, so squalls are not exercised in that scenario until that is fixed.
