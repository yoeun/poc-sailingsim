class_name LessonHarness
extends RefCounted
## Headless lesson runs (ticket 57, spec section 30): builds a Learn World for a lesson under
## `parent` (no brief, cards or results), starts the exercise at once, optionally plays an input
## recording into it and steps it with SimRunner until the lesson finishes. Ticket 64 runs every
## lesson's recordings through it.

const WORLD_SCENE := "res://world/world.tscn"
const DEFAULT_PROGRESS := "user://learn.json"
const TEST_PROGRESS := "user://test_learn/harness_learn.json"

var parent: Node
var world: Node
var runner: LessonRunner
var sim: SimRunner


func _init(host: Node) -> void:
	parent = host


## A fresh Learn World for lesson_id with its exercise started (the brief skipped).
func build(lesson_id: StringName, start: bool = true) -> Node:
	free_world()
	if LearnProgress.path == DEFAULT_PROGRESS:  # a pass never lands in the player's file
		DirAccess.make_dir_recursive_absolute(TEST_PROGRESS.get_base_dir())
		LearnProgress.path = TEST_PROGRESS
		LearnProgress.load_file()
	InputRouter.reset()
	InputRouter.playback = null
	Game.mode = &"learn"
	Game.pending_lesson = lesson_id
	Clock.paused = false
	Waves.time = 0.0
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set(&"lesson_ui", false)
	parent.add_child(world)
	runner = world.get(&"lesson_runner") as LessonRunner
	sim = SimRunner.new(world)
	if start and runner != null:
		runner.start_exercise()
	return world


## { "passed": bool, "reason": String (the fail text, "" on a pass or while running),
## "time_s": float, "steps_done": int }. recording_path "" = no input at all.
func run(lesson_id: StringName, recording_path: String, max_s: float) -> Dictionary:
	build(lesson_id)
	if runner == null:
		return {"passed": false, "reason": "no lesson", "time_s": 0.0, "steps_done": 0}
	if recording_path != "":
		InputRouter.playback = InputRecording.load_from(recording_path)
	var r: LessonRunner = runner
	sim.run_until(func() -> bool: return r.phase == LessonRunner.Phase.FINISHED, max_s)
	InputRouter.playback = null
	var out: Dictionary = result()
	free_world()
	return out


func result() -> Dictionary:
	if runner == null:
		return {}
	var finished: bool = runner.phase == LessonRunner.Phase.FINISHED
	return {
		"passed": finished and runner.passed,
		"reason": runner.reason_text() if finished else "",
		"time_s": runner.time_used(),
		"steps_done": runner.checker.done_count(),
	}


func free_world() -> void:
	if world != null and is_instance_valid(world):
		world.get_parent().remove_child(world)
		world.free()
	world = null
	runner = null
	Clock.paused = false
	if LearnProgress.path == TEST_PROGRESS:
		LearnProgress.path = DEFAULT_PROGRESS
		LearnProgress.load_file()
