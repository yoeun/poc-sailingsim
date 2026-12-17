extends GutTest


func after_each() -> void:
	Game.set_seed("1234")


func test_defaults_from_tres() -> void:
	var c: TimeConfig = load("res://data/time_config.tres") as TimeConfig
	assert_not_null(c)
	assert_eq(c.cruise_day_rate, 24.0, "#16: a game day is 1 real hour")
	assert_eq(c.learn_day_rate, 1.0)
	assert_eq(c.passage_speeds, [2, 4, 8, 16] as Array[int])
	assert_eq(c.passage_allowed, true)
	assert_eq(c.passage_stop_shoal_m, 300.0)
	assert_eq(c.weather_step_game_h, 3.0)
	assert_eq(c.skip_targets, [&"sunrise", &"midday", &"sunset", &"nightfall"] as Array[StringName])
	assert_eq(c.start_time_game_h, 8.0)
	assert_eq(c.start_day_of_year, 60)
	assert_eq(c.moon_phase_day1, 0.25)
	assert_true(c.warp_allowed)
	assert_eq(c.warp_speeds, [1, 2, 4] as Array[int])
	assert_eq(c.warp_chart_speeds, [8, 16] as Array[int])
	assert_eq(c.warp_traffic_m, 926.0)
	assert_eq(c.warp_shoal_depth_m, 5.0)
	assert_eq(c.warp_drop_flash_s, 1.0)
	assert_eq(c.warp_hidden_3d_from, 8)


func test_set_seed_digits_and_text() -> void:
	Game.set_seed("1234")
	assert_eq(Game.seed, 1234, "digits: the number")
	Game.set_seed("abc")
	assert_eq(Game.seed, hash("abc"), "text: its hash")
	Game.set_seed("trade winds")
	assert_eq(Game.seed, hash("trade winds"), "text with a space: its hash")
