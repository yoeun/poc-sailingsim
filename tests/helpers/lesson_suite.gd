class_name LessonSuite
extends GutTest
## Tests only (ticket 64): the body of tests/test_lessons_<course>.gd. For every lesson of the
## course (C13's children in place of C13), in course order: the bot's good run passes, every bad
## run fails with exactly its reason, and the committed recording replays to a pass with no bot.
## The good runs share one progress file, so after the last lesson the course certificate must
## be there, and still there after LearnProgress reloads the file (a restart).

const DIR := "user://test_learn/"

var _run: LessonBotRun
var _old_path: String


## Override: the course id.
func course_id() -> StringName:
	return &""


## Override (optional): only these lesson ids (a course split over several test files).
func only_ids() -> Array[StringName]:
	return []


func progress_path() -> String:
	return DIR + "suite_%s.json" % String(course_id())


## Every playable lesson id of the course in order; a parent is replaced by its children.
static func lesson_ids(course: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var cd: CourseData = CourseData.load_course(course)
	if cd == null:
		return out
	for id: StringName in cd.lesson_ids:
		var kids: Array[StringName] = cd.children_of(id)
		if kids.is_empty():
			out.append(id)
		else:
			out.append_array(kids)
	return out


func ids() -> Array[StringName]:
	var o: Array[StringName] = only_ids()
	return o if not o.is_empty() else lesson_ids(course_id())


func before_all() -> void:
	_old_path = LearnProgress.path
	DirAccess.make_dir_recursive_absolute(DIR)
	DirAccess.remove_absolute(progress_path())
	LearnProgress.path = progress_path()
	LearnProgress.load_file()


func after_all() -> void:
	LearnProgress.path = _old_path
	LearnProgress.load_file()


func before_each() -> void:
	LearnProgress.path = progress_path()
	_run = LessonBotRun.new(self)


func after_each() -> void:
	_run.free_world()
	QuizHost.auto_answers.clear()
	Game.mode = &"cruise"
	Game.pending_lesson = &""
	Clock.set_mode(&"cruise")
	Clock.paused = false
	InputRouter.reset()


## One lesson: the good run, then each bad run, then the recording's replay.
func check_lesson(id: StringName) -> void:
	assert_true(ResourceLoader.exists(LessonBotRun.bot_path(id)), "bot for " + id)
	var good: Dictionary = _run.run(id)
	_run.free_world()
	assert_true(bool(good.get("passed", false)), "%s good run: %s" % [id, good])
	var l: LessonData = LearnProgress.lesson(id)
	if l != null and l.limit_s > 0.0:
		assert_lt(float(good.get("time_s", INF)), l.limit_s, "%s under its limit" % id)
	var bot: LessonBot = LessonBotRun.make_bot(id, &"")
	var faults: Dictionary = bot.faults()
	for f: Variant in faults.keys():
		var bad: Dictionary = _run.run(id, StringName(str(f)))
		_run.free_world()
		assert_false(bool(bad.get("passed", true)), "%s/%s fails" % [id, f])
		assert_eq(str(bad.get("reason_key", "")), str(faults[f]), "%s/%s reason: %s" % [id, f, bad])
	if l != null and not l.menu_only:
		var rp: String = LessonBotRun.recording_path(id)
		assert_true(FileAccess.file_exists(rp), "recording " + rp)
		if FileAccess.file_exists(rp):
			var rep: Dictionary = _run.replay(id, rp)
			_run.free_world()
			assert_true(bool(rep.get("passed", false)), "%s replay: %s" % [id, rep])


## After every lesson of the course passed: the certificate, and after a reload (a restart).
## Lessons another test file plays (a course split over shards) are passed here by replaying
## their recordings (menu-only ones by their bots), so this file's run covers the whole course.
func check_certificate() -> void:
	var mine: Array[StringName] = ids()
	for id: StringName in lesson_ids(course_id()):
		if mine.has(id):
			continue
		var l: LessonData = LearnProgress.lesson(id)
		var r: Dictionary = (
			_run.run(id)
			if l != null and l.menu_only
			else _run.replay(id, LessonBotRun.recording_path(id))
		)
		_run.free_world()
		assert_true(bool(r.get("passed", false)), "%s for the certificate: %s" % [id, r])
	assert_ne(LearnProgress.certificate_date(course_id()), "", "certificate earned")
	LearnProgress.load_file()
	assert_ne(LearnProgress.certificate_date(course_id()), "", "certificate after a restart")
	for id: StringName in CourseData.load_course(course_id()).lesson_ids:
		assert_true(LearnProgress.is_passed(id), "%s passed after a restart" % id)
