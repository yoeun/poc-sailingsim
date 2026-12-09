extends LessonChecker
## Lesson K4 Out of irons (ticket 64): start head to wind and stopped; sail away on the tack the
## brief names (params "tack": +1 = starboard tack, wind over the starboard side). Pass: |TWA| of
## 60 degrees or more on that side with 2 kn at the same moment. Fail: 60 degrees on the other
## side with 1 kn or more ("Wrong tack").

const TWA_DEG: float = 60.0
const PASS_KN: float = 2.0
const WRONG_KN: float = 1.0


func _setup() -> void:
	var tack: int = int(params.get("tack", 1))
	add_step("LESSON_K4_STEP_STARBOARD" if tack > 0 else "LESSON_K4_STEP_PORT")


func _tick(_dt: float) -> void:
	var side: float = signf(float(params.get("tack", 1)))
	var a: float = twa_deg() * side
	if a >= TWA_DEG and stw_kn() >= PASS_KN:
		complete_step(0)
	elif a <= -TWA_DEG and stw_kn() >= WRONG_KN:
		fail_now("LESSON_K4_FAIL_WRONG_TACK")
