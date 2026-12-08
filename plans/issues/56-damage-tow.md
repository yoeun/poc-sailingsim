# 56 Hull damage, leaks, bilge pumps and towing

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

Hitting things has consequences without ever ending the game. A damaged hull leaks, the bilge fills, the boat gets heavy and slow, and the pumps fight back. When the player is stuck (hard aground, sinking slowly, out of fuel in a calm, or badly damaged) a tow brings the boat to the nearest harbour for a fee, skipping game time for the trip. Harbours repair the hull for money. If a hurricane catches the boat away from a dock, a harbour launch tows it in for free.

## 2. Depends on

- 19: `Grounding` (`state`, `grounded_time`), `physics.hull_damage` (0–100; also raised by 65).
- 65: hard-touch damage into `physics.hull_damage`.
- 04: `BoatPhysics` (mass, resistance, `pos`, velocities).
- 06: `Motor` (`fuel_l`).
- 03: `Wind.main` (TWS at the boat).
- 13: `Weather.hurricane_arrived` signal; `Weather.kind`.
- 50: `PauseMenu.register_item(...)`.
- 54: `RegionData.docks` (each `DockData` with berth markers), `Seabed`.
- 20: `TrackRecorder.clear()`.
- 01: `Clock.skip_game_seconds(s)`, `Clock.day_rate`, `Events`, `Game.mode`.

## 3. Files

- `boat/hull_state.gd` (class `HullState`, RefCounted): leak, bilge water, pumps, effect on physics
- `world/tow.gd` (class `Tow`, Node, child of World): offer conditions, the offer prompt, the tow itself, hurricane rescue
- `ui/tow_prompt.tscn`, `ui/tow_prompt.gd` (small modal: "Call for a tow? $34" A accept / B not now)
- `autoload/events.gd`: add `signal charge(amount: float, reason: StringName)` (the economy, ticket 24, takes the money and handles debt) and `signal towed(dock_id: StringName, cost: float, free: bool)`
- `boat/boat_physics.gd`: add `var extra_mass_kg: float = 0.0` and `var resistance_factor: float = 1.0` (used by `HullState`)
- `tests/test_hull_state.gd`, `tests/test_tow.gd`

## 4. Interfaces

```gdscript
class_name HullState extends RefCounted
const WATER_CAP_L := 2000.0
var water_l: float = 0.0
var electric_pump_on: bool = true     # the battery switch (ticket 60 drives it); true until 60 exists
var manual_pumping: bool = false      # set while the player holds the manual pump in the Systems overlay (ticket 60)
func _init(physics: BoatPhysics) -> void
func leak_rate_lps() -> float         # (damage − 20) × 0.5 when damage > 20, else 0
func speed_loss() -> float            # 0..0.40
func tick(dt: float, docked: bool) -> void
func repair_cost() -> float           # $3 per percent of damage, rounded up to whole dollars
func repair() -> void                 # damage 0, water 0
func to_dict() -> Dictionary          # water_l (damage is saved with physics)
func from_dict(d: Dictionary) -> void
```

```gdscript
class_name Tow extends Node
signal offered(reason: StringName)
func reasons() -> Array[StringName]   # current conditions that allow a tow: &"aground", &"damage", &"no_fuel_calm", &"bilge_full", &"dismasted"
func can_tow() -> bool                # reasons() not empty, Cruise mode, not docked
func nearest_dock() -> DockData       # straight-line nearest dock with a free berth (any dock in v1)
func cost_to(dock: DockData) -> float # 20 + 2 × distance_nm, rounded to whole dollars
func do_tow(free: bool = false) -> void
```

## 5. Behaviour

**Leak** (spec section 9 and I8). Damage over 20% leaks: `water_l += (damage − 20) × 0.5 × dt` litres (30% damage → 5 L/s). Hull water caps at 2,000 L; at the cap the leak stops adding and the tow is offered (reason `bilge_full`).

**Pumps.** Electric pump: 2 L/s while `electric_pump_on` (the battery switch; ticket 60 makes it switchable, Battery Off stops it). Manual pump: 1 L/s while `manual_pumping`. Water never goes below 0. While docked: the leak stops and the dock crew pumps the bilge out at 10 L/s.

**Effect on the boat.** `physics.extra_mass_kg = water_l` (1 L = 1 kg). Speed loss (I8): 2% per 100 L, at most 40%: `loss = min(0.02 × water_l / 100, 0.40)`. Apply it as `physics.resistance_factor = 1 / (1 − loss)^4.5` (`HullState.RESISTANCE_EXP`) multiplying hull friction and residuary resistance in ticket 04's force sum. (Corrected while building: the first draft said `1 / (1 − loss)²`, which lowers the steady speed by `loss` only with a constant drive; the motor's thrust falls linearly to 0 at its free speed, so the square gave only a 9 % loss for 1,000 L instead of 20 %. The exponent 4.5 meets the motoring test below.) Both are 0 / 1.0 with a dry bilge, so earlier tests are unchanged.

**Messages** (all through `tr()`):
- Damage crosses 20%: "Leaking" (warning).
- While water is rising: every 60 real s, "Bilge %d L and rising" (warning).
- Damage crosses 70%: "Taking on water fast" (alarm) and the tow offer.
- Water reaches the cap: "Bilge full" (alarm) and the tow offer.

**Tow conditions** (spec I7, approved by Yoeun): a tow is available only when at least one holds:
- `aground`: `Grounding.state == GROUNDED`.
- `damage`: hull damage over 50%.
- `no_fuel_calm`: `Motor.fuel_l == 0` and TWS at the boat under 4 kn for the last 60 real s.
- `bilge_full`: `water_l >= 2000`.
- `dismasted`: set by ticket 60's rigging failure (add the hook: `Tow.dismasted = true`).
Never in Learn mode (the Learn pause menu has no tow) and never while docked.

**Offer.** The pause menu item "Call for a tow" (registered with `PauseMenu.register_item(&"tow", "Call for a tow", 40, ...)`) is visible in Cruise, enabled when `can_tow()`, and otherwise greyed with "Only when aground, badly damaged, out of fuel in a calm, or sinking". The tow prompt also pops up by itself (once per condition episode; it can be dismissed with B and comes back only after the condition clears and returns) when: GROUNDED for 60 real s (`grounded_time >= 60`, spec section 9 and the clock table: real seconds), damage crosses 70%, the bilge reaches its cap, or `no_fuel_calm` becomes true. The prompt shows the destination dock's name and the cost: "Call for a tow to Palm Cay? $34".

**The tow** (`do_tow`):
- Pick `nearest_dock()` by straight-line distance `d` from the boat.
- Fade the screen to black over 0.5 s (the simulation pauses during the fade).
- Place the boat at the dock's first berth marker (position and heading from the marker, −Z = bow): velocities 0, heel 0, anchor UP with all rode in, engine OFF, jib furled, main down, `Grounding` reset to AFLOAT, auto-sail destination cleared. Emit `Events.docked(dock.id)`.
- Time: `Clock.skip_game_seconds((d / 2.572) × Clock.day_rate)` (5 kn; the clock table: game time moves, `sim_time` does not).
- Cost: `20 + 2 × d / 1852` dollars, rounded to whole dollars; `Events.charge(cost, &"tow")` (ticket 24 takes the money; with too little money the debt comes out of the next payment, spec section 9).
- `TrackRecorder.clear()`; `Events.towed(dock.id, cost, false)`; fade back in over 0.5 s; message "Towed to Palm Cay. $34" (info).
- Hull damage and bilge water are not changed by the tow; repairs are bought at the dock.

**Repair** (ticket 24 puts it on the dock's services screen; this ticket provides the API): `repair_cost()` = $3 per percent of damage, rounded up; `repair()` clears damage and water. Test it here through the API only.

**Hurricane rescue** (spec I9, approved): on `Weather.hurricane_arrived`, if the boat is not docked (anchored or sailing, Cruise only): `do_tow(true)`: the same tow with cost 0, no `charge`, message "A harbour launch towed you in to shelter" (info). Docked boats stay docked.

**No game over.** Nothing in this ticket ends or restarts the game.

## 6. Steps

1. `BoatPhysics` fields; `HullState` with leak, pumps, effects, messages.
2. `Tow`: conditions, pause menu item, prompt, the tow, the hurricane rescue.
3. Wire into `world.gd` (`hull_state.tick(dt, docked)` in `sim_step` after physics); save fields for ticket 25 (`to_dict`).
4. Tests.

## 7. Tests

`tests/test_hull_state.gd`:
- Damage 18% → no leak; 30% → 5.0 L/s in, with the electric pump on net 3.0 L/s; after 100 s water 300 L ± 1.
- Damage 90% with pumps off: water reaches 2,000 L and stops there; "Bilge full" fires once.
- Manual pumping alone at 25% damage (2.5 L/s in, 1 out) → net 1.5 L/s.
- Speed loss: 500 L → loss 0.10; 3,000 L requested → capped water 2,000 → loss 0.40. Steady motoring at throttle 0.66 in flat water: with 1,000 L the steady speed is 80% ± 3 percentage points of the dry speed.
- Docked: the leak stops and water drains at 10 L/s.
- Repair: 37% damage → $111; `repair()` gives 0 damage and 0 water.

`tests/test_tow.gd`:
- `can_tow()` false in open water with 10% damage; true when GROUNDED, at 51% damage, at a full bilge, and with 0 fuel and TWS 3 kn for 60 s (false after only 30 s).
- Learn mode: never offered; pause item hidden.
- Auto-offer after 60 real s GROUNDED (spec acceptance), not at 59 s.
- `do_tow` from 3,704 m (2.0 nm) from the nearest dock at `day_rate` 12: cost $24; `game_time` advances `(3704 / 2.572) × 12` = 17,281 s ± 1; `sim_time` unchanged; the boat sits at the dock's berth marker, heading as the marker, velocity 0, anchor UP; `Events.docked` and `Events.charge(24, &"tow")` emitted. At `day_rate` 24 the skip doubles.
- Hurricane arrives while anchored → free tow, no `charge`, message; while docked → nothing happens.

## 8. Quality gates

None visual. Behaviour: the triangle scenarios still pass with `HullState` active (dry bilge, no change).

## 9. Out of scope

- Money, debt and the dock services screen (repair button): 24. Systems overlay, battery switch, manual pump control, rigging failure: 60. Tow and pump sounds: 26. Docking sequences: 23. Saving `water_l`: 25 (uses `to_dict`).

## 10. Done when

- [x] Tests pass and earlier tests still pass.
- [x] In the game: hit the reef hard, see "Leaking" and the bilge messages, feel the boat slow, and call a tow from the pause menu that puts the boat at the nearest dock with the clock moved on.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#56 Hull damage, leaks, bilge pumps and towing".

## Notes from the build

- **Speed loss exponent.** `resistance_factor = 1 / (1 − loss)^4.5`, not the square (see section 5): the motor's thrust falls to 0 at its free speed, so the square only cost 9 % of steady motoring speed for 1,000 L.
- **Docked until 23.** There is no docking yet, so `Tow` holds a towed boat at its berth (position, heading, velocities pinned each `tick`) and treats it as docked (`Tow.is_docked()`, `docked_id`) until the engine starts or a sail goes up, which emits `Events.cast_off`. Ticket 23 should take over the docked state (and give `HullState.tick` its `docked` flag) and drop this hold.
- **Stowing for the tow** goes through `Motor/Anchor/BoatControls.from_dict` (engine OFF in neutral, anchor UP with no rode, main DOWN, jib furled) and `Autopilot.cancel_sequence()` + `clear_destination()`. `Grounding.reset()` was added.
- **Money.** `Events.charge(cost, &"tow")` is emitted and nothing listens yet (24 takes it). Repair is API only: `HullState.repair_cost()` / `repair()`; `World.hull_state` is the instance.
- **Save (25).** `HullState.to_dict()` saves `water_l`; damage is in `BoatPhysics.to_dict()`. `Tow.docked_id` and `Tow.dismasted` are not saved yet.
- **Hurricane rescue** is deferred to the next `Tow.tick` (so it never runs inside a skip-time fade); only with a region's docks (open water: nothing happens).
- **Heavy weather (41):** the runaway heel with bare poles beam-on in a hurricane is not touched here (no knockdown/capsize model in this ticket); it stays for 41.
- **Auto-offer prompt** (`ui/tow_prompt.tscn`) pauses the Clock and takes the MENUS context; it waits while the pause menu is open. The pause item opens the same prompt (destination and cost) rather than towing at once.
- No new sounds (tow and pump sounds are 26's, out of scope).
