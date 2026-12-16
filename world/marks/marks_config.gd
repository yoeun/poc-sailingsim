class_name MarksConfig
extends Resource
## Tuning of the navigation marks and their lights (#91): data/marks_config.tres.

## Light ranges (nautical miles): the glow keeps at least min_px on screen out to its range
## and fades out over its last fade_share.
@export var buoy_range_nm: float = 3.0
@export var breakwater_range_nm: float = 4.0
@export var lighthouse_range_nm: float = 12.0
@export var fade_share: float = 0.25
@export var min_px: float = 4.0
@export var lighthouse_min_px: float = 8.0
@export var energy: float = 2.0
## Lamp sizes (m): the emissive lens and the glow sprite's diameter up close.
@export var buoy_lens_m: float = 0.25
@export var lighthouse_lens_m: float = 0.6
@export var buoy_glow_m: float = 1.0
@export var lighthouse_glow_m: float = 2.5
## The lighthouse's real light for its tower (the only OmniLight3D of the marks).
@export var omni_range_m: float = 40.0
@export var omni_energy: float = 1.5
## Lamps light when the sun is below this elevation (deg), or by day in Stormy or worse.
@export var lit_below_sun_deg: float = 0.0
## "Reduced flashes" (accessibility, #77): flashes fade in and out over this.
@export var reduced_fade_s: float = 0.2
## Floating marks: heave and tilt follow the waves through a low-pass of this period.
@export var heave_period_s: float = 0.8
@export var max_tilt_deg: float = 20.0
## Floating marks farther than this from the camera lie at the tide level without bobbing: the near
## ocean grid ends there and the sea beyond is drawn flat (#117).
@export var bob_range_m: float = 300.0
## ... and beyond this they bob at a third of the frame rate, in turns.
@export var bob_full_rate_m: float = 120.0
## Mark meshes draw to these distances (m).
@export var buoy_draw_m: float = 2500.0
@export var lighthouse_draw_m: float = 9000.0
