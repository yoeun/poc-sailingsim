extends GutTest
## Issue #96: sail camber. A sheeted, cambered sail draws at AoA 0; a free sail feathers.

const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"

var _cfg: BoatConfig


func before_all() -> void:
	_cfg = load(CONFIG_PATH) as BoatConfig


func test_sheeted_sail_lifts_at_aoa_0() -> void:
	assert_gt(_cfg.sail_camber_deg, 0.0, "camber configured")
	var held: float = SailCoeffs.camber_for_slack(
		_cfg.sail_camber_deg, 0.0, _cfg.sail_camber_fade_deg
	)
	assert_almost_eq(held, _cfg.sail_camber_deg, 1e-6, "full camber when the sheet holds")
	var cl: float = SailCoeffs.cl_cd(0.0, _cfg.main_cl_max, held).x
	assert_gt(cl, 0.1 * _cfg.main_cl_max, "C_L %.3f at AoA 0" % cl)
	assert_lt(SailCoeffs.zero_lift_deg(held), 0.0, "negative zero-lift angle")
	var a0: float = deg_to_rad(SailCoeffs.zero_lift_deg(held))
	assert_almost_eq(SailCoeffs.cl_cd(a0, _cfg.main_cl_max, held).x, 0.0, 1e-4)


func test_free_sail_feathers() -> void:
	var free: float = SailCoeffs.camber_for_slack(
		_cfg.sail_camber_deg, _cfg.sail_camber_fade_deg, _cfg.sail_camber_fade_deg
	)
	assert_eq(free, 0.0, "no camber once the sheet is slack")
	assert_almost_eq(SailCoeffs.cl_cd(0.0, _cfg.main_cl_max, free).x, 0.0, 1e-6)


func test_trimmed_and_stalled_unchanged_shape() -> void:
	var c: float = _cfg.sail_camber_deg
	# At and above ATTACHED_DEG the curve is the flat sail's.
	for deg: float in [20.0, 25.0, 35.0]:
		var a: float = deg_to_rad(deg)
		assert_almost_eq(SailCoeffs.cl_cd(a, 1.4, c), SailCoeffs.cl_cd(a, 1.4), Vector2.ONE * 1e-6)
	# Lift never falls as AoA rises through the attached range.
	var prev: float = -INF
	for i in 21:
		var cl: float = SailCoeffs.cl_cd(deg_to_rad(float(i)), 1.4, c).x
		assert_gte(cl, prev - 1e-6, "AoA %d" % i)
		prev = cl


func test_free_boat_sail_has_no_camber() -> void:
	Wind.main = Wind.new(7, 0.0, 8.0 * 0.514444, 0.0)
	var bp := BoatPhysics.new(_cfg)
	bp.heading = deg_to_rad(-45.0)
	bp.u = 3.0
	bp.main_sheet = 1.0
	bp.jib_sheet = 1.0
	for i in 120:
		bp.step(1.0 / 60.0)
	assert_eq(bp.main_camber_deg, 0.0, "eased main is free")
	assert_eq(bp.jib_camber_deg, 0.0, "eased jib is free")
	Wind.main = null
