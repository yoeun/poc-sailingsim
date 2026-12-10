extends LessonSuite
## Issue #89: C13 Emergencies, its nine scenarios played by tests/lesson_bots (LessonSuite):
## good runs, bad runs with their reasons, recordings replayed; the last child passes C13.


func course_id() -> StringName:
	return &"coastal"


func progress_path() -> String:
	return DIR + "suite_coastal_c13.json"


static func mine() -> Array[StringName]:
	var cd: CourseData = CourseData.load_course(&"coastal")
	return cd.children_of(&"C13") if cd != null else ([] as Array[StringName])


func only_ids() -> Array[StringName]:
	return mine()


func test_lessons(id: StringName = use_parameters(mine())) -> void:
	check_lesson(id)


func test_zz_parent_passed() -> void:
	assert_true(LearnProgress.is_passed(&"C13"), "C13 passes with its last child")
