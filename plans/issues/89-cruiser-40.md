# 89 Boat type: Cruiser 40

Milestone: M13 Boats and liveries · Status: see README

## 1. Goal

A bigger, heavier, steadier offshore cruiser than the Sloop 32, the second new type (Yoeun, 2026-12-08). It carries more cargo, so it matters for the economy. Original design; do not copy a real production boat's name or lines.

## 2. Depends on

- 86 (boat types), 87 (livery), 12, 68, 71, 24 (cargo capacity in the economy).

## 3. Files

- `data/boats/cruiser40.tres` and its polar table; index entry; `BOAT_CRUISER40` text key
- Quality scenarios: `triangle_12_c40`, `triangle_23_c40` (storm), `dock_smoke_c40`
- Economy: cargo capacity per boat type (`Economy` reads it from the type; the Sloop keeps its current capacity)

## 4. Interfaces

- `BoatType.cargo_capacity_kg` (and volume if the economy uses one), read by the economy.

## 5. Behaviour

- **Size and weight (starting values):** LOA 12.2 m, LWL 10.6 m, beam 4.0 m, draft 1.9 m, displacement about 9,500 kg; masthead sloop with roller-furling genoa, main 34 m², genoa 42 m², 3 reefs. Wheel steering, inboard diesel about 40 hp, 150 L fuel, electric windlass. Dodger and bimini.
- **Feel:** slower to accelerate and to turn, steadier in gusts and waves (stands up to about 18 kn true before the first reef), higher top speed (hull speed about 7.9 kn), bigger turning circle; holds a beat in the storm condition where the Sloop stalls (triangle_23 known issue) if the physics allows it.
- **Fits** docks, slips and moorings where its length and draft fit; berths too small for it are not offered (docking 23 berth choice reads berth needs from the type). Anchor scope rules use its draft.
- Cargo capacity about 2.5x the Sloop's.
- Auto-sail tuning overrides as for 88.
- Price for ticket 90: about $120,000.

## 6. Steps

1. Data: dimensions, hull, rig, fittings. 2. Polar table. 3. Auto-sail overrides. 4. Berth size checks in docking. 5. Cargo capacity. 6. Races, docking, quality.

## 7. Tests

- Builds, sails, docks and anchors in both regions; berths too small are skipped; save round trip; economy capacity.

## 8. Quality gates

`tools/quality.sh triangle_12_c40 triangle_23_c40 dock_smoke_c40`: race legs within 15% of this type's polar (triangle_23_c40 may be marked known-issue if the storm beat still stalls; say so), no hull contact or grounding in dock_smoke; judge **Boat details** at least 3. Up to 5 fix rounds, then `## Blocked`. Never run `--accept`.

## 9. Out of scope

- Buying it (90). Crew beyond the player.

## 10. Done when

- [ ] Cruiser 40 sails, races, docks and carries more cargo to the gates above.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#89 Boat type: Cruiser 40".
