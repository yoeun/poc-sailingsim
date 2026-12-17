extends GutTest

const KN: float = 0.514444

## Values recorded by running sim/wind.gd of commit 548aa93 (before #120's task 3) in a scratch
## script: Wind.new(42, 75 deg, 11 kn, 0.6), 20 steps of 37 s (set_target to 120 deg, 16 kn, 0.8
## before step 5), velocity_at the point (137 i - 1000, -211 i + 900) after step i.
const TODAYS_WIND: Array[Vector2] = [
	Vector2(-5.2605243, 1.6375910),
	Vector2(-6.0558925, 1.5392500),
	Vector2(-6.2873378, 1.8119019),
	Vector2(-5.2882748, 1.4429989),
	Vector2(-5.2668514, 1.8395699),
	Vector2(-7.0148935, -0.0035101),
	Vector2(-7.4228067, -3.1299000),
	Vector2(-6.9909291, -4.2893052),
	Vector2(-9.1624155, -4.9265103),
	Vector2(-7.8048201, -4.3457727),
	Vector2(-7.9052739, -3.6250536),
	Vector2(-7.0765738, -4.0853338),
	Vector2(-7.4515953, -3.7809477),
	Vector2(-9.3417425, -3.7449956),
	Vector2(-7.7017641, -3.4581265),
	Vector2(-7.0429697, -3.8762128),
	Vector2(-7.4681048, -3.3289771),
	Vector2(-6.9743648, -4.4100900),
	Vector2(-7.9108043, -3.8200586),
	Vector2(-7.7533369, -5.0003276),
]
const DT: float = 1.0 / 60.0


func _speeds_dirs(w: Wind, seconds: float, every: int) -> Array[PackedFloat32Array]:
	# Steps at DT and samples (speed, from) at the origin every `every` steps.
	var speeds := PackedFloat32Array()
	var froms := PackedFloat32Array()
	var n: int = roundi(seconds / DT)
	for i in n:
		w.step(DT)
		if (i + 1) % every == 0:
			var sf: Vector2 = w.speed_from_at(Vector2.ZERO)
			speeds.append(sf.x)
			froms.append(sf.y)
	return [speeds, froms]


func _mean(a: PackedFloat32Array, from: int, to: int) -> float:
	var s: float = 0.0
	for i in range(from, to):
		s += a[i]
	return s / float(to - from)


func _running_mean(a: PackedFloat32Array, win: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var s: float = 0.0
	for i in a.size():
		s += a[i]
		if i >= win:
			s -= a[i - win]
		if i >= win - 1:
			out.append(s / float(win))
	return out


## Circular running mean of angles; out[i] covers samples i..i+win-1.
func _running_mean_dir(a: PackedFloat32Array, win: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var s := Vector2.ZERO
	for i in a.size():
		s += Vector2(cos(a[i]), sin(a[i]))
		if i >= win:
			s -= Vector2(cos(a[i - win]), sin(a[i - win]))
		if i >= win - 1:
			out.append(atan2(s.y, s.x))
	return out


func test_determinism() -> void:
	var a := Wind.new(42, deg_to_rad(75), 11 * KN)
	var b := Wind.new(42, deg_to_rad(75), 11 * KN)
	var c := Wind.new(43, deg_to_rad(75), 11 * KN)
	var p := Vector2(100, -200)
	var same := true
	var differs := false
	for i in roundi(600.0 / DT):
		a.step(DT)
		b.step(DT)
		c.step(DT)
		var va: Vector2 = a.velocity_at(p)
		if va != b.velocity_at(p):
			same = false
		if va != c.velocity_at(p):
			differs = true
	assert_true(same, "same seed gives the same wind")
	assert_true(differs, "a different seed gives a different wind")


func test_ramp() -> void:
	var w := Wind.new(1, 0.0, 5.0)
	w.set_target(deg_to_rad(90), 10.0, 0.6)
	for i in roundi(45.0 / DT):
		w.step(DT)
	assert_almost_eq(rad_to_deg(w.base_from), 45.0, 0.1)
	assert_almost_eq(w.base_speed, 7.5, 0.1)
	for i in roundi(45.0 / DT):
		w.step(DT)
	assert_almost_eq(rad_to_deg(w.base_from), 90.0, 0.1)
	assert_almost_eq(w.base_speed, 10.0, 0.1)
	# 350 -> 10 goes through 0, not 180.
	var w2 := Wind.new(1, deg_to_rad(350), 5.0)
	w2.set_target(deg_to_rad(10), 5.0, 0.6)
	var max_off: float = 0.0
	for i in roundi(90.0 / DT):
		w2.step(DT)
		max_off = maxf(max_off, absf(angle_difference(0.0, w2.base_from)))
	assert_lt(rad_to_deg(max_off), 10.01, "ramp stays near north")
	assert_almost_eq(rad_to_deg(angle_difference(0.0, w2.base_from)), 10.0, 0.1)


func test_ramp_restarts_from_current() -> void:
	var w := Wind.new(1, 0.0, 5.0)
	w.set_target(0.0, 10.0, 0.6)
	for i in roundi(45.0 / DT):
		w.step(DT)
	w.set_target(0.0, 5.0, 0.6)
	w.step(DT)
	assert_almost_eq(w.base_speed, 7.5, 0.1)


func test_height() -> void:
	var v: Vector2 = Wind.at_height(Vector2(10, 0), 6.0)
	assert_almost_eq(v.x, 9.296, 0.001)
	assert_almost_eq(v.y, 0.0, 0.001)


func test_spec_acceptance_sunny() -> void:
	var base: float = 11 * KN
	var w := Wind.new(Game.rng_seed(Game.RNG_WIND), deg_to_rad(75), base, 0.6)
	var sd: Array[PackedFloat32Array] = _speeds_dirs(w, 1800.0, 1)
	var speeds: PackedFloat32Array = sd[0]
	var froms: PackedFloat32Array = sd[1]
	var peak: float = 0.0
	for s in speeds:
		peak = maxf(peak, s)
	assert_lt(peak, 1.4 * base, "peak speed under 1.4 x base")
	var per: int = 600  # 10 s at 60 Hz
	var worst: float = 0.0
	for blk in speeds.size() / per:
		var acc := Vector2.ZERO
		for i in range(blk * per, (blk + 1) * per):
			acc += Vector2(cos(froms[i]), sin(froms[i]))
		worst = maxf(worst, absf(angle_difference(deg_to_rad(75), atan2(acc.y, acc.x))))
	assert_lt(rad_to_deg(worst), 20.0, "10 s mean direction within 20 deg of base")


func test_gusts_travel_downwind() -> void:
	var speed: float = 5.0  # 100 m takes exactly 20 s = 1200 steps
	var w := Wind.new(42, deg_to_rad(75), speed, 0.6)
	var a: float = deg_to_rad(75) + PI
	var p: Vector2 = 100.0 * Vector2(sin(a), -cos(a))
	var lag: int = roundi(100.0 / speed / DT)
	var origin := PackedFloat32Array()
	var down := PackedFloat32Array()
	for i in roundi(300.0 / DT):
		w.step(DT)
		origin.append(w.gust_at(Vector2.ZERO))
		down.append(w.gust_at(p))
	var tol: float = 0.01 * w.config.gust_amp * w.gustiness
	var worst: float = 0.0
	var moving: bool = false
	for i in range(lag, origin.size()):
		worst = maxf(worst, absf(down[i] - origin[i - lag]))
		if absf(down[i] - origin[i]) > tol:
			moving = true
	assert_lt(worst, tol, "downwind gust = origin gust 20 s earlier")
	assert_true(moving, "gust field is not uniform in space")


func test_save_load() -> void:
	var a := Wind.new(42, deg_to_rad(75), 11 * KN)
	a.set_target(deg_to_rad(120), 8.0, 0.9)
	for i in roundi(300.0 / DT):
		a.step(DT)
	a.set_target(deg_to_rad(40), 4.0, 0.7)
	for i in roundi(30.0 / DT):
		a.step(DT)
	var b := Wind.new(42, 0.0, 1.0)
	b.from_dict(a.to_dict())
	var p := Vector2(-50, 300)
	var same := true
	for i in roundi(60.0 / DT):
		a.step(DT)
		b.step(DT)
		if a.velocity_at(p) != b.velocity_at(p):
			same = false
	assert_true(same, "loaded wind continues identically")


func test_extra_fields_applied() -> void:
	var w := Wind.new(42, 0.0, 5.0)
	var v0: Vector2 = w.velocity_at(Vector2.ZERO)
	w.extra_fields.append(func(_p: Vector2, _t: float, v: Vector2) -> Vector2: return v * 0.5)
	assert_almost_eq(w.velocity_at(Vector2.ZERO).x, v0.x * 0.5, 1e-5)
	assert_almost_eq(w.velocity_at(Vector2.ZERO).y, v0.y * 0.5, 1e-5)


func test_behaviour_targets_partly_cloudy() -> void:
	var w := Wind.new(Game.rng_seed(Game.RNG_WIND), deg_to_rad(75), 12 * KN, 0.8)
	var sd: Array[PackedFloat32Array] = _speeds_dirs(w, 1800.0, 6)  # 10 Hz
	var speeds: PackedFloat32Array = sd[0]
	var froms: PackedFloat32Array = sd[1]
	var hz: int = 10
	var block: int = 600 * hz
	var m3: PackedFloat32Array = _running_mean(speeds, 3 * hz)  # m3[i] ends at sample i + 29
	var starts: Array[int] = []
	for blk in speeds.size() / block:
		var mean10: float = _mean(speeds, blk * block, (blk + 1) * block)
		var mx: float = 0.0
		var in_gust: bool = false
		for i in range(blk * block, (blk + 1) * block):
			var j: int = i - 3 * hz + 1
			if j < 0:
				continue
			mx = maxf(mx, m3[j])
			if not in_gust and m3[j] > 1.12 * mean10:
				in_gust = true
				starts.append(i)
			elif in_gust and m3[j] < 1.05 * mean10:
				in_gust = false
		var gf: float = mx / mean10
		gut.p("block %d gust factor %.3f" % [blk, gf])
		assert_between(gf, 1.2, 1.5, "gust factor block %d" % blk)
	assert_gt(starts.size(), 1, "some gusts")
	var interval: float = 0.0
	if starts.size() > 1:
		interval = float(starts[-1] - starts[0]) / float(starts.size() - 1) / float(hz)
	gut.p("gust starts %d, mean interval %.1f s" % [starts.size(), interval])
	assert_between(interval, 30.0, 120.0, "mean interval between gusts")
	var dm: PackedFloat32Array = _running_mean_dir(froms, 60 * hz)
	var win: int = 180 * hz
	var swings: float = 0.0
	var count: int = 0
	for k in dm.size() / win:
		var lo: float = INF
		var hi: float = -INF
		for i in range(k * win, (k + 1) * win):
			var d: float = rad_to_deg(angle_difference(deg_to_rad(75), dm[i]))
			lo = minf(lo, d)
			hi = maxf(hi, d)
		swings += hi - lo
		count += 1
	var swing: float = swings / float(count)
	gut.p("mean direction swing per 3 min %.1f deg" % swing)
	assert_between(swing, 5.0, 15.0, "direction swing")


func test_no_pattern_is_todays_wind() -> void:
	var w := Wind.new(42, deg_to_rad(75.0), 11.0 * KN, 0.6)
	assert_null(w.pattern, "no pattern unless one is attached")
	for i in 20:
		if i == 5:
			w.set_target(deg_to_rad(120.0), 16.0 * KN, 0.8)
		w.step(37.0)
		var v: Vector2 = w.velocity_at(Vector2(137.0 * i - 1000.0, -211.0 * i + 900.0))
		assert_almost_eq(v.x, TODAYS_WIND[i].x, 2e-6, "x at step %d" % i)
		assert_almost_eq(v.y, TODAYS_WIND[i].y, 2e-6, "y at step %d" % i)
