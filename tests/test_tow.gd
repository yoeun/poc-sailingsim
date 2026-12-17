extends GutTest
## Issue #81: tow conditions, the auto-offer, the tow itself and the hurricane rescue.

const KN: float = 0.514444
const WORLD_SCENE: String = "res://world/world.tscn"
const BERTH := Vector3(1000.0, 0.0, 0.0)

var _clock: Dictionary
var _rate: float
var _mode: StringName
var _world: Node
var _tow: Tow
var _boat: PlayerBoat
var _dock: DockData
var _events: Array[Array] = []  # [name, args...]
var _fresh: Dictionary  # the World as built: each test starts from it


## One World for the file (#130); before_each restores it as built and resets the tow's own
## episode state (it is not saved).
func before_all() -> void:
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_mode = Game.mode
	_set_globals()
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", "")
	add_child(_world)
	await wait_process_frames(1)
	_tow = _world.get("tow")
	_boat = _world.call("boat")
	_tow.fade = null  # tow at once
	_dock = DockData.new()
	_dock.id = &"test_dock"
	# Berth at (1000, 0), bow east: −Z of the basis points along +X.
	_dock.berths.assign([Transform3D(Basis(Vector3.UP, -PI / 2.0), BERTH)])
	_tow.docks.assign([_dock])
	_fresh = SimSnapshot.capture(_world)


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Clock.paused = false


func before_each() -> void:
	SimSnapshot.restore(_world, _fresh)
	_set_globals()
	_tow.towing = false
	_tow._calm_t = 0.0
	_tow._shown.clear()
	_tow._rescue_pending = false
	_tow._last_cost = 0.0
	_events.clear()
	Events.docked.connect(_on_docked)
	Events.charge.connect(_on_charge)
	Events.towed.connect(_on_towed)
	Events.message.connect(_on_message)
	Wind.main.set_now(0.0, 10.0 * KN, 0.0)


func after_each() -> void:
	Events.docked.disconnect(_on_docked)
	Events.charge.disconnect(_on_charge)
	Events.towed.disconnect(_on_towed)
	Events.message.disconnect(_on_message)
	if is_instance_valid(_tow) and _tow.prompt != null and _tow.prompt.is_open():
		_tow.prompt.close()
	var pm: PauseMenu = _world.call("pause_menu") if is_instance_valid(_world) else null
	if pm != null and pm.is_open():
		pm.close()
	var ts: TradeScreen = _world.get("trade_screen") if is_instance_valid(_world) else null
	if ts != null and ts.is_open():
		ts.close()


func _set_globals() -> void:
	Game.mode = &"cruise"
	Clock.day_rate = 12.0
	Clock.game_time = 10.0 * 3600.0
	Clock.sim_time = 0.0
	Clock.paused = true  # the World does not step between frames; the tests tick the Tow


func _on_docked(id: StringName) -> void:
	_events.append([&"docked", id])


func _on_charge(amount: float, reason: StringName) -> void:
	_events.append([&"charge", amount, reason])


func _on_towed(id: StringName, cost: float, free: bool) -> void:
	_events.append([&"towed", id, cost, free])


func _on_message(text: String, kind: StringName) -> void:
	_events.append([&"message", text, kind])


func _has(name: StringName) -> Array:
	for e: Array in _events:
		if e[0] == name:
			return e
	return []


func _ground(seconds: float) -> void:
	var g: Grounding = _tow.grounding
	g.state = Grounding.State.GROUNDED
	g.grounded_time = seconds


func test_conditions() -> void:
	_boat.physics.pos = Vector2(0.0, 500.0)
	_boat.physics.hull_damage = 10.0
	assert_false(_tow.can_tow(), "open water, 10 % damage")
	_ground(1.0)
	assert_true(_tow.can_tow(), "GROUNDED")
	assert_true(_tow.reasons().has(&"aground"))
	_tow.grounding.state = Grounding.State.AFLOAT
	_boat.physics.hull_damage = 51.0
	assert_true(_tow.can_tow(), "51 % damage")
	_boat.physics.hull_damage = 10.0
	_tow.hull.water_l = HullState.WATER_CAP_L
	assert_true(_tow.can_tow(), "full bilge")
	assert_true(_tow.reasons().has(&"bilge_full"))
	_tow.hull.water_l = 0.0
	assert_false(_tow.can_tow())
	_tow.dismasted = true
	assert_true(_tow.reasons().has(&"dismasted"))
	_tow.dismasted = false


func test_no_fuel_calm() -> void:
	_boat.motor.fuel_l = 0.0
	Wind.main.set_now(0.0, 3.0 * KN, 0.0)
	for i in 30:
		_tow.tick(1.0)
	assert_false(_tow.can_tow(), "only 30 s of calm")
	for i in 30:
		_tow.tick(1.0)
	assert_true(_tow.can_tow(), "60 s of calm with no fuel")
	assert_true(_tow.reasons().has(&"no_fuel_calm"))
	Wind.main.set_now(0.0, 6.0 * KN, 0.0)
	_tow.tick(1.0)
	assert_false(_tow.reasons().has(&"no_fuel_calm"), "wind back: no longer")


func test_learn_mode() -> void:
	Game.mode = &"learn"
	_ground(120.0)
	_boat.physics.hull_damage = 90.0
	assert_false(_tow.can_tow())
	watch_signals(_tow)
	_tow.tick(1.0)
	assert_signal_not_emitted(_tow, "offered")
	var pm: PauseMenu = _world.call("pause_menu")
	pm.open()
	assert_false(pm.page_item_ids(PauseMenu.PAGE_BOAT).has(&"tow"), "no tow item in Learn")
	pm.close()
	Game.mode = &"cruise"
	pm.open()
	assert_true(pm.page_item_ids(PauseMenu.PAGE_BOAT).has(&"tow"), "the tow item in Cruise")
	pm.close()


func test_auto_offer_after_60_s_aground() -> void:
	watch_signals(_tow)
	_ground(59.0)
	_tow.tick(1.0 / 60.0)
	assert_signal_not_emitted(_tow, "offered", "not at 59 s")
	_ground(60.0)
	_tow.tick(1.0 / 60.0)
	assert_signal_emitted_with_parameters(_tow, "offered", [&"aground"])
	assert_true(_tow.prompt.is_open(), "the prompt pops up")
	assert_string_contains(_tow.prompt.question(), "$")
	_tow.prompt.decline()
	_tow.tick(1.0 / 60.0)
	assert_signal_emit_count(_tow, "offered", 1, "dismissed: not again in this episode")
	_tow.grounding.state = Grounding.State.AFLOAT
	_tow.tick(1.0 / 60.0)
	_ground(60.0)
	_tow.tick(1.0 / 60.0)
	assert_signal_emit_count(_tow, "offered", 2, "a new episode offers again")


func test_do_tow() -> void:
	_boat.physics.pos = Vector2(BERTH.x, BERTH.z + 3704.0)
	_boat.physics.u = 2.0
	_boat.physics.heel = 0.3
	_boat.anchor.state = Anchor.State.SET
	_boat.anchor.rode_out = 20.0
	_ground(80.0)
	assert_eq(_tow.nearest_dock(), _dock)
	assert_eq(_tow.cost_to(_dock), 24.0)
	var game: float = Clock.game_time
	var sim: float = Clock.sim_time
	_tow.do_tow()
	assert_almost_eq(Clock.game_time - game, 17281.0, 1.0, "(3704 / 2.572) × 12 game s")
	assert_eq(Clock.sim_time, sim, "sim_time unchanged")
	var p: BoatPhysics = _boat.physics
	assert_almost_eq(p.pos.x, BERTH.x, 1e-3)
	assert_almost_eq(p.pos.y, BERTH.z, 1e-3)
	assert_almost_eq(p.heading, PI / 2.0, 1e-4, "heading as the marker (bow east)")
	assert_eq(p.u, 0.0)
	assert_eq(p.world_velocity(), Vector2.ZERO)
	assert_eq(p.heel, 0.0)
	assert_eq(_boat.anchor.state, Anchor.State.UP)
	assert_eq(_boat.anchor.rode_out, 0.0)
	assert_eq(_boat.motor.state, Motor.State.OFF)
	assert_eq(p.jib_furl, 0.0, "jib furled")
	assert_eq(p.main_hoist, 0.0, "main down")
	assert_eq(_tow.grounding.state, Grounding.State.AFLOAT)
	assert_eq(_has(&"docked"), [&"docked", &"test_dock"])
	assert_eq(_has(&"charge"), [&"charge", 24.0, &"tow"])
	assert_eq(_has(&"towed"), [&"towed", &"test_dock", 24.0, false])
	assert_true(_tow.is_docked())
	assert_false(_tow.can_tow(), "never while docked")


func test_tow_skip_doubles_at_day_rate_24() -> void:
	Clock.day_rate = 24.0
	_boat.physics.pos = Vector2(BERTH.x, BERTH.z + 3704.0)
	var game: float = Clock.game_time
	_tow.do_tow()
	assert_almost_eq(Clock.game_time - game, 34562.0, 2.0)


func test_docked_boat_lies_at_the_berth_until_cast_off() -> void:
	_boat.physics.pos = Vector2(BERTH.x, BERTH.z + 500.0)
	_tow.do_tow()
	var seq: DockingSequence = _world.get("docking")
	assert_eq(seq.state, DockingSequence.State.DOCKED, "#55 owns the docked state")
	assert_true(_boat.physics.sleeping)
	Clock.paused = false
	_boat.physics.pos += Vector2(5.0, 0.0)
	_world.call("sim_step", 1.0 / 60.0)
	assert_almost_eq(_boat.physics.pos.x, BERTH.x, 1e-3, "held at the berth")
	assert_eq(_boat.physics.u, 0.0)
	_boat.physics.main_hoist = 0.1  # a sail no longer casts off (#81's stopgap)
	_world.call("sim_step", 1.0 / 60.0)
	assert_true(_tow.is_docked())
	(_world.get("trade_screen") as TradeScreen).close()
	seq.cast_off()
	Clock.paused = true
	assert_false(_tow.is_docked(), "casting off")


func test_hull_drains_at_the_dock() -> void:
	_boat.physics.pos = Vector2(BERTH.x, BERTH.z + 500.0)
	_boat.physics.hull_damage = 40.0
	_tow.hull.water_l = 300.0
	_tow.do_tow()
	assert_eq(_boat.physics.hull_damage, 40.0, "the tow does not repair")
	assert_eq(_tow.hull.water_l, 300.0)
	Clock.paused = false
	for i in 60:
		_world.call("sim_step", 1.0 / 60.0)
	Clock.paused = true
	assert_almost_eq(_tow.hull.water_l, 290.0, 0.01, "dock crew pumps 10 L/s, no leak")


func test_hurricane_rescue_while_anchored() -> void:
	_boat.physics.pos = Vector2(BERTH.x, BERTH.z + 1852.0)
	_boat.anchor.state = Anchor.State.SET
	var w: Weather = _world.get("weather")
	w.hurricane_arrived.emit()
	_tow.tick(1.0 / 60.0)
	assert_eq(_has(&"charge"), [], "free: no charge")
	assert_eq(_has(&"towed"), [&"towed", &"test_dock", 0.0, true])
	var msg: Array = []
	for e: Array in _events:
		if e[0] == &"message" and e[1] == tr("MSG_TOW_RESCUE"):
			msg = e
	assert_false(msg.is_empty(), "A harbour launch towed you in")
	assert_eq(_boat.physics.pos, Vector2(BERTH.x, BERTH.z))


func test_tow_from_the_prompt() -> void:
	_boat.physics.pos = Vector2(BERTH.x, BERTH.z + 3704.0)
	_ground(80.0)
	_tow.tick(1.0 / 60.0)
	assert_true(_tow.prompt.is_open())
	assert_eq(_tow.prompt.question(), tr("TOW_PROMPT") % ["test_dock", 24])
	_tow.prompt.accept()
	assert_false(_tow.prompt.is_open())
	assert_eq(_has(&"towed"), [&"towed", &"test_dock", 24.0, false])
	var msg: Array = []
	for e: Array in _events:
		if e[0] == &"message" and e[1] == tr("MSG_TOWED") % ["test_dock", 24]:
			msg = e
	assert_false(msg.is_empty(), "Towed to … $24")
