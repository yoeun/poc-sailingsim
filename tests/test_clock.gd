extends GutTest

const STEP: float = 1.0 / 60.0


func before_each() -> void:
	Clock.paused = false
	Clock.sim_time = 0.0
	Clock.game_time = 0.0
	Clock.passage_factor = 1
	Clock.set_mode(&"cruise")


func after_each() -> void:
	Clock.config.cruise_day_rate = 12.0
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_mode(&"cruise")
	Clock.sim_time = 0.0
	Clock.game_time = 0.0


func _run_seconds(seconds: int) -> void:
	for i: int in range(seconds * 60):
		Clock.advance(STEP)


func test_cruise_rate() -> void:
	_run_seconds(60)
	assert_almost_eq(Clock.sim_time, 60.0, 1e-6)
	assert_almost_eq(Clock.game_time, 720.0, 1e-4)


func test_config_rate_change() -> void:
	Clock.config.cruise_day_rate = 24.0
	Clock.set_mode(&"cruise")
	_run_seconds(60)
	assert_almost_eq(Clock.game_time, 1440.0, 1e-4)
	Clock.config.cruise_day_rate = 12.0


func test_learn_rate() -> void:
	Clock.set_mode(&"learn")
	_run_seconds(60)
	assert_almost_eq(Clock.game_time, 60.0, 1e-4)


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
	assert_almost_eq(Clock.sim_time, 1.0, 1e-6)
	assert_almost_eq(Clock.game_time, 12.0, 1e-4)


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
	assert_almost_eq(86400.0 / Clock.day_rate, 7200.0, 1e-9)
	Clock.set_start(60, 6.0)
	var start_day: int = Clock.day()
	Clock.advance(7200.0)
	assert_eq(Clock.day(), start_day + 1)
	assert_almost_eq(Clock.time_of_day(), 6.0, 1e-9)
