extends LessonChecker
## Lesson C13 Emergencies (ticket 64): one checker for the eight scenario lessons (C13_water ..
## C13_fire), chosen by params "scenario". The start shows only "Something will go wrong. Deal
## with it."; the steps are named once the emergency starts (params "at_s" seconds after Start,
## World.emergencies.start, ticket 61). Every scenario fails on the emergency's own failure
## (the `emergency` event with phase `failed`: sinking, dismasted, fire out of control, engine
## damaged) and on its timing rule:
##   water      close the leaking seacock within 90 s of the bilge alarm; pump under 10%
##   steering   "Rig emergency tiller" within 60 s; reach the practice mark 600 m ahead
##   prop       (armed at Start; full astern wraps it) engine off within 10 s; sail 200 m clear
##   engine     get sail up; anchor in palm_cay_lee: sand, 5:1, set and holding for 20 s
##   rigging    tack within 30 s (the broken side to leeward); tuck in reef 1
##   dragging   (starts anchored at 3:1) re-anchor at 7:1 within the 5 minutes
##   grounding  (starts gently aground) get off; grounding is no fail here
##   fire       class B or A/B/C extinguisher and fuel off within 30 s; fire out

const WATER_S: float = 90.0
const TILLER_S: float = 60.0
const PROP_OFF_S: float = 10.0
const TACK_S: float = 30.0
const FIRE_S: float = 30.0
const MARK_AHEAD_M: float = 600.0
const MARK_RADIUS_M: float = 30.0
const BILGE_PCT: float = 10.0
const ANCHOR_HOLD_S: float = 20.0
const ANCHOR_SCOPE: float = 5.0
const AFLOAT_S: float = 3.0
const HIDDEN_KEY := "LESSON_C13_HIDDEN"
const STEPS: Dictionary = {
	&"water": ["LESSON_C13_WATER_STEP_SEACOCK", "LESSON_C13_WATER_STEP_PUMP"],
	&"steering": ["LESSON_C13_STEERING_STEP_TILLER", "LESSON_C13_STEERING_STEP_MARK"],
	&"prop": ["LESSON_C13_PROP_STEP_OFF", "LESSON_C13_PROP_STEP_CLEAR"],
	&"engine": ["LESSON_C13_ENGINE_STEP_SAIL", "LESSON_C13_ENGINE_STEP_ANCHOR"],
	&"rigging": ["LESSON_C13_RIGGING_STEP_TACK", "LESSON_C13_RIGGING_STEP_REEF"],
	&"dragging": ["LESSON_C13_DRAGGING_STEP"],
	&"grounding": ["LESSON_C13_GROUNDING_STEP"],
	&"fire":
	["LESSON_C13_FIRE_STEP_EXTINGUISHER", "LESSON_C13_FIRE_STEP_FUEL", "LESSON_C13_FIRE_STEP_OUT"],
}
const KINDS: Dictionary = {
	&"water": &"taking_on_water",
	&"steering": &"steering_failure",
	&"prop": &"fouled_prop",
	&"engine": &"engine_failure",
	&"rigging": &"rigging_failure",
	&"dragging": &"dragging_anchor",
	&"grounding": &"",
	&"fire": &"fire",
}

var scenario: StringName = &""
var revealed: bool = false
var started_at: float = -1.0  # elapsed when the emergency was started
var alarm_at: float = -1.0  # elapsed of its `started` event (the symptom showing)
var mark_pos: Vector2 = Vector2.ZERO
var _held_t: float = 0.0
var _was_grounded: bool = false
var _afloat_t: float = 0.0
var _prop_wrapped_at: float = -1.0


func _setup() -> void:
	scenario = StringName(str(params.get("scenario", "")))
	any_order = scenario == &"fire"
	for k: String in STEPS.get(scenario, []):
		add_step(k)
	var r: LessonRunner = runner()
	if r != null:
		r.phase_changed.connect(_on_phase)
	match scenario:
		&"dragging":
			_place_anchored()
		&"grounding":
			_place_aground()
		&"prop":
			_emergencies().start(&"fouled_prop")


## The runner (World.lesson_runner is only set once begin() returns: during _setup the runner is
## found as the World's child).
func runner() -> LessonRunner:
	var r: LessonRunner = super()
	if r == null and world != null:
		r = world.get_node_or_null(^"LessonRunner") as LessonRunner
	return r


## Before the emergency the card only says "Something will go wrong. Deal with it."
func step_text(index: int) -> String:
	if revealed:
		return super(index)
	return TranslationServer.translate("LESSON_C13_SOMETHING" if index == 0 else HIDDEN_KEY)


func _on_phase(ph: LessonRunner.Phase) -> void:
	if ph != LessonRunner.Phase.RUNNING:
		return
	if scenario == &"grounding":
		runner().rules.grounding_fails = false  # aground on purpose: getting off is the lesson
		_reveal()


func _reveal() -> void:
	if revealed:
		return
	revealed = true
	hint.emit("LESSON_C13_%s_NAMED" % String(scenario).to_upper())
	Events.message.emit(tr("LESSON_C13_%s_NAMED" % String(scenario).to_upper()), &"warning")
	step_changed.emit(0)


func _emergencies() -> Emergencies:
	return world.get(&"emergencies") as Emergencies if world != null else null


# --- tick ---


func _tick(dt: float) -> void:
	var at: float = float(params.get("at_s", 0.0))
	if started_at < 0.0 and elapsed >= at - 1e-9:
		_start()
	match scenario:
		&"water":
			_tick_water()
		&"steering":
			_tick_steering()
		&"prop":
			_tick_prop()
		&"engine":
			_tick_engine(dt)
		&"rigging":
			_tick_rigging()
		&"grounding":
			_tick_grounding(dt)
		&"fire":
			_tick_fire()


func _start() -> void:
	started_at = elapsed
	var kind: StringName = KINDS.get(scenario, &"")
	var e: Emergencies = _emergencies()
	match scenario:
		&"water":
			e.start(kind, {"seacock": StringName(str(params.get("seacock", "galley_sink")))})
		&"steering":
			e.start(kind, {"angle_deg": float(params.get("angle_deg", 12.0))})
			var p: BoatPhysics = physics()
			mark_pos = p.pos + p.forward() * MARK_AHEAD_M
			LessonMarks.spawn_practice(world, &"c13_practice_mark", mark_pos)
		&"fire":
			e.start(kind, {"variant": &"engine"})
		&"engine", &"rigging":
			e.start(kind)
		&"dragging":
			e.start(kind)
			# Short scope in a fresh breeze on a poor patch of bottom: params "holding_scale"
			# (below EmergencyConfig's 0.3) so it drags within seconds, as the lesson needs.
			var b: PlayerBoat = boat()
			if b != null and params.has("holding_scale") and e.is_active(kind):
				b.anchor.holding_scale = float(params["holding_scale"])
	if scenario in [&"steering", &"engine", &"rigging", &"dragging", &"fire"]:
		_reveal()


func _on_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"emergency":
			var ph := StringName(str(data.get("phase", "")))
			if ph == &"failed":
				var reason := StringName(str(data.get("reason", "")))
				fail_now(Emergencies.FAIL_KEYS.get(reason, "MSG_EMERG_FAILED"))
				return
			if ph == &"started" and alarm_at < 0.0:
				alarm_at = elapsed
				if scenario == &"prop":
					_prop_wrapped_at = elapsed
				_reveal()
			if ph == &"resolved":
				_on_resolved()
		&"command":
			if (
				scenario == &"steering"
				and StringName(str(data.get("id", ""))) == &"rig_emergency_tiller"
			):
				if started_at >= 0.0 and elapsed - started_at <= TILLER_S + 1e-6:
					complete_step(0)
		&"systems":
			_on_systems(StringName(str(data.get("what", ""))), data.get("value"))
		&"tacked":
			if scenario == &"rigging" and started_at >= 0.0:
				if elapsed - started_at <= TACK_S + 1e-6 and not _broken_windward():
					complete_step(0)


func _on_resolved() -> void:
	match scenario:
		&"rigging":
			complete_step(1)
		&"dragging":
			complete_step(0)
		&"prop":
			complete_step(1)
		&"fire":
			if bool(steps[0]["done"]) and bool(steps[1]["done"]):
				complete_step(2)


func _on_systems(what: StringName, value: Variant) -> void:
	if scenario == &"water":
		if what == StringName(str(params.get("seacock", "galley_sink"))) and not bool(value):
			if alarm_at < 0.0 or elapsed - alarm_at <= WATER_S + 1e-6:
				complete_step(0)
	elif scenario == &"fire" and started_at >= 0.0 and elapsed - started_at <= FIRE_S + 1e-6:
		if what == &"extinguisher_b_use" or what == &"extinguisher_abc_use":
			complete_step(0)
		elif what == &"fuel" and not bool(value):
			complete_step(1)


func _tick_water() -> void:
	if not bool(steps[0]["done"]):
		if alarm_at >= 0.0 and elapsed - alarm_at > WATER_S + 1e-6:
			fail_now("LESSON_C13_WATER_FAIL")
		return
	var hs: HullState = world.get(&"hull_state") as HullState
	if hs != null and hs.water_l < HullState.WATER_CAP_L * BILGE_PCT / 100.0:
		complete_step(1)


func _tick_steering() -> void:
	if started_at < 0.0:
		return
	if not bool(steps[0]["done"]):
		if elapsed - started_at > TILLER_S + 1e-6:
			fail_now("LESSON_C13_STEERING_FAIL")
		return
	if pos().distance_to(mark_pos) <= MARK_RADIUS_M:
		complete_step(1)


func _tick_prop() -> void:
	if _prop_wrapped_at < 0.0 or bool(steps[0]["done"]):
		return
	var b: PlayerBoat = boat()
	if b != null and b.motor.state == Motor.State.OFF:
		if elapsed - _prop_wrapped_at <= PROP_OFF_S + 1e-6:
			complete_step(0)


func _tick_engine(dt: float) -> void:
	var b: PlayerBoat = boat()
	if b == null or started_at < 0.0:
		return
	if not bool(steps[0]["done"]):
		if b.controls.main_state == BoatControls.MainState.UP or b.physics.jib_furl >= 0.5:
			complete_step(0)
		return
	var a: Anchor = b.anchor
	var lee: Vector2 = Vector2(params.get("anchorage", Vector2.ZERO))
	var ok: bool = (
		a.state == Anchor.State.SET
		and not a.dragging
		and a.scope() >= ANCHOR_SCOPE - 0.02  # the windlass pays out to 5:1 exactly
		and a.anchor_pos.distance_to(lee) <= float(params.get("anchorage_r", 150.0))
		and Seabed.bottom(a.anchor_pos) == Seabed.Bottom.SAND
	)
	_held_t = _held_t + dt if ok else 0.0
	if _held_t >= ANCHOR_HOLD_S - 1e-6:
		complete_step(1)


func _tick_rigging() -> void:
	if started_at < 0.0 or bool(steps[0]["done"]):
		return
	if elapsed - started_at > TACK_S + 1e-6:
		fail_now("LESSON_C13_RIGGING_FAIL")


func _tick_grounding(dt: float) -> void:
	var g: Grounding = _grounding()
	if g == null:
		return
	if g.state == Grounding.State.GROUNDED:
		_was_grounded = true
		_afloat_t = 0.0
		return
	_afloat_t = _afloat_t + dt if not g.in_contact else 0.0
	if _was_grounded and _afloat_t >= AFLOAT_S - 1e-6:
		complete_step(0)


func _tick_fire() -> void:
	if started_at < 0.0:
		return
	if elapsed - started_at > FIRE_S + 1e-6:
		if not (bool(steps[0]["done"]) and bool(steps[1]["done"])):
			fail_now("LESSON_C13_FIRE_FAIL")


# --- start states ---


func _grounding() -> Grounding:
	return world.get(&"grounding") as Grounding if world != null else null


## The parted shroud is on the windward side now.
func _broken_windward() -> bool:
	var e: Emergencies = _emergencies()
	var p: BoatPhysics = physics()
	return e != null and p != null and e.shroud_side != 0 and signf(p.twa) == float(e.shroud_side)


## C13_dragging: anchored at params "scope" (3:1) at params "anchor" (Vector2), lying back from it
## head to wind.
func _place_anchored() -> void:
	var b: PlayerBoat = boat()
	if b == null:
		return
	var a: Anchor = b.anchor
	var at: Vector2 = Vector2(params.get("anchor", Vector2.ZERO))
	var depth: float = Seabed.depth(at)
	var rode: float = float(params.get("scope", 3.0)) * depth
	var from: float = Wind.main.speed_from_at(at).y
	var up := Vector2(sin(from), -cos(from))
	var drop: float = depth + a.cfg.bow_height_m
	var horiz: float = sqrt(maxf(rode * rode - drop * drop, 1.0))
	var p: BoatPhysics = b.physics
	p.heading = wrapf(from, 0.0, TAU)
	p.pos = at - up * (horiz + a.cfg.bow_x_m)
	(
		a
		. from_dict(
			{
				"state": Anchor.State.SET,
				"anchor_x": at.x,
				"anchor_z": at.y,
				"rode_out": rode,
				"rode_target": rode,
				"depth": depth,
				"drop_t": 30.0,
			}
		)
	)
	b.snap_visual()


## C13_grounding: bow-in on the sand at the anchorage's edge, the keel 0.1 m into the bottom:
## along params "aground_from" -> "aground_to" to where the water is draft - 0.1 m deep.
func _place_aground() -> void:
	var b: PlayerBoat = boat()
	if b == null:
		return
	var p: BoatPhysics = b.physics
	var from: Vector2 = Vector2(params.get("aground_from", Vector2.ZERO))
	var to: Vector2 = Vector2(params.get("aground_to", Vector2.ZERO))
	var dir: Vector2 = (to - from).normalized()
	var want: float = p.cfg.draft_m - float(params.get("penetration_m", 0.1))
	var k: float = 0.0
	var span: float = from.distance_to(to)
	while k < span and Seabed.depth(from + dir * k) > want:
		k += 0.25
	p.pos = from + dir * k
	p.heading = wrapf(atan2(dir.x, -dir.y), 0.0, TAU)
	b.snap_visual()
