extends GutTest

const Trimmer = preload("res://tests/helpers/test_trimmer.gd")
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"
const SEED: int = 7

var _amp_saved: float = 0.0
var _cfg: BoatConfig


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load(CONFIG_PATH) as BoatConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Wind.main = null


## A boat in steady wind from `from` (rad) at tws_kn, heading for twa_deg, with the trimmer on.
func _boat(tws_kn: float, twa_deg: float, start_kn: float, from: float = 0.0) -> Array:
	Wind.main = Wind.new(SEED, from, tws_kn * KN, 0.0)
	var bp := BoatPhysics.new(_cfg)
	var tr = Trimmer.new()
	tr.target_heading = Trimmer.heading_for_twa(from, twa_deg)
	tr.attach(bp)
	bp.heading = tr.target_heading
	bp.u = start_kn * KN
	return [bp, tr]


## Runs `seconds`; returns per-tick samples [sog kn, heel deg, rudder deg, leeway deg, heading].
func _run(bp: BoatPhysics, seconds: float) -> Array[PackedFloat32Array]:
	var out: Array[PackedFloat32Array] = []
	for i in 5:
		out.append(PackedFloat32Array())
	for i in roundi(seconds / DT):
		bp.step(DT)
		out[0].append(bp.sog / KN)
		out[1].append(rad_to_deg(bp.heel))
		out[2].append(rad_to_deg(bp.rudder))
		out[3].append(rad_to_deg(bp.leeway))
		out[4].append(bp.heading)
	return out


func _mean_tail(a: PackedFloat32Array, seconds: float) -> float:
	var n: int = mini(a.size(), roundi(seconds / DT))
	var s: float = 0.0
	for i in range(a.size() - n, a.size()):
		s += a[i]
	return s / float(n)


func _max(a: PackedFloat32Array) -> float:
	var m: float = -INF
	for x in a:
		m = maxf(m, x)
	return m


func test_polar_match() -> void:
	for twa: float in [52.0, 90.0, 135.0, 165.0]:
		var polar: float = Polars.speed_kn(12.0, twa)
		var bp: BoatPhysics = _boat(12.0, twa, 0.8 * polar)[0]
		var mean: float = _mean_tail(_run(bp, 240.0)[0], 60.0)
		assert_almost_eq(
			mean, polar, polar * 0.1, "12 kn TWA %d: %.2f kn vs polar %.2f" % [twa, mean, polar]
		)


func test_speed_cap() -> void:
	for tws: float in [16.0, 20.0, 24.0]:
		for twa: float in [60.0, 90.0, 120.0]:
			var arr: Array = _boat(tws, twa, 0.8 * Polars.speed_kn(tws, twa))
			var bp: BoatPhysics = arr[0]
			bp.reef = 2 if tws >= 21.0 else 1
			var top: float = _max(_run(bp, 150.0)[0])
			assert_lt(top, 7.6, "TWS %d TWA %d reef %d: top %.2f kn" % [tws, twa, bp.reef, top])


func test_overpowered_rounds_up() -> void:
	var arr: Array = _boat(25.0, 90.0, 6.0)
	var bp: BoatPhysics = arr[0]
	arr[1].trim_sheets = false
	bp.main_sheet = 0.1
	bp.jib_sheet = 0.1
	var start: float = bp.heading
	var max_heel: float = 0.0
	var max_up: float = 0.0
	for i in roundi(20.0 / DT):
		bp.step(DT)
		max_heel = maxf(max_heel, absf(rad_to_deg(bp.heel)))
		# Wind from starboard: rounding up turns the bow to starboard (heading grows).
		max_up = maxf(max_up, rad_to_deg(angle_difference(start, bp.heading)))
	assert_gt(max_heel, 30.0, "max heel %.1f" % max_heel)
	assert_gt(max_up, 15.0, "rounded up %.1f deg" % max_up)


func test_irons() -> void:
	Wind.main = Wind.new(SEED, 0.0, 15.0 * KN, 0.0)
	var bp := BoatPhysics.new(_cfg)
	bp.heading = 0.0
	bp.u = 3.0 * KN
	var low: float = INF
	for i in roundi(30.0 / DT):
		bp.step(DT)
		low = minf(low, bp.sog)
	assert_lt(low, 0.3, "lowest speed %.2f m/s" % low)


func test_heel_targets() -> void:
	var cases: Array[Vector3] = [Vector3(10.0, 8.0, 14.0), Vector3(16.0, 18.0, 25.0)]
	for c in cases:
		var bp: BoatPhysics = _boat(c.x, 43.0, 0.8 * Polars.speed_kn(c.x, 43.0))[0]
		var heel: float = absf(_mean_tail(_run(bp, 180.0)[1], 60.0))
		assert_between(heel, c.y, c.z, "TWS %d close-hauled heel %.1f" % [c.x, heel])


func test_leeway_and_helm() -> void:
	var bp: BoatPhysics = _boat(16.0, 43.0, 4.5)[0]
	var s: Array[PackedFloat32Array] = _run(bp, 180.0)
	var lee: float = absf(_mean_tail(s[3], 60.0))
	# Wind from starboard: leeward is port, so weather helm is a negative rudder.
	var helm: float = -_mean_tail(s[2], 60.0)
	var heel: float = absf(_mean_tail(s[1], 60.0))
	assert_between(lee, 3.0, 6.0, "leeway %.1f" % lee)
	assert_between(helm, 2.0, 6.0, "rudder to leeward %.1f" % helm)
	assert_between(heel, 15.0, 21.0, "heel %.1f" % heel)


func test_standstill_to_speed() -> void:
	var bp: BoatPhysics = _boat(12.0, 90.0, 0.0)[0]
	var goal: float = 0.9 * Polars.speed_kn(12.0, 90.0)
	var reached: float = -1.0
	for i in roundi(90.0 / DT):
		bp.step(DT)
		if bp.sog / KN >= goal:
			reached = float(i + 1) * DT
			break
	assert_between(reached, 30.0, 60.0, "90%% of polar after %.1f s" % reached)


func test_tack() -> void:
	var arr: Array = _boat(12.0, 43.0, 4.5)
	var bp: BoatPhysics = arr[0]
	var tr = arr[1]
	_run(bp, 60.0)
	# The P helm sails a little high under weather helm; aim off so the boat sails TWA 43.
	var off: float = deg_to_rad(43.0) - bp.twa
	tr.target_heading = wrapf(tr.target_heading - off, 0.0, TAU)
	var v0: float = _mean_tail(_run(bp, 90.0)[0], 10.0)
	var h0: float = bp.heading
	var new_heading: float = wrapf(Trimmer.heading_for_twa(0.0, -43.0) + off, 0.0, TAU)
	tr.helm = false
	bp.rudder_target = deg_to_rad(25.0)
	var t: float = 0.0
	var through: float = -1.0
	var turn_end: float = -1.0
	var back: float = -1.0
	var low: float = INF
	while t < 90.0:
		bp.step(DT)
		t += DT
		var kn: float = bp.sog / KN
		low = minf(low, kn)
		if through < 0.0 and bp.twa < 0.0:
			through = t
		if through > 0.0 and turn_end < 0.0:
			if absf(angle_difference(bp.heading, new_heading)) < deg_to_rad(5.0):
				turn_end = t
				tr.target_heading = new_heading
				tr.helm = true
		if turn_end > 0.0 and back < 0.0 and kn >= 0.9 * v0:
			back = t - turn_end
	var s: Array[PackedFloat32Array] = _run(bp, 20.0)
	var change: float = absf(rad_to_deg(angle_difference(h0, s[4][s[4].size() - 1])))
	assert_between(through, 4.0, 8.0, "bow through the wind after %.1f s" % through)
	assert_between(low / v0, 0.6, 0.8, "min speed %.2f of %.2f kn" % [low, v0])
	assert_between(back, 15.0, 30.0, "back to 90%% %.1f s after the turn" % back)
	assert_between(change, 85.0, 100.0, "heading change %.1f" % change)


func test_coasting() -> void:
	var arr: Array = _boat(8.0, 45.0, 6.0)
	var bp: BoatPhysics = arr[0]
	arr[1].trim_sheets = false
	bp.main_sheet = 1.0
	bp.jib_sheet = 1.0
	var slow: float = -1.0
	for i in roundi(120.0 / DT):
		bp.step(DT)
		if bp.sog / KN < 2.0:
			slow = float(i + 1) * DT
			break
	assert_between(slow, 40.0, 80.0, "under 2 kn after %.1f s" % slow)


func test_roll_period() -> void:
	Wind.main = Wind.new(SEED, 0.0, 0.0, 0.0)
	var bp := BoatPhysics.new(_cfg)
	bp.heel = deg_to_rad(10.0)
	var crossings: Array[float] = []
	var overshoots: int = 0
	var prev: float = bp.heel
	var prev_rate: float = 0.0
	for i in roundi(30.0 / DT):
		bp.step(DT)
		var t: float = float(i + 1) * DT
		if (prev > 0.0) != (bp.heel > 0.0):
			crossings.append(t)
		# A swing past zero peaks where heel_rate changes sign.
		if prev_rate != 0.0 and (prev_rate > 0.0) != (bp.heel_rate > 0.0):
			if absf(rad_to_deg(bp.heel)) > 0.5:
				overshoots += 1
		prev = bp.heel
		prev_rate = bp.heel_rate
	assert_gt(crossings.size(), 1, "crossings %s" % [crossings])
	if crossings.size() > 1:
		var period: float = 2.0 * (crossings[1] - crossings[0])
		assert_between(period, 3.0, 5.0, "roll period %.2f s" % period)
	assert_lte(overshoots, 2, "overshoots %d" % overshoots)


func test_floating() -> void:
	Wind.main = Wind.new(SEED, 0.0, 0.0, 0.0)
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 50.0
	for scale: float in [1.0, 7.0]:
		Waves.sea_scale = scale
		var bp := BoatPhysics.new(_cfg)
		bp.pos = Vector2(12.0, -30.0)
		for i in roundi(3.0 / DT):
			bp.step(DT)
		var water: float = Waves.height(bp.pos)
		assert_almost_eq(bp.vis_height, water, 0.05, "sea_scale %d" % scale)
	Waves.cfg().amp_scale = 0.0
	Waves.sea_scale = 1.0
	var flat := BoatPhysics.new(_cfg)
	var worst: float = 0.0
	for i in roundi(60.0 / DT):
		Waves.time += DT
		flat.step(DT)
		worst = maxf(worst, absf(flat.vis_height))
	assert_lt(worst, 0.1, "flat water bobbing %.3f m" % worst)


func test_substep_invariance() -> void:
	var a: BoatPhysics = _boat(12.0, 90.0, 5.0)[0]
	var start: Vector2 = a.pos
	for i in 600:
		a.step(1.0 / 60.0)
	var b: BoatPhysics = _boat(12.0, 90.0, 5.0)[0]
	for i in 150:
		b.step(1.0 / 15.0)
	var sailed: float = a.pos.distance_to(start)
	assert_gt(sailed, 20.0)
	assert_lt(a.pos.distance_to(b.pos), 0.01 * sailed, "a %s b %s" % [a.pos, b.pos])


func test_determinism_and_save() -> void:
	var arr: Array = _boat(14.0, 60.0, 4.0)
	var a: BoatPhysics = arr[0]
	_run(a, 30.0)
	var d: Dictionary = a.to_dict()
	var b := BoatPhysics.new(_cfg)
	b.from_dict(d)
	var tr = Trimmer.new()
	tr.target_heading = arr[1].target_heading
	tr.attach(b)
	var same: bool = true
	for i in roundi(60.0 / DT):
		a.step(DT)
		b.step(DT)
		if a.pos != b.pos or a.heading != b.heading or a.heel != b.heel or a.boom != b.boom:
			same = false
	assert_true(same, "restored boat diverged: %s vs %s" % [a.pos, b.pos])


func test_signs() -> void:
	Wind.main = Wind.new(SEED, 0.0, 0.0, 0.0)
	var bp := BoatPhysics.new(_cfg)
	bp.u = 5.0 * KN
	bp.rudder_target = deg_to_rad(10.0)
	for i in roundi(5.0 / DT):
		bp.step(DT)
	assert_gt(angle_difference(0.0, bp.heading), 0.05, "positive rudder turns clockwise")

	Wind.main = Wind.new(SEED, PI * 0.5, 12.0 * KN, 0.0)  # from the east = from starboard
	var b2 := BoatPhysics.new(_cfg)
	b2.main_sheet = 0.5
	b2.jib_sheet = 0.5
	for i in roundi(10.0 / DT):
		b2.step(DT)
	assert_gt(b2.twa, 0.0, "wind from starboard")
	assert_lt(b2.heel, 0.0, "heels to port")
	assert_lt(b2.boom, 0.0, "boom to port")
