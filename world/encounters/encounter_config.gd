class_name EncounterConfig
extends Resource
## Issue #17: tuning of the leg planner (LegPlanner), its encounter kinds (EncounterKinds), the
## bait ball (BaitBall) and the route buoys (RouteMarks): data/encounter_config.tres.

@export var enabled: bool = true
@export var gap_s := Vector2(180.0, 300.0)  # real seconds between encounters (uniform)
@export var first_s := Vector2(60.0, 120.0)  # after the leg's open water starts
@export var retry_s: float = 15.0  # due but nothing eligible: try again this often ...
@export var give_up_s: float = 60.0  # ... this long, then roll a new gap
@export var min_sog_kn: float = 2.0
@export var quiet_m: float = 400.0  # from any dock, anchorage or marina entrance
@export var quiet_channel_m: float = 150.0  # from any lateral mark (37's channels)
@export var quiet_eta_s: float = 120.0  # no new encounter this close to the destination
@export var weights: Dictionary = {
	"dolphins": 3.0, "whale": 1.0, "birds": 3.0, "boat": 2.0, "bait_ball": 1.0
}
## A kind not seen for this many encounters goes first (by weight, if several are overdue), so a
## long sail shows every kind instead of leaving it to chance.
@export var overdue_after: int = 5
@export var dolphins_ring_m := Vector2(150.0, 300.0)
@export var dolphins_min_sog_kn: float = 3.0  # a bow wave to ride
@export var whale_ring_m := Vector2(350.0, 700.0)
@export var whale_side_deg: float = 100.0  # ahead or abeam: within this of the heading
@export var whale_land_m: float = 550.0  # instead of a species' own land distance, if smaller
@export var whale_line_m: float = 300.0  # preferred: this close to the leg's line, ahead
@export var route_max_nm: float = 2.0  # main routes
@export var route_shore_clear_m: float = 200.0  # a main route clears other islands by this
@export var birds_ring_m := Vector2(120.0, 250.0)
@export var bow_cone_deg: float = 60.0  # birds and the bait ball: off the bow within this
@export var flock_size := Vector2i(6, 10)
@export var flock_life_s := Vector2(40.0, 70.0)
@export var flock_alt_m := Vector2(15.0, 30.0)  # a feeding flock circles this high
@export var flock_circle_m := Vector2(12.0, 25.0)  # ... on circles this wide (radius)
@export var plunge_every_s := Vector2(3.0, 7.0)  # a feeding flock: one bird plunges this often
@export var pass_ahead_m := Vector2(60.0, 120.0)  # a passing flock crosses the bow this far ahead
@export var pass_alt_m := Vector2(6.0, 10.0)
@export var boat_spawn_m := Vector2(900.0, 1200.0)
@export var boat_angle_deg := Vector2(40.0, 70.0)  # off the bow, either side
@export var boat_miss_m := Vector2(200.0, 300.0)  # the CPA it is aimed at, crossing ahead
@export var boat_sloop_min_kn: float = 6.0  # wind for a sloop; else a motorboat
@export var boat_motor_kn := Vector2(7.0, 9.0)
@export var bait_ball_ring_m := Vector2(200.0, 350.0)
@export var bait_ball_depth_m := Vector2(15.0, 60.0)
@export var bait_ball_land_m: float = 300.0
@export var bait_ball_life_s := Vector2(90.0, 150.0)
@export var bait_ball_birds := Vector2i(10, 16)
@export var bait_plunge_every_s := Vector2(1.0, 3.0)
@export var bait_fish := Vector2i(40, 60)
@export var bait_ball_radius_m: float = 3.0
@export var bait_fish_depth_m := Vector2(0.5, 1.5)
@export var bait_drift_mps: float = 0.3
@export var bait_splash_every_s := Vector2(0.3, 1.0)
@export var bait_splash_count := Vector2i(4, 10)
@export var bait_end_s: float = 30.0  # everything gone this long after the ball's life ends
@export var buoy_seen_m: float = 400.0  # passing a route buoy this close counts as an encounter
@export var buoy_window_s: float = 60.0  # a buoy coming up this close to the due time stands in
@export var perch_flush_m: float = 30.0  # perched birds take off at this distance
@export var perch_circle_s := Vector2(15.0, 25.0)  # ... circle the buoy this long, land again
@export var seal_dive_m: float = 30.0  # a hauled-out seal slides in at this distance ...
@export var seal_back_m: float = 150.0  # ... and hauls out again once the boat is this far ...
@export var seal_back_s: float = 60.0  # ... for this long
@export var active_far_m: float = 1500.0  # an encounter ends when its things are this far
@export var active_max_s: float = 240.0  # ... or after this long
## Bait ball hunters, first allowed wins (species id -> species id).
@export var hunters: Dictionary = {"dolphin": "dolphin", "harbor_seal": "harbor_seal"}
@export var whales: PackedStringArray = ["humpback", "orca"]
