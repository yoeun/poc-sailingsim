extends GutTest
## Issue #56: the hold's weight and volume limits, the boat's cargo mass and spoilage.

var _econ: Economy
var _clock: Dictionary
var _messages: Array[String] = []


func before_each() -> void:
	_clock = Clock.to_dict()
	Clock.game_time = 8.0 * 3600.0
	var r: RegionData = load(RegionIndex.default_path()) as RegionData
	_econ = Economy.new()
	add_child_autofree(_econ)
	var dl: Array[DockData] = []
	dl.assign(r.docks)
	_econ.setup(dl, Economy.market_defs_for(r))
	_messages.clear()
	Events.message.connect(_on_message)


func after_each() -> void:
	Events.message.disconnect(_on_message)
	Clock.from_dict(_clock)


func _boat_cfg() -> BoatConfig:
	return load("res://data/boats/sloop32_physics.tres") as BoatConfig


func _on_message(text: String, _kind: StringName) -> void:
	_messages.append(text)


## Advances game time by `hours` in hour steps.
func _hours(hours: float) -> void:
	var left: float = hours
	while left > 1e-9:
		var h: float = minf(1.0, left)
		Clock.game_time += h * 3600.0
		_econ.tick()
		left -= h


func test_weight_limit() -> void:
	var timber: Good = _econ.good(&"timber")
	assert_true(_econ.can_fit(timber, 15), "15 × 40 kg = 600 kg fits")
	assert_false(_econ.can_fit(timber, 16), "640 kg does not")
	_econ.add_lot(&"tools", 49)  # 588 kg, 0.98 m³
	assert_false(_econ.can_fit(_econ.good(&"tools"), 2))
	assert_true(_econ.can_fit(_econ.good(&"tools"), 1))


func test_volume_limit() -> void:
	var timber: Good = _econ.good(&"timber")
	_econ.cfg = _econ.cfg.duplicate() as EconomyConfig
	_econ.cfg.hold_kg = 10000.0
	assert_true(_econ.can_fit(timber, 20), "20 × 0.10 m³ = 2.0 m³")
	assert_false(_econ.can_fit(timber, 21))
	var hv: Vector2 = _econ.hold_used()
	assert_eq(hv, Vector2.ZERO)


func test_buy_refused_when_full() -> void:
	_econ.money = 100000.0
	_econ.add_lot(&"timber", 15)
	assert_eq(_econ.buy(&"isla_verde", &"timber", 1), tr("ECON_NO_SPACE"))
	assert_eq(_econ.units_aboard(&"timber"), 15)


func test_cargo_mass_updates_physics() -> void:
	var p := BoatPhysics.new(_boat_cfg())
	_econ.physics = p
	_econ.add_lot(&"coffee", 6)
	assert_almost_eq(p.cargo_mass_kg, 180.0, 1e-6)
	_econ.buy(&"palm_cay", &"fruit", 2)
	assert_almost_eq(p.cargo_mass_kg, 220.0, 1e-6)
	_econ.sell(&"palm_cay", &"fruit", 2)
	assert_almost_eq(p.cargo_mass_kg, 180.0, 1e-6)


func test_loaded_boat_accelerates_slower() -> void:
	var cfg: BoatConfig = _boat_cfg()
	var speeds: Array[float] = []
	for kg: float in [0.0, 600.0]:
		var p := BoatPhysics.new(cfg)
		p.cargo_mass_kg = kg
		p.visuals = false
		p.external_forces.append(
			func(_bp: BoatPhysics, _w: Vector2) -> Vector4: return Vector4(800.0, 0.0, 0.0, 0.0)
		)
		for i: int in 120:
			p.step(1.0 / 60.0)
		speeds.append(p.u)
	assert_lt(speeds[1], speeds[0], "heavier is slower to speed up")


## Spoil times doubled with the one-hour day (#16): the real time to spoil stays the same.
func test_fruit_spoils_at_96_h() -> void:
	_econ.add_lot(&"fruit", 7)
	_hours(95.9)
	assert_eq(_econ.units_aboard(&"fruit"), 7)
	_hours(0.2)
	assert_eq(_econ.units_aboard(&"fruit"), 0)
	assert_has(_messages, tr("ECON_SPOILED") % ["fruit", 7])


func test_fish_with_two_ice_keeps_48_h() -> void:
	_econ.add_lot(&"fish", 10)
	_econ.add_lot(&"ice", 2)
	_hours(48.0)
	assert_eq(_econ.units_aboard(&"fish"), 10, "10 fish covered by 2 ice")


func test_fish_with_one_ice_half_spoils() -> void:
	_econ.add_lot(&"fish", 10)
	_econ.add_lot(&"ice", 1)
	_hours(47.9)
	assert_eq(_econ.units_aboard(&"fish"), 10)
	_hours(0.1)
	assert_eq(_econ.units_aboard(&"fish"), 5, "5 uncovered fish spoil at 48 h")
	assert_has(_messages, tr("ECON_SPOILED") % ["fish", 5])


func test_ice_melts_at_48_h() -> void:
	_econ.add_lot(&"ice", 3)
	_hours(47.9)
	assert_eq(_econ.units_aboard(&"ice"), 3)
	_hours(0.1)
	assert_eq(_econ.units_aboard(&"ice"), 0)


func test_lots_survive_a_save() -> void:
	_econ.add_lot(&"fish", 10)
	_econ.add_lot(&"ice", 1)
	_econ.add_lot(&"rum", 2)
	_hours(20.0)
	var d: Dictionary = JSON.parse_string(JSON.stringify(_econ.to_dict()))
	_econ.from_dict(d)
	_hours(28.0)
	assert_eq(_econ.units_aboard(&"fish"), 5, "the timers came back")
	assert_eq(_econ.units_aboard(&"rum"), 2, "rum never spoils")
