class_name BoatConfig
extends Resource
## Every physics constant of the player's boat (the "Sloop 32"). Editable live in the
## F5 panel (#92). Tuning knobs are marked; change data/boats/<id>_physics.tres
## (one per boat type, #110), not formulas. The particulars have no defaults; the other
## defaults are generic starting values that each boat type's file may override.

# particulars (no defaults: every boat type's physics file gives them, #110)
@export var mass_kg: float = 0.0
@export var lwl_m: float = 0.0
@export var loa_m: float = 0.0
@export var beam_m: float = 0.0
@export var draft_m: float = 0.0
@export var added_mass_surge: float = 0.06
@export var added_mass_sway: float = 0.65
@export var yaw_inertia: float = 42000.0
@export var roll_inertia: float = 21000.0
# sails
@export var main_area_m2: float = 23.4
@export var jib_area_m2: float = 25.0
@export var reef_area_factor: Array[float] = [1.0, 0.78, 0.58]
@export var main_ce_height_m: float = 5.4  # drops 0.5 m per reef
@export var main_ce_drop_per_reef_m: float = 0.5
@export var jib_ce_height_m: float = 4.6
@export var main_ce_x_m: float = -2.0  # + forward of CoG; tuning knob for weather helm, -2.6..-1.4
@export var jib_ce_x_m: float = 1.6
@export var ce_aft_per_heel_deg_m: float = 0.012
@export var heel_arm_below_wl_m: float = 0.8  # z_CLR added to the heeling arm
@export var main_cl_max: float = 1.35
@export var jib_cl_max: float = 1.45
@export var sail_lift_scale: float = 1.0  # tuning knob 0.8-1.2
## Camber shift of a sheeted sail (#96, SailCoeffs.cl_cd): lift at AoA 0, a negative
## zero-lift angle. It fades to 0 (a free, flat sail) as the sheet slack reaches the fade angle.
@export var sail_camber_deg: float = 0.0
@export var sail_camber_fade_deg: float = 5.0
@export var air_density: float = 1.225
@export var sail_height_m: float = 6.0
# sail trim geometry and dynamics
@export var main_sheet_min_deg: float = 5.0  # boom limit with the sheet hard in
@export var main_sheet_range_deg: float = 85.0  # added by a fully eased sheet
@export var jib_sheet_min_deg: float = 8.0
@export var jib_sheet_range_deg: float = 57.0
@export var jib_poled_deg: float = 90.0
@export var boom_omega_per_mps: float = 0.35  # spring rate per m/s of apparent wind
@export var boom_omega_min: float = 0.5
@export var boom_omega_max: float = 3.0
@export var jib_omega_per_mps: float = 0.5
@export var jib_omega_min: float = 0.8
@export var jib_omega_max: float = 4.0
@export var sail_swing_damping: float = 0.7
@export var sail_ar_close: float = 6.5  # effective aspect ratio up to sail_ar_close_deg
@export var sail_ar_run: float = 3.25  # from sail_ar_run_deg on
@export var sail_ar_close_deg: float = 60.0
@export var sail_ar_run_deg: float = 90.0
@export var sail_cd_extra: float = 0.005  # added to 1 / (pi AR)
@export var flog_cd: float = 0.08  # main with its lift disabled (reef change)
@export var blanket_start_deg: float = 150.0
@export var blanket_min: float = 0.2
@export var spill_heel_deg: float = 45.0  # over this, sail forces x spill_factor
@export var spill_factor: float = 0.3
# foils
@export var keel_area_m2: float = 2.0
@export var keel_cl_alpha: float = 3.6  # per rad; tuning knob for leeway 3.0-5.2
@export var keel_stall_deg: float = 16.0
@export var keel_x_m: float = 0.35
@export var keel_ar_eff: float = 2.2
@export var keel_heel_loss: float = 0.4  # C_L x (1 - k |heel rad|)
@export var stall_cl_factor: float = 0.6  # past stall C_L stays at the stall value x this
@export var rudder_area_m2: float = 0.55
@export var rudder_cl_alpha: float = 4.0
@export var rudder_stall_deg: float = 22.0
@export var rudder_x_m: float = -4.2
@export var rudder_ar_eff: float = 3.0
@export var rudder_max_deg: float = 35.0
@export var rudder_rate: float = 1.0  # rad/s
@export var rudder_inflow_factor: float = 0.9
@export var rudder_astern_factor: float = 0.5
@export var rudder_vent_heel_deg: float = 35.0  # over this, rudder force x rudder_vent_factor
@export var rudder_vent_factor: float = 0.3
@export var keel_downwash: float = 0.4
@export var foil_fade_lo_mps: float = 0.2
@export var foil_fade_hi_mps: float = 0.6
# hull
@export var gravity: float = 9.81
@export var water_density: float = 1025.0
@export var kin_viscosity: float = 1.19e-6
@export var wetted_area_m2: float = 25.0
@export var reynolds_length_factor: float = 0.7  # Re uses this x LWL
@export var reynolds_min: float = 1.0e5
@export var residuary_scale: float = 1.0  # tuning knob 0.8-1.2
@export var residuary_fn: PackedVector2Array = [
	Vector2(0, 0),
	Vector2(0.15, 0.0002),
	Vector2(0.20, 0.0008),
	Vector2(0.25, 0.0020),
	Vector2(0.30, 0.0045),
	Vector2(0.35, 0.010),
	Vector2(0.40, 0.022),
	Vector2(0.45, 0.075),
	Vector2(0.50, 0.20),
]
@export var heel_resistance_k: float = 0.68  # R_r x (1 + k sin^2 heel): +8% at 20 deg
@export var crossflow_area_m2: float = 6.0
@export var crossflow_cd: float = 1.0
## #10: going astern the flow hits the rudder, keel tip and transom bluntly: a drag
## 0.5 rho cd A u|u| x min(|u| / astern_full_mps, 1)^2 on top of the hull's friction and wave
## resistance (u^4 up to astern_full_mps, so a slow backing manoeuvre feels little of it, then
## quadratic; a boat stalled in irons in 35 kn drifts back at about 1.3 kn, not 6).
@export var astern_area_m2: float = 9.3
@export var astern_full_mps: float = 0.8
@export var astern_cd: float = 1.0
@export var yaw_damp_lin: float = 20000.0  # N m s
@export var yaw_damp_quad: float = 59000.0  # N m s^2
@export var orbital_factor: float = 0.5  # share of wave orbital velocity felt by hull and foils
@export var windage_front_m2: float = 8.0  # hull, rig and lowered sails seen from ahead
@export var windage_side_m2: float = 14.0
@export var windage_cd: float = 1.1
@export var windage_x_m: float = 0.5  # centre of windage, + forward (bow blows off at anchor)
@export var windage_z_m: float = 3.0  # height for the heeling moment
@export var windage_ref_height_m: float = 10.0  # wind height the windage sees
# stability
@export var gz_deg: PackedFloat32Array = [0, 10, 20, 30, 45, 60, 75, 90, 105, 120, 180]
@export
var gz_m: PackedFloat32Array = [0.0, 0.23, 0.44, 0.60, 0.72, 0.70, 0.55, 0.38, 0.17, 0.0, -0.5]
@export var gz_scale: float = 0.72  # tuning knob for heel 0.6-1.0 (0.72 ~ GM 1.0 m)
@export var roll_damping: float = 26000.0  # N m s
## Issue #71: the most heel (deg) the integration allows: a knockdown, mast in the water, where
## the rig and sails stop the roll; the righting arm (gz_m) brings the boat back up from there.
@export var knockdown_heel_deg: float = 90.0
# sail handling and helm controls (#37)
@export var helm_kb_rate_deg_s: float = 60.0  # keyboard rudder target ramp, each way
@export var main_sheet_rate: float = 0.30  # per s at full trigger
@export var jib_sheet_rate: float = 0.35
@export var furl_rate: float = 0.30
@export var furl_full_out: float = 0.99  # a tap from at least this rolls the jib in
@export var main_luff_m: float = 11.0
@export var hoist_speed_mps: float = 0.5  # halyard speed on main_luff_m
@export var reef_change_s: float = 6.0
@export var reef_sheet_ease: float = 0.3  # main sheet eased by this during a reef change
@export var reef_sheet_return_s: float = 2.0
@export var crash_jibe_rate: float = 2.5  # rad/s of the boom hitting its sheet limit
@export var pole_awa_deg: float = 150.0  # wing-on-wing possible over this |AWA|
@export var unpole_awa_deg: float = 140.0  # pole comes off under this |AWA|
@export var pole_hold_s: float = 1.0  # L1 held this long with the jib fully eased; L2 to unpole
@export var backed_release_sheet: float = 0.5  # backed jib crosses once eased past this
@export var irons_twa_deg: float = 30.0
@export var irons_stw_mps: float = 0.3
@export var irons_s: float = 5.0
@export var luff_msg_s: float = 3.0
@export var oversheet_aoa_deg: float = 25.0
@export var oversheet_s: float = 5.0
# integration
@export var substep_hz: float = 240.0
# visual heave/pitch follow
@export var heave_period_s: float = 1.0
@export var heave_damping: float = 0.7
@export var vis_bow_x_m: float = 4.3  # wave sample points, boat frame
@export var vis_side_y_m: float = 1.6
