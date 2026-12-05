class_name WindConfig
extends Resource
## Wind tuning: noise layer amplitudes and frequencies, ramp time, sail height.

@export var shift_amp_deg: float = 12.0  # persistent shift
@export var shift_freq_hz: float = 0.004
@export var osc_amp_deg: float = 5.0  # oscillation
@export var osc_freq_hz: float = 0.05
@export var swell_amp: float = 0.15  # speed swell, fraction
@export var swell_freq_hz: float = 0.006
@export var gust_amp: float = 0.35  # gusts, fraction, positive half only
@export var gust_freq_hz: float = 0.07  # tuning knob 0.02-0.10
@export var ramp_time_s: float = 90.0  # real seconds to move to a new target
@export var sail_height_m: float = 6.0
