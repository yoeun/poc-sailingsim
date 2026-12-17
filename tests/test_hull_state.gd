extends GutTest
## Issue #81: hull leak, bilge pumps, the water's effect on the boat, repair.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"

var _amp_saved: float = 0.0
var _cfg: BoatConfig
var _msgs: Array[Array] = []  # [text, kind]


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load(CONFIG_PATH) as BoatConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Wind.main = Wind.new(7, 0.0, 0.0, 0.0)
	_msgs.clear()
	if not Events.message.is_connected(_on_message):
		Events.message.connect(_on_message)


func after_each() -> void:
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0
	Wind.main = null


func _on_message(text: String, kind: StringName) -> void:
	_msgs.append([text, kind])


func _count(key: String) -> int:
	var n: int = 0
	for m: Array in _msgs:
		if m[0] == tr(key):
			n += 1
	return n


func _hull(damage: float) -> HullState:
	var bp := BoatPhysics.new(_cfg)
	bp.hull_damage = damage
	return HullState.new(bp)


func _run(h: HullState, seconds: float, dt: float = 0.5, docked: bool = false) -> void:
	for i in roundi(seconds / dt):
		h.tick(dt, docked)


func test_no_leak_under_20() -> void:
	var h: HullState = _hull(18.0)
	assert_eq(h.leak_rate_lps(), 0.0)
	_run(h, 100.0)
	assert_eq(h.water_l, 0.0)


func test_leak_net_rate_by_pump() -> void:
	# Electric pump: 30 % damage leaks 5 L/s, the pump takes 2: net 3 L/s.
	var h: HullState = _hull(30.0)
	assert_almost_eq(h.leak_rate_lps(), 5.0, 1e-6, "electric pump: 30 % leaks 5 L/s")
	assert_almost_eq(h.leak_rate_lps() - h.pump_rate_lps(), 3.0, 1e-6, "electric pump: net 3 L/s")
	_run(h, 100.0)
	assert_almost_eq(h.water_l, 300.0, 1.0, "electric pump: 300 L after 100 s")
	# The manual pump alone at 25 %: net 1.5 L/s.
	var m: HullState = _hull(25.0)
	m.electric_pump_on = false
	m.manual_pumping = true
	assert_almost_eq(m.leak_rate_lps() - m.pump_rate_lps(), 1.5, 1e-6, "manual pump: net 1.5 L/s")
	_run(m, 100.0)
	assert_almost_eq(m.water_l, 150.0, 1.0, "manual pump: 150 L after 100 s")


func test_cap_and_bilge_full_once() -> void:
	var h: HullState = _hull(90.0)
	h.electric_pump_on = false
	var fulls: Array[int] = [0]
	h.bilge_full.connect(func() -> void: fulls[0] += 1)
	_run(h, 120.0)
	assert_eq(h.water_l, HullState.WATER_CAP_L, "stops at the cap")
	assert_eq(_count("MSG_BILGE_FULL"), 1, "Bilge full once")
	assert_eq(fulls[0], 1)
	assert_true(h.is_full())


func test_speed_loss() -> void:
	var h: HullState = _hull(0.0)
	h.water_l = 500.0
	h.tick(0.0, false)
	assert_almost_eq(h.speed_loss(), 0.10, 1e-6)
	h.water_l = 3000.0
	h.tick(0.0, false)
	assert_eq(h.water_l, HullState.WATER_CAP_L, "capped")
	assert_almost_eq(h.speed_loss(), 0.40, 1e-6)


func test_dry_bilge_leaves_physics_alone() -> void:
	var h: HullState = _hull(0.0)
	_run(h, 10.0)
	assert_eq(h.water_l, 0.0)
	var bp: BoatPhysics = h.get("_physics")
	assert_eq(bp.extra_mass_kg, 0.0)
	assert_eq(bp.resistance_factor, 1.0)


func _steady_motor_speed(water_l: float) -> float:
	var bp := BoatPhysics.new(_cfg)
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	bp.visuals = false
	var h := HullState.new(bp)
	h.electric_pump_on = false
	h.water_l = water_l
	var m: Motor = autofree(Motor.new())
	m.physics = bp
	m.cmd_toggle()
	m.cmd_set_step(4)  # 0.66 ahead
	for i in roundi(150.0 / DT):
		m.tick(DT)
		h.tick(DT, false)
		bp.step(DT)
	return bp.stw


func test_steady_motoring_with_1000_l() -> void:
	var dry: float = _steady_motor_speed(0.0)
	var wet: float = _steady_motor_speed(1000.0)
	assert_gt(dry, 2.0 * KN, "motors along")
	assert_almost_eq(wet / dry, 0.80, 0.03, "1,000 L: 80 % of the dry speed")


func test_docked_drains() -> void:
	var h: HullState = _hull(40.0)
	h.water_l = 500.0
	_run(h, 10.0, 0.5, true)
	assert_almost_eq(h.water_l, 400.0, 1e-3, "no leak, 10 L/s out")


func test_repair() -> void:
	var h: HullState = _hull(37.0)
	h.water_l = 200.0
	assert_eq(h.repair_cost(), 111.0)
	h.repair()
	var bp: BoatPhysics = h.get("_physics")
	assert_eq(bp.hull_damage, 0.0)
	assert_eq(h.water_l, 0.0)


func test_messages() -> void:
	var h: HullState = _hull(15.0)
	var bp: BoatPhysics = h.get("_physics")
	h.tick(0.5, false)
	bp.hull_damage = 25.0
	h.tick(0.5, false)
	assert_eq(_count("MSG_LEAKING"), 1, "Leaking when damage crosses 20 %")
	_run(h, 61.0)
	assert_gt(_msgs.size(), 1)
	var rising: bool = false
	for m: Array in _msgs:
		if String(m[0]).begins_with(tr("MSG_BILGE_RISING").split("%")[0]):
			rising = true
	assert_true(rising, "Bilge … and rising after 60 s")
	var fast: Array[int] = [0]
	h.leak_fast.connect(func() -> void: fast[0] += 1)
	bp.hull_damage = 75.0
	h.tick(0.5, false)
	assert_eq(_count("MSG_LEAK_FAST"), 1)
	assert_eq(fast[0], 1)


func test_save() -> void:
	var h: HullState = _hull(30.0)
	h.water_l = 321.0
	var d: Dictionary = h.to_dict()
	var n: HullState = _hull(30.0)
	n.from_dict(d)
	assert_almost_eq(n.water_l, 321.0, 1e-6)
