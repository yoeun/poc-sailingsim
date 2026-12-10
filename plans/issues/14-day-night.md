# 14 Day/night, sun, moon, clock pill, skip time

Milestone: M2 Weather and sky · Status: see README

## 1. Goal

The sun rises and sets at the right times for the islands' latitude and the time of year, the moon goes through its phases and lights the night, and the clock pill shows the game time. One game day lasts 1 real hour (day rate 24 since ticket 99; it was 2 real hours at day rate 12), so sunsets come round often; while docked or anchored the player can skip ahead to the next sunrise, midday, sunset or nightfall.

## 2. Depends on

- 01: `Clock` (`game_time`, `time_of_day()`, `day()`, `skip_game_seconds()`), `TimeConfig` (`start_day_of_year` 60, `moon_phase_day1` 0.25, `skip_targets`, `start_time_game_h`), `GeoUtil.origin_lat_deg` / `origin_lon_deg`.
- 13: `Weather` (darkness and cloud cover dim the sun and moon; weather steps run during a skip).
- 11: HUD `slot_top_right` (clock pill left of the weather pill).
- 50: pause menu registry (Skip time item).
- 07: `Anchor.state` (skip allowed when anchored). Docked state comes from ticket 23: until then, only anchored allows skipping.

## 3. Files

- `sim/sun.gd` (class `SunCalc`, static)
- `world/sky/celestial.gd` (Node under World: sun and moon DirectionalLight3Ds)
- `ui/hud/clock_pill.gd`
- `ui/menus/skip_time_page.gd`
- `world/world.gd` (skip-time stepping)
- `data/text/en.csv`
- `tests/test_sun.gd`, `tests/test_skip_time.gd`

## 4. Interfaces

```gdscript
class_name SunCalc extends RefCounted
static func day_of_year(day: int) -> int                          # TimeConfig.start_day_of_year + day − 1, wrapped 1..365
static func sun_dir(game_time: float) -> Vector3                  # unit vector toward the sun, world axes (y up, north −Z)
static func elevation_deg(game_time: float) -> float
static func azimuth_deg(game_time: float) -> float                # compass, 0 = north
static func event_hour(day: int, kind: StringName) -> float       # &"sunrise", &"sunset", &"midday", &"nightfall", &"dawn" (local game hours)
static func next_event_game_time(now: float, kind: StringName) -> float
static func moon_phase(game_time: float) -> float                 # 0 new … 0.5 full … 1 new
static func moon_dir(game_time: float) -> Vector3
static func light_level(game_time: float, darkness: float) -> float   # 0..1 for telemetry and tests
```

## 5. Behaviour

**Local time.** Game hours are local mean time of the region's time zone, `tz = round(lon0 / 15)` hours (tropical: lon −61 → UTC−4). `latitude = GeoUtil.origin_lat_deg` (15° N), `longitude = origin_lon_deg`.

**Sun position (NOAA general solar position):** with day of year `N` and local hour `h`:

- fractional year `γ = 2π / 365 × (N − 1 + (h − tz − 12) / 24)` (uses UTC hour);
- equation of time (minutes) `eqt = 229.18 × (0.000075 + 0.001868 cos γ − 0.032077 sin γ − 0.014615 cos 2γ − 0.040849 sin 2γ)`;
- declination (rad) `δ = 0.006918 − 0.399912 cos γ + 0.070257 sin γ − 0.006758 cos 2γ + 0.000907 sin 2γ − 0.002697 cos 3γ + 0.00148 sin 3γ`;
- time offset (min) `= eqt + 4 × lon − 60 × tz`; true solar time `tst = h × 60 + offset`; hour angle `ha = tst / 4 − 180` degrees;
- `cos(zenith) = sin(lat) sin(δ) + cos(lat) cos(δ) cos(ha)`; elevation = 90° − zenith; azimuth from `cos(az) = (sin(δ) − sin(lat) cos(zenith)) / (cos(lat) sin(zenith))`, with az → 360° − az when ha > 0. (Fixed in the build: the NOAA form first written here, `cos(180° − az) = −(sin(lat) cos(zenith) − sin(δ)) / …`, mirrors the azimuth north–south: it put the noon sun due north at 15° N in March and the March sunrise north of east.)
- Event hours: `ha₀ = acos(cos(Z) / (cos(lat) cos(δ)) − tan(lat) tan(δ))` with Z = 90.833° (sunrise, sunset) or 96° (dawn, nightfall); sunrise (min, local) `= 720 − 4 × (lon + ha₀) − eqt + 60 × tz`, sunset with `− ha₀`; midday `= 720 − 4 × lon − eqt + 60 × tz`. Nightfall = sun 6° below the horizon in the evening. At 15° N on day 60 sunrise is about 06:15 and sunset about 18:05 (check the test values with the formulas, not these approximations).

**Sun light:** a `DirectionalLight3D` "Sun" pointing along `−sun_dir`. Colour from a gradient by elevation: noon (≥ 30°) (1.0, 0.97, 0.92), golden hour (10°) (1.0, 0.62, 0.32), sunset (0°) (1.0, 0.35, 0.15), linear between. Energy 1.2 at ≥ 30° elevation falling linearly to 0 at −6°, then × (1 − 0.7 × Weather.darkness) × (1 − 0.5 × Weather.overcast). Shadows on while energy > 0.05.

**Moon:** a second `DirectionalLight3D` "Moon". Phase cycle 29.5 game days: `phase = fract(moon_phase_day1 + (game_time / 86400) / 29.5)`. Moon direction: the sun's direction rotated by `phase × 360°` about the celestial axis (approximation: same declination, hour angle − phase × 360°: a waxing moon trails the sun, so first quarter transits at about 18:00 and sets about midnight). (Fixed in the build: "+ phase × 360°" put the first-quarter moon of day 1 in the morning sky like a waning moon.) Energy fades in over the moon's first 5° above the horizon, so moonrise is not a jump in the light curve. Energy `0.12 × (1 − cos(2π × phase)) / 2` (0.12 at full) while the moon is above the horizon, × (1 − 0.8 × overcast); colour (0.75, 0.82, 1.0). Night is never fully black: ambient floor 0.04 even at new moon.

**light_level** for telemetry: `clamp(sun energy / 1.2 + moon energy + 0.04, 0, 1)`.

**Clock pill** (HUD `slot_top_right`, left of the weather pill): "14:20" (24 h, Barlow Semi Condensed Bold 18 px) with "Day 3" under it at 11 px muted. The clock pill is never inside the weather pill.

**Skip time** (pause menu item "Skip time", order 50; only while docked or anchored with the anchor SET and not dragging; otherwise greyed with "Only when docked or anchored"): a page with Next sunrise, Midday, Sunset, Nightfall (from `TimeConfig.skip_targets`), each showing its computed time ("Sunset (18:04)"). Choosing one closes the menu and runs the skip:

- The skip runs in 10 game-minute steps: each step advances `game_time` by 600 s through `Clock.skip_game_seconds`, runs `Weather.tick` for the equivalent, sets the wind to its target instantly (no 90 s ramp during a skip), and advances tides (ticket 39 hooks `world.skip_hook`). The boat does not move; `sim_time` does not move.
- It stops early at the first alarm-worthy event, with a message saying why: weather turning Stormy or worse; the tide bringing the keel within 0.3 m of the bottom (ticket 39 provides the check); a contract deadline within 1 game hour (ticket 24 provides the check); a squall forming within 3 km (ticket 17 provides the check). Use an array of `Callable` checks in `world.gd` that later tickets append to.
- Markets and contracts refresh at most once per game day during a skip; the overnight fee is charged per game midnight crossed while docked (ticket 24 handles it from `Clock.day_changed`).
- A screen fade (0.3 s out, 0.3 s in) hides the jump.

**New game start times** (used by ticket 51): Morning 08:00 (default), Afternoon 15:00, Sunset (computed sunset, shown "Sunset (18:04)"), Night 21:00. `TimeConfig.start_time_game_h` is the default. Ticket 80: a World launched as the game (a direct child of the root) applies it in `_enter_tree` when no caller has set the clock (`Clock.start_set`); ticket 51's menu overrides it with `Clock.set_start`.

**Debug T key** (ticket 67) keeps jumping to 06:00, 09:00, 12:00, 17:30, 21:00.

## 6. Steps

1. `SunCalc` with tests against hand-computed values.
2. Celestial lights; ambient floor; clock pill.
3. Skip time page and stepping with the check hooks.
4. Quality scenario `day_24h` (defined in ticket 68) runs; fix.

## 7. Tests

`tests/test_sun.gd`:

- Sunrise and sunset for day 60 at 15° N, −61° E match a direct evaluation of the formulas above within 1 game minute (compute reference values in the test from the formulas with doubles, independently of `SunCalc`'s code path: use a second straightforward implementation).
- Spec acceptance: at day rate 12, sunrise to the next sunrise takes 7,200 real seconds ± 1%.
- Elevation at local solar noon on day 80 (equinox) ≈ 90° − 15° = 75° ± 1°.
- `sun_dir` at sunrise points east of north (azimuth 60°–120°) and has elevation ≈ −0.833° ± 0.1.
- Moon: phase at day 1 = 0.25; full (0.5) about 7.4 days later; energy 0.12 at full overhead, 0 at new.
- `light_level` never under 0.04.

`tests/test_skip_time.gd`:

- Spec acceptance: from 10:00, anchored, skip to sunset: lands within 1 game minute of `event_hour(day, &"sunset")` (the 10-minute steps finish with a partial step to land exactly).
- The boat's position and `sim_time` are unchanged after a skip.
- With a scripted weather plan turning Stormy at 14:00, a skip from 10:00 to sunset stops at 14:00 ± 10 game min with the message.
- Skip is refused (greyed) while sailing.

## 8. Quality gates

Run `tools/quality.sh --ticket 14` (scenario `day_24h`):

- Sunrise and sunset within 2 game minutes of the latitude formula; ambient light curve smooth, never fully black at night (moonlight floor).
- Rubric "Sky" (scored with ticket 15): night shows moonlight and the boat is still readable.

## 9. Out of scope

- Sky colours, stars, sun disc and clouds: 15. Nav and anchor lights switching at dusk: 30 (and 07's anchor light now uses `elevation_deg < −6`). Tides: 39.

## 10. Done when

- [x] Tests pass; the quality gate passes; the sun and moon move, the clock pill shows the time, and skip time works at anchor.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#14 Day/night, sun, moon, clock pill, skip time".

## Notes from the build

- **Formula fixes** (section 5): the azimuth and the moon's hour angle; see the notes in place. Event hours take the declination and equation of time at the event's own hour (two passes). Day 60 at 15° N, −61° E: dawn 06:00, sunrise 06:21, midday 12:16, sunset 18:11, nightfall 18:33.
- **Who owns what.** `Celestial` (`world/sky/celestial.gd`, `Celestial.main`) creates the Sun and Moon lights (the Sun node left `world.tscn`) and is updated in `World.sim_step` between `Clock.advance` and `Weather.tick`. Weather keeps the environment but no longer touches the sun: `Weather.sun_factor` is now ticket 14's `(1 − 0.7 darkness)(1 − 0.5 overcast)`, and Celestial hands Weather `day_ambient`, `sun_elev_deg` and `night_lift`. Until ticket 15's sky, `Weather.by_day` tints the flat background and fog colour by sun elevation (day ≥ 12°, golden 5°, rose 0°, twilight −4°, night −10°, the night lifted by moonlight; warm tints fade with overcast). The ambient light source is now a colour (the day colour by day, a cool blue at night) so the 0.04 floor keeps the boat readable on a moonless night; daytime look unchanged (noon still differs by 0.01/255 on average).
- **Moon:** no shadows (a hard mast shadow on the sea read as a "mooring line" to the judge); energy fades in over the first 5° above the horizon so moonrise is not a jump.
- **Hooks set:** `Birds.sun_elevation_source` = SunCalc; `AnchorVisual` night = sun below −6°; `Clock.skip_game_seconds` now emits `day_changed` per crossed day; `Wind.finish_ramp()`.
- **Skip time:** `World.skip_checks` (Array of `() -> String`, non-empty stops), `World.skip_hook` (`(game_s) -> void`), `World.can_skip()`, `skip_to(target)`, `start_skip(kind)` (Clock paused through both 0.3 s fades). Pause item `skip_time` (order 50, hidden in Learn). Ticket 23 adds "docked" to `can_skip`.
- **Quality:** `day_24h` runs 00:00–24:00 on a mooring (sunny, bare poles), stills at the seven hours. Telemetry: `light` is now the numeric light level (was "day"/"night"); new columns `game_time_s`, `sun_elev_deg`, `moon_energy`. Metrics `sun_times` (worst 0.0002 game min) and a new target `light_curve` (never under 0.04, no 5% jumps; 0 failures). Images 21/21; judge Overall 3; baseline accepted. The Sky line is not scored yet (its (14) bullet activates once 14 is done; ticket 15 owns it: stars, sky gradient).
- **For later scenarios:** game time now matters visually. Stills of runs that pass ~17:30 game time (e.g. triangle laps from 10:00 after ~2,250 s sim, region_tour) render at dusk or night; give them `game_time_h` if they must be daylight.
