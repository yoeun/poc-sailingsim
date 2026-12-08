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

- [ ] flat_calm Water ≥ 4 with no lattice complaint; triangle_12 Water ≥ 3; image checks pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#83 Art pass: non-repeating detail on a calm sea".
