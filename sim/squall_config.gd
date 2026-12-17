class_name SquallConfig
extends Resource
## Squall tuning (#49). Change data/squall_config.tres, not formulas.

## Game minutes between squalls (uniform) in Rain, and in Stormy and Hurricane.
## #16: doubled for day rate 24, so squalls come as often in real time as at 12: 5-10 real
## minutes in Rain, 2.5-5 in Stormy.
@export var rain_interval_game_min: Vector2 = Vector2(120, 240)
@export var stormy_interval_game_min: Vector2 = Vector2(60, 120)
@export var diameter_m: Vector2 = Vector2(400, 1200)
@export var speed_factor: float = 0.8  # x wind speed, moving with the wind
@export var wind_boost: Vector2 = Vector2(0.4, 0.8)  # +40-80% inside
@export var veer_deg: Vector2 = Vector2(20, 40)  # at the leading edge, clockwise
@export var front_width_m: float = 150.0  # leading-edge band where the speed jump happens
@export var spawn_distance_m: Vector2 = Vector2(2500, 4000)  # upwind of the boat
@export var spawn_across_m: float = 1000.0  # +- across the wind
@export var despawn_downwind_m: float = 4000.0  # a cell ends this far downwind of the boat
@export var warn_distance_m: float = 1500.0
@export var warn_half_angle_deg: float = 45.0
@export var reef_distance_m: float = 1000.0  # auto-sail reefs for a cell this close and ahead
@export var skip_stop_m: float = 3000.0  # a skip stops when a squall is this close
@export var gust_lookahead_s: float = 10.0
@export var gust_warn_ratio: float = 1.15  # pill shows when the coming wind >= 1.15 x now
@export var gust_hide_ratio: float = 1.10  # and hides again under 1.10
