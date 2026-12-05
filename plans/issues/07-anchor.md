# 07 Anchor

Milestone: M1 Core sailing · Status: see README

## 1. Goal

The player can anchor anywhere the water is the right depth: drop the anchor with the D-pad, let the boat fall back and pay out rode, watch it set, and lie safely, or drag if the scope is short, the bottom is poor or the wind gets up. The anchor panel shows rode, scope and state; an alarm fires if the anchor drags or the boat leaves its swing circle. Raising brings the rode in with the windlass. Auto-anchoring (the whole sequence done for the player) is ticket 08; this ticket builds the anchor itself and its manual controls.

## 2. Depends on

- 01: `Seabed.depth()`, `Seabed.bottom()`, `Seabed.holding_factor()` and the test overrides `Seabed.depth_override` / `bottom_override`; `Events.anchor_state_changed`; `Clock`.
- 04: `BoatPhysics.external_forces` (rode tension), position, velocity, windage (the load on the rode).
- 10: action `anchor` (D-pad left, keyboard N) with tap and a 1 s hold; contexts (in a Marina approach D-pad left means "previous berth" and anchoring is not possible; during automated sequences anchor input is ignored).
- 11 optional: if the HUD frame exists, add the anchor panel; otherwise ticket 11 adds it from this ticket's signals.

## 3. Files

- `sim/anchor_config.gd` (class `AnchorConfig`), `data/anchor_config.tres`
- `boat/anchor.gd` (class `Anchor`, Node, child of `PlayerBoat`)
- `boat/anchor_visual.gd` (rode catenary, anchor, buoy, anchor ball, anchor light)
- `ui/hud/anchor_panel.gd`, `ui/hud/anchor_panel.tscn` (only if ticket 11's HUD exists; else ticket 11 builds them)
- `data/text/en.csv`
- `tests/test_anchor.gd`

## 4. Interfaces

```gdscript
class_name AnchorConfig extends Resource
@export var rode_total_m: float = 55.0          # 15 m chain + 40 m nylon
@export var max_speed_to_drop_mps: float = 1.0
@export var min_extra_depth_m: float = 0.5      # can't drop shallower than draft + this
@export var target_scope: float = 5.0
@export var set_time_s: float = 8.0
@export var set_min_scope: float = 1.5
@export var base_holding_n: float = 6500.0
@export var stretch_n_per_m: float = 4000.0
@export var damping_n_s_per_m: float = 2500.0
@export var drag_divisor_n: float = 4000.0
@export var drag_max_mps: float = 0.6
@export var let_out_step_m: float = 5.0
@export var windlass_mps: float = 1.2
@export var windlass_max_pull_n: float = 1500.0
@export var windlass_max_boat_mps: float = 0.5
@export var breakout_scope: float = 1.05
@export var bow_x_m: float = 4.7
@export var bow_height_m: float = 1.1
@export var stall_hint_s: float = 20.0
@export var stall_give_up_s: float = 60.0
@export var drag_clear_s: float = 5.0          # added in the build: "dragging clears after 5 s"
@export var swing_margin_m: float = 5.0        # added in the build: swing radius = rode + LOA + this
```

```gdscript
class_name Anchor extends Node
enum State { UP, DROPPING, SET, RAISING }
signal state_changed(state: State, dragging: bool)
signal alarm(kind: StringName)          # &"dragging", &"swing_circle"
var physics: BoatPhysics
var cfg: AnchorConfig
var state: State = State.UP
var dragging: bool = false
var paused: bool = false                # DROPPING or RAISING paused by a tap
var anchor_pos: Vector2                 # on the seabed (x, z)
var rode_out: float = 0.0
var rode_target: float = 0.0
var input_enabled: bool = true
func cmd_tap() -> void                  # D-pad left tap
func cmd_hold() -> void                 # D-pad left held 1 s
func depth_at_anchor() -> float
func scope() -> float                   # rode_out / depth_at_anchor()
func holding_force() -> float
func tension() -> float
func swing_radius() -> float            # rode_out + 9.75 + 5
func tick(dt: float) -> void
func to_dict() -> Dictionary            # state, dragging, paused, anchor_pos, rode_out, rode_target, timers
func from_dict(d: Dictionary) -> void
# Added in the build (used by tickets 08, 11, 20):
signal player_used(task: StringName)    # &"anchor" on any anchor button input (ticket 08 hand task)
var hint: String                        # panel hint key: MSG_MOTOR_ASTERN_SET, MSG_LET_OUT_MORE, MSG_MOTOR_TO_ANCHOR or ""
func bow() -> Vector2                   # bow roller (x, z)
func is_broken_out() -> bool            # RAISING and the anchor is off the bottom (no rode force)
```

## 5. Behaviour

**States:** UP → DROPPING → SET → RAISING → UP, with `dragging` a flag on SET. `Events.anchor_state_changed(state)` and `state_changed` on every change.

**Inputs (D-pad left, keyboard N):**

| State | Tap | Hold 1 s |
| --- | --- | --- |
| UP | drop (checks below) | nothing |
| DROPPING | stop paying out / resume | raise |
| SET (or dragging) | let out 5 m more; at 55 m: "All 55 m of rode is out" | raise |
| RAISING | pause / resume the windlass | nothing |

There is no shortening in v1. In Cruise, any anchor input hands the anchor task to the player (auto-sail stops managing it; ticket 08).

**Dropping (UP + tap):**

- Speed over ground must be under 1.0 m/s, else "Too fast to anchor, slow below 2 kn".
- Depth at the bow must be at most `rode_total / 3` (18.3 m), else "Too deep to anchor here (max 18 m)"; and at least draft + 0.5 m (2.2 m), else "Too shallow to anchor".
- The anchor falls to the seabed at the bow's position (`pos + forward × 4.7`). `rode_target = min(5 × depth, 55)`. Rode pays out as the boat drifts back: each tick `rode_out = clamp(distance3D(bow, anchor), rode_out, rode_target)`, where distance3D uses the horizontal distance and the depth plus the bow height (1.1 m).
- If `rode_out` has not grown for 20 s while still below `rode_target`, show "Motor astern gently to set the anchor" (HUD panel hint). After 60 s without progress, stop paying out and run the set check with whatever is out.
- **Set check:** at least 8 s since the drop, paying out stopped (target reached, tap, or 60 s stall), and `rode_out > 1.5 × depth` → SET, message "Anchor set. Scope 5.0:1" (scope with one decimal). If `rode_out ≤ 1.5 × depth` it stays DROPPING with "Let out more rode" until the player taps to resume.

**Rode force** (a Callable in `physics.external_forces`, active in DROPPING, SET and RAISING): horizontal distance from bow to anchor `d_h`; effective horizontal length `L = sqrt(max(rode_out² − depth², 0))`; stretch `s = max(0, d_h − L)`; closing speed `c = d(d_h)/dt` (positive when moving away); tension `T = s × 4000 + max(c, 0) × 2500` when `s > 0`, else 0. The force on the boat is `T` horizontally from the bow toward the anchor, applied at x = +4.7 (so the boat swings head to wind).

**Holding and dragging:** `holding = 6500 × holding_factor(bottom at anchor) × scope_factor`, `scope_factor = clamp((scope − 1) / 4, 0.15, 1.0)`; bottom factors sand 1.0, mud 0.8, coral 0.4, rock 0.25, weed 0.5. If `T > holding` while SET: the anchor moves toward the bow at `min((T − holding) / 4000, 0.6)` m/s; `dragging = true`; alarm sound (ticket 26 hooks `alarm`), message "Anchor dragging! Let out more rode or motor up to it" (alarm); passage mode ends (ticket 55 listens). `dragging` clears after `T ≤ holding` for 5 s.

**Swing circle alarm:** radius = rode_out + 9.75 + 5 m around the anchor; while SET, if the bow leaves it, emit `alarm(&"swing_circle")` and message "Anchor alarm: boat outside the swing circle" (alarm). Re-arms when the bow is back inside.

**Raising (hold 1 s):** RAISING from any state (dragging included). The windlass reduces `rode_out` at 1.2 m/s. It pulls the boat toward the anchor (through the rode tension) at most 0.5 m/s of closing speed and with tension at most 1,500 N: if keeping up the rate would need more than 1,500 N, the windlass pauses with "Motor toward the anchor" (warning) and resumes when tension drops under 1,500 N. (Build note: while the rode is slack the windlass takes it in at 1.2 m/s; while taut it hauls at `0.5 × (1 − T / 1500)` m/s, so the windlass alone never snatches past 1,500 N and the pause comes from wind or surge load. In 25 kn the gust surges pause it and it then creeps in; with the engine at 0.33 it completes much faster.) When `rode_out < 1.05 × depth` the anchor breaks out ("Anchor up" after the last `depth` metres come in at 1.2 m/s), the force stops, the buoy is stowed, state UP.

**Low tide warning:** if a tide function exists (`Waves.tide_height_fn` from ticket 39), the anchor panel warns "Will touch bottom at low tide" when the predicted lowest water over the next 12 game hours is under draft + 0.5 m. Until then skip. GROUNDED and SET can both be true and both apply (ticket 19).

**Messages and keys:** `MSG_TOO_FAST_ANCHOR`, `MSG_TOO_DEEP_ANCHOR`, `MSG_TOO_SHALLOW_ANCHOR`, `MSG_ANCHOR_DROPPING`, `MSG_ANCHOR_SET` (with `%.1f` scope), `MSG_LET_OUT_MORE`, `MSG_MOTOR_ASTERN_SET`, `MSG_RODE_ALL_OUT`, `MSG_ANCHOR_DRAGGING`, `MSG_SWING_ALARM`, `MSG_MOTOR_TO_ANCHOR`, `MSG_ANCHOR_UP`, `MSG_LOW_TIDE_WARN`.

**Anchor panel** (above the left column; only while not UP): rode out "32 m", scope "4.6:1" against the 5:1 target (bar), state ("Dropping", "Set", "Dragging!", "Raising"), and a 2-minute depth trend graph (sampled every 2 s). The round depth chart below it stays the same dial and zooms to 150 m radius while anchored, with the drop spot and swing circle (ticket 20 draws them; this ticket exposes `anchor_pos` and `swing_radius()`).

**Visuals:** chain and rode as a catenary line from the bow roller (x = 4.7, y = 1.1) to the anchor on the seabed (sag from the slack `L − d_h`; straight when taut); a small low-poly anchor on the bottom; an orange anchor buoy on the surface above it with a trip line; while SET, a black anchor ball hoisted in the foretriangle (4 m up) by day and a white all-round light at the masthead by night (night = `Clock.time_of_day()` outside 06:00–18:00 until ticket 14 provides sun elevation; then sun below −6°). At anchor the sidelights and stern light are off (ticket 30 reads `state`).

## 6. Steps

1. `AnchorConfig`, `Anchor` state machine and input table.
2. Rode force Callable, holding, dragging, swing alarm.
3. Raising with the windlass limits.
4. Tests (use `Seabed.depth_override` / `bottom_override`).
5. Visuals; anchor panel if ticket 11 is done.

## 7. Tests (`tests/test_anchor.gd`)

- **Set** (spec): 5 m of sand, wind 12 kn steady, sails down, boat drifting back at 0.5 m/s: tap → ends SET with scope ≥ 4.8:1.
- **Drag** (spec): 30 kn wind from `Wind` with gustiness 1.3 (stormy) over coral, rode limited to give 3:1: drags within 2 min (`dragging` true).
- **Raise** (spec): from SET in 5 m sand, light wind: hold → RAISING → UP; buoy stowed; `rode_out` 0.
- **Too fast:** SOG 1.5 m/s → message, state UP. **Too deep:** 25 m → message. **Too shallow:** 2.0 m → message.
- **Let out:** SET at 25 m, tap → target 30 m and the boat falls back; at 55 m a tap shows the all-out message.
- **Swing alarm:** move the boat 20 m beyond the radius → `alarm(&"swing_circle")` once.
- **Windlass limit:** in 25 kn, raising with no engine pauses with the "Motor toward the anchor" message; with the engine ahead at 0.33 it completes.
- **Stall hint:** in no wind, drop in 5 m: after 20 s the hint shows; after 60 s it runs the set check.
- **Save:** `to_dict` / `from_dict` in SET with dragging restores everything; the next 60 s match.

## 8. Quality gates

None of the section 36 targets apply. (`tools/quality.sh` is not needed for this ticket.)

## 9. Out of scope

- Auto-anchor sequence and auto-sail raising the anchor before sailing: ticket 08.
- Depth chart zoom and swing circle drawing: ticket 20. Anchor sounds: ticket 26. Nav light switching: ticket 30. Tides: ticket 39. Anchoring logbook tick: ticket 42.

## 10. Done when

- [x] All tests pass.
- [x] In the running game (with a test `Seabed.depth_override` of 6 m sand from a debug key or the triangle scene) the anchor drops, sets, holds, drags in strong wind, alarms, and raises. (Debug key F9 in world.gd toggles 6 m of sand everywhere; checked with a scripted headless run of world.tscn: drop, set at 5.0:1, drag over rock in 32 kn, raise to "Anchor up".)
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#07 Anchor".
