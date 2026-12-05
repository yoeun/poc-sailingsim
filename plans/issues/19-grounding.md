# 19 Grounding on sand, coral, rock and land

Milestone: M3 Islands and navigation · Status: see README

## 1. Goal

The boat can run aground. On sand or mud it slides to a stop as the keel ploughs in, and the player can back off with the engine, by heeling the boat or by waiting for the tide, unless it drove on too hard. On coral or rock it stops with a jolt and the hull is damaged. Land is a hard wall. There is no game over. This ticket builds the contact model, the GROUNDED state, impact damage and the messages; what damage does afterwards (leak, pump, tow) is ticket 56.

## 2. Depends on

- 04: `BoatPhysics` (`pos`, `psi`, `u`, `v`, `yaw_rate`, `heel`, `external_forces`, `step()` with sub-steps of 1/240 s, `world_velocity()`, `config.draft_m` 1.70).
- 02: `Waves.height(p)` (water surface height at a point).
- 54: real `Seabed.depth(p)` (metres of water under the still-water surface at the current tide, negative on land), `Seabed.bottom(p)`, `Seabed.is_land(p)`. Tests use `Seabed.depth_override` / `bottom_override` (ticket 01).
- 12: `world.sim_step(dt)` order and the triangle scenarios' grounding check (replaced here).
- 65: `physics.hull_damage` (0–100). If 65 is not merged yet, add `var hull_damage: float = 0.0` to `BoatPhysics` here; 65 reuses it.
- 01: `Events.grounded(severity)`, `Events.message(text, kind)`.

## 3. Files

- `boat/grounding.gd` (class `Grounding`, RefCounted): contact samples, holding friction, restitution, state, damage, messages
- `boat/grounding_config.gd` (class `GroundingConfig`, Resource), `data/grounding_config.tres`
- `boat/boat_physics.gd`: add the two hooks below (`friction_limits`, `velocity_filters`); nothing else changes
- `world/world.gd`: create `Grounding` with the boat; no new step in `sim_step` (it runs inside `physics.step` through the hooks)
- `tests/sim/sim_runner.gd` / `tests/sim/scenario.gd` (ticket 12): replace the depth-sample grounding check with a listener on `Events.grounded`
- `tests/sim/telemetry.gd`: add columns `grounded` (0/1), `penetration_m`, `hull_damage`
- `tests/test_grounding.gd`

## 4. Interfaces

```gdscript
# boat/boat_physics.gd additions
# Called once per sub-step, before integration. Returns Vector2(F_max newtons, N_max newton-metres):
# Coulomb friction against ground (not water) that can only slow the boat, never push it.
var friction_limits: Array[Callable] = []    # func(h: float) -> Vector2
# Called once per sub-step, after integration and before position update. Receives and returns
# the boat's velocity over ground in world (x, z). Used for impacts and the land wall.
var velocity_filters: Array[Callable] = []   # func(vel: Vector2, h: float) -> Vector2
```

```gdscript
# boat/grounding_config.gd
class_name GroundingConfig extends Resource
@export var keel_x: float = 0.0          # sample positions, metres forward of CoG (boat frame)
@export var keel_draft: float = 1.70
@export var bow_x: float = 4.6
@export var bow_draft: float = 0.5
@export var rudder_x: float = -4.2
@export var rudder_draft: float = 1.4
@export var hold_soft_n_per_m: float = 10000.0   # sand, mud, weed
@export var hold_hard_n_per_m: float = 20000.0   # coral, rock, land (after first contact)
@export var yaw_lever_m: float = 2.0             # yaw friction = F_max × lever
@export var restitution_hard: float = 0.1        # coral/rock: velocity into the slope kept on first contact
@export var clear_after_s: float = 1.0           # GROUNDED clears after no contact for this long
@export var dmg_soft_per_mps: float = 4.0        # damage points per m/s of impact speed, sand/mud/weed
@export var dmg_hard_per_mps: float = 12.0       # coral/rock/land
@export var dmg_grind_per_s: float = 0.3         # coral/rock while still moving in contact (was 1.0, see Tests note)
@export var moving_mps: float = 0.05             # below this the boat counts as stopped
```

```gdscript
# boat/grounding.gd
class_name Grounding extends RefCounted
enum State { AFLOAT, GROUNDED }
signal state_changed(state: State)
var config: GroundingConfig
var state: State = State.AFLOAT
var in_contact: bool = false          # any sample in contact this sub-step
var penetration: float = 0.0          # deepest sample's penetration, metres (0 when afloat)
var bottom_kind: Seabed.Bottom        # bottom under the deepest sample
var grounded_time: float = 0.0        # sim seconds since entering GROUNDED (ticket 56 reads it for the tow offer)
func _init(physics: BoatPhysics, cfg: GroundingConfig) -> void   # registers its hooks on physics
func samples() -> Array[Dictionary]   # [{ "name": &"keel", "p": Vector2, "draft_eff": float, "depth": float, "pen": float }]
```

## 5. Behaviour

**Samples** (every sub-step, inside the `friction_limits` callable). Three points on the boat's centreline, at boat-frame x = `keel_x`, `bow_x`, `rudder_x`; world position `p = pos + x × f` with `f = (sin ψ, −cos ψ)`. Effective draft: `draft_eff = draft × cos(heel)` (heeling 20° lifts the keel tip 1.7 × (1 − cos 20°) = 0.10 m). Local water: `water = Seabed.depth(p) + Waves.height(p)` (set `Waves.time` to the sub-step time as ticket 04 does). Penetration `pen = draft_eff − water`; a sample is in contact when `pen > 0`. The deepest sample (largest `pen`) sets `penetration` and `bottom_kind = Seabed.bottom(p)` at that sample. A rising tide raises `Seabed.depth` and so reduces penetration directly.

**Holding friction.** While any sample is in contact: `F_max = k × penetration`, with `k = hold_soft_n_per_m` (10,000 N/m) on SAND, MUD, WEED, and `hold_hard_n_per_m` (20,000 N/m) on CORAL, ROCK, LAND. `N_max = F_max × yaw_lever_m`. Return `Vector2(F_max, N_max)`; with no contact return `Vector2.ZERO`. It is kinetic and static alike: it holds a stopped boat against wind, waves and engine thrust up to `F_max`, and slows a moving one. Driving further up a slope deepens penetration, so the boat stops itself; there is no fixed deceleration.

**How `BoatPhysics.step` applies friction** (add to the sub-step, after all forces are summed and the trial velocities are computed by the existing semi-implicit Euler, before the position update):
- Sum all `friction_limits` results into `(F, N)`.
- Ground velocity in the boat frame is `(u, v)` (already over ground in ticket 04). If `|(u, v)| > 0`: `d = (u, v) / |(u, v)|`; `u -= h × F × d.x / m_u`, `v -= h × F × d.y / m_w` (m_u = m × 1.06, m_w = m × 1.65 as ticket 04), and each component is clamped so it does not change sign within this sub-step (friction stops, never reverses).
- Yaw: `yaw_rate` moves toward 0 by `h × N / yaw_inertia`, clamped at 0.
- Because the clamp is applied to the trial velocity (which already includes this sub-step's engine, sail and wind forces), a boat whose other forces are below `F_max` stays exactly still: static friction with no creep.

**State.** `AFLOAT → GROUNDED` when any sample comes into contact while the boat's ground speed `|world_velocity()|` ≥ `moving_mps` (0.05 m/s), or when contact persists for 1 s at any speed (a falling tide settling the boat). `GROUNDED → AFLOAT` when no sample has been in contact for `clear_after_s` (1 s of sim time). `grounded_time` counts sim seconds in GROUNDED and resets to 0 on AFLOAT. Emit `state_changed` on each change.

**First contact** is the sub-step in which state goes AFLOAT → GROUNDED. At first contact:
- Impact speed `s_imp = |world_velocity()|` (m/s, horizontal).
- Emit `Events.grounded(clamp(s_imp / 3.0, 0, 1))` (spec M18).
- Soft bottom (SAND, MUD, WEED): `hull_damage += s_imp × dmg_soft_per_mps` (3 kn = 1.54 m/s → 6%). Message `Events.message(tr("Touched bottom (%s)") % tr(bottom name lower-case), &"warning")`, e.g. "Touched bottom (sand)". No damage when `s_imp < moving_mps`.
- Hard bottom (CORAL, ROCK): restitution in the next `velocity_filters` call: let `n` be the up-slope unit vector at the deepest sample, `n = −∇depth / |∇depth|` from central differences of `Seabed.depth` at ±2.5 m (if `|∇depth|` < 1e-4 use the boat's velocity direction). `vn = vel · n`; if `vn > 0`: `vel -= (1 − restitution_hard) × vn × n` (keeps 10% of the velocity into the slope). `hull_damage += s_imp × dmg_hard_per_mps` (4 kn = 2.06 m/s → 24.7%). Message `"Hard aground on %s! Hull damage %d%%"` (alarm), e.g. "Hard aground on coral! Hull damage 18%", with the TOTAL damage rounded.
- Clamp `hull_damage` to 0–100.

**Grinding.** While GROUNDED, in contact, on CORAL or ROCK and moving faster than `moving_mps`: `hull_damage += dmg_grind_per_s × h` per sub-step.

**Land** (bottom LAND, or `Seabed.is_land(p)` at the keel sample): treated as rock with the velocity into the slope set to 0 every sub-step it is in contact (the "hard stop"), through `velocity_filters`. If the keel sample's own position is on land after the position update, move `pos` back along `−n` by up to 0.5 m per sub-step until it is not (never teleport further).

**Wave bumping.** Contact that comes and goes with waves while GROUNDED adds no new impact damage; only grinding on hard bottoms adds damage.

**Messages are rate-limited** by the HUD event bar (same key at most every 6 s). Messages go through `tr()`.

**Getting off** (all emerge from the rules; nothing special-cased): full astern (1,300 N at 0 kn, ticket 06) exceeds the hold only while `penetration < 1300 / 10000 = 0.13 m` on sand; heeling to 20° reduces penetration by 0.10 m; the tide reduces it directly.

**Ticket 12 replacement.** Delete the triangle scenario's "any `Seabed.depth` sample under 1.7 m" check; instead the scenario connects `Events.grounded` and fails on any emission. Behaviour targets: triangle scenarios have 0 grounding events.

## 6. Steps

1. `GroundingConfig` + `.tres`; the two hooks in `BoatPhysics` with a test that an empty hook list changes nothing (existing ticket 04 tests still pass bit-for-bit).
2. `Grounding`: samples, friction, state, first-contact damage, messages.
3. Hard bottoms: restitution, grinding, land wall.
4. Wire into `world.gd`; replace ticket 12's check; telemetry columns.
5. Tests.

## 7. Tests

`tests/test_grounding.gd`. Setup for all slope tests: calm water (`Waves` sea_scale 0), no wind (`Wind.main` TWS 0), sails down, boat heading north (ψ = 0) at z = 0. `Seabed.depth_override = func(p): return 1.70 + p.y / 50.0` (1:50 slope rising to the north; −Z is north, so depth falls as z goes negative), `bottom_override` returns SAND (or CORAL where stated). Start the boat 10 m south of the contact line (z = +10) at the stated speed with `u` set directly; throttle 0 unless stated. dt = 1/60.

Impact-speed cases (1.5 kn on sand, coral at 4 kn) start 1 m south of the contact line (z = +1) instead of 10 m (build note #19): a 10 m coast loses about 7% of the speed to hull drag before contact, which put the severity and first-contact damage outside their tolerances (0.239 vs 0.26 ± 0.02; 23.1% vs 24.7 ± 0.5). Damage and severity are per impact speed, so the start moved, not the expectations.

- **1.5 kn onto sand** (u = 0.77 m/s): stops (|vel| < 0.01 m/s) within 30 s; `penetration` < 0.13 m; damage 3.1% ± 0.3; one `Events.grounded` with severity 0.26 ± 0.02; message "Touched bottom (sand)". Then full astern (throttle −1): AFLOAT within 20 s.
- **3.5 kn onto sand, coasting** (u = 1.80 m/s): stops with `penetration` 0.20 ± 0.04 m (> 0.13). Full astern alone for 60 s: still GROUNDED. Reset to the stopped state; full astern with heel held at 20° (test adds an external force Callable that returns `M_roll` from a PD controller holding heel at 20°): AFLOAT within 30 s. Reset; raise the water 0.3 m (wrap the override: depth + 0.3) then full astern: AFLOAT within 20 s.
  - Note for the spec: the spec's acceptance uses 5 kn here, but with this ticket's mass and resistance 5 kn coasting gives about 0.25 m of penetration, which 20° of heel (−0.10 m) cannot bring under 0.13 m. 4 kn keeps the intent (too deep for the engine alone, heel or tide frees it). Planning updates the spec to 4 kn.
  - Build note (#19): 4 kn was estimated with m_u = m × 1.06, but `data/boat_config.tres` has `added_mass_surge = 0.6` (m_u = m × 1.6), so the boat ploughs further: 4 kn from 10 m stops at 0.234 m, and 20° of heel (−0.10 m) leaves 0.13 m, still held by the engine-only limit. 3.5 kn stops at about 0.20 m and keeps the intent (engine alone can't, heel or tide can). The spec should say 3.5 kn.
- **Static hold:** stopped at 0.10 m penetration on sand, throttle +0.3 ahead (about 600 N): the boat moves less than 0.01 m in 60 s.
- **Clear timing:** after backing off, state becomes AFLOAT 1.0 s (± one tick) after the last contact.
- **Coral at 4 kn** (bottom CORAL, u = 2.06): first contact damage 24.7% ± 0.5, total under 27% after it stops (grinding; build note #19: after the impact keeps 10% of the speed, the hard hold of 20,000 N/m × a penetration that starts near 0 needs about 6 s to stop the boat on the 1:50 slope, so `dmg_grind_per_s` 1.0 gave 30.5% in total; it is 0.3 now, about 1.8 points of grinding), state GROUNDED, message starts "Hard aground on coral! Hull damage", velocity into the slope right after impact ≤ 10% of before.
- **Land wall:** `bottom_override` returns LAND for z < 0 and depth −1 there; boat at 2 m/s heading north: the keel sample never goes past z = −0.5; no NaN.
- **Falling tide:** stopped boat, water lowered from 0.1 m above the keel to 0.05 m below over 10 s: becomes GROUNDED without impact damage.
- **Heel lifts the keel:** with heel 20°, `samples()` keel `draft_eff` = 1.597 ± 0.001.
- **No contact, no change:** a run in 50 m water gives the same final state as with `Grounding` not created (bit-identical over 600 ticks).
- **Triangle check:** `triangle_12` passes using the `Events.grounded` listener (no emissions).

## 8. Quality gates

Behaviour (gate 2): `tools/quality.sh --only behaviour` — the triangle scenarios report `grounding_events = 0` (add the target `grounding_events == 0` to `QualityTargets` if ticket 68 hasn't). No visual change, so no rubric run.

Build note (#19): `tools/quality.sh` does not exist yet (ticket 68), so this gate is deferred to 68: the `grounding_events` target row is in ticket 68's Behaviour targets table, and `TriangleRun` writes `grounding_events` into each scenario's JSON. Meanwhile `tools/check.sh` fails any triangle run with a grounding event.

## 9. Out of scope

- Leak, hull water, pump, speed loss from water, tow and repair: 56. Shallow alarms and the depth number: 20. Docks and boats: 65. Tide model: 39. Grounding sounds: 26 (listen to `Events.grounded`). Camera shake on grounding: 70.

## 10. Done when

- [x] All tests above pass and earlier tests still pass.
- [x] Playing in the tropical region: sailing onto a beach stops the boat with "Touched bottom (sand)"; hitting the reef at Turtle Reef shows "Hard aground on coral!" with damage. (Checked headless in the World scene with the tropical region, engine full ahead: Turtle Reef from four sides gives "Hard aground on coral! Hull damage 35–36%"; Cay A from east and west gives "Touched bottom (sand)"; from north and south the keel reaches a LAND bottom pixel first and gives "Hard aground on land!".)
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#19 Grounding on sand, coral, rock and land".
