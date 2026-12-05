# 29 Marine life: fish, dolphins, turtles, mantas, sharks and whales

Milestone: M5 Feel and wildlife · Status: see README

## 1. Goal

The sea is alive. Schools of small fish flicker over the reefs in clear water; dolphins come to ride the bow wave; sea turtles surface to breathe in the lagoons; manta rays glide over sand and sometimes leap; harmless blacktip reef sharks circle over the reefs; humpback whales blow and breach in open water at a respectful distance. Every species is a data row, so later fishing and diving can reuse the same animals (Yoeun: the world must support above- and below-water activities later).

## 2. Depends on

- 54: `Seabed.depth`, `Seabed.bottom`, `SeabedMesh` (fish are seen through shallow water), distance to land (from the depth image: precompute a distance-to-land grid at 32 m at region load).
- 02: `Waves.height` (surfacing, leaps, blows). 13: `Weather.kind`. 14: sun elevation, `Clock`.
- 04: boat position, velocity, heading (bow riding). 08: auto-sail must never be blocked (animals never collide).
- 27: bow wave (dolphins ride it). 26: optional sounds (blow, splash) via `Cues`.
- 28: `SpeciesData` if it made one; otherwise create it here and update 28's species to use it.
- 52: graphics preset.

## 3. Files

- `world/wildlife/species_data.gd` (class `SpeciesData`, Resource), `data/species/*.tres` (fish_school, dolphin, sea_turtle, manta, reef_shark, humpback)
- `world/wildlife/marine_life.gd` (class `MarineLife`, Node3D in World): spawning, budgets, culling
- `world/wildlife/fish_schools.gd` (MultiMesh schools), `world/wildlife/animal.gd` (class `Animal`, Node3D: one animal with a behaviour state machine), `world/wildlife/behaviours/*.gd` (bow_ride, surface_breathe, glide_leap, circle_patrol, whale_cycle)
- `world/wildlife/meshes/*.gd` (low-poly meshes built in code: fish, dolphin, turtle, manta, shark, humpback)
- `shaders/swim.gdshader` (vertex-shader swimming: body wave, tail beat, fin flap per species)
- `tests/test_marine_life.gd`

## 4. Interfaces

```gdscript
class_name SpeciesData extends Resource
@export var id: StringName
@export var name_key: String
@export var depth_range_m: Vector2          # water depth where it lives
@export var bottoms: Array[int] = []        # Seabed.Bottom values; empty = any
@export var land_distance_m: Vector2        # min, max distance from land
@export var times: PackedStringArray = ["day", "night"]
@export var max_weather: StringName = &"rain"   # never at or above the next kind
@export var group_size: Vector2i
@export var chance_per_game_h: float        # spawn chance per game hour while the boat is in suitable water
@export var behaviours: PackedStringArray
@export var length_m: float
@export var swim_speed_mps: float
@export var min_boat_distance_m: float = 2.0
@export var seasons: PackedStringArray = [] # e.g. ["dry"]; empty = all year
# Room for later fishing and diving (unused in v1, keep in the data): 
@export var catchable: bool = false
@export var bait: PackedStringArray = []
@export var depth_pref_m: Vector2 = Vector2.ZERO   # where it swims in the water column
```

```gdscript
class_name MarineLife extends Node3D
signal spawned(species: StringName, count: int)
func force_spawn(species: StringName, near: Vector2 = Vector2.INF) -> Array[Animal]   # tests and debug (F3 panel button)
func active() -> Array[Animal]
```

## 5. Behaviour

**Species** (spec section 24; Proposed defaults approved with the section; depths in metres of water, chances per game hour):

| id | Where | Depth | Group | Chance | Behaviour |
| --- | --- | --- | --- | --- | --- |
| fish_school | over coral and rock, any time | 1–12 | 20–40 fish | always present (static schools placed at load) | mill in a 6–12 m ball over the reef, scatter 10 m from the boat |
| dolphin | open water, > 300 m from land | ≥ 20 | 3–6 | 15% | approach the bow, ride the bow wave 30–90 s, leap 1–3 times, leave |
| sea_turtle | near reefs and lagoons (< 500 m from coral) | 2–12 | 1–2 | 20% | swim slowly, surface to breathe every 40–90 s (head out 4 s), dive when the boat is within 15 m |
| manta | sand in lagoons and passes | 5–20 | 1–3 | 10% | glide in wide loops 1–3 m below the surface, 10% chance per minute of a leap |
| reef_shark | over reefs and passes | 2–15 | 1–3 | 10% | circle patrol (radius 15–30 m), dorsal fin sometimes at the surface; harmless, never approach the boat closer than 10 m |
| humpback | open water ≥ 50 m deep, ≥ 1,500 m from land, dry season | ≥ 50 | 1–2 | 4% | appear 200–800 m from the boat, cycle: blow (3–5 blows 20 s apart), shallow swim, fluke-dive (gone 3–6 min), sometimes breach (20%); never closer than 100 m to the boat |

Note: the spec text says humpbacks in water over 100 m deep, but the v1 tropical region's shelf only reaches about 60 m (ticket 54's bake), so whales would never appear. This ticket uses ≥ 50 m and ≥ 1.5 km from land; planning will update the spec. The dry season is day of year 1–150 and 320–365 (start day 60 is dry).

**Spawning.** Every game minute, for each mobile species, if the boat is in suitable water (depth, bottom within 300 m, land distance, time, weather below `max_weather`: Stormy and Hurricane allow none; season), roll `1 − (1 − chance)^(1/60)`; on success spawn a group (size from `group_size`) out of view (≥ 120 m from the camera, or for whales 200–800 m from the boat, beside or ahead), at most one group per species at a time, at most 4 groups in total. Despawn when beyond 1.5 km from the boat or when the behaviour ends (they swim away and fade below the surface). Fish schools are placed at load: one per 150 m of coral reef edge (from the bottom image), capped at 60 schools; only schools within 400 m of the camera animate and draw.

**Safety for the sim.** Animals never apply forces to the boat and are not in the hull contact layer; they keep `min_boat_distance_m` (dolphins at the bow: 2 m ahead and 1 m below the surface; whales 100 m) by steering away; auto-sail never sees them. Whales within 300 m of the boat show the message "Whale ahead: keep clear" (info, at most once per whale).

**Look and animation.** Each species a low-poly model built in code, flat shaded with vertex colours: fish 12 cm, silver-blue and yellow variants (20 triangles); dolphin 2.5 m grey with a lighter belly (200 triangles); sea turtle 1 m green-brown shell (150); manta 4 m span black top, white belly (120); blacktip shark 1.6 m grey, black fin tips (150); humpback 13 m dark grey with long pectoral fins (400). `swim.gdshader` bends the body with a travelling sine wave along its length (amplitude and frequency per species: fish fast, mantas a slow wing flap, whales a slow tail beat), driven by a per-instance phase and speed. Surfacing, leaps and breaches follow simple ballistic arcs relative to `Waves.height`; a splash (reuse 27's spray particles, 20–60 particles) on re-entry; whale blows are a white particle plume 4 m high that drifts downwind over 3 s.

**Visibility under water.** Animals below the surface are drawn normally; the ocean's shallow transparency (54) lets them show through clear water, so fish over reefs and mantas in the lagoon are seen from the chase camera.

**Budget:** all marine life ≤ 1 ms CPU and ≤ 0.6 ms GPU on the Deck preset (spec M14 gives wildlife 1 ms).

**Not saved** (visual only): after a load no animals are active and the fish schools are rebuilt.

## 6. Steps

1. `SpeciesData` and the six data files; meshes; `swim.gdshader`.
2. Fish schools (static, MultiMesh, scatter).
3. `MarineLife` spawning rules and budgets.
4. Behaviours: bow ride (dolphins), surface/breathe (turtles), glide/leap (mantas), circle patrol (sharks), whale cycle; splashes and blows.
5. Tests; quality scenario.

## 7. Tests

`tests/test_marine_life.gd`:
- Dolphins (spec acceptance): `force_spawn(&"dolphin")` 300 m abeam while sailing at 6 kn: within 60 s at least one dolphin is within 6 m of the bow; it rides for 30–90 s, leaps at least once, then the pod is gone (despawned) within 3 min.
- Spawn rules: no spawns in Stormy; no turtles more than 500 m from coral; no whales in water under 50 m or within 1.5 km of land or outside the dry season; at most one group per species.
- Whales stay ≥ 100 m from the boat for 10 min with the boat steering straight at them; the "Whale ahead: keep clear" message fires once when within 300 m.
- No animal ever applies a force: a 10-minute auto-sail run through Blue Lagoon with forced spawns of every species ends at the same position as without them (bit-identical).
- Fish schools: the tropical region has between 20 and 60 schools, all over coral or rock in 1–12 m.

## 8. Quality gates

Render scenario `marine_life` (new): stills `fish_reef` (top_down over Turtle Reef's reef flat at 10:00), `mantas_lagoon` (Blue Lagoon, chase camera low), `dolphins_bow` (bow camera, dolphins riding), `whale_blow` (chase camera, a humpback blowing 300 m off), plus a 20 s clip of the dolphins. Rubric "Wildlife" (each species is recognisable in the low-poly style; swimming looks natural; animals under water are visible through clear shallow water) and "Overall". Behaviour target: the 10-minute run above shows no frame-time spike over 2 ms from wildlife (from the debug timing).

## 9. Out of scope

- Fishing and diving gameplay (later version; this ticket keeps the data fields for them). Bird life: 28. Underwater camera: later, with the ocean upgrade (45).

## 10. Done when

- [ ] Tests and the quality gate pass.
- [ ] In the game: dolphins come to the bow on a reach in open water, turtles surface in the lagoon, mantas glide over the sand, and a whale blows in the distance.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#29 Marine life".
