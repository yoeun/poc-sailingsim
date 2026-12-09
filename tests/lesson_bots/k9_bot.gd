extends LessonBot
## K9 Safety and rules (ticket 64): menu-only quiz, 20 questions, 16 to pass. Bad run "low": 15 right.


func faults() -> Dictionary:
	return {&"low": "LESSON_FAIL_QUIZ"}


func quiz_answers() -> Array[bool]:
	var right: int = 15 if fault == &"low" else 16
	var out: Array[bool] = []
	for i: int in 20:
		out.append(i < right)
	return out
