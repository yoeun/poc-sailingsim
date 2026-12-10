extends GutTest
## Issue #104: a World started as the game opens at TimeConfig.start_time_game_h (08:00, day 1,
## sun up); a World whose caller already set the clock keeps that time.

const WORLD_SCENE: String = "res://world/world.tscn"

var _clock: Dictionary
var _start_set: bool


func before_each() -> void:
	_clock = Clock.to_dict()
	_start_set = Clock.start_set
	Clock.game_time = 0.0
	Clock.sim_time = 0.0
	Clock.start_set = false


func after_each() -> void:
	Clock.from_dict(_clock)
	Clock.start_set = _start_set


func _add_world(game_start: bool) -> Node:
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", "")
	w.set("force_game_start", game_start)
	add_child_autofree(w)
	return w


func test_fresh_game_start_opens_at_config_hour() -> void:
	assert_eq(Clock.time_of_day(), 0.0, "precondition: the clock starts at midnight")
	_add_world(true)
	assert_almost_eq(Clock.time_of_day(), Clock.config.start_time_game_h, 1e-6)
	assert_eq(Clock.config.start_time_game_h, 8.0)
	assert_eq(Clock.day(), 1)
	assert_gt(SunCalc.elevation_deg(Clock.game_time), 0.0, "the sun is up")


func test_caller_set_start_is_kept() -> void:
	Clock.set_start(0, 3.0)
	_add_world(true)
	assert_almost_eq(Clock.time_of_day(), 3.0, 1e-6)
	assert_eq(Clock.day(), 1)


func test_loaded_clock_is_kept() -> void:
	Clock.from_dict({"sim_time": 0.0, "game_time": 86400.0 + 14.0 * 3600.0})
	_add_world(true)
	assert_almost_eq(Clock.time_of_day(), 14.0, 1e-6)
	assert_eq(Clock.day(), 2)


func test_child_world_is_not_a_game_start() -> void:
	var w: Node = _add_world(false)
	assert_false(w.call("is_game_start"))
	assert_eq(Clock.time_of_day(), 0.0, "a World under a runner or test leaves the clock alone")
