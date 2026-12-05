# 06 Auxiliary motor

Milestone: M1 Core sailing · Status: see README

## 1. Goal

The boat has a small inboard diesel for calms, getting out of irons, harbours and anchoring. The player starts and stops it with A and moves the throttle lever with the D-pad through six steps from full astern to full ahead. It pushes the boat to about 6 kn, steers at low speed thanks to prop wash over the rudder, walks the stern to port in reverse like a real right-handed prop, burns fuel, and shows itself on the HUD as a small pill that becomes a throttle box while it runs.

## 2. Depends on

- 04: `BoatPhysics.external_forces`, `rudder_inflow_extra`, `u`, water-relative speed, the boat scene.
- 10: actions `engine` (A, keyboard M), `throttle_up` / `throttle_down` (D-pad, ↑/↓), input contexts (A means Dock in the Dock prompt context; ticket 10 routes it).
- 11 is NOT required: if the HUD frame from ticket 11 exists, add the engine pill to it; otherwise ticket 11 adds it using this ticket's signals. (Ticket 11 depends on 04, 05, 10, so build order puts 06 first; ticket 11's steps include the engine pill.)

## 3. Files

- `sim/motor_config.gd` (class `MotorConfig`), `data/motor_config.tres`
- `boat/motor.gd` (class `Motor`, Node, child of `PlayerBoat`)
- `boat/motor_fx.gd` (class `MotorFx`, exhaust puffs and prop wash foam)
- `data/text/en.csv` (keys below)
- `tests/test_motor.gd`

## 4. Interfaces

```gdscript
class_name MotorConfig extends Resource
@export var thrust_ahead_n: float = 2400.0      # tuning knob 2000–2800
@export var thrust_astern_n: float = 1300.0
@export var free_speed_mps: float = 4.5          # thrust ahead falls linearly to 0 at this water speed
@export var prop_x_m: float = -3.4
@export var prop_wash_mps: float = 2.5           # × throttle, added to the rudder inflow (ahead only)
@export var prop_wash_fade_mps: float = 1.5      # wash fades linearly to 0 at this water speed
@export var prop_walk_fraction: float = 0.15     # astern side force, stern to port
@export var steps: PackedFloat32Array = [-1.0, -0.5, 0.0, 0.33, 0.66, 1.0]
@export var lever_rate: float = 0.8              # per second
@export var start_time_s: float = 2.0
@export var stop_time_s: float = 1.0
@export var tank_l: float = 80.0
@export var burn_full_lph: float = 3.0
@export var idle_rpm: float = 800.0
@export var max_rpm: float = 3000.0
```

```gdscript
class_name Motor extends Node
enum State { OFF, STARTING, RUNNING, STOPPING }
signal state_changed(state: State)
signal throttle_changed(step_index: int, throttle: float)
var physics: BoatPhysics
var cfg: MotorConfig
var state: State = State.OFF
var step_index: int = 2          # index into cfg.steps; 2 = neutral
var throttle: float = 0.0        # actual, follows the lever at lever_rate
var fuel_l: float = 80.0
var engine_hours: float = 0.0    # sim seconds / 3600
var input_enabled: bool = true
func cmd_toggle() -> void        # A
func cmd_step(delta_steps: int) -> void   # +1 up / -1 down
func cmd_set_step(index: int) -> void     # auto-sail and docking
func rpm() -> float
func lever() -> float             # the lever's value, cfg.steps[step_index]
func effective_throttle() -> float  # throttle while RUNNING, else 0
func prop_wash(t: float, u_w: float) -> float
func tick(dt: float) -> void
func to_dict() -> Dictionary     # state (STARTING saves as OFF, STOPPING as OFF), step_index, throttle, fuel_l, engine_hours
func from_dict(d: Dictionary) -> void
```

## 5. Behaviour

- **Start/stop (A, keyboard M):** OFF → STARTING for 2 s → RUNNING. RUNNING → STOPPING for 1 s → OFF. It won't start with the lever out of neutral: message "Throttle to neutral to start" (warning). It won't start with no fuel: "Out of fuel". A during STARTING or STOPPING is ignored.
- **Lever (D-pad up/down, ↑/↓):** moves one step through −1, −0.5, 0, 0.33, 0.66, 1; the lever can move with the engine off (it just gives no thrust). The actual `throttle` follows the lever's value at 0.8 per second. While not RUNNING the effective throttle for thrust is 0.
- **Thrust** (a Callable added to `physics.external_forces`), along the boat axis at the prop (x = −3.4 m, so no yaw from the main thrust):
  - ahead (`throttle > 0`): `F_u = 2400 × throttle × max(0, 1 − u_w / 4.5)` where `u_w` is speed through the water. This gives about 6 kn at full in flat water (resistance at 6 kn is about 780 N).
  - astern (`throttle < 0`): `F_u = −1300 × |throttle|`; **prop walk**: side force `F_w = −0.15 × 1300 × |throttle|` (to port) at x = −3.4, so `N = −3.4 × F_w` (the stern kicks to port, the bow to starboard).
- **Prop wash:** while RUNNING and ahead, `physics.rudder_inflow_extra = 2.5 × throttle × max(0, 1 − u_w / 1.5)` m/s, so the boat steers at zero speed ahead. 0 otherwise. Set inside the thrust Callable, so every sub-step sees the current speed. (Build of 06: a constant 2.5 m/s wash made the powered full-rudder turning circle 5.7 m, under one boat length, because the boat slows to about 1.8 kn in the turn and the wash then dominates the rudder; with the fade the wash is gone above 1.5 m/s and the steady circle is the hull's own, 19.7 m at 4 kn, while steering from rest still turns 43° in 5 s. 19.7 m sits at the low edge of 2–3 boat lengths: it is set by `BoatConfig.yaw_damp_lin`/`yaw_damp_quad` (5000/15000 since ticket 04; 15000/15000 gives about 24 m) — ticket 68 should look at it.)
- **Fuel:** while RUNNING, `fuel_l −= 3.0 × |throttle| / 3600 × dt` (dt in sim seconds). At 0: the engine stops (STOPPING → OFF) with "Out of fuel" (alarm). Refuelling at fuel docks ($2/L) is ticket 23/24.
- **Engine hours** accumulate while RUNNING.
- **rpm** = 800 + 2200 × |throttle| when RUNNING, else 0.
- **Messages:** "Engine starting", "Engine running", "Engine off", "Throttle to neutral to start", "Out of fuel" (keys `MSG_ENGINE_STARTING`, `MSG_ENGINE_ON`, `MSG_ENGINE_OFF`, `MSG_THROTTLE_NEUTRAL`, `MSG_OUT_OF_FUEL`).
- **Input contexts:** in the Dock prompt context A means Dock and the engine cannot be toggled (ticket 10 routes A elsewhere). During an automated sequence (docking, cast off, auto-anchor) all motor inputs are ignored. Engine and throttle inputs are always obeyed while auto-sail is on (auto-sail only takes the engine when it needs it: irons, no wind, docking; ticket 08).
- **Effects** (`motor_fx.gd`): while RUNNING, an exhaust puff (small grey low-poly particle, 0.3 m, rises 0.5 m and fades in 1.5 s) at the transom (x = −4.8, y = 0.4, 0.6 m to port) every 0.6 s; prop wash foam (white particles spreading behind the stern for 8 m) while |throttle| > 0.3.
- **HUD** (if `ui/hud` from ticket 11 exists, otherwise ticket 11 builds this): a small pill at bottom centre "Engine off · A start". While RUNNING it becomes a throttle box in the same spot: a dial from full astern (left) through neutral (top) to full ahead (right) with the needle at the lever step, D-pad up/down chips, rpm and fuel litres. Neither covers the middle third of the screen beyond the bottom strip.

## 6. Steps

1. `MotorConfig`, `Motor` state machine and lever; thrust Callable registered on `physics` in `_ready`.
2. Tests; tune `thrust_ahead_n` and `free_speed_mps` if the speed tests fail.
3. Effects; HUD pill if ticket 11 is done.

## 7. Tests (`tests/test_motor.gd`)

Flat water, no wind (`Wind` with speed 0), sails down (`main_hoist = 0`, `jib_furl = 0`).

- **Top speed** (spec): full ahead from rest reaches 5.8–6.2 kn in under 40 s and settles at 6.0 ± 0.3 kn.
- **Prop walk** (spec): full astern from rest, rudder centred: after 10 s the heading has turned clockwise (stern to port) by more than 10°.
- **Start in gear** (spec): lever at 0.33, `cmd_toggle()` → state stays OFF and the neutral message is sent.
- **Timings:** start 2 s, stop 1 s; lever from 0 to 1 (3 steps up) reaches `throttle` 1.0 after 1.25 s.
- **Turning circle:** full ahead, rudder 35°: steady turning diameter 19.5–29.3 m (2–3 boat lengths of 9.75 m).
- **Stopping:** at 5 kn ahead, lever to full astern: stopped within 29.3 m (3 boat lengths).
- **Steering at rest:** from rest, full ahead and rudder 35°: heading changes more than 20° in the first 5 s.
- **Fuel:** 1 h of sim time at full → 3.0 L used ± 0.01; at 0 the engine stops with the message.
- **Save:** `to_dict()` / `from_dict()` keeps state, lever, throttle, fuel, hours.

## 8. Quality gates

`tools/quality.sh` arrives with ticket 68; until then skip workflow step 6. Ticket 68 runs these on 06 (scenario "turning circle"): 6 kn ± 0.3 at full throttle in flat water; turning circle under power 2–3 boat lengths; stops from 5 kn in full astern within 3 boat lengths. Knob: `thrust_ahead_n` 2,000–2,800 N.

## 9. Out of scope

- Engine sound: ticket 26. Fuel dock purchases: tickets 23/24. Battery switch and engine start depending on it: ticket 60.
- Auto-sail use of the engine: ticket 08. Docking under power: tickets 23 and 58.

## 10. Done when

- [x] All tests pass.
- [x] In the running game A starts and stops the engine, the D-pad moves the lever, the boat motors, prop walks in reverse, and puffs and foam show.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#06 Auxiliary motor".
