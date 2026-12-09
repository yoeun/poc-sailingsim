extends LessonChecker
## Lesson C5 Sails and trim (ticket 64): hoist, unfurl and trim at 8 kn; the wind then rises to 15
## kn (reef 1, jib 75% or less, a minute under 25 degrees of heel), to 22 kn (reef 2, another
## minute) and drops to 10 kn (shake out both reefs, unfurl fully). Each new wind starts when the
## step before it completes: Wind.main.set_target (the 90 s ramp, ticket 03), from the lesson's
## direction. Only the common fails (knockdown) apply.

const TRIM_S: float = 30.0
const HEEL_S: float = 60.0
const FRACTION: float = 0.8
const HEEL_DEG: float = 25.0
const JIB_OUT: float = 0.95
const JIB_REEFED: float = 0.75
## Wind (kn) started when step index completes.
const WIND_AFTER: Dictionary = {2: 15.0, 4: 22.0, 6: 10.0}

var _trim: WindowTimer
var _heel1: WindowTimer
var _heel2: WindowTimer


func _setup() -> void:
	for k: String in [
		"LESSON_C5_STEP_HOIST",
		"LESSON_C5_STEP_UNFURL",
		"LESSON_C5_STEP_TRIM",
		"LESSON_C5_STEP_REEF1",
		"LESSON_C5_STEP_HEEL",
		"LESSON_C5_STEP_REEF2",
		"LESSON_C5_STEP_HEEL",
		"LESSON_C5_STEP_SHAKE_OUT",
		"LESSON_C5_STEP_UNFURL_FULL",
	]:
		add_step(k)
	_trim = WindowTimer.new(TRIM_S, FRACTION)
	_heel1 = WindowTimer.new(HEEL_S, FRACTION)
	_heel2 = WindowTimer.new(HEEL_S, FRACTION)
	step_changed.connect(_on_step)


func _on_step(i: int) -> void:
	if not bool(steps[i]["done"]) or not WIND_AFTER.has(i):
		return
	var kn: float = float(WIND_AFTER[i])
	if Wind.main != null:
		Wind.main.set_target(Wind.main.base_from, kn * KN, Wind.main.gustiness)


func _tick(dt: float) -> void:
	var b: PlayerBoat = boat()
	if b == null:
		return
	var c: BoatControls = b.controls
	var p: BoatPhysics = b.physics
	var up: bool = c.main_state == BoatControls.MainState.UP
	var heel_ok: bool = absf(rad_to_deg(p.heel)) < HEEL_DEG
	match current_step():
		0:
			if up:
				complete_step(0)
		1:
			if p.jib_furl >= JIB_OUT:
				complete_step(1)
		2:
			_trim.feed(trim_held(), dt)
			if _trim.done():
				complete_step(2)
		3:
			if up and c.reef >= 1 and p.jib_furl <= JIB_REEFED + 1e-3:
				complete_step(3)
		4:
			_heel1.feed(heel_ok, dt)
			if _heel1.done():
				complete_step(4)
		5:
			if up and c.reef >= 2:
				complete_step(5)
		6:
			_heel2.feed(heel_ok, dt)
			if _heel2.done():
				complete_step(6)
		7:
			if up and c.reef == 0:
				complete_step(7)
		8:
			if p.jib_furl >= JIB_OUT:
				complete_step(8)
