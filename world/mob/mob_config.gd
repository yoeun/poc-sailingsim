class_name MobConfig
extends Resource
## Crew-overboard practice tunables (ticket 35): the dummy's drop, drift and look, and the Cruise
## practice's timing. Change data/mob_config.tres, not the code. The K7 rule's numbers are
## MobChecker constants (spec section 25).

## Drop: this far behind the transom (the transom is transom_m aft of the CoG), with the boat's
## velocity times drop_velocity_factor, which eases to the drift over velocity_ease_s.
@export var transom_m: float = 4.85
@export var drop_behind_m: float = 0.5
@export var drop_velocity_factor: float = 0.3
@export var velocity_ease_s: float = 4.0
## Drift: the surface current plus this share of the 10 m wind speed, downwind (leeway).
@export var leeway_share: float = 0.03
## Bob: a slow extra heave and roll on top of the wave height and slope.
@export var bob_amp_m: float = 0.04
@export var bob_period_s: float = 2.6
@export var bob_roll_deg: float = 6.0
## Look: the horseshoe ring's outer diameter, the dan buoy pole's height and its flag.
@export var ring_d_m: float = 0.7
@export var pole_h_m: float = 2.0
@export var flag_size_m: Vector2 = Vector2(0.45, 0.32)
## The strobe on the pole top: one white flash every flash_period_s, on for flash_on_s, while the
## sun is below flash_sun_deg. Its glow and the flag marker keep min_px on screen out to 1 nm.
@export var flash_period_s: float = 2.0
@export var flash_on_s: float = 0.35
@export var flash_sun_deg: float = 0.0
@export var light_glow_m: float = 0.35
@export var light_energy: float = 2.0
@export var min_px: float = 3.0
@export var visible_m: float = 1852.0
## Cruise practice: the dummy drops a random (seeded) time in this range after the menu closes;
## after a fail it stays this long before it disappears.
@export var delay_min_s: float = 5.0
@export var delay_max_s: float = 30.0
@export var fail_linger_s: float = 3.0
