# 96 Boat upgrades: buy deck and cockpit details at the boatyard

Milestone: M13 Boats and liveries · Status: see README

## 1. Goal

Yoeun (2026-12-09): "more detailed boats, for example bimini, teak decks, seating area in aft of boat, etc. … add this as part of upgrades you can buy for boat." Today the boat in the chase view is a plain low-poly hull; the cockpit seats, coamings and winches exist only in the close LOD (ticket 33, `boat/close_lod/cockpit_detail.gd`, within 15 m of the camera). This ticket adds an **upgrade** system: deck and cockpit details the player buys at a marina's Boatyard tab (ticket 90). Each upgrade shows on the boat in the chase view and in first person, is saved, and moves with the boat when buying another boat where it fits. This ticket is mostly about looks; a few upgrades have a small, honest effect (windage). Gear with real gameplay effects (radar, bow thruster, electric winches and the like) is ticket 97, built on this one.

## 2. Depends on

- 86 (boat types: fitting positions come from `BoatType`), 87 (livery: cushion and canvas colours use its palette), 88, 89 (each type says which upgrades fit and which come standard), 90 (Boatyard tab, prices in `data/economy.tres`), 25 (save), 33 (close LOD).

## 3. Files

- New `sim/upgrade.gd` (`class_name Upgrade`, Resource) and `data/upgrades/*.tres`, one per upgrade; `data/upgrades/index.tres` (one place maps id to file, like `BoatTypes`, ticket 86)
- New `boat/upgrades/` (one small mesh builder script per upgrade, low-poly like `boat_props.gd`, plus `boat_upgrades.gd`, class `BoatUpgrades`, Node3D child of PlayerBoat, which builds the meshes for the owned upgrades)
- `sim/boat_type.gd` and `data/boats/*.tres`: `upgrade_slots` (which upgrade ids fit), `standard_upgrades` (fitted when the boat is bought), mount points (bimini frame ends, stern rail line, stanchion bases, transom, cabin top outline)
- `boat/close_lod/cockpit_detail.gd`: the close-up seats and winches stay; skip any part an owned upgrade now draws (no doubled geometry)
- Boatyard tab (90): new "Upgrades" section with the boat preview
- `boat/boat_physics.gd`: owned upgrades add to the existing windage areas (`BoatConfig.windage_front_m2` / `windage_side_m2`, ticket 04) at run time; the `.tres` values are not changed
- Save (25): owned upgrade ids; `SAVE_VERSION` bump and regenerated fixtures if needed
- `tests/quality/rubric.md` (Boat details: one new bullet, see 8), `data/text/en.csv`, `tests/test_boat_upgrades.gd`

## 4. Interfaces

```gdscript
class_name Upgrade extends Resource
@export var id: StringName
@export var name_key: String            # UPGRADE_<ID> in en.csv
@export var desc_key: String
@export var price: int                  # dollars; scaled by BoatType.upgrade_price_scale (Day sailer 0.6, Sloop 1.0, Cruiser 1.5)
@export var category: StringName        # &"deck", &"cockpit", &"canvas", &"stern"
@export var windage_front_m2: float = 0.0   # added to BoatConfig.windage_front_m2
@export var windage_side_m2: float = 0.0    # added to BoatConfig.windage_side_m2
@export var requires: Array[StringName] = []   # e.g. cockpit_table requires teak_cockpit
@export var colour_slot: StringName = &""      # &"canvas" or &"cushion": picks a palette colour (87)
```

- `BoatUpgrades.owned: Array[StringName]`, `BoatUpgrades.has(id) -> bool`, `BoatUpgrades.fits(id, type) -> bool`, `BoatUpgrades.apply(owned, colours)` (rebuilds meshes, no physics rebuild), `to_dict()` / `from_dict()`.
- `Boatyard.can_buy_upgrade(id) -> String` (empty, or "Already fitted", "Doesn't fit this boat", "Needs <upgrade> first", "Not enough money").

## 5. Behaviour

### Upgrade catalogue (first set; prices for the Sloop 32)

| id | What the player sees | Price | Effect |
|---|---|---|---|
| `teak_deck` | Teak side decks and foredeck with thin dark seams (texture or vertex stripes, no extra geometry); the cabin top stays gelcoat with non-skid | $6,000 | none |
| `teak_cockpit` | Teak cockpit seats and sole, with the aft seat across the stern (the "seating area aft") | $2,500 | none |
| `cockpit_cushions` | Cushions on the cockpit seats in a palette colour | $600 | none; needs `teak_cockpit` or the standard seats |
| `cockpit_table` | Folding teak table on the wheel pedestal (on the tiller boat: none, it does not fit) | $900 | none |
| `bimini` | Stainless frame and canvas top over the helm, canvas in a palette colour; folds down automatically when the main is reefed twice or more and in storm weather (heavy weather, 41) | $2,800 | windage +1.2 m² front, +1.5 m² side while up |
| `dodger` | Spray hood over the companionway with clear windows | $3,200 | windage +0.8 m² front, +0.6 m² side; spray particles (27) hitting the cockpit are cut by half |
| `stern_rail` | Pushpit with a horseshoe life ring holder and a stern flag staff (the flag, 73, moves onto it) | $1,100 | none |
| `lifelines` | Stanchions and two lifelines from the bow pulpit to the stern rail | $1,800 | none; needs `stern_rail` |
| `swim_ladder` | Folding stainless ladder on the transom, down when anchored or moored, up when sailing | $450 | none |
| `cabin_trim` | Teak handrails on the cabin top, darker portlights with stainless rims, two deck hatches | $1,500 | none |
| `deck_lights` | Spreader lights that light the foredeck at night (one warm `OmniLight3D`, off by day), switched from the Systems overlay (60) on its own breaker | $700 | none |

Which upgrades fit each type: Day sailer 26: `teak_cockpit`, `cockpit_cushions`, `stern_rail`, `swim_ladder`, `teak_deck` (no bimini, dodger, table, lifelines, cabin trim, deck lights). Sloop 32 and Cruiser 40: all. **Standard:** the Cruiser 40 comes with `dodger`, `bimini`, `stern_rail`, `lifelines` and `teak_cockpit` already fitted (ticket 89 lists dodger and bimini; if 89 drew them as fixed fittings, move them to these upgrades). The Sloop 32 in a new game has `stern_rail` and `lifelines` standard.

### Buying, swapping boats, saving

- The Boatyard tab (90) gets an **Upgrades** list grouped by category: name, price, a one-line description, "Fitted" or "Standard" when owned; selecting one shows it on the turntable preview before buying. Canvas and cushion items pick their colour from the livery palette (87); changing the colour later costs the repaint price of a sail cover.
- Upgrades can be **removed** for free (no refund), so the player can strip the boat back.
- Buying another boat (90): upgrades that fit the new type move across, those that don't are sold back at 50% of their price (the trade-in line shows them), and the new type's standard upgrades are added.
- Money goes through `Events.charge`, like the boatyard. Owned upgrades and their colours are saved; an old save loads with the type's standard upgrades.

### Look and performance

- Every upgrade shows in the **chase view** (simple low-poly geometry, flat colours like the hull) and in **first person** (the close LOD may add detail: seams, cushion piping, bimini frame joints). Nothing floats or sinks into the hull on any type; parts follow the hull's sheer and the type's mount points.
- **Triangle budget:** all upgrades together on the Cruiser 40 add at most 3,000 triangles at chase distance; the F3 frame time on the Mac at High is no more than 0.3 ms worse with everything fitted.
- The bimini and dodger never cover the first-person view of the telltales and jib (ticket 33's telltale hold): in first person they fade to 15% opacity when R3 is held.
- The boom clears the bimini at all sheet angles (bimini top below the boom by at least 0.15 m; the type's boom height decides the bimini height).
- Nav lights (30) are never hidden by the bimini, dodger or stern rail from their legal arcs.
- F2 debug menu: toggle each upgrade for testing.

## 6. Steps

1. `Upgrade` resource, index, `BoatType.upgrade_slots` / `standard_upgrades` / mount points for the three types. 2. `BoatUpgrades` node and the mesh builders, one upgrade at a time, checked in the chase view and first person on all three types. 3. Windage input and the bimini fold rule. 4. Boatyard Upgrades section, preview, remove, boat swap rules. 5. Save. 6. Quality.

## 7. Tests

- Every upgrade builds on every type it fits with no errors and no parts outside the hull's bounds + 0.5 m; a non-fitting upgrade is refused with its reason; `requires` is enforced.
- Buying charges the right price per type scale; removing refunds nothing; swapping boats keeps, sells back and adds standard upgrades as in 5.
- Windage: the Sloop 32 with `bimini` and `dodger` is between 1% and 4% slower close-hauled at 12 kn (headless run, polar point), and identical with none fitted (bit-identical to main with no upgrades, as in 86).
- Save round trip keeps upgrades and colours; an old save loads with the standard set.
- New tests go into a shard list in `tools/check.sh`.

## 8. Quality gates

New `upgrades` scenario: stills of the Sloop 32 with everything fitted (chase by day from the quarter, stern close-up showing the aft seat, stern rail and ladder, first person looking aft at the cockpit, a dusk shot with the deck lights on) and the Boatyard Upgrades section. Add to `tests/quality/rubric.md` under Boat details: "(96) Fitted upgrades read clearly and sit on the boat: teak decks and cockpit look like wood, the bimini and dodger look like canvas on stainless frames, the stern rail and lifelines are thin and continuous, nothing floats, clips through the hull or blocks the nav lights." Judge **Boat details** at least 4, **HUD** at least 4 for the tab; no image check fails; `triangle_12` and `docking` unchanged with no upgrades. Never run `--accept`.

## 9. Out of scope

- Gear with gameplay effects (radar, AIS, bow thruster, electric winches, lazy jacks, solar, new sails): ticket 97.
- Walking around the deck, cabin interiors, buying upgrades anywhere but a marina, custom colours outside the palette.

## 10. Done when

- [ ] All eleven upgrades build, fit per type, show in chase and first person, and are bought, removed and saved at the Boatyard.
- [ ] Windage test passes; no-upgrade runs bit-identical to main; quality gate passes.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#96 Boat upgrades: buy deck and cockpit details at the boatyard".
