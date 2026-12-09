class_name MobLessonChecker
extends LessonChecker
## Ticket 64: crew-overboard lessons (K7, C10). Each run drops a DummyOverboard 30-90 s after it
## starts (seeded by the lesson) and judges it with a fresh MobChecker (ticket 35: the call within
## 5 s, the stop with the bow within 3 m under 1 kn, too fast, engine, 4 minutes), whose steps
## become this lesson's steps for that run. params "runs": an Array of { "allow_engine": bool }
## (K7 one run under sail, C10 a run under power then one under sail); params "prop_m" > 0 adds
## C10's fail: the prop in gear with the dummy within that distance of the hull (armed once the
## hull has been farther than that from it). Between runs the boat is put back to the start, sails
## up and engine off (C10). The MOB pill shows distance, bearing and time while a run is on.

const DROP_MIN_S: float = 30.0
const DROP_MAX_S: float = 90.0

var run: int = 0
var mob: MobChecker
var dummy: DummyOverboard
var drop_at: float = 0.0  # elapsed (s) when this run's dummy drops
var run_start: float = 0.0
var _rng := RandomNumberGenerator.new()
var _prop_armed: bool = false
var _pill_set: bool = false


func _runs() -> Array:
	return params.get("runs", [{"allow_engine": false}]) as Array


func _setup() -> void:
	var n: int = _runs().size()
	for i: int in n:
		if n == 1:
			add_step("MOB_STEP_CALL")
			add_step("MOB_STEP_RECOVER")
		else:
			var power: bool = bool((_runs()[i] as Dictionary).get("allow_engine", false))
			var fmt: String = "LESSON_C10_RUN_POWER" if power else "LESSON_C10_RUN_SAIL"
			add_step("LESSON_C10_STEP_CALL", [i + 1, TranslationServer.translate(fmt)])
			add_step("LESSON_C10_STEP_RECOVER", [i + 1])
	var lr: LessonRunner = runner()
	var seed_text: String = lr.lesson.seed if lr != null and lr.lesson != null else "mob"
	_rng.seed = hash(seed_text)  # fixed: every attempt drops at the same moment
	_begin_run(0)


func _begin_run(i: int) -> void:
	run = i
	run_start = elapsed
	drop_at = elapsed + _rng.randf_range(DROP_MIN_S, DROP_MAX_S)
	_prop_armed = false
	if dummy != null and is_instance_valid(dummy):
		dummy.queue_free()
	dummy = DummyOverboard.new()
	if world != null:
		world.add_child(dummy)
	mob = MobChecker.new()
	mob.dummy = dummy
	mob.require_command = true
	mob.allow_engine = bool((_runs()[i] as Dictionary).get("allow_engine", false))
	mob.setup(world, {}, &"learn")
	mob.step_changed.connect(_on_mob_step)
	mob.finished.connect(_on_mob_finished)


func _tick(dt: float) -> void:
	_set_pill()
	if dummy == null:
		return
	if not dummy.dropped:
		if elapsed >= drop_at - 1e-9 and physics() != null:
			dummy.drop_from(physics())
			Events.message.emit(tr("MSG_MOB_DROPPED"), &"alarm")
			Cues.play(MobPractice.ALARM_CUE)
		return
	dummy.tick(dt)
	mob.tick(world, dt)
	if result == Result.RUNNING:
		_check_prop()


func _on_event(name: StringName, data: Dictionary) -> void:
	if mob != null:
		mob.on_event(name, data)


func _on_mob_step(_i: int) -> void:
	var base: int = run * 2
	if mob.call_step >= 0 and bool(mob.steps[mob.call_step]["done"]):
		complete_step(base)
	if bool(mob.steps[mob.recover_step]["done"]):
		complete_step(base + 1)


func _on_mob_finished(r: SkillChecker.Result) -> void:
	if r == SkillChecker.Result.FAILED:
		fail_now(mob.fail_reason, mob.fail_args)
		return
	if run + 1 < _runs().size() and result == Result.RUNNING:
		_reset_boat()
		_begin_run(run + 1)


## C10: the prop in gear with the dummy within prop_m of the hull.
func _check_prop() -> void:
	var m: float = float(params.get("prop_m", 0.0))
	if m <= 0.0:
		return
	var d: float = mob.hull_distance()
	if d > m:
		_prop_armed = true
		return
	var b: PlayerBoat = boat()
	if _prop_armed and b != null and b.motor.state == Motor.State.RUNNING:
		if absf(b.motor.lever()) > 1e-6:
			fail_now("LESSON_C10_FAIL_PROP")


## Back to the start for the next run: sails up and drawing, engine off, the lesson's speed.
func _reset_boat() -> void:
	var b: PlayerBoat = boat()
	var lr: LessonRunner = runner()
	if b == null or lr == null:
		return
	var l: LessonData = lr.lesson
	var p: BoatPhysics = b.physics
	p.pos = l.start_position()
	p.heading = wrapf(deg_to_rad(l.start_heading()), 0.0, TAU)
	p.u = l.start_stw_kn * KN
	p.v = 0.0
	p.yaw_rate = 0.0
	p.heel = 0.0
	p.heel_rate = 0.0
	p.rudder = 0.0
	p.rudder_target = 0.0
	(
		b
		. controls
		. from_dict(
			{
				"main_state": BoatControls.MainState.UP,
				"reef": 0,
				"main_hoist": 1.0,
				"main_sheet": float(params.get("reset_sheet", 0.6)),
				"jib_sheet": float(params.get("reset_sheet", 0.6)),
				"jib_furl": 1.0,
				"furl_target": 1.0,
			}
		)
	)
	b.motor.from_dict({"state": Motor.State.OFF, "step_index": 2, "throttle": 0.0})
	b.snap_visual()
	Events.message.emit(tr("LESSON_C10_RUN2_MSG"), &"info")


func _set_pill() -> void:
	if _pill_set or world == null or not world.has_method(&"hud"):
		return
	var hud: Hud = world.call(&"hud") as Hud
	if hud != null and hud.mob_pill != null:
		hud.mob_pill.source = pill_text
	_pill_set = true


## "MOB 45 m · 210°M · 0:42" while the dummy is in the water.
func pill_text() -> String:
	if result != Result.RUNNING or dummy == null or not dummy.dropped or physics() == null:
		return ""
	var p: BoatPhysics = physics()
	var brg: float = NavUtil.to_magnetic_deg(NavUtil.bearing_true_deg(p.pos, dummy.pos))
	return (
		tr("HUD_MOB_PILL")
		% [
			MobPractice.distance_text(p.pos.distance_to(dummy.pos)),
			roundi(brg) % 360,
			MobPractice.time_text(mob.since_drop),
		]
	)
