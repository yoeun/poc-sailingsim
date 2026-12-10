extends LessonSuite
## Issue #89: the Keelboat course K1-K9 played by tests/lesson_bots (LessonSuite): every lesson's
## good run, every bad run with its reason, every recording replayed, then the certificate.


func course_id() -> StringName:
	return &"keelboat"


func test_lessons(id: StringName = use_parameters(LessonSuite.lesson_ids(&"keelboat"))) -> void:
	check_lesson(id)


func test_zz_certificate() -> void:
	check_certificate()
