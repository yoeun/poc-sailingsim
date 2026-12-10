extends GutTest

const KN: float = 0.514444
const NM: float = 1852.0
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
		t += DT

	func free_nodes() -> void:
		for n: Node in [ap, controls, motor, anchor]:
			n.free()


var _amp_saved: float = 0.0
var _cfg: BoatConfig
var _rigs: Array[Rig] = []
var _tacks: int = 0
var _jibes: int = 0
var _crash: int = 0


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
	_tacks = 0
	_jibes = 0
	_crash = 0
	Events.tacked.connect(_on_tacked)
	Events.jibed.connect(_on_jibed)
	Events.crash_jibe.connect(_on_crash)


func after_each() -> void:
	Events.tacked.disconnect(_on_tacked)
	Events.jibed.disconnect(_on_jibed)
	Events.crash_jibe.disconnect(_on_crash)
	for r: Rig in _rigs:
		r.free_nodes()
	_rigs.clear()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	Game.mode = &"cruise"
	InputRouter.reset()
	Input.action_release(&"main_trim")


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0
	Wind.main = null


func _on_tacked() -> void:
	_tacks += 1


func _on_jibed() -> void:
	_jibes += 1


func _on_crash() -> void:
	_crash += 1


## Wind from north at tws_kn; a boat at pos heading `heading_deg` at start_kn, auto-sail on.
func _rig(
	tws_kn: float,
	heading_deg: float,
	start_kn: float,
	pos: Vector2 = Vector2.ZERO,
	gust: float = 0.0,
	from_deg: float = 0.0
) -> Rig:
	Wind.main = Wind.new(SEED, deg_to_rad(from_deg), tws_kn * KN, gust)
	var r := Rig.new(_cfg)
	_rigs.append(r)
	r.physics.pos = pos
	r.physics.heading = wrapf(deg_to_rad(heading_deg), 0.0, TAU)
	r.physics.u = start_kn * KN
	r.ap.toggle()
	return r


func _step(r: Rig) -> void:
	r.step()
	Wind.main.step(DT)


## Steps until cond() or max_s; returns the seconds taken (-1 on timeout).
func _run_until(r: Rig, cond: Callable, max_s: float, each: Callable = Callable()) -> float:
	var t0: float = r.t
	while r.t - t0 < max_s:
		_step(r)
		if each.is_valid():
			each.call()
		if cond.call():
			return r.t - t0
	return -1.0


func _run(r: Rig, seconds: float, each: Callable = Callable()) -> void:
	_run_until(r, func() -> bool: return false, seconds, each)


func test_upwind() -> void:
	for rel: float in [0.0, 90.0, 180.0, 270.0]:
		_tacks = 0
		var r: Rig = _rig(12.0, rel, 4.0)
		var arrived: Array[bool] = [false]
		r.ap.arrived.connect(func(_k: StringName, _id: StringName) -> void: arrived[0] = true)
		r.ap.set_destination(Vector2(0, -NM), &"point")
		var irons: Array[float] = [0.0, 0.0]  # current, longest
		var watch := func() -> void:
			var bp: BoatPhysics = r.physics
			if absf(bp.twa) < deg_to_rad(30.0) and bp.stw < 0.3:
				irons[0] += DT
			else:
				irons[0] = 0.0
			irons[1] = maxf(irons[1], irons[0])
		var t: float = _run_until(r, func() -> bool: return arrived[0], 25.0 * 60.0, watch)
		gut.p("upwind from %d deg: %.0f s, %d tacks, irons %.1f s" % [rel, t, _tacks, irons[1]])
		assert_gt(t, 0.0, "start %d: arrived in under 25 min" % rel)
		assert_gte(_tacks, 2, "start %d: tacks" % rel)
		assert_lte(irons[1], 15.0, "start %d: longest irons" % rel)


func test_downwind() -> void:
	var r: Rig = _rig(12.0, 90.0, 4.0)
	var arrived: Array[bool] = [false]
	r.ap.arrived.connect(func(_k: StringName, _id: StringName) -> void: arrived[0] = true)
	r.ap.set_destination(Vector2(0, NM), &"point")
	var t: float = _run_until(r, func() -> bool: return arrived[0], 20.0 * 60.0)
	gut.p("downwind: %.0f s, %d jibes, %d crash jibes" % [t, _jibes, _crash])
	assert_gt(t, 0.0, "arrived in under 20 min")
	assert_gte(_jibes, 1, "jibes")
	assert_eq(_crash, 0, "crash jibes")


func test_stormy() -> void:
	var r: Rig = _rig(32.0, 90.0, 5.0, Vector2.ZERO, 1.3)
	var marks: Array[Vector2] = [Vector2(1500, 0), Vector2(1500, -1500), Vector2.ZERO]
	r.ap.set_route(marks, true)
	var heel: Array[float] = [0.0, 0.0, 0.0]  # over-45 run, longest run, max heel
	var watch := func() -> void:
		var h: float = absf(rad_to_deg(r.physics.heel))
		heel[0] = heel[0] + DT if h > 45.0 else 0.0
		heel[1] = maxf(heel[1], heel[0])
		heel[2] = maxf(heel[2], h)
	_run(r, 30.0 * 60.0, watch)
	gut.p(
		(
			"stormy: max heel %.1f, longest over 45 %.1f s, reef %d, jib %.2f, marks %d"
			% [heel[2], heel[1], r.controls.reef, r.physics.jib_furl, r.ap.route_index]
		)
	)
	assert_lte(heel[1], 5.0, "longest heel over 45 deg")
	assert_eq(r.controls.reef, 2, "reef 2 in")
	assert_lte(r.physics.jib_furl, 0.5 + 1e-3, "jib furl")


## Ticket 71: a 25% gust at 18 kn on a beat: the main eases within 2 s and heel stays <= 28.
func test_gust_ease() -> void:
	var r: Rig = _rig(18.0, 45.0, 5.0)
	r.ap.set_destination(Vector2(0, -20.0 * NM), &"point")
	# Settle on a tack: wait for the first tack, then 30 s of steady beating.
	_run_until(r, func() -> bool: return _tacks >= 1, 240.0)
	_run(r, 30.0)
	var sheet0: float = r.physics.main_sheet
	var eased: Array[float] = [-1.0, 0.0]  # time the main eased by 0.05, max heel
	var t0: float = r.t
	var watch := func() -> void:
		if eased[0] < 0.0 and r.physics.main_sheet > sheet0 + 0.05:
			eased[0] = r.t - t0
		eased[1] = maxf(eased[1], absf(rad_to_deg(r.physics.heel)))
	Wind.main.set_now(0.0, 18.0 * 1.25 * KN, 0.0)
	_run(r, 15.0, watch)
	Wind.main.set_now(0.0, 18.0 * KN, 0.0)
	_run(r, 10.0, watch)
	gut.p(
		(
			"gust: main eased after %.2f s, max heel %.1f, reef %d"
			% [eased[0], eased[1], r.controls.reef]
		)
	)
	assert_between(eased[0], 0.0, 2.0, "main eased within 2 s")
	assert_lte(eased[1], 28.0, "max heel in the gust")


func test_reef_rules() -> void:
	var r: Rig = _rig(10.0, 120.0, 5.0)
	_run(r, 40.0)
	var changes: Array[float] = []
	var pass_t: Array[float] = [-1.0, -1.0]  # avg passes 16, avg falls under 13
	var watch := func() -> void:
		var avg: float = r.ap.tws_avg_kn()
		if pass_t[0] < 0.0 and avg >= 16.0:
			pass_t[0] = r.t
		if pass_t[0] >= 0.0 and r.t > 300.0 and pass_t[1] < 0.0 and avg < 13.0:
			pass_t[1] = r.t
	r.controls.main_state_changed.connect(
		func(s: BoatControls.MainState, _reef: int) -> void:
			if s == BoatControls.MainState.REEFING:
				changes.append(r.t)
	)
	# Ramp 10 -> 18 kn over 120 s, hold 3 min.
	var ramp := func() -> void:
		var kn: float = lerpf(10.0, 18.0, clampf((r.t - 40.0) / 120.0, 0.0, 1.0))
		Wind.main.set_now(0.0, kn * KN, 0.0)
		watch.call()
	_run_until(r, func() -> bool: return r.t >= 340.0, 400.0, ramp)
	assert_eq(r.controls.reef, 1, "reef 1 at 18 kn")
	assert_eq(changes.size(), 1, "one reef change: %s" % [changes])
	if changes.size() >= 1:
		var lag: float = changes[0] - pass_t[0]
		gut.p("reef 1 at %.1f s, avg passed 16 at %.1f s" % [changes[0], pass_t[0]])
		assert_between(lag, -2.0 * DT, 1.0, "reef 1 right after the 30 s average passes 16")
	Wind.main.set_now(0.0, 12.0 * KN, 0.0)
	_run(r, 150.0, watch)
	assert_eq(r.controls.reef, 0, "shaken out at 12 kn")
	assert_eq(changes.size(), 2, "reef changes: %s" % [changes])
	if changes.size() >= 2:
		var wait: float = changes[1] - pass_t[1]
		gut.p("shake out at %.1f s, avg under 13 at %.1f s" % [changes[1], pass_t[1]])
		assert_between(wait, 59.0, 62.0, "shaken out 60 s after the average fell under 13")
	for i in range(1, changes.size()):
		assert_gte(changes[i] - changes[i - 1], 60.0 - 1e-3, "60 s between reef changes")


func test_hand_tasks() -> void:
	var r: Rig = _rig(12.0, 90.0, 5.0)
	_run(r, 30.0)
	Input.action_press(&"main_trim", 1.0)
	_run(r, 0.5)
	Input.action_release(&"main_trim")
	_run(r, 0.1)
	assert_true(r.ap.is_hand(&"main"), "main is a hand task")
	assert_false(r.ap.is_hand(&"jib"), "jib still auto")
	var sheet: float = r.physics.main_sheet
	r.ap.course = deg_to_rad(150.0)  # bear away: the auto trim would ease the main
	_run(r, 30.0)
	assert_almost_eq(r.physics.main_sheet, sheet, 1e-4, "auto-sail no longer trims the main")
	assert_lt(
		absf(rad_to_deg(angle_difference(r.physics.cog, deg_to_rad(150.0)))),
		10.0,
		"auto-sail still steers"
	)
	assert_gt(r.physics.jib_sheet, 0.4, "auto-sail still trims the jib")
	r.ap.toggle()
	r.ap.toggle()
	assert_true(r.ap.hand_tasks.is_empty(), "toggle twice gives every task back")
	_run(r, 10.0)
	assert_gt(r.physics.main_sheet, sheet + 0.2, "auto-sail trims the main again")


func test_irons() -> void:
	var r: Rig = _rig(12.0, 0.0, 0.0)
	var t: float = _run_until(
		r, func() -> bool: return absf(r.physics.twa) > deg_to_rad(52.0), 30.0
	)
	gut.p("out of irons after %.1f s" % t)
	assert_gt(t, 0.0, "out of irons within 30 s")
	_run(r, 3.0)
	assert_eq(r.motor.state, Motor.State.OFF, "engine back off")


func test_no_wind() -> void:
	var r: Rig = _rig(2.0, 90.0, 0.0)
	r.ap.toggle()  # off: lower the sails by hand first
	r.controls.main_state = BoatControls.MainState.DOWN
	r.controls.main_hoist = 0.0
	r.physics.main_hoist = 0.0
	r.physics.jib_furl = 0.0
	r.controls.from_dict(r.controls.to_dict())
	r.ap.toggle()
	Events.cast_off.emit()
	_run(r, 30.0)
	assert_eq(r.motor.state, Motor.State.RUNNING, "engine on")
	assert_almost_eq(r.motor.lever(), 0.66, 1e-3, "lever 0.66")
	assert_eq(r.ap.status_text, tr("AUTO_NO_WIND"), "status")
	assert_eq(r.controls.main_state, BoatControls.MainState.DOWN, "main stays down")
	Wind.main.set_now(0.0, 10.0 * KN, 0.0)
	var t: float = _run_until(
		r,
		func() -> bool:
			return (
				r.controls.main_state == BoatControls.MainState.UP
				and r.physics.jib_furl > 0.9
				and r.motor.state == Motor.State.OFF
			),
		90.0
	)
	gut.p("sails up and engine off %.1f s after the wind rose" % t)
	assert_gt(t, 0.0, "sails up and engine off within 90 s")


func test_avoidance() -> void:
	var dest := Vector2(1.5 * NM, 0.0)
	var shoal := Vector2(0.75 * NM, 0.0)
	Seabed.depth_override = func(p: Vector2) -> float:
		return 1.0 if p.distance_to(shoal) < 150.0 else 50.0
	var r: Rig = _rig(12.0, 90.0, 5.0)
	var arrived: Array[bool] = [false]
	r.ap.arrived.connect(func(_k: StringName, _id: StringName) -> void: arrived[0] = true)
	r.ap.set_destination(dest, &"point")
	var min_depth: Array[float] = [INF, INF]  # min depth, closest distance to the shoal
	var watch := func() -> void:
		min_depth[0] = minf(min_depth[0], Seabed.depth(r.physics.pos))
		min_depth[1] = minf(min_depth[1], r.physics.pos.distance_to(shoal))
	var t: float = _run_until(r, func() -> bool: return arrived[0], 30.0 * 60.0, watch)
	gut.p("avoidance: arrived %.0f s, closest %.0f m from the shoal centre" % [t, min_depth[1]])
	assert_gt(t, 0.0, "arrived")
	assert_gte(min_depth[0], 5.0, "never in water under 5 m")


func test_auto_anchor() -> void:
	var sand := Vector2(100, 0)
	Seabed.depth_override = func(p: Vector2) -> float:
		if p.length() <= 50.0:
			return 3.0
		if p.distance_to(sand) <= 40.0:
			return 6.0
		return 20.0
	Seabed.bottom_override = func(p: Vector2) -> Seabed.Bottom:
		if p.length() <= 50.0:
			return Seabed.Bottom.CORAL
		if p.distance_to(sand) <= 40.0:
			return Seabed.Bottom.SAND
		return Seabed.Bottom.MUD
	var r: Rig = _rig(12.0, 0.0, 4.0, Vector2(100, 500), 0.0, 270.0)
	var dragged: Array[bool] = [false]
	r.ap.set_destination(Vector2.ZERO, &"anchorage", &"test")
	var watch := func() -> void:
		if r.anchor.dragging:
			dragged[0] = true
	var t: float = _run_until(
		r, func() -> bool: return r.ap.phase == Autopilot.Phase.ANCHORED, 15.0 * 60.0, watch
	)
	gut.p(
		(
			"anchored after %.0f s at %s, scope %.2f, bottom %d"
			% [t, r.anchor.anchor_pos, r.anchor.scope(), Seabed.bottom(r.anchor.anchor_pos)]
		)
	)
	assert_gt(t, 0.0, "anchored")
	assert_eq(r.ap.status_text, tr("AUTO_ANCHORED"), "status")
	assert_eq(r.anchor.state, Anchor.State.SET, "anchor set")
	assert_eq(Seabed.bottom(r.anchor.anchor_pos), Seabed.Bottom.SAND, "on the sand")
	assert_gte(r.anchor.scope(), 4.8, "scope")
	assert_false(dragged[0], "no drag")
	_run(r, 3.0)
	assert_eq(r.motor.state, Motor.State.OFF, "engine off")
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING, "automated context released")


func test_learn() -> void:
	Game.mode = &"learn"
	Wind.main = Wind.new(SEED, 0.0, 12.0 * KN, 0.0)
	var r := Rig.new(_cfg)
	_rigs.append(r)
	r.ap.toggle()
	assert_false(r.ap.enabled, "auto-sail stays off")
	assert_false(r.ap.assist_helm or r.ap.assist_trim or r.ap.assist_reef, "assists off")


func test_save() -> void:
	var r: Rig = _rig(12.0, 90.0, 5.0)
	var marks: Array[Vector2] = [Vector2(150, 0), Vector2(150, -NM)]
	r.ap.set_route(marks, false)
	var t: float = _run_until(
		r,
		func() -> bool:
			return r.ap.route_index == 1 and r.ap.mode == Autopilot.Mode.BEAT and r.ap._leg_t > 30.0,
		600.0
	)
	assert_gt(t, 0.0, "mid-beat on the second leg")
	var ap_d: Dictionary = r.ap.to_dict()
	var b := Rig.new(_cfg)
	_rigs.append(b)
	b.physics.from_dict(r.physics.to_dict())
	b.controls.from_dict(r.controls.to_dict())
	b.motor.from_dict(r.motor.to_dict())
	b.anchor.from_dict(r.anchor.to_dict())
	b.ap.from_dict(JSON.parse_string(JSON.stringify(ap_d)))
	assert_almost_eq(b.ap._leg_t, r.ap._leg_t, 1e-6, "tack timer")
	assert_eq(b.ap.route_index, 1, "route index")
	for i in roundi(60.0 / DT):
		r.step()
		b.step()
		Wind.main.step(DT)
	assert_eq(b.ap.route_index, r.ap.route_index, "same route index")
	assert_almost_eq(b.ap._leg_t, r.ap._leg_t, 1e-3, "same tack timer")
	assert_lt(b.physics.pos.distance_to(r.physics.pos), 0.5, "same track")
