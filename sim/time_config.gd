class_name TimeConfig
extends Resource
## Time tuning: day rates, passage and warp speeds, weather step and start time.

@export var cruise_day_rate: float = 24.0  # game seconds per real second in Cruise (#16: was 12)
@export var learn_day_rate: float = 1.0  # game seconds per real second in Learn
@export var passage_speeds: Array[int] = [2, 4, 8, 16]
@export var passage_allowed: bool = true
@export var passage_stop_shoal_m: float = 300.0
## Time warp (#16).
@export var warp_allowed: bool = true
@export var warp_speeds: Array[int] = [1, 2, 4]  # the 3D view
@export var warp_chart_speeds: Array[int] = [8, 16]  # only while the full chart is open
@export var warp_traffic_m: float = 926.0  # an AI boat this close drops warp (0.5 nm) ...
@export var warp_traffic_cpa_m: float = 300.0  # ... if under this, or its CPA is (no parallel boats)
@export var warp_shoal_depth_m: float = 5.0  # the corridor ahead (passage's SHOAL_DEPTH_M)
@export var warp_drop_flash_s: float = 1.0  # the chip shows amber "×1" this long after a drop
@export var warp_hidden_3d_from: int = 8  # at this factor and above the 3D view is off
## Ground boost (#135): in the player's Cruise game the boat covers this many times the ground
## (GroundBoost), fading to 1.0 over ground_boost_fade_m toward docks, basins and moorings.
@export var ground_boost: float = 2.0
@export var ground_boost_fade_m: float = 150.0
@export var weather_step_game_h: float = 3.0
@export var skip_targets: Array[StringName] = [&"sunrise", &"midday", &"sunset", &"nightfall"]
@export var start_time_game_h: float = 8.0
@export var start_day_of_year: int = 60  # 1 March
@export var moon_phase_day1: float = 0.25  # first quarter
