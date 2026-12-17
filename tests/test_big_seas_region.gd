extends GutTest
## Issue #118: the swell shelter baked for both regions: lees, calm harbours in every direction, and
## water left over the bottom in the largest hurricane.

const LARGE_M: float = 300.0  # an island this big throws a lee worth the name
const LEE_M: float = 120.0  # looked for this far off its shore
const HARBOUR_SEA_M: float = 30.0

var _weather: Weather


func before_all() -> void:
	Waves.set_backend(&"gerstner")
	_weather = Weather.new()
	add_child(_weather)


func after_all() -> void:
	_weather.free()
	Waves.stop_swell()
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	Waves.reset_backend()
	RegionLoader.clear()


func _regions() -> Array[RegionData]:
	var out: Array[RegionData] = []
	for id: StringName in RegionIndex.main().ids():
		out.append(load(RegionIndex.path_for(id)) as RegionData)
	return out


## The largest hurricane from compass direction dir, the wind waves at their highest.
func _hurricane(dir: int) -> void:
	Waves.start_swell(_weather, 1)
	_weather.locked = true
	_weather.set_kind_now(&"hurricane", dir * 22.5)
	Waves.update_swell(0.0, _weather)
	Waves.sea_scale = Waves.cfg().sea_scale_max


func _long_amp(p: Vector2) -> float:
	var s: float = 0.0
	for a: float in Waves.local_amps(p).slice(4):
		s += a
	return s


func test_lee_of_every_large_island() -> void:
	for r: RegionData in _regions():
		RegionLoader.load_data(r)
		var n: int = 0
		for d: IslandData in r.islands:
			if d.radius_m < LARGE_M:
				continue
			for dir: int in Seabed.SWELL_DIRS:
				var a: float = TAU * dir / Seabed.SWELL_DIRS + PI
				var to := Vector2(sin(a), -cos(a))
				# out along the waves' travel from the island's middle to its far shore
				var last: float = 0.0
				var s: float = 0.0
				while s < d.radius_m * 1.4:
					if Seabed.is_land(d.position + to * s):
						last = s
					s += 10.0
				if last == 0.0:
					continue
				var p: Vector2 = d.position + to * (last + LEE_M)
				if Seabed.is_land(p) or not r.rect().grow(-700.0).has_point(p):
					continue
				n += 1
				var v: float = Seabed.swell_shelter(p, dir)
				assert_lte(v, 0.5, "%s from %d: %.2f" % [d.id, dir, v])
		assert_gt(n, 10, "%s: lees looked at" % r.id)


func test_harbours_stay_calm_from_every_direction() -> void:
	var bake: GDScript = load("res://tools/bake_swell.gd")
	for r: RegionData in _regions():
		RegionLoader.load_data(r)
		var pts: PackedVector2Array = bake.harbour_points(r)
		assert_gt(pts.size(), 5)
		var worst: float = 0.0
		for dir: int in Seabed.SWELL_DIRS:
			_hurricane(dir)
			for p: Vector2 in pts:
				worst = maxf(worst, 2.0 * _long_amp(p))
		assert_lte(worst, 0.45, "%s: %.2f m trough to crest" % [r.id, worst])


func test_open_sea_is_open_and_the_border_has_no_step() -> void:
	for r: RegionData in _regions():
		RegionLoader.load_data(r)
		var e: Rect2 = r.rect()
		for dir: int in Seabed.SWELL_DIRS:
			for k: int in 20:
				var y: float = e.position.y + e.size.y * (k + 0.5) / 20.0
				assert_gt(Seabed.swell_shelter(Vector2(e.position.x + 5.0, y), dir), 0.98)
		assert_eq(Seabed.swell_shelter(e.end + Vector2(100, 0), 3), 1.0)


func test_troughs_leave_60_percent_of_the_water() -> void:
	for r: RegionData in _regions():
		RegionLoader.load_data(r)
		for dir: int in [0, 4, 10]:
			_hurricane(dir)
			var worst: float = 0.0
			var e: Rect2 = r.rect()
			var x: float = e.position.x
			while x < e.end.x:
				var y: float = e.position.y
				while y < e.end.y:
					var p := Vector2(x, y)
					var d: float = Seabed.depth(p)
					if d >= 10.0:
						var s: float = 0.0
						for a: float in Waves.local_amps(p):
							s += a
						worst = maxf(worst, s / d)
					y += 97.0
				x += 97.0
			assert_lte(worst, 0.4, "%s from %d: a trough takes %.2f" % [r.id, dir, worst])


func test_the_two_direction_texture() -> void:
	var r: RegionData = _regions()[0]
	RegionLoader.load_data(r)
	var img: Image = Seabed.swell_shelter_texture(2, 11).get_image()
	var p: Vector2 = Seabed.shelter_rect().position + Vector2(40.5, 61.5) * Seabed.SHELTER_CELL_M
	var c: Color = img.get_pixel(40, 61)
	assert_almost_eq(c.r, Seabed.swell_shelter(p, 2), 0.003)
	assert_almost_eq(c.g, Seabed.swell_shelter(p, 11), 0.003)
