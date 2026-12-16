class_name AutoConfig
extends Resource
## Auto-sail (#40). Change data/auto_config.tres, not formulas.

@export var kp: float = 1.3
@export var kd: float = 1.6
@export var ki: float = 0.3  # helm integral (#44): trims out the steady weather-helm error
@export var helm_i_band_deg: float = 8.0  # integrate only this close to the target heading
@export var helm_i_max_deg: float = 10.0  # most rudder the integral may add
@export var main_aoa_deg: float = 15.0
@export var jib_aoa_deg: float = 14.0
@export var upwind_limit_deg: float = 44.0  # course closer than this to the true wind -> beat
@export var downwind_limit_deg: float = 165.0  # course further than this -> run_twa and jibe
@export var run_twa_deg: float = 150.0
@export var leg_time_s: float = 90.0  # alternate tacks / jibes
@export var depth_ahead_m: float = 60.0  # avoidance probe distance
@export var depth_min_m: float = 5.0  # avoidance threshold
@export var reef1_kn: float = 16.0
@export var reef2_kn: float = 21.0
@export var shake_margin_kn: float = 3.0
@export var shake_wait_s: float = 60.0
@export var heel_reef_deg: float = 26.0
@export var heel_reef_wait_s: float = 20.0
@export var reef_min_interval_s: float = 60.0
@export var tws_avg_s: float = 30.0
@export var jib_half_furl_at_reef2: float = 0.5
@export var jib_furl_kn: float = 28.0
@export var jib_unfurl_kn: float = 24.0
## Issue #71 (boat/auto_heavy.gd): at reef 2 the jib goes to the storm jib above storm_jib_kn
## (30 s mean TWS) and back to jib_half_furl_at_reef2 under storm_jib_off_kn.
@export var storm_jib_kn: float = 25.0
@export var storm_jib_off_kn: float = 23.0
@export var storm_jib_furl: float = 0.25
## Issue #10 (boat/auto_heavy.gd): the storm beat at reef 2 (angles are TWA in degrees).
@export var storm_beat_twa_deg: float = 58.0  # sail the beat at least this far off the wind
@export var storm_build_twa_deg: float = 75.0  # bear away to this to build speed ...
@export var storm_low_kn: float = 2.0  # ... when slower than this, until
@export var storm_ok_kn: float = 3.5  # ... the boat is this fast again
@export var storm_bear_ease_per_deg: float = 0.07  # main sheet per degree the bow is above the beat angle
@export var storm_low_bear_deg: float = 5.0  # ... while the bow is this far above the target
@export var storm_low_main_sheet: float = 0.75  # main sheet while slow: eased so the bow falls off
@export var storm_tack_min_kn: float = 4.8  # a tack needs this much water speed
@export var storm_leg_time_s: float = 240.0  # longest board before a tack when nothing forces it
@export var irons_wait_s: float = 5.0
@export var irons_exit_twa_deg: float = 52.0
@export var engine_off_stw_kn: float = 2.0
@export var no_wind_kn: float = 4.0
@export var no_wind_retry_s: float = 60.0
@export var nudge_rate: float = 0.6  # rad/s of course change from the left stick
@export var arrive_radius_m: float = 30.0
# Below: not in the ticket's interface list; the ticket's behaviour text gives the numbers.
@export var leeway_max_deg: float = 15.0  # leeway corrections are clamped to this
@export var mode_hysteresis_deg: float = 5.0  # leave beat mode this far past upwind_limit
@export var layline_tol_deg: float = 2.0
@export var tack_clear_deg: float = 20.0  # jib let fly until the bow is this far past the wind
@export var tack_min_speed_frac: float = 0.5  # of the polar speed at build_speed_twa_deg
@export var build_speed_twa_deg: float = 60.0  # close reach to build speed before a tack
@export var jibe_main_sheet: float = 0.2  # main sheeted to this before the stern crosses
@export var avoid_clear_m: float = 150.0  # a new heading must stay deep this far
@export var avoid_step_deg: float = 10.0
@export var avoid_max_deg: float = 90.0
@export var hoist_throttle: float = 0.66
@export var irons_throttle: float = 0.33
@export var channel_throttle: float = 0.66  # #67: motoring up a channel against the wind
@export var irons_boost_s: float = 15.0  # still in irons after this: irons_boost_throttle
@export var irons_boost_throttle: float = 0.66
@export var heel_ease_deg: float = 25.0  # main eased beyond its trim above this heel
@export var heel_ease_per_deg: float = 0.03  # sheet per degree over heel_ease_deg
@export var pinch_twa_deg: float = 35.0  # main eased when closer to the true wind than this
@export var pinch_ease_per_deg: float = 0.06  # sheet per degree under pinch_twa_deg
@export var pinch_max_tws_kn: float = 22.5  # ... but not above this 30 s mean TWS (a storm needs its power)
@export var pinch_heel_deg: float = 18.0  # ... and only while heeled over this (a gust is on)
@export var storm_helm_band_mps: float = 0.25  # rudder inflow band round 0: helm keeps its sense
@export var storm_stw_tau_s: float = 3.0  # water speed smoothing for irons (storm)
@export var bear_ease_deg: float = 10.0  # main eased when the bow is this far above target
@export var bear_ease_per_deg: float = 0.03
# Gust rules (#96, boat/auto_gust.gd): ease the main, reef if the gust lasts, recover.
@export var gust_heel_deg: float = 22.0  # heel over this eases the main
@export var gust_full_over_deg: float = 4.0  # degrees over gust_heel_deg for the full ease rate
@export var gust_ease_rate: float = 0.5  # main sheet per s at the full rate
@export var gust_ease_max: float = 0.4  # most extra main sheet
@export var gust_recover_deg: float = 18.0  # heel under this sheets the main back in
@export var gust_recover_rate: float = 0.05  # main sheet per s
@export var gust_reef_s: float = 12.0  # heel over gust_heel_deg this long -> reef one step
@export var gust_reef_interval_s: float = 20.0  # gust reefs ignore reef_min_interval_s
@export var raise_throttle: float = 0.33
@export var raise_near_m: float = 8.0  # neutral when the bow is this close to the anchor
@export var anchor_search_m: float = 150.0  # auto-anchor: start and search radius
@export var anchor_grid_m: float = 10.0
@export var anchor_depth_min_m: float = 4.0
@export var anchor_depth_max_m: float = 8.0
@export var swing_per_depth: float = 5.0  # swing circle = this x depth + swing_extra_m
@export var swing_extra_m: float = 15.0
@export var swing_min_depth_m: float = 2.5
@export var anchor_approach_m: float = 30.0  # start of the final approach, downwind of the spot
@export var anchor_transit_throttle: float = 0.66
@export var anchor_approach_throttle: float = 0.33
@export var anchor_neutral_m: float = 15.0
@export var anchor_drop_sog_mps: float = 0.5
@export var anchor_drop_radius_m: float = 5.0
@export var anchor_payout_throttle: float = -0.33  # nearest motor lever step is used
@export var anchor_payout_mps: float = 0.5  # sternway kept under this while paying out
@export var anchor_check_throttle: float = -0.5
@export var anchor_check_s: float = 10.0
## Issue #109 (boat/auto_clear.gd): before the hoisting turn auto-sail motors until it is this far
## from every contact shape, over water deeper than the shallow alarm out to clear_deep_m all
## round, with the turn's swept
## circle (radius clear_turn_radius_m) free; a motoring path keeps clear_path_half_m off shapes
## for clear_ahead_m. After clear_max_s only the turn circle and the run head to wind count;
## after twice that it hoists anyway. Tests: sails up within hoist_limit_s.
@export var clear_water_m: float = 80.0
@export var clear_deep_m: float = 15.0
@export var clear_keel_m: float = 1.0  # water under the keel on motoring paths and the turn
@export var clear_turn_radius_m: float = 20.0
@export var clear_path_half_m: float = 8.0
@export var clear_ahead_m: float = 40.0
@export var clear_hoist_run_m: float = 60.0  # head to wind under engine while the main goes up
@export var clear_max_s: float = 60.0
@export var hoist_limit_s: float = 180.0
