extends LessonChecker
## Lesson C4 Compass course (ticket 64): steer the magnetic course from the pc_clear spot toward
## open_south (rounded to 5 degrees, NavUtil's variation) for 5 minutes. Out-of-band time
## (|heading - course| over 5 degrees) is added up over the window; the step passes at 300 s with
## 10 s or less out of band. More than 10 s off restarts the window with a hint. Only the time
## limit fails.

const WINDOW_S: float = 300.0
const BAND_DEG: float = 5.0
const OFF_MAX_S: float = 10.0

var course_m_deg: float = 0.0  # magnetic, whole 5 degrees
var window_t: float = 0.0
var off_t: float = 0.0


static func course_for(from_spot: StringName, to_spot: StringName) -> float:
	var t: float = NavUtil.bearing_true_deg(LessonSpots.pos(from_spot), LessonSpots.pos(to_spot))
	return fposmod(snappedf(NavUtil.to_magnetic_deg(t), 5.0), 360.0)


func _setup() -> void:
	course_m_deg = course_for(
		StringName(str(params.get("from", "pc_clear"))),
		StringName(str(params.get("to", "open_south")))
	)
	add_step("LESSON_C4_STEP", [roundi(course_m_deg)])


## The course as a true heading in radians.
func course_true() -> float:
	return deg_to_rad(course_m_deg + NavUtil.variation_deg())


func _tick(dt: float) -> void:
	var p: BoatPhysics = physics()
	if p == null:
		return
	window_t += dt
	if absf(rad_to_deg(angle_difference(p.heading, course_true()))) > BAND_DEG:
		off_t += dt
	if off_t > OFF_MAX_S:
		window_t = 0.0
		off_t = 0.0
		show_hint("LESSON_C4_HINT_RESTART")
	elif window_t >= WINDOW_S - 1e-6:
		complete_step(0)
