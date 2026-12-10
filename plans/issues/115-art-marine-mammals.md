# 115 Art pass: seals, orcas and whales

Milestone: M5 Feel and wildlife (quality fix) · Status: see README

## 1. Goal

The leg encounters ticket (101) is blocked partly on art that is not its own (`101-leg-encounters.md`, `## Blocked`). In `leg_encounters_nw` the judge scored **Wildlife** 2. It called the hauled-out seal "a featureless grey lump", the orcas "flat grey slivers with no black-and-white pattern" and the whale blows "soft blue blobs". The marine life ticket (29) ended with the same notes: "the humpback is flat grey wedges with a soft round blow" (`29-fish-dolphins.md`, Notes). Yoeun chose (2026-12-10) to fix the art first and then re-run 101's gate.

Make the marine mammals and their blows read as real animals at the distances the game shows them: harbour seals (hauled out and swimming heads), orcas, humpbacks, and dolphins too if round 0 shows they also read as placeholders. Keep the low-poly, flat-shaded, vertex-coloured house style of the hull (79) and the birds (74). Keep the Steam Deck budget, add a far LOD, and leave every behaviour as it is. Target: **Wildlife** at least 4.

## 2. Depends on

- 29 (marine life: `MarineMesh`, `MarineFx`, `WhaleCycle`, `SurfaceBreathe`, `marine_life` scenario), 44 (Northern Sound, harbour seal and orca rows, seals hauled out on Shaw Rocks), 54, 68 (quality loop), 71, 73 (the lit, soft spray material and night tint the blows reuse), 74 (the art-pass approach and display scale), 79 (house style).

## 3. Files

- `world/wildlife/meshes/marine_mesh.gd` (shapes, colours, new kinds, far LOD meshes, triangle budgets)
- `world/wildlife/marine_fx.gd` (blow shape per species; splash unchanged unless the judge names it)
- `world/wildlife/marine_life.gd`: `_build_meshes()` and `blow()` only (see section 5, "Ticket 101's branch")
- `world/wildlife/animal.gd` (the far LOD instance; orca variants if built)
- `world/wildlife/behaviours/whale_cycle.gd`, `surface_breathe.gd`: visual pose only (pitch and roll, the body's bob), per species
- `world/island/rocky_fir_builder.gd` (`_add_seals` uses the hauled-out seal and its LOD)
- `shaders/swim.gdshader` only if a new kind needs a different bend
- `data/species/*.tres`: `display_scale` only
- `tests/test_marine_life.gd`, `tests/quality/scenarios/marine_closeups.tres` and `tests/quality/scripts/marine_closeups.gd` (new), `tests/quality/rubric.md` (Wildlife line), `tools/check.sh` shard list if a new test file is added

## 4. Interfaces

```gdscript
# MarineMesh: new kinds appended to the enum, so existing Kind ints and calls stay valid.
enum Kind { FISH_SILVER, FISH_YELLOW, DOLPHIN, TURTLE, MANTA, SHARK, HUMPBACK, SEAL, ORCA, SEAL_HAULED }
static func build_far(kind: Kind, scale: float = 1.0) -> ArrayMesh   # the far LOD
const LOD_SWITCH_M: Dictionary = { ... }                             # Kind -> m (knobs, section 5)
const TRIANGLES: Dictionary = { ... }                                # Kind -> [near max, far max]

# MarineLife.blow gains the species (default keeps the humpback blow, so old callers still work).
func blow(p: Vector3, species: StringName = &"humpback") -> void
# MarineFx.blow gains the shape.
func blow(p: Vector3, wind: Vector2, species: StringName = &"humpback") -> void
```

Nothing else changes in the public API. `MarineMesh.build(kind, scale)` keeps its signature and stays the near mesh.

## 5. Behaviour

**Reproduce first (round 0).** On `main`, run `tools/quality.sh marine_life` and the new `marine_closeups` (built in step 2) before changing any art. Read the judge's reasons per still. Dolphins are in scope only if round 0's reasons for `dolphins_bow` or the dolphin clip call them placeholder-like (flat, featureless, unrecognisable). Otherwise leave the dolphin mesh untouched and say so in the Result.

**Look, per animal.** Low poly, flat shaded, vertex colours, drawn by `swim.gdshader` like ticket 29's meshes. Silhouette and colour pattern carry the recognition, not polygon count:

- **Harbour seal, swimming** (`SEAL`, 1.6 m × `display_scale`): a round head with a short dog-like muzzle, dark eyes and nostrils as small dark faces, no ears. The neck is distinct from the body. The coat is mottled grey and grey-brown, with darker spots as a few dark faces, a paler belly and fore flippers with a dark edge. When a seal breathes, only its head and neck show: `SurfaceBreathe`'s pose for seals (not turtles) holds the head up out of the water, "bottling", about 25–35 cm. Turtles keep their current pose.
- **Harbour seal, hauled out** (`SEAL_HAULED`, new): the banana pose, with head and hind flippers raised off the rock and the belly on it. It has the same colours and head as the swimming seal and is used by `RockyFirBuilder._add_seals` (Shaw Rocks). It must read as a seal, not a lump, from 150 m in a 25° view against grey granite: a lighter belly line and a darker back, and the raised head as a clear bump.
- **Orca** (`ORCA`, 7 m): a glossy black body with the white parts in their real places. Those are the white eye patch behind and above the eye (ticket 101 added one on its branch; see below), the white chin and belly, and the white flank lobe sweeping up behind the dorsal fin. A grey saddle patch sits just behind the dorsal fin. The dorsal fin is tall and triangular, 1.2–1.8 m (a third or more of a dolphin-style fin's share of the body), so it reads as an orca at 300 m. The head is blunt and rounded, with no dolphin beak. If tall-finned males and shorter, curved-finned females are built as two variants, choose the variant in `Animal.setup` by the animal's index in its group, not in `MarineLife._spawn_group`.
- **Humpback** (`HUMPBACK`, 13 m): a rounder, fuller body with more sides than the current 12 and no flat wedge facets on the back. The colour is dark slate to black with a little top-to-flank shading. The head is flattish with a few knobbles (tubercles), there is a small dorsal hump on a low ridge toward the tail, and the long white pectoral fins (keep). The flukes are dark on top with a white, patterned underside, which shows in the fluke-dive.
- **Dolphin** (only if in scope, see round 0): a beak, a dark cape, a pale belly and a curved dorsal fin.

**Surfacing arc (visual only).** At the surface, a whale rolls through an arc instead of sliding along level. The head rises and the blow comes from it. The back and dorsal fin follow over the top, with the body pitching nose down. Then the tail stock arches and goes under.

- Orcas do this on every breath. Their fluke-dive state shows the tail stock arching, not raised flukes, and they never breach (orcas use `WhaleCycle`; check `BREACH_CHANCE` handling per species).
- Humpbacks do it between blows. They keep the flukes-up dive and the breach.

Drive the arc through `Animal.pitch_bias` and a small vertical bob around the current `SURFACE_Y_M`, timed to each blow. The horizontal path, the state timings, the blow count and timing, and every distance to the boat stay exactly as now. If orcas cannot skip breaching without a behaviour change, leave the breach alone and note it.

**Blows.** `MarineFx` gets a blow shape per species, keyed by species id in named constants:

- **Humpback:** a bushy column 3–5 m high that widens at the top. A dense bright core is followed by larger, slower mist particles that hang for 4–6 s and drift downwind with the wind (`BLOW_WIND_CARRY` as now). It must not read as a round blob.
- **Orca:** a small, short puff about 1–2 m high.

Visibility, against both sky and water:

- Against dark water the blow is bright white.
- Against the bright, grey northern sky it still reads. Give the column's shaded side and lower part a slightly darker grey, so it has form, through the existing lit material and soft particle texture.
- No blue tint: "soft blue blobs" was the judge's complaint. Check what makes it blue (fog, sky reflection or `BLOW_COLOR`).
- At night it keeps ticket 73's `WakeTrail.night_tint()`.

Particle budget: at most 150 particles per blow, with the pool size `BLOW_POOL` (3) unchanged.

**Far LOD.** Each mammal kind has a near mesh (`build`) and a far mesh (`build_far`, at most about 30% of the near triangles: the silhouette and colour blocks only). `Animal` draws them as two `MeshInstance3D`s with `visibility_range_begin/end` and a short fade margin at `LOD_SWITCH_M[kind]`, with the same swim material and instance uniforms. `RockyFirBuilder` does the same for the hauled-out seals, and its far cut-off `SEAL_FAR_M` (1500 m) stays. Switch distances are camera distance, so they must lie beyond the telephoto stills' distances. Start values: seal 150 m, hauled-out seal 400 m, orca 450 m, humpback 600 m, dolphin 150 m.

**Triangle budgets** (near / far). These are maxima: seal 300 / 80, hauled-out seal 300 / 80, orca 450 / 130, humpback 800 / 220, dolphin 300 / 90 if touched. Fish, turtle, manta and shark stay as they are.

The heaviest crowd the spawn rules allow, drawn all at near LOD, must stay under 15,000 marine-mammal triangles. That crowd is 4 groups at their maximum `group_size`, plus the 14 hauled-out seals of one rock. Performance: `wildlife_ms` (the marine_life target, ticket 29) stays under its 2 ms. The full Steam Deck pass is ticket 32's.

**Behaviour unchanged.** In `data/species/*.tres` only `display_scale` may change: it is a knob, as in ticket 74. Start the orca and humpback at 1.0, and raise the seal from 1.2 only if the judge still finds it too small. Every existing test in `tests/test_marine_life.gd` passes unchanged except `test_meshes_are_low_poly`, whose targets become this ticket's budgets.

**Ticket 101's branch** (`issue/101-leg-encounters`, blocked, not merged). `git diff main...issue/101-leg-encounters -- world/wildlife data/species` shows these changes:

- `marine_mesh.gd`: a white eye-patch quad in `_orca`.
- `marine_life.gd`: `spawn_planned`, `group_tag`, `planned_count`, and the `_spawn_group` signature and body.
- `marine_group.gd` (`tag`), `circle_patrol.gd`, `fish_schools.gd`, `birds.gd`, and the new `bird_flocks.gd`.
- `data/species/` is untouched.

It also changes:

- `tests/quality/rubric.md`: a (101) clause in Wildlife and in the Knobs line.
- `tests/test_marine_life.gd`: two new test functions.
- `world/marks/mark.gd`: the weather buoy's hauled-out seal, which calls `MarineMesh.build(MarineMesh.Kind.SEAL)`.

This ticket is built on `main` before 101 merges, and 101 is rebased (or `main` merged into it) afterwards. To keep that easy:

- Do not edit `_spawn_group`, `force_spawn` or the `KINDS` table lines in `marine_life.gd`. Keep `_meshes[id]` an `ArrayMesh` (the near mesh). Give `Animal` the far mesh some other way, for example a second dictionary read in `Animal.setup` or metadata on the near mesh.
- Do not touch `circle_patrol.gd`, `fish_schools.gd`, `birds.gd` or `marine_group.gd`.
- Rebuild `_orca` including its own eye patch. On the rebase, 101 drops its eye-patch hunk and keeps this ticket's `_orca`.
- 101's builder also does these on the rebase:
  - Switches `Mark._add_seal` to `Kind.SEAL_HAULED` with its far LOD.
  - Keeps both the (101) and (115) Wildlife clauses in `rubric.md`, merging the Knobs lines.
  - Keeps both sets of new test functions.
  - Adds a `seal_buoy` still to `marine_closeups` (the weather buoy exists only on 101's branch).
  - Then re-runs `leg_encounters_nw`.

## 6. Steps

1. Read ticket 29's meshes and `MarineFx`, ticket 44's seals, and 101's `## Blocked` note and its `leg_encounters_nw` stills (`git show issue/101-leg-encounters:tests/quality/scenarios/leg_encounters_nw.tres`: seal on the buoy 60 m off at 10°, orcas about 250 m off at 8°) for the distances that matter.
2. Build the `marine_closeups` scenario (section 8). Run round 0: `tools/quality.sh marine_life marine_closeups` on the unchanged art. Record the Wildlife scores and reasons, and decide on dolphins.
3. Meshes: seal (swimming), the hauled-out seal and its use on Shaw Rocks, orca, humpback (and dolphin if in scope), each with a far LOD. Wire the LOD into `Animal` and `RockyFirBuilder`.
4. Poses: the seal's bottling head and the surfacing arc for orcas and humpbacks (visual only).
5. Blows: shapes per species, colour and contrast against sky and water.
6. Tests (section 7), then `tools/check.sh --changed` while iterating.
7. Quality gate (section 8): up to 5 fix rounds, turning the knobs below.
8. Full `tools/check.sh`, the Result section in this file, Done when.

**Tuning knobs:**

- `MarineMesh`: the ring tables (`SEAL_RINGS`, `WHALE_RINGS`, an orca table if split from `DOLPHIN_RINGS`), `params()` colours, fin and patch sizes, `LOD_SWITCH_M`.
- `display_scale` in `data/species/*.tres`.
- `RockyFirBuilder` `SEAL_SCALE` and `SEAL_Y`.
- `SurfaceBreathe`: the seal's breathe pose. `WhaleCycle`: `SURFACE_Y_M` and the arc's pitch amplitude and timing.
- `MarineFx`: `BLOW_*` per species (count, speed, damping, sizes, growth, life, colour, wind carry).

## 7. Tests

`tests/test_marine_life.gd` (or a new `tests/test_marine_mesh.gd`, listed in a `tools/check.sh` shard):

- Triangle budgets: each mammal kind's near and far mesh are within `MarineMesh.TRIANGLES` (the near mesh at least 60% of its maximum, so a kind is not left as a placeholder). The far mesh has fewer triangles than the near one, and its bounding box is within 10% of the near mesh's. `test_meshes_are_low_poly` gets the new targets, and its size check (0.85–1.25 × length) also covers `SEAL`, `SEAL_HAULED` and `ORCA`.
- Crowd budget: the sum of near triangles for the heaviest crowd (section 5) is under 15,000.
- LOD switch: a forced orca, humpback and seal each have a near and a far instance. The near instance's `visibility_range_end` and the far instance's `visibility_range_begin` both equal `LOD_SWITCH_M[kind]`, and both use the swim material with the same instance uniforms. The Shaw Rocks seals (Northern Sound region loaded) are `SEAL_HAULED` with both LOD instances and `SEAL_FAR_M` as the far end.
- Colour pattern: the orca's near mesh has vertex colours that are white (luminance over 0.8) on at least 15% of its triangles and black (under 0.1) on at least 40%. The humpback's fluke triangles include white on their downward faces.
- Blow shapes: `MarineFx` blow for `orca` rises lower than for `humpback`. The humpback blow uses at most 150 particles, and its process material drifts with the wind it is given (gravity = wind × `BLOW_WIND_CARRY`).
- Behaviour unchanged: every existing marine life test passes unmodified, including whale clearance, blow count, dolphin bow ride, the no-force bit-identical run and the spawn rules. `WhaleCycle` and `SurfaceBreathe` produce the same horizontal positions, states and blow times as on `main` over a 10-minute forced run of an orca, a humpback, a seal and a turtle: record them on `main` first and compare (the y and pitch may differ).

## 8. Quality gates

**New scenario `marine_closeups`** (`requires_ticket = 115`, tickets `[29, 44, 115]`, rubric `["Wildlife", "Overall"]`). It runs in the Northern Sound region, summer, 10:00, partly cloudy, with animals placed by `force_spawn` (a script like `marine_life.gd`; the boat is stopped or motoring slowly). Day stills at the typical encounter distances:

| Still | Camera | Subject |
|---|---|---|
| `seal_rocks` | look, 25° | Shaw Rocks' hauled-out seals from 150 m |
| `seal_heads` | look, 30° | 3–5 seals swimming 20–30 m off, heads up (breathing) |
| `orca_near` | look, 14° | an orca pod surfacing 120 m off, mid-arc: dorsal fins, saddle and eye patches |
| `orca_far` | look, 8° | the pod 300 m off just after a blow (ticket 101's encounter view) |
| `humpback_back` | look, 16° | a humpback 150 m off just after a blow, back and blow column |
| `humpback_fluke` | look, 14° | a humpback's fluke-dive 200 m off |
| `blow_sky` | look, 12° | a humpback blow 300 m off, the camera low so the column stands against the sky above the horizon |

Also a 15 s clip of the orca pod surfacing (look camera). If dolphins are in scope, add a `dolphin_close` still from the side at the bow. The judge notes name the species, distances and lenses, as in `marine_life.tres`.

**Rubric:** a new clause under Wildlife in `tests/quality/rubric.md`: "(115) Seals, orcas and humpbacks read as real animals at their encounter distances: a seal's round head and muzzle in the water, a hauled-out seal's banana shape and mottled coat on the rock, an orca's black body with white eye patch, belly and flank and grey saddle behind a tall dorsal fin, a humpback's dark back, small dorsal hump, long white flippers and flukes. Whales roll through a surfacing arc. A blow is a bushy white column (small and short for an orca) that drifts downwind and hangs as mist, visible against both sky and water, not a round or blue blob." Add this ticket's knobs to the Knobs line.

**Gate:** `tools/quality.sh marine_life marine_closeups northwest_tour`:

- **Wildlife** scores at least 4 in `marine_life` (was 3) and at least 4 in `marine_closeups`.
- No image check fails in any of them.
- No other judged line drops a point against its baseline: `marine_life` Overall, and `northwest_tour` (whose `shaw_rocks` still shows the hauled-out seals).
- `wildlife_ms` stays under 2 ms.

Up to 5 fix rounds (README step 6), then `## Blocked` with the last scores and the judge's reasons per still.

**Never run `tools/quality.sh --accept` on this ticket** (Yoeun, 2026-12-10, via planning). The `marine_life` baseline and the new `marine_closeups` (no baseline yet) are left for Yoeun to look at and accept. Say so in the Result.

## 9. Out of scope

- Behaviour, spawn rules, chances, group sizes, seasons or distances of any species (29, 44). New species. Sounds (26).
- Ticket 101's encounter code, the weather buoy and its seal placement (the buoy exists only on 101's branch; 101's builder switches it to `SEAL_HAULED` on the rebase).
- Fish, turtles, mantas, sharks, birds (74) and splashes, unless the gate's judge names them as the reason for a low Wildlife score.
- The ocean's opacity in deep water (29 notes) and the sea floor (82). The Steam Deck measurement (32).

## 10. Done when

- [ ] Seals (swimming and hauled out), orcas and humpbacks (and dolphins if round 0 put them in scope) rebuilt with far LODs, within their triangle budgets. Blows shaped per species and visible against sky and water.
- [ ] Gate passes: Wildlife at least 4 in `marine_life` and `marine_closeups`, no image check failing, no line drop in `northwest_tour` or `marine_life`, `wildlife_ms` under 2 ms. `--accept` not run; the Result says which baselines Yoeun should accept.
- [ ] Only `display_scale` changed in `data/species/*.tres` (`git diff main -- data/species`). The existing marine life tests pass unmodified apart from the triangle targets.
- [ ] A Result section here: round 0 and final scores per scenario, the judge's reasons, the knob values chosen, and the notes for 101's rebase (section 5) confirmed or corrected.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#115 Art pass: seals, orcas and whales".

## Notes

- Why a separate close-ups scenario: `marine_life` is tropical (no seals or orcas), and `northwest_tour` shows the seals only once, small. `leg_encounters_nw` (ticket 101) lives on an unmerged branch. `marine_closeups` gives this ticket and later ones a stable view of each northern mammal.
- The telephoto stills put mammals 120–300 m from the camera, so the LOD switch distances must stay above those, or the judge sees the far meshes. If they must come in for performance, the Steam Deck pass (32) decides, not this ticket.
- After this merges: 101 rebases (section 5), then its gate is re-run (`leg_encounters`, `leg_encounters_nw`, and the regression scenarios it lists). Its other blocker, distant night lights, is ticket 95's.
- **Yoeun 2026-12-10:** seals and orcas are drawn slightly larger than life, `display_scale` 1.2–1.3 (only enough to read at 150–300 m); humpbacks stay at 1.0. Orca pods mix one tall straight-finned adult male with smaller curved-finned females and young (two orca variants; the male's fin about 1.8 m, the others' about 0.9 m, curved back). Baselines stay Yoeun's to accept (no builder `--accept`). The seal on 101's weather buoy is checked only in 101's re-run gate.

## Blocked

2026-12-10, after the 5 gate rounds (README step 6). The work is on branch `issue/115-art-marine-mammals` (not merged, not pushed; worktree removed, branch kept). `--accept` was never run; no baselines changed.

**Gate:** `tools/quality.sh marine_life marine_closeups northwest_tour`. The tool's own gate passes (no image check fails, every line at least 3), but the ticket's target, **Wildlife at least 4** in `marine_life` and `marine_closeups`, was not reached.

| Round | marine_closeups W / O | marine_life W / O | northwest_tour Water / Islands / Sky / Overall | wildlife_ms |
|---|---|---|---|---|
| 0 (main, old art) | 2 / 2 | 3 / 3 | 4 / 3 / 4 / 3 (main, run separately) | pass |
| 1 | 2 / 3 | 3 / 3 | 4 / 3 / 4 / 3 | 3.44 (fail) |
| 2 | 3 / 3 | 3 / 3 | 4 / 3 / 4 / 3 | pass |
| 3 | 3 / 3 | 3 / 3 | 4 / 3 / 4 / 3 | 4.13 (fail) |
| 4 | 3 / 3 | 3 / 3 | 4 / 3 / 4 / 3 | 15.5 (fail) |
| 5 | 3 / 3 | 3 / 3 | 4 / 3 / 4 / 3 | 0.96 |

`wildlife_ms` is a per-step wall-clock maximum and is noisy on this machine under load: `main` itself measured 2.48, 1.80 and 3.35 ms in three `--only behaviour` runs, the branch 1.75, 4.60 and 0.78. No line dropped against round 0 / main in any scenario.

**Judge, round 0 (old art):** closeups Wildlife 2: "no seals show on the rocks, no humpback or flukes show in the fluke dive, the swimming seals look like fish or dolphins with forked tails rather than heads at the surface, the orcas are flat dark shapes with identical spike fins ... and no white markings, and every blow is a soft round blob". marine_life Wildlife 3: reef fish "a thin ring of tiny dark slivers", "no manta is clearly leaping", "the whale backs are flat featureless humps, and the blows are soft blurry blobs floating apart from them". Dolphins were "recognisable and show well", so the dolphin mesh is out of scope and untouched.

**Judge, round 5 (last):**
- marine_closeups Wildlife 3 (frame `seal_rocks`): "The orcas (tall male fin, white patches) and the humpback's back and blow read well, but the hauled-out seals are tiny dark slivers with no readable banana pose, the fluke is a striped flat bow-tie on a thin spike, some diving orcas look like flat shards, and the blows are soft round puffs." Overall 3: open-water stills "sparse and flat", the Shaw Rocks waterline's see-through geometry (the terrain, not the seals).
- marine_life Wildlife 3 (frame `mantas_lagoon`): "the mantas read as flat angular kites with no visible leap, the whale backs are plain dark mounds, and in the clip the dolphins are small and often barely or not at all visible." The rest of this score is out of this ticket's scope (mantas, reef fish, dolphins: section 9).

**What stands in the way of 4:**
1. `seal_rocks` (150 m, 25 degree lens): a hauled-out seal is about 30-45 px even drawn 2.6x (`RockyFirBuilder.SEAL_SCALE`); the banana pose is in the mesh (a 3x crop shows it) but does not read at that size. Needs a decision: a narrower lens or nearer camera for this still, or a larger SEAL_SCALE than is plausible.
2. `marine_life` Wildlife is held at 3 mainly by the mantas, reef fish and dolphins (out of scope here); a 4 there needs their own art pass.
3. Remaining mammal notes: the humpback's back still reads as "plain dark mounds", the fluke as a "bow-tie on a thin spike", blows as "soft round puffs" at 300 m.

**Built on the branch (all tests pass; see its commits):**
- `MarineMesh`: `Kind.SEAL_HAULED` appended; `build(kind, scale, variant = VARIANT_MALE)` and `build_far(...)`; `LOD_SWITCH_M` (seal 150, hauled seal 400, orca 450, humpback 600), `LOD_MARGIN` 0.05, `TRIANGLES`, `set_lod()`. Per-triangle colour patterns (orca eye patch, chin, belly, flank lobe, grey saddle; seal mottling, spots, dark back, pale belly, eyes and nostrils; humpback top-to-flank shading). Near / far triangles: seal 266 / 76, hauled seal 266 / 76, orca male 382 / 105, female 398 / 107, humpback 575 / 157. Heaviest crowd 10,446 triangles.
- Orca: blunt head, tall straight male fin (0.257 L), curved female fin; `Animal.setup` picks by group index (0 = male, others female at 0.82, every third young at 0.62). Humpback: 18-sided fuller body, tubercles, hump, knuckles, white flippers, flukes dark above and white-patterned below.
- `Animal`: far `MeshInstance3D` (`far_instance`), `bob` and `size` (visual only), velocity pitch faded below 0.4 m/s. `MarineLife._build_meshes` puts the far mesh and orca variant on the near mesh's metadata (`_meshes[id]` stays the near `ArrayMesh`); `blow(p, species)`.
- Poses (visual only; a 10-minute digest test proves positions, states and blows unchanged): seal bottling (`SEAL_PITCH` 0.55, `SEAL_BOB_M` -0.2); `WhaleCycle.ARC` surfacing arc per species and `FLUKE_POSE` (humpback flukes up, orca tail stock). Orcas keep the breach: skipping it would change the state machine.
- `MarineFx.BLOW_SHAPES` (humpback core rising to 4.9 m plus drifting mist, 140 particles; orca puff 1.4 m, 44), white with `BLOW_EMISSION` 0.5 and darker puffs (`BLOW_SHADE`), night tint kept.
- `RockyFirBuilder`: Shaw Rocks seals are `SEAL_HAULED` near + far (`FarSeal%d` nodes, gone at `SEAL_FAR_M`), side-on to the sea, `SEAL_SCALE` 2.6, matte.
- `display_scale`: harbour seal 1.3, orca 1.25 (only that changed in `data/species`).
- Tests: `tests/test_marine_mesh.gd` (budgets, crowd, LOD wiring, Shaw Rocks seals, colour patterns, blow shapes, behaviour digest; physics shard); `test_meshes_are_low_poly` uses `MarineMesh.TRIANGLES`. Scenario `marine_closeups` (+ runner: a still's `up_m` and `Scenario.clip_shot` for the clip's camera); rubric (115) clause and knobs.

**Ticket 101's rebase (section 5) still holds** if this branch merges first: 101 drops its `_orca` eye-patch hunk (this `_orca` has its own patch), keeps both rubric clauses and test sets, switches `Mark._add_seal` to `Kind.SEAL_HAULED` with `build_far` and `MarineMesh.set_lod`, adds `seal_buoy` to `marine_closeups`. Also: `MarineLife.blow` and `WhaleCycle`'s blow call now pass the species, and `Animal.setup` reads mesh metadata, so 101's `_spawn_group` changes need no edits.
