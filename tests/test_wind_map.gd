extends GutTest
## Ticket 22: the baked tropical wind map, read through Wind.main.velocity_at (gustiness 0, so
## only the map changes the wind).

const REGION_PATH: String = "res://data/regions/tropical.tres"
const KN: float = 0.514444
const TWS_KN: float = 15.0
const SEED: int = 4242

var _r: RegionData


func before_all() -> void:
	_r = RegionLoader.load_region(REGION_PATH)


func after_all() -> void:
	RegionLoader.clear()
	Wind.main = null


func before_each() -> void:
	_set_wind(75.0)


func _set_wind(from_deg: float) -> void:
	RegionLoader.detach_wind()
	Wind.main = Wind.new(SEED, deg_to_rad(from_deg), TWS_KN * KN, 0.0)
	RegionLoader.attach_wind(Wind.main)


func _tws(p: Vector2) -> float:
	return Wind.main.velocity_at(p).length()


func _open_tws() -> float:
	return TWS_KN * KN


## The point `off_m` beyond island_id's shore along compass bearing bearing_deg from its centre.
func _off_shore(island_id: StringName, bearing_deg: float, off_m: float) -> Vector2:
	var d: IslandData = _r.island(island_id)
	var b: float = deg_to_rad(bearing_deg)
	var dir := Vector2(sin(b), -cos(b))
	var shore: float = 0.0  # the last land along the bearing within twice the radius
	for i: int in ceili(d.radius_m * 2.0 / 5.0):
		if Seabed.is_land(d.position + dir * (i * 5.0)):
			shore = i * 5.0
	return d.position + dir * (shore + off_m)


func test_map_is_loaded() -> void:
	assert_not_null(RegionLoader.wind_map)
	assert_true(RegionLoader.wind_map.is_loaded())
	assert_eq(RegionLoader.wind_map.cells_x, 125)
	assert_eq(Wind.main.extra_fields.size(), 1)


func test_lee_of_the_high_island() -> void:
	var p: Vector2 = _off_shore(&"mount_ashby", 255.0, 300.0)
	var ratio: float = _tws(p) / _open_tws()
	gut.p("Mount Ashby lee at 300 m: %.3f of open water" % ratio)
	assert_lt(ratio, 0.6, "TWS 300 m in Mount Ashby's lee drops at least 40%% (%.2f)" % ratio)


func test_low_cay_shadow_is_small() -> void:
	var p: Vector2 = _off_shore(&"cay_a", 255.0, 300.0)
	var drop: float = 1.0 - _tws(p) / _open_tws()
	gut.p("Little Cay lee at 300 m: drop %.3f" % drop)
	assert_between(drop, 0.05, 0.4, "Little Cay's lee drop at 300 m")


func test_open_water() -> void:
	var p := Vector2(3800.0, -3800.0)  # nothing upwind of it inside the region
	var s: Vector3 = RegionLoader.wind_map.sample(p, deg_to_rad(75.0))
	assert_almost_eq(s.x, 1.0, 0.01)
	assert_almost_eq(s.y, 0.0, 0.0001)
	assert_almost_eq(_tws(p) / _open_tws(), 1.0, 0.01)


func test_direction_blend() -> void:
	var wm: WindMap = RegionLoader.wind_map
	var p: Vector2 = _off_shore(&"mount_ashby", 260.0, 400.0)
	var a: float = wm.sample(p, deg_to_rad(67.5)).x
	var b: float = wm.sample(p, deg_to_rad(90.0)).x
	var m: float = wm.sample(p, deg_to_rad(80.0)).x
	assert_ne(a, b, "the two slots differ here")
	assert_between(m, minf(a, b), maxf(a, b))


func test_eddies_wander_in_the_lee_only() -> void:
	var lee: Vector2 = _off_shore(&"mount_ashby", 255.0, 300.0)
	var open := Vector2(3800.0, -3800.0)
	var lee_deg: float = _direction_range_deg(lee)
	var open_deg: float = _direction_range_deg(open)
	gut.p("direction range over 120 s: lee %.2f deg, open %.3f deg" % [lee_deg, open_deg])
	assert_between(lee_deg, 3.0, 10.0, "lee direction range over 120 s")
	assert_lt(open_deg, 0.5, "open water direction range over 120 s")


func _direction_range_deg(p: Vector2) -> float:
	var lo: float = INF
	var hi: float = -INF
	var ref: float = Wind.main.speed_from_at(p).y
	for i: int in 121:
		Wind.main.t = float(i)
		var d: float = rad_to_deg(angle_difference(ref, Wind.main.speed_from_at(p).y))
		lo = minf(lo, d)
		hi = maxf(hi, d)
	Wind.main.t = 0.0
	return hi - lo


func test_gap_or_headland_speed_up() -> void:
	var wm: WindMap = RegionLoader.wind_map
	var rect: Rect2 = _r.rect()
	var found := Vector2.INF
	for y: int in wm.cells_y:
		for x: int in wm.cells_x:
			var c: Vector2 = rect.position + Vector2(x + 0.5, y + 0.5) * WindMap.CELL_M
			if wm.sample(c, deg_to_rad(75.0)).x > 1.1:
				found = c
				break
		if found != Vector2.INF:
			break
	assert_ne(found, Vector2.INF, "some cell speeds the 075 deg wind up by over 10%")
	if found != Vector2.INF:
		assert_gt(_tws(found), 1.1 * _open_tws())


func test_sign_check() -> void:
	_set_wind(90.0)
	var west: Vector2 = _off_shore(&"mount_ashby", 270.0, 300.0)
	var east: Vector2 = _off_shore(&"mount_ashby", 90.0, 300.0)
	assert_lt(_tws(west) / _open_tws(), 0.8, "shadow west of Mount Ashby in an east wind")
	assert_gt(_tws(east) / _open_tws(), 0.95, "no shadow on its windward (east) side")


func test_outside_the_region_unchanged() -> void:
	var v := Vector2(3.0, -4.0)
	assert_eq(RegionLoader.wind_map.field(Vector2(9000.0, 0.0), 0.0, v), v)


func test_field_cost() -> void:
	var wm: WindMap = RegionLoader.wind_map
	var p: Vector2 = _off_shore(&"mount_ashby", 255.0, 300.0)
	var v := Vector2(-7.0, 2.0)
	var n: int = 20000
	var t0: int = Time.get_ticks_usec()
	for i: int in n:
		v = wm.field(p, float(i) * 0.01, v).normalized() * 7.5
	var us: float = float(Time.get_ticks_usec() - t0) / n
	gut.p("WindMap.field: %.2f us per call" % us)
	assert_lt(us, 20.0, "field cost (generous bound for debug builds and loaded machines)")


func test_clear_detaches_the_field() -> void:
	assert_eq(Wind.main.extra_fields.size(), 1)
	RegionLoader.detach_wind()
	assert_eq(Wind.main.extra_fields.size(), 0)
