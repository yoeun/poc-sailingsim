# 08 Auto-sail

Milestone: M1 Core sailing · Status: see README

## 1. Goal

Cruise is about missions, so the boat can sail itself: an invisible crew that steers, trims, tacks and jibes toward a destination, hoists and reefs the main, furls the jib, uses the engine to get out of irons or through a calm, and anchors. The player can take any single task by hand (just use that control) and give it back with L3 twice. Auto-sail is also the regression harness for the whole game: every later feature must keep it working, and the headless tests (ticket 12) drive it around a triangle course.

## 2. Depends on

- 04: `BoatPhysics` state and outputs (`tws`, `twa`, `awa`, `stw`, `sog`, `heel`, `leeway`, `yaw_rate`), `Polars`.
- 05: `BoatControls` programmatic API (`cmd_steer`, sheet commands, `cmd_reef_in/out`, `cmd_hoist_or_drop`, furl commands), `MainState`, `player_used(task)` signal.
- 06: `Motor` (`cmd_toggle`, `cmd_set_step`, `state`).
- 07: `Anchor` (`cmd_tap`, `cmd_hold`, `state`, `dragging`, `scope()`).
- 01: `Seabed.depth()` / `bottom()` for hazard avoidance and choosing an anchor spot.

## 3. Files

- `boat/autopilot.gd` (class `Autopilot`, Node, child of `PlayerBoat`)
- `sim/auto_config.gd` (class `AutoConfig`), `data/auto_config.tres`
- `boat/auto_nav.gd` (class `AutoNav`, static: bearings, depth probe, anchoring-spot choice; split out to keep `autopilot.gd` under the 1200-line lint limit)
- `boat/player_boat.gd` (create and wire the autopilot; L3 handling through the router; F8 debug destination 1 nm upwind)
- `boat/boat_controls.gd` (added `auto_helm`: while auto-sail steers, the stick no longer drives the rudder; the autopilot reads it as a course nudge)
- `data/text/en.csv`
- `tests/test_autopilot.gd`

## 4. Interfaces

```gdscript
class_name AutoConfig extends Resource
@export var kp: float = 1.3
@export var kd: float = 1.6
@export var main_aoa_deg: float = 15.0
@export var jib_aoa_deg: float = 14.0
@export var upwind_limit_deg: float = 44.0       # course closer than this to the true wind → beat
@export var downwind_limit_deg: float = 165.0    # course further than this → sail at run_twa and jibe
@export var run_twa_deg: float = 150.0
@export var leg_time_s: float = 90.0             # alternate tacks / jibes
@export var depth_ahead_m: float = 60.0          # avoidance probe distance
@export var depth_min_m: float = 5.0             # avoidance threshold
@export var reef1_kn: float = 16.0
@export var reef2_kn: float = 21.0
@export var shake_margin_kn: float = 3.0
@export var shake_wait_s: float = 60.0
@export var heel_reef_deg: float = 26.0
@export var heel_reef_wait_s: float = 20.0
@export var reef_min_interval_s: float = 60.0
@export var tws_avg_s: float = 30.0
@export var jib_half_furl_at_reef2: float = 0.5
@export var jib_furl_kn: float = 28.0
@export var jib_unfurl_kn: float = 24.0
@export var irons_wait_s: float = 5.0
@export var irons_exit_twa_deg: float = 52.0
@export var engine_off_stw_kn: float = 2.0
@export var no_wind_kn: float = 4.0
@export var no_wind_retry_s: float = 60.0
@export var nudge_rate: float = 0.6               # rad/s of course change from the left stick
@export var arrive_radius_m: float = 30.0
```

```gdscript
class_name Autopilot extends Node
signal status_changed(text: String)
signal request_docking(dock_id: StringName)     # ticket 23 implements the docking sequence
signal arrived(kind: StringName, id: StringName)
var enabled: bool = false                        # L3 / P
var assist_helm: bool = true
var assist_trim: bool = true
var assist_reef: bool = true                     # reefing, furling, hoisting
var auto_anchor: bool = true                     # Cruise default ON; switch in the pause menu
var hand_tasks: Dictionary = {}                  # &"main", &"jib", &"reef", &"furl", &"anchor" → true when the player took it
var course: float                                # desired course over ground, radians
var destination_kind: StringName = &""           # &"", &"point", &"mark", &"dock", &"anchorage"
var destination: Vector2
var destination_id: StringName
var route: Array[Vector2] = []                   # marks to round in order (ticket 12 triangle)
var route_loop: bool = false
var status_text: String
func toggle() -> void                            # L3: all three assists on/off together; on also clears hand_tasks
func set_destination(p: Vector2, kind: StringName, id: StringName = &"") -> void
func clear_destination() -> void
func set_route(points: Array[Vector2], loop: bool) -> void
func nudge(stick_x: float, dt: float) -> void
func tick(dt: float) -> void                     # before BoatControls.tick each physics frame
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void
```

## 5. Behaviour

**Availability.** Only in Cruise (`Game.mode == &"cruise"`). In Learn everything is manual: `toggle()` does nothing and every assist is off. A new Cruise game starts with auto-sail and auto-anchor ON (ticket 51 sets it).

**Toggle (L3, keyboard P).** Turns all of auto-sail (helm, trim, reef assists) on or off together; turning it on gives every hand task back. The three assists are also separate switches under Auto-sail in the pause menu (ticket 50).

**Course.** With a destination: the bearing to it (straight line in v1, then the upwind/downwind rules and avoidance below). With no destination: hold the current course over ground at the moment auto-sail was switched on. The left stick nudges `course` at 0.6 rad/s × stick (it never switches auto-sail off). Arrival: within 30 m of a point or mark → `arrived`; with a route, advance to the next mark (loop if `route_loop`).

**Steering** (`assist_helm`): `err = wrap(heading_target − heading)` to ±π; rudder target `= clamp(1.3 × err − 1.6 × yaw_rate, ±35°)` through `cmd_steer` (rudder rate 1 rad/s). Inverted when going astern (`u < 0`). The heading target is the course corrected for leeway (`course − leeway`).

**Upwind.** If the course is within 44° of the true wind direction, beat: target TWA = `Polars.best_upwind_twa(tws_kn)` on the current tack. Tack when any of: 90 s on this tack; the layline is reached; depth 60 m ahead under 5 m. Layline: the other tack's course over ground (wind direction ± (beat TWA + leeway)) points at or past the destination (within 2°). After the last tack to a mark, steer straight at it if it can be laid.

**Downwind.** If the course is more than 165° off the true wind, sail at TWA 150° and jibe every 90 s or at the layline (the other gybe's course at 150° plus leeway points at or past the destination).

**Trim** (`assist_trim`, per sail unless that sail is in `hand_tasks`): main sheet target from AoA 15°: `clamp((|awa°| − 15 − 5) / 85, 0, 1)`; jib from AoA 14°: `clamp((|awa°| − 14 − 8) / 57, 0, 1)`. Sheets move toward targets at the player's rates (0.30/s main, 0.35/s jib) through the `cmd_*` API. During a tack the jib is let fly (target 1.0) until the bow is 20° past the wind, then trimmed; during a jibe the main is sheeted to 0.2 before the stern crosses the wind and eased after (prevents crash jibes).

**Reefing and furling** (`assist_reef`, unless `&"reef"` / `&"furl"` is a hand task). TWS here is the 10 m true wind averaged over the last 30 s:

- Tuck in reef 1 at TWS ≥ 16 kn, reef 2 at ≥ 21 kn.
- Shake out one reef after TWS stays 3 kn below that reef's threshold (13 kn for reef 1, 18 kn for reef 2) for 60 s.
- Also tuck in one reef if the average heel over the last 20 s is above 26°.
- At most one reef change per 60 s, so it doesn't hunt.
- Jib: at reef 2 roll the jib to 0.5 (hold-furl to 0.5 using the hold API); fully furl above 28 kn; back to 0.5 below 24 kn; fully out again when reef 2 is shaken out.

**Hoisting after cast off, or when auto-sail is switched on with the main down:** start the engine if off and motor at 0.66 into the wind's general direction while hoisting (hold-X API; then reef by the rule above: hoist, then tuck reefs), unfurl the jib (to the rule's value), then stop the engine once STW > 2 kn under sail. If TWS < 4 kn: stay under engine at 0.66 toward the destination and try again every 60 s ("Waiting for wind").

**Irons:** if `|twa| < 30°` and STW < 0.3 m/s for 5 s: engine on (only if it was off; remember that), lever to 0.33, bear away (steer to the side the bow is already falling off, else starboard) until `|twa| > 52°`, then engine off if auto-sail started it. Status "Motoring out of irons".

**Hazard avoidance:** each 0.5 s, probe `Seabed.depth` along the intended heading every 10 m from 10 to 60 m ahead. If any sample is under 5 m, pick the nearest heading to the desired one (search ±10° steps up to ±90°, and tacking or jibing counts as a candidate) whose probe stays ≥ 5 m out to 150 m. Never steer onto water under 5 m within 60 m. (The HUD's own shallow alarm, 4 m within 150 m, is separate; ticket 20.)

**Anchor handling:**

- Before sailing anywhere with the anchor down, raise it: engine on at 0.33 toward the anchor while `Anchor.cmd_hold()` raises (the windlass pulls), then continue.
- **Auto-anchor** (`auto_anchor` on, not a hand task) when the destination is an anchorage and the boat is within 150 m of its centre: pick a spot on a 10 m grid within 150 m of the centre that is sand, 4–8 m deep and whose swing circle (5 × depth + 15 m) has no water under 2.5 m; nearest to the centre wins. Then: roll in the jib, start the engine, reef and lower the main (reef in twice, then hold X), motor to a point 30 m downwind of the spot, turn head to wind, approach at lever 0.33, neutral 15 m before, drop (`cmd_tap`) when SOG < 1 kn (0.5 m/s) over the spot, lever −0.33 to pay out to 5:1, then check it holds at half astern (−0.5) for 10 s. Holding (no `dragging`) → neutral, engine off, status "Anchored". Dragging → raise and retry once at the next best spot; still dragging → message "Couldn't set the anchor here" and stay with the anchor raised under engine at neutral.
- During this automated sequence the player's boat inputs are ignored except B (cancel and take the helm; ticket 10's Automated sequence context) and camera, chart and pause.
- D-pad left always works in Cruise and hands the anchor task to the player (`hand_tasks[&"anchor"] = true`).

**Docking:** with a dock as the destination, sail and motor to the dock's zone (a 60 m circle at its entrance, from region data in ticket 23) and emit `request_docking(dock_id)`; ticket 23 runs automatic docking. Until ticket 23 exists, treat a dock as a point.

**Hand input while auto-sail is on:** the left stick only nudges the course. Using a sheet (R2/R1 or L2/L1), reef (X/B) or furl (Y) hands that one task to the player: `hand_tasks[task] = true` (from `BoatControls.player_used`), the HUD shows "Main: hand" or "Jib: hand", and auto-sail keeps the rest. L3 twice (off, on) gives every task back. Engine (A, D-pad up/down) and anchor (D-pad left) inputs are always obeyed; auto-sail only takes the engine again when it needs it (irons, no wind, docking, anchoring).

**Status text** (for the mode chip): "Beating, starboard tack", "Beating, port tack", "Reaching", "Running, port gybe", "Tacking", "Jibing", "Reefing", "Hoisting the main", "Motoring out of irons", "Waiting for wind", "Anchoring", "Raising the anchor", "Anchored", "Holding course". Keys `AUTO_*` in `en.csv`.

## 6. Steps

1. `AutoConfig`, `Autopilot` skeleton, toggle, assists and hand tasks.
2. Steering, course hold, nudge, destination and route.
3. Upwind/downwind logic with laylines; trim; tack and jibe handling.
4. Reefing/furling rules with the 30 s average; hoisting after cast off; irons; no wind.
5. Hazard avoidance.
6. Anchor raise and auto-anchor sequence.
7. Tests.

## 7. Tests (`tests/test_autopilot.gd`)

Steady wind unless stated, flat water, `Seabed.depth_override` 50 m unless stated, step 1/60.

- **Upwind** (spec): from start headings 0°, 90°, 180°, 270° relative to the wind, destination 1 nm (1852 m) dead upwind, 12 kn TWS: arrives within 30 m in under 25 min, with at least 2 tacks and no irons longer than 15 s.
- **Downwind:** destination 1 nm dead downwind at 12 kn: arrives in under 20 min with at least one jibe and no crash jibe.
- **Stormy** (spec): 32 kn, gustiness 1.3, auto-sail sailing a 20-minute reach-and-beat route for 30 min: heel never above 45° for more than 5 s; reef 2 in and jib at ≤ 0.5.
- **Reef rules:** TWS ramps 10 → 18 kn: reef 1 goes in after the 30 s average passes 16; at most one change per 60 s; back to 12 kn: shaken out after 60 s below 13.
- **Hand tasks:** with auto-sail on, a `cmd_main_sheet` call from the player marks `&"main"` hand and auto-sail stops trimming the main while still steering; `toggle()` twice restores it.
- **Irons:** start head to wind at 0 kn, 12 kn TWS: out of irons (|TWA| > 52°) within 30 s, engine back off.
- **No wind:** TWS 2 kn with main down after cast off: engine at 0.66, status "Waiting for wind"; wind rises to 10 kn: sails up and engine off within 90 s.
- **Avoidance** (spec "never grounds" in its simple form): a 300 m wide shoal (1 m deep) placed between the start and a destination 1.5 nm away by `depth_override`: the boat never enters water under 5 m and arrives.
- **Auto-anchor:** anchorage with a sand patch 6 m deep and a coral area 3 m deep: auto-anchor chooses the sand spot, ends Anchored with scope ≥ 4.8:1 and no drag at half astern.
- **Learn:** `Game.mode = &"learn"` → `toggle()` leaves everything off.
- **Save:** `to_dict` / `from_dict` mid-beat continues the same tack timer and route index.

## 8. Quality gates

`tools/quality.sh` arrives with ticket 68; until then skip workflow step 6. The triangle course scenario (ticket 12) is driven by auto-sail; its targets measure tickets 03 and 04 and auto-sail's tacks, jibes and reefing.

## 9. Out of scope

- The triangle course scenes and the headless runner: ticket 12. Auto docking flow: ticket 23. Chart destination picking: ticket 21. Passage mode: ticket 55. Mode chip and "Main: hand" display: ticket 11. Pause menu switches: ticket 50.

## 10. Done when

- [x] All tests pass.
- [x] In the running game P / L3 toggles auto-sail, it sails to a debug destination (a debug key sets one 1 nm upwind), and hand tasks work.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#08 Auto-sail".

## 11. Build notes (2026-12-05)

Decisions made where the text above was silent or could not be met exactly:

- **Motor lever has no −0.33 step** (steps are −1, −0.5, 0, 0.33, 0.66, 1). Paying out the rode uses −0.5 only while the sternway is under 0.5 m/s (`anchor_payout_mps`), neutral above it; the hold check uses −0.5 as written. Without the limit the boat backed at 2 m/s and snubbed the anchor out.
- **One reef "change" may be two reefs**: when the 30 s average is already ≥ 21 kn at reef 0, both reefs go in as one change (the second is queued), then the 60 s limit applies. Shake-outs are one reef at a time.
- **Rudder inversion** uses the rudder's inflow (water speed × inflow factor + prop wash) instead of `u < 0`: with the prop pushing ahead while the boat still has sternway, the rudder works forward.
- **Leeway correction** is clamped to ±15° and faded out below 1.5 m/s STW (leeway is meaningless when nearly stopped and sent targets across the wind).
- **Extra crew habits** (all `AutoConfig` knobs): the main is eased 0.03/deg of heel above 25° and 0.03/deg of bear-away error above 10° (weather helm); a tack is not started below half the polar speed at TWA 60° (it builds speed on a close reach first, which stops irons → tack → irons loops); in irons the main is eased right out, and after 15 s the lever goes to 0.66.
- **Nudge** is ignored while a destination is set (the course is the bearing); it turns the held course otherwise.
- **Auto-anchor**: the prep (jib in, reef twice, main down) is done head to wind at lever 0.33 with the main eased, then transit to the approach point. B cancels: auto-sail off. A failed retry leaves status "Stopped under engine" (`AUTO_STOPPED`, not in the list above). Avoidance runs only while sailing or motoring to a destination, not during the anchoring sequence (spots can be 4 m deep).
- **Status** keys also include `AUTO_RUN_STBD`, `AUTO_ON` / `AUTO_OFF` messages and `AUTO_DEBUG_DEST`. Beat/run labels follow the boat's actual side.
- The Motor still has no `player_used` signal: auto-sail sets the lever only on its own phase changes, so player engine inputs stay obeyed between them.

Measured by `tests/test_autopilot.gd`: upwind 1 nm at 12 kn in 1210–1240 s with 13–15 tacks, no irons; downwind 1 nm in 769 s, 9 jibes, no crash jibe; out of irons in 20 s; no-wind recovery 53 s; shoal avoided (closest 152 m from its centre); anchored on sand at 5:1.

**For later tickets (12, 41, 68):** at 32 kn with reef 2 and the jib fully furled (the rule above 28 kn) the boat reaches at ~7 kn but cannot beat: it makes sternway at TWA 40–55, even with the jib at 0.5. The stormy test passes (heel, reefs, jib) but its route reaches only the first mark. That is boat physics or the furl rule, not auto-sail logic; the triangle course should not ask for a beat in a storm until that is tuned.

**Gust rules (ticket 71, 2026-12-05).** `boat/auto_gust.gd` (`AutoGust`; autopilot.gd is at its lint line limit): while the heel is over `gust_heel_deg` (22°) the main is eased by up to `gust_ease_max` (0.4 sheet) at `gust_ease_rate` (0.5/s at `gust_full_over_deg` 4° over, a quarter of that just over); it comes back in at `gust_recover_rate` (0.05/s) once the heel is under `gust_recover_deg` (18°). A gust that keeps the heel over the threshold for `gust_reef_s` (12 s) reefs one step, without waiting for `reef_min_interval_s` (only `gust_reef_interval_s`, 20 s, since the last change); the usual shake-out rule takes the reef back out. All knobs in `AutoConfig`; the ease state is saved with auto-sail. The existing heel ease (25°, 0.03/°) stays. `test_gust_ease`: a 25% gust at 18 kn on a beat eases the main in 1.1 s and keeps the heel at 25.8° (max 28). Auto-sail beats at the new polar angle (45° at 12 kn). `reef2_kn` stays 23.
