class_name DockingConfig
extends Resource
## Automatic docking, cast off and mooring pickup in Cruise (ticket 23). Change
## data/docking_config.tres, not formulas. Speeds in knots, distances in metres, times in seconds
## (converted to SI where used).

## Dock zone (single-dock islands): the circle around the dock's approach point.
@export var zone_radius_m: float = 40.0
@export var trigger_kn: float = 3.0  # below this SOG inside a zone (or crossing a gate) docking starts
@export var prompt_s: float = 2.0  # "A: Dock" shows this long, then docking starts by itself
@export var ring_far_m: float = 400.0  # ring alpha 0 at this distance from the dock ...
@export var ring_near_m: float = 250.0  # ... and 1 from here in
@export var ring_width_m: float = 1.2
@export var ring_dashes: int = 24
@export var ring_floats: int = 12
@export var ring_vertices: int = 96
@export var ring_after_fade_s: float = 3.0  # after cast off, once the boat leaves the zone
@export var label_height_m: float = 3.0
@export var label_text_m: float = 0.6
@export var label_min_px: float = 18.0  # the label never draws smaller than this on screen
@export var float_min_scale_m: float = 40.0  # floats scale up beyond this distance (stay visible)
## Marina gate.
@export var gate_range_m: float = 300.0  # berth picker and MARINA_APPROACH within this of the gate
@export var gate_floats: int = 4
@export var basin_limit_kn: float = 3.0  # speed limit inside the breakwater
@export var basin_warn_s: float = 10.0  # "Slow: 3 kn limit" at most this often
@export var path_width_m: float = 0.8
@export var path_dash_m: float = 3.0
## Kinematic glide (approach and cast off). The spec's 1.5 kn glide cannot meet its own 15-40 s
## zone-to-berth target over a 50-70 m curve (ticket 23 notes): glide_kn is the held speed.
@export var start_max_kn: float = 5.0  # the glide starts from the boat's SOG clamped to this (spec 3)
@export var ease_s: float = 2.0  # from the start speed to the glide speed
@export var glide_kn: float = 5.0  # single docks (and outside a marina's breakwater)
@export var marina_glide_kn: float = 2.6  # inside a marina's breakwater (its 3 kn limit)
@export var slow_m: float = 10.0  # slow to slow_kn over the last slow_m (constant deceleration)
@export var slow_kn: float = 0.6
@export var final_s: float = 1.0  # last ease onto the berth to zero
@export var blend_s: float = 2.0  # physics prediction -> path at the start
@export var cancel_blend_s: float = 2.0  # B: the glide eases to a stop, then physics takes over
@export var yaw_max_deg_s: float = 18.0  # the glide slows in tight bends to keep under this
@export var heel_tau_s: float = 0.6  # heel decays to 0 while gliding
@export var exit_m: float = 60.0  # cast off ends this far off the T-head (marina: the entrance point)
@export var astern_kn: float = 1.2  # backing out of a slip
## Docked: vertical bob only, at most this far from the still water level.
@export var bob_max_m: float = 0.1
@export var settle_tau_s: float = 1.0  # pitch and roll fade to 0 at the berth
## Path building (DockPath).
@export var handle_m: float = 12.0
@export var clearance_m: float = 1.0
@export var sample_m: float = 0.5
@export var min_depth_m: float = 2.2  # path samples need this much water (draft 1.8 + 0.4)
## Mooring balls (Cruise).
@export var mooring_zone_m: float = 20.0
@export var mooring_trigger_kn: float = 2.0
@export var mooring_halo_m: float = 150.0
@export var mooring_bow_off_m: float = 3.0  # the bow ends this far downwind of the ball
@export var mooring_glide_kn: float = 1.5
@export var mooring_slack_m: float = 4.0  # the pendant is slack within this of the ball
@export var mooring_spring_n_m: float = 3000.0
@export var mooring_damper_ns_m: float = 1500.0
@export var mooring_astern_s: float = 5.0
@export var mooring_astern_throttle: float = -0.3
