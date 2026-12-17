extends GutTest

const KN: float = 0.514444
const DT: float = 1.0 / 60.0

var _amp_saved: float = 0.0


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0


func _wake() -> WakeTrail:
	var w := WakeTrail.new()
	add_child_autofree(w)
	return w


## Sails along -Z at stw for seconds, starting at t0; returns the end time.
func _sail(w: WakeTrail, t0: float, seconds: float, stw: float, start_z: float = 0.0) -> float:
	var t: float = t0
	var z: float = start_z
	var n: int = roundi(seconds / DT)
	for i in n:
		t += DT
		z -= stw * DT
		w.advance(t, Vector2(0.0, z), stw)
	return t


func test_width_at_speed() -> void:
	var base: float = BoatTypes.default_type().wake_base_width_m
	assert_almost_eq(WakeTrail.width_at_speed(0.0, base), 1.2, 1e-6)
	assert_almost_eq(WakeTrail.width_at_speed(3.0, base), 2.25, 1e-6)


func test_trail_full_after_20_s_and_oldest_faded() -> void:
	var w := _wake()
	_sail(w, 0.0, 20.0, 6.0 * KN)
	assert_eq(w.point_count(), WakeTrail.SEGMENTS)
	assert_lt(w.alpha_at(0), 0.05, "oldest point has faded")
	var newest: int = w.point_count() - 1
	assert_gt(w.alpha_at(newest), 0.95, "fresh point at 6 kn is nearly opaque")
	assert_gt(w.width_at(0), w.width_at(newest), "older points have spread")


func test_stopping_lays_no_new_points() -> void:
	var w := _wake()
	var t: float = _sail(w, 0.0, 5.0, 6.0 * KN)
	var before: int = w.point_count()
	assert_gt(before, 0)
	_sail(w, t, 5.0, 0.0)
	assert_lte(w.point_count(), before, "no points laid while stopped")
	_sail(w, t + 5.0, 20.0, 0.2)
	assert_eq(w.point_count(), 0, "all points expired, none laid below 0.3 m/s")


func test_spray_burst_threshold() -> void:
	var s := Spray.new()
	add_child_autofree(s)
	var bursts: int = 0
	for i in 30:
		if s.tick(DT, -2.0, 0.0, 0.0):
			bursts += 1
	assert_eq(bursts, 1, "a 2 m/s bow slam gives one burst")
	assert_eq(s.burst_count, 1)
	var s2 := Spray.new()
	add_child_autofree(s2)
	for i in 30:
		assert_false(s2.tick(DT, -1.0, 0.0, 0.0), "1 m/s gives no spray")
	assert_eq(s2.burst_count, 0)


func test_spray_heel_in_seaway_repeats() -> void:
	var s := Spray.new()
	add_child_autofree(s)
	for i in roundi(3.1 / DT):
		s.tick(DT, 0.0, deg_to_rad(28.0), 1.4)
	assert_eq(s.burst_count, 3, "every 1.5 s while heeled over 25 deg with Hs > 1 m")
	var s2 := Spray.new()
	add_child_autofree(s2)
	for i in roundi(3.0 / DT):
		s2.tick(DT, 0.0, deg_to_rad(28.0), 0.6)
	assert_eq(s2.burst_count, 0, "no spray when the sea is small")


func test_spray_preset_counts() -> void:
	assert_eq(Spray.particles_for_preset(&"low"), 40)
	assert_eq(Spray.particles_for_preset(&"medium"), 80)
	assert_eq(Spray.particles_for_preset(&"high"), 120)
	assert_eq(Spray.particles_for_preset(&"deck"), 60)


func test_bow_wave_scales() -> void:
	assert_eq(BowWave.strength(2.9 * KN), 0.0, "no bow wave under 3 kn")
	assert_almost_eq(BowWave.length_at(3.0 * KN), 3.0, 1e-4)
	assert_almost_eq(BowWave.length_at(7.0 * KN), 8.0, 1e-4)
	assert_almost_eq(BowWave.height_at(7.0 * KN), 0.4, 1e-4)
	assert_almost_eq(BowWave.height_at(3.0 * KN), 0.1, 1e-4)
	# #135: above 7 kn (a Cruise game's boosted speeds) it keeps growing, to 1.6x at 13 kn.
	assert_gt(BowWave.length_at(10.0 * KN), 8.0, "longer at 10 kn")
	assert_almost_eq(BowWave.length_at(13.0 * KN), 12.8, 1e-4)
	assert_almost_eq(BowWave.height_at(13.0 * KN), 0.64, 1e-4)
	assert_eq(HullFoam.amount(0.0), 0.0, "no hull foam at rest")
	assert_eq(HullFoam.amount(10.0 * KN), 1.0, "full hull foam at 10 kn")


func test_telltale_states() -> void:
	assert_eq(Telltales.state(12.0), Telltales.State.STREAMING)
	assert_eq(Telltales.state(3.0), Telltales.State.WINDWARD_LIFTED)
	assert_eq(Telltales.state(25.0), Telltales.State.LEEWARD_STALLED)


func test_wheel_turns_three_times_rudder() -> void:
	var w := Wheel.new()
	add_child_autofree(w)
	w.set_rudder(deg_to_rad(10.0))
	assert_almost_eq(w.wheel_angle(), -deg_to_rad(30.0), 1e-5)


func test_flag_flies_downwind() -> void:
	# Wind from dead ahead (awa 0): the flag's +X must point aft (+Z local).
	var yaw: float = Flag.yaw_for(0.0)
	var x_axis := Vector3(cos(yaw), 0.0, -sin(yaw))
	assert_almost_eq(x_axis.z, 1.0, 1e-5)
	assert_gt(Flag.flap_hz(10.0), Flag.flap_hz(2.0), "flaps faster in more wind")


func test_foam_night_tint() -> void:
	assert_almost_eq(WakeTrail.tint_at(1.0), 1.0, 1e-6, "full brightness by day")
	assert_almost_eq(WakeTrail.tint_at(SunCalc.NIGHT_FLOOR), WakeTrail.NIGHT_TINT, 1e-6)
	assert_lt(WakeTrail.tint_at(0.16), 0.6, "dim under a full moon")


func test_spray_burst_strength_scales_with_slam_and_sea() -> void:
	assert_almost_eq(Spray.burst_strength(Spray.SLAM_MPS, 0.0), 0.0, 1e-6)
	assert_almost_eq(Spray.burst_strength(-Spray.FULL_SLAM_MPS, 0.0), 1.0, 1e-6)
	assert_gt(Spray.burst_strength(0.0, 2.0), Spray.burst_strength(0.0, 1.2), "bigger sea")
