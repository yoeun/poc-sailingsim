extends LessonSuite
## Issue #89: the Keelboat course K1-K9 played by tests/lesson_bots (LessonSuite): every lesson's
## good run, every bad run with its reason, every recording replayed, then the certificate.
## tools/check.sh runs this file as two jobs (#130): LESSON_PART=k/2 plays half the lessons each
## (LessonSuite.part_of), and the certificate is checked in the last part only.


func course_id() -> StringName:
	return &"keelboat"


static func mine() -> Array[StringName]:
	return LessonSuite.part_of(LessonSuite.lesson_ids(&"keelboat"), &"keelboat")


func only_ids() -> Array[StringName]:
	return mine()


func test_lessons(id: StringName = use_parameters(mine())) -> void:
	check_lesson(id)


func test_zz_certificate() -> void:
	if not LessonSuite.is_last_part():
		pass_test("the certificate is checked in the last part")
		return
	check_certificate()
