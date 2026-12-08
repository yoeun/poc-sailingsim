extends GutTest
## Ticket 57: input recordings. A scripted 60 s session (steering, sheets, a reef command) is
## recorded and played back into a fresh World: same final position and heading. The committed T1
## recordings pass and fail through LessonHarness.

const DT: float = 1.0 / 60.0
const PATH := "user://test_learn/rec_session.json"

var _h: LessonHarness


func before_each() -> void:
	_h = LessonHarness.new(self)


func after_each() -> void:
	T1Pilot.release()
	for a: StringName in [&"main_trim", &"jib_ease"]:
		Input.action_release(a)
	InputRouter.recorder = null
	InputRouter.playback = null
	_h.free_world()
	Game.mode = &"cruise"
	Game.pending_lesson = &""
	Clock.set_mode(&"cruise")
	InputRouter.reset()


## Steering by the pilot, the main trimmed for 5 s, the jib eased for 3 s, a reef at 40 s.
func _script(t: float, pilot: T1Pilot) -> void:
	pilot.tick(t)
	if t >= 10.0 and t < 15.0:
		Input.action_press(&"main_trim", 0.7)
	else:
		Input.action_release(&"main_trim")
	if t >= 20.0 and t < 23.0:
		Input.action_press(&"jib_ease")
	else:
		Input.action_release(&"jib_ease")


func test_record_and_play_back() -> void:
	_h.build(&"T1")
	var boat: PlayerBoat = _h.world.call(&"boat")
	var pilot := T1Pilot.new(boat.physics)
	pilot.tack_at_s = 1000.0  # no tack: the lesson keeps running for the whole minute
	var rec := InputRecording.new()
	rec.lesson_id = &"T1"
	InputRouter.recorder = rec
	var reefed: bool = false
	for i: int in 60 * 60:
		var t: float = float(i) * DT
		_script(t, pilot)
		if t >= 40.0 and not reefed:
			reefed = true
			InputRouter.command.emit(&"reef_in")
		_h.sim.run_for(DT)
	InputRouter.recorder = null
	T1Pilot.release()
	var pos: Vector2 = boat.physics.pos
	var hdg: float = boat.physics.heading
	assert_eq(boat.controls.reef_target(), 1, "the reef command took")
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING, "still running")
	rec.save(PATH)
	assert_gt(rec.frames.size(), 10)
	_h.build(&"T1")
	var boat2: PlayerBoat = _h.world.call(&"boat")
	InputRouter.playback = InputRecording.load_from(PATH)
	_h.sim.run_for(60.0)
	InputRouter.playback = null
	assert_lt(boat2.physics.pos.distance_to(pos), 0.01, "within 1 cm")
	assert_lt(
		absf(rad_to_deg(angle_difference(boat2.physics.heading, hdg))), 0.01, "within 0.01 deg"
	)
	assert_eq(boat2.controls.reef_target(), 1, "the recorded command was played")


func test_playback_ignores_live_input() -> void:
	var rec := InputRecording.new()
	rec.frames = [{"i": 0, "v": {"steer": 0.5}}]
	rec.ticks = 10
	InputRouter.playback = rec
	Input.action_press(&"steer_left", 1.0)
	InputRouter.playback_tick()
	assert_eq(InputRouter.steer(), 0.5, "the recorded value")
	InputRouter.playback_tick()
	assert_eq(InputRouter.steer(), 0.5, "held between changes")
	Input.action_release(&"steer_left")


func test_t1_recordings() -> void:
	var r: Dictionary = _h.run(&"T1", "res://tests/recordings/T1_pass.json", 200.0)
	assert_true(bool(r["passed"]), "T1_pass passes: %s" % r)
	assert_eq(int(r["steps_done"]), 2)
	r = _h.run(&"T1", "res://tests/recordings/T1_fail_speed.json", 200.0)
	assert_false(bool(r["passed"]))
	assert_eq(r["reason"], "Lost all speed in the tack")
