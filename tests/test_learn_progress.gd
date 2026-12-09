extends GutTest
## Ticket 57: LearnProgress (user://learn.json): skill ticks, passes and best times, course
## certificates, the safe write and the fallback for a bad file; a new Cruise game never touches
## the file.

const PATH := "user://test_learn/learn.json"
const WORLD_SCENE := preload("res://world/world.tscn")

var _old_path: String
var _certs: Array[StringName] = []


func before_all() -> void:
	_old_path = LearnProgress.path


func after_all() -> void:
	LearnProgress.path = _old_path
	LearnProgress.load_file()
	LearnProgress.warning = ""


func before_each() -> void:
	for ext: String in ["", ".bak", ".tmp", ".bad"]:
		DirAccess.remove_absolute(PATH + ext)
	DirAccess.make_dir_recursive_absolute(PATH.get_base_dir())
	LearnProgress.path = PATH
	LearnProgress.load_file()
	LearnProgress.warning = ""
	_certs.clear()


func after_each() -> void:
	LearnProgress.forget_course(&"fake")
	if LearnProgress.certificate_earned.is_connected(_on_cert):
		LearnProgress.certificate_earned.disconnect(_on_cert)
	Game.mode = &"cruise"


func _on_cert(c: StringName) -> void:
	_certs.append(c)


func test_tick_skill_is_idempotent_and_survives_a_reload() -> void:
	watch_signals(LearnProgress)
	Clock.set_start(0, 14.5)
	LearnProgress.tick_skill(&"heave_to")
	Clock.game_time += 7200.0
	LearnProgress.tick_skill(&"heave_to")
	assert_signal_emit_count(LearnProgress, "skill_ticked", 1, "the first time only")
	LearnProgress.load_file()
	assert_true(LearnProgress.is_ticked(&"heave_to"))
	var info: Dictionary = LearnProgress.skill_info(&"heave_to")
	assert_eq(int(info["game_day"]), 1)
	assert_almost_eq(float(info["game_hour"]), 14.5, 1e-6, "the first tick's hour is kept")
	assert_eq(LearnProgress.skill_info(&"nope"), {})


func test_counters_persist() -> void:
	assert_eq(LearnProgress.add_to_counter(&"rules_of_road_give_way"), 1)
	assert_eq(LearnProgress.add_to_counter(&"rules_of_road_give_way", 2), 3)
	LearnProgress.load_file()
	assert_eq(LearnProgress.session_counter(&"rules_of_road_give_way"), 3)


func test_record_pass_keeps_best_and_counts() -> void:
	LearnProgress.record_pass(&"K3", 401.2)
	LearnProgress.record_pass(&"K3", 450.0)
	LearnProgress.record_pass(&"K3", 380.5)
	LearnProgress.load_file()
	assert_true(LearnProgress.is_passed(&"K3"))
	assert_almost_eq(LearnProgress.best_time(&"K3"), 380.5, 1e-6)
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	assert_eq(int(d["version"]), 1)
	assert_eq(int(d["lessons"]["K3"]["passes"]), 3)
	assert_eq(LearnProgress.best_time(&"K4"), INF)
	assert_true(FileAccess.file_exists(PATH + ".bak"), "the previous file is kept")


func test_certificate_once_for_a_two_lesson_course() -> void:
	var c := CourseData.new()
	c.id = &"fake"
	c.lesson_ids = [&"F1", &"F2"] as Array[StringName]
	LearnProgress.register_course(c)
	LearnProgress.certificate_earned.connect(_on_cert)
	LearnProgress.record_pass(&"F1", 10.0)
	assert_eq(_certs.size(), 0)
	assert_false(LearnProgress.course_complete(&"fake"))
	LearnProgress.record_pass(&"F2", 12.0)
	LearnProgress.record_pass(&"F2", 9.0)
	LearnProgress.record_pass(&"F1", 8.0)
	assert_eq(_certs, [&"fake"] as Array[StringName], "certificate_earned once")
	assert_true(LearnProgress.course_complete(&"fake"))
	assert_eq(LearnProgress.certificate_date(&"fake"), Time.get_date_string_from_system())


func _write(text: String) -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func test_corrupt_file_moves_to_bad() -> void:
	_write("{not json")
	LearnProgress.load_file()
	assert_true(FileAccess.file_exists(PATH + ".bad"))
	assert_false(FileAccess.file_exists(PATH))
	assert_false(LearnProgress.is_passed(&"K1"))
	assert_eq(LearnProgress.take_warning(), "LEARN_PROGRESS_RESET")
	assert_eq(LearnProgress.take_warning(), "", "shown once")


func test_wrong_version_moves_to_bad() -> void:
	_write(JSON.stringify({"version": 2, "lessons": {"K1": {"passed": true}}}))
	LearnProgress.load_file()
	assert_true(FileAccess.file_exists(PATH + ".bad"))
	assert_false(LearnProgress.is_passed(&"K1"), "an empty state")
	assert_eq(LearnProgress.take_warning(), "LEARN_PROGRESS_RESET")


func test_new_cruise_game_leaves_the_file_byte_identical() -> void:
	LearnProgress.tick_skill(&"heave_to")
	LearnProgress.record_pass(&"K2", 100.0)
	var before: PackedByteArray = FileAccess.get_file_as_bytes(PATH)
	Game.mode = &"cruise"
	var w: Node = WORLD_SCENE.instantiate()
	w.set("region_path", "")
	add_child(w)
	SimRunner.new(w).run_for(2.0)
	w.free()
	assert_eq(FileAccess.get_file_as_bytes(PATH), before, "ticks survive a new game")
	assert_true(LearnProgress.is_ticked(&"heave_to"))


func test_course_files() -> void:
	var k: CourseData = LearnProgress.course_data(&"keelboat")
	var c: CourseData = LearnProgress.course_data(&"coastal")
	assert_eq(k.lesson_ids.size(), 9)
	assert_eq(c.lesson_ids.size(), 15)
	assert_eq(k.lesson_ids[0], &"K1")
	assert_eq(c.lesson_ids[14], &"C15")
	assert_true(LearnProgress.course_data(&"test").hidden)
	assert_eq(LearnProgress.course_of(&"T1"), &"test")
	assert_not_null(LearnProgress.lesson(&"T1"))
	for course: CourseData in [k, c]:  # ticket 64: every lesson file exists and is playable
		for id: StringName in course.lesson_ids:
			var l: LessonData = LearnProgress.lesson(id)
			assert_not_null(l, String(id))
			if l != null:
				assert_true(l.playable(), String(id))


func test_c13_children_pass_the_parent_and_open_in_order() -> void:
	var cd: CourseData = LearnProgress.course_data(&"coastal")
	var kids: Array[StringName] = cd.children_of(&"C13")
	assert_eq(LearnProgress.course_of(kids[0]), &"coastal", "a child belongs to the course")
	assert_eq(LearnProgress.playable_id(&"C13"), kids[0], "C13 opens its first scenario")
	for i: int in kids.size() - 1:
		LearnProgress.record_pass(kids[i], 60.0)
		assert_false(LearnProgress.is_passed(&"C13"), "not before the last child")
	assert_eq(LearnProgress.playable_id(&"C13"), kids[-1], "then the first not passed")
	LearnProgress.record_pass(kids[-1], 30.0)
	assert_true(LearnProgress.is_passed(&"C13"), "the last child passes C13")
	assert_almost_eq(LearnProgress.best_time(&"C13"), 60.0 * (kids.size() - 1) + 30.0, 1e-6)
	assert_eq(cd.next_after(kids[0]), kids[1], "Next goes to the next scenario")
	assert_eq(cd.next_after(kids[-1]), &"C14", "after the last one, C14")
