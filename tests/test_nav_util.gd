extends GutTest
## Issue #53: bearings, magnetic conversion, distance, VMG and ETA (real and game time at both
## day rates).

var _rate: float
var _game: float


func before_each() -> void:
	_rate = Clock.day_rate
	_game = Clock.game_time
	Seabed.unload()


func after_each() -> void:
	Clock.day_rate = _rate
	Clock.game_time = _game


func test_bearing_true() -> void:
	assert_almost_eq(NavUtil.bearing_true_deg(Vector2.ZERO, Vector2(0, -100)), 0.0, 1e-4)
	assert_almost_eq(NavUtil.bearing_true_deg(Vector2.ZERO, Vector2(100, 0)), 90.0, 1e-4)
	assert_almost_eq(NavUtil.bearing_true_deg(Vector2.ZERO, Vector2(0, 100)), 180.0, 1e-4)
	assert_almost_eq(NavUtil.bearing_true_deg(Vector2.ZERO, Vector2(-100, 0)), 270.0, 1e-4)


func test_magnetic() -> void:
	assert_almost_eq(NavUtil.variation_deg(), -12.0, 1e-6)
	assert_almost_eq(NavUtil.to_magnetic_deg(254.0), 266.0, 1e-4)
	assert_almost_eq(NavUtil.to_magnetic_deg(355.0), 7.0, 1e-4)
	assert_eq(NavUtil.magnetic_text(deg_to_rad(254.0)), "266°M")


func test_distance_nm() -> void:
	assert_almost_eq(NavUtil.distance_nm(Vector2.ZERO, Vector2(1852, 0)), 1.0, 1e-6)


func test_vmg() -> void:
	var dest := Vector2(0, -1000)
	assert_almost_eq(NavUtil.vmg_to(Vector2.ZERO, Vector2(0, -3), dest), 3.0, 1e-5)
	assert_almost_eq(NavUtil.vmg_to(Vector2.ZERO, Vector2(3, 0), dest), 0.0, 1e-5)


func test_eta_real_and_game() -> void:
	var eta: float = NavUtil.eta_real_s(1852.0, 1852.0 / 900.0)
	assert_almost_eq(eta, 900.0, 1e-3)
	assert_almost_eq(NavUtil.eta_real_s(1852.0, 4.0 * 0.514444), 900.0, 0.5)
	assert_eq(NavUtil.eta_real_s(1000.0, 0.05), INF)
	Clock.game_time = 10.0 * 3600.0
	Clock.day_rate = 12.0
	assert_almost_eq(NavUtil.eta_game_time(eta), Clock.game_time + 10800.0, 1e-2)
	Clock.day_rate = 24.0
	assert_almost_eq(NavUtil.eta_game_time(eta), Clock.game_time + 21600.0, 1e-2)


func test_format_clock() -> void:
	Clock.game_time = 15.0 * 3600.0  # day 1, 15:00
	assert_eq(NavUtil.format_clock(15.0 * 3600.0 + 40.0 * 60.0), "15:40")
	assert_eq(NavUtil.format_clock(2.0 * 86400.0 + 15.0 * 3600.0 + 40.0 * 60.0), "Day 3, 15:40")


func test_distance_text() -> void:
	assert_eq(ObjectivePill.distance_text(3334.0), "1.8 nm")
	assert_eq(ObjectivePill.distance_text(300.0), "300 m")
	assert_eq(ObjectivePill.distance_text(338.0), "340 m")
