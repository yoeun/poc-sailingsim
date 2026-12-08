# 82 Art pass: lagoon sea floor

Milestone: M3 Islands and navigation (quality fix) · Status: see README

## 1. Goal

From the water and horizon art pass (72, `## Blocked again`, 2026-12-07): the judge holds the **Water** line at 3 in region_tour and harbor_visit because the lagoon "reads as flat mint / turquoise with no distinct sand or reef" and shows "large angular facets". That is the sea floor's content, not the water surface: one sand bottom type covers the whole lagoon and the floor mesh is 10 m flat-shaded triangles. Make shallow water look like a real tropical lagoon seen through clear water: sand, seagrass, coral heads and rock in believable patches, with no visible mesh grid.

## 2. Depends on

- 54 (region file, depth and bottom maps, `SeabedMesh`). 72 is `blocked` but its sea floor patches and caustics are merged, so it is not a dependency.

## 3. Files

- `world/region/seabed_mesh.gd` (mesh resolution near the boat / in shallow water, smooth normals)
- `shaders/seabed.gdshader` (72 added world-anchored patches and caustics; build on them)
- `data/regions/tropical/bottom.png` and the region `.tres` only if the bottom types themselves change (see 5)
- Tests for anything touched in `tests/test_seabed_real.gd`, `tests/test_region.gd`

## 4. Interfaces

None new. Look knobs as exports or in the region / water config.

## 5. Behaviour

- **Variety:** in 0.5-10 m of water the floor shows at least sand, seagrass and coral/rock as distinct patches with soft edges, sized 5-50 m, world-anchored (they do not swim with the camera). Deeper water fades to a darker blue-green as now.
- **Gameplay types are data:** `bottom.png` drives grounding (sand, coral, rock) and anchor holding. Visual-only detail (seagrass, colour variation within sand) must not change those types. If coral heads or rock patches are added to the bottom map, they must also be correct for grounding and anchoring, and 19's and 07's tests must still pass; say so in the commit.
- **No grid:** no visible 10 m triangles: finer mesh in shallow water near the camera and/or smooth normals; keep the build time limit of `test_seabed_real` (2 s; it is already tight at ~1.7 s, so do not make the build slower: refine lazily or near the boat only).
- **Keep** 72's caustics and floor shadow strength unless the change clearly beats them.

## 6. Steps

1. Reproduce: `tools/quality.sh region_tour harbor_visit`, read the Water and Overall reasons.
2. Mesh: remove the visible grid.
3. Floor look: bottom variety.
4. Re-run the gate.

## 7. Tests

- Grounding, anchor, region and seabed tests pass; `test_seabed_real`'s 2 s build limit is not relaxed.

## 8. Quality gates

`tools/quality.sh region_tour harbor_visit`: **Water** at least 4 in both; no rubric line drops below the current run; every image check passes. Up to 5 fix rounds, then `## Blocked` per README step 6. Never run `--accept` (Yoeun does).

## 9. Out of scope

- The water surface shader (72, 83). New islands or regions (66, 43).

## 10. Done when

- [ ] Water ≥ 4 in region_tour and harbor_visit; image checks pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#82 Art pass: lagoon sea floor".
