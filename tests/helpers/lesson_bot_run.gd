class_name LessonBotRun
extends RefCounted
## Tests only (ticket 64): plays a lesson with its scripted bot (tests/lesson_bots/<id>_bot.gd)
## through InputRouter.playback in a LessonHarness World, or replays a committed recording
## (tests/recordings/<id>_pass.json, made by run(..., record_path)). Menu-only lessons (quizzes)
## run their LessonRunner under a bare Node, as on the menu stage. QuizHost answers from the
## bot's quiz_answers(). Result: LessonHarness.result() plus "reason_key".

const BOTS_DIR := "res://tests/lesson_bots/"
const RECORDINGS_DIR := "res://tests/recordings/"
const DT: float = 1.0 / 60.0

var host: Node
var harness: LessonHarness
var bot: LessonBot
var menu_root: Node
var menu_runner: LessonRunner


func _init(h: Node) -> void:
	host = h
	harness = LessonHarness.new(h)


static func bot_path(lesson_id: StringName) -> String:
	return BOTS_DIR + String(lesson_id).to_lower() + "_bot.gd"


static func recording_path(lesson_id: StringName) -> String:
	return RECORDINGS_DIR + String(lesson_id) + "_pass.json"


static func make_bot(lesson_id: StringName, fault: StringName) -> LessonBot:
	var s: Script = load(bot_path(lesson_id)) as Script
	return s.new(fault) as LessonBot if s != null else null


## Plays lesson_id with its bot committing `fault` (&"" = the good run); record_path "" = no
## recording. max_s 0 = the bot's max_s().
func run(
	lesson_id: StringName, fault: StringName = &"", record_path: String = "", max_s: float = 0.0
) -> Dictionary:
	bot = make_bot(lesson_id, fault)
	if bot == null:
		return {"passed": false, "reason": "no bot", "reason_key": "", "time_s": 0.0}
	var l: LessonData = LearnProgress.lesson(lesson_id)
	if l != null and l.menu_only:
		return _run_menu(l, bot.quiz_answers())
	harness.build(lesson_id)
	if harness.runner == null:
		return {"passed": false, "reason": "no lesson", "reason_key": "", "time_s": 0.0}
	bot.bind(harness.world)
	var old_limit: float = harness.runner.lesson.limit_s
	if bot.test_limit_s() > 0.0:
		harness.runner.lesson.limit_s = bot.test_limit_s()
	var script := InputScript.new(lesson_id, bot.step)
	script.world = harness.world
	var rec: InputRecording = null
	if record_path != "":
		rec = InputRecording.new()
		rec.lesson_id = lesson_id
		InputRouter.recorder = rec
	InputRouter.playback = script
	QuizHost.auto_answers = bot.quiz_answers()
	var out: Dictionary = _finish(max_s if max_s > 0.0 else bot.max_s())
	harness.runner.lesson.limit_s = old_limit
	if rec != null:
		InputRouter.recorder = null
		rec.save(record_path)
	return out


## Replays a recording with no bot (the quiz answers still come from the bot).
func replay(lesson_id: StringName, path: String, max_s: float = 0.0) -> Dictionary:
	var answers: LessonBot = make_bot(lesson_id, &"")
	harness.build(lesson_id)
	if harness.runner == null:
		return {"passed": false, "reason": "no lesson", "reason_key": "", "time_s": 0.0}
	answers.bind(harness.world)
	InputRouter.playback = InputRecording.load_from(path)
	QuizHost.auto_answers = answers.quiz_answers()
	return _finish(max_s if max_s > 0.0 else answers.max_s())


func _finish(max_s: float) -> Dictionary:
	var r: LessonRunner = harness.runner
	harness.sim.run_until(func() -> bool: return r.phase == LessonRunner.Phase.FINISHED, max_s)
	InputRouter.playback = null
	QuizHost.auto_answers.clear()
	var out: Dictionary = harness.result()
	out["reason_key"] = r.reason_key
	return out


func _run_menu(l: LessonData, answers: Array[bool]) -> Dictionary:
	free_world()
	Game.mode = &"learn"
	Game.pending_lesson = l.id
	Clock.paused = false
	menu_root = Node.new()
	menu_root.name = "MenuStage"
	host.add_child(menu_root)
	menu_runner = LessonRunner.new()
	menu_runner.name = "LessonRunner"
	menu_runner.show_ui = false
	menu_root.add_child(menu_runner)
	menu_runner.begin(l)
	QuizHost.auto_answers = answers
	menu_runner.start_exercise()
	var n: int = 0
	while menu_runner.phase != LessonRunner.Phase.FINISHED and n < 600:
		if not Clock.paused:
			Clock.advance(DT)
		menu_runner.tick(DT)
		n += 1
	QuizHost.auto_answers.clear()
	return {
		"passed": menu_runner.passed,
		"reason": menu_runner.reason_text(),
		"reason_key": menu_runner.reason_key,
		"time_s": menu_runner.time_used(),
		"steps_done": menu_runner.checker.done_count(),
	}


func free_world() -> void:
	InputRouter.playback = null
	InputRouter.recorder = null
	harness.free_world()
	if menu_root != null and is_instance_valid(menu_root):
		menu_root.get_parent().remove_child(menu_root)
		menu_root.free()
	menu_root = null
	menu_runner = null
	Clock.paused = false
