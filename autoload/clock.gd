extends Node
## The two game clocks. sim_time = real seconds of play, game_time = game seconds since day 1 00:00.

signal day_changed(day: int)

const CONFIG_PATH := "res://data/time_config.tres"
## Issue #16: never saved or restored by a save's exact copy: the day rate comes from the config
## (an old save made at 12 loads at today's rate; Economy rescales its windows), the factors
## always start at 1.
const EXACT_SKIP: Array[String] = ["day_rate", "saved_day_rate", "warp_factor", "passage_factor"]

var config: TimeConfig
var sim_time: float = 0.0
var game_time: float = 0.0
var day_rate: float = 24.0  # #16: was 12
## The day rate a loaded save was made at (#16; a save without one was made at 12). Economy
## rescales its game-time windows when it differs from day_rate.
var saved_day_rate: float = 24.0
## Passage mode (#80): World.sim_step runs its inner step this many times a frame; advance
## itself never multiplies by it.
var passage_factor: int = 1
## Time warp (#16): 1, 2, 4 in the 3D view; 8, 16 with the full chart open. Never saved.
var warp_factor: int = 1
var paused: bool = false
## True once a caller chose the time (set_start: scenarios, the main menu (#76), lessons (#82);
## from_dict: a loaded save (#57)). A World launched as the game applies
## TimeConfig.start_time_game_h only while this is false (#104).
var start_set: bool = false


## The config loads in _init, not _ready: the main scene's _enter_tree (World, #104) runs
## before the autoloads' _ready.
func _init() -> void:
	config = load(CONFIG_PATH) as TimeConfig
	if config == null:
		config = TimeConfig.new()


func _ready() -> void:
	set_mode(&"cruise")


func set_mode(mode: StringName) -> void:
	if mode == &"learn":
		day_rate = config.learn_day_rate
	else:
		day_rate = config.cruise_day_rate


## One simulation step of dt sim seconds (World's inner step; passage mode repeats the step).
func advance(dt: float) -> void:
	if paused:
		return
	var day_before: int = day()
	sim_time += dt
	game_time += dt * day_rate
	var day_after: int = day()
	if day_after > day_before:
		day_changed.emit(day_after)


## Inner steps per frame (#16): the passage factor while a passage runs, else the warp factor.
func steps_per_frame() -> int:
	if passage_factor > 1:
		return passage_factor
	return maxi(1, warp_factor)


func time_of_day() -> float:
	return fmod(game_time / 3600.0, 24.0)


func day() -> int:
	return int(game_time / 86400.0) + 1


func set_start(_day_of_year_unused: int, hour: float) -> void:
	game_time = hour * 3600.0
	sim_time = 0.0
	saved_day_rate = day_rate
	start_set = true


## Skip time (#46): game time moves on, sim time does not; day_changed fires per day.
func skip_game_seconds(s: float) -> void:
	var day_before: int = day()
	game_time += s
	for d: int in range(day_before + 1, day() + 1):
		day_changed.emit(d)


func to_dict() -> Dictionary:
	return {"sim_time": sim_time, "game_time": game_time, "day_rate": day_rate}


func from_dict(d: Dictionary) -> void:
	sim_time = float(d.get("sim_time", 0.0))
	game_time = float(d.get("game_time", 0.0))
	saved_day_rate = float(d.get("day_rate", 12.0))
	start_set = true
