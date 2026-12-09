extends QualityScript
## lesson_k3_tack (ticket 64): lesson K3 Tacking and jibing in a Learn World with its real HUD
## lesson card, started at once (no brief), played by the K3 bot (tests/lesson_bots/k3_bot.gd)
## through InputRouter.playback. Marker tack3: the third tack's "Hard alee", with two tacks ticked
## (checklist 2 of 8); the still comes a moment later, mid-tack. Progress goes to a scratch file.

const PROGRESS := "user://quality/learn_k3.json"

var lesson_runner: LessonRunner
var bot: LessonBot


func setup(parent: Node) -> void:
	DirAccess.make_dir_recursive_absolute(PROGRESS.get_base_dir())
	DirAccess.remove_absolute(PROGRESS)
	LearnProgress.path = PROGRESS
	LearnProgress.load_file()
	InputRouter.reset()
	Clock.paused = false
	Waves.time = 0.0
	Game.mode = &"learn"
	Game.pending_lesson = &"K3"
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	parent.add_child(world)
	boat = world.call("boat")
	lesson_runner = world.get("lesson_runner") as LessonRunner
	lesson_runner.start_exercise()
	bot = LessonBotRun.make_bot(&"K3", &"")
	bot.bind(world)
	var script := InputScript.new(&"K3", bot.step)
	script.world = world
	InputRouter.playback = script


func tick(_t: float) -> void:
	if lesson_runner.phase == LessonRunner.Phase.FINISHED:
		InputRouter.playback = null
		return
	if bot.steps_done() == 2 and bot.phase == 2 and not has_mark("tack3"):
		mark("tack3")
