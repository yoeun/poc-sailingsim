# 79 Fix: solid, better-looking hull

Milestone: M1 Core sailing (visual fix) · Status: see README

## 1. Goal

Yoeun (2026-12-06, playing the game): "the boat model itself needs some improvement, especially the front which is not a solid body. The port and starboard parts of the hull don't meet in front. There is a gap." Make the hull a closed, solid body from every camera angle (bow, stern, deck, waterline) and improve its shape while keeping the low-poly style. Yoeun judged the wheel, Windex, telltales and flag good, so leave those alone.

## 2. Depends on

- 04 (hull mesh and `STATIONS`), 27 (wheel on pedestal, flag on backstay in `HullMesh`). Both done.

## 3. Files

- `boat/hull_mesh.gd` (`STATIONS`, `_hull()`, the cabin/keel/bulb/rudder boxes)
- `tests/test_hull_mesh.gd` (new)
- Anything that attaches to hull coordinates: `boat/sail_rig.gd` (mast/tack positions `JIB_TACK`, `MAST_Z`), `boat/anchor_visual.gd` (bow roller / bow position `Anchor.bow()`), `boat/fx/bow_wave.gd`, `boat/fx/wake_trail.gd`, docks and berths (`DockData.berths`), `boat/close_lod/`. Do not move the physics (`BoatConfig` dimensions: loa 9.75 m, beam 3.56 m, lwl 8.53 m, draft 1.7 m); the mesh must stay inside those.

## 4. Interfaces

None new. `HullMesh.build(root)` still returns `{"boom", "rudder"}` pivots; keep every node name other code looks up.

## 5. Behaviour

- **Closed bow:** the port and starboard hull sides meet at a single stem line from the keel line up to the deck at the bow (no gap, no see-through slit, no half-beam ≥ 0.05 m sliver). Today the bow station is `Vector4(-4.9, 0.05, 1.1, 0.25)`, so the two sides stop 0.1 m apart and the faces there are not joined.
- **Watertight:** the hull mesh is a closed surface: every edge is shared by exactly two triangles (hull sides, bottom, transom, deck). No missing faces at the transom, keel root, or deck edge. Normals point outward; both-sided rendering must not be needed.
- **Better shape, still low-poly:** at least 8 stations instead of 6, with a raked stem (the bow leans forward above the waterline), some sheer (the deck line rises at bow and stern), a flared bow and a sloped, closed transom; the boot stripe and white topsides keep their colours. Target 400–900 triangles for the hull alone. Beam and length stay within `BoatConfig` (loa 9.75 m, beam 3.56 m).
- **Attachments stay attached:** mast step, forestay/jib tack at the stemhead (`JIB_TACK`), bow roller and anchor, cockpit, wheel, rudder and the keel/bulb sit correctly on the new hull (no floating or sunk parts). Update `JIB_TACK` and related constants if the stem moves, and keep `SailRig` consistent.
- **Close LOD (ticket 33):** the first-person close-up and the 15 m chase camera both look right; no seams between hull and deck at close range.
- Docks: berth positions and the boat's collision/contact extents (ticket 65 later) use physics dimensions, not the mesh, so nothing else moves.

## 6. Steps

1. Reproduce: screenshot the bow from front-left, front, front-right and above at close range (windowed temp scene; delete it after). 2. New stations and a closed-surface builder (add a stem cap or merge the first station to a point at beam 0). 3. Re-seat attachments. 4. Mesh test. 5. Before/after screenshots.

## 7. Tests

`tests/test_hull_mesh.gd` (headless, builds the hull and reads the ArrayMesh arrays):
- The hull is watertight: edge-count check over the index/vertex arrays (merge vertices by position within 1 mm first): no edge belongs to fewer than two triangles.
- The bow tip: every vertex with z less than −4.8 has |x| < 0.01 (closed at the stem).
- Hull bounds: |x| ≤ 1.78 (beam 3.56 m / 2), z within [−4.9, 4.9], lowest hull vertex above −1.0 m (keel and bulb are separate parts).
- Hull triangle count is within 400–900.
- `JIB_TACK` lies on or within 0.05 m of a hull vertex at the stemhead; the mast base lies inside the deck outline.

## 8. Quality gates

None of its own. Look at the screenshots yourself (bow close, 15 m chase, from above) and say which. If any quality baseline's stills include the bow and legitimately change, do NOT run `--accept`: report which stills changed so Yoeun can accept them.

## 9. Out of scope

- Physics dimensions, sails, wheel, flag, Windex, telltales, wake. Other boats (docks, ticket 65).

## 10. Done when

- [ ] Bow closed, hull watertight (tests pass); screenshots show no gap from any angle.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#79 Fix solid hull model".
