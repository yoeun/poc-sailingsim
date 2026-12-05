class_name TimeConfig
extends Resource
## Time tuning: day rates, passage speeds, weather step and start time.

@export var cruise_day_rate: float = 12.0  # game seconds per real second in Cruise
@export var learn_day_rate: float = 1.0  # game seconds per real second in Learn
@export var passage_speeds: Array[int] = [2, 4, 8, 16]
@export var passage_allowed: bool = true
@export var passage_stop_shoal_m: float = 300.0
@export var weather_step_game_h: float = 3.0
@export var skip_targets: Array[StringName] = [&"sunrise", &"midday", &"sunset", &"nightfall"]
@export var start_time_game_h: float = 8.0
@export var start_day_of_year: int = 60  # 1 March
@export var moon_phase_day1: float = 0.25  # first quarter
