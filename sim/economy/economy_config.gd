class_name EconomyConfig
extends Resource
## Economy tunables (#56): data/economy.tres. A region's markets live in its own region
## file (RegionData.economy, an EconomyConfig of which only `markets` is read); the global file
## holds every other number and the goods list.
##
## markets: [{ "id": &"palm_cay", "produces": ["fruit", "coffee"], "consumes": ["tools"] }].
## A produced good sells at base × produce_factor with a target stock seeded in produce_target,
## a consumed one at base × consume_factor with a target in consume_target; a market that lists
## neither still sells ice at its base price with target stock ice_target.

@export var start_money: float = 500.0
@export var hold_kg: float = 600.0
@export var hold_m3: float = 2.0
@export var produce_factor: float = 0.7
@export var consume_factor: float = 1.4
@export var produce_target: Vector2i = Vector2i(20, 60)
@export var consume_target: Vector2i = Vector2i(10, 40)
@export var ice_target: int = 40
@export var price_slope: float = 0.02  # per unit away from target stock
@export var price_clamp: Vector2 = Vector2(0.5, 2.0)
@export var stock_recover_per_game_h: float = 0.10
@export var sell_spread: float = 0.85  # the market pays 85% of its current price
@export var contract_base_pay: float = 40.0
@export var contract_pay_per_nm: float = 25.0
@export var contract_value_share: float = 0.3
@export var before_dark_bonus: float = 0.3
@export var before_dark_chance: float = 0.3
@export var before_dark_slack: float = 1.2  # before dark only when sunset is this × the trip away
@export var late_penalty: float = 0.5
@export var fail_after_game_h: float = 24.0  # this long past the deadline a contract fails
@export var max_active_contracts: int = 3
@export var offers: Vector2i = Vector2i(3, 5)  # offers per market dock and game day
@export var mail_chance: float = 0.25
@export var contract_kg: Vector2 = Vector2(60.0, 300.0)  # cargo weight of a goods contract
@export var mail_units: Vector2i = Vector2i(5, 20)
@export var contract_speed_kn: float = 4.0  # deadline: the trip at this speed ...
@export var contract_slack: float = 1.5  # ... times this
## Issue #114 (Yoeun 2026-12-09): a fixed allowance on top of every deadline, in real minutes
## (times the day rate at roll time, like the distance part): the motor out, the beat to a gate.
@export var contract_allowance_real_min: float = 10.0
@export var fuel_price_per_l: float = 2.0
@export var fuel_step_l: float = 10.0
@export var fuel_debt_limit: float = -100.0
@export var overnight_fee: float = 15.0
@export var ice_keeps_fish: int = 5  # fish units per ice unit
@export var ice_life_game_h: float = 48.0  # #16: was 24 at day rate 12
@export var repeat_s: float = 0.15  # holding A or X in the market repeats
@export var repeat_delay_s: float = 0.4
## Issue #9, the boatyard (Yoeun 2026-12-08): the trade-in of the current boat is this share of its
## price (minus the hull repair cost), repaint is priced per item changed, a new name costs
## rename_price.
@export var trade_in_share: float = 0.7
@export var repaint_hull_price: float = 1200.0
@export var repaint_stripe_price: float = 300.0  # each of the boot stripe, sheer stripe, cove line
@export var repaint_sails_price: float = 800.0
@export var repaint_cover_price: float = 200.0
@export var rename_price: float = 50.0
@export var goods: Array[Good] = []
@export var markets: Array[Dictionary] = []
