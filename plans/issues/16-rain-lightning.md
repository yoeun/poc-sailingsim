# 16 Rain and lightning

Milestone: M2 Weather and sky · Status: see README

## 1. Goal

Rain that reads as weather, not noise: streaks slanting with the wind you feel on deck, rings on the water around the boat; and in storms, lightning flashes far off with thunder arriving seconds later, as it would in real life.

## 2. Depends on

- 13: `Weather.main.rain` (0..1 blended) and `lightning_per_min`.
- 15: sky `flash` uniform.
- 04: the boat's apparent wind (rain tilts with it), `Waves.height` for ring placement.
- 09: camera rig (the rain box follows the camera).

## 3. Files

- `world/weather/rain.gd`, `world/weather/rain.tscn` (GPUParticles3D)
- `shaders/rain_streak.gdshader`, `shaders/rain_ring.gdshader`
- `world/weather/lightning.gd`
- `autoload/events.gd` (add `signal lightning(distance_m: float)`, `signal thunder(distance_m: float)` for audio and captions in tickets 26 and 52)
- `tests/test_lightning.gd`

## 4. Interfaces

```gdscript
class_name Lightning extends Node
var rng: RandomNumberGenerator          # seeded Game.rng_seed(Game.RNG_WEATHER) + 17
func tick(dt: float) -> void            # schedules strikes as a Poisson process at lightning_per_min
func strike(at: Vector2) -> void        # tests and debug
```

## 5. Behaviour

- **Rain:** a `GPUParticles3D` box 60 × 30 × 60 m centred on the camera's look point (top 25 m above the water), amount = `rain × max_drops` where `max_drops` = 6,000 (High), 4,000 (Medium), 2,000 (Low), 3,000 (Steam Deck preset; Settings from ticket 52, default 6,000 until then). Each drop a stretched quad (0.02 × 0.6 m), white with 35% alpha, falling at 9 m/s, tilted by the apparent wind (drop velocity = (0, −9, 0) + apparent wind at the boat in world axes × 0.8), killed at the water surface. `amount_ratio` follows `rain` smoothly so drops never pop in or out.
- **Rings on the water:** a second particle layer spawning expanding ring quads on the water within 40 m of the boat at 60 × `rain` per second, each growing from 0.05 to 0.5 m over 0.6 s while fading, placed at `Waves.height`.
- **Screen droplets** only in first person (ticket 33 adds the overlay).
- **Lightning:** strikes come as a Poisson process at `lightning_per_min` (Stormy 3/min, Hurricane 6/min). Each strike at a random point 1–6 km from the boat: an `OmniLight3D` (white-blue, range 4 km, energy 12) flashes for 0.15 s with 2 flickers (on 0.04 s, off 0.03 s, on 0.08 s); the sky `flash` uniform goes to 1 and decays over 0.2 s; a jagged bolt mesh (6–9 segments, unshaded white, 1.5 m wide ribbon from cloud base 700 m to the water) shows for 0.2 s. Emit `Events.lightning(distance)` at the flash and `Events.thunder(distance)` after `distance / 343` s (real seconds).
- **Built as (notes):** the rings are a CPU pool in one MultiMesh (48 slots, each at `Waves.height`), not a GPU particle layer, because a GPU particle cannot read the wave height. Rain freezes while `Clock.paused`. The camera's far plane is 4 km, so a bolt farther than 3.5 km is drawn at 3.5 km along the same bearing, scaled about the boat (same angular size). Photosensitivity: two flashes per strike, strikes at least 1.5 s apart, so at most 3 flashes in any second.
- **Accessibility:** Settings `accessibility/reduced_flashes` (default off; ticket 52 adds it to the screen): flash energy × 0.3, no sky flash.

## 6. Steps

1. Rain particles and shader; rings.
2. Lightning with seeded RNG, flash, bolt, events.
3. Tests; check by eye in Rain, Stormy and Hurricane at day and night.

## 7. Tests (`tests/test_lightning.gd`)

- Over 60 simulated minutes at 3/min the strike count is 180 ± 40; seeded: same seed, same strike times.
- Strike distance always in 1,000–6,000 m.
- Thunder fires `distance / 343` s ± 1 frame after the flash.
- `rain = 0` → particle amount 0; `rain = 0.6` at the 6,000 preset → 3,600.

## 8. Quality gates

Run `tools/quality.sh --ticket 16` (scenario `weather_cycle`): rubric "Weather": rain streaks and lightning read as weather, not noise; each kind recognisable. Frame time with rain at 1.0 is checked in ticket 32's benchmark.

## 9. Out of scope

- Thunder and rain sound: 26. Captions: 52. Squalls' heavy rain: 17 (sets a local rain boost through `Weather` outputs). First-person droplets: 33.

## 10. Done when

- [x] Tests and the quality gate pass; rain and lightning look right in play.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#16 Rain and lightning".
