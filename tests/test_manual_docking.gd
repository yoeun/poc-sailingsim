extends GutTest
## Ticket 58: manual docking in Learn: securing to a finger pier at Port Calder's visitor slips,
## the refusals, the LEARN_ALONGSIDE context, a hard touch failing a lesson, casting off, picking
## up and dropping a Blue Lagoon mooring, the C9 helpers, lesson starts at a berth, and no
## ManualDocking in Cruise. One Learn World (default region) serves every test but the lesson
## and Cruise ones.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const WORLD_SCENE: String = "res://world/world.tscn"
const VISITOR: StringName = &"port_calder_visitor"
const SLIP: int = 1
const PAD: int = 0
const HOLD_S: float = 0.75  # A held past its 0.6 s hold time

var _mode: StringName
var _clock: Dictionary
var _world: Node
var _md: ManualDocking
var _boat: PlayerBoat
var _p: BoatPhysics
var _messages: Array[String] = []
var _secured: Array = []
var _released: Array[StringName] = []
var _contacts: Array = []


func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	InputRouter.set_process(false)  # stepped by hand
	InputSetup.apply_defaults()
	Game.mode = &"learn"
	Game.pending_lesson = &""
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.default_path())
	add_child(_world)
	_world.set_physics_process(false)
	_md = _world.get("manual_docking")
	_boat = _world.call("boat")
	_p = _boat.physics


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	InputRouter.set_process(true)
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func before_each() -> void:
	Game.mode = &"learn"
	if _md.state != ManualDocking.State.FREE:
		_md.cast_off()
	_p.sleeping = false
	_boat.props.hide_props()
	(_world.get("hull_contact") as HullContact).reset()
	_boat.motor.from_dict({"state": Motor.State.OFF, "step_index": 2, "throttle": 0.0})
	_boat.controls.cmd_lower_main(50.0)
	_boat.controls.cmd_furl_all()
	_p.jib_furl = 0.0
	_p.main_hoist = 0.0
	Wind.main.set_now(deg_to_rad(75.0), 3.0 * KN, 0.0)
	InputRouter.reset()
	_messages.clear()
	_secured.clear()
	_released.clear()
	_contacts.clear()
	Events.message.connect(_on_message)
	Events.boat_secured.connect(_on_secured)
	Events.boat_released.connect(_on_released)
	Events.hull_contact.connect(_on_contact)


func after_each() -> void:
	_btn(JOY_BUTTON_A, false)
	Events.message.disconnect(_on_message)
	Events.boat_secured.disconnect(_on_secured)
	Events.boat_released.disconnect(_on_released)
	Events.hull_contact.disconnect(_on_contact)
	InputRouter.reset()


func _on_message(text: String, _kind: StringName) -> void:
	_messages.append(text)


func _on_secured(id: StringName, berth: int) -> void:
	_secured.append([id, berth])


func _on_released(id: StringName) -> void:
	_released.append(id)


func _on_contact(speed: float, hard: bool, _dmg: float) -> void:
	_contacts.append([speed, hard])


func _btn(button: JoyButton, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = PAD
	ev.button_index = button
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## Steps the World (and the input router's hold timer) for s seconds.
func _step(s: float) -> void:
	for i: int in roundi(s / DT):
		InputRouter._process(DT)
		_world.call("sim_step", DT)


## Holds A for HOLD_S while the World runs (one step first: the context follows the boat).
func _hold_a() -> void:
	_step(DT)
	_btn(JOY_BUTTON_A, true)
	_step(HOLD_S)
	_btn(JOY_BUTTON_A, false)
	_step(DT)


func _tap_a() -> void:
	_btn(JOY_BUTTON_A, true)
	_step(0.1)
	_btn(JOY_BUTTON_A, false)
	_step(DT)


func _dock(id: StringName) -> DockData:
	for d: DockData in _md.docks:
		if d.id == id:
			return d
	return null


func _berth(id: StringName, i: int) -> Transform3D:
	return _dock(id).berths[i]


## The boat at pos heading psi (rad) moving ahead at mps, sails down and the engine off.
func _place(pos: Vector2, psi: float, mps: float) -> void:
	_p.sleeping = false
	_p.pos = pos
	_p.heading = wrapf(psi, 0.0, TAU)
	_p.u = mps
	_p.v = 0.0
	_p.yaw_rate = 0.0
	_p.heel = 0.0
	_p.heel_rate = 0.0
	_p.sog = mps
	_boat.snap_visual()


## On the visitor slip's marker, then moved sideways (+ = starboard) by off metres.
func _place_in_slip(off: float, mps: float, turn_deg: float = 0.0) -> void:
	var b: Transform3D = _berth(VISITOR, SLIP)
	var psi: float = DockPath.berth_heading(b)
	var s: Vector2 = DockPath.heading_vec(psi + PI * 0.5)
	_place(Vector2(b.origin.x, b.origin.z) + s * off, psi + deg_to_rad(turn_deg), mps)


## A spot beside the T-head of palm_cay_dock's seaward berth, gap metres from hull to face,
## turned turn_deg, moving ahead at mps.
func _place_off_t_head(gap: float, mps: float, turn_deg: float = 0.0) -> void:
	var b: Transform3D = _berth(&"palm_cay_dock", 0)
	var psi: float = DockPath.berth_heading(b)
	_place(Vector2(b.origin.x, b.origin.z), psi, 0.0)
	var e: Dictionary = _md.nearest_edge()
	var d: float = float(e["dist"])
	var side: float = float(e["side"])
	var s: Vector2 = DockPath.heading_vec(psi + PI * 0.5)
	_place(_p.pos - s * side * (gap - d), psi + deg_to_rad(turn_deg), mps)


func _visitor_ball() -> MarkData:
	for m: MarkData in _md.balls:
		if String(m.id).begins_with("blue_lagoon_mooring_"):
			return m
	return null


# --- securing ---


func test_secure_in_a_slip() -> void:
	_place_in_slip(0.0, 0.1)
	var e: Dictionary = _md.nearest_edge()
	assert_false(e.is_empty(), "a finger pier beside the slip")
	gut.p("slip %d: %.2f m to the finger, %.1f deg" % [SLIP, e["dist"], e["angle_deg"]])
	assert_true((e["shape"] as ContactShape).secure_edge)
	assert_eq((e["shape"] as ContactShape).dock_id, VISITOR)
	_hold_a()
	assert_eq(_md.state, ManualDocking.State.SECURED, "secured: %s" % [_messages])
	assert_eq(_secured.size(), 1)
	assert_eq(_secured[0], [VISITOR, SLIP], "boat_secured with the slip's berth index")
	assert_eq(_md.secured_berth, SLIP)
	assert_true(_p.sleeping)
	assert_true(_messages.has("Secured"))
	_step(ManualDocking.EASE_S)
	assert_true(_boat.props.shown, "fenders and lines out")
	assert_gte(_boat.props.part_count(), 4, "three fenders and at least one line")
	var gap: float = float(_md.nearest_edge()["dist"])
	assert_almost_eq(gap, ManualDocking.FENDER_GAP_M, 0.02, "fender gap %.3f" % gap)
	var at: Vector2 = _p.pos
	_step(30.0)
	assert_lt(_p.pos.distance_to(at), 0.01, "held at the berth for 30 s")
	assert_eq(_md.state, ManualDocking.State.SECURED)


func test_refusals() -> void:
	_place_off_t_head(1.2, 0.1)
	_hold_a()
	assert_eq(_md.state, ManualDocking.State.FREE)
	assert_has(_messages, "Too far from the dock: get within 1 m")
	_messages.clear()
	_place_off_t_head(0.8, 0.0, 14.0)
	_md.on_secure()
	assert_eq(_md.state, ManualDocking.State.FREE)
	assert_eq(_messages, ["Not lined up: 14° off the dock"] as Array[String])
	_messages.clear()
	_place_off_t_head(0.8, 0.25)
	_md.on_secure()
	assert_eq(_md.state, ManualDocking.State.FREE)
	assert_eq(_messages, ["Still moving: stop first"] as Array[String])
	_messages.clear()
	_place_off_t_head(0.8, 0.1)
	_hold_a()
	assert_eq(_md.state, ManualDocking.State.SECURED, "0.8 m, lined up, slow: %s" % [_messages])
	assert_eq(_secured[0][0], &"palm_cay_dock")
	assert_eq(_secured[0][1], 0, "the T-head's seaward berth")


func test_alongside_context() -> void:
	_place_off_t_head(1.2, 0.1 * KN)
	_step(DT)
	assert_eq(InputRouter.context(), InputRouter.Context.LEARN_ALONGSIDE, "within 1.5 m, slow")
	assert_eq(_md.prompt_kind(), &"secure")
	var prompt: AlongsidePrompt = (_world.call("hud") as Hud).alongside_prompt
	prompt._process(AlongsidePrompt.FADE_S)
	assert_true(prompt.showing(), "the alongside prompt")
	assert_eq(prompt.plain_text(), "Hold: Secure")
	_tap_a()
	assert_ne(_boat.motor.state, Motor.State.OFF, "tap A still starts the engine")
	assert_eq(_md.state, ManualDocking.State.FREE)
	_boat.motor.from_dict({"state": Motor.State.OFF, "step_index": 2, "throttle": 0.0})
	_place_off_t_head(2.0, 0.1 * KN)
	_step(DT)
	assert_ne(InputRouter.context(), InputRouter.Context.LEARN_ALONGSIDE, "2 m off")
	assert_eq(_md.prompt_kind(), &"")
	prompt._process(AlongsidePrompt.FADE_S)
	assert_false(prompt.showing(), "faded out")
	_place_off_t_head(1.2, 0.5 * KN)
	_step(DT)
	assert_ne(InputRouter.context(), InputRouter.Context.LEARN_ALONGSIDE, "too fast")


func test_drive_into_the_dock_is_a_hard_touch() -> void:
	var b: Transform3D = _berth(&"palm_cay_dock", 0)
	var psi: float = DockPath.berth_heading(b)
	_place(Vector2(b.origin.x, b.origin.z), psi, 0.0)
	var e: Dictionary = _md.nearest_edge()
	var side: float = float(e["side"])
	var s: Vector2 = DockPath.heading_vec(psi + PI * 0.5) * side
	# Bow-on to the T-head face, 1 m off, at 0.4 m/s.
	var face: Array = ManualDocking.face_of(e["shape"] as ContactShape, _p.pos)
	var hit: Vector2 = (face[0] + face[1]) * 0.5
	var into: float = DockPath.bearing(Vector2.ZERO, s)
	_place(hit - s * (1.0 + 4.87), into, 0.4)
	_step(4.0)
	assert_false(_contacts.is_empty(), "a contact")
	if not _contacts.is_empty():
		gut.p("impact %.2f m/s" % _contacts[0][0])
		assert_true(_contacts[0][1], "hard")


func test_cast_off() -> void:
	_place_in_slip(0.0, 0.05)
	_hold_a()
	assert_eq(_md.state, ManualDocking.State.SECURED)
	_step(ManualDocking.EASE_S)
	_step(0.2)
	_hold_a()
	assert_eq(_md.state, ManualDocking.State.FREE)
	assert_false(_p.sleeping)
	assert_eq(_released, [VISITOR] as Array[StringName])
	assert_false(_boat.props.shown, "lines and fenders gone")
	assert_has(_messages, "Lines off")


# --- moorings ---


func test_mooring_pick_up_swing_and_drop() -> void:
	var ball: MarkData = _visitor_ball()
	assert_not_null(ball, "a Blue Lagoon mooring")
	var tide_current: Callable = Waves.current_fn
	Waves.current_fn = Callable()  # slack water: the wind alone
	Wind.main.set_now(deg_to_rad(75.0), 15.0 * KN, 0.0)
	var from: float = deg_to_rad(75.0)
	var psi: float = from + deg_to_rad(40.0)  # approaching 40 deg off the wind
	var bow: Vector2 = ball.position - DockPath.heading_vec(psi) * 1.5
	_place(bow - DockPath.heading_vec(psi) * BoatTypes.default_type().bow_point_x, psi, 0.2)
	_step(DT)
	assert_eq(_md.prompt_kind(), &"mooring")
	_hold_a()
	assert_eq(_md.state, ManualDocking.State.MOORED, "moored: %s" % [_messages])
	assert_eq(_md.secured_to, ball.id)
	assert_eq(_secured[0], [ball.id, -1])
	assert_has(_messages, "Mooring picked up")
	assert_false(_p.sleeping)
	var far: float = 0.0
	var t_head: float = -1.0
	for i: int in 60 * 60:
		_world.call("sim_step", DT)
		var bd: float = (_p.pos + _p.forward() * BoatTypes.default_type().bow_point_x).distance_to(
			ball.position
		)
		far = maxf(far, bd)
		var off: float = absf(rad_to_deg(angle_difference(_p.heading, from)))
		if t_head < 0.0 and off < 20.0:
			t_head = i * DT
	var off_end: float = absf(rad_to_deg(angle_difference(_p.heading, from)))
	gut.p(
		"head to wind after %.1f s, %.1f deg off at 60 s, bow max %.2f m" % [t_head, off_end, far]
	)
	assert_gt(t_head, -0.5, "within 20 deg of head to wind within 60 s")
	assert_lt(off_end, 20.0, "still head to wind")
	assert_lt(far, 9.0, "the bow stays within 9 m of the ball")
	_hold_a()
	assert_eq(_md.state, ManualDocking.State.FREE)
	assert_eq(_released, [ball.id] as Array[StringName])
	assert_has(_messages, "Mooring dropped")
	_step(10.0)
	var pn: MooringPennant = _md.pennants[ball.id]
	var fd: float = pn.float_pos.distance_to(ball.position)
	var dw: Vector2 = -DockPath.heading_vec(from)
	var dir_err: float = rad_to_deg((pn.float_pos - ball.position).angle_to(dw))
	assert_almost_eq(fd, ManualDocking.PENNANT_M, 0.3, "float 8 m from the ball (%.2f)" % fd)
	assert_lt(absf(dir_err), 10.0, "downwind (%.1f deg)" % dir_err)
	Waves.current_fn = tide_current


func test_c9_helpers() -> void:
	var ball: MarkData = _visitor_ball()
	var psi: float = deg_to_rad(10.0)
	var s: Vector2 = DockPath.heading_vec(psi + PI * 0.5)
	_place(ball.position - s * 0.5, psi, 0.0)
	assert_true(_md.ball_under_hull(ball), "0.5 m off the centreline amidships")
	_place(ball.position - s * 3.0, psi, 0.0)
	assert_false(_md.ball_under_hull(ball), "3 m abeam")
	var pn: MooringPennant = _md.pennants[ball.id]
	var line: Vector2 = (pn.float_pos - ball.position).normalized()
	var mid: Vector2 = ball.position + line * 4.0
	var across: Vector2 = Vector2(-line.y, line.x)
	var prop: Vector2 = mid + across * 1.5
	var heading: float = DockPath.bearing(Vector2.ZERO, line)
	_place(
		prop - DockPath.heading_vec(heading) * BoatTypes.default_type().motor.prop_x_m, heading, 0.0
	)
	assert_true(_md.prop_near_pennant(ball, 2.0), "prop 1.5 m from the pennant")
	assert_false(_md.prop_near_pennant(ball, 1.0))


# --- lesson starts ---


func test_place_at_berth() -> void:
	_md.place_at_berth(&"port_calder_visitor#0")
	var b: Transform3D = _berth(VISITOR, 0)
	assert_eq(_md.state, ManualDocking.State.SECURED)
	assert_lt(_p.pos.distance_to(Vector2(b.origin.x, b.origin.z)), 0.01, "on the marker")
	var dpsi: float = rad_to_deg(angle_difference(_p.heading, DockPath.berth_heading(b)))
	assert_lt(absf(dpsi), 0.1, "the marker's heading")
	assert_eq(_md.secured_berth, 0)
	assert_eq(_messages.size(), 0, "no message")
	_step(3.0)
	assert_lt(_p.pos.distance_to(Vector2(b.origin.x, b.origin.z)), 0.01, "no ease: still on it")
	assert_true(_boat.props.shown)
	_md.cast_off()
	var ball: MarkData = _visitor_ball()
	_md.place_at_berth(ball.id)
	assert_eq(_md.state, ManualDocking.State.MOORED)
	var bow: Vector2 = _p.pos + _p.forward() * BoatTypes.default_type().bow_point_x
	assert_almost_eq(bow.distance_to(ball.position), ManualDocking.PENNANT_M, 0.01)
	assert_true(LessonData.berths_supported(), "berth lessons are playable")


func test_hard_touch_fails_a_lesson() -> void:
	var h := LessonHarness.new(self)
	h.build(&"T1")
	var w: Node = h.world
	var md: ManualDocking = w.get("manual_docking")
	assert_not_null(md, "ManualDocking in a Learn lesson")
	var pb: PlayerBoat = w.call("boat")
	var p: BoatPhysics = pb.physics
	pb.controls.cmd_lower_main(50.0)
	pb.controls.cmd_furl_all()
	# A dock face 1 m ahead of the bow (north), its long side east-west.
	var face_z: float = p.pos.y - (4.87 + 1.0)
	var dock := ContactShape.box(
		Transform3D(Basis(), Vector3(p.pos.x, 0.0, face_z - 1.5)), Vector2(8.0, 1.5), 1.3
	)
	dock.as_edge(&"test_dock")
	w.add_child(dock)
	p.heading = 0.0  # north, straight at the dock's south face
	p.u = 0.4
	p.v = 0.0
	p.sog = 0.4
	p.main_hoist = 0.0
	p.jib_furl = 0.0
	var r: LessonRunner = h.runner
	h.sim.run_until(func() -> bool: return r.phase == LessonRunner.Phase.FINISHED, 15.0)
	assert_eq(r.phase, LessonRunner.Phase.FINISHED, "the lesson ended")
	assert_false(r.passed)
	assert_eq(r.reason_text(), "Hard touch at 0.4 m/s: come in slower")
	h.free_world()
	Game.mode = &"learn"
	Game.pending_lesson = &""
	Clock.set_mode(&"cruise")
	Clock.paused = false


func test_cruise_world_has_none() -> void:
	Game.mode = &"cruise"
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	add_child(w)
	w.set_physics_process(false)
	assert_null(w.get("manual_docking"))
	assert_eq(w.find_children("*", "ManualDocking", true, false).size(), 0)
	w.free()
	Game.mode = &"learn"
