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

- [ ] Water line averages ≥ 4 on the four scenarios, none under 3; image checks pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; baseline re-accepted; status done; squash-merged as "#72 Art pass: water and horizon".
