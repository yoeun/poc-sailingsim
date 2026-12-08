# 86 Boat types: one data file per boat (Sloop 32 first)

Milestone: M13 Boats and liveries · Status: see README

## 1. Goal

Yoeun (2026-12-08): "Add support for different colors and types of boats." Types must be real boats with their own size, speed, handling and sail plan, bought at a marina (tickets 88-90). Today everything is built around one boat, the Sloop 32: `data/boat_config.tres` (BoatConfig, ticket 04), the hull mesh's `STATIONS` and fittings (79), sail rig positions (`MAST_Z`, `JIB_TACK`, 05), close LOD and first-person eye (33), nav light positions (30), hull contact outline (65), docking fit (23), anchor bow position (07), motor (06), auto-sail tuning (`data/auto_config.tres`, 08) and the polar table used by the races (12, 71). This ticket moves every boat-specific number into one `BoatType` resource per boat, with the Sloop 32 as the only type, and changes nothing the player sees or the tests measure.

## 2. Depends on

- 04, 05, 06, 07, 08, 12, 23, 25, 30, 33, 65, 79. All done.

## 3. Files

- New `sim/boat_type.gd` (`class_name BoatType`, Resource) and `data/boats/sloop32.tres`; `data/boats/index.tres` listing the types (like `RegionIndex`, ticket 43; only one place maps an id to a file).
- `sim/boat_config.gd` / `data/boat_config.tres` (fold into or reference from BoatType), `data/motor_config.tres`, `data/auto_config.tres` (boat-specific values only)
- `boat/hull_mesh.gd`, `boat/sail_rig.gd`, `boat/sail_mesh.gd`, `boat/close_lod/`, `boat/nav_lights.gd`, `boat/anchor.gd`, `boat/anchor_visual.gd`, `boat/fx/` (bow wave, wake width), hull contact outline (`HullOutline`), docking (berth fit, fender offsets), first-person rig eye positions, the polar table(s)
- Save (25): the boat type id in the save; `SAVE_VERSION` bump and regenerated fixtures (`tests/fixtures/saves/`, see 25's notes)

## 4. Interfaces

- `BoatType`: `id: StringName`, display name key (`BOAT_<ID>` in `data/text/en.csv`), price (for 90), physics (`BoatConfig` or its fields), motor, hull geometry (stations, freeboard, sheer, keel, rudder, cabin), rig (mast position and height, boom, jib tack, sail areas, reef factors), fittings positions (nav lights, anchor roller, wheel/tiller, pedestal, flag), contact outline, berth needs (length, beam, draft), first-person eye positions, auto-sail tuning overrides, polar table.
- `PlayerBoat.setup(type: BoatType, livery)` (livery is ticket 87; pass null here).
- `BoatTypes.get(id)`, `BoatTypes.all()`, default `&"sloop32"`.

## 5. Behaviour

- **No change:** with the Sloop 32 type, every test, race result and quality still matches the current main exactly (bit-identical headless runs: compare triangle summary lines and a 10-minute snapshot before/after).
- **No hard-coded boat numbers left:** grep for the Sloop 32's numbers (9.75, 3.56, 8.53, 1.7, 5126, `MAST_Z`, `JIB_TACK`, `STATIONS`) outside `data/boats/` finds nothing but tests and comments. A test checks that a second test-only type (scaled 0.8x) builds the boat, sails, contacts and lights without errors.
- Loading a save without a boat type id loads the Sloop 32.

## 6. Steps

1. List every boat-specific constant (grep the files above). 2. BoatType + sloop32.tres + index. 3. Move each consumer to read from the type. 4. Bit-identical checks. 5. Save version bump.

## 7. Tests

- Before/after equality: triangle summary lines, a 10-minute recorded run, hull mesh vertex count and bounds, contact outline.
- The scaled test type builds and sails 60 s headless with no errors.
- New tests go into a shard list in `tools/check.sh`.

## 8. Quality gates

`tools/quality.sh triangle_12 docking`: unchanged scores and behaviour metrics. Never run `--accept`.

## 9. Out of scope

- Colours and name (87). New boat types (88, 89). Buying boats (90).

## 10. Done when

- [ ] All boat numbers come from `data/boats/sloop32.tres`; behaviour bit-identical.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#86 Boat types: one data file per boat".
