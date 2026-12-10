class_name MotorConfig
extends Resource
## The auxiliary inboard diesel (ticket 06). Tuning knobs are marked; change
## data/boats/<id>_motor.tres (one per boat type, ticket 86), not formulas.

@export var thrust_ahead_n: float = 2400.0  # tuning knob 2000-2800
@export var thrust_astern_n: float = 1300.0
@export var free_speed_mps: float = 4.5  # thrust ahead falls linearly to 0 at this water speed
@export var prop_x_m: float = -3.4
@export var prop_wash_mps: float = 2.5  # x throttle, added to the rudder inflow (ahead only)
## The wash fades linearly to 0 at this water speed (keeps the powered turning circle).
@export var prop_wash_fade_mps: float = 1.5
@export var prop_walk_fraction: float = 0.15  # astern side force, stern to port
@export var steps: PackedFloat32Array = PackedFloat32Array([-1.0, -0.5, 0.0, 0.33, 0.66, 1.0])
@export var lever_rate: float = 0.8  # per second
@export var start_time_s: float = 2.0
@export var stop_time_s: float = 1.0
@export var tank_l: float = 80.0
@export var burn_full_lph: float = 3.0
@export var idle_rpm: float = 800.0
@export var max_rpm: float = 3000.0
## Ticket 61: a failed engine cranks this long on every start attempt, then gives up.
@export var failed_crank_s: float = 2.0
## Ticket 61: with a fouled propeller any gear stalls the engine after this long.
@export var fouled_stall_s: float = 1.0
