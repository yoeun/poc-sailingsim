# 83 Art pass: non-repeating detail on a calm sea

Milestone: M1 Core sailing (quality fix) · Status: see README

## 1. Goal

From the water and horizon art pass (72, `## Blocked again`, 2026-12-07): in flat_calm the judge sees "a regular dotted lattice in the left middle distance" and "straight-edged bands" in the foreground. The cause is the four periodic Gerstner components and the regular 3 m grid showing through a near-flat sea. Tone noise, a lower calm facet gain, earlier facet smoothing and fading the sheen did not remove it. Give the calm sea small, non-repeating surface detail so it reads as natural water, not a pattern.

## 2. Depends on

- 02 (ocean). 72 is `blocked` but its filtered normals, haze and tone noise are merged, so it is not a dependency.

## 3. Files

- `shaders/ocean.gdshader`, `world/ocean.gd`, `data/water_config.tres` / `WaterConfig`
- Optional new normal-detail texture(s) under `shaders/` or `world/` (generated in code or a small tiling noise texture; no copyrighted assets)

## 4. Interfaces

None new. Look knobs in `WaterConfig`.

## 5. Behaviour

- **Detail is shading only:** add a non-periodic normal-detail layer (e.g. two or more scrolling noise normal maps at non-commensurate scales and directions, or several extra small shading-only wave components with irrational wavelength ratios). It must not change `Waves` heights: the drawn sea still matches the physics sea (02's tests).
- **No lattice:** no regular dot or band pattern visible from the chase camera, at any distance, in flat_calm; the detail fades with pixel footprint like 72's filtered normals (no new shimmer at the horizon).
- **Wind-scaled:** detail strength follows wind (cat's-paws and ripples in light air, smoothed out by bigger waves in strong wind), so it does not make rough seas look noisy.
- **Gust cat's-paws:** gusts and squall fronts (`Wind` gust field, ticket 03; `Squalls`, ticket 17) show on the water as darker, rippled patches that arrive before the gust hits the boat. Moved here from the rubric's Wind line (it was tagged to the wind shadows ticket 22, which did not build it). Rubric: "(83) Gusts are visible as darker cat's-paws before they hit."
- Keep 72's haze, fog height and horizon look.
- Ocean upgrade evaluation (45, FFT backend) stays separate; if this ticket finds the periodic look cannot be fixed without FFT, say so in `## Blocked`.

## 6. Steps

1. Reproduce: `tools/quality.sh flat_calm triangle_12`.
2. Add the detail layer and its knobs.
3. Re-run the gate.

## 7. Tests

- Existing water tests pass (surface height, drawn-vs-physics match).

## 8. Quality gates

`tools/quality.sh flat_calm triangle_12`: **Water** at least 4 in flat_calm and at least 3 in triangle_12; the judge no longer names a lattice, grid or bands in flat_calm; no other rubric line drops; every image check passes (the triangle_12 horizon check has a thin margin: do not brighten near the horizon). Up to 5 fix rounds, then `## Blocked`. Never run `--accept`.

## 9. Out of scope

- FFT ocean backend (45). Sea floor (82). Wake and spray (73).

## 10. Done when

- [x] flat_calm Water ≥ 4 with no lattice complaint; triangle_12 Water ≥ 3; image checks pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#83 Art pass: non-repeating detail on a calm sea".

## Built (2026-12-09)

Shading only; `Waves` heights untouched (02's parity tests pass).

- **Ripple detail** (`water/sea_detail.gd`, `shaders/ocean.gdshader`): one tiling 256² slope texture (seamless simplex FBM, built once in code, mipmapped so distance averages the slopes flat) sampled in up to three layers at 3.1 / 7.9 / 19.3 m, each along the wind turned by its own offset, stretched 2x across it (crests lie across the wind) and drifting downwind. The sum never repeats. Each layer fades with the pixel footprint (`detail_fade_lo..hi`). Strength follows the local wind (`detail_calm` in no wind, full from `detail_light_air_mps`) and drops to `detail_rough` as the local waves build. Layers by ocean grid (graphics preset): 1 on Low (100), 2 on Medium / Steam Deck (150), 3 on High (200).
- **Gust cat's-paws:** `SeaDetail` samples the real wind through the Wind API around the camera: a 128-sample profile of `Wind.gust_at` along the base wind (the shader slides it downwind at the base speed between samples, so gusts move toward the boat and show before they hit) and a 24x24 grid (12x12 below the High grid) over 1600 m of `|velocity_at(p)| / (base x (1 + gust))`, which carries island lee and acceleration (22) and squall fronts (17). 24 samples a frame; a pass refreshes in about 0.4 s. Where the local wind beats the base by 0.3..2 m/s the water darkens (up to 20%), its ripples grow and it reflects less sky, in wind-driven patches 40 m across. Lee water is smoother.
- **Lattice and bands removed:** `calm_facet_gain` 1.8 -> 1.0 (the exaggerated 3 m facets drew straight-edged bands near the boat); facets squashed thinner than `facet_min_px` one way blend to the smooth normal; the Gerstner normal fade uses the footprint's larger extent (`normal_aa_iso`; short crests running toward the camera stayed resolved far out and crossed into the "dotted lattice" toward the horizon); the tone noise octaves are turned off the world axes and fade with the footprint.
- 72's haze, fog height and horizon colours untouched; nothing brightens near the horizon (triangle_12 horizon check 1207/1207).

Gate rounds (`tools/quality.sh flat_calm triangle_12`, Water flat_calm / triangle_12):

| Round | Change | Water | Judge on the pattern |
|---|---|---|---|
| 0 (main) | none | 4 / (run broken by a mid-run edit) | flat_calm baseline 3; bands visible |
| 1 | ripple layers, cat's-paws, facet gain 1.0 | 4 / 4 (Wind 4) | "faint grid-like repeat toward the horizon" |
| 2 | tone noise turned + footprint fade | 4 / 4 | same |
| 3 | thin facets smooth | 4 / 4 | same |
| 4 | isotropic Gerstner fade in a calm | 4 / 3 | flat_calm clean; triangle_12 "grid near the horizon" |
| 5 | isotropic fade at all strengths, ripples along the wind, fade a little later | 4 / 4, Wind 4 | none: "no visible tiling" in both |

Round 5: flat_calm Water 4, Boat motion 4, Overall 4; triangle_12 Water 4, Wind 4, Boat motion 3, Overall 4 (baselines 3/4/3 and 3/3/3/3: no drop); images 1206/1206 and 1207/1207. The only gate FAIL is triangle_12's `heel_upwind_10` "n/a (no data)", which needs triangle_06 / tack_jibe in the same run (as in 72). Water and Wind rose above the stored baseline; re-accepting it (`--accept`) is Yoeun's call.

Frame cost (`tools/perf_probe.tscn`, 12 kn, sunny, 6 s warm-up, Mac fullscreen at native size, before -> after): Steam Deck preset 17.4 -> 17.6 ms (2 ripple layers, 12x12 wind grid); High 27.2 -> 31.4 ms (ripples about 1.2 ms, wind field and cat's-paws about 1.1 ms, the rest the larger shader). At 1280x800 both presets stay at the display cap. The wind sampling costs about 0.1 ms of CPU a frame; the ripple texture is built once in about 35 ms at load. learn_fog and wake_night image checks still pass (the blocky night light on the water is ticket 95's, unchanged).

For 72 (water and horizon, blocked): flat_calm and triangle_12 no longer name a lattice, grid or bands and both score Water 4, so 72's calm-sea complaint is gone. Its gate also needs region_tour and harbor_visit (lagoon floor from 82, now done) and 84 (triangle_12's top-down still in daylight, still todo; the judge still calls leg3 "dark and murky"). Re-judge 72 after 84.
