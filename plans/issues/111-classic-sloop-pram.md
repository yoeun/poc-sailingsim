# 111 Period boat: Classic 30, a 1950s wooden sloop, and its pram dinghy

Milestone: M15 Two eras · Status: see README

## 1. Goal

The 1950s game (110) needs its own boat. The Classic 30 is a wooden, long-keeled Bermuda sloop of the kind a man would have lived aboard in 1957: low freeboard, a spoon bow, a counter stern, varnished spars, cream sails, a tiller and a small gasoline inboard. It is the story game's starting and only boat for now. Original design: no real designer's name or lines (same rule as 88 and 89).

It also adds the period dinghy: a varnished wooden pram with a small outboard, carried upside down on the cabin top instead of on davits. It is an upgrade that uses ticket 98's shore trips with its own numbers.

## 2. Depends on

- 110 (eras), 86 (`BoatType`), 87 (livery, palette), 88 (how a new type is added and tuned), 96 (upgrade system, mount points), 98 (`ShoreTrip`, dinghy upgrade), 12, 68, 71 (races, quality, auto-sail tuning approach), 33 (first-person eye position).

## 3. Files

- `data/boats/classic30.tres` and its `_physics`, `_motor`, `_anchor`, `_grounding`, `_polar` resources; `BoatTypes` index entry; `BOAT_CLASSIC30` text key
- `data/liveries/palette_1950s.tres` (a `LiveryPalette`), set as `postwar.tres` `livery_palette`
- `data/upgrades/dinghy_pram.tres`, `boat/upgrades/dinghy_pram.gd` (mesh builder), `UPGRADE_DINGHY_PRAM` text keys
- `world/shore_trip.gd` (98): read the trip tunables from the fitted dinghy upgrade (`trip` dictionary below) instead of one fixed set
- `data/eras/postwar.tres`: `boat_ids` `[classic30]`, `start_boat_id` `classic30`, add `dinghy_pram` to `upgrade_ids`
- `data/eras/modern.tres`: unchanged (the Classic 30 and the pram are 1950s only)
- Quality scenarios: `triangle_12_c30`, `triangle_18_c30`, `dock_smoke_c30`

## 4. Interfaces

- `Upgrade` (96) gets an optional `trip: Dictionary = {}` read by `ShoreTrip` when that upgrade is the fitted dinghy: keys `range_m`, `speed_kn`, `load_kg`, `launch_s`, `land_min_s`, `max_tws_kn`, `max_wave_m`. The existing `dinghy` upgrade keeps today's numbers by listing them here (no behaviour change for it).

## 5. Behaviour

### Classic 30 (starting values; tune within reason, like 88)

- **Size:** LOA 9.4 m, LWL 7.0 m (long overhangs: spoon bow, counter stern), beam 2.75 m, draft 1.5 m, displacement about 5,400 kg, ballast about 2,200 kg in a long keel. Hull speed about 6.4 kn.
- **Hull:** stations give a narrow entry, slack bilges and a counter stern that lifts clear of the water aft. Long keel: `keel_size` about 4.2 m fore and aft, no bulb (`bulb_size` zero). The rudder hangs on the keel's trailing edge (`rudder_z` at the keel's aft end). Low cabin trunk with small portholes, a short self-draining cockpit, and a wooden toe rail instead of a stern rail and pulpit. Sidelights sit on the cabin sides (period position), so `pulpit_*` values place them there.
- **Rig:** masthead Bermuda sloop with wooden mast and boom, main about 25 m² and jib about 18 m². Two slab reefs (same as the Sloop 32's reefing, 05). No roller furling: the jib is hanked on, so "furl" lowers it (Y keeps its binding; a caption reads "Jib down" / "Jib up"). Hoist and lower take the same time as today's furl.
- **Steering:** tiller (as the Day sailer 26). First-person eye at the tiller, seated on the cockpit's windward side.
- **Motor:** gasoline 4-cylinder inboard, about 25 hp (18.6 kW), 75 L fuel, strong prop walk to port in reverse (the motor config's prop-walk factor about 1.5× the Sloop 32's).
- **Ground tackle:** hand windlass standard (no `electric_windlass`; 97's hand rates apply), 30 kg fisherman-style anchor (looks only; holding uses the Sloop's numbers).
- **Feel:** tracks straight with little helm, accelerates slowly, loses more speed in a tack (tack loss under 40%), stiff (first auto-reef at about 18 kn true, second at about 24), points about 5° lower than the Sloop 32, and is comfortable in a seaway (less pitch than the Sloop 32 in the same sea).
- **Standard upgrades in postwar:** none.
- **Default livery** (from `palette_1950s.tres`): white topsides, varnish-brown cove line and toe rail, dark green boot stripe, cream sail cloth (#e6d9b8), forest-green sail cover. The 1950s palette is 87's palette with period colours only: whites, creams, tan bark sail cloth (#c9a36b), varnish browns, navy, dark green, barn red and a pale sea green. No neon or metallic colours.
- **Name:** default boat name `"Halcyon"` (renameable at the boatyard in the 1950s game, 90).
- **Price:** $28,000 (only matters if the 1950s game sells boats later).

### Pram dinghy (`dinghy_pram`)

- **Looks:** a 2.4 m varnished wooden pram with white inside, oars and a small chrome-and-green 3 hp outboard. On deck it sits upside down in chocks on the cabin top. During a shore trip it is shown in the water alongside (98's rules for showing the dinghy apply).
- **Fits:** the Classic 30 only (`requires` empty, no stern rail needed). Price $600.
- **Trip numbers:** `range_m` 926, `speed_kn` 3.5, `load_kg` 150, `launch_s` 120 (turning it over and putting it in the water; 98's davit dinghy is 30), `land_min_s` 300, `max_tws_kn` 20, `max_wave_m` 1.2.
- **Windage:** +0.4 m² side, +0.2 m² front, by 96's rule.

## 6. Steps

1. Data: dimensions, stations, rig, fittings, sidelight positions. 2. Hanked-on jib behaviour and caption. 3. Polar table (race harness, then smoothed, as 88). 4. Auto-sail overrides (reef points, tack timing, pointing). 5. 1950s palette and default livery. 6. Pram upgrade, mesh and `trip` data, `ShoreTrip` reading it. 7. Era file changes. 8. Races, docking, quality.

## 7. Tests

- Builds, sails, docks and anchors headless in both regions with `--era=postwar`; save round trip with this type, its livery and the pram.
- `ShoreTrip` with the pram uses its trip numbers (cargo trips at 150 kg, 120 s launch); the davit dinghy's numbers are unchanged.
- The modern era still offers no Classic 30 and no pram (`test_eras.gd` from 110 covers the catalogue rule).

## 8. Quality gates

`tools/quality.sh triangle_12_c30 triangle_18_c30 dock_smoke_c30` (run with the postwar era): races pass the same per-leg polar rules as the Sloop (within 15% of this type's polar), tack loss under 40%, no hull contact or grounding in dock_smoke; judge **Boat details** at least 3 on the race stills, and the rubric reads the boat as a varnished classic wooden sloop, not a modern yacht. Up to 5 fix rounds, then `## Blocked`. Never run `--accept`.

## 9. Out of scope

- More 1950s boats (a later ticket). Gaff rig. Sails or gear from 112. Story use of the boat's name.

## 10. Done when

- [ ] The Classic 30 is the 1950s game's starting boat and sails, races and docks to the gates above.
- [ ] The pram dinghy works for shore trips with its own numbers.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#111 Period boat: Classic 30, a 1950s wooden sloop, and its pram dinghy".
