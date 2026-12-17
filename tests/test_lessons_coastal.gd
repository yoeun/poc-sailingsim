extends LessonSuite
## Issue #89: the Coastal Cruising course played by tests/lesson_bots (LessonSuite): C1-C12, C14
## and C15 here (C13's scenarios in test_lessons_coastal_c13.gd, replayed here for the
## certificate): good runs, bad runs with their reasons, recordings replayed, the certificate.
## tools/check.sh runs this file as three jobs (#130): LESSON_PART=k/3 plays a third of these
## lessons each (LessonSuite.part_of), and the certificate is checked in the last part only.


func course_id() -> StringName:
	return &"coastal"


static func mine() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in LessonSuite.lesson_ids(&"coastal"):
		if not String(id).begins_with("C13"):
			out.append(id)
	return LessonSuite.part_of(out, &"coastal")


func only_ids() -> Array[StringName]:
	return mine()


func test_lessons(id: StringName = use_parameters(mine())) -> void:
	check_lesson(id)


func test_zz_certificate() -> void:
	if not LessonSuite.is_last_part():
		pass_test("the certificate is checked in the last part")
		return
	check_certificate()
