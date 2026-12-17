extends GutTest
## Issue #9: the boatyard. Buying (trade-in, refusals with their reasons, the berth the new
## type fits, fuel carried over, the livery kept), repaint and rename prices, the tab (marinas only,
## the arm-then-buy press, live preview), and the save round trip of the owned boat.

const WORLD_SCENE: String = "res://world/world.tscn"
const TAB_SCENE := preload("res://ui/trade/boatyard_tab.tscn")

var _mode: StringName
var _clock: Dictionary
var _sent: Array[Dictionary] = []
var _world: Node
var _fresh: Dictionary  # the shared World as built: each test starts from it


## One World docked at the visitor slips for the file (#130); _docked() restores it as built.
## The save round trip builds its own World and runs last.
func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	_set_globals()
	_world = _make_docked("_visitor")
	_fresh = SimSnapshot.capture(_world)


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	Game.pending_load = {}
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false
	Wind.main = null


func before_each() -> void:
	_set_globals()
	_sent.clear()
	Boatyard.reload = func(d: Dictionary) -> void: _sent.append(d)


func after_each() -> void:
	Boatyard.reload = Callable()
	Game.pending_load = {}
	InputRouter.reset()


func _set_globals() -> void:
	Game.mode = &"cruise"
	Game.pending_load = {}
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)


## The shared World as built: docked at a marina's visitor slips, the Sloop 32.
func _docked() -> Node:
	SimSnapshot.restore(_world, _fresh)
	var ts: TradeScreen = _world.get("trade_screen")
	if ts.is_open():
		ts.close()
	for c: Control in ts._tab_buttons + ts._pages:  # as a fresh World names its tabs
		c.free()
	ts._tab_buttons.clear()
	ts._pages.clear()
	InputRouter.reset()
	return _world


## A new world docked at a marina dock (name suffix), the Sloop 32.
func _make_docked(suffix: String) -> Node:
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", RegionIndex.default_path())
	add_child(w)
	w.set_physics_process(false)
	var seq: DockingSequence = w.get("docking")
	var d: DockData = null
	for dd: DockData in seq.docks:
		if String(dd.id).ends_with(suffix) and Boatyard.is_yard(dd):
			d = dd
			break
	assert_not_null(d, "a marina dock " + suffix)
	var i: int = seq.room_berth(d)
	seq.dock_now(d, i, false)
	return w


func test_prices_are_in_the_economy_config() -> void:
	var cfg: EconomyConfig = load("res://data/economy.tres") as EconomyConfig
	assert_eq(cfg.trade_in_share, 0.7)
	assert_eq(cfg.repaint_hull_price, 1200.0)
	assert_eq(cfg.repaint_stripe_price, 300.0)
	assert_eq(cfg.repaint_sails_price, 800.0)
	assert_eq(cfg.repaint_cover_price, 200.0)
	assert_eq(cfg.rename_price, 50.0)
	for t: BoatType in BoatTypes.all():
		assert_gt(t.price, 0, "%s has a price" % t.id)


func test_trade_in_is_70_percent_less_the_repair() -> void:
	var w: Node = _docked()
	assert_eq(Boatyard.trade_in_value(), 28000, "70% of the Sloop's $40,000")
	var econ: Economy = w.get("economy")
	econ.physics.hull_damage = 10.0  # 10% damage: $30 to repair
	assert_eq(Boatyard.trade_in_value(), 28000 - roundi(econ.hull.repair_cost()))
	assert_gt(econ.hull.repair_cost(), 0.0)
	econ.physics.hull_damage = 0.0


func test_refusals_give_their_reasons() -> void:
	var w: Node = _docked()
	var econ: Economy = w.get("economy")
	econ.money = 100.0
	assert_eq(Boatyard.can_buy(&"cruiser40"), tr("ECON_NO_MONEY"))
	econ.money = 500000.0
	assert_eq(Boatyard.can_buy(&"sloop32"), tr("BOATYARD_OWN"))
	assert_eq(Boatyard.can_buy(&"nope"), tr("BOATYARD_UNKNOWN"))
	econ.add_lot(&"fruit", 1)
	assert_eq(Boatyard.can_buy(&"daysailer26"), "Unload your cargo first")
	econ.cargo.clear()
	var c: Contract = Contract.new()
	econ.active.append(c)
	assert_eq(Boatyard.can_buy(&"daysailer26"), "Contracts in progress")
	econ.active.clear()
	assert_eq(Boatyard.can_buy(&"daysailer26"), "")
	assert_eq(Boatyard.buy(&"nope"), tr("BOATYARD_UNKNOWN"))
	assert_true(_sent.is_empty(), "a refusal restarts nothing")


func test_buy_swaps_type_keeps_livery_and_fuel() -> void:
	var w: Node = _docked()
	var econ: Economy = w.get("economy")
	var boat: PlayerBoat = w.call("boat")
	boat.apply_livery(LiveryPalette.main().preset(1, "Test Boat"))
	boat.motor.fuel_l = 70.0
	econ.money = 25000.0
	var net: int = BoatTypes.get_type(&"daysailer26").price - Boatyard.trade_in_value()
	assert_eq(net, 18000 - 28000, "cheaper than the trade-in: money back")
	assert_eq(Boatyard.buy(&"daysailer26"), "")
	assert_almost_eq(econ.money, 25000.0 - float(net), 0.01, "charged the price less the trade-in")
	assert_eq(_sent.size(), 1)
	var d: Dictionary = _sent[0]
	assert_eq(d.get("boat_type"), "daysailer26")
	assert_eq((d["livery"] as Dictionary).get("name"), "Test Boat", "name kept")
	assert_eq(
		(d["livery"] as Dictionary).get("hull"), boat.livery.to_dict().get("hull"), "colours kept"
	)
	var motor: Dictionary = d["systems"]["motor"]
	assert_almost_eq(float(motor["fuel_l"]), 25.0, 0.001, "fuel carried up to the new tank")
	assert_false((d["systems"] as Dictionary).has("physics"), "the new boat is fresh")
	assert_eq(float((d["systems"]["economy"] as Dictionary)["money"]), econ.money)


func test_bought_boat_is_never_put_in_a_berth_it_does_not_fit() -> void:
	var w: Node = _docked()
	var econ: Economy = w.get("economy")
	var seq: DockingSequence = w.get("docking")
	var c40: BoatType = BoatTypes.get_type(&"cruiser40")
	econ.money = 1000000.0
	var spot: Dictionary = Boatyard.berth_for(c40)
	assert_false(spot.is_empty(), "this marina has a berth for the Cruiser 40")
	var d: DockData = spot["dock"]
	assert_true(
		d.berth_fits(
			int(spot["berth"]), c40.berth_length_m(), c40.berth_beam_m(), c40.berth_draft_m()
		)
	)
	assert_ne(d, seq.dock, "the visitor slips are too small: it moves to the quay")
	assert_eq(Boatyard.buy(&"cruiser40"), "")
	var sd: Dictionary = _sent[0]["systems"]["docking"]
	assert_eq(sd["dock_id"], String(d.id))
	assert_eq(sd["berth_index"], int(spot["berth"]))


func test_no_fitting_berth_refuses() -> void:
	var w: Node = _docked()
	var econ: Economy = w.get("economy")
	var seq: DockingSequence = w.get("docking")
	econ.money = 1000000.0
	for d: DockData in seq.docks:
		if d.island_id == seq.dock.island_id:
			seq.occupied[d.id] = range(d.berths.size())
	assert_eq(Boatyard.can_buy(&"cruiser40"), tr("BOATYARD_NO_BERTH"))


func test_repaint_and_rename_charge_the_right_amounts() -> void:
	var w: Node = _docked()
	var econ: Economy = w.get("economy")
	var boat: PlayerBoat = w.call("boat")
	econ.money = 5000.0
	var cur: Livery = Boatyard.current_livery()
	var pal: LiveryPalette = LiveryPalette.main()
	var to: Livery = cur.duplicate() as Livery
	to.hull = pal.color(&"red")
	to.boot_stripe = pal.color(&"black")
	to.sail_cloth = pal.color(&"cream")
	to.sail_cover = pal.color(&"grey")
	to.cove_line = pal.color(&"red")
	var expect: float = 0.0
	var prices: Dictionary = {
		&"hull": 1200.0,
		&"boot_stripe": 300.0,
		&"sheer_stripe": 300.0,
		&"cove_line": 300.0,
		&"sail_cloth": 800.0,
		&"sail_cover": 200.0
	}
	for slot: StringName in Boatyard.changed_slots(cur, to):
		expect += float(prices[slot])
	assert_gte(Boatyard.changed_slots(cur, to).size(), 4)
	assert_eq(Boatyard.repaint_cost(cur, to), roundi(expect), "per item changed")
	var cost: int = Boatyard.repaint_cost(cur, to)
	assert_eq(Boatyard.repaint(to), "")
	assert_almost_eq(econ.money, 5000.0 - cost, 0.01)
	assert_eq(boat.livery.hull, to.hull)
	assert_eq(boat.livery.name, cur.name, "repaint keeps the name")
	assert_eq(Boatyard.repaint(to), tr("BOATYARD_NO_CHANGE"))
	var m: float = econ.money
	assert_eq(Boatyard.rename("Sea Wolf"), "")
	assert_almost_eq(econ.money, m - 50.0, 0.01)
	assert_eq(boat.livery.name, "Sea Wolf")
	assert_eq(boat.livery.hull, to.hull, "rename keeps the colours")
	econ.money = 20.0
	assert_eq(Boatyard.rename("Other"), tr("ECON_NO_MONEY"))
	assert_eq(boat.livery.name, "Sea Wolf")
	assert_eq(Boatyard.repaint(cur), tr("ECON_NO_MONEY"), "no debt")
	assert_eq(econ.money, 20.0)
	econ.money = 500.0
	assert_eq(Boatyard.rename("x".repeat(40)), "", "long names are cut to 16 characters")
	assert_eq(boat.livery.name.length(), 16)


func test_tab_shows_only_at_marinas() -> void:
	var w: Node = _docked()
	var tab := TAB_SCENE.instantiate() as BoatyardTab
	add_child_autofree(tab)
	var seq: DockingSequence = w.get("docking")
	assert_true(tab.applies_to(seq.dock), "a marina dock")
	var t_dock: DockData = null
	for d: DockData in seq.docks:
		if not Boatyard.is_yard(d):
			t_dock = d
			break
	assert_not_null(t_dock)
	assert_false(tab.applies_to(t_dock), "a T-dock has no boatyard")
	assert_true(TradeScreen.tabs().any(func(t: Dictionary) -> bool: return t["id"] == &"boatyard"))


func test_tab_buy_needs_a_second_press_and_repaint_is_live() -> void:
	var w: Node = _docked()
	var econ: Economy = w.get("economy")
	econ.money = 500000.0
	var tab := TAB_SCENE.instantiate() as BoatyardTab
	var seq: DockingSequence = w.get("docking")
	tab.set_dock(seq.dock)
	add_child_autofree(tab)
	tab.press_type(&"daysailer26")
	assert_eq(tab.armed, &"daysailer26")
	assert_true(_sent.is_empty(), "the first press only arms")
	assert_string_contains((tab.type_buttons[&"daysailer26"] as Button).text, "Press again")
	tab.press_type(&"daysailer26")
	assert_eq(_sent.size(), 1, "the second press buys")
	tab.set_mode(BoatyardTab.Mode.REPAINT)
	var before: Color = tab.draft.hull
	tab.cycle_slot(&"hull", 1)
	assert_ne(tab.draft.hull, before)
	assert_eq(tab.preview.shown_type(), Boatyard.current_type())
	assert_false(tab.repaint_button.disabled)
	assert_string_contains(tab.repaint_button.text, "$1,200")
	tab.type_key("Z")
	tab.set_mode(BoatyardTab.Mode.RENAME)
	tab.type_key("Q")
	assert_true(tab.name_edit.text.ends_with("Q"))


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	return e


func test_typing_a_name_does_not_fire_the_screens_keys() -> void:
	var w: Node = _docked()
	var ts: TradeScreen = w.get("trade_screen")
	var seq: DockingSequence = w.get("docking")
	ts.open(seq.dock)
	await wait_process_frames(2)
	var idx: int = ts.tab_titles().find(tr("TRADE_TAB_BOATYARD"))
	assert_gte(idx, 0, "the boatyard tab is there")
	ts.select_tab(idx)
	var tab := ts.find_child("BoatyardTab", true, false) as BoatyardTab
	tab.set_mode(BoatyardTab.Mode.RENAME)
	tab.name_edit.grab_focus()
	await wait_process_frames(2)
	assert_true(ts.get_viewport().gui_get_focus_owner() is LineEdit)
	for code: Key in [KEY_J, KEY_Q, KEY_E]:
		ts._input(_key(code))
	assert_true(ts.is_open(), "J (stay docked) did not close the screen")
	assert_eq(ts.tab_index, idx, "Q and E did not switch tabs")
	# Away from a text field the keys work as before.
	tab.mode_buttons[0].grab_focus()
	await wait_process_frames(2)
	ts._input(_key(KEY_Q))
	assert_ne(ts.tab_index, idx)
	ts.stay()


func test_only_visitor_slips_and_the_quay_are_yards() -> void:
	var w: Node = _docked()
	for d: DockData in (w.get("docking") as DockingSequence).docks:
		var s: String = String(d.id)
		if s.ends_with("_fuel"):
			assert_false(Boatyard.is_yard(d), s)
		elif s.ends_with("_visitor") or s.ends_with("_cargo"):
			assert_eq(Boatyard.is_yard(d), d.entrance_point != Vector2.INF, s)


## Last: it frees the shared World and loads the save into a new one.
func test_swap_save_loads_the_new_boat() -> void:
	var w: Node = _docked()  # the shared World: it is freed here, so this test runs last
	var econ: Economy = w.get("economy")
	econ.money = 500000.0
	var boat: PlayerBoat = w.call("boat")
	boat.apply_livery(LiveryPalette.main().preset(2, "Marlin Bay"))
	assert_eq(Boatyard.buy(&"cruiser40"), "")
	var parsed: Variant = JSON.parse_string(JSON.stringify(_sent[0], "", false, true))
	assert_true(parsed is Dictionary)
	var money: float = econ.money
	w.free()
	Game.pending_load = parsed
	var w2: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w2.set("region_path", SaveGame.region_path(parsed))
	add_child_autofree(w2)
	w2.set_physics_process(false)
	Game.pending_load = {}
	var b2: PlayerBoat = w2.call("boat")
	assert_eq(b2.boat_type.id, &"cruiser40", "the owned boat survives the reload")
	assert_eq(b2.livery.name, "Marlin Bay")
	assert_eq(b2.physics.hull_damage, 0.0)
	var seq2: DockingSequence = w2.get("docking")
	assert_eq(seq2.state, DockingSequence.State.DOCKED)
	assert_true(seq2.fits(seq2.dock, seq2.berth_index), "docked in a berth that fits")
	assert_almost_eq((w2.get("economy") as Economy).money, money, 0.01)
	assert_eq(Boatyard.current_type().id, &"cruiser40")
	assert_eq(w2.get("economy").hold_capacity().x, 1500.0)
