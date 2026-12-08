class_name HeavyWeatherConfig
extends Resource
## Heavy weather warnings (ticket 41, HeavyWeather). Change data/heavy_weather_config.tres, not
## formulas.

@export var overpowered_heel_deg: float = 30.0  # heel over this ...
@export var overpowered_s: float = 5.0  # ... this long: "Overpowered: ease the main or reef"
@export var overpowered_repeat_s: float = 30.0  # that warning at most this often
@export var knockdown_risk_heel_deg: float = 40.0  # heel over this: "Knockdown risk!" (alarm)
