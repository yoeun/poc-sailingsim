# 36 AI traffic and the rules of the road

Milestone: M8 ASA 103 skills · Status: see README

## 1. Goal

Other boats share the water: sloops sailing between the islands, motorboats buzzing between docks, and a cargo freighter running between Port Calder and the bigger harbours. They follow the international collision rules (COLREGs 9 and 12–18): they give way when they must and hold course when they should. The HUD warns the player of a collision course and says who gives way, auto-sail keeps clear, and boats that do touch push apart through the hull contact layer.

## 2. Depends on

- 04 (player physics), 65 (hull contact layer: outlines, spring 60,000 N/m, damper 8,000 N·s/m, hard touch 0.3 m/s, damage 10% per m/s above 0.5 m/s), 03 (wind), 02 (waves for bobbing), 54/66 (docks, berths, channel marks, region), 23 (berth occupancy: every harbour keeps 2 berths free), 30 (`NavLights` for their lights), 08 (auto-sail avoidance hook), 11 (event bar), 55 (passage: rails beyond 2 km), 25 (save registration), 57 (`SkillChecker`, `LearnProgress`).

## 3. Files

- `world/traffic/ai_boat.gd` (class `AiBoat`, Node3D), `world/traffic/ai_boat_data.gd` (class `AiBoatData`, Resource: type, length, berth, route, schedule)
- `world/traffic/traffic.gd` (class `Traffic`, Node in World): spawning, schedules, rails, save
- `sim/colregs.gd` (class `Colregs`, static): roles and CPA
- `world/traffic/collision_warning.gd` (HUD warning logic)
- `data/traffic/tropical.tres` (the fleet)
- `learn/checkers/give_way_checker.gd` (logbook rule)
- `tests/test_colregs.gd`, `tests/test_traffic.gd`

## 4. Interfaces

```gdscript
class_name Colregs extends RefCounted
enum Kind { SAIL, POWER, SHIP_IN_CHANNEL }
enum Role { NONE, GIVE_WAY, STAND_ON, BOTH_GIVE_WAY }
static func cpa(p1: Vector2, v1: Vector2, p2: Vector2, v2: Vector2) -> Vector2   # (distance m, time s); time < 0 = already past
static func role(own: Dictionary, other: Dictionary) -> Role
# a vessel dict: { "pos": Vector2, "vel": Vector2, "heading": float, "kind": Kind, "tack": int (−1 port, +1 starboard, 0 power), "in_channel": bool }
static func describe(own: Dictionary, other: Dictionary, role: Role) -> String    # "Give way: sailboat on your starboard bow"
```

```gdscript
class_name AiBoat extends Node3D
enum Type { SLOOP, MOTORBOAT, FREIGHTER }
var data: AiBoatData
var pos: Vector2; var heading: float; var speed: float
var on_rails: bool
func vessel() -> Dictionary
func hold_after_contact() -> void      # stop and wait 10 s
```

```gdscript
class_name Traffic extends Node
signal encounter_resolved(other_id: StringName, role: Colregs.Role, cpa_m: float)   # logbook and Learn K5
func spawn_encounter(kind: StringName, relative: Dictionary) -> AiBoat   # Learn K5/C12 scenarios: kinds head_on_power, crossing_power_starboard, overtaking, sail_port_starboard, sail_windward_leeward, ship_in_channel
func boats() -> Array[AiBoat]
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void
```

## 5. Behaviour

**Fleet** (spec section 26; tropical `data/traffic/tropical.tres`, 8 boats): 1 freighter (60 m, 8 kn, Port Calder cargo quay ↔ Isla Verde and Coral Bay alternately, a round every 6 game hours), 3 motorboats (8–10 m, 14–18 kn, between random docks, one trip per 1–3 game hours), 4 sloops (9–11 m, sailing between islands and anchorages, 1–2 legs per game day). Each has a fixed home berth (never one of the 2 berths kept free per harbour) and waits there between trips. Departures follow the game clock; between trips they sit docked.

**Motion** (spec M11): sloops use a cheap model, not full physics: speed = polar speed for their TWA and TWS (ticket 04's polar table), turn rate up to 20°/s, tacking through 90° when the course is upwind (beat at the polar's best TWA, tack every 2–4 min or at the layline), jibing downwind at TWA 150°; heel visual = 15° × min(1, TWS/15) to leeward when sailing; sails shown at a fixed trim. Motorboats and the freighter: speed toward route waypoints, turn rate 10°/s (freighter 3°/s), slowing to 3 kn inside marinas. All bob on `Waves.height` (visual only) and keep to their routes, which are polylines through channel marks and fairways (author them in the data file; they keep 1 m clear of contact shapes and never cross land or water shallower than their draft + 1 m: check with a test).

**Rails** (spec I5): during passage mode, boats beyond 2 km of the player move along their routes at their nominal speed with no avoidance logic and no contact checks.

**Rules** (`Colregs.role`; COLREGs; the player counts as POWER when the engine is running, else SAIL; the freighter is SHIP_IN_CHANNEL inside a channel polygon — the marina approach and the atoll passes from 66's marks, 150 m wide along the mark line):
- Overtaking (Rule 13) first: the vessel coming up from more than 22.5° abaft the other's beam (relative bearing of own position from the other vessel between 112.5° and 247.5°) and faster gives way, whatever the types.
- SHIP_IN_CHANNEL vs SAIL or POWER under 20 m (Rule 9): the small boat gives way (must not impede).
- POWER vs SAIL (Rule 18): power gives way.
- POWER vs POWER: head-on (each sees the other within ±6° of its bow, Rule 14) → BOTH_GIVE_WAY (both turn to starboard); crossing (Rule 15) → the one that has the other on its starboard side (relative bearing 0°–112.5°) gives way.
- SAIL vs SAIL (Rule 12): different tacks → port tack (wind over the port side) gives way; same tack → the windward boat gives way.
- Roles only apply when the CPA is under 150 m and TCPA is between 0 and 6 min; otherwise NONE.

**AI actions:** Give-way: power turns 30° to starboard (or slows to half speed if a turn would put it into shallow water or the channel edge), holds until the CPA is over 150 m and opening, then returns to its route. Sail: bears away 30° to pass astern (port-tack and windward give-way), holds until clear. Both early: action starts when TCPA ≤ 3 min. Stand-on: hold course and speed; if the CPA is still under 30 m at TCPA ≤ 30 s, take avoiding action (Rule 17): hard to starboard (sail: bear away hard). Never turn to port for a vessel on their own port side (Rule 17c).

**Player warnings** (spec section 25 and I16): when the player and an AI boat have CPA under 50 m within 3 min, an amber event message under the compass tape: "Collision course: sailboat 30° to starboard, 1.8 min", followed by the role text from `Colregs.describe`: "Give way: power-driven vessel on your starboard bow" / "Stand on: hold your course and speed". Re-shown every 20 s while it lasts. Under auto-sail: auto-sail does the give-way action itself (same rules as the AI above); as stand-on it holds course (ticket 08 gets a small hook `Autopilot.avoid_override(course, speed_factor, until)`).

**Contact** (spec section 26): every contact episode between the player and an AI boat emits `Events.boat_contact(ai_id, closing_speed_mps)` once (the signal is declared by ticket 57; Learn fails any such contact). Each AI boat has a 12-point hull outline scaled to its length; contact uses 65's spring and damper on both boats (the AI boat's response uses its own mass: sloop 5,000 kg, motorboat 4,000 kg, freighter immovable); damage to the player 10% per m/s of closing speed above 0.5 m/s; the AI boat stops and holds 10 s after contact, then resumes. A hard touch message "Collision!" (alarm).

**Lights** at night: sloops under sail: sidelights + stern; motorboats and sloops under power: + steaming light; freighter: two masthead lights (forward lower, aft higher), sidelights, stern light (reuse `NavLights` with a per-type config).

**Logbook rule** (spec 34.1 K5/C12): 3 give-way encounters (player had the GIVE_WAY role, hand sailing or hand motoring) that end with CPA ≥ 100 m → `LearnProgress.tick_skill(&"rules_of_road")` (counts persist in learn.json).

**Saving:** register `ai_boats` with `SaveGame` (25): each boat's position, heading, speed, route index, schedule state, hold timer.

## 6. Steps

1. `Colregs` with tests (pure math). 2. Fleet data, AI motion, schedules, berths. 3. AI give-way and stand-on behaviour. 4. Player warnings; auto-sail hook. 5. Contact and lights. 6. Rails; save; encounter spawner; logbook checker. 7. Tests; quality scenario.

## 7. Tests

- `test_colregs.gd`: CPA of two boats on crossing tracks (known answer); each rule above with one case and its mirror (overtaking from 135° relative → overtaker gives way; port vs starboard tack; windward vs leeward on the same tack; power vs sail; head-on power both give way; crossing power from starboard; small sail vs ship in channel).
- **20 scripted crossings** (spec acceptance): `spawn_encounter` for each kind at several angles (20 cases): each AI boat gives way or stands on as the rules require, and CPA ends ≥ 100 m when the AI gives way.
- Routes never enter water shallower than draft + 1 m or come within 1 m of contact shapes (sample every 2 m).
- Player warning appears for a CPA of 40 m at 2 min and names the right role.
- Contact: a motorboat driven into the player at 2 m/s → both pushed apart, damage (2 − 0.5) × 10 = 15% ± 1, AI holds 10 s; `Events.boat_contact` emitted once per contact episode.
- Save and load restores every AI boat's state.

## 8. Quality gates

Behaviour scenario `traffic_day` (new): 2 game hours (10 real minutes) at ×1 headless with all 8 boats: no AI–AI contact, no AI grounding, every AI encounter resolved with the right roles (count and list in the report). Render stills `traffic_harbor` (Port Calder entrance with the freighter and a motorboat) and `traffic_night` (lights): rubric "Boats" (a new rubric line added to `tests/quality/rubric.md`: AI boats look like their types in the low-poly style and move believably; lights are correct).

## 9. Out of scope

- Sound signals and fog: 62. K5/C12 lesson scripts: 64. VHF chatter: not in v1.

## 10. Done when

- [ ] Tests and the quality gates pass.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#36 AI traffic and the rules of the road".
