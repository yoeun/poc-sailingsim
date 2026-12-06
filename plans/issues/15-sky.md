# 15 Sky shader and clouds

Milestone: M2 Weather and sky · Status: see README

## 1. Goal

A sky worth stopping for: vivid tropical sunsets and sunrises with warm horizons and lit cloud undersides, a deep blue noon, stars and moonlight at night, and grey heavy skies in bad weather, plus low-poly 3D cloud puffs that drift with the wind. It must stay cheap enough for the Steam Deck. This ticket also makes the reference screenshots every later visual change is judged against.

## 2. Depends on

- 14: `SunCalc.sun_dir`, `moon_dir`, `moon_phase`, `elevation_deg`, the Sun and Moon lights.
- 13: `Weather.main` blended `cloud_cover`, `overcast`, `darkness`, `fog_density`; the `WorldEnvironment`.
- 03: `Wind.main` (cloud drift).
- 68: quality loop (reference images and the `day_24h` and `weather_cycle` scenarios).

## 3. Files

- `shaders/sky.gdshader` (port from `poc/shaders/sky.gdshader`; read it and `poc/scripts/weather.gd` for the look Yoeun approved)
- `world/sky/sky_controller.gd` (Node under World: writes sky uniforms, ambient, fog colour)
- `world/sky/clouds3d.gd` (the 3D puff clusters)
- `tests/reference/sky_<kind>_<time>.png` (made in step 5)
- `tests/test_sky_controller.gd`

## 4. Interfaces

```gdscript
# world/sky/sky_controller.gd
class_name SkyController extends Node
func colors_for(elevation_deg: float, darkness: float, overcast: float) -> Dictionary   # { zenith: Color, horizon: Color, sun: Color, fog: Color }
func update_now() -> void       # force a radiance update (tests, skip time)
```

Shader uniforms (keep the PoC names): `zenith_color`, `horizon_color`, `sun_color` (sRGB), `sun_dir`, `moon_dir`, `moon_phase`, `cover`, `overcast`, `darkness`, `star_alpha`, `flash` (lightning, ticket 16), `cloud_offset`.

## 5. Behaviour

- **Sky material:** `Sky` with a `ShaderMaterial` using `sky.gdshader`, `radiance_size` 64, process mode `PROCESS_MODE_REALTIME` off: the controller updates uniforms every frame but triggers a radiance update (`sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL` or re-setting the material parameter that drives it) at most every 0.5 s real time, to keep the Deck cost down.
- **Gradient by time and weather:** zenith and horizon colours from keyframes by sun elevation (interpolate linearly between rows), then mixed toward overcast grey by `overcast` and darkened by `darkness`:

| Sun elevation | Zenith | Horizon |
| --- | --- | --- |
| ≥ 30° | #2f6fd0 | #a9d6f2 |
| 10° | #3a73c4 | #f2c48a |
| 2° | #3b5ba8 | #ff8a3d |
| −2° | #2c3f86 | #ff5a3c (hot) blending to pink #cc1f38 above it |
| −6° | #1a2050 | #5a2a6b (violet) |
| −12° and below | #060a1c | #0d1530 |

  Overcast target: zenith #7d8a94, horizon #a5afb6; with darkness: multiply by (1 − 0.8 × darkness).
- **Sunset colours** in the clouds and near-sun sky: hot (1.0, 0.2, 0.03), pink (0.8, 0.12, 0.22), violet (0.16, 0.06, 0.3) (linear, as in the PoC shader), strongest within ±8° of the horizon and toward the sun's azimuth.
- **Sun disc** (0.6° radius, soft 0.3° edge) with a glow; hidden by cloud cover > 0.9. **Moon** disc with its phase shading. **Stars** when the sun is below −6°, fading in to full at −12°, × (1 − cover).
- **fbm clouds in the sky shader** (2D, drifting with `cloud_offset` += wind direction × wind speed × 0.002 per s): amount by `cover`, lit toward the sun (undersides warm at sunset), greyed by `overcast`.
- **3D clouds** (`clouds3d.gd`): 40 low-poly puff clusters (each 3–7 icospheres with 2 subdivisions, flat shaded, white #f6f8fa, unshaded rim light toward the sun) wrapped around the camera within ±900 m (a cluster leaving the box re-enters on the other side), height 600–1,200 m, cluster size 80–250 m, drifting with the 10 m wind. Visible count = round(40 × cover) (settings presets use 20/30/40/30 max, ticket 52), colour darkened by `darkness` and greyed by `overcast`.
- **Fog colour** = the horizon colour; density from `Weather` (ticket 13).
- **Ambient:** `WorldEnvironment.ambient_light_source = SKY`, energy as ticket 13/14 compute.
- **Lightning flash** uniform `flash` 0..1 is set by ticket 16.

## 6. Steps

1. Port the shader and controller; match the PoC look first.
2. Keyframe table and weather mixing; radiance throttling.
3. 3D clouds.
4. Run `day_24h` and `weather_cycle` scenarios; look at the stills.
5. **Reference images:** render each kind (6) at noon (12:00) and at sunset (computed), chase camera, seed "1234", into `tests/reference/sky_<kind>_noon.png` and `..._sunset.png`, plus night at 22:00 under a full and a new moon. Copy the best 2–3 into `tests/quality/reference/Sky/` and `Weather/`. Write in the ticket's Done list that they await Yoeun's approval at the milestone review (`--accept` still runs so later tickets have a baseline).

## 7. Tests (`tests/test_sky_controller.gd`)

- `colors_for` at elevations between keyframes interpolates (e.g. 20° gives the midpoint of the ≥ 30° and 10° rows).
- Over a simulated day (game time stepped every 10 game s), no frame-to-frame change in zenith or horizon colour exceeds 5% of the full range (spec: changing kind or time never pops).
- Radiance updates happen at most twice per real second.
- Stars alpha is 0 above −6° and 1 below −12° with cover 0.

## 8. Quality gates

Run `tools/quality.sh --ticket 15` (scenarios `day_24h`, `weather_cycle`):

- Rubric "Sky": sunsets and sunrises are vivid (warm horizon gradient, lit cloud undersides); night shows stars and moonlight and the boat is still readable; no banding in the sky gradient.
- Rubric "Weather": each kind recognisable from one still.
- Image checks: sky brightness per time of day inside its band (add targets `sky_luma_noon` 0.55–0.85, `sky_luma_sunset` 0.25–0.6, `sky_luma_night` 0.02–0.15, mean luminance of the top third of the frame).

## 9. Out of scope

- Rain and lightning: 16. Squall cells in the sky: 17. Ocean reflections beyond the Fresnel tint: 45.

## 10. Done when

- [x] Tests and the quality gate pass; reference images are saved for Yoeun's review. The 14 stills `tests/reference/sky_<kind>_noon.png`, `_sunset.png` (18:15) and `sky_sunny_night_full_moon.png`, `sky_sunny_night_new_moon.png` (22:00) are in tests/reference/; copies in `tests/quality/reference/Sky/` and `Weather/`. They await Yoeun's approval at the milestone review (`--accept` has run so later tickets have a baseline).
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#15 Sky shader and clouds".

## Built notes (for later tickets)

- The sky is `world/sky/sky_controller.gd` (`SkyController.main`, `World.sky`), shader `shaders/sky.gdshader`, puffs `world/sky/clouds3d.gd` + `shaders/clouds3d.gdshader` (not fogged; sea haze lies far below them). `Weather.sky` makes `Weather._apply_environment` take the background and fog colour from `SkyController.fog_color_for(...)` (the sky's horizon colour) and set `fog_sky_affect` to 0 (the sky is never fogged); `Weather.by_day` is now only the fallback without a sky. `colors_for` has an optional 4th argument `moon` (moonlight blue in the dark).
- Ambient light stays Weather's colour with the 0.04 night floor (not `AMBIENT_SOURCE_SKY`): it keeps the water, HUD night and baselines of 13, 14, 72, 73, 76 unchanged. The Sky's radiance map only feeds reflections.
- Throttle: every uniform (and so the radiance) refreshes every 0.5 s real time, at once when game time jumps more than 900 s (skip time) or on `update_now()`. `flash` (ticket 16) is a property on the controller and applies at once.
- Image checks added: `sky_luma_noon` (12:00), `sky_luma_sunset` (18:15), `sky_luma_night` (21:00) on `day_24h`, mean luminance of the top third of the still. They live in tools/quality/metrics.py (`SKY_STILLS`).
- The 3D puffs sit 600-1,200 m up inside +-900 m, so the chase camera sees them only when it looks well above the horizon; the shader's cloud deck carries the view toward the horizon.
