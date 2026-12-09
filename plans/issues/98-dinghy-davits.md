# 98 Boat upgrade: dinghy on davits, going ashore from an anchorage

Milestone: M13 Boats and liveries · Status: see README

## 1. Goal

Yoeun (2026-12-09): "add a ticket for the dinghy on davits." A dinghy with a small outboard, carried on stainless davits over the stern, bought as an upgrade at the boatyard (96). It lets the player **go ashore from an anchorage or mooring** instead of taking a berth. The player can trade at a town without docking: no overnight fee, no berth to squeeze the Cruiser 40 into (89 refuses berths that are too small), and the full harbour approach is optional. The cost is game time and small loads: cargo goes ashore a dinghy load at a time.

## 2. Depends on

- 96 (Upgrade resource, `BoatUpgrades`, Boatyard Upgrades section, save), 07 (`Anchor.state` SET, dragging), 14 (skip time: `world.can_skip()`, `world.skip_to()` stepping, `Clock.skip_game_seconds`), 23, 24 (`TradeScreen.open(dock)`, market, contracts, services, `Events.charge`), 54 (`RegionData.docks`, `anchorages`), 58 (moorings), 13 (weather), 26 (audio), 30 (nav lights must keep their arcs), 68 (quality).

## 3. Files

- `data/upgrades/dinghy.tres` (`category = &"stern"`, price $3,500 on the Sloop 32, scaled per type as in 96)
- `boat/upgrades/dinghy.gd` (low-poly grey inflatable with a wooden transom and a small outboard; the davits: two curved stainless arms on the transom with falls; the dinghy hangs under them, bow to starboard)
- New `world/shore_trip.gd` (class `ShoreTrip`: can go, trip time, cargo trips, running the trip)
- `ui/trade/trade_screen.gd` (shore-trip mode: a header "Ashore at Port Calder (by dinghy)"; tab rules below)
- Pause menu (50): new item "Go ashore" next to "Skip time"
- `sim/economy/` (a per-trip cargo limit while ashore)
- Save (25): nothing new if a save is only allowed aboard (trips are atomic; see 5)
- `data/text/en.csv`, `tests/test_shore_trip.gd`

## 4. Interfaces

```gdscript
class_name ShoreTrip extends Node
func can_go() -> String          # empty, or the reason
func nearest_dock() -> DockData  # within range, or null
func trip_time_s(dock: DockData) -> float          # one way, game seconds
func start(dock: DockData) -> void                  # lower, ride off, skip the ride, open the trade screen
func cargo_trips(kg: float) -> int                  # ceil(kg / DINGHY_LOAD_KG)
```

- Tunables in `data/upgrades/dinghy.tres` or a small `ShoreTripConfig`: `range_m` 926 (0.5 nm), `speed_kn` 4, `load_kg` 250, `land_min_s` 300 (tie up and walk to the town), `max_tws_kn` 22, `max_wave_m` 1.5.

## 5. Behaviour

### Fitting and looks

- Fits the Sloop 32 and Cruiser 40 (davits need the stern rail, 96: `requires = [&"stern_rail"]`); does not fit the Day sailer 26.
- On the davits the dinghy is clear of the water at every heel the boat reaches; it adds windage (+0.6 m² side, +0.3 m² front, 96's rule) and a little mass aft (40 kg at the transom; `BoatPhysics` mass and pitch inertia only, polar change under 1%).
- The stern light (30) stays visible across its full 135° arc: the dinghy hangs above it or the light moves to the davit crossbar (the type's mount point), never hidden.
- In the dinghy's colours: the livery's sail cover colour (87) for its spray dodger strip; otherwise grey.

### Going ashore

- **Allowed** when: the dinghy is owned; the boat is anchored with the anchor SET and not dragging, or on a mooring (58); a dock with a market or services lies within `range_m` of the boat; `world.can_skip()` passes (weather, squalls, economy checks already used by skip time); true wind at the boat ≤ `max_tws_kn` and significant wave height ≤ `max_wave_m`. Otherwise the menu item is greyed with the reason: "Anchor or pick up a mooring first", "No town within reach of the dinghy", "Too rough to launch the dinghy".
- **Trip:** the davit falls lower the dinghy (4 s), it motors away toward the dock with a small wake and outboard sound (8 s, camera follows the dinghy from behind the boat), then a fade. The ride is skipped through skip time's 10-minute stepping (14): `trip_time_s` = distance / `speed_kn` + `land_min_s`. The trade screen (23) opens for that dock in shore-trip mode.
- **Ashore** (trade screen, shore-trip mode):
  - **Market:** buying and selling work, but each 250 kg (`load_kg`) of cargo moved costs one extra round trip of game time, added when the player leaves: "3 dinghy loads: 1 h 40 min". The time is shown before confirming each trade.
  - **Contracts:** pick up and deliver as normal, with the same load rule.
  - **Services:** fuel by jerry can, at most 20 L per visit; no hull repair (needs the boatyard); forecast as normal. The Boatyard tab (90) is not offered from the dinghy.
  - No overnight fee (the boat is not docked).
- **Return:** "Back to the boat" runs the return ride and the extra load trips through skip time, then a fade back to the boat with the dinghy riding up onto the davits (4 s).
- **While away** the boat stays where it is (skip time moves no boats, 14). If the weather or squall check fails during the stepping, the trip is cut short: the player is back aboard with "The wind is rising: you came back to the boat", and any trades already confirmed stand.
- A trip is atomic for saving: saving and autosave (53) happen before the trip starts and after it ends, never in the middle.
- Learn mode (57): "Go ashore" is not offered in lessons.

### Elsewhere

- At atolls (66) there is no town, so there is nothing to go ashore to in v1; the dinghy can still be lowered and raised from the Systems overlay (60) for looks while anchored (it then lies tied astern on a painter, swinging behind the boat). Raising it again before weighing anchor is required: "Bring the dinghy aboard first" when the player tries to raise the anchor or start sailing with it down.

## 6. Steps

1. Upgrade data and the dinghy and davit meshes on both boats; stern light arc check. 2. `ShoreTrip.can_go()` and the menu item with its reasons. 3. Lower, ride-off and return animations. 4. Skip-time ride and load trips. 5. Trade screen shore-trip mode. 6. Dinghy astern at atolls and the weigh-anchor check. 7. Save points. 8. Quality.

## 7. Tests

- `can_go()` gives each reason in the right state (no dinghy, not anchored, dragging, no dock in range, too windy, too rough, squall).
- Trip time for a dock 800 m away at 4 kn plus the landing time; 600 kg of cargo costs 3 loads and the matching extra time; jerry can fuel stops at 20 L; no overnight fee across a midnight during a shore trip.
- The boat's position and anchor state are unchanged after a trip; a weather check failing mid-trip brings the player back with confirmed trades kept.
- Save before and after a trip round-trips; the stern light is visible from every bearing in its arc with the dinghy fitted.
- New tests go into a shard list in `tools/check.sh`.

## 8. Quality gates

New `dinghy` scenario: stills of the Sloop 32 at anchor with the dinghy on the davits (chase from the quarter), the dinghy halfway lowered, the dinghy motoring toward Port Calder, and the trade screen in shore-trip mode. Add to `tests/quality/rubric.md` under Boat details: "(98) The dinghy reads as a small grey inflatable with an outboard, hanging level from two stainless davit arms over the stern, clear of the water; it never hides the stern light." Judge **Boat details** at least 4, **HUD** at least 4; no image check fails. Never run `--accept`.

## 9. Out of scope

- Driving the dinghy yourself, landing on beaches or motus, exploring ashore on foot (no playable character in v1).
- Using the dinghy as a life raft or for crew overboard recovery; towing the dinghy while sailing.
- The Day sailer 26 carrying a dinghy (too small for davits).

## 10. Done when

- [ ] The dinghy is bought at the Boatyard, hangs on its davits on the Sloop 32 and Cruiser 40, and is saved.
- [ ] Going ashore works from anchorages and moorings near a town, with trip times, load trips, jerry-can fuel and no overnight fee; the boat is unchanged when the player comes back.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#98 Boat upgrade: dinghy on davits, going ashore from an anchorage".
