class_name QuizLessonChecker
extends SkillChecker
## A menu-only quiz lesson (ticket 64: K1, K9, C15 and C13's quiz): one step, one quiz from
## QuizHost. params: "bank", "count", "pass" (right answers needed), "step_key" (the step text,
## formatted with count and pass). Passes on enough right answers, else fails "%d of %d right:
## %d needed".

var _asked: bool = false


func _setup() -> void:
	add_step(
		str(params.get("step_key", "LESSON_QUIZ_STEP")),
		[int(params.get("count", 20)), int(params.get("pass", 16))]
	)


func _tick(_dt: float) -> void:
	if _asked:
		return
	_asked = true
	quiz_requested.emit(
		StringName(str(params.get("bank", ""))),
		int(params.get("count", 20)),
		int(params.get("pass", 16)),
		{}
	)


func on_quiz_result(correct: int, total: int) -> void:
	var need: int = int(params.get("pass", 16))
	if correct >= need:
		complete_step(0)
	else:
		fail_now("LESSON_FAIL_QUIZ", [correct, total, need])
