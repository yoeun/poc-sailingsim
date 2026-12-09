extends QualityScript
## lesson_c12_fog (ticket 64): lesson C12's fog part in a real Learn World with its HUD lesson
## card, seen from the helm at night. The lesson is started, then moved on to part 3 (the day and
## night encounters ticked, 21:15, fog at full density, a 6 kn wind, the fog-signal timing on)
## so the still does not wait twenty minutes. The boat sails at about 3 kn on starboard tack with
## the jib rolled away; she sounds one prolonged and two short, then the fog encounter spawns (a
## motorboat coming head-on at 5 kn) and she starts to give way. Marker: fog (the other boat
## under STILL_M away, its lights showing through the fog). Progress goes to a scratch file.

const PROGRESS := "user://quality/learn_c12.json"
const COURSE_DEG: float = 300.0
const GIVE_WAY_DEG: float = 25.0
const STILL_M: float = 380.0
const HORN_T: float = 3.0
const NIGHT_H: float = 21.25

var lesson_runner: LessonRunner
var checker: SkillChecker
var _horned: bool = false


func setup(parent: Node) -> void:
	DirAccess.make_dir_recursive_absolute(PROGRESS.get_base_dir())
	DirAccess.remove_absolute(PROGRESS)
	LearnProgress.path = PROGRESS
	LearnProgress.load_file()
	InputRouter.reset()
	Clock.paused = false
	Waves.time = 0.0
	Game.mode = &"learn"
	Game.pending_lesson = &"C12"
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	parent.add_child(world)
	boat = world.call("boat")
	lesson_runner = world.get("lesson_runner") as LessonRunner
	lesson_runner.start_exercise()
	checker = lesson_runner.checker
	for i: int in 9:  # the day and night parts: done
		checker.steps[i]["done"] = true
	checker.set(&"index", 6)
	checker.set(&"_started", true)
	checker.set(&"gap_t", 60.0)
	var now_h: float = fposmod(Clock.game_time / 3600.0, 24.0)
	Clock.skip_game_seconds((NIGHT_H - now_h) * 3600.0)
	var p: BoatPhysics = boat.physics
	p.heading = deg_to_rad(COURSE_DEG)
	p.u = 3.0 * KN
	boat.controls.cmd_furl_tap()
	boat.snap_visual()
	checker.call(&"_start_fog")
	(world.get("fog") as FogOverlay).set_active(true, true)
	set_wind(6.0, 75.0, 0.3)
	checker.step_changed.emit(8)
	target_heading = deg_to_rad(COURSE_DEG)
	helm_on = true
	jib_aoa_deg = NAN


func tick(t: float) -> void:
	InputRouter.hide_help()
	if t >= HORN_T and not _horned:
		_horned = true
		InputRouter.command.emit(&"command_12")
		InputRouter.command.emit(&"command_3")  # one prolonged, two short: sailing in fog
	var j: EncounterJudge = checker.get(&"judge") as EncounterJudge
	if j != null and j.other != null and is_instance_valid(j.other):
		target_heading = deg_to_rad(COURSE_DEG + GIVE_WAY_DEG)
		if j.distance(boat.physics) < STILL_M and not has_mark("fog"):
			mark("fog")
	if lesson_runner.phase == LessonRunner.Phase.FINISHED and not has_mark("finished"):
		mark("finished")
	drive()
