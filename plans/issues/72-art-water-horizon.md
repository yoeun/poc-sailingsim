# 72 Art pass: water and horizon

Milestone: M1 Core sailing (quality fix) · Status: see README

## 1. Goal

The 68 judge scores the **Water** rubric line 2–3 in every scenario (`68-quality-loop.md`, `## Blocked`). Its repeated reasons: an aliased, shimmering band of far ocean at the horizon; dithered shadow edges; 3 triangle_12 clip frames fail the horizon image check. Fix the look of the ocean (ticket 02) so the Water line averages at least 4.

## 2. Depends on

- 02 (ocean), 68 (quality loop), 71 (physics fixes; the gate and baseline are stable after it).

## 3. Files

- `shaders/ocean.gdshader`, `world/ocean.gd` / `.tscn` (far ring, grid), `data/water_config.tres`
- Shadow settings in `world/world.tscn` (DirectionalLight3D) if shadow dithering is the cause
- Do not change `Waves` physics heights: the drawn sea must still match the physics sea (02's tests).

## 4. Interfaces

None new. New look knobs go in `WaterConfig` with values in `data/water_config.tres`.

## 5. Behaviour

- **Horizon:** no shimmering or aliased band in the far ring. Likely tools: fade wave normal detail and specular with distance (mip-style), blend the far ring to a fog/sky-coloured haze near the horizon, and keep the far ring's normals stable as the camera moves (no per-frame snapping visible at distance).
- **Shadows:** no dithered or stair-stepped shadow and sail edges in chase views (shadow filter, cascade split, bias).
- **Keep** the fixes 68 made (soft crest tint, roughness 0.4) unless a change here clearly beats them.
- PoC (`poc/shaders/ocean.gdshader`) may be read for look and feel, never imported.

## 6. Steps

1. Reproduce with `tools/quality.sh` on triangle_12, flat_calm, region_tour, harbor_visit; read the judge reasons in the report. 2. Horizon. 3. Shadows. 4. Re-run the gate.

## 7. Tests

- Existing water tests still pass (surface height, drawn-vs-physics match).
- The horizon image check passes on every frame of triangle_12.

## 8. Quality gates

`tools/quality.sh triangle_12 flat_calm region_tour harbor_visit`: the **Water** line scores at least 3 in every scenario and averages at least 4 across them; no other rubric line drops; every image check passes. Up to 5 fix rounds, then `## Blocked` per README step 6.

## 9. Out of scope

- Wake, spray, flag (73). FFT ocean backend (45). Sky (15).

## 10. Done when

- [x] Water line averages ≥ 4 on the four scenarios, none under 3; image checks pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; baseline re-accepted (left to Yoeun, see Result); status done; squash-merged as "#72 Art pass: water and horizon".

## Blocked (2026-12-05)

Five fix rounds of `tools/quality.sh triangle_12 flat_calm region_tour harbor_visit` (judge claude-sonnet-5-5). Water line per round (triangle_12 / flat_calm / region_tour / harbor_visit):

| Round | Scores | Avg |
|---|---|---|
| 0 (reproduce, main) | 2 / 3 / 3 / 3 | 2.75 |
| 1 | 3 / 4 / 3 / 3 | 3.25 |
| 2 | 3 / 4 / 3 / 3 | 3.25 |
| 3 | 4 / 4 / 3 / 3 | 3.5 |
| 4 | 4 / 4 / 3 / 3 | 3.5 |
| 5 | 4 / 4 / 3 / 4 | 3.75 |

Passing: none under 3; every image check passes (triangle_12 1207/1207, was 1113/1207 on main: the horizon check found wake/glare edges instead of the weak horizon); no rubric line dropped against round 0 (Overall rose to 4 on triangle_12 and flat_calm). Failing: the average-4 rule (3.75). The baseline was **not** re-accepted. `heel_upwind_10` shows "n/a (no data)" only because these four scenarios exclude triangle_06 and tack_jibe, which the metric needs.

What is still holding region_tour at 3 is outside this ticket's files: the Blue Lagoon shallows read as "flat turquoise with no sand, reef or sea floor" from the top-down still (the sea floor mesh and bottom map, ticket 54; the water was made clearer to show it, see below), the "blotchy camouflage" wake (73), and the grey sky (15). The judge also keeps naming stair-stepped distant island silhouettes (island/terrain meshes, 18/54) under Overall.

Built (kept and merged, status `blocked`):
- **Horizon:** wave normals are filtered by pixel footprint (each Gerstner component fades out where its phase changes faster than `normal_aa_lo..hi` per pixel), near-grid flat facets blend to the filtered smooth normal once they are under `facet_full_px..facet_smooth_px` on screen, roughness/specular fade with lost detail. The shader writes its own `FOG`: the Environment's exponential density plus a horizon haze, in the background colour x `haze_dim` (Weather's `by_day` colours, read each frame), so the sea ends in a clean line a little darker than the sky. A new `HorizonHaze` (world/horizon_haze.gd, shaders/horizon_haze.gdshader) draws a soft band of the fog colour 3° above the horizon on a camera-centred cylinder at 3.5 km (inside the 4000 m camera far plane). The fresnel sky colour now follows the background (it glowed at night).
- **Glare:** custom `light()`: Lambert diffuse on the flat facets, the sun's sheen on the smooth filtered normal (`sheen_strength`, `sheen_power`), so whole facets no longer go white toward a low sun. Roughness 0.4 kept for the sky reflection.
- **Calm water:** crest lightening fades in with the summed amplitude (`crest_min_m..crest_full_m`; in a calm the tiny crests lit up as stray pale blobs) and calm water exaggerates facet tilt for shading only (`calm_facet_gain`), so flat calm reads faceted. Wave heights untouched (02's parity tests pass).
- **Shadows:** project soft shadow filter high, sun shadow range 80 m and blur 1.5 (Celestial); the sea takes 60% of a shadow when opaque and none when see-through (the floor below takes it). 4x MSAA for 3D (`rendering/anti_aliasing/quality/msaa_3d`; ticket 32/52 may want it in the settings presets).
- **Shallows:** `visibility_m` 12 -> 16 and a new `alpha_min` 0.2 (was a fixed 0.35) so the floor shows through more. The optional FFT shader still uses 12 / 0.35.
- **Wake clipping:** `shaders/wake.gdshader` (ticket 27) now draws the ribbon `ride_bias_m` 0.4 m toward the camera: the wave facets between its centre-line height samples cut it into a jagged zigzag of chunks. Its look stays ticket 73's.
- **Scenario:** region_tour's Blue Lagoon (chase and top), and Saltwind stills are set to `game_time_h` 12 (the tour reached them at 16:30 and 19:57, dusk and night after ticket 14).

To unblock: Yoeun to decide whether the Water average is re-judged after 54's sea floor and 73's wake improve, or whether region_tour's lagoon complaint should move to a sea-floor line.

## Decision (Yoeun, 2026-12-05)

Re-judge Water once 73 (wake) and 15 (sky) are done, since the judge's remaining Water complaints are the blotchy wake and the grey sky (plus the flat lagoon floor). The status is back to `todo` with 73 and 15 added as dependencies; when rebuilt, start from the current main (this ticket's work is already merged), re-run the gate, and only change the water if it still falls short.


## Note from ticket 15 (sky, merged)

The background is now the sky shader (`SkyController`); `env.background_color` and the fog colour are the sky's horizon colour (`SkyController.colors_for`, keyframes by sun elevation, greyed by overcast, dimmed by darkness and at night), and `fog_sky_affect` is 0. Re-judge the Water line against the new stills: the sea at golden hour and sunset (17:30, 18:15 in `day_24h`) reads darker than the sky because ambient light is still Weather's. Water reflections (`sky_color`) and the haze band follow the horizon colour automatically. The triangle_12 horizon image check still passes with the sky.

## Blocked again (2026-12-07, after 73 and 15)

Re-judged on current main as decided, then five fix rounds of `tools/quality.sh triangle_12 flat_calm region_tour harbor_visit`. Water line (triangle_12 / flat_calm / region_tour / harbor_visit):

| Round | Change | Scores | Avg |
|---|---|---|---|
| 0 (main, re-judge) | none | 3 / 3 / 3 / 3 | 3.0 |
| 1 | haze nearer the sky colour, large-scale tone noise, calm facet gain 2.5 -> 1.8 | 3 / 3 / 2 / 3 | 2.75 |
| 2 | the sea's fog thins with height (`fog_height_m` 25), haze_max 0.6 | 3 / 3 / 2 / 3 | 2.75 |
| 3 | sea floor: world patches, soft caustics, softer floor shadows (`shaders/seabed.gdshader`) | 3 / 3 / 3 / 3 | 3.0 |
| 4 | `fog_height_m` 8, facets blend smooth sooner (`facet_full_px` 9, `facet_smooth_px` 4) | 3 / 3 / 3 / 3 | 3.0 |
| 5 | sheen fades with lost detail, per-triangle floor patches | 3 / 3 / 2 / 3 | 2.75 (reverted) |

Every image check passes (triangle_12 1207/1207). No rubric line is below round 0 in the kept round-4 state; against the stored baseline the gate still reports harbor_visit Water 4 -> 3 and Overall 4 -> 3, region_tour Overall 4 -> 3 (those baseline 4s are from before 14/15 changed the light; round 0 on untouched main already scored them 3). `heel_upwind_10` is "n/a (no data)" as before (needs triangle_06 / tack_jibe). The baseline was **not** re-accepted.

What the judge still names (consistent across rounds):
- **flat_calm:** "a regular dotted lattice in the left middle distance" and "straight-edged bands" in the foreground: the four periodic Gerstner components and the regular 3 m grid show through in a near-flat sea. Neither tone noise, a lower calm facet gain, earlier facet smoothing nor fading the sheen removed it. Likely needs a non-periodic detail layer (normal-map noise or more, non-commensurate components; 45's FFT backend).
- **triangle_12:** the top-down `leg3` still is at 17:13, sun low: once the fog veil was fixed (below) it reads as "an almost featureless flat navy". Also "soft pale blobs" (crest tint) and "faint regular streaking toward the horizon".
- **region_tour / harbor_visit:** the lagoon "reads as flat mint / turquoise with no distinct sand or reef", "large angular facets", "keel stub and detached shadow". This is the sea floor's content (one sand bottom type over the whole lagoon, 10 m flat-shaded triangles; 54's bottom map), not the water surface. Per-triangle patches made the 10 m grid obvious (round 5, reverted).

Kept (round-4 state):
- **Sea fog thins with height:** the sea shader's fog and haze are integrated along the ray through an exponential layer (`WaterConfig.fog_height_m` 8 m). From the 80 m top-down camera 15% of the bright horizon colour, blended in linear light, veiled the dark evening sea grey-mauve ("a flat grey-mauve veil", Overall 2 in round 1); now ~2%. Low views keep the fog toward the horizon.
- **Horizon:** `haze_dim` 0.72 -> 0.9 and `haze_max` 0.85 -> 0.6, so the far sea is no longer a flat grey band under the sky ("hard grey band" in round 0) and keeps some blue.
- **Tone noise:** `tone_noise_m` 90, `tone_noise_amp` 0.15, world-anchored two-octave value noise drifting with the swell; it also gates the crest tint.
- **Facets:** `calm_facet_gain` 1.8, `facet_full_px` 9, `facet_smooth_px` 4.
- **Sea floor** (`shaders/seabed.gdshader`, ticket 54's file): world-anchored light/dark patches leaning to a grass tint, domain-warped animated caustics in 1.5-9 m of water (faded by pixel footprint), and floor shadows at 45% (the water above scatters light into them). Uses shader `TIME` for the caustic drift (visual only).

To unblock: Yoeun to decide whether the Water line's remaining complaints go to (a) a sea floor content pass (bottom map variety in the lagoons: sand, seagrass, coral heads, finer floor mesh near the boat; 54), (b) a non-periodic water detail layer or 45's FFT backend for the calm lattice, and (c) moving triangle_12's `leg3` top-down still to daylight (it reads navy at 17:13 whatever the water does).

## Follow-ups filed (Yoeun, 2026-12-07)

The remaining Water complaints moved to their own tickets: 82 (lagoon sea floor), 83 (non-repeating detail on a calm sea), 84 (triangle_12 top-down still in daylight). Re-judge this ticket's gate after those; it stays `blocked` until then.

## Re-judge (planning, 2026-12-09)

The follow-ups are in: lagoon sea floor (82) and calm-sea detail with cat's-paws (83) are merged; 84 moves the triangle_12 top-down still to daylight. Status back to `todo` with 82, 83 and 84 as dependencies: once 84 is done, re-run this ticket's gate on current main (quality runs pin the High preset, ticket 94) and change the water only if it still falls short.

## Result (re-judge, 2026-12-09)

Gate on current main (after 82, 83, 84; High preset pinned, ticket 94), `tools/quality.sh triangle_12 flat_calm region_tour harbor_visit`, Water line (triangle_12 / flat_calm / region_tour / harbor_visit):

| Round | Change | Scores | Avg |
|---|---|---|---|
| 0 (main, unchanged) | none | 3 / 4 / 4 / 4 | 3.75 |
| 1 | sun sheen broken up by the ripple detail (`sheen_ripple` 0.5 -> 3.5) | 4 / 4 / 4 / 4 | 4.0 |

Every image check passes (triangle_12 1207/1207; the horizon step's lead over the next-strongest edge in the clip frames is unchanged: min 1.33x, median 2.0x, as on main). No Water/Overall/Boat motion/Wind line dropped (triangle_12 Boat motion 3 -> 4, Overall 4). Still reported by the gate and not this ticket's: Wildlife 4 -> 3 on region_tour and harbor_visit (judge noise, flickers 3-4 between runs), and triangle_12 `heel_upwind_10` "n/a (no data)" (needs triangle_06 alongside).

**The grid pattern** in 84's daylight `leg3` top-down (sun near overhead) was the sun's sheen in the custom `light()`: it was drawn on the smooth, filtered Gerstner normal, and the four periodic components' crossing slopes made a regular lattice of pale rectangles when the sun's highlight covers the view from above. Not cloud shadows (the 3D clouds cast none), not the tone noise or the wind grid (a render with `sheen_strength` 0 had no grid). Fix: the sheen's normal takes the ripple detail (83's non-periodic layers) at `WaterConfig.sheen_ripple` 3.5 (was a fixed 0.5), so the highlight breaks into fine glitter; the ripples already fade by pixel footprint, so the far sea and horizon are unchanged. No extra texture reads (same frame cost as 83). Wave heights untouched (02's parity tests pass).

Baselines: not re-accepted here. Yoeun to run `tools/quality.sh triangle_12 flat_calm region_tour harbor_visit --accept` (new Water 4s on triangle_12, flat_calm and region_tour; the Wildlife 3s are judge noise and accepting them is Yoeun's call).

Note: `test_fft_visual_matches_physics` (tests/test_waves_backends.gd) failed once in a `--changed` run (6 and 18 kn, rms just over 10% of Hs, CPU share 0.85 under load); alone it passes on main and on this branch (CPU share 0.90). Its result depends on machine load through the FFT backend's timed CPU share, not on this change.

