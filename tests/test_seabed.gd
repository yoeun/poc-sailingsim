extends GutTest


func after_each() -> void:
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()


func _slope(p: Vector2) -> float:
	return 2.0 + p.x * 0.01


func test_stub_depth() -> void:
	assert_eq(Seabed.depth(Vector2(123, -456)), 50.0)


func test_depth_override() -> void:
	Seabed.depth_override = _slope
	assert_almost_eq(Seabed.depth(Vector2(100, 0)), 3.0, 1e-9)
	assert_almost_eq(Seabed.depth(Vector2(500, 7)), 7.0, 1e-9)
	Seabed.depth_override = Callable()
	assert_eq(Seabed.depth(Vector2(100, 0)), 50.0)


func test_stub_bottom() -> void:
	assert_eq(Seabed.bottom(Vector2(123, -456)), Seabed.Bottom.SAND)


func test_holding_factor() -> void:
	assert_eq(Seabed.holding_factor(Seabed.Bottom.SAND), 1.0)
	assert_eq(Seabed.holding_factor(Seabed.Bottom.MUD), 0.8)
	assert_eq(Seabed.holding_factor(Seabed.Bottom.CORAL), 0.4)
	assert_eq(Seabed.holding_factor(Seabed.Bottom.ROCK), 0.25)
	assert_eq(Seabed.holding_factor(Seabed.Bottom.WEED), 0.5)
	assert_eq(Seabed.holding_factor(Seabed.Bottom.LAND), 0.0)
