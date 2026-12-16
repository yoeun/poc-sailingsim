extends GutTest
## Issue #10: a boat stalled in irons in a 35 kn storm drifts astern at a believable rate, and
## auto-sail with reef 2 and the storm jib holds a beat (the storm rules of boat/auto_heavy.gd).

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"
const SEED: int = 7


## One boat with its controls, motor, anchor and autopilot, ticked like PlayerBoat does.
class Rig:
	extends RefCounted
	var physics: BoatPhysics
	var controls: BoatControls
	var motor: Motor
	var anchor: Anchor
	var ap: Autopilot
	var t: float = 0.0

	func _init(cfg: BoatConfig) -> void:
		physics = BoatPhysics.new(cfg)
		controls = BoatControls.new()
		controls.physics = physics
		motor = Motor.new()
		motor.physics = physics
		anchor = Anchor.new()
		anchor.physics = physics
		ap = Autopilot.new()
		ap.setup(physics, controls, motor, anchor)

	func step() -> void:
		ap.tick(DT)
		controls.tick(DT)
		motor.tick(DT)
		anchor.tick(DT)
		physics.step(DT)
		Wind.main.step(DT)
		t += DT

	func free_nodes() -> void:
		for n: Node in [ap, controls, motor, anchor]:
			n.free()


var _amp_saved: float = 0.0
var _cfg: BoatConfig
var _rigs: Array[Rig] = []


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load(CONFIG_PATH) as BoatConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	Game.mode = &"cruise"
	InputRouter.reset()
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0


func after_each() -> void:
	for r: Rig in _rigs:
		r.free_nodes()
	_rigs.clear()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	Game.mode = &"cruise"
	InputRouter.reset()


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0
	Wind.main = null


func test_sternway_in_irons_is_slow() -> void:
	for sheet: float in [0.0, 0.5, 1.0]:
		Wind.main = Wind.new(SEED, 0.0, 35.0 * KN, 0.0)
		var bp := BoatPhysics.new(_cfg)
		bp.reef = 2
		bp.jib_furl = 0.25
		bp.main_sheet = sheet
		bp.jib_sheet = sheet
		bp.heading = 0.0
		var astern: float = 0.0
		for i in roundi(60.0 / DT):
			bp.step(DT)
			astern = maxf(astern, -bp.u / KN)
		gut.p("main/jib sheet %.1f: astern %.2f kn after 60 s" % [sheet, astern])
		assert_lt(astern, 1.5, "sheet %.1f: sternway in irons in 35 kn" % sheet)
		assert_gt(astern, 0.3, "sheet %.1f: the wind does push the boat back" % sheet)


func test_astern_drag_only_astern() -> void:
	Wind.main = Wind.new(SEED, 0.0, 0.0, 0.0)
	var fwd := BoatPhysics.new(_cfg)
	fwd.u = 2.0
	var back := BoatPhysics.new(_cfg)
	back.u = -2.0
	for i in 60:
		fwd.step(DT)
		back.step(DT)
	assert_lt(-back.u, fwd.u, "slows faster astern (%.2f vs %.2f m/s)" % [-back.u, fwd.u])


func _rig(tws_kn: float, heading_deg: float, gust: float) -> Rig:
	Wind.main = Wind.new(SEED, 0.0, tws_kn * KN, gust)
	var r := Rig.new(_cfg)
	_rigs.append(r)
	r.physics.heading = deg_to_rad(heading_deg)
	r.ap.toggle()
	return r


func test_beat_in_a_storm_makes_way() -> void:
	var r: Rig = _rig(26.0, 45.0, 0.6)
	r.ap.set_destination(Vector2(0, -1852.0), &"point")
	var n: int = 0
	var sum: float = 0.0
	var slow: int = 0
	for i in roundi(600.0 / DT):
		r.step()
		if r.t > 120.0:
			n += 1
			sum += r.physics.stw
			if r.physics.stw < 1.0 * KN:
				slow += 1
	var mean_kn: float = sum / float(n) / KN
	var made: float = -r.physics.pos.y
	gut.p(
		(
			"storm beat: mean %.2f kn, %.0f%% under 1 kn, %.0f m upwind, reef %d"
			% [mean_kn, 100.0 * slow / n, made, r.controls.reef]
		)
	)
	assert_eq(r.controls.reef, 2, "reef 2")
	assert_gt(mean_kn, 2.5, "mean speed through the water")
	assert_gt(made, 300.0, "net progress upwind in 10 min")
	assert_lt(float(slow) / float(n), 0.2, "time under 1 kn")


func test_storm_rules() -> void:
	var r: Rig = _rig(26.0, 0.0, 0.0)
	var h := AutoHeavy.new()
	var best: float = r.ap.polar.best_upwind_twa(26.0)
	r.ap._tws_buf = PackedFloat32Array([26.0, 26.0])
	r.controls.reef = 0
	assert_eq(h.beat_twa(r.ap), best, "no storm rule below reef 2")
	r.controls.reef = 2
	r.physics.stw = 5.0 * KN
	h.smooth_stw(r.ap, 100.0)
	assert_eq(h.beat_twa(r.ap), maxf(best, r.ap.cfg.storm_beat_twa_deg), "wide beat at reef 2")
	r.physics.stw = 0.0
	h.smooth_stw(r.ap, 100.0)  # stalled
	assert_eq(h.beat_twa(r.ap), r.ap.cfg.storm_build_twa_deg, "bear away to build speed")
	r.physics.stw = 4.0 * KN
	h.smooth_stw(r.ap, 100.0)
	assert_lt(h.beat_twa(r.ap), r.ap.cfg.storm_build_twa_deg, "back on the beat over storm_ok_kn")
	assert_gte(AutoHeavy.tack_min_stw(r.ap, 1.0), r.ap.cfg.storm_tack_min_kn * KN, "tack speed")
	r.controls.reef = 0
	assert_eq(AutoHeavy.tack_min_stw(r.ap, 1.0), 1.0, "tack speed unchanged without a storm")
	assert_eq(AutoHeavy.leg_time(r.ap), r.ap.cfg.leg_time_s, "leg time unchanged")
	r.controls.reef = 2
	assert_gt(AutoHeavy.leg_time(r.ap), r.ap.cfg.leg_time_s, "longer boards in a storm")


func test_helm_sense_keeps_through_a_swing_in_a_storm() -> void:
	var r: Rig = _rig(26.0, 0.0, 0.0)
	var h := AutoHeavy.new()
	var p: BoatPhysics = r.physics
	r.controls.reef = 2
	p.stw = 1.0
	assert_false(h.reverse_helm(r.ap), "ahead")
	p.stw = -0.1
	assert_false(h.reverse_helm(r.ap), "a wave swing inside the band keeps the sense")
	p.stw = -1.0
	assert_true(h.reverse_helm(r.ap), "astern")
	p.stw = 0.1
	assert_true(h.reverse_helm(r.ap), "inside the band keeps the sense")
	p.stw = 1.0
	assert_false(h.reverse_helm(r.ap), "ahead again")
	r.controls.reef = 0
	p.stw = -0.1
	assert_true(h.reverse_helm(r.ap), "no band outside a storm")


func test_main_eased_when_pinching() -> void:
	var r: Rig = _rig(18.0, 0.0, 0.0)
	var h := AutoHeavy.new()
	r.ap._tws_buf = PackedFloat32Array([18.0, 18.0])
	r.physics.twa = deg_to_rad(45.0)
	assert_almost_eq(h.main_target(r.ap, 0.3, 0.0), 0.3, 1e-6, "no ease at 45 deg")
	r.physics.twa = deg_to_rad(-30.0)
	assert_almost_eq(h.main_target(r.ap, 0.3, 0.0), 0.3, 1e-6, "no ease while not heeled")
	r.physics.heel = deg_to_rad(20.0)
	var eased: float = h.main_target(r.ap, 0.3, 0.0)
	assert_almost_eq(
		eased, 0.3 + 5.0 * r.ap.cfg.pinch_ease_per_deg, 1e-6, "eased 5 deg under pinch_twa_deg"
	)
	r.ap._tws_buf = PackedFloat32Array([26.0, 26.0])
	assert_almost_eq(h.main_target(r.ap, 0.3, 0.0), 0.3, 1e-6, "no pinch ease in a storm")


func test_irons_speed_raw_outside_a_storm_and_reset() -> void:
	var r: Rig = _rig(12.0, 0.0, 0.0)
	var h := AutoHeavy.new()
	r.physics.stw = 3.0
	assert_eq(h.smooth_stw(r.ap, DT), 3.0, "raw speed outside a storm")
	r.controls.reef = 2
	r.physics.stw = 0.0
	assert_gt(h.smooth_stw(r.ap, DT), 2.9, "smoothed in a storm")
	h.reset(0.0)
	assert_eq(h.smooth_stw(r.ap, 0.0), 0.0, "reset forgets it")


func test_heavy_state_saved() -> void:
	var r: Rig = _rig(26.0, 0.0, 0.0)
	r.controls.reef = 2
	var h := AutoHeavy.new()
	r.physics.stw = 4.0
	h.smooth_stw(r.ap, 100.0)
	var g := AutoHeavy.new()
	g.from_dict(h.to_dict())
	assert_eq(g.to_dict(), h.to_dict(), "round trip")
