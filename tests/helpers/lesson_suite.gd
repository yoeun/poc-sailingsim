class_name LessonSuite
extends GutTest
## Tests only (#89): the body of tests/test_lessons_<course>.gd. For every lesson of the
## course (C13's children in place of C13), in course order: the bot's good run passes, every bad
## run fails with exactly its reason, and the committed recording replays to a pass with no bot.
## The good runs share one progress file, so after the last lesson the course certificate must
## be there, and still there after LearnProgress reloads the file (a restart).

const DIR := "user://test_learn/"

## Seconds each lesson took in tools/check.sh (2026-12-16, a busy Mac), for splitting a course
## into parts of about equal time (#130). A lesson not listed counts as 30 s.
const LESSON_COST := {
	"C12": 346,
	"C11": 201,
	"K5": 195,
	"C8": 170,
	"K6": 131,
	"K8": 106,
	"K3": 63,
	"C3": 61,
	"C10": 60,
	"C9": 58,
	"K7": 53,
	"C5": 46,
	"C6": 44,
	"C4": 43,
	"K2": 40,
	"C7": 38,
	"C14": 28,
	"C2": 23,
	"K4": 20,
	"C1": 8,
	"K1": 1,
	"K9": 1,
	"C15": 1,
}
## The certificate check of the last part replays the other parts' recordings: its seconds.
const CERT_COST := {&"coastal": 260, &"keelboat": 90}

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


## LESSON_PART="k/n" (set by tools/check.sh, #130): the k-th of n parts of these ids, balanced by
## LESSON_COST, with the last part also carrying the certificate check. No LESSON_PART: all.
static func part_of(all: Array[StringName], course: StringName = &"") -> Array[StringName]:
	var spec: String = OS.get_environment("LESSON_PART")
	if not spec.contains("/"):
		return all
	var k: int = spec.get_slice("/", 0).to_int()
	var n: int = maxi(1, spec.get_slice("/", 1).to_int())
	var sized: Array = []
	for id: StringName in all:
		sized.append([int(LESSON_COST.get(String(id), 30)), String(id)])
	sized.sort_custom(
		func(a: Array, b: Array) -> bool: return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1])
	)
	var loads: Array[int] = []
	loads.resize(n)
	loads.fill(0)
	loads[n - 1] = int(CERT_COST.get(course, 0))
	var out: Array[StringName] = []
	for e: Array in sized:
		var best: int = 0
		for i in n:
			if loads[i] < loads[best]:
				best = i
		loads[best] += int(e[0])
		if best == k - 1:
			out.append(StringName(e[1]))
	var order: Array[StringName] = []
	for id: StringName in all:  # back in course order
		if out.has(id):
			order.append(id)
	return order


## True without LESSON_PART, or in its last part.
static func is_last_part() -> bool:
	var spec: String = OS.get_environment("LESSON_PART")
	return not spec.contains("/") or spec.get_slice("/", 0) == spec.get_slice("/", 1)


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
	var t0: int = Time.get_ticks_msec()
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
	gut.p("LESSON_TIME %s %.1f" % [id, (Time.get_ticks_msec() - t0) / 1000.0])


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
