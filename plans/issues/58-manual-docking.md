# 58 Manual docking, slips and moorings (Learn)

Milestone: M12 Learn mode · Status: see README

## 1. Goal

In Learn mode the player brings the boat alongside a dock or into a slip by hand under power, then secures it (lines and fenders appear); picks up a mooring ball with the boat hook; and later casts off again. The hull contact layer (ticket 65) makes docks, fingers and moored boats solid, so a clumsy approach bumps, and a hard one fails the lesson. Cruise keeps its automatic docking (ticket 23); nothing here runs in Cruise.

## 2. Depends on

- 06 (`Motor`, prop walk, prop wash), 18 / 66 (`DockData.berths`, Port Calder slips and finger piers, `MarkData` MOORING balls in the Blue Lagoon mooring field), 65 (`ContactShape`, `ContactWorld`, `HullOutline`, `Events.hull_contact`), 57 (`LessonData.start_berth`, `LessonRunner` events `secured` / `cast_off`), 10 (LEARN_ALONGSIDE context, hold A 0.6 s → `secure` command), 23 (`boat_props` fenders and lines, the Cruise mooring-line constraint numbers), 04 (`physics.sleeping`, `physics.external_forces`).

## 3. Files

- `world/docking/manual_docking.gd` (class `ManualDocking`, Node, child of World in Learn mode only)
- `world/docking/mooring_pennant.gd` (class `MooringPennant`, Node3D: the pick-up float and pennant line of each mooring ball, Learn only)
- `world/contact_shape.gd` (add `secure_edge` and `dock_id` exports)
- `world/island/dock_builder.gd`, `world/island/marina_builder.gd` (set `secure_edge = true` and `dock_id` on dock edges, T-heads, quays, pontoon walkways and finger piers)
- `autoload/events.gd` (add `boat_secured(id: StringName, berth: int)`, `boat_released(id: StringName)`)
- `ui/hud/alongside_prompt.tscn/.gd` (top-centre prompt under the compass tape)
- `data/text/en.csv`
- `tests/test_manual_docking.gd`

## 4. Interfaces

```gdscript
class_name ManualDocking extends Node
enum State { FREE, SECURED, MOORED }
signal state_changed(state: State)
const SECURE_DIST_M := 1.0
const SECURE_ANGLE_DEG := 10.0
const SECURE_SPEED_MPS := 0.2
const CONTEXT_DIST_M := 1.5
const CONTEXT_SPEED_KN := 0.3
const MOOR_BOW_DIST_M := 2.0
const MOOR_SPEED_MPS := 0.3
const PENNANT_M := 8.0
var state: State = State.FREE
var secured_to: StringName          # dock id or mooring mark id
var secured_berth: int = -1         # index into DockData.berths of the nearest berth marker within 3 m, else -1
func nearest_edge() -> Dictionary   # { "shape": ContactShape, "dist": float (hull to face, m), "angle_deg": float (heading vs edge, 0–90), "side": int (+1 starboard) } or {}
func nearest_ball() -> Dictionary   # { "mark": MarkData, "bow_dist": float } or {}
func can_secure() -> String         # "" if OK, else the reason key
func can_moor() -> String
func secure() -> void
func moor() -> void
func cast_off() -> void
func place_at_berth(id: StringName) -> void   # lesson start: a DockData berth "<dock_id>#<index>" or a mooring mark id
func ball_under_hull(mark: MarkData) -> bool  # the ball's centre is inside the hull outline polygon
func prop_near_pennant(mark: MarkData, dist_m: float) -> bool   # prop point (x −3.4 m) within dist_m of the pennant line
```

## 5. Behaviour

All of this exists only when `Game.mode == &"learn"`.

### Dock edges

`ContactShape` gets `@export var secure_edge: bool = false` and `@export var dock_id: StringName`. Dock builders set `secure_edge = true` on the long faces of dock decks, T-heads, the cargo quay, the fuel dock, pontoon walkways and slip finger piers (not pilings, breakwaters, moored boats or the freighter). Only BOX shapes can be secure edges; the edge is the box face nearest the boat.

### Coming alongside and securing

- **Distance:** the shortest distance from the hull outline's side points between x = −3.0 and +3.0 m (the points (2.0, ±1.55), (0.0, ±1.78), (−2.4, ±1.65)) to the edge face. **Angle:** the angle between the boat's heading line and the face line, folded to 0–90° (bow-in either way counts).
- **LEARN_ALONGSIDE context** is requested while FREE and (an edge is within 1.5 m and SOG < 0.3 kn, or a ball is within 2 m of the bow and SOG < 0.3 m/s), and always while SECURED or MOORED. Released otherwise. In this context tap A still toggles the engine; hold A 0.6 s fires `secure` (ticket 10).
- **Prompt** (top centre, under the compass tape, the same pill style as ticket 23's docking banner, 0.2 s fade): FREE near an edge "Hold A: Secure"; near a ball "Hold A: Pick up mooring"; SECURED or MOORED "Hold A: Cast off". The HUD hold ring (ticket 11) fills over 0.6 s.
- **`secure` while FREE near an edge:** `can_secure()` checks, in order: distance ≤ 1.0 m ("Too far from the dock: get within 1 m"), angle ≤ 10° ("Not lined up: 14° off the dock" with the real angle), SOG < 0.2 m/s ("Still moving: stop first"). Any failure → that message (warning) and nothing else. Success → `secure()`:
  - State SECURED, `secured_to = shape.dock_id`, `secured_berth` = the berth of that dock whose marker is within 3 m of the boat's CoG (else −1).
  - `physics.sleeping = true`; over 2 s the boat eases kinematically to 0.4 m between the hull's side points and the face (fenders' thickness), parallel to the face (whichever direction the bow already pointed), heel to 0. Then it stays fixed (bobbing on `Waves.height` visually only).
  - Fenders and lines appear (ticket 23's `boat_props`: 3 white fenders on the dock side; bow and stern lines to the nearest points on the edge).
  - `Events.boat_secured(secured_to, secured_berth)`; message "Secured" (info). The lesson runner forwards it as `secured { "id", "berth" }`.
  - The engine is not touched (the player stops it; ticket 64 checks it where a lesson needs it).
- **`secure` while SECURED:** `cast_off()`: lines and fenders vanish, `physics.sleeping = false` with zero velocity, state FREE, `Events.boat_released(id)`, message "Lines off" (info); forwarded as `cast_off { "id" }`. No automatic manoeuvre: the player motors or sails away.

### Moorings

- Each MOORING mark in Learn gets a `MooringPennant`: an 8 m line (0.02 m, white) from the ball to a small white pick-up float (0.25 m sphere), which drifts downwind of the ball on the surface (position = ball + 8 m × the unit vector of (surface current + 3% of the wind), eased over 5 s; it bobs on `Waves.height`).
- **`secure` while FREE near a ball:** `can_moor()`: bow point (x = +4.6 m) within 2 m of the ball or of the pick-up float ("Too far: bring the bow within 2 m"), SOG < 0.3 m/s ("Still moving: stop first"). Success → `moor()`:
  - State MOORED, `secured_to = mark.id`. The pennant now runs from the ball to the bow cleat (the float hangs at the bow).
  - A line constraint via `physics.external_forces` (ticket 23's mooring numbers with an 8 m line): when the bow is more than 8 m from the ball, a spring of 3,000 N/m on the excess plus a damper of 1,500 N·s/m on the separating speed, applied at the bow along the line. The physics stays awake, so the boat swings head to wind like at anchor.
  - `Events.boat_secured(mark.id, -1)`; message "Mooring picked up".
- **`secure` while MOORED:** cast off: the constraint is removed, the pennant drops back to the float drifting downwind, state FREE, `Events.boat_released(id)`, message "Mooring dropped". No automatic astern.
- **Helpers for lesson C9** (ticket 64 decides the fails): `ball_under_hull` (the ball's centre inside the 12-point outline polygon in world space) and `prop_near_pennant` (the prop point to the segment ball → float, or ball → bow when moored).

### Lesson starts

`place_at_berth(id)` (called by the World's Learn setup for `LessonData.start_berth`, ticket 57): `"<dock_id>#<n>"` puts the boat exactly on `DockData.berths[n]` (the marker's position and heading; −Z = bow) and runs `secure()` immediately with no ease and no message; a mooring mark id puts the bow 8 m downwind of the ball, heading into the wind, and runs `moor()`. Until this ticket exists, ticket 57 shows such lessons as "Coming later".

### Contact

Nothing extra: docks, fingers, pilings and moored boats are already solid through ticket 65, and a hard touch (over 0.3 m/s) fails a lesson through ticket 57's common rules. In this ticket's own messages, a soft touch while coming alongside shows nothing.

## 6. Steps

1. `ContactShape` exports; builders flag secure edges with dock ids (T-dock, marina quays, walkways, fingers).
2. `ManualDocking`: edge and ball queries, context request, prompt.
3. Secure / cast off with the ease-in and props.
4. `MooringPennant`, moor / drop, the line constraint.
5. `place_at_berth`, helpers, events; tests.

## 7. Tests

`tests/test_manual_docking.gd` (Learn World, calm 3 kn wind unless stated, Port Calder visitor slip 1 and the Blue Lagoon mooring field):
- Boat parallel to a finger pier at 0.8 m and 0.1 m/s: hold A → SECURED, `boat_secured` with the slip's berth index, sleeping, fenders shown; 30 s later the position has not changed by more than 0.01 m.
- The same at 1.2 m → "Too far" message, still FREE; at 0.8 m but 14° off → the "Not lined up: 14°" message; at 0.25 m/s → "Still moving".
- Context: within 1.5 m and under 0.3 kn → LEARN_ALONGSIDE active; tap A toggles the engine there; at 2 m → not active.
- Driving into the dock edge at 0.4 m/s → `Events.hull_contact` with `hard = true` (spec acceptance: a hard touch at 0.4 m/s fails the docking lesson; checked end-to-end with ticket 57's T1 runner in `test_lesson_runner` style: the lesson fails with "Hard touch at 0.4 m/s").
- SECURED, hold A → FREE, not sleeping, `boat_released`.
- Mooring: bow 1.5 m from the ball at 0.2 m/s, hold A → MOORED; in 15 kn wind the boat swings to within 20° of head to wind within 60 s and the bow stays within 9 m of the ball; hold A → FREE, the pennant float drifts back to 8 m downwind within 10 s.
- `ball_under_hull` true with the ball 0.5 m off the centreline amidships, false 3 m abeam; `prop_near_pennant(2.0)` true with the prop 1.5 m from the pennant line.
- `place_at_berth(&"port_calder_visitor#0")` → on the marker within 0.01 m and 0.1°, SECURED.
- Cruise World: no `ManualDocking` node exists.

## 8. Quality gates

Render stills `learn_secured_slip` (secured in a Port Calder slip, fenders and lines visible, first person and boat-up) and `learn_mooring` (moored in Blue Lagoon, pennant visible from the helm): rubric "Boat and props" (fenders sit between hull and dock, lines reach cleats, nothing floats in the air).

## 9. Out of scope

- Lesson checkers for K8, C2, C9 and C14: 64. Cruise automatic docking and moorings: 23. Spring lines, line handling by hand, walking on deck.

## 10. Done when

- [x] Every test above passes; the quality stills pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#58 Manual docking, slips and moorings".

## Notes from the build (Claude, 2026-12-08)

- **Slip geometry vs the tests.** Port Calder's slips are 5.5 m finger to finger with 0.9 m fingers: a boat on its berth marker lies 0.52 m off each finger, so no spot in a slip is 0.8 m or 1.2 m from the nearer finger, and a 14° turn does not fit. `test_secure_in_a_slip` secures on visitor slip 1's marker (0.52 m, berth index 1, eases to the 0.4 m fender gap, held 30 s); the 1.2 m, 14° and 0.25 m/s refusals, the 0.8 m success, the context test and the 0.4 m/s hard touch use the open side of Palm Cay's T-head (berth 0). The end-to-end lesson fail runs T1 with a test dock box 1 m ahead of the bow: "Hard touch at 0.4 m/s: come in slower".
- **Mooring test in slack water.** The Blue Lagoon has a tidal current (ticket 39) of up to ~0.7 kn, which beats 3% of a 15 kn wind, so the pick-up float drifts up-current and the boat lies to the current. The test turns the current off (`Waves.current_fn`) so "head to wind" and "8 m downwind" are what they say. With it off the boat comes within 20° of head to wind after 33 s from a 40° approach; the bow stays within 8.5 m.
- **Edges.** Secure edges: the T-dock's pier and T-head boxes, every marina walkway and finger (dock `<island>_visitor`), the fuel pontoon (`_fuel`) and the cargo quay (`_cargo`). The town quay wall has no DockData, so it is not one. `ContactShape.as_edge(id)` flags a box. The edge is the box face whose side the CoG is on (the largest excess over the half extent).
- **Pennant line 0.05 m**, not 0.02: 0.02 m did not show from the helm in the quality stills; 0.05 m matches the dock lines (BoatProps.LINE_W). The constraint pulls at the bow point x = +4.6 m (the ticket's bow point), with DockingConfig's mooring spring and damper.
- **Fenders hug the hull** (BoatProps, shared with ticket 23): each fender now sits against the hull's half beam at its station (HullMesh.STATIONS) instead of a fixed 1.8 m off the centreline, which left the forward one hanging in the air and the others inside the topsides.
- **No "In irons" while lying to a dock or a ball:** `BoatControls.lying_to` (set by ManualDocking while SECURED or MOORED) silences the warning. CommonRules' own irons timer (`LearnMath.in_irons`) is untouched: ticket 64 should not let a lesson's irons rule (hint, or fail with irons_fails) run while the boat lies secured or moored head to wind (it does at the start of a berth lesson).
- **Quality:** new rubric line "Boat and props" (clause marked `(-)`: a `(58)` clause would only reach the judge once this ticket is done, i.e. never during its own gate). learn_secured_slip: Boat and props 3, Overall 4; learn_mooring: Boat and props 4, Overall 4; all image checks pass. No baselines exist for these scenarios, so nothing needs `--accept`.
- Ticket 23's `docking` scenario re-run for the fender change: judge HUD 4, Docking 4 ("the berth shows white fenders and lines to the dock"), Overall 4. It still fails its image checks: 563 horizon checks on the glide clip's frames (horizon below y 420 near the dock), which the fender change cannot move; not compared against main here.

