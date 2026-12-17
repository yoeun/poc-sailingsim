class_name IceConfig
extends Resource
## Every number the ice field (#18) runs on: calving, sizes, drift, melt, stepping, damage, the
## charted zone, auto-sail, rendering and AI traffic. data/ice_config.tres holds the values.
## All times are sim seconds (the boat's), see IceField.

# Calving (sim seconds; the tide is the only game-time input)
@export var calving_gap_s := Vector2(900.0, 2700.0)  # uniform, divided by the source's `calving`
@export var calving_bergy := Vector2i(1, 3)  # bergy bits per calving
@export var calving_growlers := Vector2i(3, 8)
@export var calving_brash := Vector2i(30, 60)
@export var face_spawn_m := Vector2(10.0, 120.0)  # off the face, across 85% of the inlet width
# Sizes: waterline diameter, freeboard; draft = freeboard × draft_ratio; mass = 900 kg/m³ × ellipsoid
@export var bergy_diam_m := Vector2(5.0, 15.0)
@export var bergy_freeboard_m := Vector2(1.0, 5.0)
@export var growler_diam_m := Vector2(1.5, 5.0)
@export var growler_freeboard_m := Vector2(0.1, 0.8)
@export var brash_diam_m := Vector2(0.6, 2.2)
@export var draft_ratio: float = 4.0
# Drift
@export var outflow_mps: float = 0.12  # meltwater outflow, seaward along the inlet axis
@export var outflow_fade_m: float = 400.0  # past the mouth it fades to 0 over this
@export var windage: Dictionary = {"bergy": 0.02, "growler": 0.01, "brash": 0.015}  # × the 10 m wind
@export var drag_tau_s: Dictionary = {"bergy": 25.0, "growler": 10.0, "brash": 4.0}
@export var added_mass: float = 0.5  # effective mass = mass × (1 + added_mass)
@export var yaw_rate_deg_s := Vector2(-0.6, 0.6)
@export var harbour_clear_m: float = 150.0  # ice-free pocket round every dock
@export var clear_push_mps: float = 0.3
# Melt: life in sim seconds; a bergy bit under growler size becomes a growler
@export var life_s: Dictionary = {
	"bergy": Vector2(18000, 36000), "growler": Vector2(5400, 14400), "brash": Vector2(1800, 5400)
}
@export var melt_outside_factor: float = 1.5  # melts this much faster outside the inlet
@export var fade_s: float = 30.0  # last seconds of life: sinks, fades, leaves the contact set
@export var max_pieces: int = 300  # bergy bits and growlers; the smallest growler goes first
@export var max_brash: int = 600
# Stepping
@export var near_m: float = 120.0  # pieces this close to the player step every inner step (twice contact_m)
@export var coarse_dt_s: float = 2.0  # the others, every this many sim seconds
@export var brash_dt_s: float = 16.0  # brash (visual only) steps this seldom
@export var env_dt_s: float = 4.0  # a piece re-reads current, wind, depth and melt this seldom
@export var contact_m: float = 60.0  # pieces this close join ContactWorld.moving
@export var warm_start_s: float = 43200.0  # a new field first runs this long (coarse)
@export var warm_dt_s: float = 60.0
@export var warm_brash_stride: int = 4  # in advance, brash (visual only) steps every this many ticks
@export var jump_min_s: float = 60.0  # a game-time jump bigger than this is advanced
# Damage (impact speed, the closing speed at first contact, as #90)
@export var damage_from_mps: Dictionary = {"bergy": 0.3, "growler": 0.4}
@export var damage_pct_per_mps: Dictionary = {"bergy": 25.0, "growler": 12.0}
# The charted zone
@export var grid_m: float = 50.0
@export var zone_pad_m: float = 150.0  # every bergy bit and growler is at least this far inside the zone
@export var zone_close_m: float = 250.0  # gaps narrower than this are closed
@export var thick_count: int = 6  # contact pieces within 200 m: "thick"
@export var zone_every_s: float = 3.0
# Auto-sail, passage and warp
@export var warn_m: float = 500.0  # warning, passage stop, warp drop
@export var handover_m: float = 200.0  # auto-sail hands over
@export var piece_ahead_m: float = 80.0  # ... or a contact piece this close, within ±30° of the heading
# Rendering
@export var lod_near_m: float = 250.0
@export var cull_m: Dictionary = {"bergy": 3000.0, "growler": 900.0, "brash": 600.0}
@export var bob_far_every: int = 8  # beyond lod_near_m, a piece's bob updates every Nth frame
@export var heave_damping: float = 1.0  # heave damping ratio; 0 = off (follows every wave)
# AI traffic
@export var ai_ice_kn: float = 3.0
@export var ai_shove_m: float = 4.0  # clear water kept between a shoved piece and an AI hull
@export var ai_ahead_m: float = 100.0  # an AI boat is slowed when this far ahead is in the zone
