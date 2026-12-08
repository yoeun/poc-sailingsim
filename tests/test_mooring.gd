extends GutTest
## Ticket 23: picking up a mooring ball in Cruise, lying to it, casting off.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const WORLD_SCENE: String = "res://world/world.tscn"
const BOW_X: float = 4.87

var _mode: StringName
var _clock: Dictionary
var _world: Node
var _seq: DockingSequence
var _boat: PlayerBoat
var _p: BoatPhysics
var _ball: MarkData


func before_each() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.default_path())
	add_child(_world)
	_world.set_physics_process(false)
	_seq = _world.get("docking")
	_boat = _world.call("boat")
	_p = _boat.physics
	for b: MarkData in _seq.pickup.balls:
		if String(b.id).begins_with("blue_lagoon_mooring_") and _ball == null:
			_ball = b
	Wind.main.set_now(deg_to_rad(75.0), 15.0 * KN, 0.0)


func after_each() -> void:
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func _bow_dist() -> float:
	return (_p.pos + _p.forward() * BOW_X).distance_to(_ball.position)


func _run_until(cond: Callable, max_s: float) -> float:
	var t: float = 0.0
	while t < max_s:
		_world.call("sim_step", DT)
		t += DT
		if bool(cond.call()):
			return t
	return -1.0


func _moor() -> void:
	var from: Vector2 = _ball.position
	var downwind: Vector2 = -DockPath.heading_vec(deg_to_rad(75.0))
	var pos: Vector2 = from + downwind * 21.0
	_p.pos = pos
	_p.heading = DockPath.bearing(pos, _ball.position)
	_p.u = 1.5 * KN
	_p.v = 0.0
	_p.sog = 1.5 * KN
	_boat.controls.cmd_lower_main(50.0)
	_boat.controls.cmd_furl_all()
	_p.jib_furl = 0.0
	_boat.snap_visual()


func test_pick_up_at_1_5_kn() -> void:
	assert_not_null(_ball, "a Blue Lagoon mooring")
	_moor()
	var tp: float = _run_until(func() -> bool: return _seq.prompt_owner == _seq.pickup, 10.0)
	assert_gt(tp, 0.0, "A: Pick up mooring")
	assert_eq(_seq.banner_kind(), &"prompt_mooring")
	var t: float = _run_until(
		func() -> bool: return _seq.state == DockingSequence.State.MOORED, 90.0
	)
	gut.p("moored %.1f s after the prompt" % t)
	assert_gt(t, 0.0, "moored")
	assert_lt(_bow_dist(), 4.0, "bow within 4 m of the ball (%.2f)" % _bow_dist())
	assert_true(_boat.nav_lights.moored)
	assert_false(_p.sleeping, "the boat lies to the pendant")
	assert_true(_world.call("can_skip"), "moored counts as anchored for skip time")


func test_swings_into_the_wind_and_stays_near() -> void:
	_moor()
	_run_until(func() -> bool: return _seq.state == DockingSequence.State.MOORED, 100.0)
	assert_eq(_seq.state, DockingSequence.State.MOORED)
	Wind.main.set_now(deg_to_rad(30.0), 15.0 * KN, 0.0)  # a 45 deg shift
	var far: float = 0.0
	for i: int in 60 * 60:
		_world.call("sim_step", DT)
		far = maxf(far, _bow_dist())
	var from: float = Wind.main.speed_from_at(_p.pos).y
	var off: float = absf(rad_to_deg(angle_difference(_p.heading, from)))
	# 30 deg: the hull's yaw damping (boat_config yaw_damp_*) makes the last part of the swing
	# slow; 45 deg off swings to about 27 deg in 60 s and keeps closing (ticket 23 notes).
	assert_lt(off, 30.0, "points into the wind within 60 s (%.1f deg off)" % off)
	assert_lt(far, 6.0, "stays within 6 m of the ball (%.2f)" % far)


func test_cast_off_frees_it() -> void:
	_moor()
	_run_until(func() -> bool: return _seq.state == DockingSequence.State.MOORED, 100.0)
	var n: int = _p.external_forces.size()
	InputRouter.command.emit(&"dock_hold")
	assert_eq(_seq.state, DockingSequence.State.CASTING_OFF)
	assert_eq(_p.external_forces.size(), n - 1, "the pendant is dropped")
	assert_false(_boat.nav_lights.moored)
	var t: float = _run_until(func() -> bool: return _seq.state == DockingSequence.State.NONE, 8.0)
	assert_almost_eq(t, 5.0, 0.1, "5 s slow astern, then control returns")
	assert_false(InputRouter.is_context_active(InputRouter.Context.AUTOMATED))
	_run_until(func() -> bool: return false, 3.0)
	assert_null(_seq.prompt_owner, "not offered again at once")
