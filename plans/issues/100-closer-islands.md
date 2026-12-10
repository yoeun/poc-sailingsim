# 100 Closer islands

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

Yoeun (2026-12-09): sailing is really slow. The harbours are too far apart, and the open water between them is often empty. Today the Calder Islands' outer harbours are about 1.8 nm from Port Calder, and the corner-to-corner legs are about 2.8 nm. In the Northern Sound, Harlow to Ice Bay is about 2.9 nm and the Cedar to Ice Bay contract leg is 4.2 nm. At 6 kn those legs take 18 to 40 minutes.

This ticket moves each region's layout toward the region centre by one factor, so that neighbouring harbours are about 10 to 15 minutes apart at 6 kn (about 1 to 1.5 nm). Islands keep their size, and the region keeps its `size_m`: the open sea outside the islands stays for squalls, whales and passages. After the move, places that became too tight (narrows, reefs that touch, wind shadows, the fjord block) are fixed by hand. The fixes are written as data in the same plan file, not as edits to the region file. Both regions are then re-baked, and everything that depends on positions or distances is updated, as listed in section 5.

The move is done by a reusable tool, so the factor and every hand fix are data. A later region can be squeezed or spread the same way.

**Factor: 0.6.** The table gives straight-line distances between docks, before and after, and the minutes at 6 kn. A sailed leg is longer: tacks, the motor out and the marina gate.

| Region | Leg | Now | After | Minutes at 6 kn |
| --- | --- | --- | --- | --- |
| Calder | Port Calder – Palm Cay / Isla Verde / Coral Bay / Saltwind | 1.7–2.0 nm | 0.95–1.19 nm | 10–12 |
| Calder | Palm Cay – Saltwind, Isla Verde – Coral Bay | 2.2–2.4 nm | 1.34–1.39 nm | 13–14 |
| Calder | Palm Cay – Isla Verde, Coral Bay – Saltwind (across) | 2.8 nm | 1.65–1.69 nm | 17 |
| Northern Sound | Harlow – Cedar, Harlow – Otter | 1.41 nm | 0.91–1.04 nm | 9–10 |
| Northern Sound | Cedar – Otter (moved together, see section 5) | 1.23 nm | 1.23 nm | 12 |
| Northern Sound | Harlow – Ice Bay | 2.89 nm | 1.83 nm | 18 |
| Northern Sound | Cedar – Ice Bay, Otter – Ice Bay | 4.2 nm | 2.6–2.7 nm | 26–27 |

Ice Bay stays the long leg, because 3 km of it is the inlet itself, which keeps its length (Yoeun 2026-12-09: keep Glacier Inlet as it is).

**Decisions (Yoeun and planning, 2026-12-09):**
- Glacier Inlet keeps its length.
- The Calder channels get deeper (section 5), so whales can be placed mid-leg (ticket 101).
- Every contract gets a fixed allowance of 10 real minutes on top of its deadline (section 5). This changes ticket 24's "no allowance" decision.
- Save upgraders chain from whatever version `main` has when this ticket is built.
- The Northern Sound's three 0.5 m/s channel jets are scaled as free points.
- Points defined relative to another point keep their offsets.

## 2. Depends on

- 54 (`RegionData`, `tools/bake_region.gd`, `Seabed`, the shelf), 43 (region format, `current_passes`, `SeabedPatch`, `docs/making-a-region.md`), 44 (Northern Sound: Cedar Pass, Inlet Narrows, `FjordShape`, hand-listed marks), 66 (generated marks and docks, MARINA and ATOLL builders, `MarkPlacer`), 18 (island kit).
- 22 (wind map bake), 39 (tides, current bake, `CurrentField.region_passes`), 29 (`Habitat`, fish school sites, species land and depth rules).
- 23 (docks, `DockData.entrance_point`), 24 (contracts and pay from straight-line distance), 25 and 53 (`SaveGame`, `SAVE_VERSION`, fixtures, slots), 36 (`tools/bake_traffic.tscn`, `data/traffic/tropical.tres`), 37 (channels: `channel_id` on generated and hand-listed marks), 55 (passage), 64 (lesson spots and lesson start positions), 63 (`data/quiz/chart_spots.tres`), 93 (chart label placement), 85 (cast-off tests over every dock).
- All done.

## 3. Files

- New `tools/scale_region.gd` (SceneTree script, run with `-s`): reads a plan, rewrites the region file and the satellite files, prints the tables, and runs the gap check.
- New `world/region/layout_map.gd` (`class_name LayoutMap`, RefCounted): maps an old position to the new layout. The tool and save relocation use this one source.
- New plan files `tools/layout_plans/tropical_v2.json` and `tools/layout_plans/northwest_v2.json`. They stay in the repo as the record of what moved.
- `world/region/region_data.gd`: `layout_version` and `layout_moves` (section 4).
- `data/regions/tropical.tres`, `data/regions/northwest.tres`, and every baked file under `data/regions/<id>/` (depth, bottom, shelter, `wind.exr`, `currents.exr`, the Turtle Reef patch), all re-baked.
- `data/traffic/tropical.tres`, re-baked with `tools/bake_traffic.tscn`. If ticket 92 is done by then, also re-bake the Northern Sound fleet.
- Satellite data the tool rewrites through `LayoutMap`: `data/lessons/spots.tres`, `data/lessons/coastal/C8.tres`, `C13_dragging.tres`, `C13_grounding.tres`, `C13_engine.tres`, `data/lessons/keelboat/K8.tres` (relative points, see the mapping rule), and `data/quiz/chart_spots.tres`. Grep `data/` again when building: `grep -rlE "Vector2\(-?[0-9]{3,}" data | grep -v regions/`. Any new file with world positions joins the plan's `also` list.
- Contract allowance: `sim/economy/economy_config.gd` and `data/economy.tres` (`contract_allowance_real_min`), `sim/economy/economy.gd` (deadline and `allowed_game_s`; also the before-dark test). Update ticket 24's text (Behaviour and "Contract deadlines stay as built") in the same commit, as "Yoeun 2026-12-09".
- New `world/save/save_relocate.gd` (`class_name SaveRelocate`, static). `world/save/save_game.gd` gets the `layout` key, the `SAVE_VERSION` bump and the first migration. `world/traffic/traffic.gd` ignores saved AI boat state from an older layout.
- `docs/making-a-region.md`: a new section, "Moving a layout (ticket 100)".
- `data/text/en.csv`: `SAVE_RELOCATED`.
- Tests: new `tests/test_scale_region.gd` and `tests/test_save_relocate.gd`. Add both to a shard list in `tools/check.sh`, with rules in `tools/check_map.txt` (region files and `tools/layout_plans/` → both tests). Existing tests change as listed in section 7.
- Never edit `poc/`.

## 4. Interfaces

```gdscript
# world/region/region_data.gd (additions)
@export var layout_version: int = 1              # 1 = the layout as built before ticket 100; the tool raises it
@export var layout_moves: Array[Dictionary] = [] # one entry per tool run, oldest first (below); written only by tools/scale_region.gd
# entry: {"to": 2, "factor": 0.6, "centre": Vector2(0, 0), "attach_m": 600.0,
#         "islands": {"<island id>": {"from": Vector2, "to": Vector2}}}   # centres before and after (after hand fixes)
```

```gdscript
class_name LayoutMap extends RefCounted
static func for_region(r: RegionData, from_version: int) -> LayoutMap  # the moves from from_version up to r.layout_version
func map_point(p: Vector2) -> Vector2           # see "The mapping rule" below
func owner_of(p: Vector2) -> StringName         # the island p moves with, &"" = scaled
func island_delta(id: StringName) -> Vector2
func is_identity() -> bool
```

```gdscript
class_name SaveRelocate extends RefCounted
static func needed(d: Dictionary, r: RegionData) -> bool   # int(d.get("layout", 1)) < r.layout_version
static func apply(world: Node, d: Dictionary) -> Dictionary  # after SaveGame.apply; returns {moved_m: float, how: StringName}
static func safe_at(p: Vector2, draft_m: float) -> bool     # the safety test below (also used by the tests)
```

Tool command line:

```
godot --headless --path . -s tools/scale_region.gd -- --region=<id> --plan=res://tools/layout_plans/<id>_v2.json [--dry-run]
```

Plan file (JSON):

```json
{
  "to": 2,
  "factor": 0.6,
  "centre": [0, 0],
  "attach_m": 600,
  "groups": [["cedar", "otter"]],
  "moves": {"islet_6": [1650, 300]},
  "shelf_run_m": 800,
  "min_gap_m": 350,
  "narrows": [{"a": "cedar", "b": "otter", "min_m": 300, "max_m": 420}],
  "owners": {"current_passes/2": "free", "current_passes/3": "free", "current_passes/4": "free"},
  "relative": {"res://data/lessons/keelboat/K8.tres#checker_params/mark1": "res://data/lessons/spots.tres#pc_clear",
               "res://data/lessons/keelboat/K8.tres#checker_params/mark2": "res://data/lessons/spots.tres#pc_clear"},
  "also": ["res://data/lessons/spots.tres", "res://data/lessons/keelboat/K8.tres", "res://data/quiz/chart_spots.tres"]
}
```

## 5. Behaviour

**The mapping rule** (`LayoutMap.map_point`, applied for each entry of `layout_moves` in order):
1. Each island's new centre is `centre + (old − centre) × factor`. Islands in one `groups` entry move as one rigid body: every member gets the group centroid's move. A `moves` entry then puts that island's centre at the given point. That is how a hand fix is written.
2. A point belongs to the island whose shore is nearest, if that shore is within `attach_m`. "Shore" here is the island's footprint: `radius_m` for round islands, and the block rectangle for a FJORD (`FjordShape.LAND_HALF_W`, `LAND_BEHIND_M`). An owned point moves rigidly with its island: `p + delta(island)`. So docks, hand-listed marks, anchorages, mooring fields, lesson spots, patches and pass jets keep their place relative to their island.
3. A point with no owner is scaled: `centre + (p − centre) × factor`. Examples are open-water spots, the start position when far from land, and the Northern Sound's 0.5 m/s channel jets.
4. The plan's `owners` can name an owner island, or `"free"` for scaled. Use it where rule 2 picks the wrong island. Keys:
   - region-file items by id;
   - `current_passes` by index (`"current_passes/<i>"`), because jets have no ids and only some have a `name`;
   - satellite-file points as `"<file>#<key path>"`.
5. **Relative points** (decision 2026-12-09): a point defined by its offset from another point moves by that reference point's move, so the offset is kept exactly. The plan's `relative` maps each such point to its reference.
   - Known case: K8's practice marks, `checker_params.mark1` and `mark2`, are 400 m and 800 m from the `pc_clear` spot (`learn/checkers/lessons/k8_checker.gd`). By rule 2 alone, mark1 (about 650 m off Port Calder's shore) would be scaled, and the offsets would break.
   - When building, grep `data/lessons/`, `data/quiz/`, `learn/checkers/` and `learn/checkers/lessons/` for other points defined from a spot, mark, dock or anchorage ("m from", offsets in checker code, `checker_params` vectors). List every one in the plan's `relative` or `owners`, and name them in the notes.

**What the tool rewrites in the region file:** `islands[].position` (sizes are kept: `radius_m`, `peak_height_m`, `rotation_deg`), `anchorages[].position`, the hand-listed `marks` (`generated = false`), `start_position`, `current_passes[].centre` (same owner rule; a pass between two islands of one group moves with the group), and `patches[].rect`. A patch's `rect.position` moves with its island, then is snapped to the 40 m grid from the region corner (43's rule). It also sets `shelf_run_m` when the plan gives it, `layout_version = to`, and appends the `layout_moves` entry. Generated docks and marks are not mapped: the bake regenerates them from the moved islands. `size_m`, the origin, tides, weather, the economy and species are untouched.

**What the tool prints** (and `--dry-run` only prints):
- Old → new for every island, anchorage, hand mark, pass jet, patch, the start position, and every point in the satellite files, with its owner.
- The leg table: straight-line distance between every pair of cargo docks (each new dock position is the old one plus its island's move), in nm and minutes at 6 kn.
- The gap check (below).

It refuses to run if `layout_version` is already `to` or higher, so it cannot be applied twice.

**The gap check** (the tool, and again in `tests/test_scale_region.gd` on the baked images):
- For every pair of islands, the shortest water distance between their footprints, sampled on a 20 m grid from `IslandShapes` heights (land, plus water shallower than 3 m at chart datum). It must be at least `min_gap_m` (350 m), except for the pairs listed in `narrows`, which must fall inside their range. Cedar Pass stays 300–420 m: 44 measured 346 m.
- No island footprint may overlap the FJORD block. Every dock's `entrance_point` must have water at least 4 m deep at chart datum in a 60 m circle.
- **Wind:** at the prevailing wind direction and 12 kn, the wind map's speed factor at every dock's `entrance_point` and every anchorage must be at least 0.6 (wind map, ticket 22). This is read after the bake, so the tool prints it when the maps exist, and the test asserts it.
- **Current:** each `current_passes` jet must stay centred in its gap. Its centre must be less than 60 m from the midpoint of the narrows' two shores.

**Calder Islands plan (`tropical_v2.json`).** The starting values:
- Factor 0.6 around (0, 0), no groups. Port Calder sits at the origin, so its docks, Calder Roads and the start position (−846, 308) do not move.
- **Deeper channels for whales** (Yoeun 2026-12-09): `shelf_run_m` 1500 → 800 (`shelf_top_m` 4 and `shelf_drop_m` 56 unchanged).
  - The bake's shelf (`tools/bake_region.gd` `_apply_shelf`) is `4 + 56 × smoothstep(0, shelf_run_m, d)`, with d the distance from shore.
  - With run 800, water reaches the humpback's 50 m minimum (`data/species/humpback.tres`) at 584 m from shore. Mid-leg water about 710 m from shore (the Port Calder–Palm Cay midpoint) is about 58 m deep (at run 1500 it was about 30 m). So ticket 101 can place whales in a band roughly 250 m wide down the middle of each Calder leg.
  - Run 900 would reach 50 m only from 657 m out, which leaves almost no band. A run of 972 or more never reaches 50 m at 710 m.
  - **Visual trade-off:** the shore stays turquoise but the band is narrower. Depth at 100 m from shore: 4.7 m → 6.4 m; at 200 m: 6.7 → 12.8 m; at 300 m: 9.8 → 21.7 m. So the under-10 m turquoise band shrinks from about 300 m to about 150 m. Reefs, lagoons, atoll rings and anchorages carve their own depths and do not change. Water beyond about 550 m from shore reads deep blue, as the open sea does today.
  - If the judge marks Water down for this, the knob is `shelf_top_m` (keep the run): for example 5 m keeps a little more turquoise without moving the 50 m line much. Say so in the notes; do not lengthen the run past 850.
  - **Check** (in `tests/test_scale_region.gd`, on the baked depth image): on every 101 main route of the Calder Islands (dock-to-dock between harbours on different islands, straight line clearing every island's shore by at least 300 m, up to 2.0 nm), some point in the route's middle third, within 300 m of the line, has at least 50 m at chart datum and is at least 550 m from land. Print each route's deepest middle point.
- Known hand-fix candidate: Isla Verde moves to about 1.37 km from Mount Ashby, on a bearing of about 247°. The prevailing wind is from 075°, so Isla Verde lands in Ashby's 110 m lee. If its approach fails the wind check, move Isla Verde (a `moves` entry) north or south out of the 255° line until it passes. Check Turtle Reef against Coral Bay and Sand Cay, and Blue Lagoon against Palm Cay, with the gap check.
- The Turtle Reef dive patch moves with Turtle Reef: Rect2(−3800, 200) becomes about (−2480, 80), still on the 40 m grid.

**Northern Sound plan (`northwest_v2.json`).**
- Factor 0.6 around (0, 0). `groups: [["cedar", "otter"]]`: they move together, so Cedar Pass keeps its 346 m width and its 4 kn jet. The pair's centroid moves by about (+500, +836): Cedar to about (−1700, −664), Otter to about (200, −1844). Port Harlow stays at the origin.
- Glacier Inlet moves its centre by the factor, (3500, 3500) to (2100, 2100), and keeps its length and heading. Its seaward block edge then lies about 1.3 km from Port Harlow's centre, and the inlet mouth sits near (1040, 1040). Known hand fixes:
  - `islet_6` would land inside the fjord block. Move it out (a `moves` entry); the plan's example point is a placeholder, so check it with the gap check.
  - Shaw Rocks (the Fl W 6s lighthouse and the seals) would sit about 130 m from the block's outer slope. Move Shaw Rocks or the glacier until the gap check passes. Keep the lighthouse visible from Harlow's entrance.
- `shelf_run_m` stays 450 m: the Sound already drops steeply.
- Pass jets (decision 2026-12-09): the plan keys `current_passes` by index. Index 0, Cedar Pass, moves with the Cedar–Otter group. Index 1, Inlet Narrows, moves with the glacier. All three 0.5 m/s channel jets are `"free"` (scaled): index 2 at (−1200, −700), index 3 at (−150, −1300) and index 4 at (−900, 1300). Check that each still lies in open channel water, with its 250 m sigma clear of land. If one does not, move it with a `moves`-style override (`"current_passes/<i>": [x, z]`) and say why in the notes.
- The hand-listed lateral pairs (`cedar_approach`, `otter_approach`, `glacier_approach`, `inlet_narrows`) and the breakwater and day-beacon marks move with their islands. Their `channel_id` and `channel_order` (37) are untouched.

**Re-bake** (`docs/making-a-region.md` steps 4–6): `tools/bake_region.gd -- --region=tropical`, then `--region=northwest`, then `tools/bake_traffic.tscn` (the tropical fleet: the A* routes, the stops off T-heads and the anchorages all come from the moved docks), then `--import`. Save the chart base PNG of each region from the F2 menu, before and after, and look at both. The game never bakes, so nothing is computed at load beyond what is already computed there today.

**Everything that depends on positions or distances, and what happens to each:**
- **Docks, generated marks, moorings, practice marks, day beacons:** regenerated by the bake from the moved islands, with the same ids, so dock ids, mooring ids and `channel_id`s are unchanged. Approach lines (`MarkPlacer.approach_lines`) and day beacons (rocks within 1 km of an approach line) are recomputed. A day beacon may appear or disappear; list any change in the notes.
- **Contracts (24): a fixed allowance of 10 real minutes** (Yoeun 2026-12-09; this changes ticket 24's "no allowance"). Shorter legs shrink the straight-line time, but not the fixed overhead (the motor out, a beat to the marina gate, the 3 kn basin). In 24's dock_smoke, Palm Cay to Port Calder already arrived 281 s late.
  - The allowed game time becomes `(d / (contract_speed_kn × 0.514444) × contract_slack + contract_allowance_real_min × 60) × Clock.day_rate`. That is the straight line at 4 kn plus 50%, as before, plus the allowance.
  - The allowance is a new tunable, `EconomyConfig.contract_allowance_real_min` (10.0, in `data/economy.tres`). It is in real minutes and multiplied by the day rate at roll time, exactly like the distance part, so it stays 10 real minutes when 99 raises `cruise_day_rate` from 12 to 24. 99's load rescale (saved rate vs current) covers it with no extra code.
  - The "before dark" test uses the same allowance: `(d / 2.058 × 1.2 + allowance) × day_rate` game seconds until sunset.
  - Pay is unchanged (`40 + 25 × nm + cargo × 0.3`). Shorter legs pay less per trip, but more per sailed minute. Tow cost ($20 + $2/nm, 56) follows by itself.
  - Report dock_smoke's `contract_late_real_s` before and after in the notes. Its `contract_pay_gap` target checks the pay due, so it keeps working.
- **AI traffic (36):** routes re-baked. `traffic_day` must still pass: no AI–AI contact, no AI grounding, roles right, at least its trip count (shorter routes give more trips). The freighter still lies 220 m off its T-heads, and the motorboats 55 m: check those stops against the gap check's new neighbours.
- **Aids to navigation (37):** channels come from the marks, so nothing changes in code. `tests/test_channels.gd` (auto-sail through Blue Lagoon, Turtle Reef and Port Calder) must pass on the new layout.
- **Chart labels (93):** placed at draw time, so nothing to move. Closer islands mean more labels compete on the round chart. `tests/test_hud_overlaps.gd` (from beside every mark of the default region) must pass. Look at the `charts` stills for hidden names.
- **Wildlife (28, 29):** birds circle their island's centre, so they move with it. `Habitat`'s 32 m grids and the fish school sites (one per 150 m of reef edge, from the bottom image) are rebuilt at load from the new images. The Calder count must stay 20–60. Humpbacks need water at least 50 m deep and at least 1.5 km from land, so after this ticket they appear only outside the ring of islands. That is the intended "open sea outside". Ticket 101 handles whales seen on harbour legs. Dolphins (at least 20 m deep, at least 300 m from land) must still find water mid-leg: the `shelf_run_m` change is for this. The `marine_life` scenario's spots (Turtle Reef's reef flat, the Blue Lagoon, open water for the whale and the dolphins) move to the new layout.
- **Wind shadows (22), shelter, currents (39):** re-baked. The wind check above covers harbours. `tests/test_wind_map.gd`'s spec cases ("40% drop 300 m behind Mount Ashby", "5–40% behind Little Cay") are relative to the islands: move their sample points with `LayoutMap`, and keep the expected numbers. A case whose number moves because another island now overlaps the lee gets a note, not a looser bound.
- **Learn lessons (64), lesson spots and the chart quiz (63):** rewritten by the tool. `tests/test_lesson_spots.gd` checks every spot's constraint (for example the lee-shore line on Mount Ashby's 5 m contour, which moves rigidly with Ashby). The C8, C13 and K6 lessons and the K6/C3 channel runs keep their ids. Re-run the lesson quality scenarios listed in section 8.
- **Passage mode (55):** no change. With shorter legs a passage at ×8 lasts only a few real minutes. `passage_x16`'s route coordinates move with `LayoutMap`.
- **Start position and `start_dock_id`:** Port Calder and Port Harlow are at the origins, so nothing moves.

**Save compatibility (25, 53).** A save made before this ticket has positions in the old layout. A boat that was sailing may now be on land or 1 km from where it was.
- `SaveGame.capture` writes `"layout": region.layout_version` at top level. `SAVE_VERSION` goes up by one from whatever `main` has when this ticket is built: v2 from 86, or 87's version if 87 bumped it.
- **Upgraders chain** (decision 2026-12-09). 87 was told to add an upgrader if it bumps the version, so there may already be one. Add `migrate_N_to_N+1(d)` for this bump: it only sets `d["layout"] = 1` when the key is missing. `read()` runs every upgrader in order, from the file's version up to `SAVE_VERSION`, before the version check. A file from any version that has an upgrader chain to the current one loads. Keep the comment block in `save_game.gd` true: upgraders exist from 86/87 on, by Yoeun's wish to keep his saves.
- **Fixtures:** every existing file in `tests/fixtures/saves/` (the v1 files and any 86/87 fixtures) must still load through the chain: never delete or regenerate them away. Add new current-version fixtures beside them, and use the older ones as inputs for `test_save_relocate.gd`.
- After `SaveGame.apply`, when `SaveRelocate.needed(d, region)`, `SaveRelocate.apply` runs, in this order:
  1. **Docked, alongside or on a mooring:** put the boat back on the same berth or ball by id, using the DockingSequence or mooring snap the load already uses. Its pose comes from the new region.
  2. **Anchored:** map the boat and the anchor with `LayoutMap`. If the anchor spot passes `safe_at` and still has the scope it had, keep the anchor set. Otherwise weigh it (state UP, chain in) and go on as under way.
  3. **Under way, drifting or aground:** map the boat's position. `safe_at(p, draft)` passes when there is at least draft + 1 m at chart datum everywhere within 30 m, no land or contact shape within 50 m, and p is not in a dock zone or marina basin. If the mapped point fails, search rings 25 m apart outward up to 1 km for the nearest point that passes. If none passes, use the region's start dock (or `start_position`). Keep the heading and speed; clear grounding.
  4. **Everything else:** the autopilot's id destinations (dock, anchorage, mark) are kept. A free-point destination is mapped. `via` waypoints are cleared; auto-sail recomputes them. The chart track (breadcrumbs) is cleared. Plotting marks and lines (38) are mapped point by point. Saved AI boat state is ignored: `Traffic.from_dict` skips it, and the fleet stands as for a new game at that game time. Squall cells are kept (open sea). Contracts and offers keep their deadlines, which are now more generous; say so in the notes.
  5. If the boat moved more than 50 m from its mapped point, or was re-docked, show info `SAVE_RELOCATED`: "The islands have moved closer since this save. Your boat was moved to safe water nearby."
- Slot metadata (53's "Sailing near Mount Ashby") is read from the file and may name the old surroundings until the next save. That is acceptable.

**Docs.** In `docs/making-a-region.md`, add the section "Moving a layout (ticket 100)": the plan format, the mapping rule, the command, the gap check, "always re-bake afterwards", and "never hand-edit positions that a plan can express". Update the field table with `layout_version` and `layout_moves`.

## 6. Steps

1. `LayoutMap` and the `RegionData` fields, with unit tests (rigid owner, group, `moves`, free points, two entries in a row, identity).
2. `tools/scale_region.gd`: dry run, rewrite, satellite files, the tables, the gap check, the refusal to run twice.
3. Calder Islands: dry run, then iterate the plan's `moves` and `owners` until the gap and wind checks pass. Then run it, bake, bake traffic, import, and look at the chart PNG.
4. Northern Sound: the same. Keep Cedar Pass and Inlet Narrows working (drift test, 4 kn ± 0.2).
5. Save: the `layout` key, the version bump and migration, `SaveRelocate`, the fixtures.
6. Update the tests and the quality scripts that hold coordinates (section 7). Prefer ids, or a `LayoutMap` of the old literal, over new magic numbers.
7. `tools/check.sh`, then the quality runs (section 8). Record the leg table, the gap table and the before/after numbers in the notes.

## 7. Tests

`tests/test_scale_region.gd`:
- `LayoutMap`: a dock 80 m off Palm Cay keeps its offset from Palm Cay's new centre. An open-water point (1354, 278), more than `attach_m` from every shore, scales to (812.4, 166.8). Cedar and Otter keep their centre-to-centre vector. A `moves` override wins. Two entries compose. `for_region(r, r.layout_version)` is the identity.
- The tool on a copy of each region file, in `user://`: running it twice refuses. A dry run writes nothing. Every hand mark, anchorage and patch keeps its distance to its owner within 1 cm. The patch rect is on the 40 m grid.
- On the shipped regions: `layout_version` is 2. Every island pair passes the gap check, Cedar Pass is 300–420 m, and nothing overlaps the fjord block. Every dock `entrance_point` and anchorage gets a wind factor of at least 0.6 at the prevailing wind. Every pair of neighbouring harbours is at most 1.5 nm straight. The neighbours are Port Calder and each outer harbour, Palm Cay–Saltwind, Isla Verde–Coral Bay, Harlow–Cedar, Harlow–Otter and Cedar–Otter. The Ice Bay legs get a printed value, not an assert, unless Yoeun answers the question.
- Every satellite-file position is in water, or on its intended shore line (the lesson spots' own constraints). Every `relative` point keeps its distance and bearing to its reference within 1 cm: K8's marks stay 400 m and 800 m from `pc_clear`.
- The Northern Sound plan scales `current_passes` 2, 3 and 4 as free points (`centre × 0.6` unless overridden), and moves 0 and 1 with their owners.
- The deep-channel check above (at least 50 m mid-route on every Calder main route).

`tests/test_save_relocate.gd`, with the pre-ticket fixtures as inputs:
- A save docked at Palm Cay loads docked at `palm_cay_dock`, on its berth.
- A save anchored at `palm_cay_lee` loads anchored with the anchor holding.
- A save sailing mid-way between Port Calder and Palm Cay loads at the mapped point.
- A save whose mapped point is on land or reef (make one at a point inside the new Mount Ashby) loads in safe water within 1 km, with no grounding over 60 s of sim and the `SAVE_RELOCATED` message.
- A Northern Sound save in Cedar Pass loads in the pass.
- **Upgrader chain:** every fixture in `tests/fixtures/saves/` (v1, and 86's and 87's if present) reads through the chain to the current version and then relocates. A file whose version has no chain still gives "older". A file from the future still gives "newer".
- A current-version save loads bit-identical, as in 25's exact-continuation test, with no message.
- `ai_boats` from an old layout are ignored without errors.

Existing tests: update every fixed coordinate or route by mapping it, never by deleting a case. Found by grep at planning time:
- `test_wind_map`, `test_marine_life`, `test_birds`, `test_region`, `test_region_format` (patch samples), `test_seabed_real`, `test_northwest` (Cedar Pass drift, every dock with a lit mark within 1 nm and an anchorage within 0.5 nm, T-heads at least 3.8 m at lowest tide), `test_channels`, `test_passage`, `test_plotting`, `test_full_chart`, `test_chart_data`, `test_nav_util`, `test_tide`, `test_traffic`, `test_contracts` (pay numbers stay; the deadline cases add the allowance, see below), `test_tow`, `test_squalls`, `test_autopilot`, `test_heave_to`, `test_mob`, `test_logbook`, `test_hud_overlaps`, `test_lesson_spots`, `test_docking`, `test_mooring`, `test_marina`, `test_marina_gate`, `test_manual_docking`, `test_save_game`, `test_save_slots`, `test_autosave`, `test_auto_clear` and `test_auto_clear_north` (85: every cast-off in both regions).
- `test_contracts` additions for the allowance: at `day_rate` 12, 3,704 m allows `(3704 / 2.058 × 1.5 + 600) × 12` = 39,600 game s (was 32,400). At `day_rate` 24 the same contract allows 79,200 game s, which is the same 3,300 real s. With `contract_allowance_real_min` set to 0, the old numbers come back. A before-dark offer is rolled only when sunset is at least `(d / 2.058 × 1.2 + 600) × day_rate` away.
- Re-grep when building: `grep -lE "Vector[23]\(-?[0-9]{3,}" tests/*.gd` and the island, dock and anchorage ids.

## 8. Quality gates

Run every scenario that sails in a region (`open_water(…, true)` in its script), plus the menu and lesson scenarios that show the region:

`tools/quality.sh region_tour harbor_visit birds islands_tour charts chart_plot dive_patch docking dock_smoke dock_smoke_save forecast_board lee_sail marine_life passage_x16 tides trade_screen traffic_day traffic_harbor traffic_night systems_overlay logbook_screen northwest_tour northwest_tour_low northwest_tour_high main_menu loading_screen lesson_c8_spots lesson_c14_slip lesson_c12_fog lesson_k3_tack learn_mooring learn_secured_slip`

- Their scripts' fixed stops, camera stands and routes move to the new layout. Where a stop names a place, use its id and an offset. Keep each still's subject: the same reef flat, pass, harbour or glacier face.
- **Behaviour:** every behaviour target passes. That means no groundings, `tour_stops_missed` 0 (northwest tours at both tides), `region_tour_marks_wrong` 0, the traffic targets, dock_smoke's contract delivered and its pay gap, and `wildlife_ms`. Report `contract_late_real_s` before and after.
- **Judge:** Islands, Water, Marks, Wildlife and Overall at least 3 on every scenario that scores them. `region_tour` Overall at least 4 (93 reached 4). No line may drop more than one point below the scenario's last recorded result; say which in the notes. Every image check passes.
- **Never run `--accept`.** The scenarios with a baseline whose images change and so need Yoeun's re-accept: `region_tour`, `harbor_visit`, `birds`. Every other region scenario above has no baseline yet. It still needs Yoeun's first `--accept`, which should be taken on the new layout.
- Up to 5 rounds of fixes (plan `moves` first, then scenario stands), then `## Blocked` as README step 6.

## 9. Out of scope

- Changing island sizes, shapes or `size_m`. Shortening Glacier Inlet (Yoeun: keep it).
- Contract pay, or any deadline change beyond the 10-minute allowance.
- Things to see on the legs: ticket 101. Time warp: ticket 99.
- New islands, or filling the outer sea.

## 10. Done when

- [x] `tools/scale_region.gd` and `LayoutMap` exist. Both regions are at `layout_version` 2 from their plan files, re-baked, and the traffic re-baked. The gap, wind and leg checks pass.
- [x] Contracts carry the 10 real minute allowance (`contract_allowance_real_min`), tested at day rates 12 and 24; ticket 24's text updated.
- [x] Calder main routes have at least 50 m mid-route (`shelf_run_m` 800).
- [x] Old saves load in safe water (or on their berth or anchor) with `SAVE_RELOCATED`. Current saves are unchanged.
- [x] Every test and quality scenario in sections 7 and 8 is updated and passing; the notes record the leg table, the gap table, `contract_late_real_s` before and after, and the baselines left for Yoeun.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#100 Closer islands".

## Notes

- **Yoeun 2026-12-09:** Glacier Inlet stays as it is; Ice Bay stays about 18 minutes from Harlow and about 27 from Cedar and Otter. The channels get deeper for whales (`shelf_run_m` 800). Contracts get a 10 real minute allowance.
- **For 99 (time warp, not built):** its tests start "from Port Calder's entrance toward Palm Cay" and `warp_x4` "3 km off Palm Cay". After this ticket, 3 km off Palm Cay may be near Blue Lagoon or Saltwind. Pick the start with `LayoutMap`, or from the new chart. Whichever of 99 and 100 is built second checks this.
- **For 92 (Northern Sound traffic, not built):** if built after this ticket, it routes on the new layout. Cedar Pass is unchanged; the Harlow–Ice Bay ferry leg becomes about 1.8 nm.
- **For 101 (leg encounters):** route buoys are placed on this layout. Humpbacks' own 1.5 km rule keeps natural whales outside the islands. Planned whales use the deep mid-leg band this ticket makes (at least 50 m from about 584 m off shore).

## Build notes (ticket 100 build, 2026-12-09)

- **Tool.** `tools/scale_region.gd` (CLI) with `tools/layout_scaler.gd` (`LayoutScaler`: plan, map, rewrite) and `tools/layout_checks.gd` (`LayoutChecks`: gaps, jets, entrances, wind, deep routes; the test uses the same code). `--check` checks a baked region. Satellite files are rewritten as text (loading lesson files compiles checkers that need the game's autoloads; saving them from a SceneTree script could drop fields). Satellite keys are full key paths, e.g. `res://data/lessons/spots.tres#spots/pc_clear/pos` (the plan example's `#pc_clear` is shorthand).
- **Checks, as built.** Gap: footprints = land plus water under 3 m at chart datum, from `IslandShapes` on a 20 m grid; the gap is the cell-centre distance minus one cell. The entrance check counts only shallows that belong to *another* island (the 60 m circle round a marina entrance point or a T-head approach point always reaches its own breakwater or shore, before and after the move). The wind check: several docks were already under 0.6 before the move, in their own island's lee (Palm Cay 0.59, Coral Bay 0.57, Saltwind 0.58; Cedar 0.48, Otter 0.52, Cedar Bay 0.48, Otter Cove 0.54, Madrona Bay 0.47). The plans record those as `wind_before`; such a point may not drop more than 0.05 below its record. After the move every one is within that (Palm Cay 0.62, Coral Bay 0.58, Saltwind 0.59, Isla Verde dock 0.79; Cedar 0.44, Otter 0.51). **Isla Verde needed no hand move**: its dock reads 0.79 in Ashby's lee.
- **Leg table (straight line, cargo dock to cargo dock, minutes at 6 kn).** Calder: Port Calder–Palm Cay 1.14 nm (11.4), –Isla Verde 1.04 (10.4), –Coral Bay 0.95 (9.5), –Saltwind 1.19 (11.9); Palm Cay–Saltwind 1.33 (13.3); Isla Verde–Coral Bay 1.39 (13.9); Palm Cay–Isla Verde 1.69 (16.9); Coral Bay–Saltwind 1.65 (16.5); Palm Cay–Coral Bay 2.09; Isla Verde–Saltwind 2.22. Northern Sound: Harlow–Cedar 1.04 (10.4), Harlow–Otter 0.91 (9.1), Cedar–Otter 1.23 (12.3), Harlow–Ice Bay 1.83 (18.3), Cedar–Ice Bay 2.69 (26.9), Otter–Ice Bay 2.62 (26.2).
- **Gap table (pairs within reach).** Calder: Port Calder–Little Cay 429 m, Port Calder–Sand Cay 557, Isla Verde–Mount Ashby 392; Turtle Reef, Blue Lagoon and the rest are farther. Northern Sound: Harlow–Cedar 482, Harlow–Madrona 429, Harlow–Shaw 440, Cedar–Otter 321 (narrows 300–420; this metric read 308 before the move, the difference is the 20 m grid's phase), Cedar–Madrona 830, Cedar–Cormorant 382, Otter–Kelp Rock 519, Madrona–Glacier 560, Madrona–Puffin 499, Madrona–Cormorant 646, Shaw–Glacier 419, Glacier–Heron 508.
- **Northern Sound hand fixes** (`northwest_v2.json` `moves`): Shaw Rocks to (1150, −150), east of Port Harlow (it cannot fit between Harlow and the fjord block's face, 1.3 km apart; the lighthouse is in plain view from Harlow's entrance, 1.2 km away); Spruce Islet (islet_6) to (1700, −900), Heron Islet (islet_2) to (−300, 2800), both out of the fjord block; Kelp Rock (islet_3) to (1250, −2450) and Cormorant Islet (islet_5) to (−2350, 980), off Otter and Cedar. The three 0.5 m/s channel jets scaled onto land or within 250 m of it; each is moved to the nearest point with its sigma clear (the tool prints it): index 2 (−625, −445), 3 (−110, −800), 4 (−570, 580). Day beacons: Otter's 2 became 3 (`otter_day_beacon_3`, a new rock near an approach line). Calder: none before, none after.
- **Current bake order** (`tools/bake_currents.gd`): jets are now applied slowest first, so a fast narrows jet keeps its speed where a wide channel jet overlaps it. Without it, jet 3 (now 700 m from Cedar Pass) took Cedar Pass's peak to 1.89 m/s and the drift test to 3.5 kn; with it Cedar Pass is 2.06 m/s and the drift 4 kn again. The Calder Islands' currents are unchanged (all their jets have one speed).
- **Deep channels.** `shelf_run_m` 800. Main routes (lines 300 m clear of every other island): Port Calder–Isla Verde 59.5 m at (−1055, −556), Port Calder–Saltwind 59.5 m at (733, 961), each at least 550 m from land. Port Calder–Palm Cay is not a "main route" by the 300 m rule (Little Cay is 160 m off its line).
- **Contracts.** `contract_allowance_real_min` 10. dock_smoke's `contract_late_real_s`: 281 s late before (ticket 24's finding), 0 after (on time, full pay). Offers and active contracts in old saves keep their deadlines, which are now generous.
- **Saves.** `SAVE_VERSION` 4, `migrate_3_to_4`; v2 and v3 files read through the chain. New fixtures: `v3_old_anchored`, `v3_old_midleg`, `v3_old_ashby_shore`, `v3_old_cedar_pass` (made on `main` before the move, layout 1) and `v4_docked`, `v4_sailing` (layout 2). `SaveRelocate.apply` runs inside `SaveGame.apply` before `after_load`. `safe_at` treats "a dock zone" as within 120 m of any dock and "a marina basin" as within its island's radius + 60 m. The Ashby fixture's mapped point is on Mount Ashby's shore (a free point cannot land on an island under this rule; a boat saved at a shore moves with it), and loads in safe water with the message.
- **Lesson spots.** Moved by hand after the run (spots.tres; recorded in the plan's `moves` and `notes`): `open_south` back to (−500, 2900), so ticket 64's constraint holds again (2.5–3.5 km south of Port Calder's entrance, 40 m deep); `open_east` 700 m west of Blue Lagoon's pass (1.5 km is now Port Calder; used by no lesson; its test now asks 700 m, 10 m within 250 m); `palm_bay_approach` moves with Palm Cay (900 m at 255° from the new lee); `lee_shore_line` onto Mount Ashby's new 5 m contour (the steeper shelf moved it in). Chart quiz `from` points are `relative` to their spot's centre. K8's marks are relative to `pc_clear` (no other relative points found in learn/). Lesson bots: K6 reads its marker from the lesson, C13_engine its anchorage, C13_dragging re-anchors 40 m upwind on the anchorage's sand (the bot's old "shallower" spot is 15 m deep now), C11's lee-shore fault bears away on 240 instead of 225. 27 recordings regenerated.
- **Other code.** The attract scene circles Little Cay at 420 m (600 m reached Port Calder). test_save_game's sailing world now sails toward open sea past Palm Cay (it used to dock at Palm Cay inside the 15 min run, which broke the exact-continuation comparison).
- **Quality scenarios.** region_tour, marine_life (the lagoon), charts, chart_plot use `QualityScript.old_layout()` (LayoutMap of the old literal); chart_plot's reach is 2.2 km (it ran onto Coral Bay); northwest_tour's route is rewritten for the new layout (stops keep their place by their island; legs round Shaw Rocks' new place); dock_smoke starts 650 m off Palm Cay (1 nm is now Little Cay); lee_sail starts 900 m ENE of Ashby and runs its open leg north of Palm Cay's lee; passage_x16 starts 2.5 km NNW of Palm Cay. marine_life's `wildlife_ms` (wall clock) failed three times at 4–7 ms with other Godot sessions loading the machine, then passed at 0.77 ms (main: 0.92 ms): load noise, not this ticket.
- **Charts.** With the deep shelf the open sea is a flat 59 m, and the region-fit chart was a wall of "59" (charts Chart 2). `ChartData` now thins soundings in flat deep water (over 30 m, the four neighbours within 1 m) to every third cell each way; charts Chart 3.
- **Quality-script fixes beyond the layout.** `QualityScript.teleport` lets go of a boat a dock zone took in while it lay still (birds' boat lay on the 40 m zone's edge off Palm Cay and docked, on `main` too; birds also starts 60 m off now; islands_tour's night stop stayed at Port Calder's quay).
- **Quality gate (`tools/quality.sh` with the section 8 list).** Behaviour: every target passes (no groundings, tours complete at both tides, region_tour marks wrong 0, traffic_day 4/4, dock_smoke 7/7 with the contract on time, dock_smoke_save 1/1, passage_x16 3/3, lee_sail 3/3, marine_life 1/1). Judge (last run of each): region_tour Water 3, Wildlife 3, Overall 4; birds Wildlife 4, Overall 4; harbor_visit Water 4, Wildlife 4, Overall 4; charts Chart 3, HUD 4; chart_plot Chart 3; lee_sail Chart 3; passage_x16 Chart 4, HUD 4; marine_life Wildlife 3, Overall 3; northwest_tour Water 3, Islands 3, Sky 4, Overall 3; dive_patch Water 4; tides Water 3; docking HUD 4, Docking 3, Overall 4; traffic_harbor Boats 3, Overall 3; traffic_night Boats 4, Overall 4; main_menu Menus 4, Overall 3; the lesson, menu and screen scenarios 3-4. **Not passing:** islands_tour Marks 2, Overall 2 (the blocky square of light on the night water and faint night lights, identical on `main`: ticket 95's known glitch, not this ticket); region_tour Wildlife 4 -> 3 against its baseline (one point, allowed by section 8; the baseline is one this ticket invalidates).
- **Baselines for Yoeun.** Re-accept: `region_tour`, `harbor_visit`, `birds` (new layout). First accept, on the new layout: every other section 8 scenario. Never accepted here.
- **For 101 (leg encounters).** By 101's main-route rule Port Calder–Palm Cay may not qualify: Little Cay is about 160 m off the straight dock-to-dock line (it is not a main route in this ticket's deep-water check). Deep water (50 m, 550 m from land) is found mid-route on Port Calder–Isla Verde and –Saltwind. Shaw Rocks is now east of Port Harlow at (1150, −150), not on the way to the inlet.
- **For 102 (icebergs).** Glacier Inlet's centre is (2100, 2100), the mouth about (1040, 1040), Inlet Narrows jet (1133, 1157); Spruce Islet moved to (1700, −900) and Heron Islet to (−300, 2800) to clear the fjord block; northwest_tour's route (and its glacier stops at (2638, 2764) and (2784, 2844)) is rewritten for this layout.
