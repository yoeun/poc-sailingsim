# 04 Boat physics

Milestone: M1 Core sailing · Status: see README

## 1. Goal

The player's boat, the "Sloop 32" (never name the real design in the UI), sails like a real 32 ft cruising sloop: it accelerates, heels, makes leeway, carries a little weather helm, slows in a tack, tops out near hull speed and rounds up when overpowered. This ticket builds the simulation core as a headless-testable RefCounted plus a boat scene that shows a low-poly hull floating on the waves. Control inputs, sail visuals, motor, anchor and grounding plug into it in later tickets.

## 2. Depends on

- 01: `Clock`, `Game`, `Seabed` (not used yet), folders, check script.
- 02: `Waves.height/velocity/current` (water the hull floats on and moves through).
- 03: `Wind.main.velocity_at(p)`, `Wind.at_height()`.

## 3. Files

- `sim/boat_config.gd` (class `BoatConfig`), `data/boat_config.tres`
- `sim/boat_physics.gd` (class `BoatPhysics`, RefCounted)
- `sim/polars.gd` (class `Polars`, static)
- `sim/sail_coeffs.gd` (class `SailCoeffs`, static: CL/CD functions)
- `boat/player_boat.tscn`, `boat/player_boat.gd` (Node3D wrapper: owns a `BoatPhysics`, steps it, places visuals)
- `boat/hull_mesh.gd` (procedural low-poly hull, deck, cabin, mast, boom; port the look from `poc/scripts/boat.gd` and `poc/scripts/mesh_util.gd`)
- `world/world.tscn` (add `PlayerBoat` at the origin heading north)
- `tests/test_boat_physics.gd`, `tests/test_polars.gd`, `tests/helpers/test_trimmer.gd`
- Reference only (not shipped): `plans/issues/ref/boat_model_check.py` is a Python version of this model written during planning. It shows what the starting constants give (section 5, "Expected numbers").

## 4. Interfaces

```gdscript
# sim/boat_config.gd — every physics constant; editable live in the F5 panel (ticket 67)
class_name BoatConfig extends Resource
# particulars
@export var mass_kg: float = 5126.0
@export var lwl_m: float = 8.53
@export var loa_m: float = 9.75
@export var beam_m: float = 3.56
@export var draft_m: float = 1.70
@export var added_mass_surge: float = 0.06
@export var added_mass_sway: float = 0.65
@export var yaw_inertia: float = 42000.0
@export var roll_inertia: float = 21000.0
# sails
@export var main_area_m2: float = 23.4
@export var jib_area_m2: float = 25.0
@export var reef_area_factor: Array[float] = [1.0, 0.78, 0.58]
@export var main_ce_height_m: float = 5.4        # drops 0.5 m per reef
@export var main_ce_drop_per_reef_m: float = 0.5
@export var jib_ce_height_m: float = 4.6
@export var main_ce_x_m: float = -2.0            # fore/aft of CoG, + forward (tuning knob for weather helm, -2.6..-1.4)
@export var jib_ce_x_m: float = 1.6
@export var ce_aft_per_heel_deg_m: float = 0.012
@export var heel_arm_below_wl_m: float = 0.8     # z_CLR added to the heeling arm
@export var main_cl_max: float = 1.35
@export var jib_cl_max: float = 1.45
@export var sail_lift_scale: float = 1.0          # tuning knob 0.8–1.2
@export var air_density: float = 1.225
@export var sail_height_m: float = 6.0
# foils
@export var keel_area_m2: float = 2.0
@export var keel_cl_alpha: float = 3.6           # per rad; tuning knob for leeway 3.0–5.2
@export var keel_stall_deg: float = 16.0
@export var keel_x_m: float = 0.35
@export var keel_ar_eff: float = 2.2
@export var rudder_area_m2: float = 0.55
@export var rudder_cl_alpha: float = 4.0
@export var rudder_stall_deg: float = 22.0
@export var rudder_x_m: float = -4.2
@export var rudder_ar_eff: float = 3.0
@export var rudder_max_deg: float = 35.0
@export var rudder_rate: float = 1.0              # rad/s
@export var keel_downwash: float = 0.4
@export var foil_fade_lo_mps: float = 0.2
@export var foil_fade_hi_mps: float = 0.6
# hull
@export var water_density: float = 1025.0
@export var kin_viscosity: float = 1.19e-6
@export var wetted_area_m2: float = 25.0
@export var residuary_scale: float = 1.0          # tuning knob 0.8–1.2
@export var residuary_fn: PackedVector2Array = [Vector2(0, 0), Vector2(0.15, 0.0002), Vector2(0.20, 0.0008), Vector2(0.25, 0.0020), Vector2(0.30, 0.0045), Vector2(0.35, 0.010), Vector2(0.40, 0.022), Vector2(0.45, 0.075), Vector2(0.50, 0.20)]
@export var heel_resistance_k: float = 0.68       # R_r × (1 + k sin² heel): +8% at 20°
@export var crossflow_area_m2: float = 6.0
@export var crossflow_cd: float = 1.0
@export var yaw_damp_lin: float = 20000.0         # N·m·s
@export var yaw_damp_quad: float = 59000.0        # N·m·s²
@export var orbital_factor: float = 0.5           # share of wave orbital velocity felt by hull and foils
@export var windage_front_m2: float = 8.0         # hull, rig and lowered sails seen from ahead
@export var windage_side_m2: float = 14.0
@export var windage_cd: float = 1.1
@export var windage_x_m: float = 0.5              # centre of windage, + forward (bow blows off at anchor)
@export var windage_z_m: float = 3.0              # height for the heeling moment
# stability
@export var gz_deg: PackedFloat32Array = [0, 10, 20, 30, 45, 60, 75, 90, 105, 120, 180]
@export var gz_m: PackedFloat32Array = [0.0, 0.23, 0.44, 0.60, 0.72, 0.70, 0.55, 0.38, 0.17, 0.0, -0.5]
@export var gz_scale: float = 0.72                # tuning knob for heel 0.6–1.0 (0.72 ≈ GM 1.0 m)
@export var roll_damping: float = 26000.0         # N·m·s
@export var spill_heel_deg: float = 45.0           # over this, sail forces × 0.3
@export var rudder_vent_heel_deg: float = 35.0     # over this, rudder force × 0.3
# visual heave/pitch follow
@export var heave_period_s: float = 1.0
@export var heave_damping: float = 0.7
```

```gdscript
# sim/boat_physics.gd
class_name BoatPhysics extends RefCounted
signal boom_crossed(angular_speed: float)        # ticket 05 uses it for crash jibe
var cfg: BoatConfig
# state (world)
var pos: Vector2            # x, z metres
var heading: float          # radians, compass
var u: float                # surge speed over ground, m/s (boat frame, + forward)
var v: float                # sway speed over ground, m/s (+ starboard)
var yaw_rate: float         # rad/s, + turning to starboard
var heel: float             # radians, + heeled to starboard
var heel_rate: float
var rudder: float           # radians, actual; + turns the bow to starboard
var boom: float             # radians, + boom to starboard
var boom_rate: float
var jib_angle: float        # radians, + clew to starboard
# controls (targets set by ticket 05/06/08, read here)
var rudder_target: float = 0.0
var main_sheet: float = 0.0   # 0 hard in .. 1 fully eased
var jib_sheet: float = 0.0
var jib_furl: float = 1.0     # 0 furled .. 1 fully out
var main_hoist: float = 1.0   # 0 down .. 1 up (ticket 05 drives it; 1 until then)
var reef: int = 0             # 0, 1, 2
var main_lift_enabled: bool = true   # false during a reef change (ticket 05)
var jib_side_mode: int = 0    # 0 = leeward (auto), +1 / -1 = held on that side (backed or poled; ticket 05)
var jib_poled: bool = false
# external forces: each Callable(bp: BoatPhysics, water_vel_boat: Vector2) -> Vector4(F_u, F_w, N_yaw, M_roll)
var external_forces: Array[Callable] = []
var rudder_inflow_extra: float = 0.0   # m/s of prop wash over the rudder (ticket 06)
# outputs, updated every sub-step
var sog: float; var cog: float; var stw: float; var leeway: float
var tws: float; var twa: float; var aws: float; var awa: float   # angles signed, + = wind from starboard
var main_aoa: float; var jib_aoa: float
var main_luffing: bool; var jib_luffing: bool; var main_stalled: bool; var jib_stalled: bool
var main_force: Vector2; var jib_force: Vector2   # (drive, side) N, for HUD and audio
# visual-only
var vis_height: float; var vis_pitch: float; var vis_wave_roll: float
func _init(config: BoatConfig) -> void
func step(dt: float) -> void            # splits into n = ceil(dt * 240) sub-steps
func forward() -> Vector2               # (sin h, -cos h)
func starboard() -> Vector2             # (cos h, sin h)
func world_velocity() -> Vector2
func vmg_to(dest: Vector2) -> float     # m/s toward dest
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void
```

```gdscript
# sim/polars.gd
class_name Polars extends RefCounted
static func speed_kn(tws_kn: float, twa_deg: float) -> float
static func best_upwind_twa(tws_kn: float) -> float     # deg, max of speed × cos(twa) over 30..90 in 1° steps
static func best_downwind_twa(tws_kn: float) -> float   # deg, max of −speed × cos(twa) over 90..180
```

## 5. Behaviour

**Frames and signs.** Forward unit `f = (sin ψ, −cos ψ)`, starboard unit `s = (cos ψ, sin ψ)` (north = −Z). Yaw rate + turns the bow to starboard. A force `(F_u, F_w)` at boat-frame point `(x forward, y starboard)` gives yaw moment `N = x·F_w − y·F_u`. Heel + = heeled to starboard; a side force to starboard heels to starboard.

**Integration.** `step(dt)`: `n = ceil(dt × 240)`, `h = dt / n`; each sub-step computes all forces, then (semi-implicit Euler, body frame, `m_u = m(1 + 0.06)`, `m_w = m(1 + 0.65)`):

- `u += h × (F_u + m_w · v · r) / m_u`
- `v += h × (F_w − m_u · u · r) / m_w`
- `r += h × N / I_z`; `heading += h × r` (wrap to 0..2π)
- `heel_rate += h × (M_heel − M_right − c_roll · heel_rate) / I_x`; `heel += h × heel_rate`
- `pos += h × (u·f + v·s)`
- rudder moves toward `clamp(rudder_target, ±35°)` at 1.0 rad/s.

Wave time: set `Waves.time` to the sub-step's time before sampling (save and restore it). No Godot rigid bodies.

**Water-relative velocity.** `w = Waves.velocity(pos).xz × orbital_factor + Waves.current(pos)`; in boat frame `u_w = u − w·f`, `v_w = v − w·s`, `V = sqrt(u_w² + v_w²)`. Hull, keel and rudder use `u_w, v_w`; outputs `stw = u_w`, `leeway = atan2(v_w, |u_w|)`.

**Wind.** True wind at 10 m: `tw = Wind.main.velocity_at(pos)`; `tws = |tw|`; `twa` = signed angle of where it comes from relative to the bow (+ starboard). At sail height: `tw6 = Wind.at_height(tw, 6)`. Apparent `a = tw6 − (u·f + v·s)` (boat velocity over ground); in boat frame `a_u = a·f`, `a_w = a·s`; `awa = β = atan2(−a_w, −a_u)`, `aws = Va = |a|`, `q = ½ · 1.225 · Va²`.

**Sail angles.** Main sheet limit `lim_m = 5° + main_sheet × 85°`; jib limit `lim_j = 8° + jib_sheet × 57°` (`90°` when `jib_poled`). Leeward side `side = −sign(β)` (boom to port when the wind is from starboard).

- Main target `δ_m* = side × min(lim_m, |β|)`. Boom dynamics, a damped spring: `ω = clamp(0.35 × Va, 0.5, 3.0)` rad/s, `boom_rate += h(ω²(δ_m* − boom) − 2·0.7·ω·boom_rate)`, `boom += h·boom_rate`, then clamp `|boom| ≤ lim_m` (on hitting the limit set `boom_rate = 0`). When the boom crosses the centreline emit `boom_crossed(|boom_rate|)` (ticket 05 calls a crash jibe when the speed on reaching the limit is over 2.5 rad/s; store `last_boom_hit_speed`).
- Jib: if `jib_side_mode == 0` the jib side is `side`; otherwise it is `jib_side_mode`. Target `δ_j* = jib side × min(lim_j, |β|)` when on the leeward side, or `jib side × lim_j` when held on the windward side. Same spring with `ω = clamp(0.5 × Va, 0.8, 4.0)`, no crossing signal.

**Angle of attack.** Leeward sail: `α = |β| − |δ|`. Windward-held sail: poled out (`jib_poled`) `α = |β| − |δ|`; backed `α = −(|β| + |δ|)` clamped to −90°.

**Sail coefficients** (`SailCoeffs.cl_cd(alpha_rad, cl_max) -> Vector2`), α in degrees for the breakpoints:

| α | C_L | C_Dp |
| --- | --- | --- |
| α < 0 (backed) | −0.5 × C_L(|α|) | 0.08 |
| 0 ≤ α < 4° (luffing) | `cl_max × 0.25 × α / 4` | 0.08 |
| 4° ≤ α ≤ 20° (attached) | `cl_max × (0.25 + 0.75 (α − 4) / 16)` | 0.03 |
| 20° < α < 30° | blend linearly from `cl_max` to `1.05 sin 2α` | `0.03 + 1.25 sin²α × (α − 20)/10` |
| α ≥ 30° (stalled) | `1.05 sin 2α` | `0.03 + 1.25 sin²α` |

Then `C_L ×= sail_lift_scale`; induced drag `C_D = C_Dp + C_L²(1/(π AR) + 0.005)` with `AR = 6.5` for `|β| ≤ 60°`, `3.25` for `|β| ≥ 90°`, linear between. Luffing flag: `0 ≤ α < 4°`; stalled flag: `α > 20°`.

**Sail areas.** Main `= 23.4 × reef_area_factor[reef] × main_hoist` (0 if `main_lift_enabled` is false, which also zeroes its lift but keeps a flogging drag of `C_D 0.08`). Jib `= 25.0 × jib_furl`. Jib blanketing behind the main when `|β| > 150°` and not poled: area factor falls linearly from 1 at 150° to 0.2 at 180°.

**Sail forces** per sail: `L = q A C_L`, `D = q A C_D`; drive `F_u = L sin|β| − D cos|β|`; side to leeward `F_s = L cos|β| + D sin|β|`, `F_w = −sign(β) × F_s` (for a backed jib, L is negative so the side force pushes the bow away from the wind). Multiply both by `cos²(heel)`, and by 0.3 when `|heel| > 45°` (wind spills so the boat rounds up instead of capsizing).

- CE height: main `5.4 − 0.5 × reef` m, jib 4.6 m. CE x: main −2.0 m, jib +1.6 m, each moved aft by `0.012 × |heel°|` m.
- Yaw from each sail: `N += x_CE × F_w − (z_CE × sin heel) × F_u` (the drive acting outboard of the heeled rig pulls the bow toward the wind: weather helm).
- Heeling moment: `M_heel = Σ F_w × (z_CE + 0.8) × cos(heel)`.

**Keel** at `x = 0.35`: `α_k = atan2(v_w + 0.35 r, |u_w|)` clamped to ±16° (past stall, `C_L` stays at the stall value × 0.6). `C_L = 3.6 × α_k × (1 − 0.4 |heel|) × fade(V)` with `fade = smoothstep(0.2, 0.6, V)`. Side force `F_w = −½ ρ V² × 2.0 × C_L`, induced drag `F_u −= ½ ρ V² × 2.0 × C_L² / (π × 2.2)` (sign against `u_w`).

**Rudder** at `x = −4.2`: inflow `u_r = 0.9 u_w + rudder_inflow_extra`. `α_r = rudder + atan2((1 − 0.4) v_w − 4.2 r, |u_r|)`; `C_L = 4.0 α_r` up to ±22°, beyond that ±(4.0 × 22° in rad) × 0.6. Multiply by `cos²(heel)`, and 0.3 when `|heel| > 35°` (ventilation). Side force `F_w = −½ ρ u_r² × 0.55 × C_L`, yaw `N += −4.2 × F_w`, drag `½ ρ u_r² × 0.55 × C_L² / (π × 3)` against `u`. Going astern (`u_r < 0`) the force sign flips and is × 0.5. Sign check: positive rudder gives a force to port at the stern and turns the bow to starboard.

**Hull resistance** (against `u_w`): friction `R_f = ½ ρ u_w² × 25 × C_f`, `C_f = 0.075 / (log10(Re) − 2)²`, `Re = max(1e5, |u_w| × 0.7 × 8.53 / 1.19e−6)`. Residuary `R_r = residuary_scale × m g × T(Fn) × (1 + 0.68 sin² heel)`, `Fn = |u_w| / sqrt(9.81 × 8.53)`, `T` interpolated linearly in `residuary_fn` and extrapolated with the last segment's slope above Fn 0.5. Crossflow `F_w −= ½ ρ × 1.0 × 6.0 × v_w |v_w|`. Yaw damping `N −= 20000 r + 59000 r |r|`.

**Windage** (hull, rig, furled or lowered sails; always on): along the apparent wind at 10 m minus boat velocity, `F = ½ × 1.225 × |a10|² × 1.1 × (8.0 |cos β| + 14.0 |sin β|)` in the direction the air moves, applied at x = +0.5 m (yaw) and 3.0 m above the waterline (heel). This is what loads the anchor rode and blows a stopped boat downwind.

**Righting.** `M_right = m g × gz_scale × GZ(|heel|) × sign(heel)`, GZ interpolated from the table (degrees). With `gz_scale` 0.72 the small-angle GM is about 1.0 m (spec GM 1.05). Roll damping 26,000 N·m·s.

**External forces** (motor 06, anchor 07, grounding 19): each Callable returns `Vector4(F_u, F_w, N, M_roll)` in the boat frame and is added before integration.

**Visual heave and pitch** (no forces): sample `Waves.height` at bow `(+4.3, 0)`, stern `(−4.3, 0)`, port `(0, −1.6)`, starboard `(0, +1.6)` in boat frame. Target height = `Waves.height` at the boat's centre (the mean of the four points sat up to 0.4 m off the water at sea_scale 7 and failed the floating test); target pitch = `atan2(h_bow − h_stern, 8.6)`; wave roll = `atan2(h_port − h_stbd, 3.2)`. Each follows its target through a second-order filter, natural period `heave_period_s` (1.0 s), damping 0.7.

**Polars** (`polars.gd`), boat speed in kn by true wind speed (rows) and true wind angle:

| TWS kn | beat TWA / kn | 60° | 90° | 120° | 150° | 180° |
| --- | --- | --- | --- | --- | --- | --- |
| 6 | 45° / 4.4 | 5.2 | 5.5 | 4.8 | 3.2 | 2.5 |
| 8 | 44° / 5.1 | 5.9 | 6.1 | 5.8 | 4.0 | 3.3 |
| 10 | 43° / 5.5 | 6.2 | 6.4 | 6.3 | 4.8 | 4.0 |
| 12 | 42° / 5.6 | 6.3 | 6.7 | 6.6 | 5.4 | 4.6 |
| 16 | 42° / 5.7 | 6.5 | 7.2 | 7.3 | 6.0 | 5.6 |
| 20 | 43° / 5.8 | 6.6 | 7.4 | 7.6 | 6.7 | 6.2 |

Interpolate linearly in TWA within a row, then linearly between rows in TWS. TWS below 6 scales the 6 kn row by tws/6; above 20 uses the 20 kn row. Below the beat angle, speed falls linearly to 0 at 30°. Never used by the physics; used by auto-sail, the HUD and tests.

**Expected numbers.** The Python reference model with these constants gives (steady, ideal trim, flat water): 10 kn TWA 43° 5.4 kn, heel 9.5°, leeway 2.3°; 12 kn TWA 52° 6.2 kn, 90° 6.5, 135° 5.6, 165° 4.9; 16 kn TWA 42° 6.4 kn, heel 18.8°, rudder 3.2°; 20 kn beam reef 1 7.4 kn; 24 kn beam reef 2 7.6 kn; 25 kn beam reach with sheets fixed at 0.1 heels past 30° and rounds up 20°+ against the helm. Leeway is a little under the 3–6° target: raise it by lowering `keel_cl_alpha` toward 3.0.

**Tuned values (build of ticket 04).** With the starting constants the windage (8/14 m², always on) cost 40–50% of upwind speed, the boat reached speed from rest in 22 s and lost 50% in a tack. `data/boat_config.tres` therefore sets `windage_front_m2` 5, `windage_side_m2` 6, `sail_lift_scale` 1.1, `added_mass_surge` 0.6 (slower standstill-to-speed, less loss in a tack), `yaw_damp_lin` 5000 and `yaw_damp_quad` 15000 (a tack turns in about 11 s instead of 19). Results: 12 kn TWA 52° 5.6 kn, 90° 6.45; 10 kn close-hauled heel 9.5°; 16 kn close-hauled 5.5 kn, heel 19.5°, leeway 4.5°, rudder 4.4°; standstill to 90% in 34 s; tack loss 38%, back to 90% in 28 s. Light-air upwind is slow (10 kn TWA 43° 4.5 kn vs polar 5.5): ticket 68 should look at it. Every other number in the formulas is a `BoatConfig` export too (sheet limits, boom spring, sail AR, spill and vent factors, sub-step rate).

**Tuning order if a target fails:** `residuary_scale` (top speed), `sail_lift_scale` (acceleration, heel), `gz_scale` (heel), `keel_cl_alpha` (leeway), `main_ce_x_m` (weather helm). Acceptance criteria outrank the starting constants; change the `.tres`, not the formulas.

**Scene** (`player_boat.gd`): `_physics_process(delta)` (priority 0, after wind) calls `physics.step(delta)` unless `Clock.paused`. `_process` places the visual: position `(pos.x, vis_height, pos.y)`, yaw from heading (Godot rotation.y = −heading), roll = heel + wave roll, pitch = vis_pitch, interpolated between the last two physics states by `Engine.get_physics_interpolation_fraction()`. Hull: low-poly white hull with a blue boot stripe, teak cockpit, cabin, mast 14.2 m above the water, boom at 1.0 m above deck pivoting at the mast; the boom node rotates with `physics.boom`. Sails are ticket 05's; draw nothing for them yet.

## 6. Steps

1. `BoatConfig` and `.tres`; `SailCoeffs`; `Polars` with tests.
2. `BoatPhysics` forces and integration. Test helper `test_trimmer.gd`: each sub-step sets `main_sheet = clamp((|β°| − 15 − 5) / 85, 0, 1)`, `jib_sheet = clamp((|β°| − 14 − 8) / 57, 0, 1)`, and `rudder_target = clamp(−1.3 × heading_error − 1.6 × yaw_rate, ±35°)`.
3. Tests in section 7; tune the `.tres` knobs until they pass.
4. `hull_mesh.gd`, `player_boat.tscn`, add to the world; run the game and check the boat floats and heels in the debug wind (keys `[` `]` from ticket 03).

## 7. Tests

`tests/test_polars.gd`: `speed_kn(12, 90)` = 6.7; `(12, 52)` = 5.99 ± 0.01 (linear interpolation between the 42° beat point and 60°; was 6.08, which the table does not give); `(14, 90)` = 6.95; `(25, 90)` = 7.4; `(12, 30)` = 0; `best_upwind_twa(12)` in 40–48; `best_downwind_twa(12)` in 140–170.

`tests/test_boat_physics.gd` (flat water: set `Waves.config.amp_scale = 0` and restore after; wind from `Wind.new(seed, from, speed, 0.0)` with gustiness 0 so it is steady; `Wind.main` set to it; step 1/60):

- **Polar match** (spec acceptance): 12 kn TWS, trimmer holding TWA 52°, 90°, 135°, 165°: mean speed over the last 60 s of a 240 s run within ±10% of `Polars.speed_kn` (5.99, 6.7, 6.0, 5.0).
- **Speed cap:** with the reef the auto-reef rule would choose (reef 1 at TWS ≥ 16 kn, reef 2 at ≥ 21 kn), TWS 16, 20, 24 kn at TWA 60°, 90°, 120°: speed never exceeds 7.6 kn.
- **Overpowered:** 25 kn TWS, beam reach, full sail, sheets fixed at 0.1, helm PD active: heel exceeds 30° and the heading is pulled more than 15° toward the wind within 20 s (rounding up).
- **Irons:** 15 kn TWS, start head to wind (TWA 0) at 3 kn, rudder centred: speed under 0.3 m/s within 30 s.
- **Heel targets:** close-hauled (TWA 43°) full sail: 8–14° at 10 kn TWS, 18–25° at 16 kn.
- **Leeway and helm:** close-hauled at 16 kn: leeway 3–6°, mean rudder 2–6° toward leeward (weather helm), heel about 15–20°.
- **Standstill to speed:** from rest on a beam reach at 12 kn: 90% of polar speed (6.0 kn) reached in 30–60 s.
- **Tack:** close-hauled at 12 kn, rudder to 25° for the turn, sheets swapped by the trimmer: bow through the wind in 4–8 s, minimum speed 60–80% of the start, back to 90% within 15–30 s after the turn, heading change 85–100°.
- **Coasting:** 8 kn TWS at TWA 45°, at 6 kn, sheets fully eased (luffing), helm holding the heading: under 2 kn after 40–80 s.
- **Roll period:** in still air, set heel 10° and release: zero-crossing period 3–5 s, settles with at most 2 overshoots.
- **Floating:** with `Waves.time` frozen at sea_scale 1 and 7 (amp_scale back to default), after 3 s the boat's `vis_height` is within 5 cm of `Waves.height(pos)`; in flat water `vis_height` stays within 0.1 m of 0 for 60 s.
- **Sub-step invariance:** `step(1/60)` 600 times vs `step(1/15)` 150 times: final position within 1% of distance sailed.
- **Determinism and save:** `to_dict()` mid-run then `from_dict()` into a fresh object gives the same next 60 s exactly.
- **Signs:** positive `rudder_target` at 5 kn turns the heading clockwise; wind from starboard heels to port (negative heel) and puts the boom to port.

## 8. Quality gates

`tools/quality.sh` arrives with ticket 68; until then skip workflow step 6. Ticket 68 runs these on 04 (scenarios "triangle course", "standstill-to-speed", "tack and jibe"):

- Boat speed on every polar point within ±10% at 6, 12, 18 kn.
- Heel close-hauled full sail 8–14° at 10 kn, 18–25° at 16 kn; never above 30° with correct reefing.
- From standstill on a beam reach at 12 kn: 90% of polar speed in 30–60 s.
- Tack at 12 kn: bow through the wind in 4–8 s, speed loss 20–40%, back to 90% in 15–30 s, heading change 85–100°.
- Coasting from 6 kn with sails luffing: under 2 kn after 40–80 s.
- Leeway close-hauled 3–6°; weather helm 2–6° at 15° heel.
- Roll natural period 3–5 s, pitch 2–3 s, no bobbing above 0.1 m in flat water.
- Rubric "Boat motion": heel, pitch and roll look weighty, not twitchy or floaty; the boat slows visibly in a tack; no jitter on the mast tip at rest. Rubric "Water": the hull sits in the water (no floating, no clipping deeper than the waterline).

## 9. Out of scope

- Player input, the main hoist/reef state machine, jib backing and wing-on-wing rules, sail meshes, telltales, messages: ticket 05 (this ticket only exposes the fields).
- Motor thrust and prop wash: 06. Anchor rode: 07. Grounding: 19. Hull contact with docks and boats: 65.
- F5 live tuning panel: 67.

## 10. Done when

- [x] Every test in section 7 passes with the constants in `data/boat_config.tres`.
- [x] The boat floats, heels and sails in the running game with the debug wind keys.
- [x] No physics constant is hard-coded outside `BoatConfig`.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#04 Boat physics".

## Notes (ticket 71, 2026-12-05)

- **Polar beat angles widened** (`Polars.BEAT_TWA`, Yoeun's decision on 68's tack_heading): 6 kn 50°, 8 kn 48°, 10 kn 46°, 12 kn 45°, 16–20 kn 43° (were 45/44/43/42/42/43). `best_upwind_twa(12)` is now 45, so a tack turns about 90° (tack_jibe 86°). `BEAT_KN` unchanged.
- **Sail camber** (ticket 05's `SailCoeffs`, see its notes) raised the lift of a trimmed sail a little; `sail_lift_scale` 1.1 → 1.09 keeps `test_speed_cap` under 7.6 kn (24 kn reef 2 was 7.603).
- Measured with these values: test_standstill 32–33 s, test_coasting 44.6 s, 12 kn TWA 45 about 5.2 kn (polar 5.6), every section 7 test at its original tolerance.
- 68's `standstill` scenario now runs in steady wind as `test_standstill_to_speed` does (its gusts gave 27.8 s); the `coast` target moved from tack_jibe's 12 kn coast phase to its own `coast` scenario (8 kn, TWA 45, calm water, as `test_coasting`).
