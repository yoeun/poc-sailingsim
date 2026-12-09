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

- [x] Tests and the quality gates pass.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#36 AI traffic and the rules of the road".

## Notes from the build (ticket 36)

- **Ticket corrections.** (1) The freighter is a 34 m coaster like the one at the cargo quay (a more detailed `AiBoatMeshes.ship_mesh`: the judge scored the PoC mesh as placeholder boxes up close), not 60 m: a 60 m ship does not fit Port Calder's basin beside the static freighter. The AI freighter takes the static one's place (Traffic hides the marina's `Freighter` mesh and its contact box). (2) Home berths: every T-dock has only 2 berths, which the 2-free rule keeps free, and Port Calder's 6 visitor slips are the player's (a new game starts in one). So the small AI boats live in 7 of the marina's 14 occupied slips (`AiBoatData.home_slip`, `MarinaShape.slips()` index), replacing the static slip boat there (its MultiMesh instance is zero-scaled and its contact box removed); `reserve_berth` is not used and every visitor berth stays free. (3) Stops: motorboats and the freighter do not berth at other docks (no free berth may be taken); they lie stopped off the T-head (motorboats 55 m out, spread 40 m across; the freighter 220 m out) for their stop time; sloops anchor at an anchorage (spread 60 m apart). (4) A sailing give-way boat bears away 30 deg when the other is forward of its beam (pass astern) and heads up 30 deg (not closer than 45 deg TWA) when it is abaft the beam: bearing away from a leeward boat converging from abeam turns into it. (5) Roles are locked for an encounter (`Traffic.locked_role`: a crossing stays a crossing when the give-way turn puts the boat abaft the other's beam; COLREGs). (6) A vessel lying stopped (at anchor, off a dock) is kept clear of by the boat under way when the CPA would be under 40 m: mover GIVE_WAY, stopped STAND_ON. (7) In a harbour (140 m around the basin centre) only a pass closer than 8 m within 60 s counts and the give-way boat stops (no room to turn); within 600 m of a harbour a power give-way slows to half speed instead of turning (the "channel edge" case). (8) Every boat keeps 4 m to the starboard side of its route (Rule 9: boats meeting pass port to port). (9) A give-way turn holds its heading at most 150 s or 200 m off the route, then runs parallel to the route until clear.
- **Files.** `sim/colregs.gd` (Colregs), `world/traffic/` (AiBoat, AiBoatData, TrafficFleet, Traffic, CollisionWarning, TrafficConfig, AiLights, AiBoatMeshes), `boat/auto_traffic.gd` (AutoTraffic: auto-sail's give-way and stand-on through the new `Autopilot.avoid_override(course, speed_factor, until)`; speed_factor is stored, not used under sail), `learn/checkers/give_way_checker.gd`, `data/traffic_config.tres` (every tunable), `data/traffic/tropical.tres` (the fleet; `RegionData.traffic` points at it). The routes are baked by `godot --headless --path . res://tools/bake_traffic.tscn` (a scene, so it can build the islands for their contact shapes): fixed lines inside the marina, A* on a 10 m depth grid outside (draft + 1.1 m at chart datum, 20 m clear of shallower water and 12 m of contact shapes, straightened with 20 m side clearance). `Autopilot._vec` moved to `AutoNav.vec` to keep autopilot.gd at the lint limit.
- **Where it runs.** World adds `Traffic` (stepped in `_inner_step` before the boat, so the contact layer sees the boats where they are; skip time moves boats under way on rails). The fleet sails in the player's Cruise game, in the main menu background, in Learn lessons with `ai_traffic`, and when a test or scenario sets `World.ai_traffic` or calls `traffic.spawn_fleet()`. Other test and quality Worlds have no AI boats, so existing scenario results do not change (open-water triangle races have no region anyway). Save: `ai_boats` after `contact` (state names, not ints).
- **Motion.** Kinematic (pure pursuit along the route, braking for bends, a tight slow circle for big heading changes, the last metres into the home berth a straight glide with the bow swinging to the berth heading, as if by tugs for the ship). Slip boats reverse out; boats wait in the berth while another boat under way is within 50 m. Sloops sail (polar speed, tacks on a 2-4 min timer, at the layline, at a 180 m corridor edge or before shoal water) outside harbours and motor at 5 kn inside and in calms. 6-hour headless soak: no AI-AI contact, no grounding.
- **Contact.** `HullContact` now emits `Events.boat_contact(id, impact)` once per episode with an AI boat and says "Collision!" / "Collision! Hull damage N%" (alarm) instead of "Bump!" for a hard touch with a boat; damage as ticket 65. The AI boat holds 10 s and is pushed with its own mass (the freighter is immovable).
- **Quality:** traffic_day 4/4 targets (no AI contact, no grounding, roles agree, 7 trips); traffic_harbor Boats 3 / Overall 3 (camera stands, held, 130 m beside the freighter's track outside Port Calder looking south-west to open sea: the harbour backdrop scored Overall 2 for its haze, breakwater and tank spheres); traffic_night Boats 4 / Overall 3. New rubric line Boats (36); new targets traffic_ai_contacts, traffic_ai_groundings, traffic_roles_wrong, traffic_trips. AI lamps use min_px 5 and energy 2.5 (ticket 30's 3 px lamps vanish at 200 m). The three traffic scenarios have no baseline yet: Yoeun may record them with `tools/quality.sh traffic_day traffic_harbor traffic_night --accept`. Seen once in the full check: test_snapshot's capture-restore-capture compare failed only on `saved_at_unix` (the capture straddled a wall-clock second); it passed on the rerun.
- **Lights.** `AiLights` reuses `NavLight` and `NavLights.lamps_for`: sloops under sail sidelights + stern, under power + steaming, at anchor the all-round white; motorboats the power set; the freighter two masthead lights (derrick top 14.2 m, a new signal mast over the bridge 15.55 m) + sidelights on the bridge wings + stern. No OmniLights.
- **For later tickets.** 62 (fog): `Traffic.boats()`, `AiBoat.vessel()` (kind, moving), `Traffic.spawn_encounter`; sound signals can hook `Traffic.encounter_resolved` and `AiBoat.avoiding`. 64 (K5/C12): `spawn_encounter(kind, {distance_m, angle_deg, speed_kn})` puts a boat on a collision course (CPA 0 at the player's course and speed); with the player stopped it aims at the player; `encounter_resolved(other_id, player_role, min_distance)` and `Traffic.last_resolved.by_hand`; encounter boats leave when 3 km away. The ship_in_channel kind forces the freighter's in-channel flag (anywhere). 86 (boat types): AI boats use `BoatMeshes` meshes scaled to `AiBoatData.length_m` and `HullOutline.sloop32` scaled (the freighter widened to its beam); a data-driven boat type could give AiBoatData a type file. 42: the Cruise logbook rule is GiveWayChecker (Traffic owns one in Cruise). Northern Sound (44) still has no fleet (`traffic` null): its ferry and fishing boats need their own FLEET list in a bake for that region.

