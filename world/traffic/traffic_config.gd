class_name TrafficConfig
extends Resource
## Tunables for the AI traffic (#66): motion, the rules-of-the-road actions, the player's
## collision warning and the rails. data/traffic_config.tres; the fleet itself is per region
## (TrafficFleet, data/traffic/<region>.tres).

## Turn rates (deg/s).
@export var sloop_turn_deg_s: float = 20.0
@export var motor_turn_deg_s: float = 10.0
@export var ship_turn_deg_s: float = 3.0
@export var ferry_turn_deg_s: float = 6.0  # #11
@export var work_turn_deg_s: float = 5.0  # #11: a boat working her gear
## Acceleration and braking (m/s^2).
@export var small_accel_mps2: float = 0.6
@export var ship_accel_mps2: float = 0.08
@export var ferry_accel_mps2: float = 0.25  # #11
## Inside a marina (within harbour_m of its basin centre) every boat motors at
## harbour_kn at most; the final metres into a berth and the reverse out at berth_kn.
@export var harbour_kn: float = 3.0
@export var harbour_m: float = 140.0
## In a harbour only a pass closer than harbour_cpa_m within harbour_tcpa_s counts, and the
## give-way boat stops until the other is by.
@export var harbour_cpa_m: float = 8.0
@export var harbour_tcpa_s: float = 60.0
@export var berth_kn: float = 1.5
## A boat stays in its berth while another boat under way is this close to it or its lane.
@export var lane_clear_m: float = 50.0
## A single-lane fairway (AiBoatData.single_lane, #11): a boat counts as in it within this far of
## the lane's line (plus half of each boat's length); a boat coming home waits within
## lane_watch_m outside the lane's zone for one leaving through the lane.
@export var hold_lane_m: float = 45.0
@export var lane_watch_m: float = 300.0
## Sloops motor at this speed (inside harbours, and when the wind is under sail_min_kn).
@export var sloop_motor_kn: float = 5.0
@export var sail_min_kn: float = 4.0
## Sloop sailing (spec M11): tack every tack_min_s..tack_max_s, or when the course to the next
## waypoint is laid, or when the cross-track distance passes corridor_m, or shallow water lies
## within probe_m ahead (draft + probe_clear_m); run at jibe_twa_deg.
@export var tack_min_s: float = 120.0
@export var tack_max_s: float = 240.0
@export var corridor_m: float = 180.0
@export var probe_m: float = 80.0
@export var probe_clear_m: float = 1.0
@export var jibe_twa_deg: float = 150.0
@export var heel_max_deg: float = 15.0
@export var heel_full_kn: float = 15.0
## Steering (pure pursuit): aim this far along the route, at least lookahead_min_m. Slow for
## turns over corner_min_deg so the turn's radius stays near corner_r_m; swing into the home
## berth at berth_turn_deg_s at least.
@export var lookahead_min_m: float = 15.0
## Boats keep this far to the starboard side of their route (away from their berth legs), so
## boats meeting on it pass port to port (Rule 9).
@export var keep_right_m: float = 4.0
@export var lookahead_s: float = 4.0
@export var corner_min_deg: float = 25.0
@export var corner_r_m: float = 25.0
@export var berth_turn_deg_s: float = 6.0
## A heading change bigger than big_turn_deg is made at big_turn_kn at most (tight circle).
@export var big_turn_deg: float = 60.0
@export var big_turn_kn: float = 1.2
## A waypoint counts as reached inside this radius (sloops under sail: sail_reach_m).
@export var reach_m: float = 12.0
@export var sail_reach_m: float = 60.0
## Rules of the road (spec section 26 and the ticket): actions start at TCPA <= act_tcpa_s; the
## give-way turn and the bear-away; the stand-on's last-moment action (Rule 17) under
## last_cpa_m at TCPA <= last_tcpa_s; clear once the CPA is over clear_m and opening.
@export var act_tcpa_s: float = 180.0
@export var give_way_turn_deg: float = 30.0
@export var bear_away_deg: float = 30.0
@export var last_cpa_m: float = 30.0
@export var last_tcpa_s: float = 30.0
@export var last_turn_deg: float = 70.0
@export var clear_m: float = 150.0
## After avoid_max_s, or avoid_max_off_m off its route, the give-way boat runs parallel to its
## route until clear (and gives up after 3 x avoid_max_s).
@export var avoid_max_s: float = 150.0
@export var avoid_max_off_m: float = 200.0
## In a harbour's approach (this close to its centre) a give-way boat slows instead of turning.
@export var approach_m: float = 600.0
@export var slow_factor: float = 0.5  # instead of a turn into shallow water
## A boat that keeps its route (AiBoatData.keep_route) gives way by slowing to this share of its
## speed (#11).
@export var keep_route_factor: float = 0.3
@export var turn_probe_m: float = 200.0
@export var look_m: float = 1500.0  # vessels further than this are not looked at
@export var stopped_clear_m: float = 40.0  # a boat under way keeps this clear of a stopped one
@export var rules_every_s: float = 0.25
## Contact (spec section 26): the AI boat stops and holds this long; pushes decay with this
## time constant (water drag).
@export var hold_s: float = 10.0
@export var push_decay_s: float = 1.5
## Player warning (spec section 25 and I16): CPA under warn_cpa_m within warn_tcpa_s; repeated
## every warn_repeat_s while it lasts.
@export var warn_cpa_m: float = 50.0
@export var warn_tcpa_s: float = 180.0
@export var warn_repeat_s: float = 20.0
## Passage rails (spec I5): boats further than this from the player move on rails.
@export var rails_m: float = 2000.0
## An encounter ends when the CPA is past and the boats are this far apart (or look_m).
@export var encounter_end_m: float = 150.0
## Learn (K5/C12): spawned encounters start this far away (1.5 nm) and leave after this far.
@export var encounter_spawn_m: float = 2778.0
@export var encounter_despawn_m: float = 3000.0
