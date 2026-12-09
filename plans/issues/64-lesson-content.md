# 64 Keelboat and Coastal Cruising lessons

Milestone: M12 Learn mode · Status: see README

## 1. Goal

Write the 24 lessons of the two courses on top of the Learn framework: 9 Keelboat lessons (K1–K9) and 15 Coastal Cruising lessons (C1–C15). Each lesson gets its start state, brief, checker with exact pass and fail rules, and automated tests that pass it by doing it right and fail it once for every fail rule. When this ticket is done, both courses can be completed end to end and both certificates earned.

## 2. Depends on

- 34–42 (heave-to, MOB, AI traffic and `spawn_encounter`, channels and `ChannelChecker`, chart plotting, tides, forecasts, heavy weather, logbook checkers), 57 (framework, `SkillChecker`, `LessonHarness`, `InputRecording`), 58 (secure, moorings, `place_at_berth`), 59 (command wheel, `had_command`), 60 (systems), 61 (emergencies), 62 (fog, `FogSignalChecker`), 63 (`QuizHost`, banks, menu stage).

## 3. Files

- `data/lessons/keelboat/K1.tres` … `K9.tres`, `data/lessons/coastal/C1.tres` … `C15.tres`, and the C13 scenario lessons `C13_water.tres`, `C13_steering.tres`, `C13_prop.tres`, `C13_engine.tres`, `C13_rigging.tres`, `C13_dragging.tres`, `C13_grounding.tres`, `C13_fire.tres`, `C13_quiz.tres`
- `data/lessons/spots.tres` (class `LessonSpots`: named positions and headings in the tropical region)
- `learn/checkers/lessons/k1_checker.gd` … `c15_checker.gd` (one per lesson; C13 scenarios share `c13_checker.gd` with a `scenario` param)
- `learn/lesson_marks.gd` (class `LessonMarks`: temporary practice marks and numbered spot floats spawned by checkers)
- `learn/lesson_data.gd`, `ui/learn/course_screen.gd` (add `parent`, below)
- `data/text/lessons_en.csv` (titles, briefs, steps, fail texts)
- `tests/lesson_bots/<id>_bot.gd` (scripted players), `tests/helpers/input_script.gd` (class `InputScript`)
- `tests/test_lessons_keelboat.gd`, `tests/test_lessons_coastal.gd`, `tests/test_lesson_spots.gd`

## 4. Interfaces

```gdscript
# lesson_data.gd addition (ticket 57's resource)
@export var parent: StringName = &""     # C13 scenarios: &"C13". Children show in a sub-list under their parent row; the parent passes when every child has passed (LearnProgress.record_pass on the last child also records the parent)
```

```gdscript
class_name LessonSpots extends Resource
@export var spots: Dictionary = {}       # id → { "pos": Vector2, "heading_deg": float }
static func get_spot(id: StringName) -> Dictionary
```

```gdscript
class_name LessonMarks extends RefCounted
static func spawn_practice(world: Node, id: StringName, pos: Vector2) -> Node3D    # yellow practice mark (ticket 66 look), removed with the lesson
static func spawn_spot_float(world: Node, label: String, pos: Vector2) -> Node3D   # white float with a big number board "1", "2", "3"
```

```gdscript
class_name InputScript extends InputRecording   # tests only
func _init(lesson_id: StringName, step: Callable) -> void   # step(world, tick) -> Dictionary of getter values and "c": commands for this tick
```

A bot is a script `tests/lesson_bots/<id>_bot.gd` with `func step(world: Node, tick: int) -> Dictionary`; it plays the lesson through `InputRouter.playback` with an `InputScript`, so the boat is driven exactly as by a player (stick, triggers, buttons, wheel commands). Bots may use ticket 08's static helper maths (heading PD, trim targets) to compute their stick and trigger values. Each bot takes a `fault` argument: `&""` for the good run, or the name of one fail rule to commit on purpose.

## 5. Behaviour

### Shared rules (spec 34.1; already enforced by ticket 57)

Steps in order unless "any order"; commands must be given 0–10 s before the trigger moment (tack: bow crosses the wind, i.e. the `tacked` event; jibe: `boom_crossed`; anchor: anchor state leaves UP); common fails (hard touch over 0.3 m/s, grounding, collision, crash jibe = boom crosses with main sheet over 0.5, knockdown = heel over 35° for 3 s, time limit); irons = STW under 0.5 kn with |TWA| under 35° for 15 s, a fail only where marked; "trim held" = `LearnMath.trim_ok` for both sails at least 80% of the window. All lessons use region `tropical`, `learn_day_rate` 1, weather Sunny unless stated, gustiness 0.3, the seed `"lesson_<id>"`.

### Spots (`data/lessons/spots.tres`)

Choose exact coordinates that meet each constraint and record them; `test_lesson_spots.gd` checks the constraints. A lesson names its spot in `LessonData.start_spot` (added by the build): the spot's position and heading replace `start_pos` and `start_heading_deg`.

| Spot | Constraint |
| --- | --- |
| `open_south` | 2.5–3.5 km S (bearing 170–215°) of Port Calder's entrance point, depth ≥ 40 m everywhere within 800 m and ≥ 20 m within 1.1 km, no land, reef, island or mark within 1.1 km (corrected by the build: the water SSW of Port Calder is shallow with reefs and cays; nowhere within 3 km has 40 m for 1.5 km around) |
| `open_east` | 1.5 km W of Blue Lagoon's pass, depth ≥ 15 m within 500 m, no mark within 1 km (corrected: 20 m is not there) |
| `bl_outside_pass` | 600 m outside Blue Lagoon's pass on its centreline, heading 080° (into the pass) |
| `pc_clear` | 400 m outside Port Calder's entrance point on the entrance line, heading 250° (away from the marina) |
| `pc_inside` | inside Port Calder's basin, 60 m from the visitor slips, heading toward them |
| `palm_bay_approach` | 900 m downwind (WSW) of `palm_cay_lee`, heading toward it |
| `bl_moor_approach` | 150 m downwind of the Blue Lagoon mooring field's nearest ball, inside the lagoon (the field lies just inside the pass, so "downwind" of it is inside the lagoon only with a westerly: C9's wind blows from 255°, and the spot heads 255° to the ball) |
| `lee_shore_start` | 1.0 km ENE of Mount Ashby's east-north-east coast, so the 075° wind blows the boat toward that coast (a lee shore). Also record `lee_shore_line`: two points 1 km apart along that coast's 5 m depth contour |

### Lessons

Each block: start state (LessonData fields), steps (exact checklist texts in quotes), rules, fails, limit, logbook link (already built in 42, nothing to do here), and the bad runs the tests must include (one per fail rule).

**K1 The boat** (Keelboat, menu only, limit none). Menu stage, slow orbit. One step "Name 20 parts of the boat (16 to pass)": `quiz_requested(&"boat_parts", 20, 16, {})`; pass on ≥ 16. Bad run: 15 right.

**K2 Points of sail** (open_south, 12 kn, beam reach: `wind_twa_deg` 90, start STW 5 kn, main and jib up, sheets 0.45, limit 600 s, `any_order`). Steps: "Close-hauled for 30 s", "Close reach for 30 s", "Beam reach for 30 s", "Broad reach for 30 s", "Run for 30 s" — each a `WindowTimer(30, 0.8)` fed with (point of sail matches and trim held); when one completes, a quiz of one generated question (`points_of_sail`, 1, 0, { "point": that point }) asks its name; count right answers. Pass: all 5 holds and ≥ 4 right names. Fail: fewer than 4 right after the 5th ("Named only 3 of 5 points of sail"). Bad runs: hold 25 s only and time out; answer 2 wrong.

**K3 Tacking and jibing** (open_south, 12 kn, close-hauled starboard tack `wind_twa_deg` −45, STW 5 kn, limit 900 s, `irons_fails`). Steps: "Tack 1" … "Tack 4" then "Jibe 1" … "Jibe 4" (tacks first, then jibes). A tack counts at `tacked` when `had_command(&"ready_about")` and `had_command(&"hard_alee")` (the latter given after the former) and STW is back above 2 kn within 20 s. A jibe counts at `boom_crossed` when `had_command(&"ready_to_jibe")` and `had_command(&"jibe_ho")` and the main sheet ≤ 0.3. Fails: a tack or jibe with a missing command ("Call 'Ready about' then 'Hard alee' before the bow crosses the wind"); STW not back above 2 kn within 20 s ("Lost all speed in the tack"); main sheet 0.3–0.5 at the jibe ("Sheet the main in to the centre before jibing"; over 0.5 is the common crash jibe). Bad runs: no command; slow tack (stall); crash jibe; irons 15 s; time out.

**K4 Out of irons** (open_south, 12 kn, `wind_twa_deg` 0, STW 0, main and jib up with sheets 0.5 (luffing), limit 60 s). Brief names the tack: "Sail away on starboard tack" (wind over the starboard side; `params.tack = +1`). Step "Sail away on starboard tack: TWA 60° or more and 2 kn" — pass when TWA ≥ 60° on the named side and STW ≥ 2 kn at the same moment. Fail: TWA ≥ 60° on the other side with STW ≥ 1 kn ("Wrong tack"). Bad runs: wrong tack; time out.

**K5 Rules of the road** (open_south, 10 kn from 075°, start heading 165° under sail at 5 kn, engine off, `ai_traffic` false, limit 1200 s). Six encounters in order, each spawned with `Traffic.spawn_encounter` 1.5 nm away on a collision course (CPA 0 m at the player's current course and speed), the next 60 s after the last resolves: `head_on_power` (player under power: the step's brief line says "Start the engine for this one" and the encounter spawns once the engine is RUNNING in gear), `crossing_power_starboard` (power, the other from starboard: player gives way), `overtaking` (player overtaking a slower motorboat: gives way), `sail_port_starboard` (both under sail, the player on port tack: gives way; spawn with the player on port tack), `sail_windward_leeward` (same tack, the player to windward: gives way), `ship_in_channel` (the freighter in Port Calder's approach channel; the player under sail must not impede it: gives way). Steps: one per encounter, "Head-on under power", "Crossing from starboard", "Overtaking", "Port tack meets starboard tack", "Windward boat", "Ship in a channel". Each resolves when `encounter_resolved` arrives (ticket 36). The player's role comes from `Colregs.role`. Give-way pass: an alteration of ≥ 20° of course or a speed cut to ≤ 50% started before the time to CPA is 2 min, and final CPA ≥ 100 m. Stand-on pass (if a spawn makes the player stand on): heading within ±10° and speed within ±20% until the CPA is under 200 m, or a `five_short` sound first and then any action. Pass: 6 of 6. Fails: CPA under 50 m ("Too close: 42 m"); acting as the wrong role ("You had right of way: hold your course and speed" / "You must give way: act early and clearly"). Bad runs: hold course on the crossing (give-way failure); turn as stand-on; CPA 40 m.

**K6 Aids to navigation** (bl_outside_pass, 10 kn from 170° (a beam reach in and out of the pass, which faces 260°), engine allowed, limit 900 s). Steps: "Enter the pass with every mark on its correct side" (`ChannelChecker` with `channel_id = &"blue_lagoon_pass"`, returning), "Reach the anchorage marker" (within 30 m of `blue_lagoon_inside`'s marker), "Leave through the pass" (leaving direction, all marks correct), "Marks quiz: 8 of 10" (`marks`, 10, 8). Fail: a mark on the wrong side ("Wrong side of the green can 1: keep green to port when returning"). Bad runs: wrong side entering; quiz 7/10.

**K7 Person overboard under sail** (open_south, 12 kn, broad reach `wind_twa_deg` 130, STW 6 kn, engine off, limit 0 (the MOB rule has its own 4 min)). A `DummyOverboard` drops 30–90 s after Start (seeded). Steps: "Call 'Man overboard' within 5 s" (`had_command(&"man_overboard", 5)` checked 5 s after the drop), "Stop with the bow within 3 m of the dummy below 1 kn". Uses `MobChecker` (ticket 35) with `require_command = true`, `allow_engine = false`. Fails (35): too fast within 1 m ("Too fast: you'd hit them"), engine used, 4 min. Bad runs: no call; passing at 2 kn; engine start; time out.

**K8 Leaving and returning** (start_berth `port_calder_visitor#0`, engine off, main DOWN, jib furled 0, 12 kn from 075°, limit 1500 s). Steps in order: "Start the engine" (battery on, gear neutral, `Motor` RUNNING; starting in gear fails as in C2), "Cast off" (`cast_off` event), "Clear the slip" (CoG 30 m from the berth marker), "Hoist the main" (main UP), "Unfurl the jib" (furl ≥ 0.9), "Round mark 1" and "Round mark 2" (two practice marks spawned 400 m and 800 m from `pc_clear`, positions in params; rounding = passing within 30 m and then the bearing to the mark changing by > 90°), "Furl the jib" (furl ≤ 0.05), "Drop the main" (main DOWN), "Secure at a dock or pick up a mooring" (`secured` event anywhere). No commands. Bad runs: hard touch leaving the slip; time out.

**K9 Safety and rules** (menu only, limit none). One step "20 questions (16 to pass)": `safety_rules`, 20, 16. Bad run: 15 right.

**C1 Boat checks** (start_berth `port_calder_visitor#0`, time 18:30 (dusk), checker param `systems`: battery OFF, every breaker off, `any_order`, limit none). Steps: "Battery switch to 1, 2 or Both", "Nav lights breaker on", "VHF breaker on", "Instruments breaker on", "Nav lights on (seen from the dock)", "Radio check on channel 9 or 68". The nav-lights step completes when `NavLights.lights_on()` is true and the sidelights are visible: the check briefly (2 s) cuts to a dock camera 20 m off the bow showing the lights, then back. The radio check completes on `radio_check` with `answered`. Fail: `engine_refused` with `battery_off` ("Starting the engine with the battery off"). Bad run: try to start the engine first.

**C2 Engine and leaving the slip** (start_berth `port_calder_visitor#0`, engine off, battery Both, main DOWN, jib 0, 8 kn, limit 480 s). Steps: "Battery on" (already on: ticks at once, it stays in the list to teach the order), "Gear in neutral" (throttle step neutral when the start is pressed), "Start the engine", "Cast off", "Back out of the slip" (astern until CoG 15 m from the marker), "Reach the fairway" (within 30 m of the marina entrance point). Fail: `systems_changed(&"engine_started_in_gear")` ("Started in gear: always start in neutral"). Bad runs: start in gear; hard touch on the finger pier.

**C3 Piloting out** (start_berth `port_calder_fuel#0`, engine off, 10 kn, chart opens at Start (the runner calls the chart open once), limit 1200 s). Steps: "Leave the dock", "Every mark on its correct side to the safe-water buoy" (`ChannelChecker` `port_calder_entrance`, leaving), "Reach the safe-water buoy" (within 50 m), and 3 chart questions asked one at a time at the 1st, 2nd and 3rd mark passed (`chart`, 1, 0 each, counted: pass needs 2 of 3 right at the end). Fails: a mark on the wrong side; fewer than 2 of 3 right ("Chart questions: 1 of 3"). Bad runs: wrong side; 1 of 3.

**C4 Compass course** (pc_clear, engine running ahead at step 0.66, main DOWN, jib 0, 10 kn, limit 600 s). The brief gives the course: the magnetic course from `pc_clear` toward `open_south`, rounded to 5° (shown "Steer 215° magnetic" via `NavUtil`). Step "Steer 215°M for 5 minutes" — 300 s window, out-of-band time (|heading − course| > 5°) accumulated; pass at 300 s with total out-of-band ≤ 10 s; if the out-of-band total exceeds 10 s the window restarts with a hint "Over 10 s off course: starting the 5 minutes again". Fail only on the time limit. Bad run: weave ±8° (time out).

**C5 Sails and trim** (open_south, main DOWN, jib 0, engine off, wind starts 8 kn, limit 1200 s). Wind ramps: the checker calls `Wind.main.set_target(from, kn × 0.514444, 0.3)` (90 s ramps, ticket 03) at each phase. Steps: "Hoist the main", "Unfurl the jib", "Trim both sails for 30 s at 8 kn" (`WindowTimer(30, 0.8)` on trim held); then wind → 15 kn: "Reef 1 and furl the jib to 75% or less", "Heel under 25° for a minute" (`WindowTimer(60, 0.8)` on heel < 25°); then 22 kn: "Reef 2", "Heel under 25° for a minute"; then 10 kn: "Shake out both reefs", "Unfurl the jib fully" (furl ≥ 0.95). The next phase's wind change starts when the previous step completes. Fail: knockdown (common); no lesson-specific fails. Bad runs: never reef at 22 kn (time out or knockdown).

**C6 Sailing skills** (open_south, 14 kn, in irons: `wind_twa_deg` 0, STW 0, main UP, jib 1.0, limit 1500 s, `irons_fails` after the first step only: the checker sets `runner.rules.irons_fails = true` once step 1 completes). Steps: "Get out of irons" (K4 rule, either tack), "Wing-on-wing for 60 s" (TWA 150–180°, `jib_side_mode` poled out to windward, 60 s continuous), "Tuck in reef 1 while sailing over 2 kn" (reef 1 completed with STW > 2 kn throughout the 6 s), "Drop the main and furl the jib" (main DOWN, furl ≤ 0.05; any order inside this step). Bad runs: irons for 15 s after step 1; reef while stopped (hint "Keep sailing while you reef", the step simply doesn't tick; then time out).

**C7 Heaving to** (open_south, 16 kn, close-hauled starboard `wind_twa_deg` −45, STW 5.5 kn, limit 600 s). Steps: "Tack with the jib backed (hold L2)" (`tacked` with `jib_side_mode` backed afterwards), "Ease the main (0.6 or more)", "Lock the helm 15° or more to windward", "Hove to for 2 minutes" (`HoveToChecker` 34: `is_hove_to` continuously with STW < 2 kn for 120 s), "Get going again: over 3 kn within 60 s" (from the moment the helm is unlocked). Fail: a jibe while hove to ("Jibed while hove to"). Bad runs: jibe; never ease (time out).

**C8 Anchoring** (palm_bay_approach, 12 kn from 075°, main UP, jib 1.0, engine off, limit 1200 s). Three spot floats spawned in `palm_cay_lee` (params, positions recorded): spot 1 sand, sheltered, depth at the day's lowest tide ≥ 2.5 m; spot 2 coral (2.5 m+); spot 3 sand but < 2.5 m at low tide (fine now, too shallow later); the brief shows a tide table (39) and the chart. Steps: "Pick a spot: sand, shelter and 2.5 m (8 ft) at low tide" (the anchor must be let go within 25 m of spot 1), "Head to wind under power" (engine RUNNING, |TWA| < 20° at the drop), "'Prepare to anchor'" (command within 120 s before the drop), "'Let go' with STW under 0.5 kn" (command 0–10 s before the anchor leaves the roller; STW < 0.5 kn at that moment), "Scope 5:1 or more" (`Anchor.scope() ≥ 5` once SET), "Set it: half astern for 20 s, under 2 m of drag" (throttle step at half astern for 20 s continuous, anchor position moves < 2 m), "Raise the anchor and get under way (2 kn)". Fails: the drop within 25 m of spot 2 or 3 ("Wrong spot: coral bottom" / "Wrong spot: too shallow at low tide"); drag over 10 m at any time ("Anchor dragged 12 m"). Bad runs: wrong spot; scope 3:1 dragging; no "Let go".

**C9 Mooring** (bl_moor_approach, engine running neutral, main DOWN, jib 0, 10 kn, limit 600 s). Step "Pick up the mooring" (`secured` with a mooring id), "Lie to it for 30 s" (still MOORED after 30 s), "Cast off and motor clear" (`cast_off`, then CoG 30 m from the ball). Fails: `ManualDocking.ball_under_hull` true with SOG > 0.3 m/s ("Ran over the mooring ball"); throttle not neutral while `prop_near_pennant(2.0)` ("Prop in gear next to the pennant: you'd wrap it"). Bad runs: run over the ball; gear near the pennant.

**C10 Person overboard** (open_south, 12 kn broad reach, STW 6 kn, two runs, limit 0). Run 1 under power: the brief says start the engine; the main is DOWN and jib furled at start (`main_state` DOWN, `jib_furl` 0, engine RUNNING at step 0.66). Run 2 under sail: after run 1 passes, the checker resets the boat to the start state with sails up and engine off and drops a new dummy. Each run: K7 rule, `MobChecker` with `allow_engine` true for run 1, false for run 2. Steps: "Run 1 (power): call 'Man overboard'", "Run 1: recover the dummy", "Run 2 (sail): call 'Man overboard'", "Run 2: recover the dummy". Extra fail: gear engaged with the dummy within 5 m ("Never engage the prop near someone in the water"). Bad runs: gear in near the dummy; run 2 too fast.

**C11 Weather and lee shores** (start_berth `isla_verde_dock#0` (harbour), 12 kn, partly cloudy, limit 1500 s). Phase 1 (docked): the forecast board shows (ticket 40); step "Forecast: 2 questions" (`forecast`, 2, 2, ctx = the board's data); step "Choose a sail plan" (a 4-option card from the same QuizHost with a fixed question in `lessons_en.csv`: "Squalls and 20–25 kn forecast. Which sail plan?" right: "Reef 1, jib 75%"). Phase 2: the boat is moved to `lee_shore_start` (fade to black 1 s), sails per the chosen plan; `Squalls.spawn_now(6000)` upwind (gust front 25 kn); step "Reef 1 before the gust front arrives" (reef ≥ 1 complete before the cell's gust front reaches the boat, ticket 41's rule). Phase 3: wind 20 kn steady from 075° for 10 min: step "10 minutes in 20 kn, never within 200 m of the lee shore" (distance from the hull outline to `lee_shore_line` ≥ 200 m for 600 s; closer than 200 m resets the window with a hint). Fail: inside 100 m of the lee shore ("Too close to the lee shore"). Bad runs: wrong forecast answer; no reef before the front; sail into 90 m.

**C12 Rules of the road: day, night, fog** (open_south, 10 kn, limit 1800 s). Part 1 (12:00): 3 encounters (crossing_power_starboard, sail_port_starboard, overtaking) with K5 rules; the player is under sail. Part 2: `Clock.skip_game_seconds` to 21:00 (lights on); 3 encounters (head_on_power, sail_windward_leeward, crossing_power_starboard): before each, a one-question card "What vessel is this?" with the matching `night_lights` picture (`night_lights`, 1, 1, { "tags": [the encounter's config] }), then K5 rules. Part 3: fog on (`FogOverlay.set_active(true)`, 6 kn wind), `FogSignalChecker` active for the rest of the lesson; 1 encounter (head_on_power heard before seen; give way). Steps: one per encounter (7) plus "Name the vessel by its lights" ×3 and "Fog: signals every 2 minutes and under 4 kn" (completes when part 3's encounter resolves with no fog fail). Fails: K5's; the night-lights question wrong ("That was a power-driven vessel seen from starboard"); fog signal late over 30 s; over 4 kn in fog for 30 s. Bad runs: wrong light answer; late fog signal; 5 kn in fog.

**C13 Emergencies** (parent lesson; passes when all 9 children pass). Children (course coastal, `parent = &"C13"`), each its own start, limit and steps; the brief of each names the emergency only after Start (the start shows "Something will go wrong. Deal with it."):
- `C13_water` (open_south, 10 kn reaching, limit 300 s): `Emergencies.start(&"taking_on_water", { "seacock": &"galley_sink" })` 20 s after Start. Steps "Close the right seacock within 90 s" (from the alarm), "Pump the bilge under 10%". Fail: sinking; the 90 s passing ("Water still coming in after 90 s").
- `C13_steering` (open_south, limit 300 s): steering failure at 20 s; steps "Call 'Rig emergency tiller' within 60 s", "Steer to the practice mark" (within 30 m of a mark spawned 600 m ahead).
- `C13_prop` (pc_clear under power, limit 300 s): fouled prop armed; the brief says "Back down to stop" (the player must go full astern; the stall follows); steps "Engine off within 10 s of the stall", "Sail 200 m clear".
- `C13_engine` (palm_bay_approach under power, sails stowed, limit 900 s): engine failure at 30 s; steps "Get sail up", "Sail to the anchorage and anchor" (C8's scope and set rules, any sand spot in `palm_cay_lee`).
- `C13_rigging` (open_south, 15 kn close-hauled, limit 300 s): rigging failure at 20 s; steps "Tack within 30 s" (the broken side to leeward), "Tuck in reef 1". Fail: dismasted.
- `C13_dragging` (anchored in `palm_cay_lee` at 3:1, 18 kn, limit 300 s): dragging anchor at 10 s; step "Re-anchor with 7:1 scope within 5 minutes".
- `C13_grounding` (gently aground on sand at the edge of `palm_cay_lee`: placed with 0.1 m keel penetration, engine running neutral, limit 300 s): step "Get off" (ticket 19 AFLOAT); grounding is not a common fail in this child only (the checker sets `rules.grounding_fails = false`; add that flag to 57's `CommonRules`, default true).
- `C13_fire` (open_south, 8 kn, limit 120 s): engine fire at 15 s; steps "'Fire extinguisher': class B or A/B/C" and "Fuel off" (both within 30 s of the alarm, any order), "Fire out". Fail: fire out of control; 30 s passing ("Too slow: 30 s").
- `C13_quiz` (menu only): `emergencies`, 10, 8.
Bad runs: one per child (the main fail of each).

**C14 Returning to the slip** (pc_inside, engine running neutral, main DOWN, jib 0, 10 kn from 075° (crosswind in the basin), limit 600 s). Step "Come alongside slip 3" (the brief names a free visitor slip, params `berth = port_calder_visitor#2`), "Secure" (`secured` with that berth: within 1.0 m, parallel within 10°, under 0.2 m/s, ticket 58's rule). A `secured` at another berth ticks nothing and shows the hint "That's not your slip"; the player casts off and tries again. Fails: common only (hard touch over 0.3 m/s: the spec acceptance case is 0.4 m/s). Bad runs: hit the finger at 0.4 m/s; time out.

**C15 Knots and gear** (menu only). One step "20 questions (16 to pass)": `knots_gear`, 20, 16. Bad run: 15 right.

### Briefs

2–4 short paragraphs per lesson in our own words: what the skill is and why it matters, what to do step by step, one tip. Plain English, no jargon left unexplained, no copying from any textbook. Example (K3): "Tacking turns the bow through the wind; jibing turns the stern through it. Good crews call each one so everyone is ready." / "Call 'Ready about', then 'Hard alee' as you turn. Keep turning until the sails fill on the new side." / "Before a jibe, call 'Ready to jibe', pull the main in to the centre, then 'Jibe ho' as you turn. A boom that swings across on a loose sheet can break gear and hurt people."

## 6. Steps

1. `LessonSpots` with coordinates; `LessonMarks`; `parent` support; `CommonRules.grounding_fails`.
2. Keelboat K1–K9: data, checkers, briefs, bots, tests.
3. Coastal C1–C8.
4. Coastal C9–C15 including the C13 children.
5. Full-course runs: every good bot in order earns both certificates.

## 7. Tests

- `test_lesson_spots.gd`: every spot meets its constraint (depths sampled on a 50 m grid; distances to land, reefs and marks).
- `test_lessons_keelboat.gd` and `test_lessons_coastal.gd`: for every lesson (and every C13 child) run its bot with `fault = ""` → passes; for each bad run listed above → fails with exactly that reason text. Run headless with `LessonHarness` as fast as the CPU allows.
- Spec acceptance: every lesson can be started, passed and failed; a hard touch at 0.4 m/s fails C14 (and K8); both certificates appear after the last lesson of each course in a full-course run; Learn progress survives a restart (reload `LearnProgress` from disk after the full run).
- Commit `tests/recordings/<id>_pass.json` produced from each good bot run (F7 format), and a test that replays each recording with no bot and still passes (guards determinism).

## 8. Quality gates

Render stills, one per course's signature moment, rubric "HUD": `lesson_k3_tack` (first person mid-tack, checklist 2/8), `lesson_c8_spots` (boat-up view with the three spot floats), `lesson_c12_fog`, `lesson_c14_slip`. Behaviour: the full-course run completes and every lesson's time is under its limit.

## 9. Out of scope

- New mechanics (all come from the dependencies). Any lesson not in the spec's 34.1 table. Voice-over. ASA names or logos.

## 10. Done when

- [x] Every test above passes; the quality stills pass.
- [x] Both courses can be completed end to end from the main menu with the gamepad.
- [x] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#64 Keelboat and Coastal Cruising lessons".

## Notes from the build (64)

Built as five groups in parallel on top of a shared harness; every rule change below is also in the checker's comment.

- **Harness.** `LessonData.start_spot` (a LessonSpots id: position and heading), `parent`, `CourseData.sub_lessons` (C13 -> its nine children; `LearnProgress.playable_id`, the last child records C13, Next walks the children), `CommonRules.grounding_fails`, no irons count while secured/moored or under bare poles. Tests: `InputScript` (tests/helpers), `LessonBot` base and one bot per lesson (tests/lesson_bots, plus group helpers `marina_bot`, `road_bot`, `nav_bot`, `mob_bot`, `emerg_bot`), `LessonBotRun`, `LessonSuite`. The course test files are data driven: `test_lessons_keelboat.gd`, `test_lessons_coastal.gd` (C13 replayed for the certificate) and `test_lessons_coastal_c13.gd`, each its own check shard. A bad run that only waits for the time limit shortens the limit for the test (`LessonBot.test_limit_s`). The full-course run is the course file's good runs in order on one progress file, then the certificate and a reload.
- **Speed.** A tropical lesson World stepped at 8x real time: 75% was the 18 mooring pennants rebuilding their lines every tick. `ManualDocking` now ticks pennants over 250 m from the boat twice a second (about 27x real time now).
- **Spots** corrected (table above): no 40 m water within 1.5 km SSW of Port Calder; C9's wind from 255.
- **Rule choices.** K3/C7 start on starboard tack with `wind_twa_deg` +45 (the ticket's -45 is port tack); a tack counts with 2 kn between 5 and 20 s after the bow crosses; events in the first second ignored. C7's ease step is "0.4 or more" (0.6 sails off at over 2 kn, ticket 34). K2's short-hold bad run holds 20 s (25 s passes a 30 s window at 80%). `LearnMath.trim_ok` counts a sail eased fully out as trimmed when its best angle is past the sheet's reach (no run could hold trim). K5/C12 encounters spawn about 135 s before the CPA (1.5 nm does not fit six in 1200 s); a give-way alteration counts from when it starts; in fog everyone gives way; `night_lights` questions carry their picture as a tag. K8: the main drops only after two reefs (the boat's own rule), marks 400/800 m from pc_clear on 340. C3 asks its chart questions at the green can, the red nun and the safe-water buoy (the entrance has one pair). C8's spots are on the edge of palm_cay_lee (uniform sand inside); "scope 3:1 dragging" holds at half astern, so that bad run uses 1.7:1 and full astern; dropping without "Let go" only hints, so that bad run times out; `Anchor.held_short` keeps a rode paused short. C11's squall forms 3000 m upwind (6000 m does not fit the limit); extra fail "The gust front hit with no reef in"; the sail-plan card is bank `sail_plan`. C13_dragging uses holding_scale 0.1 (0.3 never dragged at 3:1 in 18 kn); C13_engine's wind from 165; C10's prop rule arms once the hull was over 5 m from the dummy.
- **Lesson card** shows fewer rows (wrapped lines counted) rather than run down over the left column (the C8 still first scored HUD 2).
- **Quality:** lesson_k3_tack, lesson_c8_spots, lesson_c12_fog, lesson_c14_slip: HUD 4 each; new scenarios, no baselines, nothing to accept.
