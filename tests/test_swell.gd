extends GutTest
## Issue #118: big seas. The weather kind sets the long waves (Swell), they add to the wind waves
## in the Gerstner sea, and with big seas off the sea is exactly the one from before.

const KN: float = 0.514444
const H: float = 3600.0
const OPEN_M: float = 60.0
const KINDS: Array[StringName] = [
	&"sunny", &"partly_cloudy", &"cloudy", &"rain", &"stormy", &"hurricane"
]
## Section 5.1, largest wave (m) and period (s); the hurricane at its maximum.
const TABLE: Dictionary = {
	&"sunny": [1.2, 8.0],
	&"partly_cloudy": [1.5, 8.0],
	&"cloudy": [1.8, 8.5],
	&"rain": [2.7, 9.5],
	&"stormy": [9.0, 12.0],
	&"hurricane": [30.0, 16.0],
}

var _clock: Dictionary
var _wind: Wind
var _rng := RandomNumberGenerator.new()


func before_all() -> void:
	Waves.set_backend(&"gerstner")


func before_each() -> void:
	_clock = Clock.to_dict()
	_wind = Wind.main
	Wind.main = Wind.new(7, deg_to_rad(75.0), 11.0 * KN, 0.6)
	Clock.game_time = 8.0 * H
	_reset_sea()
	Seabed.depth_override = func(_p: Vector2) -> float: return OPEN_M
	_rng.seed = 118


func after_each() -> void:
	Clock.from_dict(_clock)
	Wind.main = _wind
	Seabed.depth_override = Callable()
	_reset_sea()


func after_all() -> void:
	Waves.reset_backend()


func _reset_sea() -> void:
	Waves.swell = null
	Waves.swell_shelter_fn = Callable()
	Waves.shelter_fn = Callable()
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	Waves.time = 0.0
	Waves.tide_m = 0.0
	Waves.phase_anchor = Vector2.ZERO
	Waves.reset_phase()


func _weather() -> Weather:
	var w := Weather.new()
	add_child_autofree(w)
	w.setup(1234 + Game.RNG_WEATHER)
	return w


## The sea of kind `id` forced on, the wind waves settled at the kind's own wind.
func _force(id: StringName) -> Weather:
	var w := _weather()
	Waves.start_swell(w, 1)
	w.locked = true
	w.set_kind_now(id, 90.0)
	Waves.sea_scale = Swell.wind_sea_scale(w.target.wind_kn)
	Waves.update_swell(0.0, w)
	return w


func _rand_p(r: float = 400.0) -> Vector2:
	return Vector2(_rng.randf_range(-r, r), _rng.randf_range(-r, r))


func _amp_sum(p: Vector2) -> float:
	var s: float = 0.0
	for a: float in Waves.local_amps(p):
		s += a
	return s


# --- off ---


func test_off_is_exactly_the_old_sea() -> void:
	Seabed.depth_override = Callable()
	var want: String = FileAccess.get_file_as_string(SeaProbe.FIXTURE).strip_edges()
	assert_eq(want.length(), SeaProbe.N * 7 * 16)
	assert_true(SeaProbe.sample() == want, "every height, velocity and normal bit for bit")


func test_eight_components_the_long_ones_empty_when_off() -> void:
	var c: Array[Vector4] = Waves.components_now()
	assert_eq(c.size(), 8)
	for i: int in range(4, 8):
		assert_eq(c[i].z, 0.0)
		assert_gt(c[i].w, 0.0)


# --- the table (5.1) ---


func test_kinds_hold_the_table() -> void:
	var w := _weather()
	for id: StringName in KINDS:
		assert_almost_eq(w.kind(id).sea_period_s, float(TABLE[id][1]), 1e-6, str(id))
	assert_eq(w.kind(&"hurricane").sea_height_m, 18.0)
	assert_eq(w.kind(&"hurricane").sea_height_max_m, 30.0)


func test_each_kind_has_its_largest_wave_in_60_m() -> void:
	for id: StringName in KINDS:
		_force(id)
		var h: float = 2.0 * _amp_sum(Vector2.ZERO)
		var want: float = TABLE[id][0]
		assert_almost_eq(h, want, want * 0.05, "%s largest wave %.2f m" % [id, h])


func test_period_and_shares_of_the_two_long_waves() -> void:
	_force(&"stormy")
	var c: Array[Vector4] = Waves.components_now()
	var set_i: int = 4 + 2 * Waves.swell.active
	var main: Vector4 = c[set_i]
	var second: Vector4 = c[set_i + 1]
	assert_almost_eq(main.w, Waves.G * 144.0 / TAU, 0.01)
	assert_almost_eq(second.w, main.w * 0.64, 0.01)
	assert_almost_eq(main.z / (main.z + second.z), 0.74, 1e-6)
	var turn: float = Vector2(main.x, main.y).angle_to(Vector2(second.x, second.y))
	assert_almost_eq(absf(rad_to_deg(turn)), 22.5, 1e-3)
	# the sea comes from 090: it travels west
	assert_almost_eq(Vector2(main.x, main.y).distance_to(Vector2(-1, 0)), 0.0, 1e-5)


## Crest to trough at fixed points over 2 h of wave time: a wave of 100 ft goes by.
func test_a_hundred_foot_wave_passes_a_fixed_point() -> void:
	_force(&"hurricane")
	var best: float = 0.0
	for p: Vector2 in [Vector2.ZERO, Vector2(37, -81), Vector2(-150, 60), Vector2(210, 190)]:
		var lo: float = INF
		var hi: float = -INF
		for i: int in 7200 * 2:
			Waves.time = i * 0.5
			var h: float = Waves.height(p)
			lo = minf(lo, h)
			hi = maxf(hi, h)
		gut.p("at %s: largest %.1f m" % [p, hi - lo])
		best = maxf(best, hi - lo)
	assert_almost_eq(best, 30.0, 1.5)


func test_local_wind_does_not_change_the_long_waves() -> void:
	_force(&"stormy")
	var before: Array[Vector4] = Waves.components_now().slice(4)
	var h: float = Waves.swell_height(Vector2(50, 60))
	for i: int in 600:
		Waves.update_sea_state(1.0, 3.0, deg_to_rad(200.0))
	assert_eq(Waves.components_now().slice(4), before)
	assert_eq(Waves.swell_height(Vector2(50, 60)), h)


# --- hurricane strength ---


func test_hurricane_strength_comes_from_the_seed_and_the_start() -> void:
	var w := _weather()
	var k: WeatherKind = w.kind(&"hurricane")
	var seen: Dictionary = {}
	for i: int in 20:
		var h: float = Swell.kind_height(k, float(i) * 3.0 * H, 5)
		assert_between(h, 18.0, 30.0)
		assert_eq(h, Swell.kind_height(k, float(i) * 3.0 * H, 5))
		seen[snappedf(h, 0.01)] = true
	assert_gt(seen.size(), 15, "they differ")
	assert_eq(Swell.kind_height(k, NAN, 5), 30.0, "forced weather is the maximum")


# --- from one weather to the next (5.2) ---


## A weather whose plan is `steps` ([kind, hours from now, wind_from]) and nothing else.
func _planned(steps: Array) -> Weather:
	var w := _weather()
	var out: Array[Dictionary] = []
	for s: Array in steps:
		(
			out
			. append(
				{
					"kind": s[0],
					"at_game_time": Clock.game_time + float(s[1]) * H,
					"wind_from_deg": s[2],
				}
			)
		)
	w.plan.steps = out
	w.step_wind_from_deg = 75.0
	Waves.start_swell(w, 1)
	return w


func _run(w: Weather, game_s: float, step: float = 10.0) -> void:
	var t: float = 0.0
	while t < game_s - 1e-6:
		Clock.game_time += step
		Waves.update_swell(step, w)
		t += step


func test_the_storm_sea_is_there_when_the_storm_arrives() -> void:
	var w := _planned([[&"stormy", 12.0, 75.0]])
	Waves.update_swell(0.0, w)
	assert_almost_eq(Waves.swell.height_m, 1.2, 1e-6, "a new game starts at the full height")
	_run(w, 5.9 * H)
	assert_almost_eq(Waves.swell.height_m, 1.2, 1e-6, "more than 6 h ahead: nothing yet")
	_run(w, 6.1 * H)
	assert_gt(Waves.swell.height_m, 0.95 * 9.0)


func test_the_sea_falls_slowly() -> void:
	var w := _planned([])
	Waves.swell.height_m = 9.0
	_run(w, 6.0 * H)
	assert_almost_eq(Waves.swell.height_m, 1.2 + 7.8 * exp(-1.0), 0.05)


func test_forced_weather_is_full_on_the_first_step() -> void:
	var w := _planned([])
	Waves.update_swell(0.0, w)
	for id: StringName in [&"stormy", &"hurricane"]:
		w.set_kind_now(id, 200.0)
		Waves.update_swell(1.0, w)
		assert_almost_eq(Waves.swell.height_m, float(TABLE[id][0]), 1e-6)
		assert_eq(Waves.swell.fade, 1.0)
		assert_eq(Waves.swell.dirs[Waves.swell.active], 9, "200 deg snaps to 202.5")


func test_a_new_direction_fades_in_and_the_next_one_waits() -> void:
	var w := _planned([])
	Waves.update_swell(0.0, w)
	var s: Swell = Waves.swell
	assert_eq(s.dirs[s.active], 3)
	var total: float = _amp_sum(Vector2.ZERO)
	w.step_wind_from_deg = 135.0
	_run(w, 0.5 * H)
	assert_eq(s.dirs[s.active], 6)
	assert_almost_eq(s.fade, 0.5, 0.01)
	assert_almost_eq(_amp_sum(Vector2.ZERO), total, total * 0.01, "the fade keeps the size")
	w.step_wind_from_deg = 0.0
	_run(w, 0.4 * H)
	assert_eq(s.dirs[s.active], 6, "waits")
	_run(w, 0.2 * H)
	assert_eq(s.dirs[s.active], 0)
	_run(w, 1.1 * H)
	assert_eq(s.fade, 1.0)


func test_no_jump_at_the_boat_while_the_sea_changes() -> void:
	var w := _planned([])
	Waves.update_swell(0.0, w)
	w.set_kind_now(&"stormy", 75.0)
	Waves.update_swell(0.0, w)
	var dt: float = 1.0 / 60.0
	Waves.time = 9000.0
	Waves.phase_anchor = Vector2(1200.0, -900.0)
	Waves.sea_scale = 0.15
	var p: Vector2 = Waves.phase_anchor
	var worst: float = 0.0
	w.call("_change_to", &"hurricane", w.step_wind_from_deg)
	w.step_wind_from_deg = 160.0
	for i: int in 12000:
		var here: float = Waves.height(p)
		Waves.time += dt
		var steady: float = Waves.height(p)  # the same sea one tick later
		Waves.update_swell(dt * 12.0, w)
		worst = maxf(worst, absf(Waves.height(p) - here) - absf(steady - here))
	assert_gt(Waves.swell.height_m, 15.0, "the sea did change")
	assert_lt(worst, 0.05, "at most %.4f m more than in a steady sea" % worst)


func test_save_and_load_keep_the_sea() -> void:
	var w := _planned([[&"stormy", 3.0, 120.0]])
	Waves.update_swell(0.0, w)
	_run(w, 2.0 * H)
	w.step_wind_from_deg = 200.0
	_run(w, 0.4 * H)
	var d: Dictionary = JSON.parse_string(
		JSON.stringify(WavesState.new().to_dict(), "", false, true)
	)
	var comps: Array[Vector4] = Waves.components_now().duplicate()
	var h: float = Waves.height(Vector2(10, 20))
	Waves.start_swell(w, 1)
	Waves.reset_phase()
	WavesState.new().from_dict(d)
	assert_eq(Waves.components_now(), comps)
	assert_eq(Waves.height(Vector2(10, 20)), h)
	# a save from before big seas starts at the full height
	d.erase("swell")
	Waves.start_swell(w, 1)
	WavesState.new().from_dict(d)
	Waves.update_swell(1.0, w)
	assert_almost_eq(Waves.swell.height_m, 9.0, 1e-6)


# --- the surface ---


func test_rest_point_and_slope_in_the_hurricane() -> void:
	_force(&"hurricane")
	Seabed.depth_override = func(q: Vector2) -> float: return 38.0 + absf(q.x) * 0.02
	var worst: float = 0.0
	var worst_h: float = 0.0
	var worst_s: float = 0.0
	var e: float = 0.02
	for i: int in 200:
		var p: Vector2 = _rand_p()
		Waves.time = _rng.randf_range(0.0, 600.0)
		var q: Vector2 = Waves.rest_point(p)
		var d: Vector3 = Waves.displacement(q)
		worst = maxf(worst, (q + Vector2(d.x, d.z)).distance_to(p))
		var hs: Vector3 = Waves.height_slope(p)
		worst_h = maxf(worst_h, absf(hs.x - Waves.height(p)))
		var ex := Vector2(e, 0.0)
		var ez := Vector2(0.0, e)
		var fx: float = (Waves.height(p + ex) - Waves.height(p - ex)) / (2.0 * e)
		var fz: float = (Waves.height(p + ez) - Waves.height(p - ez)) / (2.0 * e)
		worst_s = maxf(worst_s, maxf(absf(hs.y - fx), absf(hs.z - fz)))
	assert_lt(worst, 0.01)
	assert_lt(worst_h, 0.001)
	assert_lt(worst_s, 0.02)


func test_velocity_is_the_derivative() -> void:
	_force(&"hurricane")
	for i: int in 20:
		var p: Vector2 = _rand_p()
		var t: float = _rng.randf_range(0.0, 600.0)
		Waves.time = t
		var v: Vector3 = Waves.velocity(p)
		Waves.time = t + 0.001
		var d1: Vector3 = Waves.displacement(p)
		Waves.time = t - 0.001
		var d0: Vector3 = Waves.displacement(p)
		assert_lt((v - (d1 - d0) / 0.002).length(), 0.01)


func test_swell_height_is_close_to_the_long_waves() -> void:
	_force(&"hurricane")
	Waves.sea_scale = 1e-6  # no wind waves: the whole surface is the long waves
	Waves.tide_m = 0.7
	var worst: float = 0.0
	for i: int in 100:
		var p: Vector2 = _rand_p()
		Waves.time = _rng.randf_range(0.0, 600.0)
		worst = maxf(worst, absf(Waves.swell_height(p) - Waves.height(p)))
	assert_lt(worst, 0.5)


func test_long_waves_leave_water_over_the_bottom() -> void:
	for id: StringName in [&"sunny", &"stormy", &"hurricane"]:
		_force(id)
		for d: float in [10.0, 12.0, 15.0, 20.0, 30.0, 38.0, 60.0]:
			Seabed.depth_override = func(_p: Vector2) -> float: return d
			assert_lte(_amp_sum(Vector2.ZERO), 0.4 * d, "%s in %.0f m" % [id, d])
	Seabed.depth_override = func(_p: Vector2) -> float: return 38.0
	var ft: float = 2.0 * _amp_sum(Vector2.ZERO) / 0.3048
	assert_almost_eq(ft, 87.0, 4.0, "the hurricane in 38 m: %.0f ft" % ft)


func test_each_set_uses_the_shelter_of_its_direction() -> void:
	_force(&"stormy")
	var open: float = absf(Waves.local_amps(Vector2.ZERO)[4 + 2 * Waves.swell.active])
	Waves.swell_shelter_fn = func(_p: Vector2, dir: int) -> float: return 0.25 if dir == 4 else 1.0
	var lee: float = Waves.local_amps(Vector2.ZERO)[4 + 2 * Waves.swell.active]
	assert_between(lee / open, 0.24, 0.27)


func test_the_boat_rides_the_hurricane() -> void:
	var w := _force(&"hurricane")
	w.set_kind_now(&"hurricane", 90.0)
	var bp := BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	var worst: float = 0.0
	var dt: float = 1.0 / 60.0
	for i: int in 36000:
		Waves.time += dt
		Wind.main.step(dt)
		bp.step(dt)
		if i < 600:
			continue
		worst = maxf(worst, absf(bp.vis_height - Waves.height(bp.pos)))
	assert_true(is_finite(bp.pos.x) and is_finite(bp.vis_height) and is_finite(bp.heel))
	assert_lt(worst, 1.5, "the hull is never more than %.2f m off the surface" % worst)


# --- the drawn sea ---


## GDScript port of wave_amp_at(), swell_factors() and big_sea() in shaders/ocean.gdshader, inside
## the near grid, with the uniforms GerstnerOcean sends.
func _shader_disp(p: Vector2, t: float) -> Vector3:
	var comps: Array[Vector4] = Waves.components_now()
	var lens := PackedFloat32Array()
	for w: Vector4 in comps:
		lens.append(w.w)
	var rates: Array[PackedFloat32Array] = GerstnerOcean.wave_rates(lens)
	var c: SwellConfig = Swell.cfg()
	var depth: float = Seabed.depth(p)
	var sh := Vector2(
		Waves.swell_shelter_at(p, Waves.swell.dirs[0]),
		Waves.swell_shelter_at(p, Waves.swell.dirs[1])
	)
	var total: float = (comps[4].z + comps[5].z) * sh.x + (comps[6].z + comps[7].z) * sh.y
	var lim: float = minf(c.depth_share * depth, c.trough_share * depth - Waves.swell.wind_amp)
	var f_lim: float = 0.0
	if lim > 0.0:
		f_lim = pow(1.0 + pow(minf(total / lim, 1e5), 6.0), -1.0 / 6.0)
	var out := Vector3.ZERO
	for i: int in comps.size():
		var w: Vector4 = comps[i]
		var a: float = w.z * Waves.shelter_at(p)
		if i >= 4:
			a = w.z * (sh.x if i < 6 else sh.y) * f_lim
		elif depth < w.w * 0.5:
			a *= tanh(TAU / w.w * maxf(depth, 0.0))
		var k: float = rates[0][i]
		var f: float = k * (w.x * p.x + w.y * p.y) - rates[1][i] * t + Waves.phase(i)
		var h: float = minf(Waves.cfg().steepness / (4.0 * k), a) * cos(f)
		out += Vector3(w.x * h, a * sin(f), w.y * h)
	return out


func test_shader_parity_with_eight_waves() -> void:
	var w := _force(&"hurricane")
	w.call("_change_to", &"stormy", w.step_wind_from_deg)
	w.step_wind_from_deg = 190.0
	_run(w, 0.5 * H)  # both sets at work
	Waves.swell_shelter_fn = func(p: Vector2, dir: int) -> float:
		return clampf(0.5 + p.x * 0.001 * (dir % 3), 0.05, 1.0)
	Waves.shelter_fn = func(p: Vector2) -> float: return clampf(0.6 + p.y * 0.001, 0.1, 1.0)
	Seabed.depth_override = func(p: Vector2) -> float: return 25.0 + p.x * 0.06
	var worst: float = 0.0
	for i: int in 300:
		var p: Vector2 = _rand_p()
		Waves.time = _rng.randf_range(0.0, 600.0)
		worst = maxf(worst, (_shader_disp(p, Waves.time) - Waves.displacement(p)).length())
	assert_lt(worst, 0.01)


func test_rings_fit_the_triangle_budget_and_cover_the_holes() -> void:
	var ocean := GerstnerOcean.new()
	var c: SwellConfig = Swell.cfg()
	for cells: int in [100, 150, 200]:
		ocean.grid_cells = cells
		var tris: int = 0
		var inner: float = ocean.size_m * 0.5
		var fine: float = ocean.size_m / cells
		for i: int in c.ring_cells_m.size():
			var cell: float = c.ring_cells_m[i]
			assert_eq(fposmod(inner, fine), 0.0, "the finer rim lies on its own lattice")
			var hole: float = ocean._ring_hole(i, inner)
			# snapped apart by up to half a step each, the finer mesh still covers the hole
			assert_lte(hole + cell, inner - fine)
			var m: ArrayMesh = GerstnerOcean.build_square_ring(hole, c.ring_reach_m[i], cell)
			tris += m.surface_get_array_index_len(0) / 3
			inner = c.ring_reach_m[i]
			fine = cell
		assert_lte(tris, 80000, "%d triangles" % tris)
	ocean.free()


func test_long_waves_reach_as_far_as_the_cells_allow() -> void:
	_force(&"hurricane")
	var r: PackedVector2Array = GerstnerOcean.wave_reach(300.0, 3.0)
	assert_eq(r.size(), 8)
	assert_between(r[0].y, 280.0, 299.0)
	var i: int = 4 + 2 * Waves.swell.active
	assert_almost_eq(r[i].x, 5000.0, 1.0)
	assert_lte(r[i].y, 6000.0)
	assert_between(r[i + 1].y, 2800.0, 3000.0, "256 m waves need cells under 86 m")
	_force(&"sunny")
	r = GerstnerOcean.wave_reach(300.0, 3.0)
	assert_between(r[4 + 2 * Waves.swell.active].y, 1100.0, 1200.0, "100 m waves: under 34 m")


## Issue #18: the ice's surface_at is height() and the slope of the same sea, long waves included,
## at every sea state up to the biggest (the hurricane's 100 ft), shelter and depth limit as given.
func test_surface_at_is_height_and_slope_in_every_sea() -> void:
	Waves.shelter_fn = func(_p: Vector2) -> float: return 0.8
	Waves.swell_shelter_fn = func(p: Vector2, _dir: int) -> float: return 0.6 + 0.0004 * p.x
	for id: StringName in KINDS:
		_force(id)
		for depth: float in [9.0, OPEN_M]:
			Seabed.depth_override = func(_p: Vector2) -> float: return depth
			var worst_h: float = 0.0
			var worst_s: float = 0.0
			var worst_y: float = 0.0
			for i: int in 40:
				var p: Vector2 = _rand_p()
				Waves.time = _rng.randf_range(0.0, 900.0)
				Waves.surface_prepare()
				var s: Vector4 = Waves.surface_at(p)
				var hs: Vector3 = Waves.height_slope(p)
				worst_h = maxf(worst_h, absf(s.w - Waves.height(p)))
				worst_y = maxf(worst_y, absf(s.x - s.w))
				worst_s = maxf(worst_s, maxf(absf(s.y - hs.y), absf(s.z - hs.z)))
				assert_eq(Waves.surface_at_in(p, 0.8, depth), s, "the lookups given are the same")
			var what: String = "%s depth %.0f" % [id, depth]
			assert_lt(worst_h, 0.05, "height: " + what)
			assert_lt(worst_y, 1e-9, "no response: " + what)
			assert_lt(worst_s, 0.01, "slope: " + what)


func test_surface_at_response_works_with_the_long_waves() -> void:
	_force(&"hurricane")
	Waves.time = 100.0
	Waves.surface_prepare()
	var n: int = Waves.surface_omegas().size()
	assert_eq(n, Waves.components_now().size())
	var none := PackedFloat64Array()
	none.resize(2 * n)
	var one := PackedFloat64Array()
	one.resize(2 * n)
	for i: int in n:
		one[i] = 1.0
	var p: Vector2 = _rand_p()
	assert_almost_eq(Waves.surface_at(p, none).x, 0.0, 1e-9)
	assert_almost_eq(Waves.surface_at(p, one).x, Waves.surface_at(p).x, 1e-9)
