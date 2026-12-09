class_name CompassCourseChecker
extends LogbookChecker
## Logbook rule "compass_course" (ticket 42, spec 34.1 C4): steer by hand within tolerance_deg
## (params, default 5 deg) of a steady heading for hold_s (default 300 s). The heading is any:
## the one the boat has when the run starts; going outside the tolerance starts a new run from
## the heading then. The boat must be making way (STW min_stw_kn, default 1 kn: a boat lying
## still or at anchor is not being steered).

const SKILL_ID: StringName = &"compass_course"
const DEFAULT_TOLERANCE_DEG: float = 5.0
const DEFAULT_HOLD_S: float = 300.0
const DEFAULT_MIN_STW_KN: float = 1.0

var course: float = NAN  # the heading being held (rad), NAN = no run
var held_s: float = 0.0
var course_step: int = -1


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	course_step = add_step(
		"SKILL_COMPASS_STEP",
		[roundi(_p(&"hold_s", DEFAULT_HOLD_S) / 60.0), roundi(_p(&"tolerance_deg", 5.0))]
	)


func _p(key: StringName, default: float) -> float:
	return float(params.get(key, default))


func _tick(dt: float) -> void:
	if not resolve():
		return
	var moving: bool = physics.stw >= _p(&"min_stw_kn", DEFAULT_MIN_STW_KN) * LearnMath.KN
	if not helm_by_hand() or not moving:
		course = NAN
		held_s = 0.0
		return
	var tol: float = deg_to_rad(_p(&"tolerance_deg", DEFAULT_TOLERANCE_DEG))
	if is_nan(course) or absf(angle_difference(course, physics.heading)) > tol + 1e-6:
		course = physics.heading
		held_s = 0.0
		return
	held_s += dt
	if held_s >= _p(&"hold_s", DEFAULT_HOLD_S) - 1e-6:
		complete_step(course_step)
