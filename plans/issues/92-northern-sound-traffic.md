# 92 Northern Sound traffic: ferry and fishing boats

Milestone: M9 Other locations · Status: see README

## 1. Goal

AI traffic (36) gave the Calder Islands a fleet of eight boats, but the Northern Sound (44) still has none. Its region file and the second region ticket planned a ferry and fishing boats. Give Northern Sound its own traffic so the region feels alive and the rules-of-the-road skill can be practised there too.

## 2. Depends on

- 36 (AI traffic), 44 (Northern Sound), 66 (Port Harlow town, ferry and fuel docks, marks), 39 (tides and the 4 kn Cedar Pass current). All done.

## 3. Files

- `tools/bake_traffic.gd` (a fleet list per region), the Northern Sound region file's traffic slot, `data/text/en.csv` (vessel names)
- AI boat meshes (`AiBoatMeshes`): a small car/passenger ferry and a fishing boat (troller or gillnetter style) built in code, low-poly like the rest; original designs

## 4. Interfaces

None new; reuse `Traffic`, `AiBoat`, `ContactWorld.moving`, `NavLights` as 36 does.

## 5. Behaviour

- **Ferry:** one ferry on a timetable between Port Harlow and the Ice Bay village dock (or Port Harlow and Cedar Island if Glacier Inlet is too narrow), about every 2 game hours by day, 10-12 kn, power-driven vessel lights at night, sounds its horn when leaving (audio cue, generated). It keeps its route and gives way by the rules like other power-driven vessels; it never berths at a slip the player can use.
- **Fishing boats:** 3-4 boats leaving Port Harlow at dawn, working slowly (2-4 kn) over chosen grounds for a few hours, returning in the afternoon; at night or while working they show fishing lights (trawler/other-than-trawling lights per the collision rules). Under the rules they are "vessels engaged in fishing", so a sailing vessel gives way to them while they fish: the collision warning must say so.
- **Currents and tide:** traffic routes through Cedar Pass account for the current (they do not get swept onto rocks); drafts respect low water.
- **Small fleet:** no more than 6 AI boats in the region at once; frame cost within 36's budget.
- Fleet data lives in the region file (no code names the region, see `RegionIndex`).

## 6. Steps

1. Fleet list per region in `bake_traffic`. 2. Ferry mesh, route and timetable. 3. Fishing boats, grounds and fishing lights. 4. Rules text for "engaged in fishing". 5. Headless 6-hour run. 6. Quality.

## 7. Tests

- 6 game hours headless in Northern Sound: no AI-AI contact, no grounding, ferry keeps its timetable within 15 minutes.
- Give-way roles: sailing vs fishing (sailboat gives way), ferry vs sailing (ferry gives way unless the player overtakes).
- New tests go into a shard list in `tools/check.sh`.

## 8. Quality gates

New `northwest_traffic_day` and `northwest_traffic_night` stills: judge **Boats** at least 3, the fishing lights read correctly at night. Never run `--accept`.

## 9. Out of scope

- Fishing gear in the water (nets, pots as obstacles). Ferry wake effects beyond 36's.

## 10. Done when

- [ ] Ferry and fishing boats run in Northern Sound by the rules; tests and gates pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#92 Northern Sound traffic: ferry and fishing boats".

## Note from boat systems (60), added by planning 2026-12-08

The VHF radio check reply always names "Port Calder Harbour", in every region. Make the harbour station name come from the region file (Northern Sound: Port Harlow), with a text key per region.
