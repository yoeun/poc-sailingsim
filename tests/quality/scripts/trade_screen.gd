extends QualityScript
## trade_screen (ticket 24), render scenario: docked at Palm Cay with the trade screen open.
## The script buys a little fruit and accepts nothing, so the Market tab shows prices, stock and
## the hold (still market_tab), then switches to the Contracts tab with 4 offers (contracts_tab)
## with keyboard focus on the first offer, then the Services tab (services_tab).
## Markers: market, contracts, services.

const PALM: StringName = &"palm_cay_dock"
const OFFERS: int = 4

var _seq: DockingSequence
var _ts: TradeScreen
var _step: int = 0
var _t0: float = 0.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	_seq = world.get("docking")
	_ts = world.get("trade_screen")
	var d: DockData = _seq.dock_by_id(PALM)
	teleport(DockPath.approach_point(d), 0.0)
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.controls.cmd_lower_main(50.0)
	boat.controls.cmd_furl_all()
	boat.physics.jib_furl = 0.0
	var econ: Economy = Economy.main
	econ.buy(&"palm_cay", &"fruit", 8)
	econ.buy(&"palm_cay", &"coffee", 3)
	var offers: Array[Contract] = econ.offers_at(PALM)
	var keep: Array[Contract] = []
	for c: Contract in offers:
		if keep.size() < OFFERS:
			keep.append(c)
	while keep.size() < OFFERS:
		var c: Contract = econ.make_contract(
			d, econ.dock(&"port_calder_cargo"), &"mail", 8 + keep.size(), econ.market_for_dock(d)
		)
		c.id = StringName("render_%d" % keep.size())
		keep.append(c)
	econ.offered[PALM] = keep
	_seq.dock_now(d, 0)  # after the offers are set: the open Contracts page keeps its buttons


func tick(t: float) -> void:
	InputRouter.hide_help()
	match _step:
		0:
			if t >= 4.0:
				_ts.select_tab(0)
				_focus(&"Buy_fruit")
				mark("market")
				_t0 = t
				_step = 1
		1:
			if t - _t0 >= 8.0:
				_ts.select_tab(1)
				var ct := _ts.find_child("ContractsTab", true, false) as ContractsTab
				if ct != null and not ct.offer_buttons.is_empty():
					ct.offer_buttons[0].grab_focus()
				mark("contracts")
				_t0 = t
				_step = 2
		2:
			if t - _t0 >= 8.0:
				_ts.select_tab(2)
				mark("services")
				_t0 = t
				_step = 3
		3:
			if t - _t0 >= 8.0:
				finish()
	drive()


func _focus(node_name: StringName) -> void:
	var b := _ts.find_child(String(node_name), true, false) as Button
	if b != null:
		b.grab_focus()
