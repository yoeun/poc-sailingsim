extends LessonChecker
## Lesson K2 Points of sail (ticket 64): five steps in any order, one per point of sail, each a
## WindowTimer(30 s, 80%) fed with "the boat is on that point and both sails are trimmed"
## (LearnMath.point_of_sail, LearnMath.trim_ok). When a hold completes, a one-question quiz
## (points_of_sail, filter { "point": that point }) asks its name; the step ticks once answered.
## Pass: all five holds and 4 or more right names. Fail after the fifth with fewer than 4 right.

const HOLD_S: float = 30.0
const FRACTION: float = 0.8
const NEED_RIGHT: int = 4
const POINTS: Array[StringName] = [
	&"close_hauled", &"close_reach", &"beam_reach", &"broad_reach", &"run"
]
const STEP_KEYS: Array[String] = [
	"LESSON_K2_STEP_CLOSE_HAULED",
	"LESSON_K2_STEP_CLOSE_REACH",
	"LESSON_K2_STEP_BEAM_REACH",
	"LESSON_K2_STEP_BROAD_REACH",
	"LESSON_K2_STEP_RUN",
]

var right: int = 0
var answered: int = 0
var asking: int = -1  # step whose name is being asked, -1 = none
var _timers: Array[WindowTimer] = []
var _held: Array[bool] = []


func _setup() -> void:
	any_order = true
	for i: int in POINTS.size():
		add_step(STEP_KEYS[i])
		_timers.append(WindowTimer.new(float(params.get("hold_s", HOLD_S)), FRACTION))
		_held.append(false)


func _tick(dt: float) -> void:
	var p: BoatPhysics = physics()
	if p == null or asking >= 0:
		return
	var pt: StringName = LearnMath.point_of_sail(rad_to_deg(p.twa))
	var trim: bool = trim_held()
	for i: int in POINTS.size():
		if _held[i]:
			continue
		_timers[i].feed(pt == POINTS[i] and trim, dt)
		if _timers[i].done():
			_held[i] = true
			asking = i
			quiz_requested.emit(&"points_of_sail", 1, 0, {"point": POINTS[i]})
			return


func on_quiz_result(correct: int, _total: int) -> void:
	if asking < 0:
		return
	var i: int = asking
	asking = -1
	answered += 1
	right += correct
	if answered >= POINTS.size() and right < NEED_RIGHT:
		fail_now("LESSON_K2_FAIL_NAMES", [right])
		return
	complete_step(i)
