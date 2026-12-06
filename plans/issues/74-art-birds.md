# 74 Art pass: birds

Milestone: M5 Feel and wildlife (quality fix) · Status: see README

## 1. Goal

The 68 judge scores **Wildlife** 2 (`68-quality-loop.md`, `## Blocked`): birds are a few dots, and the stern followers did not show in the clip. Ticket 28 built birds at true size (gull 1.2 m, booby 1.5 m), so from the chase camera at 100 m+ they are a few pixels; the PoC drew them 1.6× larger. Make birds read clearly so Wildlife averages at least 4.

## 2. Depends on

- 28 (birds), 54 (islands feed `Birds.setup`), 68, 71.

## 3. Files

- `world/wildlife/birds.gd`, `world/wildlife/bird_mesh.gd` (`BirdMesh.params` scale), `shaders/bird_flap.gdshader`, `world/wildlife/species/*.tres`

## 4. Interfaces

None new; a display-scale knob in the species data if needed.

## 5. Behaviour

- Birds are readable from the chase camera: a display scale (start at the PoC's 1.6×), a clear silhouette and wing flap, contrast against sky and water.
- **Stern followers:** within 2 km of land, the 3 followers are actually visible over the stern in the chase view (check their spawn and follow logic, and that the scenario sails within 2 km of land).
- Behaviour rules from ticket 28 (counts, night/storm fade, heights) stay.

## 6. Steps

1. Reproduce with `tools/quality.sh birds region_tour`. 2. Scale and silhouette. 3. Followers. 4. Re-run the gate.

## 7. Tests

- `tests/test_birds.gd` still passes; add a test that followers exist and sit behind the stern when the boat is within 2 km of land.

## 8. Quality gates

`tools/quality.sh birds region_tour harbor_visit`: **Wildlife** scores at least 3 in each and averages at least 4; no other line drops. Up to 5 fix rounds, then `## Blocked`.

## 9. Out of scope

- Fish and dolphins (29). Gull calls (26).

## 10. Done when

- [x] Wildlife averages ≥ 4, none under 3; followers visible.
- [x] `tools/check.sh` prints `CHECK PASSED`; baseline re-accepted; status done; squash-merged as "#74 Art pass: birds".

## Result (2026-12-05)

`tools/quality.sh birds region_tour harbor_visit` (judge claude-sonnet-5-5) passed on the first fix round: **Wildlife** 4 / 4 / 4 (birds / region_tour / harbor_visit), Overall 4 / 4 / 4, Water — / 3 / 4; all image checks pass. Baseline re-accepted for the three scenarios. Round 0 on main gave birds Wildlife 2 (68's baseline); harbor_visit on main already scored Water 3, Overall 3 against its older (pre-72) baseline of 4 / 4, so its drops in the intermediate runs were not from this ticket.

- Display scale: `SpeciesData.display_scale` (1.6 in gull.tres and booby.tres) feeds `BirdMesh.params/build/wing_uniforms(kind, scale)`; spans in the data stay true.
- Silhouette: `bird_flap.gdshader` shades faces turned toward the sea by `underside_shade` (0.45), so birds seen from below read dark against the sky.
- Followers: they never reached the stern in the scenario because the boat was placed (teleported) after `setup()` and they flew over from the old place. `Birds` now re-places them at the first step and on any boat jump (> `JUMP_MPS` 30 m/s). Each follower keeps a lane (port / centre / starboard, `FOLLOW_LANE_M` 6 m) and the far-back ones fly lower (`FOLLOW_UP_PER_BACK`), still within 8–15 m up and 5–20 m back, so all three stay in the chase view.
- Gate wiring: region_tour and harbor_visit now list "Wildlife" in their rubric; the rubric's Wildlife line gained a (74) bullet (readable, followers in the chase view) in place of the "true to size, a few pixels" note.
