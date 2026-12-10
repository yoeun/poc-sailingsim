class_name AnchorConfig
extends Resource
## The anchor, rode and windlass (ticket 07). Values per boat type:
## data/boats/<id>_anchor.tres (ticket 86), not formulas.

@export var rode_total_m: float = 55.0  # 15 m chain + 40 m nylon
@export var max_speed_to_drop_mps: float = 1.0
@export var min_extra_depth_m: float = 0.5  # can't drop shallower than draft + this
@export var target_scope: float = 5.0
@export var set_time_s: float = 8.0
@export var set_min_scope: float = 1.5
@export var base_holding_n: float = 6500.0
@export var stretch_n_per_m: float = 4000.0
@export var damping_n_s_per_m: float = 2500.0
@export var drag_divisor_n: float = 4000.0
@export var drag_max_mps: float = 0.6
@export var drag_clear_s: float = 5.0  # dragging clears after T <= holding this long
@export var let_out_step_m: float = 5.0
@export var windlass_mps: float = 1.2
@export var windlass_max_pull_n: float = 1500.0
@export var windlass_max_boat_mps: float = 0.5
@export var breakout_scope: float = 1.05
@export var bow_x_m: float = 4.7
@export var bow_height_m: float = 1.1
@export var swing_margin_m: float = 5.0  # swing radius = rode out + LOA + this
@export var stall_hint_s: float = 20.0
@export var stall_give_up_s: float = 60.0
