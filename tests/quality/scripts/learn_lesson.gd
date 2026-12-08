class_name LearnLessonScript
extends QualityScript
## Learn scenarios (ticket 57): test lesson T1 in a Learn World with its real HUD lesson card,
## started at once (no brief), flown by the scripted keyboard helmsman (T1Pilot). learn_lesson_card:
## the good run (marker step1 when "Sail at 3 kn" is ticked). learn_results: the stall run, which
## fails "Lost all speed in the tack" (marker failed); after the fail the World is held paused
## (the scenario runner un-pauses every step) while the results card and the replay play.
## Progress goes to a scratch file, never the player's learn.json.

const DT: float = 1.0 / 60.0
const PROGRESS := "user://quality/learn.json"

var stall: bool = false
var lesson_runner: LessonRunner
var pilot: T1Pilot


func setup(parent: Node) -> void:
	DirAccess.make_dir_recursive_absolute(PROGRESS.get_base_dir())
	DirAccess.remove_absolute(PROGRESS)
	LearnProgress.path = PROGRESS
	LearnProgress.load_file()
	InputRouter.reset()
	Clock.paused = false
	Waves.time = 0.0
	Game.mode = &"learn"
	Game.pending_lesson = &"T1"
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	parent.add_child(world)
	boat = world.call("boat")
	lesson_runner = world.get("lesson_runner") as LessonRunner
	lesson_runner.start_exercise()
	pilot = T1Pilot.new(boat.physics, stall)


func tick(_t: float) -> void:
	if lesson_runner.phase == LessonRunner.Phase.FINISHED:
		T1Pilot.release()
		if not has_mark("failed") and not lesson_runner.passed:
			mark("failed")
		Clock.paused = true  # the World stays still; only the scenario's time moves on
		Clock.sim_time += DT
		return
	pilot.tick(lesson_runner.time_used())
	if lesson_runner.checker.done_count() >= 1 and not has_mark("step1"):
		mark("step1")
