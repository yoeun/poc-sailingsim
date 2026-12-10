# 113 Period traffic and harbours: 1950s boats on the water and a 1950s look for docks and towns

Milestone: M15 Two eras · Status: see README

## 1. Goal

In the 1950s game (110), the boats around the player and the harbours must look like 1957: wooden seiners and cannery tenders in the Northern Sound, a coastal steamer instead of a container-style freighter, island trading sloops and a varnished mahogany runabout in the Calder Islands, and harbours with timber floats, old fuel pumps, a cannery, lamp posts and period moored boats.

This is **looks only**. Routes, timetables, speeds, sizes, berths, contact shapes, lights by role and the rules of the road stay identical, so docking, traffic tests and lessons keep working. The modern game is unchanged.

## 2. Depends on

- 110 (eras, `Era.traffic`, `Era.dock_style`), 92 (Northern Sound traffic: ferry and fishing boats), 36 (`TrafficFleet`, `AiBoatData`, `AiBoatMeshes`, `AiLights`), 101 (leg encounters' crossing boats come from the fleet), 112 (kerosene `lamp_style` on AI lights), 18 and 66 (`DockBuilder`, marina builder, `IslandBuildings`, moored boats `BoatMeshes`), 54 (region data), 68 (quality).

## 3. Files

- `world/traffic/ai_boat_data.gd`: `mesh_kind: StringName = &""` (appended; empty = today's mesh from `type`)
- `world/traffic/ai_boat_meshes.gd`: new low-poly builders (section 5), original designs
- New `data/traffic/tropical_1950s.tres` and `data/traffic/northwest_1950s.tres`: copies of the regions' current fleets (routes, homes, timetables unchanged), with `mesh_kind` and colours changed; `data/eras/postwar.tres` `traffic` maps both region ids to them
- New `world/island/dock_style.gd` (`class_name DockStyle`, Resource) and `data/dock_styles/modern.tres`, `data/dock_styles/1950s.tres`; `Era.dock_style` becomes the style's id (`&"modern"`, `&"1950s"`)
- `world/island/dock_builder.gd`, the marina builder (66), `island_buildings.gd`, moored-boat placement (`BoatMeshes`): read colours and prop kinds from the current `DockStyle`
- New props: cannery building (Port Harlow waterfront), period fuel pump, period lamp post, net pile, wooden fish totes
- `tools/bake_traffic.tscn` if it needs to carry `mesh_kind` (re-bake nothing else)
- `tests/test_period_traffic.gd` (shard list and check map)

## 4. Interfaces

```gdscript
class_name DockStyle extends Resource
@export var id: StringName
@export var float_kind: StringName = &"aluminium"   # marina floats: &"aluminium" or &"timber"
@export var wood_tint: Color                          # planks and pilings
@export var fuel_pump: StringName = &"modern"         # &"modern" or &"1950s"
@export var lamp_post: StringName = &"modern"         # &"modern" or &"1950s"
@export var moored_boat_kinds: Array[StringName] = [] # BoatMeshes kinds placed at empty berths and moorings
@export var extra_props: Dictionary = {}              # dock or island id -> Array[StringName] of prop kinds (cannery, net_pile, ...)
```

- `Game.era.dock_style` resolves to a `DockStyle` through `data/dock_styles/<id>.tres`.

## 5. Behaviour

### 1950s traffic (meshes and colours only)

| Replaces | 1950s mesh_kind | Looks |
|---|---|---|
| Calder freighter | `coastal_steamer` | About the same length: black hull, white superstructure amidships, one tall buff funnel with a black top, two cargo masts with derricks, a rounded stern |
| Calder motorboats | `runabout_1950s` | Varnished mahogany runabout, about 6–8 m, white deck seams, a small windscreen, chrome trim |
| Calder sailboats (36's sailing traffic) | `trading_sloop` | Bermuda-rigged wooden island sloop, about 10–12 m, painted hull (white, sea green or barn red), tan bark sails, deck cargo of crates and barrels |
| Northern Sound ferry (92) | `ferry_1950s` | Small wooden passenger-and-freight steamer: white, a black funnel, a forward cargo boom |
| Northern Sound fishing boats (92) | `seiner_1950s` and `tender_1950s` | Wooden purse seiner with the wheelhouse forward and a turntable aft with net piled on it; cannery tender with a raised foc'sle and a white or grey hull with the cannery's colours |

- Every replacement keeps the length, beam, draft, speed, route, timetable, light set by role (36, 30) and fog signal (62) of the boat it replaces. A sailing boat stays a sailing vessel by the rules.
- Wakes, exhaust and horn audio stay as they are, except the steamer and ferry horns are lower and longer (pitch and length only, same audio cue).

### 1950s harbours

- `1950s` style: marina floats become timber floats on pilings (same footprint, same deck height, same contact shapes and berths). Planks are a darker weathered grey-brown. Fuel docks get a pair of round-topped period pumps. Lamp posts become cast-iron posts with a globe. Empty berths and moorings get period moored boats (wooden sloops, small double-ended fishing boats, a dinghy or two) instead of modern ones.
- Port Harlow gets a **cannery** on the waterfront next to its fuel dock: a long timber building on pilings with a pitched tin roof, a tall stack, a blank painted signboard (no lettering), and a net pile and fish totes on the wharf. Place it where 66's town layout leaves room without moving any dock or contact shape.
- Port Calder gets period warehouses (painted timber, louvred windows) in place of any modern-looking marina buildings, on the same footprints.
- Nothing moves: berth transforms, `DockData`, contact shapes and region files are identical in both styles. Only meshes, colours and props differ.

## 6. Steps

1. `mesh_kind` and the five AI meshes, checked one by one in the chase view. 2. The two 1950s fleet files and the era mapping. 3. `DockStyle`, the modern style reproducing today exactly, then the 1950s style. 4. Cannery and Calder warehouses. 5. Tests and quality.

## 7. Tests

- With the 1950s fleets, the 6-game-hour headless traffic runs from 36 and 92 give the same timetable and no-contact results as the modern fleets (same seed).
- Every 1950s fleet boat matches its modern counterpart's length, beam, draft, speed, type and lights.
- Berth transforms and contact shapes are identical between the two dock styles for every dock in both regions.
- Modern era: meshes and props unchanged (existing tests pass untouched).

## 8. Quality gates

New scenarios `harbour_1950s_calder` and `harbour_1950s_harlow` (postwar era, daytime approach and a dusk view of each harbour with traffic moving) and the existing harbour stills in the modern era. Judge **Island and harbour** at least 4 on the new stills, and the rubric reads the scenes as a 1950s harbour (wooden boats, steamer, cannery), with no modern-looking boat or fitting; modern stills do not move outside their bands. Up to 5 fix rounds, then `## Blocked`. Never run `--accept`.

## 9. Out of scope

- Townsfolk, walking ashore, interiors. Cars or seaplanes. New routes or new traffic behaviour. Period audio beyond the horn pitch.

## 10. Done when

- [ ] The 1950s game shows period traffic and harbours in both regions; the modern game is unchanged.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#113 Period traffic and harbours".
