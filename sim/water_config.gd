class_name WaterConfig
extends Resource
## Water tuning: Gerstner components, sea state response to wind, and tuning knobs.

@export var steepness: float = 0.55
@export var ref_wind_mps: float = 7.0  # sea_scale 1.0 at this 10 m wind
@export var wind_exponent: float = 2.0  # sea_scale target = (tws / ref_wind) ^ wind_exponent
@export var sea_scale_min: float = 0.15
@export var sea_scale_max: float = 7.0
@export var amp_scale: float = 0.67  # tuning knob, range 0.4-1.2
@export var wavelength_scale: float = 0.8  # tuning knob, range 0.6-1.2
@export var sea_scale_tau_s: float = 120.0  # time constant toward the target
@export var sea_dir_turn_rate: float = deg_to_rad(2.0)  # rad/s
## Components relative to sea_dir: x = angle (rad), y = amplitude (m), z = wavelength (m).
@export var components: Array[Vector3] = [
	Vector3(0.0, 0.35, 34.0),
	Vector3(0.5, 0.20, 19.0),
	Vector3(-0.6, 0.12, 11.0),
	Vector3(1.1, 0.07, 9.0),
]
