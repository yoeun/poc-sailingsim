extends GutTest
## Ticket 45: every wave backend meets the Waves contract of ticket 02, and the FFT backend's
## CPU waves (physics) agree with the full spectrum the GPU draws.

const KN: float = 0.514444
const BACKENDS: Array[StringName] = [&"gerstner", &"fft"]
const WINDS_KN: Array[float] = [6.0, 12.0, 18.0, 23.0]
const HS_EXPECT: Array[float] = [0.2, 0.6, 1.2, 2.0]
const BOAT := Vector2(37.0, -12.0)
const AGREE_SAMPLES: int = 16

var _rng := RandomNumberGenerator.new()
var _game_seed: int = 0


func before_all() -> void:
	_game_seed = Game.seed


func before_each() -> void:
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0.6, 0.8)
	Waves.shelter_fn = Callable()
	Waves.time = 0.0
	Seabed.depth_override = Callable()
	Game.seed = _game_seed
	_rng.seed = 45


func after_all() -> void:
	before_each()
	Waves.sea_dir = Vector2(0, 1)
	Waves.reset_backend()


func _scale_for(kn: float) -> float:
	var c: WaterConfig = Waves.cfg()
	return clampf(pow(kn * KN / c.ref_wind_mps, c.wind_exponent), c.sea_scale_min, c.sea_scale_max)


func _hs_at(p: Vector2, n: int, dt: float) -> float:
	var s: float = 0.0
	var s2: float = 0.0
	for j in n:
		Waves.time = 50.0 + j * dt
		var h: float = Waves.height(p)
		s += h
		s2 += h * h
	var mean: float = s / n
	return 4.0 * sqrt(maxf(s2 / n - mean * mean, 0.0))


func test_heights_finite() -> void:
	for b: StringName in BACKENDS:
		Waves.set_backend(b)
		for scale: float in [0.15, 1.0, 7.0]:
			Waves.sea_scale = scale
			for i in 100:
				var p := Vector2(_rng.randf_range(-5000, 5000), _rng.randf_range(-5000, 5000))
				Waves.time = _rng.randf_range(0.0, 36000.0)
				var h: float = Waves.height(p)
				var v: Vector3 = Waves.velocity(p)
				var n: Vector3 = Waves.normal(p)
				assert_true(is_finite(h) and v.is_finite() and n.is_finite(), "%s %s" % [b, p])
				assert_lt(absf(h), 4.0 * Waves.significant_height() + 0.5, "%s height %s" % [b, h])


func test_hs_targets() -> void:
	for b: StringName in BACKENDS:
		Waves.set_backend(b)
		for i in WINDS_KN.size():
			Waves.sea_scale = _scale_for(WINDS_KN[i])
			var hs: float = _hs_at(BOAT, 4000, 0.15)
			gut.p("%s %s kn: Hs %.3f m (expect %.2f +/- 25%%)" % [b, WINDS_KN[i], hs, HS_EXPECT[i]])
			assert_almost_eq(
				hs, HS_EXPECT[i], HS_EXPECT[i] * 0.25, "%s %s kn Hs %s" % [b, WINDS_KN[i], hs]
			)


func test_deterministic_from_seed() -> void:
	for b: StringName in BACKENDS:
		var pts: Array[Vector2] = []
		var times: Array[float] = []
		for i in 20:
			pts.append(Vector2(_rng.randf_range(-800, 800), _rng.randf_range(-800, 800)))
			times.append(_rng.randf_range(0.0, 3600.0))
		Waves.set_backend(b)
		var first: Array[float] = []
		for i in pts.size():
			Waves.time = times[i]
			first.append(Waves.height(pts[i]))
		Waves.set_backend(b)  # a fresh backend from the same seed
		for i in pts.size():
			Waves.time = times[i]
			assert_eq(Waves.height(pts[i]), first[i], "%s not reproducible" % b)
		if b == &"fft":
			Game.seed = _game_seed + 1
			(Waves.backend() as FftBackend).refresh_seed()
			var same: int = 0
			for i in pts.size():
				Waves.time = times[i]
				if is_equal_approx(Waves.height(pts[i]), first[i]):
					same += 1
			assert_lt(same, 3, "another seed gives another sea")
			Game.seed = _game_seed


func test_shelter_reduces_amplitude() -> void:
	for b: StringName in BACKENDS:
		Waves.set_backend(b)
		Waves.sea_scale = 2.0
		var open_hs: float = _hs_at(BOAT, 1500, 0.2)
		Waves.shelter_fn = func(_p: Vector2) -> float: return 0.3
		var sheltered: float = _hs_at(BOAT, 1500, 0.2)
		Waves.shelter_fn = Callable()
		assert_almost_eq(sheltered / open_hs, 0.3, 0.06, "%s shelter ratio" % b)


func test_shallow_water_reduces_amplitude() -> void:
	for b: StringName in BACKENDS:
		Waves.set_backend(b)
		Waves.sea_scale = 2.0
		var open_hs: float = _hs_at(BOAT, 1500, 0.2)
		Seabed.depth_override = func(_p: Vector2) -> float: return 1.5
		var shallow: float = _hs_at(BOAT, 1500, 0.2)
		Seabed.depth_override = Callable()
		assert_lt(shallow, open_hs * 0.6, "%s: 1.5 m of water damps the waves" % b)


## Visual surface (every spectrum cell, as the GPU sums it) against the CPU waves the physics
## floats on, at the boat: RMS height difference within 10% of Hs at each sea state.
func test_fft_visual_matches_physics() -> void:
	Waves.set_backend(&"fft")
	var fb := Waves.backend() as FftBackend
	for i in WINDS_KN.size():
		Waves.sea_scale = _scale_for(WINDS_KN[i])
		var hs: float = Waves.significant_height()
		var se: float = 0.0
		var worst: float = 0.0
		for j in AGREE_SAMPLES:
			var t: float = 40.0 + j * 37.3
			Waves.time = t
			var cpu: float = Waves.height(BOAT)
			var q: Vector2 = BOAT
			for k in 4:
				var d: Vector3 = fb.full_displacement(q, t)
				q = BOAT - Vector2(d.x, d.z)
			var vis: float = fb.full_displacement(q, t).y
			se += (vis - cpu) * (vis - cpu)
			worst = maxf(worst, absf(vis - cpu))
		var rms: float = sqrt(se / AGREE_SAMPLES)
		(
			gut
			. p(
				(
					"%s kn: Hs %.2f m, visual-CPU rms %.3f m (%.1f%% of Hs), worst %.3f m, CPU share %.2f"
					% [WINDS_KN[i], hs, rms, 100.0 * rms / hs, worst, fb.cpu_fraction]
				)
			)
		)
		assert_lt(rms, 0.1 * hs, "%s kn rms %s m vs Hs %s m" % [WINDS_KN[i], rms, hs])
