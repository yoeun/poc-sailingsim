extends LessonBot
## C13's quiz (ticket 64): menu only, 10 questions, 8 to pass. Bad run "low": 7 right.


func faults() -> Dictionary:
	return {&"low": "LESSON_FAIL_QUIZ"}


func quiz_answers() -> Array[bool]:
	var right: int = 7 if fault == &"low" else 8
	var out: Array[bool] = []
	for i: int in 10:
		out.append(i < right)
	return out
