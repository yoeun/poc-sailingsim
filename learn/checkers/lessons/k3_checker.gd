extends LessonChecker
## Lesson K3 Tacking and jibing (ticket 64): "Tack 1".."Tack 4" then "Jibe 1".."Jibe 4" in order.
## A tack (the tacked event) needs "Ready about" then "Hard alee" given in the 10 s before it, and
## the boat back above 2 kn within 20 s; it counts while a tack step is current. A jibe (the boom
## crossing with the wind aft of the beam) needs "Ready to jibe" then "Jibe ho" in the 10 s before
## it and the main sheet in to 0.3 or less (over 0.5 is the common crash jibe); it counts while a
## jibe step is current. A missing call fails at any time; so does a slow tack (no moment over
## 2 kn between 5 s and 20 s after the bow crossed).

const CALL_S: float = 10.0
const SPEED_KN: float = 2.0
const SPEED_S: float = 20.0
## The speed counts once the turn is over: from this long after the bow crossed the wind.
const TURN_S: float = 5.0
const JIBE_SHEET: float = 0.3
const CRASH_SHEET: float = 0.5
## The first ticks after the start state is placed can show a wind flip (the controls' previous
## wind angle is from before the lesson's start heading): ignored.
const SETTLE_S: float = 1.0

var _cmd_t: Dictionary = {}  # command id -> elapsed when last given
var _tack_wait: float = -1.0  # seconds since a tack waiting for its speed, -1 = none
var _tack_counts: bool = false


func _setup() -> void:
	for i: int in 4:
		add_step("LESSON_K3_STEP_TACK", [i + 1])
	for i: int in 4:
		add_step("LESSON_K3_STEP_JIBE", [i + 1])


func _called(first: StringName, second: StringName) -> bool:
	if not had_command(first, CALL_S) or not had_command(second, CALL_S):
		return false
	return float(_cmd_t[second]) >= float(_cmd_t[first])


func _on_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"command":
			_cmd_t[StringName(str(data.get("id", "")))] = elapsed
		&"tacked":
			if elapsed < SETTLE_S:
				return
			if not _called(&"ready_about", &"hard_alee"):
				fail_now("LESSON_K3_FAIL_TACK_CALLS")
				return
			_tack_wait = 0.0
			_tack_counts = current_step() >= 0 and current_step() < 4
		&"boom_crossed":
			var p: BoatPhysics = physics()
			if p == null or absf(p.twa) <= PI * 0.5 or elapsed < SETTLE_S:
				return  # the boom crossing in a tack
			if not _called(&"ready_to_jibe", &"jibe_ho"):
				fail_now("LESSON_K3_FAIL_JIBE_CALLS")
				return
			var sheet: float = float(data.get("main_sheet", 0.0))
			if sheet > JIBE_SHEET and sheet <= CRASH_SHEET:
				fail_now("LESSON_K3_FAIL_JIBE_SHEET")
				return
			if current_step() >= 4:
				complete_step(current_step())


func _tick(dt: float) -> void:
	if _tack_wait < 0.0:
		return
	_tack_wait += dt
	if _tack_wait >= TURN_S and stw_kn() > SPEED_KN:
		_tack_wait = -1.0
		if _tack_counts:
			complete_step(current_step())
	elif _tack_wait >= SPEED_S:
		fail_now("LESSON_K3_FAIL_SPEED")
