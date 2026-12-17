extends GutTest
## Issue #56: fuel, repair, the overnight fee, debt, and the trade screen's tabs in a World.

const WORLD_SCENE: String = "res://world/world.tscn"

var _mode: StringName
var _clock: Dictionary
var _world: Node
var _econ: Economy
var _seq: DockingSequence
var _boat: PlayerBoat
var _ts: TradeScreen
var _fresh: Dictionary  # the World as built: each test starts from it


## One World for the file (#130); before_each restores it as built.
func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	_set_globals()
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.default_path())
	add_child(_world)
	_world.set_physics_process(false)
	_econ = _world.get("economy")
	_seq = _world.get("docking")
	_boat = _world.call("boat")
	_ts = _world.get("trade_screen")
	_fresh = SimSnapshot.capture(_world)


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func before_each() -> void:
	_set_globals()
	SimSnapshot.restore(_world, _fresh)
	if _ts.is_open():
		_ts.close()
	# The last test's tabs go now, so the next open names its tabs as a fresh World does.
	for c: Control in _ts._tab_buttons + _ts._pages:
		c.free()
	_ts._tab_buttons.clear()
	_ts._pages.clear()


func after_each() -> void:
	InputRouter.reset()


func _set_globals() -> void:
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)


func test_starts_with_500() -> void:
	assert_eq(Economy.main, _econ)
	assert_almost_eq(_econ.money, 500.0, 1e-9)


func test_fuel_fill_up_cost() -> void:
	_boat.motor.fuel_l = 48.0
	assert_eq(_econ.fuel_room_l(), 32.0)
	assert_eq(_econ.buy_fuel(_econ.fuel_room_l()), "")
	assert_almost_eq(_econ.money, 500.0 - 64.0, 1e-9, "32 L at $2")
	assert_almost_eq(_boat.motor.fuel_l, 80.0, 1e-6)
	assert_eq(_econ.buy_fuel(10.0), tr("ECON_TANK_FULL"))


func test_fuel_down_to_minus_100() -> void:
	_boat.motor.fuel_l = 20.0
	_econ.money = -60.0
	assert_eq(_econ.buy_fuel(10.0), "")
	assert_almost_eq(_econ.money, -80.0, 1e-9)
	assert_eq(_econ.buy_fuel(10.0), "")
	assert_almost_eq(_econ.money, -100.0, 1e-9, "allowed down to -$100")
	assert_eq(_econ.buy_fuel(10.0), tr("ECON_NO_MONEY"), "refused beyond")
	assert_almost_eq(_econ.money, -100.0, 1e-9)
	assert_almost_eq(_boat.motor.fuel_l, 40.0, 1e-6)


func test_repair_cost() -> void:
	_boat.physics.hull_damage = 37.0
	assert_eq(_econ.hull.repair_cost(), 111.0)
	assert_eq(_econ.repair_hull(), "")
	assert_almost_eq(_econ.money, 500.0 - 111.0, 1e-9)
	assert_eq(_boat.physics.hull_damage, 0.0)
	assert_eq(_econ.repair_hull(), tr("ECON_NO_DAMAGE"))


func test_tow_charge_takes_money() -> void:
	Events.charge.emit(26.0, &"tow")
	assert_almost_eq(_econ.money, 474.0, 1e-9)


func test_overnight_fee() -> void:
	_seq.dock_now(_seq.dock_by_id(&"palm_cay_dock"), 0)
	_ts.stay()
	Clock.game_time = 23.0 * 3600.0
	_econ.tick()
	var m0: float = _econ.money
	_world.call("skip_to", 25.0 * 3600.0)
	assert_almost_eq(_econ.money, m0 - 15.0, 1e-9, "once per midnight")
	_world.call("skip_to", 25.0 * 3600.0 + 2.0 * 86400.0)
	assert_almost_eq(_econ.money, m0 - 45.0, 1e-9, "twice across two midnights in one skip")


func test_no_fee_at_sea() -> void:
	Clock.game_time = 23.0 * 3600.0
	_econ.tick()
	_world.call("skip_to", 25.0 * 3600.0)
	assert_almost_eq(_econ.money, 500.0, 1e-9)


func test_debt_blocks_buying() -> void:
	_econ.money = -20.0
	assert_eq(_econ.buy(&"palm_cay", &"ice", 1), tr("ECON_NO_MONEY"))
	assert_eq(_econ.held(&"ice"), 0)
	_econ.receive(50.0)
	assert_almost_eq(_econ.money, 30.0, 1e-9, "the debt comes out of the next payment")


func test_trade_screen_tabs() -> void:
	_seq.dock_now(_seq.dock_by_id(&"palm_cay_dock"), 0)
	await wait_process_frames(2)
	assert_eq(
		_ts.tab_titles(),
		(
			[tr("TRADE_TAB_MARKET"), tr("TRADE_TAB_CONTRACTS"), tr("TRADE_TAB_SERVICES")]
			as Array[String]
		)
	)
	var r: Rect2 = _ts.panel_rect()
	assert_almost_eq(r.size.x, 760.0, 1.0)
	assert_almost_eq(r.size.y, 560.0, 1.0)
	var market := _ts.find_child("MarketTab", true, false) as MarketTab
	assert_not_null(market)
	var b: Button = market.rows[&"fruit"]["buy"]
	b.pressed.emit()
	assert_eq(_econ.held(&"fruit"), 1)
	assert_eq(_ts._money.text, Economy.money_text(_econ.money), "header follows the money")
	_ts.select_tab(1)
	var ct := _ts.find_child("ContractsTab", true, false) as ContractsTab
	assert_between(ct.offer_buttons.size(), 3, 5)
	ct.offer_buttons[0].pressed.emit()
	assert_eq(_econ.active.size(), 1)
	_ts.stay()


func test_fuel_dock_tabs() -> void:
	_seq.dock_now(_seq.dock_by_id(&"port_calder_fuel"), 0)
	await wait_process_frames(2)
	assert_eq(_ts.tab_titles(), [tr("TRADE_TAB_SERVICES")] as Array[String])
	var st := _ts.find_child("ServicesTab", true, false) as ServicesTab
	assert_not_null(st.fill_button)
	assert_not_null(st.repair_button)
	assert_true(st.repair_button.disabled, "greyed at 0%")
	_boat.motor.fuel_l = 48.0
	st.refresh()
	assert_eq(st.fill_button.text, tr("TRADE_FILL_UP") % [32.0, "$64"])
	_ts.stay()
