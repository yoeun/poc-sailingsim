# 88 Boat type: Day sailer 26

Milestone: M13 Boats and liveries · Status: see README

## 1. Goal

A smaller, lighter, livelier boat than the Sloop 32, as the first new type (Yoeun, 2026-12-08: real types with their own size, speed, handling and sail plan). Original design; do not copy a real production boat's name or lines.

## 2. Depends on

- 86 (boat types), 87 (livery), 12 (triangle races), 68 (quality loop), 71 (auto-sail tuning approach).

## 3. Files

- `data/boats/daysailer26.tres` and its polar table; index entry; `BOAT_DAYSAILER26` text key
- Quality scenarios: `triangle_12_ds26`, `triangle_18_ds26` (copies of triangle_12/18 with this type), and `dock_smoke_ds26`

## 4. Interfaces

None new.

## 5. Behaviour

- **Size and weight (starting values, tune within reason):** LOA 7.9 m, LWL 6.9 m, beam 2.6 m, draft 1.3 m (fin keel), displacement about 1,800 kg; fractional sloop, main 14 m², jib 10 m², one reef point less than the Sloop (2 reefs). Tiller steering instead of a wheel. Outboard motor in a well, about 6 hp, 25 L fuel. No cabin top, small cuddy.
- **Feel:** accelerates faster, tacks faster (tack loss under 30%), heels more in a gust and needs reefing earlier (first reef at about 14 kn true), more weather helm when overpowered; slower top speed (hull speed about 6.4 kn).
- **Fits everywhere** the Sloop does: docks, slips, moorings, anchoring; contact outline and berth needs from the type; first-person eye at the tiller.
- Auto-sail works with its own tuning overrides (reef points, tack timing) without touching `boat/autopilot.gd` (at the lint limit).
- Price for ticket 90: about $18,000 (Sloop 32 about $45,000).

## 6. Steps

1. Data: dimensions, hull stations, rig, fittings. 2. Polar table (from the physics with the race harness, then smoothed). 3. Auto-sail overrides. 4. Races and docking. 5. Quality.

## 7. Tests

- Builds, sails, docks and anchors headless in both regions; save round trip with this type.

## 8. Quality gates

`tools/quality.sh triangle_12_ds26 triangle_18_ds26 dock_smoke_ds26`: races pass the same per-leg polar rules as the Sloop (within 15% of this type's polar), tack loss under 30%, no hull contact or grounding in dock_smoke; judge **Boat details** at least 3 on the race stills. Up to 5 fix rounds, then `## Blocked`. Never run `--accept`.

## 9. Out of scope

- Buying it (90). Spinnakers.

## 10. Done when

- [ ] Day sailer 26 sails, races and docks to the gates above.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#88 Boat type: Day sailer 26".
