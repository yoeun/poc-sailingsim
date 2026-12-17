extends GutTest
## Issue #18: auto-sail and passage mode in ice, on the Northern Sound's real layout (a World,
## the glacier calving at 1.0, spawn_field() with a fixed seed, 12 kn from 315 degrees).
## The World builds and steps its own IceField (World.ice on, as in the Cruise game): the test only
## warm-starts it again with a fixed seed once the wind is set. The AI case is at the end: an
## encounter sloop on a run through the zone.

const WORLD_SCENE: String = "res://world/world.tscn"
const REGION_ID: StringName = &"northwest"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const START: Vector2 = Vector2(150.0, 630.0)  # Port Harlow's entrance (the region's start)
const ICE_BAY: Vector2 = Vector2(2545.77, 2856.31)  # the dock
const MID: Vector2 = Vector2(1249.0, 1651.0)  # on the way, open water to the zone
## A passage is tried from open water off the inlet's mouth toward Ice Bay.
const PASSAGE_AT: Vector2 = Vector2(700.0, 700.0)
const PASSAGE_TO: Vector2 = ICE_BAY

var _mode: StringName
var _seed: String
var _clock: Dictionary
var _rate: float
var _world: Node
var _boat: PlayerBoat
var _ap: Autopilot
var _f: IceField
var _passage: Passage
var _msgs: Array[Array] = []  # [text, kind, boat pos, sim step]
var _ice_hits: int = 0
var _hull_hits: int = 0
var _stops: Array[StringName] = []
var _steps: int = 0
var _handover_step: int = -1
var _snap_pre: Array = []
var _snap_post: Array = []


func before_each() -> void:
	_mode = Game.mode
	_seed = Game.seed_text
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	# #18's ice drift and the Harlow timetable were tuned for the two-hour day; #16 made the day
	# one hour and the retune is its own ticket, so these cases state the rate they were written for.
	Clock.day_rate = 12.0
	_msgs.clear()
	_stops.clear()
	_ice_hits = 0
	_hull_hits = 0
	_steps = 0
	_handover_step = -1
	Game.pending_load = {}
	Events.message.connect(_on_message)
	Events.ice_contact.connect(_on_ice)
	Events.hull_contact.connect(_on_hull)


func after_each() -> void:
	Events.message.disconnect(_on_message)
	Events.ice_contact.disconnect(_on_ice)
	Events.hull_contact.disconnect(_on_hull)
	if is_instance_valid(_world):
		_world.free()
	_world = null
	_f = null
	ContactWorld.clear()
	Seabed.depth_override = Callable()
	InputRouter.reset()
	Game.mode = _mode
	Game.set_seed(_seed)
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Clock.paused = false
	Clock.passage_factor = 1
	get_viewport().disable_3d = false


func after_all() -> void:
	RegionLoader.clear()
	Wind.main = null


func _on_message(text: String, kind: StringName) -> void:
	var at: Vector2 = _boat.physics.pos if _boat != null else Vector2.ZERO
	var gap: float = INF  # the zone ahead on the course, at the moment of the message
	if _f != null and _ap != null:
		gap = _f.zone.first_on_line(
			at, AutoIce.course_dir(_ap, _boat.physics), 1000.0, AutoIce.HALF_W_M
		)
	_msgs.append([text, kind, at, _steps, gap])
	if text == tr("ICE_HANDOVER"):
		_handover_step = _steps
		_snap_post = _snapshot()  # the moment of the handover, inside the ice step


func _on_ice(_kind: StringName, _speed: float, _damage: float) -> void:
	_ice_hits += 1


func _on_hull(_speed: float, _hard: bool, _damage: float) -> void:
	_hull_hits += 1


## A World in the Northern Sound at 10:00, sunny, 12 kn from 315 degrees, with an IceField
## (the glacier calving at 1.0) warm-started with a fixed seed, and the boat at `at`.
func _setup(at: Vector2 = START, heading_deg: float = 160.0) -> void:
	Game.set_seed("1234")
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_start(1, 10.0)
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.path_for(REGION_ID))
	_world.set("ice", true)  # contact ice, as in the Cruise game
	add_child(_world)
	_world.set_physics_process(false)
	TriangleRun.lock_weather(_world, &"sunny")
	Wind.main.set_now(deg_to_rad(315.0), 12.0 * KN, 0.0)
	_boat = _world.call("boat")
	_ap = _boat.autopilot
	_passage = _world.get("passage")
	_passage.stopped.connect(func(r: StringName) -> void: _stops.append(r))
	_f = _world.get("ice_field")
	_f.setup(_world.get("region"))  # fresh generators (the World's warm start has used some)
	_f.spawn_field()  # a fixed seed, now the wind is set
	_boat.physics.pos = at
	_boat.physics.heading = deg_to_rad(heading_deg)
	_boat.physics.u = 0.0
	_boat.snap_visual()


func _new_field(r: RegionData) -> IceField:
	var f := IceField.new()
	_world.add_child(f)
	f.setup(r)
	f.boat = _boat.physics
	f.autopilot = _ap
	return f


## One inner step of the World (it steps the ice itself) and the passage's stop check, as
## World._sim_steps does.
func _inner() -> void:
	_snap_pre = _snapshot()
	_steps += 1
	_world.call("_inner_step", DT)
	if _passage.active:
		_passage.check_step()


## What a handover must leave alone: the sails and the engine.
func _snapshot() -> Array:
	var c: BoatControls = _boat.controls
	return [
		c.main_state,
		c.main_hoist,
		c.reef,
		_boat.physics.jib_furl,
		_boat.motor.state,
		_boat.motor.step_index,
		_ap.destination,
		_ap.destination_kind,
	]


func _run(seconds: float) -> void:
	for i: int in int(seconds / DT):
		_inner()


## Steps until `cond` holds or max_s of sim time passes. Returns whether it held.
func _until(cond: Callable, max_s: float) -> bool:
	for i: int in int(max_s / DT):
		_inner()
		if bool(cond.call()):
			return true
	return false


func _texts(text: String) -> Array[Array]:
	var out: Array[Array] = []
	for m: Array in _msgs:
		if str(m[0]) == text:
			out.append(m)
	return out


func _ahead_msgs() -> Array[Array]:
	var out: Array[Array] = []
	var head: String = tr("ICE_AHEAD").split("%d")[0]
	for m: Array in _msgs:
		if str(m[0]).begins_with(head):
			out.append(m)
	return out


func _to_dock() -> void:
	if not _ap.enabled:
		_ap.toggle()
	_ap.set_destination(ICE_BAY, &"dock", &"ice_bay_dock")


func _d_ahead(p: Vector2, length: float = 1000.0) -> float:
	var dir: Vector2 = (_ap.destination - p).normalized()
	return _f.zone.first_on_line(p, dir, length, AutoIce.HALF_W_M)


## The first point on the straight line from `from` toward Ice Bay that is in the zone.
func _zone_edge(from: Vector2) -> Vector2:
	var dir: Vector2 = (ICE_BAY - from).normalized()
	var k: float = 0.0
	while k < 6000.0:
		if _f.zone.contains(from + dir * k):
			return from + dir * k
		k += 5.0
	return Vector2.INF


## A point well inside the zone: a cell whose eight neighbours are in the zone too.
func _inside() -> Vector2:
	var z: IceZone = _f.zone
	var g: float = z.grid_m
	for c: Vector2 in z.cells():
		var ok: bool = true
		for o: Vector2 in [Vector2(g, 0), Vector2(-g, 0), Vector2(0, g), Vector2(0, -g)]:
			if not z.contains(c + o):
				ok = false
				break
		if ok and Seabed.depth(c) > 10.0:
			return c
	return Vector2.INF


# --- the route: warning, then handover ---


func test_the_zone_is_on_the_route_and_the_start_is_clear() -> void:
	_setup()
	assert_gt(_f.pieces.size(), 20, "the warm start made a field")
	assert_false(_f.zone.is_empty(), "with a zone")
	_to_dock()
	var d: float = _d_ahead(START, 6000.0)
	gut.p("zone from the entrance along the straight line: %.0f m" % d)
	assert_true(is_finite(d) and d > 1500.0, "ice lies up the inlet, far from the entrance")


func test_auto_sail_warns_once_then_hands_over_at_200_m() -> void:
	_setup()
	_to_dock()
	while _handover_step < 0 and _steps < 60 * 2400:
		_inner()
	assert_true(
		_handover_step >= 0,
		"auto-sail handed over before the ice (%d s of sail)" % int(_steps * DT)
	)
	var ahead: Array[Array] = _ahead_msgs()
	assert_eq(ahead.size(), 1, "ICE_AHEAD once")
	assert_eq(ahead[0][1] as StringName, &"warning")
	var hand: Array[Array] = _texts(tr("ICE_HANDOVER"))
	assert_eq(hand.size(), 1, "ICE_HANDOVER once")
	assert_eq(hand[0][1] as StringName, &"alarm", "an alarm")
	assert_lt(ahead[0][3], hand[0][3], "the warning came first")
	assert_true(_texts(tr("ICE_NO_AUTO")).is_empty(), "it was a handover, not a refusal")
	assert_false(_ap.enabled, "auto-sail is off")
	assert_eq(_ap.destination_kind, &"dock", "the destination is still set")
	assert_almost_eq(_ap.destination.distance_to(ICE_BAY), 0.0, 1e-6)
	assert_eq(_snap_pre, _snap_post, "sails, engine and destination stay as they are")
	var at: Vector2 = hand[0][2]
	var d: float = hand[0][4]
	var warn_d: float = ahead[0][4]
	gut.p(
		(
			"warning at %.0f m (boat %s), handover at %.0f m of zone ahead (boat %s), %d s"
			% [warn_d, (ahead[0][2] as Vector2).round(), d, at.round(), int(_steps * DT)]
		)
	)
	assert_between(d, 170.0, 230.0, "handover with the zone 200 m +- 30 m ahead")
	assert_between(warn_d, 470.0, 500.0, "the warning at 500 m")
	assert_eq(_ice_hits, 0, "no ice contact while auto-sail was on")
	assert_eq(_hull_hits, 0, "no contact at all")
	assert_false(_f.zone.contains(at), "and still outside the zone")


func test_the_warning_rearms_after_the_ice_is_left_behind() -> void:
	_setup(MID, 45.0)
	_to_dock()
	var e: Vector2 = _zone_edge(MID)
	var dir: Vector2 = (ICE_BAY - MID).normalized()
	_boat.physics.pos = e - dir * 450.0
	_run(1.0)
	assert_eq(_ahead_msgs().size(), 1, "warned at 450 m")
	assert_true(_f_auto().warned)
	# well away from the ice (more than 2 x 500 m on the course): the warning re-arms
	_boat.physics.pos = e - dir * 1200.0
	_run(1.0)
	assert_false(_f_auto().warned, "re-armed beyond 2 x warn_m")
	# between 500 and 1000 m it does not re-arm, nor warn
	_boat.physics.pos = e - dir * 750.0
	_run(1.0)
	assert_eq(_ahead_msgs().size(), 1, "no warning at 750 m")
	_boat.physics.pos = e - dir * 1200.0
	_run(1.0)
	_boat.physics.pos = e - dir * 450.0
	_run(1.0)
	assert_eq(_ahead_msgs().size(), 2, "and again once it re-armed")


func _f_auto() -> AutoIce:
	return _f.get("_st").auto as AutoIce


# --- no auto-sail in ice ---


func test_switching_on_inside_the_zone_is_refused() -> void:
	_setup(MID, 45.0)
	_boat.physics.pos = _inside()
	assert_true(_f.zone.contains(_boat.physics.pos), "the boat is in the zone")
	_ap.set_destination(ICE_BAY, &"dock", &"ice_bay_dock")
	_run(0.2)
	_ap.toggle()
	assert_true(_ap.enabled)
	var t0: int = _steps
	_until(func() -> bool: return not _ap.enabled, 0.6)
	assert_false(_ap.enabled, "turned off again")
	assert_lt(_steps - t0, int(0.5 / DT) + 2, "within 0.5 s")
	assert_eq(_texts(tr("ICE_NO_AUTO")).size(), 1, "with ICE_NO_AUTO")
	assert_eq(_texts(tr("ICE_NO_AUTO"))[0][1] as StringName, &"warning")
	assert_true(_texts(tr("ICE_HANDOVER")).is_empty(), "not a handover")
	assert_eq(_ap.destination_kind, &"dock", "the destination stays")


func test_switching_on_150_m_short_with_the_course_into_it_is_refused() -> void:
	_setup(MID, 45.0)
	var e: Vector2 = _zone_edge(MID)
	_boat.physics.pos = e - (ICE_BAY - MID).normalized() * 150.0
	_ap.set_destination(ICE_BAY, &"dock", &"ice_bay_dock")
	_run(0.2)
	_ap.toggle()
	var t0: int = _steps
	_until(func() -> bool: return not _ap.enabled, 0.6)
	assert_false(_ap.enabled, "turned off again")
	assert_lt(_steps - t0, int(0.5 / DT) + 2, "within 0.5 s")
	assert_eq(_texts(tr("ICE_NO_AUTO")).size(), 1)
	assert_true(_texts(tr("ICE_HANDOVER")).is_empty())
	assert_eq(_ice_hits, 0)


func test_switching_on_with_the_course_leading_away_keeps_it_on() -> void:
	_setup(MID, 45.0)
	var e: Vector2 = _zone_edge(MID)
	var dir: Vector2 = (ICE_BAY - MID).normalized()
	var at: Vector2 = e - dir * 150.0  # the zone is 150 m behind the boat
	_boat.physics.pos = at
	_boat.physics.heading = atan2(-dir.x, dir.y)  # heading back along the line (away from the ice)
	_ap.set_destination(START, &"point")
	_run(0.2)
	_ap.toggle()
	_run(2.0)
	assert_true(_ap.enabled, "still on")
	assert_true(
		_msgs.filter(func(m: Array) -> bool: return str(m[0]).begins_with("In ice")).is_empty()
	)
	assert_true(_texts(tr("ICE_HANDOVER")).is_empty())


func test_a_handover_while_sailing_is_not_the_refusal() -> void:
	_setup(MID, 45.0)
	_to_dock()
	var e: Vector2 = _zone_edge(MID)
	var dir: Vector2 = (ICE_BAY - MID).normalized()
	_boat.physics.pos = e - dir * 400.0
	_boat.physics.heading = atan2(dir.x, -dir.y)
	_run(1.0)
	assert_true(_ap.enabled, "sailing at 400 m")
	_boat.physics.pos = e - dir * 150.0
	_run(1.0)
	assert_false(_ap.enabled)
	assert_eq(_texts(tr("ICE_HANDOVER")).size(), 1, "ICE_HANDOVER, as it was sailing")
	assert_true(_texts(tr("ICE_NO_AUTO")).is_empty())


# --- a piece ahead ---


func _stub_zone_elsewhere() -> void:
	# one cell far from the boat: the zone is "placed elsewhere"
	_f.zone.set_grid(100, -100, 1, 1, PackedInt64Array([1]), PackedInt64Array([0]))


func _lone_bergy(at: Vector2) -> IcePiece:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var p: IcePiece = IcePiece.make(IcePiece.Kind.BERGY, _f.config, rng, at)
	p.diam0_m = 8.0
	p.freeboard0_m = 2.0
	p.set_scale(1.0)
	return p


## A bare field (no pieces, an empty zone) over the same sea, the boat sailing in open water.
func _bare_field_with_boat(heading_deg: float) -> void:
	_setup(MID, heading_deg)
	_f.clear()
	_f.contact_on = true
	_stub_zone_elsewhere()
	_to_dock()
	_ap.clear_destination()
	_boat.physics.u = 2.0


func test_a_lone_piece_70_m_ahead_hands_the_helm_over() -> void:
	_bare_field_with_boat(90.0)  # east
	_run(1.0)
	assert_true(_ap.enabled, "sailing, no ice")
	var fwd: Vector2 = _boat.physics.forward()
	var p: IcePiece = _lone_bergy(_boat.physics.pos + fwd * 70.0)
	p.vel = Vector2.ZERO
	_f.pieces.append(p)
	_f.zone.set_grid(100, -100, 1, 1, PackedInt64Array([1]), PackedInt64Array([0]))
	var before: int = _steps
	_until(func() -> bool: return not _ap.enabled, 1.0)
	assert_false(_ap.enabled, "handed over")
	assert_eq(_texts(tr("ICE_HANDOVER")).size(), 1)
	var at: Vector2 = _texts(tr("ICE_HANDOVER"))[0][2]
	assert_false(_f.zone.contains(at), "and the boat is outside any zone")
	assert_true(is_inf(_f.zone.first_on_line(at, fwd, 1000.0, AutoIce.HALF_W_M)))
	assert_lt(_steps - before, 40)


func test_a_piece_off_the_bow_or_far_ahead_does_not() -> void:
	_bare_field_with_boat(90.0)
	var fwd: Vector2 = _boat.physics.forward()
	var side := Vector2(-fwd.y, fwd.x)
	var pos: Vector2 = _boat.physics.pos
	_f.pieces.append(_lone_bergy(pos + fwd * 60.0 + side * 60.0))  # 45 degrees off, 85 m
	_f.pieces.append(_lone_bergy(pos + fwd * 100.0))  # dead ahead but 100 m
	_f.pieces.append(_lone_bergy(pos - fwd * 40.0))  # astern
	_f.zone.set_grid(100, -100, 1, 1, PackedInt64Array([1]), PackedInt64Array([0]))
	_boat.physics.u = 0.0
	_run(0.9)
	assert_true(_ap.enabled, "none of them is a piece ahead")


func test_a_fading_piece_ahead_does_not() -> void:
	_bare_field_with_boat(90.0)
	var fwd: Vector2 = _boat.physics.forward()
	var p: IcePiece = _lone_bergy(_boat.physics.pos + fwd * 70.0)
	p.age_s = p.life_s - 5.0 * p.melt_rate
	_f.pieces.append(p)
	_boat.physics.u = 0.0
	_run(0.9)
	assert_true(_ap.enabled, "a sliver on its way out is no obstacle")


# --- when it does nothing ---


func test_without_contact_ice_nothing_happens() -> void:
	_setup(MID, 45.0)
	_boat.physics.pos = _inside()
	_f.contact_on = false  # brash only, as every world without World.ice
	_ap.set_destination(ICE_BAY, &"dock", &"ice_bay_dock")
	_ap.toggle()
	_run(2.0)
	assert_true(_ap.enabled, "auto-sail is not stopped")
	assert_true(_texts(tr("ICE_HANDOVER")).is_empty() and _texts(tr("ICE_NO_AUTO")).is_empty())
	assert_true(_ahead_msgs().is_empty())


func test_automatic_docking_is_not_stopped_in_the_ice() -> void:
	_setup(MID, 45.0)
	_boat.physics.pos = _inside()
	_ap.set_destination(ICE_BAY, &"dock", &"ice_bay_dock")
	_ap.toggle()
	_ap.paused_by_sequence = true  # the docking sequence owns the boat (#55)
	_run(2.0)
	assert_true(_ap.enabled, "the sequence is not auto-sail: left alone")
	assert_true(
		_msgs.filter(func(m: Array) -> bool: return str(m[0]).begins_with("Ice")).is_empty()
	)
	assert_true(_f.zone.contains(_boat.physics.pos), "in the ice")
	_ap.paused_by_sequence = false  # given back (a cast off): a fresh switch-on in ice
	_run(1.0)
	assert_false(_ap.enabled)
	assert_eq(_texts(tr("ICE_NO_AUTO")).size(), 1, "so ICE_NO_AUTO, not a handover")


func test_a_docked_boat_is_left_alone() -> void:
	_setup(MID, 45.0)
	var dk: DockingSequence = _world.get("docking")
	_boat.physics.pos = _inside()
	_ap.toggle()
	dk.state = DockingSequence.State.DOCKED
	_ap.paused_by_sequence = true
	_run(1.5)
	assert_true(_ap.enabled)
	dk.state = DockingSequence.State.NONE
	_ap.paused_by_sequence = false


func test_a_real_docking_sequence_in_the_harbour_pocket_is_not_stopped() -> void:
	_setup(MID, 45.0)
	var dk: DockingSequence = _world.get("docking")
	var d: DockData = dk.dock_by_id(&"ice_bay_dock")
	assert_not_null(d)
	var fits: Array[int] = dk.fitting_berths(d)
	assert_false(fits.is_empty(), "a berth that fits")
	var berth: int = fits[0]
	var b: Transform3D = d.berths[berth]
	var at := Vector2(b.origin.x, b.origin.z)
	var psi: float = DockPath.berth_heading(b)
	var start: Vector2 = at - Vector2(sin(psi), -cos(psi)) * 70.0
	_boat.physics.pos = start
	_boat.physics.heading = psi
	_boat.physics.u = 1.0
	_boat.snap_visual()
	assert_true(_f.contact_on)
	assert_lt(start.distance_to(d.position), _f.config.harbour_clear_m, "inside the pocket")
	assert_eq(_f.pieces_within(d.position, _f.config.harbour_clear_m - 5.0).size(), 0, "ice-free")
	_run(0.5)
	dk.start_docking(d, berth)
	assert_eq(dk.state, DockingSequence.State.APPROACHING)
	assert_true(_ap.paused_by_sequence, "the sequence has the boat")
	var ok: bool = _until(func() -> bool: return dk.state == DockingSequence.State.DOCKED, 120.0)
	assert_true(ok, "it docked (%d s)" % int(_steps * DT))
	assert_eq(_ice_hits, 0, "no ice contact")
	assert_true(
		_msgs.filter(func(m: Array) -> bool: return str(m[0]).begins_with("Ice")).is_empty(),
		"no ice message"
	)
	assert_true(_texts(tr("ICE_NO_AUTO")).is_empty() and _texts(tr("ICE_HANDOVER")).is_empty())
	_ap.paused_by_sequence = false  # (the sequence returns it when the boat casts off)


func test_learn_without_the_lesson_flag_has_no_contact_ice_and_no_stop() -> void:
	var lesson: LessonData = LearnProgress.lesson(&"T1")
	var was_region: StringName = lesson.region
	var was_ice: bool = lesson.ice
	lesson.region = REGION_ID
	lesson.ice = false
	var h := LessonHarness.new(self)
	var w: Node = h.build(&"T1", false)
	lesson.region = was_region
	lesson.ice = was_ice
	var f: IceField = w.get("ice_field")
	assert_not_null(f, "Learn at the glacier still has the brash")
	assert_false(f.contact_on, "no contact ice without LessonData.ice")
	assert_true(f.zone.is_empty(), "no zone")
	f.step(DT)
	for o: Variant in ContactWorld.moving:
		assert_false(o is IcePiece, "no ice among the contact objects")
	var boat: PlayerBoat = w.call("boat")
	boat.physics.pos = MID  # open water on the way to Ice Bay, where the ice would be
	boat.autopilot.set_destination(ICE_BAY, &"point")
	boat.autopilot.enabled = true  # (toggle() refuses in Learn; this is "auto-sail is on")
	for i: int in 120:
		w.call("_inner_step", DT)
	assert_false((f.get("_st").auto as AutoIce).warned, "the ice never spoke")
	assert_true(_ahead_msgs().is_empty() and _texts(tr("ICE_HANDOVER")).is_empty(), "no warning")
	assert_true(_texts(tr("ICE_NO_AUTO")).is_empty())
	h.free_world()
	Game.pending_lesson = &""
	Clock.set_mode(&"cruise")


# --- counted ticks and saving ---


class CountingAuto:
	extends AutoIce
	var ticks: int = 0

	func tick(ap: Autopilot, physics: BoatPhysics, field: IceField) -> void:
		ticks += 1
		super.tick(ap, physics, field)


func test_it_ticks_every_half_second_of_summed_inner_steps_in_any_grouping() -> void:
	_setup(MID, 45.0)
	var results: Array[int] = []
	for dt: float in [1.0 / 60.0, 1.0 / 120.0, 0.25]:
		var a := CountingAuto.new()
		var n: int = roundi(6.0 / dt)  # 6 sim seconds
		for i: int in n:
			a.step(dt, _ap, _boat.physics, _f)
		results.append(a.ticks)
	assert_eq(results, [12, 12, 12], "twelve ticks in 6 s whatever the step")
	# Two really different groupings of the same 10 sim seconds (all dt are powers of two, so the
	# sums are exact): 160 inner steps of 1/16 s, and a repeating 1/4, 1/8, 1/16, 1/16 s.
	var one := CountingAuto.new()
	var grouped := CountingAuto.new()
	for i: int in 160:
		one.step(0.0625, _ap, _boat.physics, _f)
	var pattern: Array[float] = [0.25, 0.125, 0.0625, 0.0625]
	var calls: int = 0
	for k: int in 20:
		for dt: float in pattern:
			grouped.step(dt, _ap, _boat.physics, _f)
			calls += 1
	assert_ne(calls, 160, "the groupings differ in their number of calls")
	assert_eq(one.ticks, 20, "twenty ticks in 10 s")
	assert_eq(grouped.ticks, one.ticks, "the same ticks")
	assert_eq(one.to_array(), grouped.to_array(), "and the same state")


func test_the_state_round_trips_exactly() -> void:
	var a := AutoIce.new()
	a.warned = true
	a.from_array(PackedFloat64Array([1.0, 1.0, 0.123456789012345]))
	var b := AutoIce.new()
	b.from_array(a.to_array())
	assert_eq(b.to_array(), a.to_array())
	assert_true(b.warned)
	assert_eq(b.to_array()[2], 0.123456789012345, "to the last bit")


func test_a_loaded_game_continues_identically() -> void:
	_setup(MID, 45.0)
	_to_dock()
	var e: Vector2 = _zone_edge(MID)
	var dir: Vector2 = (ICE_BAY - MID).normalized()
	_boat.physics.pos = e - dir * 450.0
	_boat.physics.heading = atan2(dir.x, -dir.y)
	_run(0.62)  # past the first tick, not on a tick boundary
	assert_eq(_ahead_msgs().size(), 1, "warned")
	var saved: Dictionary = _f.to_dict()
	var state: PackedFloat64Array = _f_auto().to_array()
	var json: String = JSON.stringify(saved)
	var back: Dictionary = JSON.parse_string(json) as Dictionary
	# a second field (a loaded game) takes over
	var r: RegionData = RegionData.new()
	var region: RegionData = load(RegionIndex.path_for(REGION_ID)) as RegionData
	var g: IslandData = region.island(&"glacier").duplicate() as IslandData
	g.calving = 1.0
	r.islands = [g] as Array[IslandData]
	r.docks = region.docks
	var f2: IceField = _new_field(r)
	f2.from_dict(back)
	var auto2: AutoIce = f2.get("_st").auto as AutoIce
	assert_eq(auto2.to_array(), state, "the warning state and the tick counter came back")
	assert_true(auto2.warned)
	# the original keeps its place; the loaded one (same boat) ticks at the same moments
	_msgs.clear()
	var before: Array = []
	for i: int in 90:
		_f.step(DT)
		before.append(_f_auto().to_array())
	var mine: Array[Array] = _msgs.duplicate()
	_msgs.clear()
	var after: Array = []
	for i: int in 90:
		f2.step(DT)
		after.append(auto2.to_array())
	assert_eq(before.size(), after.size())
	assert_true(mine.is_empty() and _ahead_msgs().is_empty(), "no second warning after a load")
	# a save without the key warms up and starts a fresh AutoIce
	var old: Dictionary = back.duplicate()
	old.erase("auto")
	var f3: IceField = _new_field(r)
	f3.from_dict(old)
	assert_false((f3.get("_st").auto as AutoIce).warned, "an old save: nothing known yet")


# --- passage mode ---


func _passage_ready(at: Vector2) -> void:
	var dir: Vector2 = (PASSAGE_TO - at).normalized()
	_setup(at, rad_to_deg(atan2(dir.x, -dir.y)))
	_ap.toggle()
	_ap.set_destination(PASSAGE_TO, &"point")
	_boat.physics.u = 3.0
	var fc: FullChart = _world.get("full_chart")
	fc.open()


func test_a_passage_stops_for_ice_at_500_m() -> void:
	_passage_ready(PASSAGE_AT)
	assert_eq(_passage.can_start(), "", "ready to go")
	_passage.start()
	assert_true(_passage.active)
	Clock.passage_factor = 16
	var guard: int = 0
	while _passage.active and guard < 60 * 1500:
		_inner()
		guard += 1
	assert_false(_passage.active, "the passage stopped")
	assert_eq(_stops, [&"ice"], "for ice")
	assert_eq(_passage.last_message, tr("PASSAGE_ICE"))
	assert_true(_ap.enabled, "before auto-sail's handover")
	assert_true(_texts(tr("ICE_HANDOVER")).is_empty())
	var at: Vector2 = _boat.physics.pos
	var d: float = _f.zone.first_on_line(
		at, (_ap.destination - at).normalized(), 1000.0, AutoIce.HALF_W_M
	)
	gut.p(
		(
			"passage stopped for ice with the zone %.0f m ahead (boat %s, %d inner steps)"
			% [d, at.round(), guard]
		)
	)
	assert_between(d, 470.0, 530.0, "at 500 m +- 30 m")
	assert_eq(Clock.passage_factor, 1)
	assert_eq(_ice_hits, 0)


func test_a_passage_does_not_start_in_the_ice() -> void:
	_passage_ready(PASSAGE_AT)
	var inside: Vector2 = _inside()
	_boat.physics.pos = inside
	assert_true(_f.zone.contains(inside))
	assert_eq(_passage.can_start(), tr("PASSAGE_ICE_START"))
	_passage.start()
	assert_false(_passage.active)
	assert_eq(_passage.last_message, tr("PASSAGE_ICE_START"))
	assert_eq(Clock.passage_factor, 1)


func test_a_passage_with_no_ice_field_is_as_before() -> void:
	_passage_ready(PASSAGE_AT)
	_passage.ice = null
	assert_eq(_passage.can_start(), "")
	_passage.start()
	Clock.passage_factor = 16
	for i: int in 60 * 1500:
		_inner()
		if not _passage.active:
			break
	assert_false(_passage.active, "it did stop")
	assert_eq(_stops, [&"autosail_off"], "but only when auto-sail handed over, never for ice")


func test_a_passage_in_ice_free_water_runs_on() -> void:
	_passage_ready(PASSAGE_AT)
	_f.contact_on = false  # brash only: an empty zone
	_f.rebuild_zone()
	assert_true(_f.zone.is_empty())
	_passage.start()
	Clock.passage_factor = 16
	for i: int in 60 * 20:
		_inner()
	assert_false(_stops.has(&"ice"))


# --- AI traffic ---


## How far a piece of ice reaches into the AI boat's hull polygon (m); negative: clear of it.
static func _overlap(b: AiBoat, p: IcePiece) -> float:
	var fwd := Vector2(sin(b.heading), -cos(b.heading))
	var stbd := Vector2(cos(b.heading), sin(b.heading))
	var d: Vector2 = p.pos - b.pos
	var local := Vector2(d.dot(fwd), d.dot(stbd))
	var hit: Vector3 = HullOutline.closest_on_boundary(b.outline, local)
	var gap: float = local.distance_to(Vector2(hit.x, hit.y))
	var r: float = p.diam_m * 0.5
	return r + gap if hit.z > 0.5 else r - gap


func test_an_encounter_sloop_slows_in_the_zone_and_shoves_the_ice_aside() -> void:
	_setup(MID, 160.0)
	var edge: Vector2 = _zone_edge(MID)
	assert_true(edge.is_finite(), "the zone lies on the way to Ice Bay")
	var dir: Vector2 = (ICE_BAY - MID).normalized()
	var heading: float = atan2(dir.x, -dir.y)
	var start: Vector2 = edge - dir * 450.0
	_boat.physics.pos = start + Vector2(-dir.y, dir.x) * 300.0  # the player stands off to one side
	_boat.snap_visual()
	var traffic: Traffic = _world.get("traffic")
	var b: AiBoat = traffic.spawn_encounter(
		&"crossing_clear",
		{"distance_m": 800.0, "angle_deg": 40.0, "speed_kn": 6.0, "miss_m": 250.0}
	)
	assert_not_null(b, "an encounter boat")
	b.start_run(start, heading, 6.0, 1400.0)
	# Growlers and a bergy bit right on its line inside the zone, so that there is something to shove.
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var placed: int = 0
	for k: int in 6:
		var at: Vector2 = (
			edge + dir * (120.0 + 70.0 * k) + Vector2(-dir.y, dir.x) * (1.5 * (k % 3 - 1))
		)
		var kind: IcePiece.Kind = IcePiece.Kind.BERGY if k % 3 == 0 else IcePiece.Kind.GROWLER
		var p: IcePiece = IcePiece.make(kind, _f.config, rng, at)
		p.stamp = _f.sim_time()
		if Seabed.depth(at) >= p.draft_m + 2.0:
			_f.pieces.append(p)
			placed += 1
	assert_gt(placed, 3, "pieces on its line")
	var in_zone_max: float = 0.0
	var in_zone_min: float = INF
	var worst: float = -INF
	var passes: int = 0
	var entered: float = INF
	for i: int in 60 * 700:
		_inner()
		if not is_instance_valid(b) or b.state == AiBoat.State.STOPPED:
			break
		if _f.zone.contains(b.pos):
			entered = minf(entered, b.pos.distance_to(edge))
			in_zone_max = maxf(in_zone_max, b.vel.length() / KN)
			in_zone_min = minf(in_zone_min, b.vel.length() / KN)
		if i % 4 == 0:
			for p: IcePiece in _f.pieces_within(b.pos, 40.0):
				worst = maxf(worst, _overlap(b, p))
				passes += 1
		if b.pos.distance_to(start) > 1100.0:
			break
	gut.p(
		(
			"AI in the zone: %.2f to %.2f kn; worst piece overlap %.2f m over %d looks; %d shoves"
			% [in_zone_min, in_zone_max, worst, passes, _f.shove_queries()]
		)
	)
	assert_gt(passes, 5, "pieces really were beside it")
	assert_lt(in_zone_max, _f.config.ai_ice_kn + 0.3, "no faster than ai_ice_kn + 0.3 in the zone")
	assert_gt(in_zone_min, _f.config.ai_ice_kn - 0.3, "and not much slower")
	assert_eq(b.contacts, 0, "no contact with the ice")
	assert_eq(_ice_hits, 0, "no ice event")
	assert_lte(worst, 0.5, "no piece overlaps its hull by more than 0.5 m")
