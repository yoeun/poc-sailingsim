# 44 Second region: cold-water archipelago

Milestone: M9 Other locations · Status: see README

## 1. Goal

A second, very different sailing area: a fictional cold-water archipelago in the style of the San Juan Islands, with rocky fir-covered islands, a fjord with a glacier at its head, big tides and strong currents in the narrows, cool grey-green water, and a small fishing-and-ferry harbour town. Built entirely from data through the region format, so it proves the game can grow.

## 2. Depends on

- 43 (region format, index, picker, patches, region economy/traffic/species), 39 (tides and currents), 18/54/66 (island kit, IslandShapes, marks, docks), 22 (wind map bake), 13 (weather), 29 (species), 36 (traffic), 24 (markets).
- Reads the proof of concept for the look: `poc/scripts/island/northwest.gd` (styles SAN_JUANS and INSIDE_PASSAGE: rock, pebble beaches, meadows, firs and madrones, snow, glacier ice), `poc/scripts/island/flora.gd` (conifers, madrones).

## 3. Files

- `world/island/rocky_fir_builder.gd` (ROCKY_FIR type), `world/island/fjord_builder.gd` (FJORD type with glacier); `IslandShapes` gets both shape functions
- `data/regions/northwest.tres` and baked images in `data/regions/northwest/`
- `data/regions/northwest/economy.tres`, `traffic.tres`
- `data/goods/salmon.tres`, `lumber.tres`, `oysters.tres` (new goods), `data/species/harbor_seal.tres`, `orca.tres` (new species rows; meshes like 29)
- `data/regions/index.tres` (add the region)
- `tests/test_northwest.gd`

## 4. Interfaces

No new interfaces: two island types and data.

## 5. Behaviour

- **Region** (`northwest`, display name "Northern Sound"): 10 × 10 km, origin 48.5° N, −123.0°; magnetic variation +15° (15° E); prevailing summer wind from 315° (NW), afternoon sea breeze ramps +4 kn 13:00–18:00 game time (add as a weather-row option `diurnal_boost_kn` in 13's table, 0 for tropical); weather mix sunny 30%, partly cloudy 30%, cloudy 25%, rain 13%, stormy 2%, hurricane 0%; air cooler: sky palette and fog tint greyer (15's keyframes take a region palette).
- **Tides** (spec section 18): M2 1.1 m, S2 0.3 m, K1 0.8 m (mixed tide, range up to about 4.4 m); datum LAT = MSL − 2.2 m. Currents: up to 2.06 m/s (4 kn) at peak flood in the two narrows (Gaussian across σ 60 m, along σ 400 m), 0.5 m/s in channels between islands, 0.1 m/s in open water.
- **Water palette:** deep #0d3a46, mid #1d5a5a, shallow #3f7f70, sand/pebble #8a8a70; clarity 6 m (`visibility_m`, 54).
- **Islands** (ROCKY_FIR: rounded granite shores with pebble beaches, meadows on south slopes, firs MultiMesh 300–2,000 per island, madrones on south-facing bluffs, cliffs; FJORD: a long inlet 3 km × 400–800 m between 300–600 m ridges, snowline at 450 m, a glacier tongue at the head reaching the water with blue-white ice cliffs and small floating ice chunks (bob on waves, no contact) within 600 m of it):

| Id | Name | Type | Position (x, z) | Radius | Notes |
| --- | --- | --- | --- | --- | --- |
| harlow | Port Harlow | MARINA | (0, 0) | 400 | town, ferry dock, fuel; start dock |
| cedar | Cedar Island | ROCKY_FIR | (−2200, −1500) | 900 | harbour dock on the south side |
| otter | Otter Island | ROCKY_FIR | (2300, −1200) | 700 | harbour dock facing 200° |
| madrona | Madrona Island | ROCKY_FIR | (−1800, 2400) | 600 | anchorage bay, no dock |
| shaw | Shaw Rocks | ROCKY_FIR | (1200, 1600) | 150 | bare rocks, day beacon, seals |
| glacier | Glacier Inlet | FJORD | (3500, 3500) | — | inlet heading 45° from its mouth at (2500, 2500), dock at Ice Bay village near the head |
| small islets | 6 seeded islets 40–120 m | ROCKY_FIR | seeded within the region, ≥ 600 m from the others | | |

  Narrows: between Cedar and Otter's western tip (Cedar Pass, 350 m wide) and at the fjord mouth (Inlet Narrows, 500 m). Each harbour has a marked approach (66's lateral marks), a lit mark and an anchorage within 0.5 nm (spec section 22 rule). Lighthouse on Shaw Rocks (Fl W 6s, 10 nm).
- **Economy:** goods salmon ($12, 15 kg, spoils 24 h without ice), lumber ($5, 40 kg), oysters ($16, 10 kg, spoils 24 h without ice), plus tools, coffee, rum and ice from the global list; markets: Port Harlow (produces tools, ice; consumes salmon, oysters, lumber), Cedar (produces lumber), Otter (produces oysters), Ice Bay (produces salmon; consumes tools, coffee, rum).
- **Traffic:** a ferry (POWER, 50 m, 12 kn, Port Harlow ↔ Ice Bay every 4 game h, SHIP_IN_CHANNEL in the narrows), 2 fishing boats, 3 sloops.
- **Wildlife:** gulls, harbor seals (haul out on Shaw Rocks, swim near shores; new species row: 1.6 m, groups 3–8), orcas (open channels ≥ 30 m deep, groups 3–6, 5% per game hour, blow and surface like dolphins but stay ≥ 100 m away), humpbacks (allowed, summer). No tropical species.
- **Not here:** hurricanes; coral (bottoms: rock, pebble counts as rock, mud in bays, sand on beaches, weed (kelp) in 5–15 m along rocky shores).

## 6. Steps

1. ROCKY_FIR and FJORD shapes and builders (port the PoC look). 2. Region file, layout, marks, docks; bake. 3. Tides and currents data; wind map. 4. Economy, traffic, wildlife rows. 5. Index entry. 6. Tests and quality scenario.

## 7. Tests

`tests/test_northwest.gd`:
- The region loads through the index; all islands, docks, anchorages and marks present; every dock has a lit mark within 1 nm and an anchorage within 0.5 nm; every T-head ≥ 3.8 m at lowest tide.
- Peak current in Cedar Pass 4 kn ± 0.2 (drift test as in 39).
- Spring tide range 4.4 m ± 0.1.
- No coral anywhere in the bottom image; kelp present along rocky shores.
- A save made in this region loads back into it.

## 8. Quality gates

Render scenario `northwest_tour` (new): stills at Port Harlow, Cedar Pass, Glacier Inlet's head with the glacier, and Shaw Rocks with seals; a night still in the inlet; rubric "Islands" (reads as a cold-water fir archipelago and a fjord with a glacier, in the PoC style), "Water", "Sky and light" (greyer northern light), "Overall". Behaviour: an auto-sail tour of the four harbours completes without grounding at both spring low and high tide.

## 9. Out of scope

- Inside Passage style mainland coast: later. Fog as Cruise weather: not in v1 (spec M6).

## 10. Done when

- [ ] Tests and the quality gates pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#44 Second region: cold-water archipelago".
