# 24 Economy, markets, contracts and dock services

Milestone: M4 Cargo loop · Status: see README

## 1. Goal

Give the sailing a purpose: deliver cargo between islands for pay, trade goods between markets that produce and consume different things, and spend money on fuel, repairs, tows and dock fees. Everything is simple, readable and tunable from one data file. There is no combat and no game over; running out of money only limits buying.

## 2. Depends on

- 23: `TradeScreen.register_tab`, `DockingSequence` (docked state, `dock_id`), `Events.docked`, `Events.cast_off`.
- 54 / 66: `RegionData.docks` (`DockData.market_id`, `services`), dock positions.
- 56: `Events.charge(amount, reason)`, `HullState.repair_cost()`, `repair()`.
- 06: `Motor.fuel_l` (tank 80 L).
- 04: `BoatPhysics` (add `var cargo_mass_kg: float = 0.0`; total mass = base mass + `cargo_mass_kg` + `extra_mass_kg` (bilge water from 56)).
- 13: `Weather.forecast(from_step)` (the Services tab shows it).
- 14: sunset time for "arrive before dark" (`DayNight.sunset_game_time(day)` or the equivalent in ticket 14).
- 01: `Clock` (`game_time`, `day_rate`, `day_changed`), `Game.rng_seed`, `Events.contract_completed(id)`, `Events.message`, `tr()`.

## 3. Files

- `sim/economy/economy_config.gd` (class `EconomyConfig`, Resource), `data/economy.tres`
- `sim/economy/good.gd` (class `Good`, Resource), `data/goods/*.tres` (one per good)
- `sim/economy/market.gd` (class `Market`, RefCounted)
- `sim/economy/contract.gd` (class `Contract`, RefCounted)
- `sim/economy/economy.gd` (class `Economy`, Node, child of World; owns money, hold, markets, contracts)
- `ui/trade/market_tab.tscn/.gd`, `ui/trade/contracts_tab.tscn/.gd`, `ui/trade/services_tab.tscn/.gd`
- `data/text/en.csv` (goods names, tab text, messages)
- `tests/test_market.gd`, `tests/test_contracts.gd`, `tests/test_hold.gd`, `tests/test_services.gd`

## 4. Interfaces

```gdscript
class_name Good extends Resource
@export var id: StringName
@export var name_key: String          # tr() key, e.g. "GOOD_FRUIT"
@export var base_price: float
@export var weight_kg: float
@export var volume_m3: float
@export var spoil_game_h: float = 0.0  # 0 = never
@export var contract_only: bool = false
```

```gdscript
class_name EconomyConfig extends Resource
@export var start_money: float = 500.0
@export var hold_kg: float = 600.0
@export var hold_m3: float = 2.0
@export var produce_factor: float = 0.7
@export var consume_factor: float = 1.4
@export var price_slope: float = 0.02          # per unit away from target stock
@export var price_clamp: Vector2 = Vector2(0.5, 2.0)
@export var stock_recover_per_game_h: float = 0.10
@export var sell_spread: float = 0.85          # the market pays 85% of its current price
@export var contract_base_pay: float = 40.0
@export var contract_pay_per_nm: float = 25.0
@export var contract_value_share: float = 0.3
@export var before_dark_bonus: float = 0.3
@export var late_penalty: float = 0.5
@export var max_active_contracts: int = 3
@export var fuel_price_per_l: float = 2.0
@export var fuel_debt_limit: float = -100.0
@export var overnight_fee: float = 15.0
@export var ice_keeps_fish: int = 5            # fish units per ice unit
@export var ice_life_game_h: float = 24.0
@export var markets: Array[Dictionary] = []    # see the table in Behaviour
```

```gdscript
class_name Economy extends Node
signal money_changed(money: float)
signal hold_changed()
var money: float
var cargo: Array[Dictionary]          # lots: { "good": StringName, "qty": int, "bought_game_time": float, "fresh_h_left": float, "contract_id": StringName }
var markets: Dictionary               # market_id -> Market
var offered: Dictionary               # dock_id -> Array[Contract]
var active: Array[Contract]
func hold_used() -> Vector2           # (kg, m3)
func can_fit(good: Good, qty: int) -> bool
func buy(market_id: StringName, good_id: StringName, qty: int) -> String    # "" on success, else the reason text
func sell(market_id: StringName, good_id: StringName, qty: int) -> String
func accept(contract: Contract) -> String
func has_delivery_at(dock_id: StringName) -> bool
func charge(amount: float, reason: StringName) -> void
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void
```

```gdscript
class_name Market extends RefCounted
var id: StringName
var entries: Dictionary               # good_id -> { "role": &"produce" | &"consume", "target": int, "stock": float, "local_base": float }
func price(good_id: StringName) -> float      # what the player pays
func sell_price(good_id: StringName) -> float # what the market pays (price × sell_spread)
func tick_game_hours(h: float) -> void
```

**Coin sound (ticket 26):** every payment received emits `Events.payment(amount)` (the signal already exists); `AudioDirector` plays the coin cue on it.

## 5. Behaviour

**Goods** (`data/goods/*.tres`; spec section 19 with I7):

| id | Base $ | kg | m³ | Spoils |
| --- | --- | --- | --- | --- |
| fruit | 6 | 20 | 0.04 | 48 game h |
| fish | 10 | 15 | 0.03 | 24 game h of uncovered time (ice covers it) |
| ice | 2 | 10 | 0.02 | melts 24 game h after purchase |
| coffee | 14 | 30 | 0.05 | — |
| rum | 22 | 18 | 0.02 | — |
| timber | 4 | 40 | 0.10 | — |
| tools | 18 | 12 | 0.02 | — |
| mail | 0 | 2 | 0.005 | contracts only |

**Markets** (`economy.tres`, tropical; "P" produces at base × 0.7 with target stock seeded 20–60, "C" consumes at base × 1.4 with target stock seeded 10–40; every market sells ice at base price, target 40):

| Market (dock) | Produces | Consumes |
| --- | --- | --- |
| port_calder (cargo quay) | tools, rum, ice | fruit, fish, coffee, timber |
| palm_cay | fruit, coffee | tools, ice, rum |
| isla_verde | coffee, timber | tools, rum |
| coral_bay | fish | ice, fruit, tools |
| saltwind | rum, fruit | fish, timber |

**Prices** (spec I7): `price = local_base × (1 + 0.02 × (target − stock))`, clamped to 0.5–2.0 × `local_base`. Starting stock = target (price = local base). Buying lowers stock by 1 per unit (price rises 2% per unit); selling raises it (price falls 2%). The market pays `sell_spread` (85%) of its current price, so buying and immediately selling back always loses money. Each game hour stock moves 10% of the gap toward target (prices recover with it), applied per game minute (`stock += (target − stock) × (1 − 0.9^(minutes/60))`). A consumed good can also be bought where it is consumed (at the high price) if stock > 0; stock never goes below 0.

**Buying and selling** (Market tab): rows for each good the market lists: name, "Buy $7.20", "Sell $6.10", stock, held count; A buys 1, X sells 1, holding A or X repeats every 0.15 s. Header: money and "Hold 240 / 600 kg · 0.80 / 2.00 m³". Refusals (message, nothing changes): "Not enough money", "Not enough hold space", "Out of stock", "None aboard". With negative money nothing can be bought (spec I7).

**Hold and boat.** `cargo_mass_kg` = sum of lot weights; the boat is heavier and a little slower when loaded (mass only). Volume and weight both limit.

**Spoilage** (checked every game minute): fruit lots older than 48 game h are removed; ice lots older than 24 game h melt (removed); fish lots lose freshness only while not covered: covered fish units = 5 × ice units aboard; covering is assigned to the oldest fish first; a fish lot whose uncovered time reaches 24 h is removed. Message "Your fish spoiled (6)" (warning). Contract cargo spoils the same way; a contract whose cargo spoils fails.

**Contracts** (spec section 19 with I7):
- Offered at each dock with a market: 3–5, rolled at game midnight (at most once per game day) from `Game.rng_seed(Game.RNG_ECONOMY) + day × 100 + dock index`; also rolled on the first visit.
- Each contract: destination = another dock (not the same island); cargo = 75% a good produced here (quantity so weight is 60–300 kg, rounded to whole units) or 25% mail (5–20 units). Straight-line distance `d` (m), `nm = d / 1852`.
- Pay = `40 + 25 × nm + cargo value × 0.3`, cargo value at this market's local base price. Rounded to whole dollars.
- Deadline (game time) = `now + ((d / 2.058) × 1.5 + 600) × Clock.day_rate` (4 kn plus 50% slack; spec section 2 table; plus a fixed 10 real minutes, `contract_allowance_real_min`, Yoeun 2026-12-09, ticket 100). Shown as "Day 3, 18:00" plus the real minutes left at the current day length ("41 min").
- "Arrive before dark" (30% of contracts, only when today's sunset is at least `((d / 2.058) × 1.2 + 600) × day_rate` game seconds away; the 600 s allowance since ticket 100): deadline = today's sunset; pay × 1.3; tag "Before dark".
- Accept (A): needs fewer than 3 active ("You already have 3 contracts") and hold space ("Not enough hold space", spec I7). The shipper loads the cargo free (lots with `contract_id`). These lots can't be sold.
- Delivery: on docking at the destination dock with the cargo aboard (all units), the contract completes automatically: pay (−50% if late; more than 1 game day late it has already failed), message "Delivered mail to Palm Cay: +$124" (info), `Events.contract_completed(id)`, cargo removed.
- Failure: more than one game day past the deadline → contract fails, its cargo is forfeit (removed), message "Contract failed: coffee to Isla Verde" (warning).
- The objective pill (21) shows the nearest active contract's destination when no other destination is set (add `Economy.objective()` returning dock and deadline; 21's pill reads it).

**Money and costs.** Start $500. `charge(amount, reason)` subtracts (connected to `Events.charge` from 56): tow ($20 + $2/nm, 56 computes), repair ($3 per %, Services), fuel ($2/L), overnight fee $15 at each game midnight crossed while docked (spec I6), moorings free. Money can go negative only through charges and fuel (fuel down to −$100). A negative balance is simply paid off by the next payments (the debt comes out of the next payment, spec section 9).

**Services tab** (only the services the dock lists): Fuel: "Fill up (32 L, $64)" and "+10 L" (refused below −$100 after paying); Repair: "Repair hull (18%): $54" (calls 56's `repair()`), greyed at 0%; Forecast: the next 24 game hours from `Weather.forecast()` as 8 rows (time, weather icon text, wind kn and direction).

**Saving:** `to_dict` holds money, cargo lots with their timers, markets (stock per good), offered contracts with the day they were rolled, active contracts.

## 6. Steps

1. Goods data, `EconomyConfig`, `Market` with the price rules and tests.
2. `Economy`: money, hold, buy/sell, spoilage, `charge`.
3. Contracts: generation, accept, delivery, failure, objective.
4. Trade tabs (Market, Contracts, Services) registered in 23's screen.
5. Overnight fee, fuel, repair; save dicts; tests.

## 7. Tests

- `test_market.gd` (spec acceptance): buying 10 fruit at Palm Cay raises its price by 20% ± 1; selling 5 back lowers it 10% ± 1; buy then immediately sell 1 unit loses money; after 10 game hours the stock is within 35% of its original gap; prices never leave 0.5–2.0 × local base.
- `test_contracts.gd`: pay for 2.0 nm with mail is $90; 6 units of coffee (180 kg) from Palm Cay over 2.0 nm pays 40 + 50 + 6 × 9.80 × 0.3 = $108; deadline at `day_rate` 12 for 3,704 m is `now + 32,400 s` and at `day_rate` 24 `now + 64,800 s`; delivered on time pays the stated amount (spec acceptance); 1 game h late pays 50%; 25 game h late fails and removes the cargo; a 4th contract is refused; a contract too heavy for the remaining hold is refused with "Not enough hold space"; before-dark contracts are only offered when the timing allows.
- `test_hold.gd`: weight and volume limits; `cargo_mass_kg` updates `BoatPhysics` mass; fruit spoils at 48 h; 10 fish with 2 ice: none spoil in 24 h; 10 fish with 1 ice: 5 spoil at 24 h; ice melts at 24 h.
- `test_services.gd`: fuel fill-up cost; fuel allowed down to −$100 and refused beyond; repair at 37% costs $111; overnight fee charged once per game midnight while docked, twice across two midnights in one skip; with −$20 money buying goods is refused.
- Determinism: same seed and day → same offered contracts.

## 8. Quality gates

Render still `trade_screen` (docked at Palm Cay, Market tab with goods; Contracts tab with 4 offers): rubric "HUD" (the trade modal clears both HUD columns at 760 px, is readable at 1280 × 800, and every control has a visible focus state). Behaviour: `dock_smoke` (23) extended: accept a mail contract at Palm Cay, deliver at Port Calder, money rises by the contract's pay.

## 9. Out of scope

- Save files: 25. Forecast screen details: 40. Reputation, upgrades and progression: later (gameplay plan). Fishing as an activity: later.

## 10. Done when

- [x] Tests and the quality gate pass.
- [x] In the game: dock at Palm Cay, buy fruit, accept a contract, sail to Port Calder, get paid on docking, sell the fruit at a profit, buy fuel.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#24 Economy, markets, contracts and dock services".

## Notes (build, 2026-12-08)

- **Where things live.** `World` owns `Economy` (child "Economy", also `Economy.main`; not an autoload, so 23's `MarinaGate.default_choice()` now reads `Economy.main`). `World.sim_step` calls `economy.tick()` right after `Clock.advance`, and `skip_to` after every 10-minute step: `tick()` catches up with `Clock.game_time` (midnights first, then whole game minutes), so a tow's skip or any other clock jump is handled too. Extra files: `ui/trade/trade_page.gd` (`TradePage`, the tabs' base: buttons in the `MenuItem` style with its focus ring, status line, hold-to-repeat), `ui/trade/trade_tabs.gd` (`TradeTabs.register()`, called by World).
- **Data split (with 43).** `data/economy.tres` holds every tunable and the goods list (`goods: Array[Good]`, explicit so exports need no folder scan). A region's markets live in its own file: `RegionData.economy` is an `EconomyConfig` sub-resource of which only `markets` is read (`[{id, produces, consumes}]`); `Economy.market_defs_for(region)` falls back to the global file's (empty) list. Added fields beyond section 4: `Good.needs_ice`; `EconomyConfig` `produce_target`, `consume_target`, `ice_target`, `before_dark_chance`, `before_dark_slack`, `fail_after_game_h`, `offers`, `mail_chance`, `contract_kg`, `mail_units`, `contract_speed_kn`, `contract_slack`, `fuel_step_l`, `repeat_s`, `repeat_delay_s`.
- **Northern Sound** (44's plan): goods salmon, lumber, oysters (`data/goods/`; salmon and oysters need ice like fish) and markets harlow (tools, ice / salmon, oysters, lumber), cedar (lumber / tools, coffee), otter (oysters / tools, rum), ice_bay (salmon / tools, coffee, rum). Cedar's and Otter's consumed goods were not specified: chosen here.
- **Ice.** A market that lists ice as produced or consumed prices it by that role (Port Calder produces it, Palm Cay and Coral Bay consume it); every other market sells it at base price with target 40 (role `stock`). Ice melts after `ice_life_game_h`; iced goods are covered oldest first, a partly covered lot is split (and joined again when the parts age alike).
- **Contracts.** Offers are rolled lazily, on the first look at a dock each game day (`offers_at`), from `Game.rng_seed(Game.RNG_MARKET) + day × 100 + dock index` (Game has `RNG_MARKET`, not `RNG_ECONOMY`); the result is the same as a midnight roll. Destinations: docks with the `cargo` service on another island. Market targets are seeded from `RNG_MARKET` too. The deadline counts from accepting (`allowed_game_s` = trip at 4 kn × 1.5 × `day_rate` at roll time); a before-dark offer is rolled only when today's sunset is far enough away and is hidden again once it no longer is. Contract goods exclude ice. Delivery needs the destination dock itself (Port Calder: the cargo quay; the marina gate picks it by default while a contract ends there).
- **Tabs.** `TradeScreen` now leaves out a page whose `applies_to(dock)` is false: Market only at market docks, Contracts at market docks (or anywhere while contracts are active), Services everywhere, because the forecast (the harbour office's board) shows at every dock; Fuel and Repair rows only where the dock lists them (Port Calder's fuel dock). The header money follows `Economy.money_changed` (`TradeScreen.refresh_header()`). X on a market row is `reef_in` (X / R).
- **Money.** Overnight fee only while DOCKED (moorings are free); fuel is charged in whole dollars (`ceil(L × $2)`); repair is a charge and may go into debt like a tow; buying is refused with money below 0 or below the price.
- **Objective pill.** With no destination set it shows the nearest active contract's destination dock, the distance and "due Day 2, 18:00". The compass marker and course line still follow only a set destination.
- **Skip time** stops when an active contract falls due within the hour (`Economy.skip_check`).
- **For 25 (save):** `Economy.to_dict()/from_dict()` (money, lots with their freshness, market stock and targets, offered contracts with the day rolled, active contracts, the tick's catch-up state); `BoatPhysics.cargo_mass_kg` is in its save floats. `from_dict` must run after `setup()` (markets come from the region). **For 51 (main menu):** a new game gets `start_money` from `data/economy.tres` when World creates the Economy; nothing to set. **For 40 (forecasts):** the Services tab lists `Weather.main.plan.forecast(0)` (8 rows: time, the kind's label, the kind's `wind_kn` and the step's `wind_from_deg`); 40 can replace `ServicesTab._fill_forecast`.
- **Quality.** `trade_screen` (new render scenario, stills market_tab, contracts_tab with 4 offers, services_tab): HUD 4 (the judge's remarks are about the HUD behind the modal: a half-hidden "Main down" event pill and the depth chart's labels). `dock_smoke` now accepts a mail contract at Palm Cay (an offer to Port Calder's cargo quay, else one made the same way) and checks the delivery: targets `contract_delivered` and `contract_pay_gap` (money rise vs the pay due). **Finding:** auto-sail took 2,745 s from Palm Cay's berth to Port Calder's cargo quay (the motor-out, a downwind run with many gybes, then a beat to the marina's west-facing gate and the 3 kn basin), while 4 kn × 1.5 on the 3.4 km straight line allows 2,464 s: the contract arrived 281 real s late and paid half. The gate therefore checks the pay *due* (full, or half when late) and reports `contract_late_real_s`; whether contract deadlines should allow for the route (e.g. measure to the marina entrance plus a beat, or more slack) is a design call for Yoeun. The in-game check was done headlessly: dock_smoke (dock, accept, sail, get paid) and test_services (buy fruit and fuel through the tabs); Port Calder consumes the fruit Palm Cay produces (1.4 × vs 0.7 × base), so selling it there is a profit.
- **Baselines.** `trade_screen` is new and dock_smoke has new metrics, so neither has a baseline for them: Yoeun can run `tools/quality.sh dock_smoke trade_screen --accept`.

## Decision (Yoeun, 2026-12-08)

Contract deadlines stay as built (straight line at 4 kn + 50%); no route or upwind allowance.

**Yoeun 2026-12-09 (ticket 100, closer islands):** this changes. Every contract gets a fixed allowance of 10 real minutes on top of its deadline (`EconomyConfig.contract_allowance_real_min`, 10.0 in `data/economy.tres`), multiplied by the day rate at roll time like the distance part: allowed game time = `(d / 2.058 × 1.5 + 600) × day_rate`. The before-dark test adds the same allowance. Pay is unchanged.
