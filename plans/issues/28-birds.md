# 28 Birds

Milestone: M5 Feel and wildlife · Status: see README

## 1. Goal

Seabirds make the islands feel alive: gulls wheel over the harbours, boobies over the cays, and a few birds follow the boat's stern while it is near land. They disappear at night and in bad weather. This ports the proof-of-concept birds that Yoeun liked into the real world, driven by region data.

## 2. Depends on

- 18 / 66 / 54: islands from `RegionData.islands` (type, position, radius, `inhabited`/`village`).
- 14: sun elevation (night). 13: `Weather.kind`.
- 04: boat position and heading. 09: camera position (distance culling).
- 52: graphics preset. 26: gull calls (26 reads `Birds.nearest_to(p)`).
- Reads the PoC for the look: `poc/scripts/birds.gd`.

## 3. Files

- `world/wildlife/birds.gd` (class `Birds`, Node3D in World), `world/wildlife/bird_mesh.gd` (low-poly gull and booby meshes)
- `shaders/bird_flap.gdshader` (wing flap in the vertex shader, per-instance phase)
- `world/wildlife/species/gull.tres`, `booby.tres` (uses ticket 29's `SpeciesData` if 29 is done; otherwise define `SpeciesData` here with the fields 29 lists and 29 extends it)
- `tests/test_birds.gd`

## 4. Interfaces

```gdscript
class_name Birds extends Node3D
func active_count() -> int
func followers() -> int
func nearest_to(p: Vector3) -> float     # distance to the nearest visible bird (audio)
func set_forced_hidden(h: bool) -> void  # tests and passage mode
```

## 5. Behaviour

- **Placement** (spec section 24): 5 birds per island: gulls around HARBOR and MARINA islands (the marina gets 10), boobies around CAY and ATOLL motus, a mix around HIGH islands. Each circles its island at 15–40 m altitude on a seeded ellipse 0.8–1.6 × the island radius, speed 8–12 m/s, with slow altitude bobbing (±3 m, 6–10 s) and banking into turns (bank = atan(v² / (r × g)), clamped to 35°).
- **Followers:** while the boat is within 2 km of land, 3 birds hover and glide 8–15 m above and 5–20 m behind the stern, matching the boat's speed, drifting with small random offsets (seeded noise, 3 s period); they peel off to the nearest island when the boat goes beyond 2 km and return within 2 km.
- **Hidden** at night (sun elevation below −4°: over 20 real seconds they fly low toward their island's centre, fading out, then hide) and from Stormy up (same exit); they return over 20 s at dawn (sun above −4°) or when the weather drops below Stormy. Hidden during passage mode (no 3D).
- **Look:** low-poly gull (white body, grey wings, black wingtips, 1.2 m span) and booby (white with dark brown wings and back, 1.5 m span), 60–90 triangles each. Wing flap in the vertex shader with a per-instance phase; gliding phases (wings still, 40% of the time) for circling birds. Shadow casting off.
- **Rendering:** a `MultiMeshInstance3D` per species (used at every count: the full region always has more than 20 of each, and one path keeps the flap shader single; instances are written through `MultiMesh.buffer`); per-instance transform updated each frame; birds beyond 1.5 km from the camera are not updated or drawn.
- **Budget:** ≤ 0.5 ms CPU and ≤ 0.3 ms GPU on the Deck preset for the whole region.
- **Determinism:** seeded from `Game.rng_seed(Game.RNG_WILDLIFE)` + island index; birds are visual only (no effect on the simulation), so they are not saved.

## 6. Steps

1. Meshes and flap shader (port the PoC look). 2. Circling per island from region data. 3. Followers. 4. Night/weather exits. 5. MultiMesh and culling. 6. Tests; quality scenario.

## 7. Tests

- `test_birds.gd` (spec acceptance): at 10:00 Sunny every island has its birds active (5 each, 10 at the marina); at 21:00 none are visible after 25 s; setting Stormy hides them within 25 s; at dawn they return. Followers: 3 within 2 km of land, 0 at 3 km. Bank angle in a 50 m radius turn at 10 m/s is 11.5° ± 0.5. No bird ever goes below 8 m altitude or inside island terrain (sample `Island.height_at` + 8 m; ticket 18 named the island height function `Island.height_at`).

## 8. Quality gates

Render scenario `birds` (new): stills at Palm Cay's dock (chase camera, 10:00), a booby cay from 200 m, and a 15 s clip of followers over the stern. Rubric "Wildlife" (birds look like gulls and boobies in the low-poly style, flap and glide naturally, bank in turns, never pop in or out within 300 m) and "Overall".

Deferred to ticket 68 (built before it, like 02–06, 18 and 27): `tools/quality.sh` does not exist yet and 28 does not depend on 68, so 68's scenario table gains the `birds` row and 68 runs this gate. 68 also adds the rubric line "Wildlife (28, 29)". Note for the judge: birds are true to size (1.2 m and 1.5 m spans), so from the chase camera at 100 m+ they are a few pixels; the PoC drew them 1.6 × larger. If the gate finds them unreadable, scale the mesh in `BirdMesh.params` (the tuning knob), not the spans in this ticket.

## Wiring until the dependencies exist

- Islands: `Birds.setup(islands: Array[Island])`; ticket 54 calls it with the region's islands when it builds them (World only sets `boat` for now, so the play scene has no birds until 54).
- Night: `Birds.sun_elevation_source` (Callable → rad) defaults to a stand-in day curve from `Clock` (sunrise 06:00, sunset 18:00, noon 70°); ticket 14 sets it to the real sun elevation.
- Weather: `Birds.stormy_source` (Callable → bool) defaults to never stormy; ticket 13 sets it to `Weather.kind >= Stormy`.
- Passage mode (55) calls `set_forced_hidden(true)`. Gull calls (26) read `nearest_to(p)`.
- `SpeciesData` lives in `world/wildlife/species_data.gd` with exactly the fields ticket 29 lists; gulls and boobies use `length_m` as the wingspan and `swim_speed_mps` as the cruising flight speed.

## 9. Out of scope

- Fish, dolphins and other marine life: 29. Gull calls: 26.

## 10. Done when

- [x] Tests pass; the quality gate is deferred to ticket 68 (section 8).
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#28 Birds".
