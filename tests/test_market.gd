extends GutTest
## Ticket 24: market prices (spec I7 acceptance).

var _econ: Economy
var _clock: Dictionary
var _m: Market


func before_each() -> void:
	_clock = Clock.to_dict()
	Clock.game_time = 10.0 * 3600.0
	var r: RegionData = load(RegionIndex.default_path()) as RegionData
	_econ = Economy.new()
	add_child_autofree(_econ)
	var dl: Array[DockData] = []
	dl.assign(r.docks)
	_econ.setup(dl, Economy.market_defs_for(r))
	_m = _econ.markets[&"palm_cay"]


func after_each() -> void:
	Clock.from_dict(_clock)


func test_markets_from_the_region() -> void:
	for id: StringName in [&"port_calder", &"palm_cay", &"isla_verde", &"coral_bay", &"saltwind"]:
		assert_true(_econ.markets.has(id), "market %s" % id)
	assert_eq(_m.role(&"fruit"), Market.PRODUCE)
	assert_eq(_m.role(&"tools"), Market.CONSUME)
	assert_almost_eq(_m.local_base(&"fruit"), 6.0 * 0.7, 1e-6)
	assert_almost_eq(_m.local_base(&"tools"), 18.0 * 1.4, 1e-6)
	var saltwind: Market = _econ.markets[&"saltwind"]
	assert_eq(saltwind.role(&"ice"), Market.STOCK, "every market sells ice")
	assert_almost_eq(saltwind.local_base(&"ice"), 2.0, 1e-6, "ice at base price")
	assert_eq(int(saltwind.entries[&"ice"]["target"]), 40)
	for gid: StringName in _m.good_ids():
		var e: Dictionary = _m.entries[gid]
		assert_almost_eq(_m.price(gid), float(e["local_base"]), 1e-6, "starts at local base")
		if e["role"] == Market.PRODUCE:
			assert_between(int(e["target"]), 20, 60)
		elif e["role"] == Market.CONSUME:
			assert_between(int(e["target"]), 10, 40)


func test_buying_ten_raises_twenty_percent_selling_five_lowers_ten() -> void:
	var p0: float = _m.price(&"fruit")
	assert_eq(_econ.buy(&"palm_cay", &"fruit", 10), "")
	var p1: float = _m.price(&"fruit")
	assert_almost_eq((p1 / p0 - 1.0) * 100.0, 20.0, 1.0, "buying 10 raises the price 20%")
	assert_eq(_econ.held(&"fruit"), 10)
	assert_eq(_econ.sell(&"palm_cay", &"fruit", 5), "")
	var p2: float = _m.price(&"fruit")
	assert_almost_eq((p1 - p2) / p0 * 100.0, 10.0, 1.0, "selling 5 lowers it 10%")


func test_buy_then_sell_loses_money() -> void:
	for gid: StringName in _m.good_ids():
		var before: float = _econ.money
		assert_eq(_econ.buy(&"palm_cay", gid, 1), "")
		assert_eq(_econ.sell(&"palm_cay", gid, 1), "")
		assert_lt(_econ.money, before, "buy and sell back %s loses money" % gid)


func test_stock_recovers() -> void:
	_econ.buy(&"palm_cay", &"fruit", 20)
	var e: Dictionary = _m.entries[&"fruit"]
	var gap0: float = float(e["target"]) - float(e["stock"])
	for i: int in 10:
		Clock.game_time += 3600.0
		_econ.tick()
	var gap: float = float(e["target"]) - float(e["stock"])
	assert_gt(gap, 0.0)
	assert_lt(gap / gap0, 0.35, "within 35% of the gap after 10 game hours")


func test_prices_stay_in_the_clamp() -> void:
	var base: float = _m.local_base(&"coffee")
	for i: int in 200:
		_m.take(&"coffee", 1.0)
		assert_between(_m.price(&"coffee"), base * 0.5 - 1e-6, base * 2.0 + 1e-6)
	assert_almost_eq(_m.stock(&"coffee"), 0.0, 1e-6, "stock never below 0")
	assert_eq(_econ.buy(&"palm_cay", &"coffee", 1), tr("ECON_OUT_OF_STOCK"))
	_m.put(&"coffee", 500.0)
	assert_almost_eq(_m.price(&"coffee"), base * 0.5, 1e-6)


func test_consumed_good_can_be_bought_at_the_high_price() -> void:
	var p: float = _m.price(&"tools")
	assert_almost_eq(p, 18.0 * 1.4, 1e-6)
	assert_eq(_econ.buy(&"palm_cay", &"tools", 1), "")
	assert_almost_eq(_econ.money, 500.0 - p, 1e-6)


func test_refusals_change_nothing() -> void:
	assert_eq(_econ.sell(&"palm_cay", &"fruit", 1), tr("ECON_NONE_ABOARD"))
	assert_eq(_econ.buy(&"palm_cay", &"timber", 1), tr("ECON_NOT_TRADED"))
	_econ.money = 3.0
	assert_eq(_econ.buy(&"palm_cay", &"tools", 1), tr("ECON_NO_MONEY"))
	assert_eq(_econ.held(&"tools"), 0)
	assert_almost_eq(_econ.money, 3.0, 1e-9)


func test_payment_event_on_sale() -> void:
	watch_signals(Events)
	_econ.buy(&"palm_cay", &"fruit", 1)
	_econ.sell(&"palm_cay", &"fruit", 1)
	assert_signal_emitted(Events, "payment")


func test_save_round_trip() -> void:
	_econ.buy(&"palm_cay", &"fruit", 4)
	var d: Dictionary = JSON.parse_string(JSON.stringify(_econ.to_dict()))
	var e2 := Economy.new()
	add_child_autofree(e2)
	var r: RegionData = load(RegionIndex.default_path()) as RegionData
	var dl: Array[DockData] = []
	dl.assign(r.docks)
	e2.setup(dl, Economy.market_defs_for(r))
	e2.from_dict(d)
	assert_almost_eq(e2.money, _econ.money, 1e-6)
	assert_eq(e2.held(&"fruit"), 4)
	assert_almost_eq((e2.markets[&"palm_cay"] as Market).price(&"fruit"), _m.price(&"fruit"), 1e-6)
