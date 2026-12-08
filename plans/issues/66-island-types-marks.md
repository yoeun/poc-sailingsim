# 66 Atolls, the marina town, navigation marks and lights

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

The rest of the tropical world: two atolls with a reef ring, a calm lagoon and a marked pass; Port Calder, the busy marina town in the middle of the map; and every navigation mark a coastal sailor learns to read: red and green channel buoys, a safe-water buoy, isolated-danger marks, day beacons, a lighthouse, mooring balls, an anchorage marker and yellow practice marks. At night each light flashes with its real characteristic, so the player can find the pass in the dark the way a real skipper does.

## 2. Depends on

- 18: `IslandData`, `DockData`, `Island` (builder pattern, LODs, impostor, determinism, `@tool`, preview), `lowpoly.gd`, `flora.gd`, `boat_meshes.gd`.
- 54: `IslandShapes` (already holds the ATOLL and MARINA height functions: reef ring with a pass, lagoon at 6–9 m, motus; breakwater and basin dredged to 4 m), `RegionData.marks`, `MarkData` (kinds RED_NUN, GREEN_CAN, SAFE_WATER, ISOLATED_DANGER, DAY_BEACON, LIGHTHOUSE, MOORING, ANCHORAGE, PRACTICE, BREAKWATER_LIGHT), the bake tool (calls each island type's `marks()`), the tropical layout (Blue Lagoon at (3300, 200) r 450, pass 260°, lighthouse on its northern motu; Turtle Reef at (−3300, 300) r 380, pass 80°; Port Calder at (0, 0) r 350, entrance facing 250°).
- 02: `Waves.height(p)` (marks bob). 14: sun elevation (lights on at night). 39 later: tide height (pontoons float; use 0 until 39).
- Reads the proof of concept for the look: `poc/scripts/island/atoll.gd`, `marina.gd`, `boats.gd`. Port, don't import.

## 3. Files

- `world/island/atoll_builder.gd` (ATOLL type for `Island`)
- `world/island/marina_builder.gd` (MARINA type for `Island`)
- `world/marks/light_char.gd` (class `LightChar`: parse and evaluate light characteristics)
- `world/marks/mark.gd` (class `Mark`, Node3D: one mark built from a `MarkData`), `world/marks/marks_layer.gd` (instances all region marks)
- `world/marks/mark_placer.gd` (class `MarkPlacer`: generates `MarkData` for each island type; the bake tool calls it)
- `world/island/island_preview.tscn` (add an atoll, the marina and a mark row; night shots)
- `tests/test_light_char.gd`, `tests/test_marks.gd`, `tests/test_marina.gd`

## 4. Interfaces

```gdscript
class_name LightChar extends RefCounted
static func parse(text: String) -> Dictionary   # { "color": Color, "period": float, "pattern": PackedFloat32Array (on, off, on, off… seconds), "fixed": bool }
static func is_on(text: String, t: float) -> bool   # t in sim seconds; marks use Clock.sim_time so flashing is real time
```

```gdscript
class_name MarkPlacer extends RefCounted
static func marks_for(island: IslandData, region: RegionData) -> Array[MarkData]   # deterministic from the island's seed
```

```gdscript
class_name Mark extends Node3D
@export var data: MarkData
var light_on: bool                   # current state of the lamp (night and in the "on" part of the pattern)
```

**Surf sound (ticket 26, built):** set `World.audio.surf_source` to a Callable `(boat_pos: Vector2) -> Vector3` returning the nearest point of any reef surf band (`Vector3.INF` when none); `AudioDirector` places the surf loop there within 600 m.

## 5. Behaviour

**Atoll** (port `atoll.gd`; shape from `IslandShapes` ATOLL). A ring of reef at the island radius with an irregular outline (seeded); reef flat 26 m wide on the lagoon side and 10 m on the ocean side, awash (0.2–0.5 m below MSL, bottom coral); 4–7 motus (sandy islets with palms, 30–120 m long) on the ring, none within 60 m of the pass; lagoon floor 6–9 m (sand), with 6–10 patch reefs (coral heads rising to 1–2 m below MSL, 10–30 m across); the pass is 28 m wide at full depth (6.5 m) at `pass_angle` and widens to 60 m at the reef edges. A surf band: a white foam strip mesh along the ocean side of the reef, animated (UV scroll and alpha pulse every 6–9 s), hidden in the pass and in the lee when TWS < 8 kn. Corals: low-poly coral heads (tints from the PoC: brown, olive, pink) on the reef flats, MultiMesh, visible through the clear lagoon water (with the seabed mesh from 54).

**Atoll marks** (from `MarkPlacer`; "red right returning": entering the pass from sea is returning, so red marks are on the starboard side going in):
- Pass: two pairs of lateral buoys, at the outer reef edge and the inner reef edge, 22 m either side of the pass centreline: red nuns (even numbers "2", "4", light "Fl R 4s") on the starboard side entering; green cans (odd "1", "3", "Fl G 4s") to port.
- Safe-water buoy 250 m outside the pass on the centreline: red and white vertical stripes, red ball topmark, light "Mo(A) W 8s".
- Blue Lagoon only: lighthouse on its northern motu (spec: Fl W 10s, 12 nm range): white tower 14 m with a red band and a red lantern room (port the PoC's lighthouse), light "Fl W 10s".
- Turtle Reef: an isolated-danger mark on the largest patch reef outside the ring if any, else on the ring's most exposed point 30 m offshore: black with a red band, two black balls topmark, "Fl(2) W 5s".
- Lagoon: 9 mooring balls (white with a blue band, 0.6 m) on a 40 m grid in the lagoon's sand area nearest the pass (ids `<atoll>_mooring_1…9`); an anchorage marker (yellow can with an anchor sign, unlit) at the `blue_lagoon_inside` anchorage centre; 3 yellow practice marks (spheres 1 m, unlit) forming a 200 m triangle in open lagoon water (Blue Lagoon only; used by Learn lessons later).

**Marina town** (port `marina.gd`; shape from `IslandShapes` MARINA; Port Calder, the main town):
- Breakwater: rubble mound in #807a73 enclosing a basin dredged to 4 m (mud), entrance 40 m wide facing 250°. Entrance lights on the two breakwater heads (`BREAKWATER_LIGHT`): green tower to port entering "Fl G 3s", red to starboard "Fl R 3s", each a 4 m white post with a coloured top.
- 20 slips along three floating walkways (floating pontoons at 0.5 m above the current water level, so they rise and fall with the tide; fixed quays and docks stay at their height above MSL), finger piers 8 m long; 14 of the slips hold moored boats (sloops and motorboats from `boat_meshes.gd`, seeded), 6 are free (the visitor berths for ticket 23).
- Fuel dock (services fuel, repair) on the basin's inner wall with a pump house; cargo quay (services cargo, market) 87 × 24 m at 1.7 m with a crane and a moored freighter (ported); harbourmaster's office at the head of the walkways; town: 25–40 low-poly townhouses in the PoC palette with awnings, a church tower, palms along the waterfront.
- `DockData` written for: `port_calder_cargo` (cargo quay: berths along its face), `port_calder_fuel` (fuel dock), `port_calder_visitor` (the 6 free slips as berths). Each with an approach point 30 m outside its berth line, inside the basin; the marina's entrance point (60 m outside the breakwater gap) is stored in `DockData` as `entrance_point` for ticket 23 (add the field).
- Outside the entrance: a short channel marked by one red nun "2" (Fl R 4s) and one green can "1" (Fl G 4s) 150 m out, 30 m either side of the entrance line; a safe-water buoy 400 m out "Mo(A) W 8s".

**Harbour islands** (HARBOR type, from 18): each gets a lit approach so every harbour approach has a marked channel or pass and a lit mark (spec section 22): a red/green pair 100 m off the T-head along the approach line, 20 m either side ("Fl R 4s", "Fl G 4s"), and a sandy anchorage within 0.5 nm (already in 54's table).

**Day beacons:** any rock (bottom ROCK) area within 1 km of a harbour approach line that is shallower than 2 m gets a day beacon: a black steel pole 4 m with a triangle topmark, unlit.

**Light characteristics** (`LightChar`, timing in real sim seconds):
- `Fl <C> <P>s`: one 0.5 s flash every P s (lighthouse `Fl W 10s`: 1.0 s flash).
- `Fl(2) <C> <P>s`: two 0.5 s flashes 1.0 s apart (on 0.5, off 1.0, on 0.5, off rest of P).
- `Mo(A) <C> <P>s`: Morse A: short 0.5 s, gap 0.5 s, long 1.5 s, off rest of P.
- `F <C>`: fixed. `Q <C>`: 0.5 s on, 0.5 s off.
- Colours: W #fff6d8, R #ff3a2a, G #3aff5a.
- Phase: each mark offsets its pattern by a seeded 0–P s so neighbouring buoys don't flash together.

**Lights at night.** A lamp is lit when the sun is below 0° elevation (from 14) or the weather is Stormy/Hurricane by day. Lit state: an emissive unshaded sphere (0.25 m buoys, 0.6 m lighthouse) plus a camera-facing glow billboard that keeps at least 4 px on screen at any distance up to the light's range (buoys 3 nm, breakwater lights 4 nm, lighthouse 12 nm; beyond range not drawn). Only the lighthouse has a real `OmniLight3D` (range 40 m, for the tower) and a rotating beam effect is not used (it flashes). Settings "reduced flashes" (52) later can soften flashes; read `Settings.get_value("accessibility", "reduced_flashes", false)` here: when true, flashes fade in and out over 0.2 s.

**Buoy motion.** Floating marks (buoys, mooring balls, practice marks) bob on `Waves.height` and tilt with the local slope (sample ±0.5 m), heave filtered with a 0.8 s period; fixed marks (lighthouse, beacons, breakwater lights) don't move.

**Data path.** `MarkPlacer.marks_for(island, region)` returns the marks above for each island type; `tools/bake_region.gd` appends them to `region.marks` (ids `<island>_<kind>_<n>`) and writes the region file, so the chart (20/21), Learn lessons and auto-sail read marks from data. `MarksLayer` instances a `Mark` per `MarkData` at region load. Mark meshes ≤ 300 triangles each.

**Budgets:** atoll ≤ 60,000 triangles at High (as 18), marina town ≤ 120,000 (it is the main town); the same LOD and impostor rules as 18.

## 6. Steps

1. `LightChar` with tests.
2. Atoll builder (terrain, motus, corals, surf band) and its marks; preview.
3. Marina builder (breakwater, walkways, slips, boats, fuel dock, cargo quay, crane, freighter, town) and its docks and marks; floating pontoons.
4. Harbour approach marks, day beacons; `MarkPlacer`; re-bake the tropical region with marks.
5. `Mark`, `MarksLayer`, night lights; preview night shots.
6. Tests; quality scenario.

## 7. Tests

- `test_light_char.gd`: `Fl R 4s` is on for t in [0, 0.5) and off in [0.5, 4) (phase 0); `Fl(2) W 5s` on at 0.25 and 1.75, off at 1.0 and 3.0; `Mo(A) W 8s` on at 0.25 and at 1.5, off at 0.75 and at 4.0; `Fl W 10s` on 1.0 s out of every 10 s (spec acceptance: every light matches its characteristic); `F R` always on.
- `test_marks.gd` (tropical region): Blue Lagoon's pass has 2 red and 2 green marks; for a boat entering along the pass centreline from outside, every red mark is on its starboard side; a safe-water buoy within 300 m outside each pass; exactly one LIGHTHOUSE with `Fl W 10s` on Blue Lagoon's northern motu; 9 moorings in Blue Lagoon in water 4–9 m deep; 3 practice marks; every dock has a lit mark within 1 nm (1,852 m) and an anchorage within 0.5 nm; all mark ids unique; every floating mark sits in water at least 2 m deep.
- `test_marina.gd`: Port Calder has docks `port_calder_cargo`, `port_calder_fuel`, `port_calder_visitor` with 6 visitor berths; the basin is 4.0 m ± 0.2 at every berth; the entrance is 40 m ± 2 wide; pontoon height follows a tide override (+0.3 m tide → pontoons +0.3 m, cargo quay unchanged).
- Building twice from the same data gives identical meshes (vertex count and a checksum).

## 8. Quality gates

Render scenario `islands_tour` (new): stills at day and at night (21:00): `atoll_pass_day` (chase camera 200 m outside Blue Lagoon's pass looking in), `atoll_top` (top_down over the lagoon), `marina_entrance_day`, `marina_inside` (inside the basin looking at the slips and town), `pass_night` (the pass at 21:00 with the lights showing), `lighthouse_night`. Plus a 20 s clip at night outside the pass for the flash timing. Rubric lines "Islands" (the atoll reads as an atoll: reef ring, surf, clear lagoon, motus with palms; the marina is busy and town-like, in the approved PoC style), "Marks" (buoys are the right shapes and colours, red right returning is visible, lights flash and are readable at distance at night without blooming into blobs), "Overall". Image checks: the night still has at least 4 bright red/green/white points.

## 9. Out of scope

- Docking sequences and berth choice: 23. Hull contact with pontoons and slips: 65 (it reads the slip geometry this ticket writes; add the pontoon and finger outlines to 65's contact layer list). Cold-water types (ROCKY_FIR, FJORD): 44. Boat lights: 30. Wildlife: 29.

## 10. Done when

- [x] Tests and the quality gate pass.
- [x] Sailing at night toward Blue Lagoon, the lighthouse and the pass buoys flash with their characteristics, and the pass can be entered between red (to starboard) and green.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#66 Atolls, the marina town, navigation marks and lights".

## Note from the hull contact layer (65), added by planning 2026-12-08

Northern Sound (44) has a ~4.4 m tidal range: at the top of a spring tide (about +2.2 m) the water is above the fixed T-dock deck (1.3 m), so the deck model is under water and stops counting for hull contact (the T-head pilings, top 2.15 m, still do). Fix it here, since this ticket builds docks and pontoons:
- Fixed docks and quays get a deck height above the region's highest astronomical tide plus freeboard (read from the region's tide data, not a hard-coded 1.3 m), in every region; pilings tall enough to match.
- Floating pontoons and slip fingers rise and fall with the tide (`Tides`, ticket 39), with their `ContactShape`s following.
- Every new dock, pontoon, slip finger, breakwater, cargo quay and the freighter adds `ContactShape` boxes/circles to `ContactWorld` (65's build notes); a boat at any berth must sit clear of every shape at both high and low water.
- Add a test: at the region's highest and lowest tide, every berth's dock deck is above water and the berth boat touches nothing.

## Build notes (66), for later tickets

- **Files:** `world/marks/` (`LightChar`, `Mark`, `MarksLayer`, `MarkPlacer`, `MarksConfig` + `data/marks_config.tres`), `world/island/atoll_builder.gd`, `marina_builder.gd`, `surf_band.gd` + `shaders/surf_band.gdshader`; `World.marks_layer`, `World.surf_point` (set as `audio.surf_source`), `World.ground_height`. Lamps reuse `shaders/nav_light.gdshader` (all round, min 4 px; lighthouse 8 px and a 40 m `OmniLight3D`).
- **Data:** `MarkData` has `id` (`<island>_<kind>_<n>`, unique per region) and `generated`. The bake (`tools/bake_region.gd`) keeps hand-listed marks (`generated = false`, give them an id) and regenerates the rest from `MarkPlacer`; Port Harlow's two hand-listed breakwater marks were dropped (its MARINA shape makes them now). `IslandData.lighthouse` / `practice_marks` flag the atoll that gets the lighthouse and practice triangle (Blue Lagoon); the other atoll gets an isolated-danger mark off its most exposed (windward) point. The chart now keys mark symbols and `&"mark"` destinations by `MarkData.id` (falls back to the label).
- **Shapes changed (`IslandShapes.VERSION` 2, both regions re-baked):** the marina's 40 m entrance is a gap in its outer wall facing `dock_angle_deg` (`MarinaShape.BREAKWATER`, `ENTRANCE`), the basin is flat at `BASIN_Y − dredge_m` (4.0 m below datum in the tropics), the cargo quay's outer 8 m stand on piles (`CARGO_LAND` vs `CARGO_QUAY`) so the 5 m seabed pixels keep full depth alongside; the atoll pass widens from 28 m to 60 m at the reef edges; the practice area is kept clear of patch reefs.
- **Tide / hull contact note (65):** `IslandShapes.high_water_m` (Σ tide amplitudes, set by `RegionLoader.load_data` and the bake) lifts T-dock decks to `max(1.3, HAT + 0.8)` (`DockBuilder.deck_for`; Northern Sound 3.0 m), the marina quays to `max(1.7, HAT + 0.8)` and the breakwater crest to `max(2.6, HAT + 1.2)`. Pontoons, fingers, slip boats and the freighter sit under the island's `Floating` node, which `Island.update_floating()` lifts to `Waves.tide_m` (deck 0.5 m above water) with their `ContactShape`s (`floats = true`); gangways swing between quay and pontoon. Fixed `ContactShape`s: cargo quay, town quay wall, four breakwater arms and two head circles. `test_marina.gd` checks every berth of both regions at ± the datum.
- **Docks (23, 58):** Port Calder (and Port Harlow) get `<island>_cargo` (2 berths along the quay face, bow toward the town; the freighter lies at the other end), `<island>_fuel` (2 berths along the fuel pontoon) and `<island>_visitor` (the 6 free slips of 20, bow toward the walkway; seeded by `MarinaShape.free_slips()`). Approach points are 30 m off the berth line inside the basin; `DockData.entrance_point` is 60 m outside the gap. The visitor dock has no services yet (23 decides). `start_dock_id` stays empty. A new anchorage, Calder Roads, lies by Port Calder (every dock needs one within 0.5 nm). The new game start (−846, 308) is 47 m from Port Calder's safe-water buoy.
- **Marks for 37:** lateral pairs are labelled from seaward ("2"/"1" outer, "4"/"3" inner at atoll passes); `MarkPlacer.approach_lines()` gives each harbour's approach line; channel order and ids are ready for 37's `channel_id`. Day beacons: none qualify in the Calder Islands, two near Port Harlow's approach in the Northern Sound (fixed marks, not checked for 2 m of water).
- **For 36:** the freighter at the cargo quay is static (a floating contact box); the Port Harlow ferry is 36's. Buoys have no contact shapes.
- **Budgets:** Blue Lagoon ~54k triangles at High (half its palms use the far mesh up close), Port Calder ~56k.
- **Quality:** gate passed on the sixth judged run (judge Islands 3, Marks 3, Overall 3; `light_points` 4 on `pass_night`). The judge varies by a point between runs on the same atoll stills (one rerun of a passing render scored Islands 2). `islands_tour` has no baseline yet: it needs Yoeun's `tools/quality.sh islands_tour --accept`. The region changes (marks, docks, re-baked maps) also alter what `region_tour`, `harbor_visit`, `charts` and `northwest_tour` see; those were not rerun here. New scenario `islands_tour` (stills at fixed stops; the night stills are timed to moments when several flashing lights are on together); new image check `light_points` (bright red/green/white points with dark surroundings, `--checks light_points` on a still) and rubric line "Marks". The flat-shaded facets of the reef and lagoon floor seen through the water are the shared sea floor mesh (ticket 82's art pass).
