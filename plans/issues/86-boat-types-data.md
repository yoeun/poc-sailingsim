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
- `BoatTypes.get_type(id)` (`get` is Object's own method and cannot be redefined), `BoatTypes.all()`, default `&"sloop32"` (`BoatTypes.DEFAULT_ID`, `BoatTypes.default_type()`).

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

- [x] All boat numbers come from `data/boats/sloop32.tres`; behaviour bit-identical.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#86 Boat types: one data file per boat".

## Build notes (#86)

- **Files.** `sim/boat_type.gd` (BoatType), `sim/boat_types.gd` (BoatTypes: `data/boats/index.tres`, the only id -> file map), `sim/polar_table.gd` (PolarTable), `data/boats/sloop32.tres` plus its parts `sloop32_physics.tres` (was `data/boat_config.tres`), `sloop32_motor.tres` (was `data/motor_config.tres`), `sloop32_anchor.tres` (was `data/anchor_config.tres`: ground tackle and bow roller), `sloop32_grounding.tres` (was `data/grounding_config.tres`: keel, bow and rudder probes), `sloop32_polar.tres` (was `Polars`' consts). `BOAT_SLOOP32` in en.csv. Price is 0 for now: ticket 90 sets the prices.
- **How consumers find the type.** `PlayerBoat.boat_type` (set by `setup(type, livery)` before the boat enters the tree, else the save's `boat_type`, else the default). Nodes under the boat call `BoatTypes.of(self)` (nearest ancestor with a `boat_type`, else the default: the K1 display boat, tests); sim code uses `BoatTypes.of_physics(p)` (`BoatPhysics.boat_type`, set by PlayerBoat). Static helpers take an optional type (`HullMesh.build(root, t)`, `SailRig.jib_telltale_default(i, t)`, `FirstPersonRig.boom_distance(pt, boom, t)`, `Wheel.sole_y(t)`/`hub_y(t)`, `CockpitDetail.seat_top_y(t)`/`coaming_top_y(t)`, `WakeTrail.width_at_speed(stw, base_m)`).
- **What moved.** Hull stations/flare/rake, deck, cabin, cockpit sole, keel, bulb, rudder; mast, boom, forestay tack, backstay foot, chainplates, spreader share, main head chord, jib head/foot/clew rise, pole, traveller, winch; cockpit ends, seats, coamings, pedestal, helm offset, ensign hoist; pulpit/pushpit and nav light positions; anchor ball; fenders, bow and stern cleats; companionway, forehatch; bow points (`bow_x` 4.87 = outline bow for docking, `bow_point_x` 4.6 for manual docking and lessons); dock side points; contact outline (`HullOutline.sloop32()` is gone; AI boats scale the default type's outline); bow spray point, wake base width, exhaust, prop foam; sound points (AudioDirector); polar (auto-sail reads its boat's table through `Autopilot.polar`, set by `AutoTuning.apply`; `Polars.*` is the default type's table for the HUD, traffic and tests). The main luff comes from `physics.main_luff_m` (SailRig's FULL_LUFF was the same 11 m).
- **Auto-sail overrides.** `BoatType.auto_overrides` (AutoConfig property -> value, applied over `data/auto_config.tres` by `auto_config()`); empty for the Sloop 32, whose tuning stays the base file (so the F5 panel still edits and saves it).
- **BoatConfig defaults.** The particulars (`mass_kg`, `lwl_m`, `loa_m`, `beam_m`, `draft_m`) default to 0 and are listed in the physics file; `GroundingConfig.keel_draft` defaults to 0. The other BoatConfig/MotorConfig/AnchorConfig defaults stay as generic starting values a type's file overrides (a new type should list every value it means). The grep for the Sloop's numbers outside `data/boats/` finds only tests, comments and non-player boats (island scenery `boat_meshes.gd`, the AI `SLOOP_MESH_M`, `dock_builder` and `shapes.gd`'s design boat, which size the docks).
- **PartTags** (the K1 display boat) is the default type: its rig, deck and stations come from it, its own label points are the display model's.
- **Save.** `SAVE_VERSION` 2 with a top-level `"boat_type"`; `SaveGame.boat_type_id(d)` gives `sloop32` when missing. Fixtures regenerated as `tests/fixtures/saves/v2_docked.json`, `v2_sailing.json` (was v1_*).
- **Bit-identical.** A 10-minute triangle_12 run (state every minute at full precision), every boat mesh's vertex count and vertex hash, the node count and the contact outline were recorded on main before the change and are identical after; triangle summary lines match main. `tests/test_boat_types.gd` (physics shard) pins the hull mesh (1308 vertices, AABB) and outline, checks saves without a type, and builds a 0.8x test type (`scaled_type()`) in a World that sails 60 s on auto-sail with its outline, masthead light and cleats scaled.
- **For 87-90.** Livery goes in `PlayerBoat.setup(type, livery)` (stored as `livery`, unused). New types: add `data/boats/<id>.tres` (+ parts) and the id to `index.tres`; give every geometry field, a polar and `sound_points`. Swapping the boat at a berth (90) needs a rebuild: `setup()` only works before the boat enters the tree (World's PlayerBoat is in world.tscn; WorldLoader with `Game.pending_load["boat_type"]` is the simplest path). Hull colours are still `HullMesh` consts (87).
- **Checks.** `tools/check.sh`: CHECK PASSED (1044 tests). `tools/quality.sh triangle_12 docking`: QUALITY PASSED (triangle_12 targets 8/8, judge 3/3/4/3; docking judge 4/3/4). No baseline change.
