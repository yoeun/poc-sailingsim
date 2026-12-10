extends GutTest
## Ticket 57: SkillChecker steps (in order, any order), pass and fail, had_command windows,
## WindowTimer and LearnMath.

const DT: float = 1.0 / 60.0

var _results: Array = []


func _make(any: bool, n: int = 3) -> SkillChecker:
	var c := SkillChecker.new()
	c.any_order = any
	for i: int in n:
		c.add_step("STEP_%d" % i)
	_results.clear()
	c.finished.connect(func(r: SkillChecker.Result) -> void: _results.append(r))
	return c


func test_steps_in_order() -> void:
	var c := _make(false)
	assert_eq(c.current_step(), 0)
	c.complete_step(1)
	assert_false(bool(c.steps[1]["done"]), "a later step waits")
	c.complete_step(0)
	c.complete_step(1)
	assert_eq(c.current_step(), 2)
	assert_eq(c.result, SkillChecker.Result.RUNNING)
	c.complete_step(2)
	assert_eq(c.result, SkillChecker.Result.PASSED)
	assert_eq(_results, [SkillChecker.Result.PASSED])


func test_any_order() -> void:
	var c := _make(true)
	assert_eq(c.current_step(), -1)
	c.complete_step(2)
	c.complete_step(0)
	assert_eq(c.done_count(), 2)
	c.complete_step(1)
	assert_eq(c.result, SkillChecker.Result.PASSED)


func test_pass_fires_once_and_fail_after_pass_ignored() -> void:
	var c := _make(false, 1)
	c.complete_step(0)
	c.pass_now()
	c.fail_now("LEARN_FAIL_TIME")
	assert_eq(_results, [SkillChecker.Result.PASSED], "finished(PASSED) once")
	assert_eq(c.result, SkillChecker.Result.PASSED)
	assert_eq(c.fail_reason, "")


func test_had_command_window() -> void:
	var c := _make(false)
	c.on_event(&"command", {"id": &"ready_about"})
	var t: float = 0.0
	while t < 9.9 - 1e-9:
		c.tick(null, 0.1)
		t += 0.1
	assert_true(c.had_command(&"ready_about", 10.0), "9.9 s after")
	c.tick(null, 0.2)
	assert_false(c.had_command(&"ready_about", 10.0), "10.1 s after")
	assert_false(c.had_command(&"helms_a_lee", 10.0))
	c.mode = &"logbook"
	assert_true(c.had_command(&"helms_a_lee", 10.0), "always true in logbook mode")


func test_window_timer() -> void:
	var w := WindowTimer.new(30.0, 0.8)
	for i: int in 24 * 60:
		w.feed(true, DT)
	for i: int in 6 * 60:
		w.feed(false, DT)
	assert_true(w.done(), "30 s with 24 s ok")
	var w2 := WindowTimer.new(30.0, 0.8)
	for i: int in 6 * 60 + 6:
		w2.feed(false, DT)
	for i: int in 24 * 60 - 6:
		w2.feed(true, DT)
	assert_false(w2.done(), "not with 23.9 s")
	var w3 := WindowTimer.new(20.0, 1.0)
	for i: int in 19 * 60:
		w3.feed(true, DT)
	w3.feed(false, DT)
	for i: int in 19 * 60:
		w3.feed(true, DT)
	assert_false(w3.done(), "a slip restarts a 100% window")
	for i: int in 61:
		w3.feed(true, DT)
	assert_true(w3.done())
	w3.reset()
	assert_false(w3.done())


func test_learn_math() -> void:
	assert_eq(LearnMath.point_of_sail(30.0), &"no_go")
	assert_eq(LearnMath.point_of_sail(-45.0), &"close_hauled")
	assert_eq(LearnMath.point_of_sail(60.0), &"close_reach")
	assert_eq(LearnMath.point_of_sail(90.0), &"beam_reach")
	assert_eq(LearnMath.point_of_sail(-120.0), &"broad_reach")
	assert_eq(LearnMath.point_of_sail(170.0), &"run")
	var p := BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	p.heading = PI * 0.5
	p.pos = Vector2(10.0, 0.0)
	assert_almost_eq(LearnMath.bow_point(p).x, 14.6, 1e-5)
	p.stw = 0.2
	p.twa = deg_to_rad(20.0)
	assert_true(LearnMath.in_irons(p))
	p.twa = deg_to_rad(40.0)
	assert_false(LearnMath.in_irons(p))
	p.main_aoa = deg_to_rad(18.0)
	assert_true(LearnMath.trim_ok(p, &"main"))
	p.main_aoa = deg_to_rad(21.0)
	assert_false(LearnMath.trim_ok(p, &"main"))
	p.jib_furl = 0.0
	assert_true(LearnMath.trim_ok(p, &"jib"), "a furled jib counts as ok")
