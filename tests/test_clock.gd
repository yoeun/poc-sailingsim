extends GutTest

const STEP: float = 1.0 / 60.0

var _rate: float = 24.0  # the loaded cruise_day_rate (#16), restored after each test


func before_all() -> void:
	_rate = Clock.config.cruise_day_rate


func before_each() -> void:
	Clock.paused = false
	Clock.sim_time = 0.0
	Clock.game_time = 0.0
	Clock.passage_factor = 1
	Clock.set_mode(&"cruise")


func after_each() -> void:
	Clock.config.cruise_day_rate = _rate
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.warp_factor = 1
	Clock.set_mode(&"cruise")
	Clock.sim_time = 0.0
	Clock.game_time = 0.0


func _run_seconds(seconds: int) -> void:
	for i: int in range(seconds * 60):
		Clock.advance(STEP)


func test_game_time_runs_at_the_mode_day_rate() -> void:
	var default_rate: float = Clock.config.cruise_day_rate
	# [case, mode, cruise day rate (0: the default), game seconds after 60 s]
	for c: Array in [
		["cruise, default day rate 24 (#16)", &"cruise", 0.0, 1440.0],
		["learn", &"learn", 0.0, 60.0],
		["config rate 12", &"cruise", 12.0, 720.0],
	]:
		Clock.sim_time = 0.0
		Clock.game_time = 0.0
		Clock.config.cruise_day_rate = c[2] if c[2] > 0.0 else default_rate
		Clock.set_mode(c[1])
		_run_seconds(60)
		assert_almost_eq(Clock.sim_time, 60.0, 1e-6, "%s: sim time" % c[0])
		assert_almost_eq(Clock.game_time, c[3], 1e-4, "%s: game time" % c[0])
	Clock.config.cruise_day_rate = default_rate
	Clock.set_mode(&"cruise")


func test_paused_stops_both_clocks() -> void:
	Clock.paused = true
	_run_seconds(60)
	assert_eq(Clock.sim_time, 0.0)
	assert_eq(Clock.game_time, 0.0)


## Issue #80: advance no longer multiplies by passage_factor; World.sim_step repeats its inner
## step instead (tests/test_passage.gd checks ×16 through the World).
func test_passage_factor_not_in_advance() -> void:
	Clock.passage_factor = 16
	_run_seconds(1)
	assert_almost_eq(Clock.game_time, 24.0, 1e-4)  # day rate 24 (#16)


func test_day_and_time_of_day() -> void:
	Clock.game_time = 86400.0 * 2.0 + 3600.0 * 18.5
	assert_eq(Clock.day(), 3)
	assert_almost_eq(Clock.time_of_day(), 18.5, 1e-9)


func test_day_changed_emitted_once() -> void:
	watch_signals(Clock)
	Clock.game_time = 86400.0 - 30.0
	_run_seconds(10)
	assert_signal_emit_count(Clock, "day_changed", 1)
	assert_signal_emitted_with_parameters(Clock, "day_changed", [2])


func test_dict_round_trip() -> void:
	Clock.sim_time = 1234.5678
	Clock.game_time = 98765.4321
	var d: Dictionary = Clock.to_dict()
	Clock.sim_time = 0.0
	Clock.game_time = 0.0
	Clock.from_dict(d)
	assert_eq(Clock.sim_time, 1234.5678)
	assert_eq(Clock.game_time, 98765.4321)


func test_sunrise_to_sunrise_real_seconds() -> void:
	assert_almost_eq(86400.0 / Clock.day_rate, 3600.0, 1e-9, "a game day is 1 real hour (#16)")
	Clock.set_start(60, 6.0)
	var start_day: int = Clock.day()
	Clock.advance(3600.0)
	assert_eq(Clock.day(), start_day + 1)
	assert_almost_eq(Clock.time_of_day(), 6.0, 1e-9)


## Issue #16: steps_per_frame is the passage factor while a passage runs, else the warp factor;
## the day rate is saved and a save without one reads as 12.
func test_steps_per_frame_and_saved_day_rate() -> void:
	assert_eq(Clock.steps_per_frame(), 1)
	Clock.warp_factor = 4
	assert_eq(Clock.steps_per_frame(), 4)
	Clock.passage_factor = 8
	assert_eq(Clock.steps_per_frame(), 8, "a passage wins")
	Clock.passage_factor = 1
	assert_eq(Clock.to_dict()["day_rate"], 24.0)
	assert_false(Clock.to_dict().has("warp_factor"), "warp is never saved")
	Clock.from_dict({"sim_time": 1.0, "game_time": 2.0})
	assert_eq(Clock.saved_day_rate, 12.0)
	Clock.from_dict(Clock.to_dict())
	assert_eq(Clock.saved_day_rate, 24.0)
