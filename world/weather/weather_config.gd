class_name WeatherConfig
extends Resource
## Weather tuning (ticket 13): the region mix, the prevailing wind and the Markov roll. A loaded
## region's weather_mix and prevailing_from_deg (ticket 54) replace mix and prevailing_from_deg.

@export var mix: Dictionary = {
	&"sunny": 0.35,
	&"partly_cloudy": 0.30,
	&"cloudy": 0.15,
	&"rain": 0.13,
	&"stormy": 0.06,
	&"hurricane": 0.01,
}
@export var prevailing_from_deg: float = 75.0
@export var dir_drift_deg: float = 20.0
@export var p_stay: float = 0.60
## One rung up or down the ladder, weighted so the long run follows the mix (WeatherPlan).
@export var p_step: float = 0.35
@export var p_jump: float = 0.05  # pick by the mix
@export var plan_steps: int = 8  # 8 x 3 game h = 24 game h ahead
@export var no_hurricane_days: int = 3
@export var visual_blend_per_s: float = 0.03  # real seconds
@export var forecast_off_chance: float = 0.10  # ticket 40: a block shows one step off
## Ticket 40, the forecast board: the wind shown as the kind's speed +- this (kn) ...
@export var forecast_spread_kn: float = 2.0
## ... gusts as speed x (1 + this x the kind's gustiness) ...
@export var forecast_gust_factor: float = 0.35
## ... and "squalls likely" from this rung of the ladder on (3 = rain).
@export var forecast_squall_index: int = 3
