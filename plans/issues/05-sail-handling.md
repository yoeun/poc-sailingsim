# 05 Sail handling, main state machine, sail visuals

Milestone: M1 Core sailing · Status: see README

## 1. Goal

The player sails the boat by hand: steer with the stick, trim and ease the main and jib with the triggers and bumpers, roll the jib in and out, hoist, reef and drop the main, back the jib to heave to, and pole the jib out wing-on-wing on a run. The sails look right: they fill and belly, flog when luffing, swing across in a tack or jibe, shrink with each reef, and the telltales, masthead Windex and stern flag show the wind the way they do on a real boat. The game calls out tacks, jibes, crash jibes, luffing, irons and over-heeling.

## 2. Depends on

- 04: `BoatPhysics` fields (`rudder_target`, `main_sheet`, `jib_sheet`, `jib_furl`, `main_hoist`, `reef`, `main_lift_enabled`, `jib_side_mode`, `jib_poled`, outputs `awa`, `twa`, `main_aoa`, `jib_aoa`, luff/stall flags, `boom`, `boom_rate`, `jib_angle`, signal `boom_crossed`), the boat scene and hull mesh.
- 10: `InputRouter`: continuous getters (`steer()`, `steer_is_keyboard()`, `main_trim()`, `main_ease()`, `jib_trim()`, `jib_ease()`, `held_time()`), `boat_input_active()`, and the `command(name)` signal with `reef_in`, `main_hoist_drop`, `reef_out`, `furl_tap`, `furl_hold_start`, `furl_hold_end`.

## 3. Files

- `boat/boat_controls.gd` (class `BoatControls`, Node, child of `PlayerBoat`): input → control targets, main state machine, jib rules, events.
- `boat/sail_rig.gd` (Node3D, child of the boat visual): main and jib meshes, reef bundle, telltales, Windex, flag, furler drum, sheets.
- `boat/sail_mesh.gd` (static helpers building the ImmediateMesh surfaces)
- `autoload/events.gd` (add signals `crash_jibe()`, `tacked()`, `jibed()`, `camera_shake(seconds: float, amplitude_m: float)`)
- `data/text/en.csv` (message keys below)
- `tests/test_boat_controls.gd`

## 4. Interfaces

```gdscript
# boat/boat_controls.gd
class_name BoatControls extends Node
enum MainState { DOWN, HOISTING, UP, REEFING, LOWERING }
signal player_used(task: StringName)     # &"helm", &"main", &"jib", &"reef", &"furl" — auto-sail (ticket 08) hands that task to the player
signal main_state_changed(state: MainState, reef: int)
var physics: BoatPhysics
var main_state: MainState = MainState.UP
var reef: int = 0
var reef_queue: int = 0          # -1, 0 or +1: one queued press
var main_hoist: float = 1.0
var input_enabled: bool = true   # false while an automated sequence or the chart owns the boat
# programmatic API (used by auto-sail and tests; same rules and timings as the buttons)
func cmd_steer(stick: float, keyboard: bool) -> void   # -1..1
func cmd_main_sheet(rate_sign: float, pressure: float) -> void   # -1 trim, +1 ease
func cmd_jib_sheet(rate_sign: float, pressure: float) -> void
func cmd_furl_tap() -> void
func cmd_furl_hold(active: bool) -> void
func cmd_reef_in() -> void          # X press
func cmd_reef_out() -> void         # B press
func cmd_hoist_or_drop() -> void    # X held 2 s
func cmd_jib_hold_backed(active: bool) -> void   # L2 held state for the backing rule
func cmd_pole_out() -> void         # L1 held 1 s
func tick(dt: float) -> void        # called from PlayerBoat before physics.step, uses Clock.sim_time deltas
func to_dict() -> Dictionary        # main_state, reef, main_hoist, reef_queue, furl target, poled, side mode, sheets
func from_dict(d: Dictionary) -> void
```

## 5. Behaviour

**Control rates** (targets move at fixed rates; the physics reads current values):

| Control | Range | Rate | Notes |
| --- | --- | --- | --- |
| Helm (rudder) | ±35° | 1.0 rad/s toward stick × 35° | Stick release centres the rudder at the same rate. Keyboard (A/D, ←/→): the target ramps at 60°/s while held, back to 0 at 60°/s when released |
| Main sheet | 0 hard in – 1 fully eased | 0.30 /s at full trigger | R2 trims (rate × trigger pressure), R1 eases (bumper, full rate). Keyboard W trims, S eases. Main angle = 5° + sheet × 85° |
| Jib sheet | 0–1 | 0.35 /s | L2 trims (× pressure), L1 eases. Keyboard E / Q. Jib angle = 8° + sheet × 57° (65° at full ease; 90° when poled out) |
| Jib furl | 0 furled – 1 out | 0.30 /s | See furl rules |
| Main hoist | 0–1 | 0.5 m/s on an 11 m luff: 22 s end to end | See main state machine |
| Reef change | 0, 1, 2 | 6 s each | See main state machine |

Trigger dead zone 0.05, stick dead zone 0.15 (ticket 10 applies them). Any helm input emits `player_used(&"helm")`, sheets `&"main"` / `&"jib"`, X/B `&"reef"`, Y `&"furl"`.

**Jib furl (Y, keyboard J).** While Y is pressed the furl rolls in at 0.30/s from the moment of the press. Released within 0.3 s (a tap): if the furl was fully out (≥ 0.99) when the press began, the target becomes fully in (0); otherwise the target becomes fully out (1); it moves there at 0.30/s. Held over 0.3 s: it keeps rolling in while held and stops where released; the next tap rolls it fully out. So holding Y 1.5 s from fully out leaves the furl at 0.55. The storm jib is furl 0.25. Messages "Jib furled" / "Jib out" when it reaches 0 / 1.

**Main state machine** (one machine; saved as `main_state`, `reef`, `main_hoist`):

| State | Input | Result |
| --- | --- | --- |
| DOWN | hold X 2 s | HOISTING |
| HOISTING | (automatic) | `main_hoist` rises at 0.5/11 per s; at 1.0 → UP at reef 0 |
| UP reef 0 or 1 | press X | REEFING toward reef + 1 |
| UP reef 1 or 2 | press B | REEFING toward reef − 1 |
| REEFING | (automatic, 6 s) | halyard eases, reef line pulls the cringle down to the boom, halyard re-tensions; then UP at the new reef |
| REEFING | press X or B | queued (one press only; a second is ignored); runs when the current change ends if still valid |
| UP reef 2 | hold X 2 s | LOWERING |
| LOWERING | (automatic) | `main_hoist` falls at 0.5/11 per s; at 0 → DOWN |

- Ignored: B while DOWN or at reef 0; X while HOISTING or LOWERING; hold X at reef 0 or 1 (show the hint "Reef twice to drop the main").
- While HOISTING or LOWERING the main's area scales with `main_hoist` (the physics already multiplies by it).
- During REEFING: `physics.main_lift_enabled = false` (the main gives no lift), the main sheet eases by 0.3 (clamped to 1) at the start, and after the change it returns to its pre-reef value over 2 s. Steering, throttle and the jib work normally during the 6 s.
- `physics.reef` changes to the new value at the end of the 6 s.
- Messages: "Reef 1 in", "Reef 2 in", "Reef shaken out", "Main up", "Main down".
- Hold detection is the router's: `reef_in` arrives on a release under 0.3 s, `main_hoist_drop` when X has been held 2 s, nothing for a release in between. `main_hoist_drop` at reef 0 or 1 shows the hint instead of doing anything.

**Tacks and jibes.** These are not buttons: they happen when the bow crosses the wind.

- A **tack** is detected when `twa` changes sign while `|twa| < 90°`: emit `Events.tacked`, message "Tacking". The jib's working sheet switches sides when the apparent wind crosses the bow (the physics does this while `jib_side_mode == 0`).
- **Backing the jib** (heaving to, getting out of irons): if L2 is held at the moment the apparent wind crosses the bow, set `jib_side_mode` to the jib's current (old) side, so the old sheet stays made and the jib is backed. It crosses over (back to `jib_side_mode = 0`) when L2 is released and the jib sheet is eased past 0.5.
- **Wing-on-wing:** with `|awa| > 150°` and the jib sheet fully eased (1.0), holding L1 for 1 s more poles the jib out to the windward side: `jib_poled = true`, `jib_side_mode = sign(awa)` (the windward side), jib angle limit 90°. It returns to the leeward side (`jib_poled = false`, `jib_side_mode = 0`) when `|awa|` falls under 140° or L2 is held for 1 s.
- A **jibe** is detected when `awa` changes sign while `|awa| > 90°`: emit `Events.jibed`, message "Jibing". The boom crosses when the apparent wind crosses the stern (physics).
- **Crash jibe:** when the boom reaches its sheet limit after crossing with angular speed above 2.5 rad/s (the larger of the speed across the centreline from `physics.boom_crossed` and `physics.last_boom_hit_speed`; ticket 04's boom is a damped spring aimed at the limit, so it arrives at the stop at only ~0.2 x its swing speed and `last_boom_hit_speed` alone never reaches 2.5): emit `Events.crash_jibe` and `Events.camera_shake(0.3, 0.15)`, message "Crash jibe!" (alarm). At most once per crossing.

**Irons:** `|twa| < 30°` and speed through the water < 0.3 m/s for 5 s → message "In irons: back the jib or use the engine" (warning). Clears when either stops holding.

**Messages** (all through `Events.message(tr(KEY), kind)`; the HUD rate-limits): tacking, jibing (info); crash jibe (alarm); in irons (warning); main luffing or jib luffing for 3 s (info: "Main luffing", "Jib luffing"); over-sheeted, AoA > 25° for 5 s ("Main over-sheeted", "Jib over-sheeted", info); heel over 30° ("Heeling over 30°: ease the main or reef", warning); reef in/out; jib furl/unfurl. Text keys: `MSG_TACKING`, `MSG_JIBING`, `MSG_CRASH_JIBE`, `MSG_IRONS`, `MSG_MAIN_LUFF`, `MSG_JIB_LUFF`, `MSG_MAIN_OVERSHEET`, `MSG_JIB_OVERSHEET`, `MSG_HEEL30`, `MSG_REEF1`, `MSG_REEF2`, `MSG_REEF_OUT`, `MSG_MAIN_UP`, `MSG_MAIN_DOWN`, `MSG_JIB_FURLED`, `MSG_JIB_OUT`, `HINT_REEF_TWICE`.

**Input context.** Read the continuous getters only when `input_enabled` and `InputRouter.boat_input_active()`; otherwise hold the last values (rudder target and sheet rates frozen, as with the chart open). Commands only arrive in contexts that route them (ticket 10), so an automated sequence ignores them automatically. L1 held 1 s for wing-on-wing and L2 held for backing use `InputRouter.held_time(&"jib_ease")` / `held_time(&"jib_trim")` (L2 counts as held while its trigger is over 0.05).

**Visuals** (`sail_rig.gd`; low-poly, flat shaded, two-sided, sail cloth #f4f1ea). Geometry in boat frame (x forward of CoG, y up from the waterline):

- Deck 1.0 m above the waterline; mast at x = +0.9, top 14.2 m; gooseneck 2.0 m; boom 4.2 m long, rotated by `physics.boom` around the mast. (`HullMesh` moves its mast, boom and forestay tack to these positions.)
- **Main:** luff from the gooseneck up the mast, length `11.0 × sqrt(area factor of reef) × main_hoist`; foot along the boom; a 8 × 6 quad grid. Camber: 10% of chord at 40% chord, toward the leeward side of the boom (the side the lift points), scaled by `clamp(C_L / cl_max, 0, 1)`. Luffing: a ripple 0.15 m amplitude at 6 Hz travelling aft. Lowered: the sail stacks on the boom as a bundle.
- **Reefs:** each reef pulls the main down to its cringle line (cringles 1.3 m and 2.6 m above the boom on the luff and leech) and leaves a tied bundle of sail along the boom (a low-poly cylinder radius 0.12 m at reef 1, 0.18 m at reef 2) with reef-point ties every 0.5 m. When shaken out, the cringles and the rows of reef points (small dots every 0.5 m) show on the sail.
- **Jib:** tack at the stemhead (x = +4.6, y = 1.2), head 12.8 m up the forestay (forestay from the stemhead to the masthead), clew at the jib angle with a 5.2 m foot × `jib_furl`; the furled part is a cylinder on the forestay, radius `0.03 + 0.08 × (1 − furl)`. Furler drum at the tack turns 4 full turns from fully out to fully in. Poled out: a whisker pole from the mast at 2.2 m to the clew.
- **Telltales:** 3 pairs on the jib luff at 25, 50 and 75% height, 0.3 m behind the luff; 2 on the main leech at battens 2 and 3 of 4 (50% and 75% height). Ribbons 0.25 m, red to port, green to starboard. AoA 8–20°: both stream aft; under 8°: the windward one lifts and flutters; over 20°: the leeward one stalls (droops and curls). Main leech telltales stream at AoA ≤ 20° and fold behind the leech above.
- **Windex** at the masthead points into the apparent wind. **Stern flag** streams with the apparent wind; flap frequency = 0.5 + 0.25 × AWS (m/s) Hz.
- **Sheets:** main sheet from the boom end to the traveller (x = −2.5, y = 1.3, centreline); jib working sheet from the clew to the leeward winch (x = −1.8, y = 1.5, ±1.4 m to the side), taut straight line; lazy sheet from the clew to the other winch, sagging 0.4 m (3-segment catenary).

## 6. Steps

1. `BoatControls` with the programmatic API and the rate table; wire it to the router's signals in `_ready`.
2. Main state machine and jib furl rules; tests.
3. Tack/jibe detection, backing, wing-on-wing, crash jibe, irons, messages; tests.
4. `sail_mesh.gd` and `sail_rig.gd`; check them in the running game in all states (use the debug wind keys).

## 7. Tests (`tests/test_boat_controls.gd`)

Build a `BoatPhysics` with a steady `Wind` (gustiness 0) and flat water (as in ticket 04's tests) and a `BoatControls` driven through its `cmd_*` API; step both at 1/60 s.

- **End stops:** main sheet 0 → 1 with `cmd_main_sheet(+1, 1)` in 3.33 s ± 0.05; jib 0 → 1 in 2.86 s ± 0.05; furl 1 → 0 (tap) in 3.33 s ± 0.05; rudder 0 → 35° with stick 1.0 in 0.61 s ± 0.02; keyboard rudder 0 → 35° in 0.58 s ± 0.02.
- **Hoist:** main DOWN, `cmd_hoist_or_drop()` after a 2 s hold → UP at reef 0 at 24 s ± 1 from the start of the hold (2 s hold + 22 s hoist).
- **Reef:** UP reef 0, `cmd_reef_in()` → REEFING for 6 s, `main_lift_enabled` false during it, then UP reef 1 with `physics.reef == 1`; a second `cmd_reef_in()` during the change is queued and runs right after (reef 2 at 12 s); a third during that is ignored. Main sheet is +0.3 during the change and back within 2 s after.
- **Ignored inputs:** B while DOWN or at reef 0; X while HOISTING; hold X at reef 1 shows `HINT_REEF_TWICE` and changes nothing.
- **Drop:** at reef 2, hold → LOWERING → DOWN in 22 s ± 1.
- **Partial furl:** hold Y 1.5 s from fully out → furl 0.55 ± 0.02; next tap → rolls fully out.
- **Tack:** 12 kn TWS, close-hauled on starboard tack, jib sheeted (0.1), rudder to +25° until through the wind: the jib's side changes, `tacked` emitted once, speed after 30 s > 4 kn.
- **Heave to:** the same tack with `cmd_jib_hold_backed(true)` held through it, then rudder held 20° toward the wind and main sheet 0.5: jib stays on the old side (backed), boat speed under 2 kn after 60 s.
- **Wing-on-wing:** TWA 170°, jib sheet 1.0, `cmd_pole_out()` after L1 held 1 s → `jib_poled`, jib on the windward side; steering to TWA 135° returns it to leeward.
- **Crash jibe:** 20 kn running (TWA 175°), main fully eased, steer through the jibe: `crash_jibe` emitted exactly once. The same jibe with the main sheet at 0.1: not emitted.
- **Irons:** head to wind, stopped: the irons message after 5 s ± 0.1.
- **Save:** `to_dict` / `from_dict` in mid-REEFING restores state, timer and queue.

## 8. Quality gates

`tools/quality.sh` arrives with ticket 68; until then skip workflow step 6. Ticket 68 runs these on 05 (scenario "trim sweep", "tack and jibe"):

- Over-trimmed or under-trimmed by 15° loses 10–30% speed; luffing below 4° AoA shows flogging within 0.5 s.
- Rubric "Sails": sails are on the leeward side, shaped by trim, swing across smoothly in a tack or jibe, flog when luffing, and look smaller after each reef. Rubric "Wind": the flag agrees with the wind.

## 9. Out of scope

- Input map, contexts, tap/hold timing: ticket 10. HUD boxes and the hold progress ring: ticket 11. Sounds (flogging, winches, bang): ticket 26.
- Auto-sail using this API: ticket 08. Helm lock (D-pad right): ticket 34.
- Camera shake handling: ticket 09 listens to `Events.camera_shake`.

## 10. Done when

- [x] All tests pass; every rule above is reachable by gamepad and keyboard in the running game.
- [x] Sails, reefs, telltales, Windex, flag and sheets look right in all main states and while backed and poled out.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#05 Sail handling, main state machine, sail visuals".

## Notes (ticket 71, 2026-12-05)

- **Camber.** `SailCoeffs.cl_cd(alpha, cl_max, camber_deg)`: a sheeted sail keeps its curve, so it still draws at AoA 0 and its zero-lift angle is −camber_deg. For AoA a ≥ 0 the attached range reads as a + c·(1 − a/20°)², so lift at 20° and above (and so over-trim and stall) is unchanged and a trimmed sail at AoA 15 gains only ~0.6°; below 0 it reads as a + c. `BoatPhysics` sets each sail's camber from its sheet slack (how far the sheet would let the boom / clew swing past the apparent wind): full `BoatConfig.sail_camber_deg` (9) when the sheet holds the sail, fading to 0 (a free, weathervaning, flat sail: no lift at AoA 0) over `sail_camber_fade_deg` (5) of slack. A backed jib has none. `main_camber_deg` / `jib_camber_deg` are exposed and the sail meshes use them for their fullness.
- Result (68's trim_sweep, 12 kn TWA 60): over-trimmed by 15° loses ~24%, under-trimmed (AoA 0) ~22% (was 86%: a flat sail at AoA 0 made no lift). Coasting with the sheets eased still loses all drive (the sails are free).
- `is_luffing` (AoA under 4°) is unchanged, so an under-trimmed sail still shows luffing while drawing a little.
