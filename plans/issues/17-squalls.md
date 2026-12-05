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

- [ ] Tests and the quality gate pass; squalls appear, warn, hit and pass in play.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#17 Squalls and gust warning".
