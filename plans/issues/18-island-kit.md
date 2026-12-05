# 18 Island scene kit and docks

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

Low-poly tropical islands built from a few numbers (type, seed, size, position), each looking like the proof-of-concept islands Yoeun approved: sandy shores, palms, a peak, and on harbour islands a timber T-dock with a dock house, a cargo shed, a beach bar and cottages. Each island also answers "how high is the ground here?", which ticket 54 uses to bake the depth chart, so the shore you see and the seabed you hit are the same shape. This ticket covers harbour islands, wild cays and high islands; atolls, the marina town, nav marks and the lighthouse are ticket 66.

## 2. Depends on

- 01: project, `Game.rng_seed(Game.RNG_ISLANDS)`, folders.
- Reads the proof of concept for the look: `poc/scripts/island/island.gd`, `flora.gd`, `lowpoly.gd`, `boats.gd`, `island_preview.gd`. Port the geometry code; do not import from `poc/`.

## 3. Files

- `world/island/island_data.gd` (class `IslandData`, Resource), `world/island/dock_data.gd` (class `DockData`, Resource)
- `world/island/island.gd` (class `Island`, Node3D, `@tool`): builds terrain, vegetation, buildings and the dock from an `IslandData`
- `world/island/lowpoly.gd`, `world/island/flora.gd` (ported helpers), `world/island/boat_meshes.gd` (moored sloop and motorboat meshes from `boats.gd`)
- `world/island/dock_builder.gd` (T-dock geometry, berths, approach point)
- `world/island/island_preview.tscn`, `island_preview.gd` (ported; `-- --shots=<dir>` saves 1280 × 800 shots and quits)
- `tests/test_island.gd`

## 4. Interfaces

```gdscript
class_name IslandData extends Resource
enum Type { HARBOR, CAY, HIGH, ATOLL, MARINA, ROCKY_FIR, FJORD }   # ATOLL, MARINA: ticket 66; ROCKY_FIR, FJORD: ticket 44
@export var id: StringName
@export var display_name: String
@export var type: Type = Type.HARBOR
@export var seed: int = 7
@export var position: Vector2                 # world x, z of the island centre
@export var radius_m: float = 70.0            # 15–200 (atolls up to 600)
@export var rotation_deg: float = 0.0         # turns the whole island; the dock faces rotation + dock_angle
@export var dock_angle_deg: float = 0.0
@export var peak_height_m: float = 14.0       # 0–40 (HIGH up to 120)
@export var palm_count: int = 48
@export var village: bool = true              # cottages and beach bar (HARBOR)
@export var dock_ids: Array[StringName] = []
@export var anchorage_ids: Array[StringName] = []
@export var mark_ids: Array[StringName] = []
```

```gdscript
class_name DockData extends Resource
@export var id: StringName
@export var island_id: StringName
@export var position: Vector2                 # T-head centre
@export var heading_deg: float                # direction the pier points from shore to sea
@export var services: PackedStringArray = ["cargo"]   # "cargo", "fuel", "repair", "market"
@export var market_id: StringName
# filled by the builder at load:
var berths: Array[Transform3D] = []           # one per side of the T-head; −Z = bow
var approach_point: Vector2                   # 30 m off the T-head along heading
```

```gdscript
class_name Island extends Node3D
@export var data: IslandData
func build() -> void
func height_at(p: Vector2) -> float           # terrain height above mean sea level at world (x, z); negative under water down to the island's own shelf
func shore_radius_at(theta: float) -> float
func docks() -> Array[DockData]
func get_preview_info() -> Dictionary         # berths + named views, as in the PoC
```

## 5. Behaviour

- **Look:** low poly, flat shaded, vertex colours (no textures): sand #e6d8a8, grass #7fb27a, rock #8c857a, palms (trunk #8a6a45, fronds #3f8f4a), dock timber #9b7653 with darker pilings. Port the PoC's terrain shape (`radius_at`, `_height`), palms, houses, shed, beach bar and dock code and keep its proportions.
- **Types in this ticket:** HARBOR (dock, dock house, cargo shed, beach bar, 3 cottages; `village = false` gives one dock and the dock house only), CAY (sand and palms, no dock, peak 2–4 m), HIGH (volcanic peak 60–120 m, forest of broadleaf low-poly trees on the slopes, rock cliffs on one side, optional dock).
- **Shape and seabed:** `height_at(p)` is the single source of the island's shape: above water the terrain mesh samples it; below water it continues as a shelf falling to −6 m at radius × 1.3 and −20 m at radius × 1.8 (ticket 54 adds the region shelf falling to 60 m at 1.5 km and blends islands together). The dock's water: at the T-head the depth must be at least 3.8 m: the builder lowers `height_at` within 20 m of the T-head to −4.2 m.
- **Docks:** a timber T-dock from the shore along `rotation + dock_angle`: pier 3 m wide, deck 1.3 m above mean sea level, T-head 16 m long × 4 m wide, pilings every 4 m (0.3 m square, to the seabed). One berth `Marker3D` on each side of the T-head, 2.2 m off the edge, parallel to the T-head, −Z = bow. The seaward berth is centred on the T-head; the shoreward berth is moved along the T-head so the boat (9.75 m) clears the pier by 0.5 m (the pier joins the middle of that side). The approach point is 30 m off the T-head along the pier's direction. Cleats every 4 m on the T-head. Crates and barrels on the pier.
- **Moored boats:** HARBOR islands with a village have 1–2 moored sloops or motorboats on a mooring 40–80 m off the dock (meshes from `boat_meshes.gd`, bobbing on `Waves.height`).
- **Mesh budget:** one `MeshInstance3D` for terrain (≤ 6,000 triangles), MultiMesh for palms, trees and props, ≤ 60,000 triangles per island at the High preset. LODs: at 300 m props hide and palms switch to a 40%-triangle version; at 1,000 m buildings merge into one simple mesh; beyond 3 km an impostor (a camera-facing quad with a pre-rendered image of the island, rendered once at load into a 256 px texture).
- **No Godot collision:** no `StaticBody3D`/collision shapes (the PoC's `with_collision` goes away). Land and reefs come from the seabed (ticket 54/19); docks and pilings get contact shapes in ticket 65.
- **Determinism:** the same `IslandData` builds the same island (all randomness from `RandomNumberGenerator` seeded `Game.rng_seed(Game.RNG_ISLANDS) + data.seed`).
- **@tool:** builds in the editor too, so islands can be placed and previewed.
- **Preview:** `island_preview.tscn` shows one island of each type in this ticket and saves shots with `-- --shots=<dir>` (berths and named views as in the PoC).

## 6. Steps

1. `IslandData`, `DockData`; port helpers.
2. `Island.build()` for HARBOR; `height_at`; dock builder with berths and approach point.
3. CAY and HIGH; LODs, impostor, budget checks.
4. Preview scene; tests.

## 7. Tests (`tests/test_island.gd`)

- Same data → identical mesh vertex counts and the same `height_at` at 50 sample points; a different seed differs.
- Depth at the T-head (−`height_at` at the T-head centre) ≥ 3.8 m; deck top at 1.3 m ± 0.01.
- Berth markers: 2 per T-head, parallel to it, 2.2 m off its edge, −Z along the T-head.
- `height_at` is > 0 inside the shore and < 0 outside, and the shore radius matches `shore_radius_at` within 1 m at 36 angles.
- Triangle counts: terrain ≤ 6,000, whole HARBOR island ≤ 60,000 at High.
- No `CollisionShape3D` or `PhysicsBody3D` nodes under an island.

## 8. Quality gates

`tools/quality.sh` arrives with ticket 68 (not a dependency of this ticket); until then skip workflow step 6. Ticket 68 adds the scenario and runs this gate on 18: run `tools/quality.sh` with a new scenario `harbor_visit` (add it: 12 kn, auto-sail from 600 m off toward a HARBOR island at the origin, stills from chase and bow cameras at 400 m, 150 m and at the T-head; requires ticket 18): rubric "Overall" (could pass as a screenshot from a polished low-poly game) and "Water" (shoreline meets the water cleanly). Compare against the PoC island reference images in `tests/quality/reference/Overall/`.

## 9. Out of scope

- Region layout, depth/bottom images, real `Seabed`: 54. Atoll, marina, nav marks, lighthouse: 66. Contact shapes: 65. Docking flow and dock zone ring: 23. Birds: 28.

## 10. Done when

- [x] Tests pass; preview shots look like the PoC's. (Quality gate: run by ticket 68, see section 8.)
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#18 Island scene kit and docks".
