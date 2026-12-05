extends GutTest


func test_origin() -> void:
	var ll: Vector2 = GeoUtil.to_latlon(Vector2.ZERO)
	assert_almost_eq(ll.x, 15.0, 1e-12)
	assert_almost_eq(ll.y, -61.0, 1e-12)


func test_one_nm_north() -> void:
	var p := Vector2(0, -1852)
	assert_almost_eq(GeoUtil.to_lat_deg(p), 15.0 + 1852.0 / 110574.0, 1e-9)
	assert_almost_eq(GeoUtil.to_lon_deg(p), -61.0, 1e-9)
	# Vector2 form is single precision: about 1e-6 deg.
	var ll: Vector2 = GeoUtil.to_latlon(p)
	assert_almost_eq(ll.x, 15.0 + 1852.0 / 110574.0, 2e-6)


func test_round_trip() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i: int in range(10):
		var p := Vector2(rng.randf_range(-20000.0, 20000.0), rng.randf_range(-20000.0, 20000.0))
		var back: Vector2 = GeoUtil.from_latlon(GeoUtil.to_lat_deg(p), GeoUtil.to_lon_deg(p))
		assert_almost_eq(back.x, p.x, 0.001)
		assert_almost_eq(back.y, p.y, 0.001)
		# Single precision Vector2 round trip stays within 0.5 m.
		var ll: Vector2 = GeoUtil.to_latlon(p)
		var coarse: Vector2 = GeoUtil.from_latlon(ll.x, ll.y)
		assert_almost_eq(coarse.x, p.x, 0.5)
		assert_almost_eq(coarse.y, p.y, 0.5)
