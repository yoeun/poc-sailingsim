extends GutTest


func test_table_points() -> void:
	assert_almost_eq(Polars.speed_kn(12.0, 90.0), 6.7, 0.001)
	assert_almost_eq(Polars.speed_kn(12.0, 52.0), 5.99, 0.01)
	assert_almost_eq(Polars.speed_kn(14.0, 90.0), 6.95, 0.001)
	assert_almost_eq(Polars.speed_kn(25.0, 90.0), 7.4, 0.001)
	assert_almost_eq(Polars.speed_kn(12.0, 30.0), 0.0, 0.001)


func test_light_wind_and_symmetry() -> void:
	assert_almost_eq(Polars.speed_kn(3.0, 90.0), 5.5 * 0.5, 0.001)
	assert_almost_eq(Polars.speed_kn(12.0, -90.0), 6.7, 0.001)
	assert_almost_eq(Polars.speed_kn(12.0, 36.0), 5.6 * 0.5, 0.001)


func test_best_angles() -> void:
	assert_between(Polars.best_upwind_twa(12.0), 40.0, 48.0)
	assert_between(Polars.best_downwind_twa(12.0), 140.0, 170.0)
