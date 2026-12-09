extends Node
## Learn progress and the Cruise skills logbook ticks (ticket 57), in user://learn.json:
## { "version": 1, "lessons": { id: { passed, best_time_s, passes } }, "certificates": { course:
## "YYYY-MM-DD" }, "skills": { id: { game_day, game_hour } }, "counters": { id: int } }. Written
## safely on every change (SaveGame.write: .tmp, the previous file kept as .bak). An unreadable
## file or another version is moved to learn.json.bad and progress starts empty, with a warning
## the main menu shows once. Not part of Cruise saves; a new Cruise game never touches it. Real
## dates in it are display only.
## Also opens lessons (open_lesson) and remembers which course screen to show when a lesson
## returns to the main menu.

signal skill_ticked(id: StringName)
signal lesson_passed(id: StringName)
signal certificate_earned(course: StringName)

const VERSION: int = 1
const LESSONS_DIR := "res://data/lessons/"
const WORLD_LOADING_SCENE := "res://ui/menus/loading_screen.tscn"
const MENU_STAGE_SCENE := "res://learn/lesson_menu_stage.tscn"
const MAIN_MENU_SCENE := "res://ui/menus/main_menu.tscn"

var path: String = "user://learn.json"  # tests point it elsewhere
## A warning for the next menu screen (tr key; "" = none): the file could not be read.
var warning: String = ""
## The course whose screen the main menu opens next (a lesson's Lessons / Quit lesson); &"" none.
var return_course: StringName = &""
## Changes the scene (tests record the call instead).
var change_scene: Callable = Callable()

var _data: Dictionary = {}
var _courses: Dictionary = {}  # id -> CourseData (loaded on demand; tests may register fakes)


func _ready() -> void:
	load_file()


# --- file ---


func load_file() -> void:
	_data = _empty()
	if not FileAccess.file_exists(path):
		return
	var text: String = FileAccess.get_file_as_string(path)
	var json := JSON.new()
	var parsed: Variant = json.data if json.parse(text) == OK else null
	if not parsed is Dictionary or int((parsed as Dictionary).get("version", -1)) != VERSION:
		_move_bad()
		return
	var d: Dictionary = parsed
	for k: String in ["lessons", "certificates", "skills", "counters"]:
		if d.get(k) is Dictionary:
			_data[k] = d[k]


func _empty() -> Dictionary:
	return {"version": VERSION, "lessons": {}, "certificates": {}, "skills": {}, "counters": {}}


func _move_bad() -> void:
	SaveGame.replace_file(path, path + ".bad")
	_data = _empty()
	warning = "LEARN_PROGRESS_RESET"
	push_warning("Learn progress could not be read; moved to %s.bad" % path)


func _save() -> void:
	var e: Error = SaveGame.write(path, _data)
	if e != OK:
		push_warning("Learn progress not written (%s): %s" % [path, error_string(e)])


## The warning for the menu (once), "" when none.
func take_warning() -> String:
	var w: String = warning
	warning = ""
	return w


# --- skills (Cruise logbook, ticket 42) ---


## Idempotent: the first tick stores the game day and hour, saves and emits skill_ticked.
func tick_skill(id: StringName) -> void:
	var skills: Dictionary = _data["skills"]
	if skills.has(String(id)):
		return
	skills[String(id)] = {"game_day": Clock.day(), "game_hour": Clock.time_of_day()}
	_save()
	skill_ticked.emit(id)


func is_ticked(id: StringName) -> bool:
	return (_data["skills"] as Dictionary).has(String(id))


func skill_info(id: StringName) -> Dictionary:
	var s: Variant = (_data["skills"] as Dictionary).get(String(id))
	if not s is Dictionary:
		return {}
	var d: Dictionary = s
	return {"game_day": int(d.get("game_day", 0)), "game_hour": float(d.get("game_hour", 0.0))}


## Persistent counters for rules that span sessions (ticket 36's 3 give-way encounters).
func session_counter(id: StringName) -> int:
	return int((_data["counters"] as Dictionary).get(String(id), 0))


func add_to_counter(id: StringName, n: int = 1) -> int:
	var v: int = session_counter(id) + n
	(_data["counters"] as Dictionary)[String(id)] = v
	_save()
	return v


# --- lessons ---


## Keeps the best time and counts passes; a pass that completes the course (for the first time)
## stores the certificate date and emits certificate_earned.
func record_pass(lesson_id: StringName, time_s: float) -> void:
	var lessons: Dictionary = _data["lessons"]
	var e: Dictionary = lessons.get(String(lesson_id), {})
	var best: float = float(e.get("best_time_s", INF))
	e["passed"] = true
	e["best_time_s"] = minf(best, time_s)
	e["passes"] = int(e.get("passes", 0)) + 1
	lessons[String(lesson_id)] = e
	var course: StringName = course_of(lesson_id)
	var cd: CourseData = course_data(course) if course != &"" else null
	var parent: StringName = cd.parent_of(lesson_id) if cd != null else &""
	if parent != &"" and not is_passed(parent):  # ticket 64: the last child passes the parent
		var all: bool = true
		var total: float = 0.0
		for kid: StringName in cd.children_of(parent):
			all = all and is_passed(kid)
			total += best_time(kid)
		if all:
			lessons[String(parent)] = {"passed": true, "best_time_s": total, "passes": 1}
	var earned: bool = false
	if course != &"" and certificate_date(course) == "" and course_complete(course):
		(_data["certificates"] as Dictionary)[String(course)] = Time.get_date_string_from_system()
		earned = true
	_save()
	lesson_passed.emit(lesson_id)
	if earned:
		certificate_earned.emit(course)


func is_passed(lesson_id: StringName) -> bool:
	var e: Variant = (_data["lessons"] as Dictionary).get(String(lesson_id))
	return e is Dictionary and bool((e as Dictionary).get("passed", false))


func best_time(lesson_id: StringName) -> float:
	var e: Variant = (_data["lessons"] as Dictionary).get(String(lesson_id))
	if not e is Dictionary:
		return INF
	return float((e as Dictionary).get("best_time_s", INF))


func passed_count(course: StringName) -> int:
	var c: CourseData = course_data(course)
	if c == null:
		return 0
	var n: int = 0
	for id: StringName in c.lesson_ids:
		if is_passed(id):
			n += 1
	return n


func course_complete(course: StringName) -> bool:
	var c: CourseData = course_data(course)
	return c != null and not c.lesson_ids.is_empty() and passed_count(course) == c.lesson_ids.size()


## "2026-12-05" (the real date it was earned, display only), "" if not earned.
func certificate_date(course: StringName) -> String:
	return str((_data["certificates"] as Dictionary).get(String(course), ""))


# --- courses and lesson files ---


func course_data(course: StringName) -> CourseData:
	if not _courses.has(course):
		_courses[course] = CourseData.load_course(course)
	return _courses[course]


## Tests: a fake course (or null to forget one).
func register_course(c: CourseData) -> void:
	_courses[c.id] = c


func forget_course(course: StringName) -> void:
	_courses.erase(course)


## The course listing lesson_id (&"" when none does).
func course_of(lesson_id: StringName) -> StringName:
	for id: StringName in CourseData.IDS:
		var c: CourseData = course_data(id)
		if c != null and (c.lesson_ids.has(lesson_id) or c.parent_of(lesson_id) != &""):
			return id
	for id: StringName in _courses.keys():
		var c: CourseData = _courses[id]
		if c != null and (c.lesson_ids.has(lesson_id) or c.parent_of(lesson_id) != &""):
			return id
	return &""


## Ticket 64: the lesson to open for lesson_id: a parent with children (C13) opens its first
## child not passed yet (the first child when all have passed); any other lesson is itself.
func playable_id(lesson_id: StringName) -> StringName:
	var cd: CourseData = course_data(course_of(lesson_id))
	if cd == null:
		return lesson_id
	var kids: Array[StringName] = cd.children_of(lesson_id)
	if kids.is_empty():
		return lesson_id
	for kid: StringName in kids:
		if not is_passed(kid):
			return kid
	return kids[0]


static func lesson_path(course: StringName, lesson_id: StringName) -> String:
	return LESSONS_DIR + String(course) + "/" + String(lesson_id) + ".tres"


## data/lessons/<course>/<id>.tres, or null when it does not exist yet (ticket 64 adds them).
func lesson(lesson_id: StringName) -> LessonData:
	var course: StringName = course_of(lesson_id)
	if course == &"":
		return null
	var p: String = lesson_path(course, lesson_id)
	if not ResourceLoader.exists(p):
		return null
	return load(p) as LessonData


## Leaves whatever is running and shows that lesson's brief: Learn mode, the lesson's clock and
## seed, then the World (through the loading screen) or, for a menu-only lesson, the light menu
## stage. Leaving a Cruise game asks first; that confirm is the caller's (ticket 42's logbook).
func open_lesson(lesson_id: StringName) -> void:
	lesson_id = playable_id(lesson_id)
	var l: LessonData = lesson(lesson_id)
	if l == null or not l.playable():
		return
	Game.mode = &"learn"
	Game.pending_lesson = lesson_id
	Game.pending_load = {}
	Game.new_game_options = {}
	Game.set_seed(l.seed)
	Clock.set_mode(&"learn")
	Clock.set_start(0, l.time_of_day_h)
	Clock.paused = false
	Clock.passage_factor = 1
	return_course = l.course
	_change(MENU_STAGE_SCENE if l.menu_only else WORLD_LOADING_SCENE)


## Back to the main menu's course screen for course (a lesson's Lessons or Quit lesson).
func to_course_screen(course: StringName) -> void:
	return_course = course
	Game.pending_lesson = &""
	Game.mode = &"cruise"
	Clock.set_mode(&"cruise")
	Clock.paused = false
	_change(MAIN_MENU_SCENE)


func _change(scene: String) -> void:
	if change_scene.is_valid():
		change_scene.call(scene)
		return
	InputRouter.reset()
	get_tree().change_scene_to_file.call_deferred(scene)


## Debug menu only: forget every pass, certificate, tick and counter.
func reset_all() -> void:
	_data = _empty()
	_save()
