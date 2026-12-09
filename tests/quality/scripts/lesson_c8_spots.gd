extends QualityScript
## lesson_c8_spots (ticket 64): lesson C8 (Anchoring) in its Learn World with the real HUD and
## lesson card, the boat under power 180 m downwind of spot 1 (engine running, jib rolled away),
## played by the C8 test bot (tests/lesson_bots/c8_bot.gd) through InputRouter.playback; marker
## "spots" when the bow is 45 m from spot 1, with the three numbered spot floats ahead. Progress
## goes to a scratch file, never the player's learn.json.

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
	Game.pending_lesson = &"C8"
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	parent.add_child(world)
	boat = world.call("boat")
	lesson_runner = world.get("lesson_runner") as LessonRunner
	lesson_runner.start_exercise()
	var spots: Array = lesson_runner.checker.params.get("spots", [])
	var spot: Vector2 = spots[0]
	var from: float = Wind.main.base_from
	var p: BoatPhysics = boat.physics
	p.pos = spot - Vector2(sin(from), -cos(from)) * 180.0
	p.heading = from
	p.u = 1.5
	boat.motor.from_dict({"state": Motor.State.RUNNING, "step_index": 3, "throttle": 0.33})
	boat.controls.from_dict({"jib_furl": 0.0, "furl_target": 0.0, "main_sheet": 0.0})
	boat.snap_visual()
	bot = LessonBotRun.make_bot(&"C8", &"")
	bot.bind(world)
	bot.phase = 1
	var script := InputScript.new(&"C8", bot.step)
	script.world = world
	InputRouter.playback = script


func tick(_t: float) -> void:
	var spots: Array = lesson_runner.checker.params.get("spots", [])
	var d: float = boat.anchor.bow().distance_to(spots[0] as Vector2)
	if d < 45.0 and not has_mark("spots"):
		mark("spots")
	if lesson_runner.phase == LessonRunner.Phase.FINISHED:
		finish()


func result() -> Dictionary:
	return {"steps_done": lesson_runner.checker.done_count()}
