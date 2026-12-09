# 97 Boat upgrades: gear that changes how the boat sails

Milestone: M13 Boats and liveries · Status: see README

## 1. Goal

Yoeun (2026-12-09) asked for boat upgrades bought at the boatyard. Ticket 96 builds the upgrade system and the deck and cockpit details (mostly looks). This ticket adds the **gear**: upgrades that change what the boat can do, each visible on the boat and each tied to a system the game already has (sail handling 05, anchor 07, manual docking 58, AI traffic 36, fog 62, charts 20/21, boat systems 60). Every effect is small and real-world honest: gear makes jobs easier or gives information, it never makes the boat faster than its type's polar except new sails, which bring a worn boat back to it.

## 2. Depends on

- 96 (Upgrade resource, `BoatUpgrades`, Boatyard Upgrades section, save), 05 (`BoatConfig` sheet and hoist rates, reef change), 07 (anchor, windlass config), 20, 21 (depth chart, full chart), 36 (`TrafficFleet` / `AiBoat`), 58 (`ManualDocking`), 60 (`BoatSystems` breakers), 62 (fog, `FogOverlay`), 12, 71 (polars, races), 68 (quality).

## 3. Files

- `data/upgrades/*.tres` (new gear entries, `category = &"gear"`), mesh builders in `boat/upgrades/`
- `sim/upgrade.gd`: `effects: Dictionary` (effect id → value, read by the systems below; one place, no `if upgrade == ...` checks scattered around)
- `boat/boat_controls.gd` / `boat/sail_rig.gd` (sheet, hoist, reef rates), `boat/anchor.gd` (windlass), `world/docking/manual_docking.gd` and `boat/boat_physics.gd` (bow thruster side force), `ui/chart/full_chart.gd`, `ui/hud/depth_chart*` (radar and AIS layers), `boat/boat_systems.gd` (new breakers: `radar`, `ais`, `thruster`, `windlass`)
- `data/text/en.csv`, `tests/test_boat_gear.gd`

## 4. Interfaces

- `BoatUpgrades.effect(id: StringName, default: float) -> float`: the owned upgrades' value for an effect (multipliers multiply, flags are 1.0).
- Effects used: `sheet_rate_mult`, `hoist_rate_mult`, `reef_time_mult`, `windlass`, `bow_thruster_n`, `radar_range_nm`, `ais`, `sail_condition`, `fuel_l_add`.

## 5. Behaviour

### Gear catalogue (Sloop 32 prices; scaled per type as in 96)

| id | Seen on the boat | Price | Effect |
|---|---|---|---|
| `electric_winches` | Two larger chrome winches with a grey switch box beside each | $5,500 | `sheet_rate_mult` 1.6 and `hoist_rate_mult` 1.5 while the `instruments` breaker has power (60); manual rates when the battery is off |
| `lazy_jacks` | Thin lines from the spreaders to the boom, and a stack pack (sail bag in the sail cover colour, 87) along the boom | $1,400 | `reef_time_mult` 0.6 (`BoatConfig.reef_change_s`); dropping the main never leaves it flogging across the deck |
| `electric_windlass` | Deck windlass on the foredeck with a chain gypsy | $2,400 | Without it (Day sailer 26 standard), the anchor is raised by hand at half `windlass_mps` and `windlass_max_pull_n`; the Sloop 32 and Cruiser 40 have it standard (today's behaviour) |
| `bow_thruster` | Small tunnel opening near the bow at the waterline; a joystick by the wheel in first person | $7,000 | Side force `bow_thruster_n` (Sloop 1,200 N) at the bow while held, only below 3 kn, on the `thruster` breaker; used in manual docking (58) with the shoulder buttons while under power. Not on the Day sailer |
| `radar` | Radome on the mast below the spreaders | $4,500 | Radar layer on the depth chart and full chart: land echoes and AI boats (36) within 6 nm as green blips, refreshed every 2.5 s (one sweep); works in fog (62) and at night; needs the `radar` breaker. Shows echoes, not names |
| `ais` | Short VHF-style antenna on the stern rail (needs `stern_rail`, 96) | $900 | AIS layer: AI boats within 10 nm as triangles pointing along their course, with name, speed and CPA/TCPA when selected on the full chart; a "close quarters" caption (CPA under 0.25 nm within 6 min) |
| `new_sails` | Crisper white sails (or the livery cloth colour) with visible panel seams | $6,000 | `sail_condition` 1.0. Sails wear: every 200 nm sailed lowers condition by 1% to a floor of 90%, scaling sail lift by it; new sails restore 100%. Saved. Shown on the Systems overlay (60) |
| `long_range_tank` | Extra fuel filler cap on the side deck | $1,200 | `fuel_l_add` +60 L (Sloop), +25 L (Day sailer), +100 L (Cruiser) |
| `searchlight` | Searchlight on the bow pulpit | $500 | Hold a button (bound in the input map, 10) at night: a narrow spotlight ahead, for spotting marks and moorings (lit marks, 66, and the crew-overboard dummy, 35, are lit by it) |

Which gear fits: Day sailer 26: `lazy_jacks`, `electric_windlass`, `ais`, `new_sails`, `long_range_tank`, `searchlight`. Sloop 32 and Cruiser 40: all. **Standard:** the Cruiser 40 comes with `electric_winches` and `electric_windlass`; the Sloop 32 with `electric_windlass`.

### Rules

- Gear on the electrical system stops working with the battery off or its breaker off (60), and the HUD says why ("Radar off: no power").
- Auto-sail (08) uses the same rates as the player, so electric winches and lazy jacks make its tacks and reefs quicker too; the races (12, 71) run with **no gear** so their results stay comparable.
- Lessons (57, 64) never require gear; a lesson run starts the boat with its standard set only.
- No-gear behaviour is bit-identical to main (as in 86 and 96), except the Day sailer's anchor, which is now raised by hand.

## 6. Steps

1. `effects` on `Upgrade` and `BoatUpgrades.effect()`. 2. Winches, lazy jacks, windlass (rate hooks). 3. Bow thruster in manual docking. 4. Radar and AIS chart layers. 5. Sail condition and new sails, fuel tank, searchlight. 6. Breakers and HUD messages. 7. Boatyard entries and save. 8. Quality.

## 7. Tests

- Each effect changes exactly its system: sheet and hoist rates with winches (and back to manual with the battery off), reef time with lazy jacks, side force only below 3 kn and only with the thruster, radar blips only within range and only for real targets, AIS CPA/TCPA correct for two crossing boats, sail condition falls with distance and lift scales with it, fuel capacity grows.
- Triangle race summary lines unchanged with no gear; a save round trip keeps gear and sail condition.
- New tests go into a shard list in `tools/check.sh`.

## 8. Quality gates

`tools/quality.sh docking` with the bow thruster fitted: docking behaviour metrics at least as good as without. New `gear` scenario: stills of the full chart in fog with the radar and AIS layers on near traffic, and the Sloop 32 with all gear fitted from the chase view. Judge **Chart** at least 4 and **Boat details** at least 4; no image check fails. Never run `--accept`.

## 9. Out of scope

- Battery charging and drain (solar panels, wind generators, alternator): the battery has no drain in v1 (60). Revisit if battery drain is added.
- Self-steering wind vanes and autopilot upgrades (auto-sail already steers), watermakers, cabin heaters. The dinghy on davits is ticket 98.

## 10. Done when

- [ ] All nine gear items fit per type, show on the boat, work through their systems and breakers, and are bought and saved at the Boatyard.
- [ ] No-gear runs bit-identical to main (Day sailer windlass excepted); quality gate passes.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#97 Boat upgrades: gear that changes how the boat sails".
