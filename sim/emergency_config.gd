class_name EmergencyConfig
extends Resource
## Emergencies and breakdowns (#86). Tuning knobs; change data/emergency_config.tres, not
## the formulas in boat/emergencies.gd.

@export var hose_leak_lps: float = 3.0  # a failed hose behind a seacock
@export var bilge_alarm_l: float = 50.0  # "Bilge alarm: water rising" and the location hint
@export var water_resolved_l: float = 200.0  # seacock closed and the water under this: resolved
@export var fire_out_of_control_s: float = 60.0  # burning this long in total: failed
@export var fire_reignite_s: float = 15.0  # put out with its source still on: back after this
@export var fouled_damage_s: float = 10.0  # engine left running fouled this long → engine failure
@export var fouled_astern_s: float = 1.0  # Learn: full astern this long wraps the line
@export var fouled_clear_m: float = 200.0  # sail this far from the stall point: resolved
## Cruise: the line wraps after the engine has run in gear for a random time in this range (s).
@export var fouled_gear_min_s: float = 5.0
@export var fouled_gear_max_s: float = 120.0
@export var shroud_grace_s: float = 30.0
@export var shroud_heel_deg: float = 15.0
@export var shroud_back_s: float = 10.0  # broken side to windward with heel over 15° this long → dismasted
@export var drag_holding_factor: float = 0.3
@export var drag_holding_min: float = 0.05  # floor of the holding when the load is small (#10)
@export var reanchor_scope: float = 7.0  # dragging anchor: re-anchored at this scope or more
@export var rare_mean_interval_s: float = 10800.0  # Cruise "Rare": one per 3 real hours of sailing on average
@export var min_session_s: float = 1800.0  # none in the first 30 real minutes after loading
@export var min_depth_m: float = 20.0  # random breakdowns only in water deeper than this
@export var min_land_m: float = 500.0  # ... and farther than this from land
@export var repair_costs: Dictionary = {
	&"taking_on_water": 40,
	&"steering_failure": 150,
	&"fouled_prop": 60,
	&"engine_failure": 200,
	&"rigging_failure": 300,
}
## The labouring engine (fouled propeller): pitch × this, gain × labour_gain (louder).
@export var labour_pitch: float = 0.8
@export var labour_gain: float = 1.4
