class_name GroundingConfig
extends Resource
## Grounding contact model (ticket 19). Values per boat type: data/boats/<id>_grounding.tres (ticket 86).

@export var keel_x: float = 0.0  # sample positions, metres forward of CoG (boat frame)
@export var keel_draft: float = 0.0  # the boat type's draft (ticket 86: no default)
@export var bow_x: float = 4.6
@export var bow_draft: float = 0.5
@export var rudder_x: float = -4.2
@export var rudder_draft: float = 1.4
@export var hold_soft_n_per_m: float = 10000.0  # sand, mud, weed
@export var hold_hard_n_per_m: float = 20000.0  # coral, rock, land (after first contact)
@export var yaw_lever_m: float = 2.0  # yaw friction = F_max x lever
@export var restitution_hard: float = 0.1  # coral/rock: velocity into the slope kept on first contact
@export var clear_after_s: float = 1.0  # GROUNDED clears after no contact for this long
@export var dmg_soft_per_mps: float = 4.0  # damage points per m/s of impact speed, sand/mud/weed
@export var dmg_hard_per_mps: float = 12.0  # coral/rock/land
@export var dmg_grind_per_s: float = 0.3  # coral/rock while still moving in contact
@export var moving_mps: float = 0.05  # below this the boat counts as stopped
@export var shake_seconds: float = 0.3  # camera shake on an impact (ticket 70), spec 0.3 s
@export var shake_amplitude_m: float = 0.15  # at severity 1 (spec 0.15 m); x lerp(0.4, 1, severity)
@export var shake_min_severity: float = 0.1  # gentler touches don't shake
@export var shake_cooldown_s: float = 0.5  # one shake per impact, not per bounce
