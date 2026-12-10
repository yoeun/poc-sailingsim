extends GutTest
## Issue #7: the Day sailer 26. Its data (particulars, price, rig, tiller, polar), the boat built
## from it, sailing, motoring, docking, mooring and anchoring headless in both regions, and a
## save round trip with this type.

const WORLD_SCENE: String = "res://world/world.tscn"
const ID: StringName = &"daysailer26"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const BOW_X: float = 3.93

var _mode: StringName
var _clock: Dictionary
var _contacts: int = 0
var _groundings: int = 0
var _amp_saved: float = 0.0


func before_each() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	_amp_saved = Waves.cfg().amp_scale
	Game.mode = &"cruise"
	Game.pending_load = {}
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_contacts = 0
	_groundings = 0
	Events.hull_contact.connect(_on_contact)
	Events.grounded.connect(_on_grounded)


func after_each() -> void:
	Events.hull_contact.disconnect(_on_contact)
	Events.grounded.disconnect(_on_grounded)
	Seabed.depth_override = Callable()
	Waves.cfg().amp_scale = _amp_saved
	Game.pending_load = {}
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false
	Wind.main = null


func _on_contact(_speed: float, _hard: bool, _dmg: float) -> void:
	_contacts += 1


func _on_grounded(_severity: float) -> void:
	_groundings += 1


func test_data() -> void:
	var t: BoatType = BoatTypes.get_type(ID)
	assert_eq(t.id, ID)
	assert_eq(tr(t.name_key), "Day sailer 26")
	assert_eq(t.price, 18000, "about $18,000 for #9")
	assert_eq(BoatTypes.main().ids.find(ID), 1, "listed after the Sloop 32")
	var p: BoatConfig = t.physics
	assert_eq([p.loa_m, p.lwl_m, p.beam_m, p.draft_m], [7.9, 6.9, 2.6, 1.3])
	assert_eq(p.mass_kg, 1800.0)
	assert_eq([p.main_area_m2, p.jib_area_m2], [14.0, 10.0])
	assert_eq(p.reef_area_factor.size(), 3, "two reefs, as the Sloop")
	assert_eq(t.steering, &"tiller")
	assert_eq(t.berth_length_m(), 7.9)
	assert_eq(t.berth_beam_m(), 2.6)
	assert_eq(t.berth_draft_m(), 1.3)
	assert_almost_eq(t.stem_z(), -3.95, 1e-4)
	assert_almost_eq(t.transom_z(), 3.95, 1e-4)
	assert_eq(t.grounding.keel_draft, p.draft_m)
	assert_almost_eq(t.motor.tank_l, 25.0, 1e-6)
	assert_lt(t.motor.thrust_ahead_n, BoatTypes.default_type().motor.thrust_ahead_n)
	assert_lt(t.outline[0].x, BoatTypes.default_type().outline[0].x, "a smaller contact outline")
	assert_not_null(t.default_livery)


func test_polar_is_a_small_lively_boat() -> void:
	var t: BoatType = BoatTypes.get_type(ID)
	var sloop: BoatType = BoatTypes.default_type()
	var hull_speed_kn: float = 6.4
	for tws: float in [6.0, 8.0, 10.0, 12.0, 16.0, 20.0, 25.0]:
		for twa: float in [60.0, 90.0, 120.0, 150.0, 180.0]:
			var v: float = t.polar.speed_kn(tws, twa)
			assert_lte(v, hull_speed_kn + 0.2, "TWS %d TWA %d: %.2f kn" % [tws, twa, v])
			assert_lt(v, sloop.polar.speed_kn(tws, twa) + 0.01, "slower than the Sloop")
	var up: float = t.polar.best_upwind_twa(12.0)
	assert_between(up, 40.0, 50.0, "beat angle %.0f" % up)
	var auto: AutoConfig = t.auto_config(load(Autopilot.CONFIG_PATH) as AutoConfig)
	assert_eq(auto.reef1_kn, 14.0, "first reef at about 14 kn")
	assert_lt(auto.reef2_kn, load(Autopilot.CONFIG_PATH).reef2_kn, "reefs earlier than the Sloop")


func test_builds_with_a_tiller() -> void:
	var w: Node = _world(&"", true)
	var boat: PlayerBoat = w.call("boat")
	var t: BoatType = BoatTypes.get_type(ID)
	assert_eq(boat.boat_type, t)
	assert_eq(boat.physics.cfg, t.physics)
	assert_eq(boat.motor.cfg, t.motor)
	assert_eq(boat.anchor.cfg, t.anchor)
	assert_eq(boat.autopilot.polar, t.polar)
	assert_eq(boat.autopilot.cfg.reef1_kn, 14.0)
	var hull := boat.get_node(^"Hull") as MeshInstance3D
	assert_almost_eq(hull.mesh.get_aabb().size.z, 7.9, 0.02, "LOA")
	assert_almost_eq(hull.mesh.get_aabb().size.x, 2.6, 0.1, "beam")
	var tiller := boat.get_node(^"Wheel") as Wheel
	assert_not_null(tiller.get_node_or_null(^"Tiller"), "a tiller, not a wheel")
	assert_null(tiller.get_node_or_null(^"Wheel"), "no wheel")
	tiller.set_rudder(deg_to_rad(20.0))
	assert_almost_eq(tiller.wheel_angle(), -deg_to_rad(20.0), 1e-5)
	assert_lt(tiller.get_node(^"Tiller").position.z, boat.boat_type.transom_z())
	# First person: the eye is at the tiller, forward of the rudder head.
	var rig := FirstPersonRig.new()
	rig.boat = boat
	add_child_autofree(rig)
	var eye: Vector3 = rig.eye_local()
	assert_lt(eye.z, t.pedestal_z, "forward of the rudder head")
	assert_gt(eye.z, t.cockpit_z.x, "inside the cockpit")
	# The masthead light, cleat and outline follow the type.
	assert_almost_eq(boat.nav_lights.lamp(&"anchor").position.y, t.mast_top_y + 0.0, 1.0)
	assert_eq(boat.props.bow_cleat(), t.bow_cleat)
	assert_eq((w.get("hull_contact") as HullContact).outline, t.outline)


func test_sails_and_motors_in_both_regions() -> void:
	for region: StringName in [&"", &"northwest"]:
		var w: Node = _world(region, false)
		var boat: PlayerBoat = w.call("boat")
		var p: BoatPhysics = boat.physics
		Wind.main.set_now(deg_to_rad(90.0), 12.0 * KN, 0.0)
		var start: Vector2 = p.pos
		p.heading = deg_to_rad(0.0)
		boat.snap_visual()
		if not boat.autopilot.enabled:
			boat.autopilot.toggle()
		boat.autopilot.set_destination(start + Vector2(0.0, -600.0), &"point", &"test")
		SimRunner.new(w).run_for(60.0)
		assert_false(is_nan(p.pos.x) or is_nan(p.heading), "%s: no NaN" % region)
		assert_gt(
			p.pos.distance_to(start),
			40.0,
			"%s: sails (%.0f m)" % [region, p.pos.distance_to(start)]
		)
		assert_lt(absf(rad_to_deg(p.heel)), 40.0)
		w.queue_free()
		await get_tree().process_frame


func test_motor_speed() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	var w: Node = _world(&"", true)
	var boat: PlayerBoat = w.call("boat")
	Wind.main.set_now(0.0, 0.0, 0.0)
	boat.controls.cmd_lower_main(50.0)
	boat.controls.cmd_furl_all()
	boat.physics.main_hoist = 0.0
	boat.physics.jib_furl = 0.0
	boat.motor.cmd_toggle()
	SimRunner.new(w).run_for(4.0)
	assert_eq(boat.motor.state, Motor.State.RUNNING)
	boat.motor.cmd_set_step(boat.motor.cfg.steps.size() - 1)
	SimRunner.new(w).run_for(60.0)
	var kn: float = boat.physics.sog / KN
	gut.p("full ahead %.2f kn" % kn)
	assert_between(kn, 4.0, 5.8, "full ahead %.1f kn" % kn)


func test_anchors() -> void:
	var t: BoatType = BoatTypes.get_type(ID)
	Seabed.depth_override = func(_p: Vector2) -> float: return 5.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	Wind.main = Wind.new(7, 0.0, 12.0 * KN, 0.0)
	Waves.cfg().amp_scale = 0.0
	var bp := BoatPhysics.new(t.physics)
	bp.boat_type = t
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	var a: Anchor = autofree(Anchor.new())
	a.cfg = t.anchor
	a.physics = bp
	bp.u = -0.5
	bp.step(DT)
	a.cmd_tap()
	assert_eq(a.state, Anchor.State.DROPPING)
	var set_s: float = -1.0
	for i: int in roundi(240.0 / DT):
		Wind.main.step(DT)
		a.tick(DT)
		bp.step(DT)
		if a.state == Anchor.State.SET:
			set_s = float(i) * DT
			break
	Seabed.bottom_override = Callable()
	assert_gt(set_s, 0.0, "the anchor sets")
	for i: int in roundi(120.0 / DT):
		Wind.main.step(DT)
		a.tick(DT)
		bp.step(DT)
	assert_eq(a.state, Anchor.State.SET, "and holds in 12 kn")
	assert_lt(bp.sog, 0.3)


func test_docks_moors_and_casts_off_in_both_regions() -> void:
	for region: StringName in [&"", &"northwest"]:
		var w: Node = _world(region, false)
		var seq: DockingSequence = w.get("docking")
		var boat: PlayerBoat = w.call("boat")
		var p: BoatPhysics = boat.physics
		var d: DockData = null
		for dd: DockData in seq.docks:
			if not dd.berths.is_empty():
				d = dd
				break
		assert_not_null(d, "%s: a dock" % region)
		for deg: float in [0.0, 180.0]:
			Wind.main.set_now(deg_to_rad(deg), 12.0 * KN, 0.0)
			_contacts = 0
			_groundings = 0
			_auto_on(boat)
			seq.dock_now(d, 0, false)
			assert_eq(seq.state, DockingSequence.State.DOCKED, "%s: docked" % region)
			_step_until(
				w,
				func() -> bool: return boat.controls.main_state == BoatControls.MainState.DOWN,
				60.0
			)
			seq.cast_off()
			var t: float = _step_until(
				w, func() -> bool: return seq.state == DockingSequence.State.NONE, 400.0
			)
			assert_gt(t, 0.0, "%s wind %d: cast off done" % [region, int(deg)])
			_step_until(w, func() -> bool: return false, 90.0)
			assert_eq(_contacts, 0, "%s wind %d: no hull contact" % [region, int(deg)])
			assert_eq(_groundings, 0, "%s wind %d: no grounding" % [region, int(deg)])
			assert_eq(boat.controls.main_state, BoatControls.MainState.UP, "main up again")
		# A mooring ball, if the region has one.
		if not seq.pickup.balls.is_empty():
			var ball: MarkData = seq.pickup.balls[0]
			var into: float = deg_to_rad(90.0)
			Wind.main.set_now(into, 12.0 * KN, 0.0)
			p.sleeping = false
			p.pos = ball.position - DockPath.heading_vec(into) * (seq.cfg.mooring_bow_off_m + BOW_X)
			p.heading = into
			p.u = 0.0
			p.v = 0.0
			p.yaw_rate = 0.0
			boat.snap_visual()
			seq.start_mooring(ball)
			var tm: float = _step_until(
				w, func() -> bool: return seq.state == DockingSequence.State.MOORED, 60.0
			)
			assert_gt(tm, 0.0, "%s: moored to %s" % [region, ball.id])
			seq.cast_off()
			_step_until(w, func() -> bool: return seq.state == DockingSequence.State.NONE, 60.0)
			assert_eq(seq.state, DockingSequence.State.NONE, "%s: off the ball" % region)
		w.queue_free()
		await get_tree().process_frame


func test_save_round_trip_keeps_the_type() -> void:
	var w: Node = _world(&"", true)
	var boat: PlayerBoat = w.call("boat")
	boat.physics.pos = Vector2(120.0, -80.0)
	boat.physics.heading = 1.2
	var d: Dictionary = SaveGame.capture(w)
	assert_eq(d.get("boat_type"), "daysailer26")
	assert_eq(SaveGame.boat_type_id(d), ID)
	var parsed: Variant = JSON.parse_string(JSON.stringify(d, "", false, true))
	assert_true(parsed is Dictionary)
	w.free()
	Game.pending_load = parsed
	var w2: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w2.set("region_path", SaveGame.region_path(parsed))
	add_child_autofree(w2)
	w2.set_physics_process(false)
	Game.pending_load = {}
	var b2: PlayerBoat = w2.call("boat")
	assert_eq(b2.boat_type.id, ID, "loads the Day sailer 26 with no setup call")
	assert_almost_eq(b2.physics.pos.x, 120.0, 0.01)
	assert_eq(b2.livery.name, "Little Gull")
	assert_eq(b2.get_node(^"Wheel").get_node_or_null(^"Tiller") != null, true)
	assert_eq(SaveGame.boat_type_id({"boat_type": "daysailer26"}), ID)


func _world(region: StringName, open: bool) -> Node:
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	if open:
		Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
		w.set("region_path", "")
	else:
		w.set(
			"region_path",
			RegionIndex.path_for(region) if region != &"" else RegionIndex.default_path()
		)
	(w.get_node(^"PlayerBoat") as PlayerBoat).setup(BoatTypes.get_type(ID), null)
	add_child_autofree(w)
	w.set_physics_process(false)
	Wind.main.set_now(0.0, 8.0 * KN, 0.0)
	return w


func _auto_on(boat: PlayerBoat) -> void:
	var ap: Autopilot = boat.autopilot
	if ap.enabled:
		ap.toggle()
	ap.clear_destination()
	ap.toggle()


func _step_until(w: Node, cond: Callable, max_s: float) -> float:
	var t: float = 0.0
	while t < max_s:
		w.call("sim_step", DT)
		t += DT
		if bool(cond.call()):
			return t
	return -1.0
