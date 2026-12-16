extends GutTest

const KN: float = 0.514444

var _rng := RandomNumberGenerator.new()


func before_all() -> void:
	Waves.set_backend(&"gerstner")  # these tests are the Gerstner sea's own (#34)


func before_each() -> void:
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	Waves.shelter_fn = Callable()
	Waves.time = 0.0
	Waves.reset_phase()
	_rng.seed = 42


func after_all() -> void:
	before_each()
	Waves.reset_backend()


func _rand_p() -> Vector2:
	return Vector2(_rng.randf_range(-300.0, 300.0), _rng.randf_range(-300.0, 300.0))


func _target(tws: float) -> float:
	var c: WaterConfig = Waves.cfg()
	return clampf(pow(tws / c.ref_wind_mps, c.wind_exponent), c.sea_scale_min, c.sea_scale_max)


## GDScript port of the vertex displacement in shaders/ocean.gdshader, fed the same uniforms.
func _shader_disp(p: Vector2, t: float) -> Vector3:
	var steep: float = Waves.cfg().steepness
	var out := Vector3.ZERO
	var comps: Array[Vector4] = Waves.components_now()
	var lens := PackedFloat32Array()
	for w: Vector4 in comps:
		lens.append(w.w)
	var rates: Array[PackedFloat32Array] = GerstnerOcean.wave_rates(lens)
	for i in comps.size():
		var w: Vector4 = comps[i]
		var d := Vector2(w.x, w.y)
		var a: float = w.z
		var k: float = rates[0][i]
		var om: float = rates[1][i]
		var f: float = k * d.dot(p) - om * t + Waves.phase(i)
		var h: float = minf(steep / (4.0 * k), a)
		out += Vector3(d.x * h * cos(f), a * sin(f), d.y * h * cos(f))
	return out


func test_surface_consistency() -> void:
	for scale: float in [1.0, 7.0]:
		Waves.sea_scale = scale
		var worst: float = 0.0
		for i in 100:
			var p := _rand_p()
			Waves.time = _rng.randf_range(0.0, 600.0)
			var q: Vector2 = Waves.rest_point(p)
			var d: Vector3 = Waves.displacement(q)
			worst = maxf(worst, (q + Vector2(d.x, d.z)).distance_to(p))
		assert_lt(worst, 0.01, "sea_scale %s worst %s m" % [scale, worst])


func test_shader_parity() -> void:
	for scale: float in [1.0, 7.0]:
		Waves.sea_scale = scale
		for i in 100:
			var p := _rand_p()
			Waves.time = _rng.randf_range(0.0, 600.0)
			var a: float = Waves.displacement(p).y
			var b: float = _shader_disp(p, Waves.time).y
			assert_almost_eq(b, a, 0.01)


## Issue #117: height_slope() is height() and the slope of the same surface.
func test_height_slope() -> void:
	for scale: float in [0.15, 1.0, 7.0]:
		Waves.sea_scale = scale
		Waves.tide_m = 0.4
		var worst_h: float = 0.0
		var worst_s: float = 0.0
		var e: float = 0.02
		for i in 200:
			var p := _rand_p()
			Waves.time = _rng.randf_range(0.0, 600.0)
			var hs: Vector3 = Waves.height_slope(p)
			worst_h = maxf(worst_h, absf(hs.x - Waves.height(p)))
			var ex := Vector2(e, 0.0)
			var ez := Vector2(0.0, e)
			var fx: float = (Waves.height(p + ex) - Waves.height(p - ex)) / (2.0 * e)
			var fz: float = (Waves.height(p + ez) - Waves.height(p - ez)) / (2.0 * e)
			worst_s = maxf(worst_s, maxf(absf(hs.y - fx), absf(hs.z - fz)))
		Waves.tide_m = 0.0
		assert_lt(worst_h, 0.001, "sea_scale %s: height off by %s m" % [scale, worst_h])
		assert_lt(worst_s, 0.01, "sea_scale %s: slope off by %s" % [scale, worst_s])


func test_velocity_matches_derivative() -> void:
	Waves.sea_scale = 2.0
	for i in 20:
		var p := _rand_p()
		var t: float = _rng.randf_range(0.0, 600.0)
		Waves.time = t
		var v: Vector3 = Waves.velocity(p)
		Waves.time = t + 0.001
		var d1: Vector3 = Waves.displacement(p)
		Waves.time = t - 0.001
		var d0: Vector3 = Waves.displacement(p)
		var fd: Vector3 = (d1 - d0) / 0.002
		assert_lt((v - fd).length(), 0.01 * maxf(fd.length(), 0.01), "v %s fd %s" % [v, fd])


func test_normal_near_flat() -> void:
	Waves.sea_scale = 0.15
	for i in 20:
		Waves.time = _rng.randf_range(0.0, 600.0)
		var n: Vector3 = Waves.normal(_rand_p())
		assert_lt(rad_to_deg(n.angle_to(Vector3.UP)), 3.0)


func test_shallow_factor() -> void:
	assert_eq(Waves.shallow_factor(100.0, 34.0), 1.0)
	assert_almost_eq(Waves.shallow_factor(2.0, 34.0), 0.354, 0.001)
	assert_almost_eq(Waves.shallow_factor(2.0, 34.0), tanh(TAU / 34.0 * 2.0), 1e-9)
	assert_eq(Waves.shallow_factor(0.0, 34.0), 0.0)


func test_sea_state_ramp() -> void:
	for i in 7200:
		Waves.update_sea_state(1.0 / 60.0, 14.0, 0.0)
	assert_almost_eq(Waves.sea_scale, 1.0 + 3.0 * (1.0 - exp(-1.0)), 0.02)


func test_clamp() -> void:
	assert_almost_eq(_target(0.0), 0.15, 1e-9)
	assert_almost_eq(_target(30.0), 7.0, 1e-9)
	Waves.sea_scale = 0.15
	Waves.update_sea_state(1e6, 0.0, 0.0)
	assert_almost_eq(Waves.sea_scale, 0.15, 1e-6)
	Waves.update_sea_state(1e6, 30.0, 0.0)
	assert_almost_eq(Waves.sea_scale, 7.0, 1e-6)


func test_sea_direction() -> void:
	Waves.sea_dir = Vector2(1, 0)
	var t: float = 0.0
	while Waves.sea_dir.distance_to(Vector2(0, 1)) > 1e-4 and t < 100.0:
		Waves.update_sea_state(1.0 / 60.0, 7.0, 0.0)
		t += 1.0 / 60.0
	assert_almost_eq(t, 45.0, 1.0)
	assert_almost_eq(Waves.sea_dir.x, 0.0, 1e-3)
	assert_almost_eq(Waves.sea_dir.y, 1.0, 1e-3)
	for i in 600:
		Waves.update_sea_state(1.0 / 60.0, 7.0, 0.0)
	assert_almost_eq(Waves.sea_dir.y, 1.0, 1e-3)


func test_significant_wave_height() -> void:
	var winds: Array[float] = [6.0, 12.0, 18.0, 23.0]
	var expect: Array[float] = [0.2, 0.6, 1.2, 2.0]
	for i in winds.size():
		Waves.sea_scale = _target(winds[i] * KN)
		var n: int = 6000
		var s: float = 0.0
		var s2: float = 0.0
		for j in n:
			Waves.time = j * 0.1
			var h: float = Waves.height(Vector2.ZERO)
			s += h
			s2 += h * h
		var mean: float = s / n
		var hs: float = 4.0 * sqrt(maxf(s2 / n - mean * mean, 0.0))
		assert_almost_eq(hs, expect[i], expect[i] * 0.25, "%s kn Hs %s m" % [winds[i], hs])


func test_peak_period() -> void:
	var winds: Array[float] = [6.0, 12.0, 18.0, 23.0]
	var lo: Array[float] = [2.0, 3.0, 4.0, 5.0]
	for i in winds.size():
		Waves.sea_scale = _target(winds[i] * KN)
		var longest: float = 0.0
		for w: Vector4 in Waves.components_now():
			longest = maxf(longest, w.w)
		var period: float = sqrt(TAU * longest / Waves.G)
		assert_between(period, lo[i] - 0.1, lo[i] + 1.1, "%s kn period %s s" % [winds[i], period])


## Issue #45: a fast sea-state change late in a run keeps the surface at the anchor continuous
## (the phases are rebased), and the shader port still matches.
func test_phase_continuous_while_the_sea_changes() -> void:
	var dt: float = 1.0 / 60.0
	Waves.time = 3000.0
	Waves.sea_scale = 1.0
	Waves.phase_anchor = Vector2(120.0, -340.0)
	var prev: float = Waves.height(Waves.phase_anchor)
	var worst: float = 0.0
	for i in 1200:
		Waves.time += dt
		var wind: float = 7.0 + 10.0 * float(i) / 1200.0
		Waves.update_sea_state(dt * 20.0, wind, deg_to_rad(float(i) * 0.05))
		var h: float = Waves.height(Waves.phase_anchor)
		worst = maxf(worst, absf(h - prev))
		prev = h
	assert_gt(Waves.sea_scale, 3.0, "the sea did change")
	assert_lt(worst, 0.06, "largest height step per tick at the anchor %.3f m" % worst)
	for i in 20:
		var p := _rand_p()
		assert_almost_eq(_shader_disp(p, Waves.time).y, Waves.displacement(p).y, 0.01)
