class_name SwellConfig
extends Resource
## Issue #118: the numbers of the long waves (Swell) and of drawing them. Each weather kind's own wave
## height and period are in data/weather/*.tres (WeatherKind.sea_height_m, sea_period_s).

@export_group("The two long waves")
@export var main_share: float = 0.74  # of the long waves' amplitude; the rest is the second wave
@export var second_turn_deg: float = 22.5  # the second wave runs this much off the main one
@export var second_period: float = 0.8  # x the main wave's period

@export_group("Changing weather (game hours)")
@export var lead_h: float = 6.0  # a planned sea starts to build this long before it is due
@export var rise_tau_h: float = 1.5
@export var fall_tau_h: float = 6.0
@export var dir_fade_h: float = 1.0  # a new direction fades in over this

@export_group("Shallow water")
## The long waves' amplitude sum is at most depth_share x the depth, and the long waves and the
## weather's own wind waves together at most trough_share x the depth (a trough leaves the rest).
@export var depth_share: float = 0.35
@export var trough_share: float = 0.4

@export_group("Drawing")
## Square rings round the near grid: cell size and the half side they reach (m).
@export var ring_cells_m: PackedFloat32Array = PackedFloat32Array([12.0, 24.0, 60.0, 120.0])
@export var ring_reach_m: PackedFloat32Array = PackedFloat32Array([600.0, 1200.0, 3000.0, 6000.0])
@export var wind_fade_m: float = 50.0  # the wind waves fade out over the near grid's last metres
@export var flat_from_m: float = 5000.0  # every long wave fades to flat from here to the last ring
@export var cells_per_wave: float = 3.0  # a wave needs at least this many cells per wavelength
## Crests this much lighter and troughs darker, in full at tint_m above or below the still sea.
@export var tint: float = 0.4
@export var tint_m: float = 10.0

@export_group("Things that ride it")
@export var ride_far_m: float = 300.0  # farther than this from the camera: Waves.swell_height
@export var buoy_range_m: float = 1500.0  # buoys farther than this lie at the tide level
@export var ride_every: int = 3  # frames between updates of far things

@export_group("Chase camera")
@export var camera_clear_m: float = 1.0  # the sight line to the boat clears the crests by this
@export var camera_aim_m: float = 2.0  # ... ending this high above the water at the boat
@export var camera_ease_s: float = 0.6  # the camera comes down again with this time constant

@export_group("Forecast")
@export var alert_height_m: float = 8.0  # a sea this high gets its own alert line
