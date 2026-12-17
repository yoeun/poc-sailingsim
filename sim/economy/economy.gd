class_name Economy
extends Node
## Money, the hold, the markets and the contracts (#56; a child of World, also
## Economy.main). Tunables and goods: data/economy.tres; the region's markets: its region file
## (RegionData.economy). World calls tick() after every clock change (each sim step and each
## skip step): markets drift back to their targets, cargo spoils (per game minute), contracts fail
## a day after their deadline and the overnight dock fee is charged at each game midnight crossed
## while docked. Docking at a contract's destination with its cargo aboard delivers it
## (Events.docked). Events.charge (tows, #81) takes money; payments emit Events.payment.

signal money_changed(money: float)
signal hold_changed
signal contracts_changed

const CONFIG_PATH := "res://data/economy.tres"
const ICE: StringName = &"ice"
const MAIL: StringName = &"mail"
const KN: float = 0.514444
const NM: float = 1852.0
const DAY_S: float = 86400.0
const MINUTE_S: float = 60.0
const EPS: float = 1e-6

static var main: Economy

var cfg: EconomyConfig
var money: float = 0.0
## Lots: { "good": StringName, "qty": int, "bought_game_time": float, "fresh_h_left": float,
## "contract_id": StringName } (fresh_h_left: game hours left before it spoils; INF = never).
var cargo: Array[Dictionary] = []
var markets: Dictionary = {}  # market_id -> Market
var offered: Dictionary = {}  # dock_id -> Array[Contract]
var active: Array[Contract] = []
var goods: Dictionary = {}  # good_id -> Good
var docks: Array[DockData] = []
## Set by World (null in unit tests that do not need them).
var physics: BoatPhysics
var motor: Motor
var hull: HullState
var docking: DockingSequence
var emergencies: Emergencies  # #86: breakdown repairs (World sets it)

var _last_t: float = -1.0
var _last_day: int = 0
var _acc_s: float = 0.0
var _offers_day: Dictionary = {}  # dock_id -> game day its offers were rolled


func _init() -> void:
	cfg = load(CONFIG_PATH) as EconomyConfig
	money = cfg.start_money
	for g: Good in cfg.goods:
		goods[g.id] = g


func _enter_tree() -> void:
	main = self
	if not Events.charge.is_connected(charge):
		Events.charge.connect(charge)
	if not Events.docked.is_connected(_on_docked):
		Events.docked.connect(_on_docked)


func _exit_tree() -> void:
	if main == self:
		main = null
	if Events.charge.is_connected(charge):
		Events.charge.disconnect(charge)
	if Events.docked.is_connected(_on_docked):
		Events.docked.disconnect(_on_docked)


## Markets from `market_defs` (the region's), seeded from the game seed; the docks for contracts.
func setup(dock_list: Array[DockData], market_defs: Array[Dictionary]) -> void:
	docks = dock_list
	markets.clear()
	for i: int in market_defs.size():
		var m := Market.create(market_defs[i], goods, cfg, Game.rng_seed(Game.RNG_MARKET) * 31 + i)
		markets[m.id] = m
	_last_t = Clock.game_time
	_last_day = Clock.day()


## The markets of a region: its EconomyConfig's `markets`, else the global file's.
static func market_defs_for(region: RegionData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ec := region.economy as EconomyConfig if region != null else null
	if ec == null:
		ec = load(CONFIG_PATH) as EconomyConfig
	out.assign(ec.markets)
	return out


func good(id: StringName) -> Good:
	return goods.get(id) as Good


func dock(id: StringName) -> DockData:
	for d: DockData in docks:
		if d.id == id:
			return d
	return null


func market_for_dock(d: DockData) -> Market:
	if d == null or d.market_id == &"":
		return null
	return markets.get(d.market_id) as Market


# --- hold ---


## (kg, m³) aboard, contract cargo included.
func hold_used() -> Vector2:
	var out := Vector2.ZERO
	for lot: Dictionary in cargo:
		var g: Good = good(lot["good"])
		if g != null:
			out += Vector2(g.weight_kg, g.volume_m3) * int(lot["qty"])
	return out


## The hold's room (kg, m³) (issue #8): the boat type's cargo_capacity_kg and _m3, else the
## economy config's (the Sloop 32's, and what the type 0 means).
func hold_capacity() -> Vector2:
	var t: BoatType = physics.boat_type if physics != null else null
	var out := Vector2(cfg.hold_kg, cfg.hold_m3)
	if t != null:
		if t.cargo_capacity_kg > 0.0:
			out.x = t.cargo_capacity_kg
		if t.cargo_capacity_m3 > 0.0:
			out.y = t.cargo_capacity_m3
	return out


func can_fit(g: Good, qty: int) -> bool:
	var u: Vector2 = hold_used()
	var cap: Vector2 = hold_capacity()
	return u.x + g.weight_kg * qty <= cap.x + EPS and u.y + g.volume_m3 * qty <= cap.y + EPS


## Units of a good aboard that are the player's own (not contract cargo).
func held(good_id: StringName) -> int:
	var n: int = 0
	for lot: Dictionary in cargo:
		if lot["good"] == good_id and lot["contract_id"] == &"":
			n += int(lot["qty"])
	return n


func units_aboard(good_id: StringName) -> int:
	var n: int = 0
	for lot: Dictionary in cargo:
		if lot["good"] == good_id:
			n += int(lot["qty"])
	return n


func contract_units(contract_id: StringName) -> int:
	var n: int = 0
	for lot: Dictionary in cargo:
		if lot["contract_id"] == contract_id:
			n += int(lot["qty"])
	return n


func add_lot(good_id: StringName, qty: int, contract_id: StringName = &"") -> void:
	var g: Good = good(good_id)
	if g == null or qty <= 0:
		return
	var life: float = cfg.ice_life_game_h if good_id == ICE else g.spoil_game_h
	var fresh: float = life if life > 0.0 else INF
	for lot: Dictionary in cargo:
		if (
			lot["good"] == good_id
			and lot["contract_id"] == contract_id
			and is_equal_approx(float(lot["fresh_h_left"]), fresh)
		):
			lot["qty"] = int(lot["qty"]) + qty
			_hold_changed()
			return
	(
		cargo
		. append(
			{
				"good": good_id,
				"qty": qty,
				"bought_game_time": Clock.game_time,
				"fresh_h_left": fresh,
				"contract_id": contract_id,
			}
		)
	)
	_hold_changed()


## Removes up to n of the player's own units of a good, oldest lots first; returns how many.
func _remove_own(good_id: StringName, n: int) -> int:
	var left: int = n
	for i: int in cargo.size():
		var lot: Dictionary = cargo[i]
		if left <= 0:
			break
		if lot["good"] != good_id or lot["contract_id"] != &"":
			continue
		var k: int = mini(left, int(lot["qty"]))
		lot["qty"] = int(lot["qty"]) - k
		left -= k
	_drop_empty()
	_hold_changed()
	return n - left


func _remove_contract_lots(contract_id: StringName) -> void:
	for i: int in range(cargo.size() - 1, -1, -1):
		if cargo[i]["contract_id"] == contract_id:
			cargo.remove_at(i)
	_hold_changed()


func _drop_empty() -> void:
	for i: int in range(cargo.size() - 1, -1, -1):
		if int(cargo[i]["qty"]) <= 0:
			cargo.remove_at(i)


func _hold_changed() -> void:
	if physics != null:
		physics.cargo_mass_kg = hold_used().x
	hold_changed.emit()


# --- trading ---


## Buys qty units, one at a time at the price of each; "" on success, else the reason.
func buy(market_id: StringName, good_id: StringName, qty: int = 1) -> String:
	var m: Market = markets.get(market_id) as Market
	var g: Good = good(good_id)
	if m == null or g == null or not m.has_good(good_id) or g.contract_only:
		return tr("ECON_NOT_TRADED")
	for i: int in qty:
		var p: float = m.price(good_id)
		if money < 0.0 or money < p - EPS:
			return tr("ECON_NO_MONEY")
		if m.stock(good_id) < 1.0 - EPS:
			return tr("ECON_OUT_OF_STOCK")
		if not can_fit(g, 1):
			return tr("ECON_NO_SPACE")
		m.take(good_id, 1.0)
		_set_money(money - p)
		add_lot(good_id, 1)
	return ""


## Sells qty of the player's own units (oldest first), each at the market's price then.
func sell(market_id: StringName, good_id: StringName, qty: int = 1) -> String:
	var m: Market = markets.get(market_id) as Market
	if m == null or not m.has_good(good_id):
		return tr("ECON_NOT_TRADED")
	var total: float = 0.0
	var reason: String = ""
	for i: int in qty:
		if held(good_id) <= 0:
			reason = tr("ECON_NONE_ABOARD")
			break
		total += m.sell_price(good_id)
		m.put(good_id, 1.0)
		_remove_own(good_id, 1)
	if total > 0.0:
		receive(total)
	return reason


## Money in (sales, deliveries): a debt is simply paid off first. Emits Events.payment.
func receive(amount: float) -> void:
	_set_money(money + amount)
	Events.payment.emit(amount)


## Money out (tows, repairs, fuel, dock fees); may go negative.
func charge(amount: float, _reason: StringName = &"") -> void:
	_set_money(money - amount)


func _set_money(v: float) -> void:
	money = v
	money_changed.emit(money)


## "$1,240" (whole dollars; "−$20" in debt).
static func money_text(v: float) -> String:
	var n: int = roundi(absf(v))
	var s: String = str(n)
	var out: String = ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("−$" if v < -0.5 else "$") + s + out


## "$7.20".
static func price_text(v: float) -> String:
	return "$%.2f" % v


# --- services ---


## Litres the tank takes.
func fuel_room_l() -> float:
	if motor == null:
		return 0.0
	return maxf(0.0, motor.cfg.tank_l - motor.fuel_l)


## Buys up to `litres` (fill up: fuel_room_l()); allowed down to fuel_debt_limit after paying.
func buy_fuel(litres: float) -> String:
	var l: float = minf(litres, fuel_room_l())
	if l <= 0.01:
		return tr("ECON_TANK_FULL")
	var cost: float = ceilf(l * cfg.fuel_price_per_l - EPS)
	if money - cost < cfg.fuel_debt_limit - EPS:
		return tr("ECON_NO_MONEY")
	charge(cost, &"fuel")
	motor.fuel_l = minf(motor.cfg.tank_l, motor.fuel_l + l)
	return ""


func repair_hull() -> String:
	if hull == null or hull.repair_cost() <= 0.0:
		return tr("ECON_NO_DAMAGE")
	charge(hull.repair_cost(), &"repair")
	hull.repair()
	return ""


## Issue #86: fixes every breakdown for the sum of their repair costs (through Events.charge).
func repair_breakdowns() -> String:
	if emergencies == null or emergencies.repair_cost() <= 0:
		return tr("ECON_NOTHING_BROKEN")
	Events.charge.emit(float(emergencies.repair_cost()), &"breakdown_repair")
	emergencies.repair_all()
	return ""


# --- contracts ---


## Today's offers at a market dock (rolled on the first look each game day); before-dark offers
## whose timing no longer works are left out.
func offers_at(dock_id: StringName) -> Array[Contract]:
	var day: int = Clock.day()
	if int(_offers_day.get(dock_id, -1)) != day:
		offered[dock_id] = roll_offers(dock_id, day)
		_offers_day[dock_id] = day
	var out: Array[Contract] = []
	for c: Contract in offered.get(dock_id, []):
		if not c.before_dark or _before_dark_ok(c.distance_m, c.sunset_game_time):
			out.append(c)
	return out


## The offers of `dock_id` for game `day`: the same seed and day give the same offers.
func roll_offers(dock_id: StringName, day: int) -> Array[Contract]:
	var out: Array[Contract] = []
	var from: DockData = dock(dock_id)
	var m: Market = market_for_dock(from)
	if from == null or m == null:
		return out
	var dests: Array[DockData] = []
	for d: DockData in docks:
		if d.island_id != from.island_id and d.services.has("cargo"):
			dests.append(d)
	if dests.is_empty():
		return out
	var produced: Array[StringName] = []
	for gid: StringName in m.good_ids():
		var g: Good = good(gid)
		if m.role(gid) == Market.PRODUCE and gid != ICE and g != null and not g.contract_only:
			produced.append(gid)
	var rng := RandomNumberGenerator.new()
	rng.seed = Game.rng_seed(Game.RNG_MARKET) + day * 100 + docks.find(from)
	var sunset: float = sunset_game_time(day)
	for k: int in rng.randi_range(cfg.offers.x, cfg.offers.y):
		var to: DockData = dests[rng.randi() % dests.size()]
		var mail: bool = rng.randf() < cfg.mail_chance or produced.is_empty()
		var gid: StringName = MAIL if mail else produced[rng.randi() % produced.size()]
		var qty: int
		if mail:
			qty = rng.randi_range(cfg.mail_units.x, cfg.mail_units.y)
		else:
			var kg: float = rng.randf_range(cfg.contract_kg.x, cfg.contract_kg.y)
			qty = maxi(1, roundi(kg / good(gid).weight_kg))
		var dark_roll: bool = rng.randf() < cfg.before_dark_chance
		var c: Contract = make_contract(from, to, gid, qty, m)
		c.id = StringName("c%d_%s_%d" % [day, dock_id, k])
		c.day_rolled = day
		if dark_roll and _before_dark_ok(c.distance_m, sunset):
			c.before_dark = true
			c.sunset_game_time = sunset
			c.pay = roundf(c.pay * (1.0 + cfg.before_dark_bonus))
		out.append(c)
	return out


## A contract's pay and time allowed: pay = base + per_nm × nm + value_share × cargo value at
## the origin market's local base price (whole dollars); time = the trip at contract_speed_kn
## × contract_slack plus contract_allowance_real_min (#114), in game seconds at the current
## day length.
func make_contract(
	from: DockData, to: DockData, good_id: StringName, qty: int, m: Market
) -> Contract:
	var c := Contract.new()
	c.from_dock = from.id
	c.to_dock = to.id
	c.good = good_id
	c.qty = qty
	c.distance_m = from.position.distance_to(to.position)
	var base: float = m.local_base(good_id) if m != null and m.has_good(good_id) else 0.0
	c.pay = contract_pay(c.distance_m, base * qty)
	c.allowed_game_s = trip_game_s(c.distance_m) * cfg.contract_slack + allowance_game_s()
	return c


func contract_pay(distance_m: float, cargo_value: float) -> float:
	return roundf(
		(
			cfg.contract_base_pay
			+ cfg.contract_pay_per_nm * distance_m / NM
			+ cfg.contract_value_share * cargo_value
		)
	)


## Game seconds for a trip of d metres at contract_speed_kn.
func trip_game_s(d: float) -> float:
	return d / (cfg.contract_speed_kn * KN) * Clock.day_rate


## Issue #114: the fixed deadline allowance in game seconds at the current day length.
func allowance_game_s() -> float:
	return cfg.contract_allowance_real_min * 60.0 * Clock.day_rate


static func sunset_game_time(day: int) -> float:
	return float(day - 1) * DAY_S + SunCalc.event_hour(day, &"sunset") * 3600.0


func _before_dark_ok(distance_m: float, sunset: float) -> bool:
	return (
		sunset - Clock.game_time
		>= trip_game_s(distance_m) * cfg.before_dark_slack + allowance_game_s()
	)


## Accepts an offer: the shipper loads its cargo free. "" on success, else the reason.
func accept(contract: Contract) -> String:
	if active.size() >= cfg.max_active_contracts:
		return tr("ECON_MAX_CONTRACTS") % cfg.max_active_contracts
	var g: Good = good(contract.good)
	if g == null or not can_fit(g, contract.qty):
		return tr("ECON_NO_SPACE")
	contract.deadline = contract.deadline_if_accepted(Clock.game_time)
	for k: Variant in offered:
		(offered[k] as Array).erase(contract)
	active.append(contract)
	add_lot(contract.good, contract.qty, contract.id)
	contracts_changed.emit()
	return ""


func has_delivery_at(dock_id: StringName) -> bool:
	for c: Contract in active:
		if c.to_dock == dock_id:
			return true
	return false


## The nearest active contract's destination: { "dock_id", "deadline", "position" }; {} none.
func objective() -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	var here: Vector2 = physics.pos if physics != null else Vector2.ZERO
	for c: Contract in active:
		var d: DockData = dock(c.to_dock)
		if d == null:
			continue
		var p: Vector2 = FullChart.dock_target(d.id, d.position)
		var dist: float = here.distance_to(p)
		if dist < best_d:
			best_d = dist
			best = {"dock_id": d.id, "deadline": c.deadline, "position": p}
	return best


## "Day 3, 18:00".
static func deadline_text(t: float) -> String:
	var day: int = int(t / DAY_S) + 1
	var mins: int = int(fmod(t, DAY_S) / 60.0)
	return TranslationServer.translate("ECON_DUE") % [day, mins / 60, mins % 60]


## Real minutes until game time t at the current day length ("41 min"); "late" when past.
static func real_minutes_text(t: float) -> String:
	var left: float = t - Clock.game_time
	if left < 0.0:
		return TranslationServer.translate("ECON_LATE")
	var mins: int = ceili(left / maxf(Clock.day_rate, EPS) / 60.0 / float(Clock.steps_per_frame()))
	return TranslationServer.translate("OBJ_ETA_MIN") % mins


func _on_docked(dock_id: StringName) -> void:
	for c: Contract in active.duplicate():
		if c.to_dock == dock_id and contract_units(c.id) >= c.qty:
			_deliver(c)


func _deliver(c: Contract) -> void:
	var now: float = Clock.game_time
	if now > c.deadline + cfg.fail_after_game_h * 3600.0:
		_fail(c)
		return
	var late: bool = now > c.deadline
	var amount: float = roundf(c.pay * (1.0 - cfg.late_penalty)) if late else c.pay
	_remove_contract_lots(c.id)
	active.erase(c)
	receive(amount)
	var key: String = "ECON_DELIVERED_LATE" if late else "ECON_DELIVERED"
	Events.message.emit(
		tr(key) % [_good_name(c.good), NavUtil.place_name(&"dock", c.to_dock), roundi(amount)],
		&"info"
	)
	Events.contract_completed.emit(c.id)
	contracts_changed.emit()


func _fail(c: Contract) -> void:
	_remove_contract_lots(c.id)
	active.erase(c)
	Events.message.emit(
		tr("ECON_FAILED") % [_good_name(c.good), NavUtil.place_name(&"dock", c.to_dock)], &"warning"
	)
	contracts_changed.emit()


func _good_name(id: StringName) -> String:
	var g: Good = good(id)
	return tr(g.name_key).to_lower() if g != null else String(id)


## Skip time stop check (#46): an active contract due within the next game hour.
func skip_check() -> String:
	for c: Contract in active:
		var left: float = c.deadline - Clock.game_time
		if left > 0.0 and left <= 3600.0:
			return tr("ECON_DUE_SOON")
	return ""


# --- time ---


## Catches up with Clock.game_time: midnights (overnight fee), then whole game minutes (markets,
## spoilage, failed contracts).
func tick() -> void:
	var now: float = Clock.game_time
	if _last_t < 0.0 or now < _last_t:
		_last_t = now
		_last_day = Clock.day()
		return
	var day: int = Clock.day()
	while _last_day < day:
		_last_day += 1
		_midnight()
	# Snapped to the microsecond: float noise in game_time otherwise leaves values such as
	# 5.2e-09 that do not survive the JSON round trip of a save bit for bit.
	_acc_s = snappedf(_acc_s + now - _last_t, 1e-6)
	_last_t = now
	if _acc_s >= MINUTE_S:
		var mins: int = int(_acc_s / MINUTE_S)
		_acc_s -= mins * MINUTE_S
		_minutes(mins)


func _midnight() -> void:
	if docking != null and docking.state == DockingSequence.State.DOCKED:
		charge(cfg.overnight_fee, &"overnight")
		Events.message.emit(tr("ECON_OVERNIGHT") % roundi(cfg.overnight_fee), &"info")


func _minutes(mins: int) -> void:
	for m: Market in markets.values():
		m.tick_game_hours(mins / 60.0)
	if _has_perishables():
		var spoiled: Dictionary = {}
		for i: int in mins:
			_spoil_minute(spoiled)
		_report_spoiled(spoiled)
	for c: Contract in active.duplicate():
		if Clock.game_time > c.deadline + cfg.fail_after_game_h * 3600.0:
			_fail(c)


func _has_perishables() -> bool:
	for lot: Dictionary in cargo:
		if float(lot["fresh_h_left"]) < INF:
			return true
	return false


## One game minute of spoilage. Ice covers ice_keeps_fish units of iced goods per unit, oldest
## first (a lot only partly covered is split); covered units do not age. `spoiled`: good -> units.
func _spoil_minute(spoiled: Dictionary) -> void:
	var cover: int = cfg.ice_keeps_fish * units_aboard(ICE)
	var iced: Array[Dictionary] = []
	for lot: Dictionary in cargo:
		var g: Good = good(lot["good"])
		if g != null and g.needs_ice:
			iced.append(lot)
	iced.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["bought_game_time"]) < float(b["bought_game_time"])
	)
	var any_uncovered: bool = false
	for lot: Dictionary in iced:
		var q: int = int(lot["qty"])
		lot["uncovered"] = false
		if cover >= q:
			cover -= q
			continue
		any_uncovered = true
		if cover > 0:
			var rest: Dictionary = lot.duplicate()
			rest["qty"] = q - cover
			rest["uncovered"] = true
			lot["qty"] = cover
			cargo.append(rest)
			cover = 0
		else:
			lot["uncovered"] = true
	var step: float = MINUTE_S / 3600.0
	var failed: Array[StringName] = []
	for i: int in range(cargo.size() - 1, -1, -1):
		var lot: Dictionary = cargo[i]
		var fresh: float = float(lot["fresh_h_left"])
		if fresh == INF:
			continue
		var g: Good = good(lot["good"])
		if g.needs_ice and not bool(lot.get("uncovered", false)):
			continue
		fresh -= step
		lot["fresh_h_left"] = fresh
		if fresh <= EPS:
			spoiled[lot["good"]] = int(spoiled.get(lot["good"], 0)) + int(lot["qty"])
			if lot["contract_id"] != &"" and not failed.has(lot["contract_id"]):
				failed.append(lot["contract_id"])
			cargo.remove_at(i)
	_merge_lots()
	if not spoiled.is_empty() or any_uncovered:
		_hold_changed()
	for cid: StringName in failed:
		for c: Contract in active.duplicate():
			if c.id == cid:
				_fail(c)


## Joins lots split by the ice cover again once they age alike.
func _merge_lots() -> void:
	for i: int in range(cargo.size() - 1, 0, -1):
		var a: Dictionary = cargo[i]
		for j: int in i:
			var b: Dictionary = cargo[j]
			if (
				a["good"] == b["good"]
				and a["contract_id"] == b["contract_id"]
				and is_equal_approx(float(a["fresh_h_left"]), float(b["fresh_h_left"]))
			):
				b["qty"] = int(b["qty"]) + int(a["qty"])
				b["bought_game_time"] = minf(
					float(a["bought_game_time"]), float(b["bought_game_time"])
				)
				cargo.remove_at(i)
				break


func _report_spoiled(spoiled: Dictionary) -> void:
	for gid: Variant in spoiled:
		var n: int = int(spoiled[gid])
		if gid == ICE:
			Events.message.emit(tr("ECON_MELTED") % n, &"info")
		else:
			Events.message.emit(tr("ECON_SPOILED") % [_good_name(gid), n], &"warning")


# --- saving (#57) ---


## Issue #16: a save made at another day rate holds game-time windows computed at that rate;
## k = current / saved rate stretches what is left of each (an active contract's deadline still
## ahead, unless it is a before-dark one; each offer's allowance; each lot's freshness) so the
## real time left stays the same.
func rescale_windows(k: float) -> void:
	if is_equal_approx(k, 1.0):
		return
	var now: float = Clock.game_time
	for c: Contract in active:
		if c.deadline > now and not c.before_dark:
			c.deadline = now + (c.deadline - now) * k
	for id: Variant in offered:
		for c: Contract in offered[id]:
			c.allowed_game_s *= k
	for lot: Dictionary in cargo:
		var fresh: float = float(lot["fresh_h_left"])
		if fresh < INF:
			lot["fresh_h_left"] = fresh * k


func to_dict() -> Dictionary:
	var lots: Array = []
	for lot: Dictionary in cargo:
		var fresh: float = float(lot["fresh_h_left"])
		(
			lots
			. append(
				{
					"good": String(lot["good"]),
					"qty": int(lot["qty"]),
					"bought_game_time": lot["bought_game_time"],
					"fresh_h_left": -1.0 if fresh == INF else fresh,
					"contract_id": String(lot["contract_id"]),
				}
			)
		)
	var mk: Dictionary = {}
	for k: Variant in markets:
		mk[String(k)] = (markets[k] as Market).to_dict()
	var off: Dictionary = {}
	for k: Variant in offered:
		var arr: Array = []
		for c: Contract in offered[k]:
			arr.append(c.to_dict())
		off[String(k)] = {"day": int(_offers_day.get(k, 0)), "offers": arr}
	var act: Array = []
	for c: Contract in active:
		act.append(c.to_dict())
	return {
		"money": money,
		"cargo": lots,
		"markets": mk,
		"offered": off,
		"active": act,
		"last_t": _last_t,
		"last_day": _last_day,
		"acc_s": _acc_s,
	}


func from_dict(d: Dictionary) -> void:
	money = float(d.get("money", money))
	cargo.clear()
	for v: Variant in d.get("cargo", []):
		var l: Dictionary = v
		var fresh: float = float(l.get("fresh_h_left", -1.0))
		(
			cargo
			. append(
				{
					"good": StringName(str(l.get("good", ""))),
					"qty": int(l.get("qty", 0)),
					"bought_game_time": float(l.get("bought_game_time", 0.0)),
					"fresh_h_left": INF if fresh < 0.0 else fresh,
					"contract_id": StringName(str(l.get("contract_id", ""))),
				}
			)
		)
	var mk: Dictionary = d.get("markets", {})
	for k: Variant in mk:
		var m: Market = markets.get(StringName(str(k))) as Market
		if m != null:
			m.from_dict(mk[k])
	offered.clear()
	_offers_day.clear()
	var off: Dictionary = d.get("offered", {})
	for k: Variant in off:
		var id := StringName(str(k))
		var arr: Array[Contract] = []
		for c: Variant in (off[k] as Dictionary).get("offers", []):
			arr.append(Contract.from_dict(c))
		offered[id] = arr
		_offers_day[id] = int((off[k] as Dictionary).get("day", 0))
	active.clear()
	for c: Variant in d.get("active", []):
		active.append(Contract.from_dict(c))
	_last_t = float(d.get("last_t", Clock.game_time))
	_last_day = int(d.get("last_day", Clock.day()))
	_acc_s = float(d.get("acc_s", 0.0))
	rescale_windows(Clock.day_rate / maxf(Clock.saved_day_rate, EPS))
	_hold_changed()
	money_changed.emit(money)
	contracts_changed.emit()
