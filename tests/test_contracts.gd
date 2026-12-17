extends GutTest
## Issue #56: contract pay, deadlines, delivery, lateness, failure, limits and offers.

const NM: float = 1852.0

var _econ: Economy
var _clock: Dictionary
var _rate: float
var _palm: DockData
var _calder: DockData
var _messages: Array[String] = []


func before_each() -> void:
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	Clock.day_rate = 12.0
	Clock.game_time = 9.0 * 3600.0
	var r: RegionData = load(RegionIndex.default_path()) as RegionData
	_econ = Economy.new()
	add_child_autofree(_econ)
	var dl: Array[DockData] = []
	dl.assign(r.docks)
	_econ.setup(dl, Economy.market_defs_for(r))
	_palm = _econ.dock(&"palm_cay_dock")
	_calder = _econ.dock(&"port_calder_cargo")
	_messages.clear()
	Events.message.connect(_on_message)


func after_each() -> void:
	Events.message.disconnect(_on_message)
	Clock.day_rate = _rate
	Clock.from_dict(_clock)


func _on_message(text: String, _kind: StringName) -> void:
	_messages.append(text)


func _mail(qty: int = 10) -> Contract:
	var c: Contract = _econ.make_contract(
		_palm, _calder, &"mail", qty, _econ.market_for_dock(_palm)
	)
	c.id = StringName("test_%d" % randi())
	return c


func test_pay() -> void:
	assert_eq(_econ.contract_pay(2.0 * NM, 0.0), 90.0, "mail over 2.0 nm")
	var palm: Market = _econ.market_for_dock(_palm)
	assert_almost_eq(palm.local_base(&"coffee"), 9.80, 1e-6)
	var value: float = 6.0 * palm.local_base(&"coffee")
	assert_eq(_econ.contract_pay(2.0 * NM, value), 108.0, "6 coffee over 2.0 nm")
	assert_eq(_econ.good(&"coffee").weight_kg * 6.0, 180.0)


func test_deadline() -> void:
	Clock.day_rate = 12.0
	assert_almost_eq(_econ.trip_game_s(3704.0) * 1.5, 32400.0, 1.0)
	Clock.day_rate = 24.0
	assert_almost_eq(_econ.trip_game_s(3704.0) * 1.5, 64800.0, 2.0)
	var c: Contract = _mail()
	assert_eq(_econ.accept(c), "")
	assert_almost_eq(
		c.deadline, 9.0 * 3600.0 + (c.distance_m / (4.0 * 0.514444) * 1.5 + 600.0) * 24.0, 1.0
	)


## Issue #114: a fixed 10 real minute allowance on top of the straight-line deadline.
func test_deadline_allowance() -> void:
	assert_eq(_econ.cfg.contract_allowance_real_min, 10.0, "data/economy.tres")
	var a: DockData = DockData.new()
	a.position = Vector2.ZERO
	var b: DockData = DockData.new()
	b.position = Vector2(3704.0, 0.0)
	Clock.day_rate = 12.0
	assert_almost_eq(_econ.make_contract(a, b, &"mail", 5, null).allowed_game_s, 39600.0, 2.0)
	Clock.day_rate = 24.0
	var c24: Contract = _econ.make_contract(a, b, &"mail", 5, null)
	assert_almost_eq(c24.allowed_game_s, 79200.0, 4.0)
	assert_almost_eq(c24.allowed_game_s / 24.0, 3300.0, 0.2, "the same real seconds")
	var keep: float = _econ.cfg.contract_allowance_real_min
	_econ.cfg.contract_allowance_real_min = 0.0
	Clock.day_rate = 12.0
	assert_almost_eq(_econ.make_contract(a, b, &"mail", 5, null).allowed_game_s, 32400.0, 1.0)
	_econ.cfg.contract_allowance_real_min = keep


func test_delivered_on_time_pays() -> void:
	var c: Contract = _mail()
	var m0: float = _econ.money
	assert_eq(_econ.accept(c), "")
	assert_eq(_econ.contract_units(c.id), 10, "the shipper loads the cargo")
	assert_almost_eq(_econ.money, m0, 1e-9, "loading is free")
	assert_true(_econ.has_delivery_at(_calder.id))
	assert_false(_econ.has_delivery_at(_palm.id))
	assert_eq(_econ.sell(&"palm_cay", &"mail", 1), tr("ECON_NOT_TRADED"))
	watch_signals(Events)
	Clock.game_time = c.deadline - 60.0
	_econ.tick()
	Events.docked.emit(_calder.id)
	assert_almost_eq(_econ.money, m0 + c.pay, 1e-6, "pays the stated amount")
	assert_signal_emitted_with_parameters(Events, "contract_completed", [c.id])
	assert_signal_emitted(Events, "payment")
	assert_eq(_econ.contract_units(c.id), 0)
	assert_true(_econ.active.is_empty())
	assert_has(
		_messages,
		tr("ECON_DELIVERED") % ["mail", NavUtil.place_name(&"dock", _calder.id), roundi(c.pay)]
	)


func test_one_hour_late_pays_half() -> void:
	var c: Contract = _mail()
	_econ.accept(c)
	var m0: float = _econ.money
	Clock.game_time = c.deadline + 3600.0
	_econ.tick()
	Events.docked.emit(_calder.id)
	assert_almost_eq(_econ.money, m0 + roundf(c.pay * 0.5), 1e-6)


func test_wrong_dock_does_not_deliver() -> void:
	var c: Contract = _mail()
	_econ.accept(c)
	Events.docked.emit(&"port_calder_visitor")
	assert_eq(_econ.active.size(), 1)


func test_25_hours_late_fails() -> void:
	var c: Contract = _mail()
	_econ.accept(c)
	var m0: float = _econ.money
	Clock.game_time = c.deadline + 25.0 * 3600.0
	_econ.tick()
	assert_true(_econ.active.is_empty(), "failed")
	assert_eq(_econ.units_aboard(&"mail"), 0, "cargo forfeit")
	assert_almost_eq(_econ.money, m0, 1e-9)
	assert_has(_messages, tr("ECON_FAILED") % ["mail", NavUtil.place_name(&"dock", _calder.id)])


func test_spoiled_contract_cargo_fails_it() -> void:
	var c: Contract = _econ.make_contract(
		_econ.dock(&"coral_bay_dock"), _calder, &"fish", 4, _econ.markets[&"coral_bay"]
	)
	c.id = &"fishy"
	c.allowed_game_s = 1e6
	_econ.accept(c)
	for i: int in 49:  # #16: fish keeps 48 game hours
		Clock.game_time += 3600.0
		_econ.tick()
	assert_true(_econ.active.is_empty())


func test_fourth_contract_refused() -> void:
	for i: int in 3:
		assert_eq(_econ.accept(_mail(5)), "")
	assert_eq(_econ.accept(_mail(5)), tr("ECON_MAX_CONTRACTS") % 3)
	assert_eq(_econ.active.size(), 3)


func test_too_heavy_refused() -> void:
	_econ.add_lot(&"timber", 14)  # 560 kg of 600
	var c: Contract = _econ.make_contract(
		_palm, _calder, &"coffee", 6, _econ.market_for_dock(_palm)
	)
	assert_eq(_econ.accept(c), tr("ECON_NO_SPACE"))
	assert_true(_econ.active.is_empty())


func test_offers() -> void:
	var offers: Array[Contract] = _econ.offers_at(_palm.id)
	assert_between(offers.size(), 3, 5)
	for c: Contract in offers:
		var to: DockData = _econ.dock(c.to_dock)
		assert_ne(to.island_id, _palm.island_id, "another island")
		assert_true(to.services.has("cargo"))
		if c.good == &"mail":
			assert_between(c.qty, 5, 20)
		else:
			assert_true(_econ.market_for_dock(_palm).role(c.good) == Market.PRODUCE)
			var kg: float = c.qty * _econ.good(c.good).weight_kg
			assert_between(kg, 40.0, 320.0, "60-300 kg rounded to whole units")
	assert_eq(_econ.offers_at(&"port_calder_visitor").size(), 0, "no market, no offers")


func test_same_seed_and_day_same_offers() -> void:
	var a: Array[Contract] = _econ.roll_offers(_palm.id, 3)
	var b: Array[Contract] = _econ.roll_offers(_palm.id, 3)
	assert_eq(a.size(), b.size())
	for i: int in a.size():
		assert_eq(a[i].to_dict(), b[i].to_dict())
	var c: Array[Contract] = _econ.roll_offers(_palm.id, 4)
	var same: bool = a.size() == c.size()
	if same:
		for i: int in a.size():
			same = same and a[i].to_dict().hash() == c[i].to_dict().hash()
	assert_false(same, "another day, other offers")


func test_before_dark_only_when_timing_allows() -> void:
	var seen: int = 0
	for day: int in range(1, 9):
		var sunset: float = Economy.sunset_game_time(day)
		Clock.game_time = sunset + 1800.0  # after sunset: never
		for d: DockData in _econ.docks:
			for c: Contract in _econ.roll_offers(d.id, day):
				assert_false(c.before_dark, "no before-dark offer after sunset")
		Clock.game_time = float(day - 1) * 86400.0 + 7.0 * 3600.0
		for d: DockData in _econ.docks:
			for c: Contract in _econ.roll_offers(d.id, day):
				if c.before_dark:
					seen += 1
					var need: float = _econ.trip_game_s(c.distance_m) * 1.2 + 600.0 * Clock.day_rate
					assert_gte(c.sunset_game_time - Clock.game_time, need)
					assert_almost_eq(c.deadline_if_accepted(Clock.game_time), sunset, 1e-6)
	assert_gt(seen, 0, "some before-dark offers in the morning")


func test_objective_is_nearest_destination() -> void:
	assert_true(_econ.objective().is_empty())
	_econ.physics = BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	_econ.physics.pos = _calder.position + Vector2(100, 0)
	var c1: Contract = _mail()
	_econ.accept(c1)
	var c2: Contract = _econ.make_contract(
		_calder, _palm, &"mail", 5, _econ.market_for_dock(_calder)
	)
	c2.id = &"to_palm"
	_econ.accept(c2)
	assert_eq(_econ.objective()["dock_id"], _calder.id)


func test_skip_stops_within_an_hour_of_a_deadline() -> void:
	var c: Contract = _mail()
	_econ.accept(c)
	assert_eq(_econ.skip_check(), "")
	Clock.game_time = c.deadline - 1800.0
	assert_eq(_econ.skip_check(), tr("ECON_DUE_SOON"))
