extends QualityScript
## lesson_c14_slip (ticket 64): lesson C14 Returning to the slip in its Learn World with the real
## HUD and lesson card, played by its test bot (tests/lesson_bots/c14_bot.gd through
## InputRouter.playback). Marker "entering" when the bow is in the slip (the bot's creep along
## the centreline, 5 m before the marker). Progress goes to a scratch file.

const PROGRESS := "user://quality/learn.json"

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
	Game.pending_lesson = &"C14"
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	parent.add_child(world)
	boat = world.call("boat")
	lesson_runner = world.get("lesson_runner") as LessonRunner
	lesson_runner.start_exercise()
	bot = LessonBotRun.make_bot(&"C14", &"")
	bot.bind(world)
	var script := InputScript.new(&"C14", bot.step)
	script.world = world
	InputRouter.playback = script


func tick(_t: float) -> void:
	if lesson_runner.phase == LessonRunner.Phase.FINISHED:
		InputRouter.playback = null
		Clock.paused = true
		Clock.sim_time += 1.0 / 60.0
		return
	if int(bot.mem.get("dock_stage", 0)) == 3 and float(bot.mem.get("s", -99.0)) > -5.0:
		if not has_mark("entering"):
			mark("entering")
