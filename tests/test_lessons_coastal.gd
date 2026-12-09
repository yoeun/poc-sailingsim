extends LessonSuite
## Ticket 64: the Coastal Cruising course played by tests/lesson_bots (LessonSuite): C1-C12, C14
## and C15 here (C13's scenarios in test_lessons_coastal_c13.gd, replayed here for the
## certificate): good runs, bad runs with their reasons, recordings replayed, the certificate.


func course_id() -> StringName:
	return &"coastal"


static func mine() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in LessonSuite.lesson_ids(&"coastal"):
		if not String(id).begins_with("C13"):
			out.append(id)
	return out


func only_ids() -> Array[StringName]:
	return mine()


func test_lessons(id: StringName = use_parameters(mine())) -> void:
	check_lesson(id)


func test_zz_certificate() -> void:
	check_certificate()
