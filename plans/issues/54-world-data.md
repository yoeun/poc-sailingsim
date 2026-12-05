# 54 World data: region file, depth and bottom maps, real Seabed

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

The v1 tropical sailing area exists as data: an 8 × 8 km region with a marina town, four harbour islands, two atolls, three cays, a high island, six anchorages and two reef passes. A bake tool turns the island list into a depth image and a bottom-type image, which become the one source of truth for grounding, anchoring, wave damping, water colour, the depth sounder, auto-sail's avoidance and the charts. Region data stays out of code so later regions (and v2 real-world areas) are new data, not new code.

## 2. Depends on

- 18: `IslandData`, `DockData`, `Island.height_at()` for HARBOR, CAY and HIGH.
- 01: `Seabed` stub API (this ticket replaces its bodies; the API and the test overrides stay), `GeoUtil`.
- 02: `Waves.shelter_fn`, ocean shader `depth_tex` / `depth_rect` uniforms.
- 13: `WeatherConfig` (moves into the region file).
- Reads `poc/scripts/island/atoll.gd` and `marina.gd` for the atoll and marina shapes.

## 3. Files

- `world/region/region_data.gd` (class `RegionData`), `world/region/anchorage_data.gd` (class `AnchorageData`), `world/region/mark_data.gd` (class `MarkData`)
- `world/island/shapes.gd` (class `IslandShapes`: pure height functions for every island type, ported; `Island.height_at` and ticket 66's builders call these)
- `tools/bake_region.gd` (headless script: `godot --headless -s tools/bake_region.gd -- --region=tropical`)
- `data/regions/tropical.tres`, `data/regions/tropical/depth.png` (16-bit), `bottom.png` (8-bit), `shelter.png` (8-bit)
- `sim/seabed.gd` (real implementation)
- `world/region/region_loader.gd` (World loads a region: islands, shader uniforms, Seabed, Waves shelter)
- `world/region/seabed_mesh.gd` (class `SeabedMesh`, Node3D): visible low-poly sea floor built from the depth and bottom images
- `world/world.gd`
- `tests/test_seabed_real.gd`, `tests/test_region.gd`

## 4. Interfaces

```gdscript
class_name RegionData extends Resource
@export var id: StringName
@export var display_name: String
@export var generator_version: int = 1          # island generator version; a mismatch warns in the editor
@export var origin_lat_deg: float = 15.0
@export var origin_lon_deg: float = -61.0
@export var size_m: Vector2 = Vector2(8000, 8000)   # centred on the origin
@export var magnetic_variation_deg: float = -12.0   # 12° W
@export var prevailing_from_deg: float = 75.0
@export var weather_mix: Dictionary = {}
@export var tide_harmonics: Array[Dictionary] = []  # [{ "name": "M2", "period_h": 12.42, "amp_m": 0.35, "phase_deg": 0 }] (ticket 39 uses them)
@export var islands: Array[IslandData] = []
@export var docks: Array[DockData] = []
@export var anchorages: Array[AnchorageData] = []
@export var marks: Array[MarkData] = []
@export var depth_path: String
@export var bottom_path: String
@export var shelter_path: String
@export var wind_map_path: String = ""            # ticket 22
@export var current_map_path: String = ""         # ticket 39
@export var px_m: float = 5.0
@export var start_position: Vector2 = Vector2.ZERO  # where a new game puts the boat (added in 54)
@export var start_heading_deg: float = 0.0
```

```gdscript
class_name AnchorageData extends Resource
@export var id: StringName
@export var display_name: String
@export var position: Vector2
@export var radius_m: float = 150.0
```

```gdscript
class_name MarkData extends Resource
enum Kind { RED_NUN, GREEN_CAN, SAFE_WATER, ISOLATED_DANGER, DAY_BEACON, LIGHTHOUSE, MOORING, ANCHORAGE, PRACTICE, BREAKWATER_LIGHT }
@export var kind: Kind
@export var position: Vector2
@export var label: String = ""                    # number or name
@export var light: String = ""                    # characteristic, e.g. "Fl R 4s", "Fl(2) W 5s", "Mo(A) W", "Fl W 10s"
```

```gdscript
# sim/seabed.gd (same API as ticket 01, now real)
static func load_region(r: RegionData) -> void
static func depth(p: Vector2) -> float     # metres of water under the current still-water surface; negative on land
static func depth_below_lat(p: Vector2) -> float
static func bottom(p: Vector2) -> Bottom
static func is_land(p: Vector2) -> bool
static func shelter(p: Vector2) -> float   # 0..1
static var tide_fn: Callable = Callable()  # ticket 39: func(game_time) -> float (metres above MSL); empty = 0
```

## 5. Behaviour

**Datum.** World y = 0 is mean sea level (MSL). Chart datum is lowest astronomical tide: `LAT = MSL − Σ(tide amplitudes)` (tropical 0.35 + 0.12 = 0.47 m below MSL). The depth image stores `(depth below LAT + 10 m)` in centimetres, so land up to 10 m above LAT fits (16-bit, 0–65,535 cm: −10 m to 645 m). `depth(p) = depth_below_lat(p) + Σamps + tide(t)` (corrected in 54: LAT lies Σamps below MSL, so water below MSL is deeper than the charted depth; the bake and the seabed mesh formulas below already used + Σamps) where `tide(t)` = `tide_fn.call(Clock.game_time)` or 0. Fixed docks stay 1.3 m above MSL; marina pontoons float (ticket 66).

**Images** (5 m per pixel, 1,600 × 1,600 for 8 km; pixel (0, 0) is the north-west corner, x east, row south): depth as 16-bit greyscale PNG; bottom as 8-bit PNG with codes 0 land, 1 sand, 2 mud, 3 coral, 4 rock, 5 weed; shelter as 8-bit PNG at 64 m per cell (125 × 125), 0–255 → 0..1.

**Seabed queries:** `depth` bilinear on the depth image (pixel centres), `bottom` nearest pixel, `is_land` = bottom code 0. Outside the region: 60 m sand. Test overrides from ticket 01 still win when set.

**Bake tool** (`tools/bake_region.gd`): for each pixel, height = max over islands of `IslandShapes.height(type, data, p)` blended with the regional shelf: `shelf(p) = −(4 + 56 × smoothstep(0, 1500, d))` where d is the distance to the nearest island shore (so the bottom falls to about 60 m at 1.5 km off). `height` is metres above MSL (negative under water). Depth below LAT: `depth_lat = max(−height − Σamps, −10)` (tropical: `−height − 0.47`), stored as `round((depth_lat + 10) × 100)` cm. Bottom type: land where height > 0; coral on reef rings and patch reefs (from the shape functions' reef flags); rock on cliffs and within 20 m of rocky shores; sand in lagoons, anchorages, beaches and the shelf down to 25 m; mud in the marina basin; weed in 25–40 m patches (seeded noise, 15% of that band). Shelter: for each 64 m cell, look 2 km upwind (prevailing direction ±30°, 7 rays every 100 m): shelter = 1 − 0.9 × (fraction of rays that cross reef or land within 2 km, weighted 1 up to 500 m, falling to 0.3 at 2 km); clamp 0.1–1. (Corrected in 54: with 0.85 and the weight falling from 0 m, a lagoon whose reef is 400 m upwind could not get below 0.28, and no cell could get below 0.15, so the lagoon tests below could not pass. Reef = coral shallower than 2.5 m.) Print bake time; write the three PNGs; never run at game start (the game only reads the baked images). The `generator_version` is written into the region file; a mismatch with `IslandShapes.VERSION` prints an editor warning.

**v1 tropical layout** (`data/regions/tropical.tres`; region centred on the origin, x east, z south, metres; prevailing wind from 075°, so lees are to the west-south-west):

| Id | Name | Type | Position (x, z) | Radius | Notes |
| --- | --- | --- | --- | --- | --- |
| port_calder | Port Calder | MARINA | (0, 0) | 350 | main town, marina entrance facing 250° |
| palm_cay | Palm Cay | HARBOR | (2600, −1800) | 120 | dock toward the marina |
| isla_verde | Isla Verde | HARBOR | (−2700, −2200) | 150 | dock facing 200° |
| coral_bay | Coral Bay | HARBOR | (−2400, 2300) | 110 | dock facing 250° |
| saltwind | Saltwind | HARBOR | (2700, 2400) | 100 | `village = false` |
| mount_ashby | Mount Ashby | HIGH | (−600, −3100) | 600 | peak 110 m, no dock |
| blue_lagoon | Blue Lagoon | ATOLL | (3300, 200) | 450 | pass facing 260°, lighthouse on its northern motu |
| turtle_reef | Turtle Reef | ATOLL | (−3300, 300) | 380 | pass facing 80° |
| cay_a | Little Cay | CAY | (1200, −1000) | 40 | |
| cay_b | Sand Cay | CAY | (−1100, 1300) | 35 | |
| cay_c | Gull Cay | CAY | (900, 2900) | 45 | |

Anchorages (150 m radius each): `palm_cay_lee` 350 m at 255° from Palm Cay's centre plus its radius; `isla_verde_lee`, `coral_bay_lee`, `saltwind_lee` likewise; `blue_lagoon_inside` at the lagoon centre offset 120 m toward the pass; `ashby_bay` 350 m off Mount Ashby's west shore. The bake forces sand at 4–8 m in each anchorage's inner 60 m.

Docks: one per HARBOR island from the island builder (ids `<island>_dock`, services cargo + market; Port Calder's are set by ticket 66: cargo quay, fuel dock, visitor slips). Marks are generated by ticket 66 and written into this file by the bake tool (the bake tool calls each island's `marks()` if it exists).

Every harbour approach must have a sandy anchorage within 0.5 nm (the table satisfies it; a test checks).

**Loading** (`region_loader.gd`): `World` loads `data/regions/tropical.tres`: `Seabed.load_region`, sets `GeoUtil` origin, `Weather` config from the region, `Waves.shelter_fn = Seabed.shelter`, the ocean shader's `depth_tex` (the depth PNG as an R16 texture), `depth_rect` and `depth_tex_enabled = true` (shader converts to depth with the same datum formula, tide uniform 0 until 39), and instances an `Island` per `IslandData`. The loading screen (53) shows progress; here just print the time.

**Seabed mesh** (Yoeun, 2026-12-05: the world must support above- and below-water activities later, such as fishing and diving; the sea floor exists in 3D from v1). `SeabedMesh` builds the visible sea floor from the depth image at load: chunks of 500 × 500 m, each a grid at 10 m spacing (51 × 51 vertices, 5,000 triangles) with LOD versions at 20 m and 40 m spacing switched at 400 m and 1,200 m from the camera; chunks deeper than 30 m everywhere are skipped (never seen through the water). Vertex y = −(depth below MSL at tide 0), i.e. `−(depth_below_lat + Σamps)`, so it matches `Seabed` exactly; land pixels are clamped to y = 0.2 below the island mesh (the island terrain covers them). Flat shaded, vertex colours by bottom type: sand #e3d3a0, mud #8a7a5a, coral #c98a7a with ±10% seeded brightness noise per triangle, rock #6f6a64, weed #5e7d4a. Built on a worker thread in under 2 s for the 8 km region; the loading screen waits for it. The ocean shader becomes see-through in shallow water so the floor shows: `ALPHA = clamp(1 − exp(−depth / visibility_m), 0.35, 1.0)` with `visibility_m` a WaterConfig knob (tropical 12 m), and the depth colours from ticket 02 tint the floor; deep water stays opaque. The mesh casts no shadows. Later diving and fishing build on this mesh and on `Seabed`; nothing else of theirs is in scope.

## 6. Steps

1. `RegionData`, `AnchorageData`, `MarkData`; `IslandShapes` with HARBOR/CAY/HIGH from 18, ATOLL and MARINA shape functions ported from the PoC (reef ring with a pass, lagoon at 6–9 m, motus; breakwater, basin dredged to 4 m).
2. Bake tool; bake the tropical region; commit the PNGs.
3. Real `Seabed`; loader; ocean shader depth colours and lagoon shelter.
4. `SeabedMesh` and shallow-water transparency; a test that vertex heights equal `−(Seabed.depth at tide 0)` within 1 cm at grid points.
5. Tests; quality scenario.

## 7. Tests

`tests/test_seabed_real.gd`: `depth()` equals the image value at pixel centres within 1 cm; bilinear midpoints; changing a pixel in a copy of the image changes `depth()` and `bottom()` there (spec: a changed pixel shows in the chart, the shallow colour and grounding); datum: a pixel storing 953 cm (0.47 m above LAT, i.e. at MSL) has `depth()` 0.0 at tide 0, and one storing 1,047 cm (0.47 m below LAT) has 0.94 m (corrected in 54, see Datum).

`tests/test_region.gd`: the tropical region loads; all 11 islands, ≥ 4 docks, 6 anchorages; each anchorage centre is sand 4–8 m; every dock's T-head has ≥ 3.8 m; every dock has an anchorage within 926 m (0.5 nm); harbour docks are 1–3 nm apart pairwise from at least one other dock; lagoon shelter at Blue Lagoon's centre ≤ 0.2 and open sea 1.0; the spec acceptance "lagoon behind a reef shows < 0.15 m waves when open sea shows 1 m": with sea_scale giving 1 m at an open point, wave amplitude sum in the lagoon < 0.15 m.

## 8. Quality gates

Run `tools/quality.sh` with a new scenario `region_tour` (requires 54): auto-sail route Port Calder → Palm Cay → Blue Lagoon pass → Saltwind, stills at each, top_down over the atoll: rubric "Water" (shallow colours read as sand and reef, the sea floor visible through shallow water and matching the chart, lagoon calm) and "Overall".

## 9. Out of scope

- Atoll, marina and mark meshes: 66. Wind map: 22. Tides and current map: 39. Chart rendering: 20/21. Grounding: 19. Second region: 44.

## 10. Done when

- [x] Tests pass (the quality gate is deferred to ticket 68: scenario `region_tour` added to its table); the game starts in the tropical region with islands placed from data, shallow-water colours from the depth image, and the sand and reefs visible through clear shallow water.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#54 World data: region file, depth and bottom maps, real Seabed".

## Build notes (54)

- Island shapes are region data: `IslandShapes` seeds them with a fixed `BASE_SEED + IslandData.seed` (never the game seed), so the bake, the editor and every game see the same islands. Island vegetation uses the same fixed seed.
- Blend: `max(island, shelf)`, except where a shape carves its own depth (atoll lagoon and reef inside the ring, marina basin, the water around a T-head); island shapes have no say past 1.8 × their shore radius (HARBOR/CAY/HIGH). "Shore" for the shelf distance = height > −1.5 m (land and reef flats). The shelf deepens to 60 m over the last 600 m before the region edge (no step at the border).
- Radius clamps: HIGH up to 600 m and MARINA up to 400 m (the table needs Mount Ashby at 600 and Port Calder at 350). ATOLL: `dock_angle_deg` is the pass bearing; the lighthouse motu is always on the north side. Until 66 the Island node draws atolls and the town as terrain only (no vegetation or buildings).
- Godot's PNG loader drops 16-bit samples to 8 bits, so `Png16` (world/region/png16.gd) reads and writes the depth image; the region PNGs are imported as "keep" (exported as is, read as bytes).
- Island terrain below −0.1 m is trimmed in a region (`Island.trim_below_m`); the SeabedMesh draws the bottom (indexed grid + skirts, flat shaded in `shaders/seabed.gdshader`, tinted by water absorption with depth). Ocean materials use `render_priority = −1` (drawn before wake and spray now that they are transparent) and blend to opaque between 20 and 30 m.
- `World.region_path` (default the tropical region; `""` = open water, used by the triangle course test). World clears Seabed and the shelter mask when it leaves the tree.
